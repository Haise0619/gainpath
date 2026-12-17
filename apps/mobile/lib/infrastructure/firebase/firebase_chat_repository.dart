import 'dart:async';
import 'dart:convert';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:gainpath_domain/chatbot.dart';
import 'package:gainpath_domain/gainpath_domain.dart' show SessionScope;
import '../../features/analytics/domain/local_member_progress_repository.dart';
import 'firebase_function_transport.dart';

typedef AssistantTransport = Future<Map<String, dynamic>> Function(
    Map<String, dynamic> request);

/// Scoped callable adapter. Conversation history exists only in the caller Bloc.
class FirebaseChatRepository extends ChatRepository {
  FirebaseChatRepository(
      {required this.scope,
      required this.activeScope,
      AssistantTransport? transport,
      String? Function()? currentUid,
      this.progressLoader,
      this.contextualReply,
      this.contextualReplyWithHistory,
      FirebaseFunctions? functions})
      : _transport = transport ??
            ((data) async {
              final response = await firebaseCallable('fitnessAssistantCommand',
                      functions: functions,
                      options: HttpsCallableOptions(
                          timeout: const Duration(seconds: 55)))
                  .call<Map<String, dynamic>>(data);
              return Map<String, dynamic>.from(response.data);
            }),
        _currentUid =
            currentUid ?? (() => FirebaseAuth.instance.currentUser?.uid);
  final SessionScope scope;
  final SessionScope? Function() activeScope;
  final AssistantTransport _transport;
  final String? Function() _currentUid;
  final Future<LocalMemberProgressSnapshot> Function()? progressLoader;
  final Future<ChatMessage?> Function(String text)? contextualReply;
  final Future<ChatMessage?> Function(String, List<ChatMessage>)?
      contextualReplyWithHistory;
  final Map<String, ChatMessage> _replySnapshots = {};
  final Map<String, String> _storedBookmarks = {};
  final Map<String, ChatMessage> _savedSnapshots = {};
  bool _privateContext = false;
  final Map<String, num> lastMetrics = {};
  final List<String> _saved = [];
  bool _invalidated = false;
  Map<String, dynamic>? _bookingContext;
  int _contextVersion = 0;
  final Set<String> _suggestedCoachIds = {};
  bool hasCoachSuggestion(String id) {
    _check();
    return _suggestedCoachIds.contains(id);
  }

  @override
  void clearSessionContext() {
    _contextVersion++;
    _suggestedCoachIds.clear();
    _bookingContext = null;
    _replySnapshots.clear();
  }

  @override
  bool get isLive => true;
  @override
  List<ChatMessage> get chatSeed => const [];
  @override
  List<String> get savedAdvice => List.unmodifiable(_saved);
  @override
  List<FaqPrompt> get faqPrompts => const [];
  @override
  String buildProgressAuditReply() => throw const ChatFailure(
      'unavailable', 'Use the assistant to read your tracked progress.');
  void _check() {
    if (_invalidated ||
        activeScope() != scope ||
        _currentUid() != scope.userId) {
      _invalidated = true;
      clearSessionContext();
      _saved.clear();
      _savedSnapshots.clear();
      throw const ChatFailure('permission-denied',
          'Your account changed. Reopen the assistant after signing in.');
    }
  }

