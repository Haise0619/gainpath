import 'firebase_booking_repository.dart';
import 'firebase_app_check_readiness.dart';
import 'firebase_pair_chat_media_transfers.dart';
import 'package:gainpath_domain/gainpath_domain.dart' show SessionScope;
import 'package:gainpath_domain/coaching.dart';

class FirebaseBookingCommunicationRepository
    implements
        BookingCommunicationRepository,
        PairConversationRepository,
        PairChatMediaRepository {
  FirebaseBookingCommunicationRepository(
      {required this.scope,
      required this.isCurrent,
      BookingCallable? call,
      FirebaseAppCheckReadiness? readiness,
      String? Function()? currentUid})
      : _readiness = readiness ?? FirebaseAppCheckReadiness.instance,
        transport = BookingTransport(
            scope: scope,
            isCurrent: isCurrent,
            call: call,
            currentUid: currentUid);
  final SessionScope scope;
  final bool Function() isCurrent;
  final BookingTransport transport;
  final FirebaseAppCheckReadiness _readiness;
  late final _mediaTransfers = FirebasePairChatMediaTransfers(
      check: transport.check,
      downloadChunk: (attachment, offset) => _mediaCall({
            'action': 'download',
            'conversationId':
                attachment.storagePath.split('/').reversed.elementAt(1),
            'reservationId': attachment.id,
            'offset': offset
          }));
  Future<SessionConversation> _call(
      String id, Map<String, dynamic> fields) async {
    if (!isCurrent()) throw StateError('Session changed');
    if (!await _readiness.ensureReady(check: transport.check)) {
      throw StateError('App Check unavailable');
    }
    final result = await transport.call('bookingCommunicationCommand', {
      'schemaVersion': 1,
      'organizationId': scope.organizationId,
      'bookingId': id,
      ...fields,
    });
    if (!isCurrent()) throw StateError('Session changed');
    final data = Map<String, dynamic>.from(result);
    if (data['schemaVersion'] != 1 || data['bookingId'] != id) {
      throw const FormatException();
    }
    final messages = (data['messages'] as List).map((raw) {
      final m = Map<String, dynamic>.from(raw as Map);
      if (!['member', 'coach'].contains(m['senderRole']) ||
          m['sequence'] is! int ||
          m['sentAtMillis'] is! int ||
          m['text'] is! String) {
        throw const FormatException();
      }
      return SessionMessage(
          sequence: m['sequence'],
          senderRole: m['senderRole'],
          text: m['text'],
          sentAtMillis: m['sentAtMillis']);
    }).toList(growable: false);
    return SessionConversation(messages,
        nextBeforeSequence: data['nextBeforeSequence'] as int?);
  }

  @override
  Future<SessionConversation> load(String bookingId, {int? beforeSequence}) =>
      _call(bookingId,
          {if (beforeSequence != null) 'beforeSequence': beforeSequence});
  @override
  Future<SessionConversation> send(
          String bookingId, String requestId, String text) =>
      _call(bookingId, {'requestId': requestId, 'text': text});

  Future<Map<String, dynamic>> _pair(Map<String, dynamic> fields) async {
    if (!isCurrent()) throw StateError('Session changed');
    if (!await _readiness.ensureReady(check: transport.check)) {
      throw StateError('App Check unavailable');
    }
    final result = await transport.call('bookingCommunicationCommand', {
      'schemaVersion': 3,
      'organizationId': scope.organizationId,
      ...fields,
    });
    if (!isCurrent()) throw StateError('Session changed');
    final data = Map<String, dynamic>.from(result);
    if (data['schemaVersion'] != 2 && data['schemaVersion'] != 3) {
      throw const FormatException('Conversation version unavailable');
    }
    return data;
  }

  PairChatPage _page(Map<String, dynamic> data, {String? expectedPeer}) {
    final member = data['memberId'] as String;
    final coach = data['coachId'] as String;
    if (scope.userId != member && scope.userId != coach) {
      throw const FormatException('Conversation owner mismatch');
    }
    final peerId = scope.userId == member ? coach : member;
    if (expectedPeer != null && peerId != expectedPeer) {
      throw const FormatException('Conversation counterparty mismatch');
    }
    final raw = data['context'];
    final context = raw == null ? null : Map<String, dynamic>.from(raw as Map);
    final messages = (data['messages'] as List).map((raw) {
      final m = Map<String, dynamic>.from(raw as Map);
      if (!['member', 'coach', 'system'].contains(m['senderRole']) ||
          m['id'] is! String ||
          m['sentAtMillis'] is! int ||
          m['text'] is! String) {
        throw const FormatException();
      }
      return PairChatMessage(
          id: m['id'],
          senderRole: m['senderRole'],
          text: m['text'],
          sentAtMillis: m['sentAtMillis'],
          sourceBookingId: m['sourceBookingId'] as String?,
          sourceBookingLabel: m['sourceBookingLabel'] as String?,
          orderKey: m['orderKey'] as String?,
          attachment: m['attachment'] == null
              ? null
              : PairChatAttachment.fromJson(
                  Map<String, dynamic>.from(m['attachment'] as Map),
                  organizationId: scope.organizationId,
                  conversationId: data['conversationId'] as String));
    }).toList(growable: false);
    return PairChatPage(
        conversationId: data['conversationId'] as String,
        peerId: peerId,
        peerName: data['peerName'] as String,
        serverNowMillis: data['serverNowMillis'] as int,
        canSend: data['canSend'] as bool,
        reason: data['reason'] as String,
        messages: messages,
        mediaSupported: data['schemaVersion'] == 3,
        nextBefore: data['nextBefore'] as String?,
        context: context == null
            ? null
            : PairSessionContext(
                bookingId: context['bookingId'],
                kind: context['kind'],
                startAtMillis: context['startAtMillis'],
                endAtMillis: context['endAtMillis'],
                timeZone: context['timeZone'],
                durationMinutes: context['durationMinutes'],
                followUpUntilMillis: context['followUpUntilMillis'] as int?,
                dateLabel: context['dateLabel'] as String?,
                followUpLabel: context['followUpLabel'] as String?));
  }

  @override
  Future<PairChatPage> loadConversation(
          {String? bookingId,
          String? peerId,
          String? before,
          bool markRead = false}) async =>
      _page(
          await _pair({
            if (bookingId != null) 'bookingId': bookingId,
            if (peerId != null) 'peerId': peerId,
            if (before != null) 'before': before,
            'markRead': markRead
          }),
          expectedPeer: peerId);

  @override
  Future<PairChatPage> sendConversation(
          {required String peerId,
          required String requestId,
          required String text}) async =>
      _page(
          await _pair({
            'peerId': peerId,
            'requestId': requestId,
            'text': text,
            'markRead': true
          }),
          expectedPeer: peerId);

  @override
  Future<PairChatInboxPage> loadInbox({String? cursor}) async {
    final data = await _pair(
        {'action': 'inbox', if (cursor != null) 'inboxCursor': cursor});
    return PairChatInboxPage(
        (data['conversations'] as List).map((raw) {
          final m = Map<String, dynamic>.from(raw as Map);
          return PairChatSummary(
              peerId: m['peerId'] as String,
              name: m['name'] as String,
              unreadCount: m['unreadCount'] as int,
              preview: m['preview'] as String?,
              updatedAtMillis: m['updatedAtMillis'] as int?);
        }).toList(growable: false),
        nextCursor: data['nextInboxCursor'] as String?);
  }

  Future<Map<String, dynamic>> _mediaCall(Map<String, dynamic> fields) async {
    transport.check();
    if (!await _readiness.ensureReady(check: transport.check)) {
      throw StateError('App Check unavailable');
    }
    final result = await transport.call('pairChatMediaCommand', {
      'schemaVersion': 3,
      'organizationId': scope.organizationId,
      ...fields
    });
    transport.check();
    if (result['schemaVersion'] != 3) {
      throw const FormatException('Attachment service unavailable');
    }
    return result;
  }

  @override
  Future<PairChatMediaReservation> reserveMedia(
      {required String conversationId,
      required String peerId,
      required String requestId,
      required PairChatMediaSelection file}) async {
    file.validate();
    final response = await _mediaCall({
      'action': 'reserve',
      'conversationId': conversationId,
      'peerId': peerId,
      'requestId': requestId,
      'declaredType': file.mimeType,
      'declaredBytes': file.byteLength
    });
    final id = response['reservationId'], expires = response['expiresAtMillis'];
    if (id is! String ||
        !RegExp(r'^[a-f0-9]{64}$').hasMatch(id) ||
        expires is! int ||
        response['storagePath'] !=
            'orgs/${scope.organizationId}/pairChatMediaStaged/$conversationId/$id') {
      throw const FormatException('Invalid upload reservation');
    }
    return PairChatMediaReservation(
        id: id,
        storagePath: response['storagePath'] as String,
        expiresAtMillis: expires);
  }

  @override
  PairChatMediaTransfer<void> uploadMedia(PairChatMediaReservation reservation,
      PairChatMediaSelection file, void Function(double) progress) {
    transport.check();
    return _mediaTransfers.upload(reservation, file, progress);
  }

  @override
  Future<PairChatPage> finalizeMedia(
      {required String conversationId,
      required String peerId,
      required String reservationId,
      required String caption}) async {
    final response = await _mediaCall({
      'action': 'finalize',
      'conversationId': conversationId,
      'peerId': peerId,
      'reservationId': reservationId,
      'caption': caption
    });
    final data = Map<String, dynamic>.from(response['page'] as Map);
    if (data['conversationId'] != conversationId) {
      throw const FormatException('Conversation changed');
    }
    return _page(data, expectedPeer: peerId);
  }

  @override
  Future<void> cancelMedia(
      {required String conversationId,
      required String peerId,
      required String reservationId}) async {
    await _mediaCall({
      'action': 'cancel',
      'conversationId': conversationId,
      'peerId': peerId,
      'reservationId': reservationId
    });
  }

  @override
  PairChatMediaTransfer<PairChatLocalMedia> downloadMedia(
      PairChatAttachment attachment, void Function(double) progress) {
    transport.check();
    return _mediaTransfers.download(attachment, progress);
  }
}
