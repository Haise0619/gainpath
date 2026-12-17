/// Bounded scalar-only performance reports. Never retains frames or coordinates.
class PosePerformanceReporter {
  PosePerformanceReporter({required this.onReport, this.maximumReports = 12});
  final void Function(Map<String, Object?>) onReport;
  final int maximumReports;
  int _reports = 0;
  int? _lastReport;
  bool get isComplete => _reports >= maximumReports;
  void report(
      int now, Map<String, Object?> snapshot, Map<String, Object> diagnostics) {
    if (_reports >= maximumReports ||
        now < 0 ||
        (_lastReport != null && now - _lastReport! < 5000000)) {
      return;
    }
    _lastReport = now;
    _reports++;
    Map<String, num> numbers(Object? input) => input is Map
        ? {
            for (final item in input.entries)
              if (item.key is String &&
                  item.value is num &&
                  (item.value as num).isFinite)
                item.key as String: item.value as num
          }
        : {};
    void emit(Map<String, Object?> value) {
      try {
        onReport(value);
      } catch (_) {/* Observation cannot interrupt tracking. */}
    }

    emit({
      'type': 'summary',
      'report': _reports,
      for (final key in [
        'inferenceBackend',
        'gpuFallback',
        'averageInferenceMillis',
        'averagePipelineMillis',
        'measuredFrames',
        'receivedFrames',
        'displayedFrames',
        'processedFrames',
        'droppedFrames',
        'staleFrames'
      ])
        if (diagnostics[key] is String ||
            diagnostics[key] is bool ||
            (diagnostics[key] is num && (diagnostics[key] as num).isFinite))
          key: diagnostics[key],
      'counters': numbers(snapshot['counters']),
      'intervalFps': numbers(snapshot['intervalFps']),
    });
    final timings = snapshot['timings'];
    if (timings is! Map) return;
    for (final stage in timings.entries) {
      if (stage.key is! String || stage.value is! Map) continue;
      final values = stage.value as Map;
      emit({
        'type': 'timing',
        'report': _reports,
        'stage': stage.key,
        for (final key in [
          'count',
          'meanMillis',
          'recentP50Millis',
          'recentP95Millis'
        ])
          if (values[key] is num && (values[key] as num).isFinite)
            key: values[key]
      });
    }
  }
}