  Future<Map<String, dynamic>> _call(String action,
      [Map<String, dynamic> data = const {}]) async {
    _check();
    try {
      final response = await _transport({
        'organizationId': scope.organizationId,
        'action': action,
        ...data
      }).timeout(const Duration(seconds: 50));
      _check();
      return response;
    } on TimeoutException {
      throw const ChatFailure('deadline-exceeded',
          'The assistant took too long. Your question can be retried.');
    } on ChatFailure {
      rethrow;
    } on FirebaseFunctionsException catch (e) {
      _check();
      final noticeRequired = e.code == 'failed-precondition' &&
          RegExp(r'acknowledge|current disclaimer|review.*disclaimer',
                  caseSensitive: false)
              .hasMatch(e.message ?? '');
      if (e.code == 'failed-precondition' && !noticeRequired) {
        throw const ChatFailure('configuration-unavailable',
            'The requested service or option is unavailable. Check the selection or retry later.');
      }
      final message = switch (e.code) {
        'resource-exhausted' =>
          'The assistant has reached its request limit. Wait a minute and retry.',
        'failed-precondition' =>
          'Review the current disclaimer or ask your administrator to check the AI configuration.',
        'permission-denied' ||
        'unauthenticated' =>
          'Your session or authorization changed. Please sign in again.',
        'invalid-argument' => 'Use a shorter fitness question and try again.',
        _ => 'The assistant is temporarily unavailable. Please retry.',
      };
      throw ChatFailure(e.code, message);
    } catch (_) {
      _check();
      throw const ChatFailure('unavailable',
          'The assistant is temporarily unavailable. Please retry.');
    }
  }

  @override
  Future<ChatSessionInfo> initialize() async {
    final data = await _call('bootstrap');
    try {
      _privateContext = data['contextMode'] == 'private-approved';
      final notice = Map<String, dynamic>.from(data['disclaimer'] as Map);
      final text = notice['text'] as String,
          revision = notice['revision'] as int;
      final bookmarks = List<String>.from(data['bookmarks'] as List);
      if (text.trim().isEmpty || revision < 1 || bookmarks.length > 50) {
        throw const FormatException();
      }
      _saved
        ..clear()
        ..addAll(_restoreBookmarks(bookmarks));
      return ChatSessionInfo(
          disclaimer: ChatDisclaimer(text: text, revision: revision),
          acknowledged: data['acknowledged'] == true);
    } catch (_) {
      throw const ChatFailure('unavailable',
          'The assistant configuration could not be loaded. Retry.');
    }
  }

  @override
  Future<void> acknowledgeDisclaimer(ChatDisclaimer notice) async {
    await _call('acknowledge', {'disclaimerRevision': notice.revision});
  }

