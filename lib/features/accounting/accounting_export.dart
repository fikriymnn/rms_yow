import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../../core/format.dart';
import '../export/export_service.dart';
import '../export/xlsx_writer.dart';
import 'accounting_models.dart';
import 'package:rms_yow/core/l10n/l10n.dart';

/// Tabel laporan akuntansi (untuk Excel & PDF): judul, baris (baris 0 = judul kolom), baris tebal.
typedef AccTable = ({String title, List<List<Object?>> rows, Set<int> bold});

AccTable reportTable(Object d) {
  final rows = <List<Object?>>[];
  final bold = <int>{};
  void add(List<Object?> r, {bool b = false}) {
    if (b) bold.add(rows.length);
    rows.add(r);
  }

  switch (d) {
    case ProfitLoss p:
      add([tr('Kode'), tr('Akun'), tr('Jumlah'), tr('Periode lalu')], b: true);
      for (final s in p.sections) {
        if (s.rows.isEmpty) continue;
        add(['', s.title.toUpperCase(), null, null], b: true);
        for (final r in s.rows) {
          add([r.code, r.name, r.amount, r.compare]);
        }
        add(['', 'Total ${s.title.toLowerCase()}', s.total, s.compareTotal], b: true);
        if (s.key == 'cogs') add(['', tr('LABA KOTOR'), p.grossProfit, null], b: true);
        if (s.key == 'expense') add(['', tr('LABA OPERASIONAL'), p.operatingProfit, null], b: true);
      }
      add(['', tr('LABA BERSIH'), p.netProfit, p.compareNet], b: true);
      return (title: tr('Laba/Rugi'), rows: rows, bold: bold);
    case BalanceSheet b:
      add([tr('Kode'), tr('Akun'), tr('Saldo')], b: true);
      for (final s in [b.assets, b.liabilities, b.equity]) {
        add(['', s.title.toUpperCase(), null], b: true);
        for (final r in s.rows) {
          add([r.code, r.name, r.amount]);
        }
        if (s.key == 'equity') add(['', tr('Laba berjalan'), b.currentEarnings]);
        add(['', 'Total ${s.title.toLowerCase()}', s.total], b: true);
      }
      add(['', tr('TOTAL ASET'), b.totalAssets], b: true);
      add(['', tr('TOTAL LIABILITAS + EKUITAS'), b.totalLiabilitiesEquity], b: true);
      return (title: tr('Neraca'), rows: rows, bold: bold);
    case TrialBalance t:
      add([tr('Kode'), tr('Akun'), tr('Saldo awal (D-K)'), tr('Debit'), tr('Kredit'), tr('Saldo akhir (D-K)')], b: true);
      for (final r in t.rows) {
        add([r.code, r.name, r.opening, r.debit, r.credit, r.closing]);
      }
      add(['', 'TOTAL', null, t.totalDebit, t.totalCredit, null], b: true);
      return (title: tr('Neraca Saldo'), rows: rows, bold: bold);
    case CashFlow c:
      add([tr('Kode'), tr('Akun'), tr('Jumlah')], b: true);
      add(['', tr('Saldo kas & bank awal'), c.opening], b: true);
      for (final s in c.sections) {
        add(['', s.title.toUpperCase(), null], b: true);
        for (final r in s.rows) {
          add([r.code, r.name, r.amount]);
        }
        add(['', tr('Kas bersih'), s.total], b: true);
      }
      add(['', tr('Kenaikan (penurunan) kas'), c.netChange], b: true);
      add(['', tr('Saldo kas & bank akhir'), c.closing], b: true);
      add(['', '', null]);
      add(['', tr('SALDO PER AKUN KAS & BANK'), null], b: true);
      for (final a in c.accounts) {
        add([a.code, a.name, a.closing]);
      }
      return (title: tr('Arus Kas'), rows: rows, bold: bold);
    case TaxReport t:
      add([tr('Outlet'), tr('Pajak'), tr('Jumlah pesanan'), tr('Dasar pengenaan'), tr('Pajak dipungut'), tr('Refund'), tr('Pajak bersih')], b: true);
      for (final r in t.rows) {
        add([r.outletName, r.name, r.orders, r.base, r.tax, r.refunded, r.net]);
      }
      add(['TOTAL', '', null, t.totalBase, null, null, t.totalTax], b: true);
      add(['', '', null, null, null, null, null]);
      add([tr('Akun'), tr('Terutang awal'), tr('Bertambah'), tr('Disetor'), tr('Terutang akhir'), null, null], b: true);
      for (final a in t.accounts) {
        add(['${a.code} ${a.name}', a.opening, a.accrued, a.paid, a.closing, null, null]);
      }
      return (title: tr('Pajak penjualan'), rows: rows, bold: bold);
    case Pph21Report p:
      add([tr('Nama'), tr('Jabatan'), tr('Outlet'), tr('Periode'), tr('Penghasilan bruto'), tr('PPh 21')], b: true);
      for (final r in p.rows) {
        add([r.userName, r.position, r.outletName, r.period, r.gross, r.pph21]);
      }
      add(['TOTAL', '', '', '', p.totalGross, p.totalPph21], b: true);
      add([tr('Disetor bulan ini'), '', '', '', null, p.paid]);
      add([tr('Terutang akhir bulan'), '', '', '', null, p.outstanding], b: true);
      return (title: tr('PPh 21'), rows: rows, bold: bold);
  }
  return (title: tr('Laporan'), rows: rows, bold: bold);
}

