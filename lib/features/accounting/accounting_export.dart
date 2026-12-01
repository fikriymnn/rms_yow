import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../../core/format.dart';
import '../export/export_service.dart';
import '../export/xlsx_writer.dart';
import 'accounting_models.dart';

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
      add(['Kode', 'Akun', 'Jumlah', 'Periode lalu'], b: true);
      for (final s in p.sections) {
        if (s.rows.isEmpty) continue;
        add(['', s.title.toUpperCase(), null, null], b: true);
        for (final r in s.rows) {
          add([r.code, r.name, r.amount, r.compare]);
        }
        add(['', 'Total ${s.title.toLowerCase()}', s.total, s.compareTotal], b: true);
        if (s.key == 'cogs') add(['', 'LABA KOTOR', p.grossProfit, null], b: true);
        if (s.key == 'expense') add(['', 'LABA OPERASIONAL', p.operatingProfit, null], b: true);
      }
      add(['', 'LABA BERSIH', p.netProfit, p.compareNet], b: true);
      return (title: 'Laba/Rugi', rows: rows, bold: bold);
    case BalanceSheet b:
      add(['Kode', 'Akun', 'Saldo'], b: true);
      for (final s in [b.assets, b.liabilities, b.equity]) {
        add(['', s.title.toUpperCase(), null], b: true);
        for (final r in s.rows) {
          add([r.code, r.name, r.amount]);
        }
        if (s.key == 'equity') add(['', 'Laba berjalan', b.currentEarnings]);
        add(['', 'Total ${s.title.toLowerCase()}', s.total], b: true);
      }
      add(['', 'TOTAL ASET', b.totalAssets], b: true);
      add(['', 'TOTAL LIABILITAS + EKUITAS', b.totalLiabilitiesEquity], b: true);
      return (title: 'Neraca', rows: rows, bold: bold);
    case TrialBalance t:
      add(['Kode', 'Akun', 'Saldo awal (D-K)', 'Debit', 'Kredit', 'Saldo akhir (D-K)'], b: true);
      for (final r in t.rows) {
        add([r.code, r.name, r.opening, r.debit, r.credit, r.closing]);
      }
      add(['', 'TOTAL', null, t.totalDebit, t.totalCredit, null], b: true);
      return (title: 'Neraca Saldo', rows: rows, bold: bold);
    case CashFlow c:
      add(['Kode', 'Akun', 'Jumlah'], b: true);
      add(['', 'Saldo kas & bank awal', c.opening], b: true);
      for (final s in c.sections) {
        add(['', s.title.toUpperCase(), null], b: true);
        for (final r in s.rows) {
          add([r.code, r.name, r.amount]);
        }
        add(['', 'Kas bersih', s.total], b: true);
      }
      add(['', 'Kenaikan (penurunan) kas', c.netChange], b: true);
      add(['', 'Saldo kas & bank akhir', c.closing], b: true);
      add(['', '', null]);
      add(['', 'SALDO PER AKUN KAS & BANK', null], b: true);
      for (final a in c.accounts) {
        add([a.code, a.name, a.closing]);
      }
      return (title: 'Arus Kas', rows: rows, bold: bold);
    case TaxReport t:
      add(['Outlet', 'Pajak', 'Jumlah pesanan', 'Dasar pengenaan', 'Pajak dipungut', 'Refund', 'Pajak bersih'], b: true);
      for (final r in t.rows) {
        add([r.outletName, r.name, r.orders, r.base, r.tax, r.refunded, r.net]);
      }
      add(['TOTAL', '', null, t.totalBase, null, null, t.totalTax], b: true);
      add(['', '', null, null, null, null, null]);
      add(['Akun', 'Terutang awal', 'Bertambah', 'Disetor', 'Terutang akhir', null, null], b: true);
      for (final a in t.accounts) {
        add(['${a.code} ${a.name}', a.opening, a.accrued, a.paid, a.closing, null, null]);
      }
      return (title: 'Pajak penjualan', rows: rows, bold: bold);
    case Pph21Report p:
      add(['Nama', 'Jabatan', 'Outlet', 'Periode', 'Penghasilan bruto', 'PPh 21'], b: true);
      for (final r in p.rows) {
        add([r.userName, r.position, r.outletName, r.period, r.gross, r.pph21]);
      }
      add(['TOTAL', '', '', '', p.totalGross, p.totalPph21], b: true);
      add(['Disetor bulan ini', '', '', '', null, p.paid]);
      add(['Terutang akhir bulan', '', '', '', null, p.outstanding], b: true);
      return (title: 'PPh 21', rows: rows, bold: bold);
  }
  return (title: 'Laporan', rows: rows, bold: bold);
}

String _safe(String s) => s.replaceAll(RegExp(r'[^A-Za-z0-9]+'), '-');

Future<void> exportReportXlsx(Object d, {required String period, required String outlet}) async {
  final t = reportTable(d);
  final info = [
    [t.title],
    ['Periode', period],
    ['Outlet', outlet],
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
        child: pw.Text('Halaman ${ctx.pageNumber}/${ctx.pagesCount}', style: const pw.TextStyle(fontSize: 8)),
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