  @override
  Future<ChatMessage> generateReply(
      {required String text, required List<ChatMessage> history}) async {
    final contextVersion = _contextVersion;
    _check();
    final watch = Stopwatch()..start();
    if (contextualReply != null || contextualReplyWithHistory != null) {
      final answer = await (contextualReplyWithHistory != null
              ? contextualReplyWithHistory!(text, history)
              : contextualReply!(text))
          .timeout(const Duration(seconds: 15));
      _check();
      if (answer != null) {
        lastMetrics
          ..clear()
          ..addAll({
            'responseTimeMillis': watch.elapsedMilliseconds,
            'providerRequests': 0,
            'toolCalls': 0,
            'inputTokens': 0,
            'outputTokens': 0
          });
        final result = ChatMessage(answer.text, false,
            id: 'local-${DateTime.now().microsecondsSinceEpoch}',
            attachments: answer.attachments,
            sources: answer.sources);
        _replySnapshots[result.text] = result;
        final first = result.attachment;
        if (first is FitnessFactsAttachment) {
          final expanded = [
            result.text,
            first.title,
            first.subtitle,
            ...first.facts.map((f) => '${f.label}: ${f.value}')
          ].join('\n');
          _replySnapshots[expanded.length > 6000
              ? expanded.substring(0, 6000)
              : expanded] = result;
        }
        return result;
      }
    }
    final recent = history.where((m) => m.text.trim().isNotEmpty).toList();
    final lastAttachment = recent.reversed
        .expand((message) => message.attachments)
        .whereType<BranchChatAttachment>()
        .firstOrNull;
    final lastBranch = lastAttachment?.branch['displayName'];
    final data = await _call('reply', {
      'text': text,
      if (lastBranch is String &&
          lastBranch.isNotEmpty &&
          lastBranch.length <= 120)
        'branchContext': lastBranch,
      if (_privateContext)
        'history': recent
            .skip(recent.length > 12 ? recent.length - 12 : 0)
            .map((m) => {
                  'role': m.fromUser ? 'user' : 'assistant',
                  'text':
                      m.text.length > 2000 ? m.text.substring(0, 2000) : m.text
                })
            .toList(),
      if (_bookingContext != null) 'bookingContext': _bookingContext
    });
    if (contextVersion == _contextVersion) {
      final value = data['bookingContext'];
      _bookingContext = null;
      if (value is Map &&
          value.length == 4 &&
          value.keys.every((k) => [
                'coachId',
                'localDate',
                'durationMinutes',
                'expiresAtMillis'
              ].contains(k)) &&
          value['coachId'] is String &&
          RegExp(r'^[\w-]{1,128}$').hasMatch(value['coachId'] as String) &&
          value['localDate'] is String &&
          RegExp(r'^\d{4}-\d{2}-\d{2}$')
              .hasMatch(value['localDate'] as String) &&
          [30, 60].contains(value['durationMinutes']) &&
          value['expiresAtMillis'] is int) {
        _bookingContext = Map.unmodifiable(Map<String, dynamic>.from(value));
      }
    }
    final metrics = data['telemetry'];
    lastMetrics
      ..clear()
      ..addAll({'responseTimeMillis': watch.elapsedMilliseconds});
    if (metrics is Map) {
      for (final key in [
        'providerRequests',
        'toolCalls',
        'inputTokens',
        'outputTokens',
        'thinkingTokens'
      ]) {
        if (metrics[key] is num) lastMetrics[key] = metrics[key] as num;
      }
    }
    final answer = data['text'], id = data['responseId'];
    if (answer is! String ||
        answer.trim().isEmpty ||
        answer.length > 6000 ||
        id is! String ||
        id.isEmpty) {
      throw const ChatFailure('unavailable',
          'The assistant returned no usable answer. Please retry.');
    }
    final coachDirectory = data['coachSuggestions'] == null
        ? null
        : CoachDirectoryAttachment.fromJson(data['coachSuggestions']);
    final availability = data['coachAvailability'] == null
        ? null
        : CoachAvailabilityAttachment.fromJson(data['coachAvailability']);
    final branch = data['branchCard'];
    final branchCard = branch is Map &&
            branch['branchId'] is String &&
            branch['displayName'] is String
        ? BranchChatAttachment(
            scope.organizationId, Map<String, dynamic>.from(branch))
        : null;
    if (contextVersion == _contextVersion && coachDirectory != null) {
      _suggestedCoachIds.addAll(coachDirectory.coaches.map((c) => c.coachId));
    }
    return ChatMessage(answer, false,
        id: id,
        attachments: [
          if (data['bookingSuggestion'] != null)
            BookingSuggestionAttachment.fromJson(
                Map<String, dynamic>.from(data['bookingSuggestion'] as Map)),
          if (availability != null) availability,
          if (coachDirectory != null) coachDirectory,
          if (branchCard != null) branchCard,
          if (data['nearbyGym'] == true)
            NearbyGymsAttachment(scope.organizationId),
        ],
        sources: data['sources'] is List
            ? List<String>.from(data['sources'] as List)
            : const []);
  }

  @override
  ChatMessage savedMessage(String text) {
    _check();
    final message = _savedSnapshots[text];
    return message ?? ChatMessage(text, false);
  }

  static const _bookmarkPrefix = 'GAINPATH_SAVED_V1:';
  String _encodeBookmark(String text) {
    final message = _replySnapshots[text];
    if (message == null) return text;
    final snapshots = message.attachments
        .whereType<FitnessFactsAttachment>()
        .map((a) => {
              'title': a.title,
              'kind': a.kind.name,
              'facts': a.facts
                  .map(
                      (f) => {'label': f.label, 'key': f.key, 'value': f.value})
                  .toList(),
            })
        .toList();
    snapshots.addAll(message.attachments
        .whereType<ComparableMetricTrendAttachment>()
        .map((a) => <String, Object>{
              'chart': true,
              'title': a.title,
              'metric': a.metric,
              'unit': a.unit,
              'group': a.comparisonGroup,
              'timeZone': a.timeZone,
              'points': a.points
                  .take(30)
                  .map((p) => {
                        'at': p.recordedAt.toUtc().toIso8601String(),
                        'value': p.value
                      })
                  .toList(),
            }));
    if (snapshots.isEmpty) return text;
    final encoded = _bookmarkPrefix +
        jsonEncode({
          'text': text,
          'savedAt': DateTime.now().toUtc().toIso8601String(),
          'cards': snapshots
        });
    return encoded.length <= 6000 ? encoded : text;
  }