String _safe(String s) => s.replaceAll(RegExp(r'[^A-Za-z0-9]+'), '-');

Future<void> exportReportXlsx(Object d, {required String period, required String outlet}) async {
  final t = reportTable(d);
  final info = [
    [t.title],
    [tr('Periode'), period],
    [tr('Outlet'), outlet],
  ];
  await shareBytes(
    'akuntansi-${_safe(t.title)}-${_safe(period)}.xlsx',
    'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
    buildXlsx([
      XlsxSheet('Info', info, headerRows: 0, boldRows: {0}),
      XlsxSheet(_sheet(t.title), t.rows, boldRows: t.bold),
    ]),
  );
}

Future<void> exportReportPdf(Object d, {required String period, required String outlet, String company = ''}) async {
  final t = reportTable(d);
  final doc = pw.Document();
  String cell(Object? v) => switch (v) {
    null => '',
    int n => rupiah.format(n).replaceAll(' ', ' '),
    _ => '$v',
  };
  final cols = t.rows.isEmpty ? 1 : t.rows.first.length;
  doc.addPage(
    pw.MultiPage(
      pageFormat: cols > 4 ? PdfPageFormat.a4.landscape : PdfPageFormat.a4,
      margin: const pw.EdgeInsets.all(32),
      header: (_) => pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          if (company.isNotEmpty) pw.Text(company, style: pw.TextStyle(fontSize: 11, fontWeight: pw.FontWeight.bold)),
          pw.Text(t.title.toUpperCase(), style: pw.TextStyle(fontSize: 15, fontWeight: pw.FontWeight.bold)),
          pw.Text('$period • $outlet', style: const pw.TextStyle(fontSize: 9, color: PdfColors.grey700)),
          pw.SizedBox(height: 10),
        ],
      ),
      footer: (ctx) => pw.Align(
        alignment: pw.Alignment.centerRight,
        child: pw.Text(tr('Halaman {0}/{1}', [ctx.pageNumber, ctx.pagesCount]), style: const pw.TextStyle(fontSize: 8)),
      ),
      build: (_) => [
        pw.Table(
          border: const pw.TableBorder(horizontalInside: pw.BorderSide(width: .3, color: PdfColors.grey400)),
          children: [
            for (var i = 0; i < t.rows.length; i++)
              pw.TableRow(
                decoration: i == 0 ? const pw.BoxDecoration(color: PdfColors.grey200) : null,
                children: [
                  for (var c = 0; c < cols; c++)
                    pw.Padding(
                      padding: const pw.EdgeInsets.symmetric(horizontal: 4, vertical: 3),
                      child: pw.Text(
                        cell(c < t.rows[i].length ? t.rows[i][c] : null),
                        textAlign: c < t.rows[i].length && t.rows[i][c] is int ? pw.TextAlign.right : pw.TextAlign.left,
                        style: pw.TextStyle(
                          fontSize: 9,
                          fontWeight: t.bold.contains(i) ? pw.FontWeight.bold : pw.FontWeight.normal,
                        ),
                      ),
                    ),
                ],
              ),
          ],
        ),
      ],
    ),
  );
  await shareBytes('akuntansi-${_safe(t.title)}-${_safe(period)}.pdf', 'application/pdf', await doc.save());
}

/// Nama sheet Excel: maks. 31 karakter, tanpa : \\ / ? * [ ].
String _sheet(String t) {
  final s = t.replaceAll(RegExp(r'[:\\/?*\[\]]'), '-');
  return s.length > 31 ? s.substring(0, 31) : s;
}
