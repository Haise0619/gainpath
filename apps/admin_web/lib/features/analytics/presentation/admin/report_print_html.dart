import 'dart:convert';
import 'package:gainpath_domain/analytics.dart';

String _reportBarChart(ReportPrintSection section) {
  String e(String s) => const HtmlEscape().convert(s);
  final values = section.rows.map((r) => double.tryParse(r[1])).toList();
  if (values.any((v) => v == null || !v.isFinite)) return '';
  var low = 0.0, high = 0.0;
  for (final v in values) {
    if (v! < low) low = v;
    if (v > high) high = v;
  }
  final span = high - low;
  double x(double value) => 170 + (span == 0 ? 0 : (value - low) / span * 400);
  final height = section.rows.length * 31 + 34;
  final b = StringBuffer(
      '<figure class="chart"><svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 740 $height" role="img" aria-label="${e(section.title)}"><title>${e(section.title)}</title>');
  b.write(
      '<line x1="${x(0)}" x2="${x(0)}" y1="8" y2="${height - 22}" stroke="#ded9e8"/>');
  for (var i = 0; i < section.rows.length; i++) {
    final row = section.rows[i], v = values[i]!, y = 14 + i * 31;
    final start = v < 0 ? x(v) : x(0), width = (x(v) - x(0)).abs();
    final value = section.columns[1] == 'MYR' ? 'MYR ${row[1]}' : row[1];
    b.write(
        '<text x="0" y="${y + 12}" fill="#4b405e" font-size="12">${e(row[0])}</text>'
        '<rect x="$start" y="$y" width="$width" height="17" rx="3" fill="#7c3aed"/>'
        '<text x="732" y="${y + 12}" text-anchor="end" fill="#241337" font-size="12" font-weight="600">${e(value)}</text>');
  }
  b.write(
      '<text x="170" y="${height - 3}" fill="#6b6277" font-size="10">${e(section.columns[1])} • bar length shows value</text></svg></figure>');
  return b.toString();
}

