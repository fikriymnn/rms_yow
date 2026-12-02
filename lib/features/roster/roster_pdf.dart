import 'dart:typed_data';

import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import 'roster_models.dart';
import 'package:rms_yow/core/l10n/l10n.dart';

PdfColor _pdfColor(String hex) {
  final v = int.tryParse(hex.replaceFirst('#', ''), radix: 16) ?? 0x7D0B1E;
  return PdfColor.fromInt(0xFF000000 | v);
}

PdfColor _onPdf(String hex) {
  final c = _pdfColor(hex);
  final lum = 0.2126 * c.red + 0.7152 * c.green + 0.0722 * c.blue;
  return lum > 0.6 ? PdfColors.black : PdfColors.white;
}

/// Jadwal sebulan (A4 mendatar) untuk ditempel di outlet atau dibagikan ke grup karyawan.
Future<Uint8List> buildRosterPdf(RosterMonth m) async {
  final days = m.days;
  final byUser = m.byUser;
  final title = tr('Jadwal kerja {0} • {1}', [m.outletName, monthTitle(m.first)]);
  const nameW = 92.0;
  const small = pw.TextStyle(fontSize: 6.5);
  final bold = pw.TextStyle(fontSize: 6.5, fontWeight: pw.FontWeight.bold);

  pw.Widget head(DateTime d) => pw.Container(
    alignment: pw.Alignment.center,
    padding: const pw.EdgeInsets.symmetric(vertical: 2),
    color: d.weekday >= 6 ? PdfColors.grey300 : PdfColors.grey200,
    child: pw.Column(
      children: [
        pw.Text(DateFormat('E').format(d).substring(0, 2), style: small),
        pw.Text('${d.day}', style: bold),
      ],
    ),
  );

  pw.Widget cell(RosterShift? s) => pw.Container(
    height: 16,
    alignment: pw.Alignment.center,
    color: s == null ? null : _pdfColor(s.color),
    child: pw.Text(
      s?.code ?? '-',
      style: pw.TextStyle(
        fontSize: 7,
        fontWeight: pw.FontWeight.bold,
        color: s == null ? PdfColors.grey500 : _onPdf(s.color),
      ),
    ),
  );

  final doc = pw.Document();
  doc.addPage(
    pw.MultiPage(
      pageFormat: PdfPageFormat.a4.landscape,
      margin: const pw.EdgeInsets.all(20),
      build: (ctx) => [
        pw.Text(title, style: pw.TextStyle(fontSize: 13, fontWeight: pw.FontWeight.bold)),
        pw.SizedBox(height: 4),
        pw.Text(
          m.published ? tr('Status: terbit') : tr('Status: draf (belum terbit)'),
          style: const pw.TextStyle(fontSize: 8, color: PdfColors.grey700),
        ),
        pw.SizedBox(height: 8),
        pw.Table(
          border: pw.TableBorder.all(color: PdfColors.grey400, width: 0.4),
          columnWidths: {0: const pw.FixedColumnWidth(nameW)},
          defaultColumnWidth: const pw.FlexColumnWidth(),
          children: [
            pw.TableRow(
              children: [
                pw.Padding(padding: const pw.EdgeInsets.all(3), child: pw.Text(tr('Karyawan'), style: bold)),
                for (final d in days) head(d),
              ],
            ),
            for (final e in m.employees)
              pw.TableRow(
                children: [
                  pw.Padding(
                    padding: const pw.EdgeInsets.symmetric(horizontal: 3, vertical: 2),
                    child: pw.Text(e.name, style: const pw.TextStyle(fontSize: 7), maxLines: 1),
                  ),
                  for (final d in days) cell(byUser[e.id]?[ymd(d)]),
                ],
              ),
          ],
        ),
        pw.SizedBox(height: 10),
        pw.Wrap(
          spacing: 12,
          runSpacing: 4,
          children: [
            for (final p in m.patterns)
              pw.Row(
                mainAxisSize: pw.MainAxisSize.min,
                children: [
                  pw.Container(
                    width: 14,
                    height: 12,
                    alignment: pw.Alignment.center,
                    color: _pdfColor(p.color),
                    child: pw.Text(p.code, style: pw.TextStyle(fontSize: 6.5, fontWeight: pw.FontWeight.bold, color: _onPdf(p.color))),
                  ),
                  pw.SizedBox(width: 4),
                  pw.Text('${p.name} ${p.timeText}', style: const pw.TextStyle(fontSize: 8)),
                ],
              ),
            pw.Text(tr('-  = libur'), style: const pw.TextStyle(fontSize: 8)),
          ],
        ),
      ],
    ),
  );
  return doc.save();
}
