import 'dart:convert';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import 'package:share_plus/share_plus.dart';

import 'models.dart';

/// Export of the public report card. Contains no citizen information.
class Reports {
  static const _head = ['Department', 'Posts', 'Replied', 'Overdue', 'Resolved', 'Not resolved', 'Avg days'];

  static List<List<String>> _table(List<Department> departments, Map<int, DeptStat> stats) => [
        for (final d in departments)
          if (stats[d.id] case final DeptStat s)
            [d.shortName, '${s.total}', '${s.replied}', '${s.overdue}', '${s.resolved}', '${s.notResolved}', s.avgDays?.toStringAsFixed(1) ?? '-'],
      ];

  static Future<void> csv(List<Department> departments, Map<int, DeptStat> stats, String period) async {
    String cell(String v) => '"${v.replaceAll('"', '""')}"';
    final lines = [_head, ..._table(departments, stats)].map((r) => r.map(cell).join(',')).join('\r\n');
    final bytes = utf8.encode('$lines\r\n');
    await Share.shareXFiles([XFile.fromData(bytes, mimeType: 'text/csv', name: 'rexolvex_report.csv')], fileNameOverrides: ['rexolvex_report.csv'], subject: 'RexolveX report, $period');
  }

  static Future<void> pdf(List<Department> departments, Map<int, DeptStat> stats, String period) async {
    final doc = pw.Document(title: 'RexolveX report card');
    final total = stats.values.fold(0, (a, s) => a + s.total);
    final green = PdfColor.fromHex('#01411C');
    doc.addPage(pw.MultiPage(
      pageFormat: PdfPageFormat.a4,
      margin: const pw.EdgeInsets.all(40),
      footer: (c) => pw.Text('Page ${c.pageNumber} of ${c.pagesCount}', style: const pw.TextStyle(fontSize: 9)),
      build: (_) => [
        pw.Text('RexolveX report card', style: pw.TextStyle(fontSize: 24, fontWeight: pw.FontWeight.bold, color: green)),
        pw.SizedBox(height: 4),
        pw.Text('Period: $period. Created on ${niceDate(DateTime.now())}. Posts: $total.'),
        pw.SizedBox(height: 18),
        pw.TableHelper.fromTextArray(
          headers: _head,
          data: _table(departments, stats),
          headerStyle: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 10, color: PdfColors.white),
          headerDecoration: pw.BoxDecoration(color: green),
          cellStyle: const pw.TextStyle(fontSize: 10),
          border: pw.TableBorder.all(color: PdfColors.grey300, width: 0.5),
        ),
        pw.SizedBox(height: 18),
        pw.Text('How we count', style: pw.TextStyle(fontWeight: pw.FontWeight.bold)),
        pw.SizedBox(height: 4),
        pw.Text('Every counted post has a picture as proof, added by the user. RexolveX does not check each one. "Resolved" and "Not resolved" are answers given by citizens. '
            'Department status is reported by citizens unless the department used its official account. '
            'These numbers cover complaints recorded on RexolveX, not all complaints in Pakistan. A high number of complaints does not prove poor performance.'),
      ],
    ));
    await Printing.sharePdf(bytes: await doc.save(), filename: 'rexolvex_report.pdf');
  }
}