  List<String> _restoreBookmarks(List<String> rows) {
    _storedBookmarks.clear();
    _savedSnapshots.clear();
    final result = <String>[];
    for (final wire in rows) {
      String text = wire;
      if (wire.startsWith(_bookmarkPrefix)) {
        try {
          final data =
              jsonDecode(wire.substring(_bookmarkPrefix.length)) as Map;
          if (data['text'] is! String || data['cards'] is! List) {
            throw const FormatException();
          }
          text = data['text'] as String;
          final cards = <ChatAttachment>[];
          for (final raw in (data['cards'] as List).take(8)) {
            final a = raw as Map;
            if (a['chart'] == true) {
              cards.add(ComparableMetricTrendAttachment(
                  title: a['title'] as String,
                  metric: a['metric'] as String,
                  unit: a['unit'] as String,
                  comparisonGroup: a['group'] as String,
                  points: (a['points'] as List)
                      .take(30)
                      .map((p) => MetricTrendPoint(
                          recordedAt: DateTime.parse(p['at'] as String),
                          value: (p['value'] as num).toDouble()))
                      .toList(),
                  source:
                      'Historical saved snapshot — not current verification',
                  timeZone: a['timeZone'] as String));
              continue;
            }
            final facts = (a['facts'] as List)
                .take(60)
                .map((f) => FitnessFact(
                    f['label'] as String, f['value'] as String,
                    key: f['key'] as String?))
                .toList();
            final kind = FitnessFactsKind.values
                    .where((k) => k.name == a['kind'])
                    .firstOrNull ??
                FitnessFactsKind.general;
            cards.add(FitnessFactsAttachment(
                title: a['title'] as String,
                kind: kind,
                subtitle:
                    'Historical cache · saved ${data['savedAt']} · not a current verification; refresh records in chat before acting',
                facts: facts));
          }
          _savedSnapshots[text] = ChatMessage(text, false,
              attachments: cards,
              sources: [
                'Historical cache · saved snapshot, not current records'
              ]);
        } catch (_) {
          text =
              'Saved advice could not be restored. Ask the assistant for current records.';
        }
      }
      _storedBookmarks[text] = wire;
      if (!result.contains(text)) result.add(text);
    }
    return result;
  }

  Future<void> _bookmarkWrite = Future.value();
  @override
  Future<void> setBookmarked(String text, bool saved) {
    final operation = _bookmarkWrite.then((_) async {
      final wire =
          saved ? _encodeBookmark(text) : (_storedBookmarks[text] ?? text);
      final response =
          await _call(saved ? 'bookmark' : 'removeBookmark', {'text': wire});
      final raw = response['bookmarks'];
      if (raw is! List ||
          raw.length > 50 ||
          raw.any((v) => v is! String || v.length > 6000)) {
        throw const ChatFailure('unavailable',
            'Saved advice could not be verified. Please reload.');
      }
      _saved
        ..clear()
        ..addAll(_restoreBookmarks(List<String>.from(raw)));
    });
    _bookmarkWrite = operation.catchError((Object _) {});
    return operation;
  }

  @override
  Future<void> rateAdvice(ChatMessage message, bool helpful) async {
    if (message.fromUser || message.id == null) {
      throw const ChatFailure('invalid-argument',
          'Only generated assistant responses can be rated.');
    }
    await _call('rate', {'responseId': message.id, 'helpful': helpful});
  }
}
