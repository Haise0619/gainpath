import 'package:flutter/foundation.dart';

typedef LoadCoachGroupClassDetail = Future<Map<String, dynamic>> Function(
    String classId);
typedef MarkCoachGroupClassAttendance = Future<void> Function(
    String classId, String memberId, String status, String requestId);

class CoachGroupClassParticipant {
  const CoachGroupClassParticipant({
    required this.memberId,
    required this.name,
    required this.status,
    this.registeredAtMillis,
    this.markedAtMillis,
  });

  final String memberId;
  final String name;
  final String status;
  final int? registeredAtMillis;
  final int? markedAtMillis;

  factory CoachGroupClassParticipant.fromJson(Map<String, dynamic> row) {
    String text(String key, {String fallback = ''}) =>
        row[key] is String && (row[key] as String).trim().isNotEmpty
            ? (row[key] as String).trim()
            : fallback;
    int? time(String key) {
      final v = row[key];
      return v is num && v.isFinite && v > 0 ? v.toInt() : null;
    }

    final memberId = text('memberId');
    return CoachGroupClassParticipant(
      memberId: memberId,
      name: text('name', fallback: memberId.isEmpty ? 'Member' : memberId),
      status: text('status', fallback: 'Registered'),
      registeredAtMillis: time('registeredAtMillis'),
      markedAtMillis: time('markedAtMillis'),
    );
  }

  CoachGroupClassParticipant copyWith({String? status, int? markedAtMillis}) =>
      CoachGroupClassParticipant(
        memberId: memberId,
        name: name,
        status: status ?? this.status,
        registeredAtMillis: registeredAtMillis,
        markedAtMillis: markedAtMillis ?? this.markedAtMillis,
      );
}

class CoachGroupClassDetail {
  const CoachGroupClassDetail({
    required this.summary,
    required this.description,
    required this.difficulty,
    required this.eligibility,
    required this.attendedCount,
    required this.absentCount,
    required this.cancellationCount,
    required this.participants,
    this.serverNowMillis,
    this.canMarkAttendance = true,
  });

  final bool canMarkAttendance;
  final CoachGroupClass summary;
  final String description;
  final String difficulty;
  final String eligibility;
  final int attendedCount;
  final int absentCount;
  final int cancellationCount;
  final List<CoachGroupClassParticipant> participants;
  final int? serverNowMillis;

  factory CoachGroupClassDetail.fromJson(Map<String, dynamic> result) {
    final rawItem = result['item'];
    if (rawItem is! Map) throw const FormatException('Missing class item');
    final item = Map<String, dynamic>.from(rawItem);
    final summary = CoachGroupClass.fromJson(item);
    String text(String key, {String fallback = ''}) =>
        item[key] is String && (item[key] as String).trim().isNotEmpty
            ? (item[key] as String).trim()
            : fallback;
    int count(String key) {
      final v = item[key];
      return v is num && v.isFinite && v >= 0 ? v.toInt() : 0;
    }

    final rawParticipants = result['participants'];
    final participants = rawParticipants is List
        ? rawParticipants
            .whereType<Map>()
            .map((p) => CoachGroupClassParticipant.fromJson(
                Map<String, dynamic>.from(p)))
            .toList()
        : const <CoachGroupClassParticipant>[];
    final now = result['serverNowMillis'];
    return CoachGroupClassDetail(
      canMarkAttendance: result['canMarkAttendance'] != false,
      summary: summary,
      description: text('description'),
      difficulty: text('difficulty'),
      eligibility: text('eligibility'),
      attendedCount: count('attendedCount'),
      absentCount: count('absentCount'),
      cancellationCount: count('cancellationCount'),
      participants: participants,
      serverNowMillis: now is num && now.isFinite ? now.toInt() : null,
    );
  }
}

