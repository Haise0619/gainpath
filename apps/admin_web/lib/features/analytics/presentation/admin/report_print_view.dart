import 'package:flutter/material.dart';
import 'dart:async';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:gainpath_domain/analytics.dart';
import '../../application/admin_reporting_gateway.dart';
import '../../application/report_print_document.dart';
import 'report_print_frame_stub.dart'
    if (dart.library.js_interop) 'report_print_frame_web.dart';
import 'report_print_html.dart';

Future<void> showAdminProjectionPrint(BuildContext context,
        {required String title,
        required List<List<Object?>> rows,
        AdminReportQuery? query,
        DateTime? capturedAt}) =>
    showReportPrintView(
        context,
        buildAdminPrintDocument(
            title: title,
            query: query,
            capturedAt: capturedAt,
            generatedAt: DateTime.now().toUtc(),
            rows: rows));

Future<void> showReportPrintView(
    BuildContext context, ReportPrintDocument report,
    {bool Function()? isCurrent}) async {
  AdminReportingSessionGuard? guard;
  try {
    final gateway = context.read<AdminReportingGateway>();
    if (gateway is AdminReportingSessionGuard) {
      guard = gateway as AdminReportingSessionGuard;
    }
  } catch (_) {/* Standalone report previews have no gateway. */}
  bool current() =>
      context.mounted &&
      (isCurrent?.call() ?? guard?.canRetainSnapshot ?? true);
  if (!current()) return;
  final navigator = Navigator.of(context);
  final route = DialogRoute<void>(
      context: context,
      builder: (context) => Dialog(
          child: SizedBox(
              width: 1050,
              height: 760,
              child: Column(children: [
                Padding(
                    padding: const EdgeInsets.fromLTRB(20, 10, 8, 8),
                    child: Row(children: [
                      const Expanded(
                          child: Text('PDF preview · frozen report snapshot',
                              style: TextStyle(fontWeight: FontWeight.w600))),
                      IconButton(
                          tooltip: 'Close PDF preview',
                          onPressed: () => Navigator.pop(context),
                          icon: const Icon(Icons.close)),
                    ])),
                Expanded(child: reportPrintFrame(reportPrintHtml(report))),
              ]))));
  final completed = navigator.push(route);
  final timer = Timer.periodic(const Duration(milliseconds: 250), (_) {
    if (!current() && route.isActive && navigator.mounted) {
      navigator.removeRoute(route);
    }
  });
  try {
    await completed;
  } finally {
    timer.cancel();
  }
}