String reportPrintHtml(ReportPrintDocument report) {
  String e(String value) => const HtmlEscape().convert(value
      .replaceAll('\u2011', '-')
      .replaceAll('\u2013', '-')
      .replaceAll('\u2014', '-'));
  final overview = report.subject == 'Business performance summary';
  final paginated = overview &&
      report.sections.any((s) =>
          s.title == 'Monthly recorded value' ||
          s.title == 'Yearly recorded value');
  final b = StringBuffer(
      '''<!doctype html><html lang="en"><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1">
<meta http-equiv="Content-Security-Policy" content="default-src 'none'; style-src 'unsafe-inline'; script-src 'unsafe-inline'; base-uri 'none'; form-action 'none'">
<title>${e(report.title)} | GainPath</title><style>
*{box-sizing:border-box}body{margin:0;background:#efedf3;color:#190f2e;font:11pt/1.45 Arial,'Noto Sans',sans-serif}
main{max-width:1000px;margin:24px auto;background:white;padding:40px 44px;box-shadow:0 3px 20px #190f2e14}
.brand{color:#6d28d9;font-weight:700;font-size:15pt;border-bottom:1px solid #e1dee9;padding-bottom:10px}
h1{font-size:25pt;line-height:1.2;margin:24px 0 8px}h2{font-size:14pt;color:#6d28d9;margin:26px 0 10px;break-after:avoid}
.subtitle,.generated{color:#585368}.generated{font-size:9pt}dl{display:grid;grid-template-columns:110px 1fr;gap:7px 14px;margin:22px 0}dt{font-weight:700}dd{margin:0;white-space:pre-wrap;overflow-wrap:anywhere}
table{width:100%;border-collapse:collapse;table-layout:fixed;font-size:9.5pt;margin:8px 0 18px}thead{display:table-header-group}th{text-align:left;background:#ede7fb;color:#25153d;font-weight:700}td,th{padding:9px 8px;vertical-align:top;border-bottom:1px solid #e1dee9;overflow-wrap:anywhere;white-space:pre-wrap}tbody tr:nth-child(even){background:#faf9fc}tr{break-inside:avoid}p{white-space:pre-wrap;overflow-wrap:anywhere}footer{border-top:1px solid #e1dee9;color:#585368;padding-top:14px;font-size:9pt}
.actions{position:sticky;top:0;background:#fff;border-bottom:1px solid #e1dee9;padding:12px;text-align:center}button{border:0;border-radius:7px;background:#6d28d9;color:white;padding:11px 20px;font:600 11pt Arial;cursor:pointer}button:focus-visible{outline:3px solid #f0b429;outline-offset:3px}
.metric-cards{display:grid;grid-template-columns:repeat(4,minmax(0,1fr));gap:10px;margin:20px 0}.metric{padding:14px 12px;background:#f6f2fd;border:1px solid #e8dff5;border-radius:9px}.metric-label{font-size:9pt;color:#62556f}.metric-value{font-size:18pt;font-weight:700;margin-top:6px;overflow-wrap:anywhere}.chart{margin:12px 0 18px;break-inside:avoid}.chart svg{display:block;width:100%;height:auto}.overview section p{font-size:10pt;color:#51465f;margin:8px 0}.overview dl{grid-template-columns:85px 1fr;margin:16px 0;font-size:10pt}.overview h2{margin:22px 0 9px}.overview footer{margin-top:20px}
@page{size:A4;margin:15mm 12mm;@bottom-right{content:'Page ' counter(page);font:8pt Arial;color:#585368}}
@media print{body{background:white;font-size:10pt}.actions{display:none}main{max-width:none;box-shadow:none;padding:0;margin:0}h1{font-size:22pt}table{font-size:9pt}thead{display:table-header-group}td,th{padding:7px}section{break-inside:auto}h2+p{break-after:avoid}footer{break-inside:avoid}}
@media print{.overview.paginated section:nth-of-type(3){break-before:page}.overview .metric-value{font-size:16pt}.overview .metric{padding:12px 10px}.overview .chart{margin-bottom:12px}*{-webkit-print-color-adjust:exact;print-color-adjust:exact}}
</style></head><body><div class="actions"><button onclick="document.fonts.ready.then(function(){window.print()})">Print / Save PDF</button></div><main class="${overview ? 'overview' : 'standard'} ${paginated ? 'paginated' : ''}">
<div class="brand">GainPath <span style="float:right;font-size:9pt;color:#585368">REPORTS &amp; INSIGHTS</span></div>
<h1>${e(report.title)}</h1><div class="subtitle">${e(report.subject)}</div>
<p class="generated">Generated ${e(report.generatedAt)} | ${e(report.timeZone)}</p><dl>''');
  for (final f in report.scope) {
    b.write('<dt>${e(f.label)}</dt><dd>${e(f.value)}</dd>');
  }
  b.write('</dl>');
  if (report.metrics.isNotEmpty) {
    b.write(overview ? '<div class="metric-cards">' : '<table><tbody>');
    for (final f in report.metrics) {
      b.write(overview
          ? '<div class="metric"><div class="metric-label">${e(f.label)}</div><div class="metric-value">${e(f.value)}</div></div>'
          : '<tr><th>${e(f.label)}</th><td>${e(f.value)}</td></tr>');
    }
    b.write(overview ? '</div>' : '</tbody></table>');
  }
  for (final s in report.sections) {
    b.write('<section><h2>${e(s.title)}</h2>');
    for (final p in s.paragraphs) {
      b.write('<p>${e(p)}</p>');
    }
    final chart = overview &&
            s.columns.length == 2 &&
            s.barColumns.contains(1) &&
            s.rows.isNotEmpty
        ? _reportBarChart(s)
        : '';
    if (chart.isNotEmpty) b.write(chart);
    if (s.columns.isNotEmpty && chart.isEmpty) {
      b.write('<table><colgroup>');
      final weights =
          s.weights.isEmpty ? s.columns.map((_) => 1.0).toList() : s.weights;
      final total = weights.fold<double>(0, (a, v) => a + v);
      for (final w in weights) {
        b.write('<col style="width:${(100 * w / total).toStringAsFixed(2)}%">');
      }
      b.write('</colgroup><thead><tr>');
      for (final c in s.columns) {
        b.write('<th scope="col">${e(c)}</th>');
      }
      b.write('</tr></thead><tbody>');
      for (final row in s.rows) {
        b.write('<tr>');
        for (final c in row) {
          b.write('<td>${e(c)}</td>');
        }
        b.write('</tr>');
      }
      b.write('</tbody></table>');
    }
    b.write('</section>');
  }
  b.write(
      '<footer>GainPath report | ${e(report.timeZone)} | Exported from a frozen report snapshot.</footer></main></body></html>');
  return b.toString();
}