class CoachGroupClass {
  const CoachGroupClass(
      {required this.id,
      required this.title,
      required this.category,
      required this.branchName,
      required this.venue,
      required this.startAtMillis,
      required this.endAtMillis,
      required this.status,
      this.capacity,
      this.registered});
  final String id, title, category, branchName, venue, status;
  final int startAtMillis, endAtMillis;
  final int? capacity, registered;
  factory CoachGroupClass.fromJson(Map<String, dynamic> row) {
    int time(String key) {
      final value = row[key];
      if (value is! num ||
          !value.isFinite ||
          value <= 0 ||
          value != value.truncateToDouble() ||
          value > 253402300799999) {
        throw const FormatException('Invalid class time');
      }
      return value.toInt();
    }

    String text(String key, {String fallback = ''}) =>
        row[key] is String && (row[key] as String).trim().isNotEmpty
            ? (row[key] as String).trim()
            : fallback;
    final start = time('startAtMillis'), end = time('endAtMillis');
    if (end <= start || text('id').isEmpty || text('title').isEmpty) {
      throw const FormatException('Invalid class');
    }
    int? count(String key) {
      final v = row[key];
      return v is num && v.isFinite && v >= 0 && v == v.truncateToDouble()
          ? v.toInt()
          : null;
    }

    return CoachGroupClass(
        id: text('id'),
        title: text('title'),
        category: text('category', fallback: 'Group class'),
        branchName: text('branchName', fallback: 'Branch unavailable'),
        venue: text('venue', fallback: 'Studio unavailable'),
        startAtMillis: start,
        endAtMillis: end,
        status: text('status'),
        capacity: count('capacity'),
        registered: count('activeCount'));
  }
  DateTime get localStart =>
      DateTime.fromMillisecondsSinceEpoch(startAtMillis, isUtc: true)
          .add(const Duration(hours: 8));
  bool isHistory(int now) => status == 'Cancelled' || endAtMillis <= now;
  String label(int now) => status == 'Cancelled'
      ? 'Cancelled'
      : endAtMillis <= now
          ? 'Completed'
          : startAtMillis <= now
              ? 'In progress'
              : 'Upcoming';
}

/// Owns only the signed-in coach's summaries; errors never masquerade as zero.
class CoachGroupClassesController extends ChangeNotifier {
  CoachGroupClassesController({required this.load, required this.isCurrent});
  final Future<Map<String, dynamic>> Function() load;
  final bool Function() isCurrent;
  List<CoachGroupClass> rows = const [];
  int? serverNowMillis;
  final _elapsed = Stopwatch();
  int get elapsedMillis => _elapsed.elapsedMilliseconds;
  bool loading = false, _disposed = false;
  String? error;
  int _generation = 0;
  Future<void>? _pending;
  Future<void> refresh() {
    if (_disposed) return Future.value();
    if (!isCurrent()) {
      _generation++;
      rows = const [];
      error = null;
      loading = false;
      _pending = null;
      notifyListeners();
      return Future.value();
    }
    return _pending ??= _fetch();
  }

  Future<void> _fetch() async {
    final generation = ++_generation;
    loading = true;
    error = null;
    notifyListeners();
    try {
      final result = await Future<Map<String, dynamic>>.sync(load);
      if (_disposed || generation != _generation || !isCurrent()) return;
      final raw = result['classes'];
      if (raw is! List) throw const FormatException('Missing classes');
      final parsed = raw
          .map((r) =>
              CoachGroupClass.fromJson(Map<String, dynamic>.from(r as Map)))
          .toList();
      rows = List.unmodifiable(parsed);
      final now = result['serverNowMillis'];
      serverNowMillis = now is num && now.isFinite ? now.toInt() : null;
      _elapsed
        ..reset()
        ..start();
    } catch (_) {
      if (!_disposed && generation == _generation && isCurrent()) {
        error = 'Could not load your assigned classes. Retry to update.';
      }
    } finally {
      if (!_disposed && generation == _generation) {
        loading = false;
        if (!isCurrent()) rows = const [];
        notifyListeners();
      }
      if (generation == _generation) _pending = null;
    }
  }

  @override
  void dispose() {
    _elapsed.stop();
    _disposed = true;
    _generation++;
    rows = const [];
    super.dispose();
  }
}
