import 'package:flutter/services.dart';
import 'package:gainpath_domain/analytics.dart';
import '../features/analytics/domain/member_workout_report.dart';
import 'android_workout_report_exporter.dart';

class AndroidCoachStatementExporter {
  const AndroidCoachStatementExporter();
  Future<bool> saveReport(ReportPrintDocument report) =>
      const AndroidWorkoutReportExporter().save(WorkoutReportDocument(
          lines: [report.title], repTrend: [], formTrends: [], layout: report));
  Future<void> cancel() => const AndroidWorkoutReportExporter().cancel();
  Future<bool> save(List<String> lines) async =>
      await const MethodChannel('gainpath/coach_statement')
          .invokeMethod<bool>('save', lines) ??
      false;
}
