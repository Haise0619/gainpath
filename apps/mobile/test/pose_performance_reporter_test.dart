import 'package:flutter_test/flutter_test.dart';
import 'package:gainpath_mobile/infrastructure/pose/pose_performance_reporter.dart';

void main() {
  test('bounded stage reports exclude coordinates and private diagnostics', () {
    final reports = <Map<String, Object?>>[];
    final reporter =
        PosePerformanceReporter(onReport: reports.add, maximumReports: 2);
    final snapshot = <String, Object?>{
      'timings': {
        'preprocessingMicros': {
          'count': 20,
          'meanMillis': 12.5,
          'recentP95Millis': 19.2,
          'coordinates': [1, 2]
        }
      },
      'counters': {'weakLeftWrist': 4, 'bad': 'private'},
      'intervalFps': {'processed': 15.0},
      'lastFrame': {
        'landmarks': [1, 2, 3]
      },
    };
    final diagnostics = <String, Object>{
      'inferenceBackend': 'opencl_required',
      'averageInferenceMillis': 30.0,
      'userId': 'private'
    };
    reporter.report(0, snapshot, diagnostics);
    expect(reports.length, 2);
    expect(reports.first['inferenceBackend'], 'opencl_required');
    expect(reports.last['stage'], 'preprocessingMicros');
    expect(reports.last['recentP95Millis'], 19.2);
    expect(reports.toString(), isNot(contains('private')));
    expect(reports.toString(), isNot(contains('coordinates')));
    expect(reports.toString(), isNot(contains('landmarks')));
    reporter.report(4999999, snapshot, diagnostics);
    expect(reports.length, 2);
    reporter.report(5000000, snapshot, diagnostics);
    expect(reports.length, 4);
    expect(reporter.isComplete, true);
    reporter.report(10000000, snapshot, diagnostics);
    expect(reports.length, 4);
  });
  test('observer failure cannot escape into camera delivery', () {
    final reporter =
        PosePerformanceReporter(onReport: (_) => throw StateError('observer'));
    expect(() => reporter.report(0, {}, {}), returnsNormally);
  });
}
