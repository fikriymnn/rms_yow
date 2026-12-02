import '../../core/theme/app_colors.dart';
import 'dart:typed_data';

import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../../core/format.dart';
import '../orders/order_models.dart';
import 'export_builders.dart';
import 'package:rms_yow/core/l10n/l10n.dart';

/// Ringkasan: laba rugi, penjualan per metode bayar, biaya, menu terlaris.
Future<Uint8List> buildSummaryPdf(ExportData d, String periodLabel) async {
  final p = profitLossOf(d);
  final sold = d.soldOrders;

  final byMethod = <String, int>{};
  final qty = <String, int>{};
  final rev = <String, int>{};
  for (final o in sold) {
    final m = o.payMethod?.label ?? trBoth('Lainnya', 'Other');
    byMethod[m] = (byMethod[m] ?? 0) + o.total;
    for (final it in o.items) {
      qty[it.name] = (qty[it.name] ?? 0) + it.qty;
      rev[it.name] = (rev[it.name] ?? 0) + it.total;
    }
  }
  final top = (rev.entries.toList()..sort((a, b) => b.value.compareTo(a.value)))
      .take(10)
      .toList();
  final opex = p.opex.entries.toList()
    ..sort((a, b) => b.value.compareTo(a.value));

  pw.Widget kv(String k, String v, {bool bold = false, double indent = 0}) {
    final st = pw.TextStyle(
      fontWeight: bold ? pw.FontWeight.bold : pw.FontWeight.normal,
    );
    return pw.Padding(
      padding: pw.EdgeInsets.fromLTRB(indent, 2, 0, 2),
      child: pw.Row(
        mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
        children: [
          pw.Text(k, style: st),
          pw.Text(v, style: st),
        ],
      ),
    );
  }

  pw.Widget h(String t) => pw.Padding(
    padding: const pw.EdgeInsets.only(top: 14, bottom: 4),
    child: pw.Text(
      t,
      style: pw.TextStyle(fontSize: 13, fontWeight: pw.FontWeight.bold),
    ),
  );

  final doc = pw.Document();
  doc.addPage(
    pw.MultiPage(
      pageFormat: PdfPageFormat.a4,
      margin: const pw.EdgeInsets.all(32),
      footer: (ctx) => pw.Align(
        alignment: pw.Alignment.centerRight,
        child: pw.Text(
          tr('Halaman {0}/{1}', [ctx.pageNumber, ctx.pagesCount]),
          style: const pw.TextStyle(fontSize: 9),
        ),
      ),
      build: (_) => [
        pw.Text(
          tr('Laporan Ringkasan'),
          style: pw.TextStyle(fontSize: 20, fontWeight: pw.FontWeight.bold),
        ),
        pw.Text(periodLabel),
        pw.Text(tr('Sumber pesanan: {0}', [d.sourceLabel])),
        pw.Text(
          tr('Dibuat {0}', [DateFormat('d MMM yyyy HH:mm').format(DateTime.now())]),
          style: const pw.TextStyle(fontSize: 9),
        ),
        pw.Divider(),
        if (d.bySource.length > 1 || d.source != null) ...[
          h(tr('Penjualan per sumber pesanan')),
          for (final e in (d.bySource.entries.toList()..sort((a, b) => b.value.total.compareTo(a.value.total))))
            kv(tr('{0}  ({1} order)', [e.key.label, e.value.n]), rupiah.format(e.value.total)),
        ],
        h(d.source == null ? tr('Laba rugi') : tr('Laba rugi (semua sumber)')),
        kv(tr('Jumlah order'), '${p.orderCount}'),
        kv(tr('Penjualan (sebelum pajak)'), rupiah.format(p.revenue)),
        if (p.refunds > 0) kv(tr('Refund'), rupiah.format(-p.refunds)),
        kv(tr('Penjualan bersih'), rupiah.format(p.netRevenue), bold: true),
        kv(tr('HPP (bahan terjual)'), rupiah.format(-p.cogs)),
        kv(
          tr('Laba kotor ({0}%)', [p.grossMarginPct.toStringAsFixed(1)]),
          rupiah.format(p.grossProfit),
          bold: true,
        ),
        kv(tr('Waste & selisih stok'), rupiah.format(-p.shrink)),
        kv(tr('Biaya operasional'), rupiah.format(-p.opexTotal)),
        for (final e in opex) kv(tr(e.key), rupiah.format(-e.value), indent: 14),
        pw.Divider(),
        kv(tr('Laba bersih'), rupiah.format(p.netProfit), bold: true),
        if (byMethod.isNotEmpty)
          h(d.source == null ? tr('Penjualan per metode bayar (termasuk pajak)') : '${tr('Penjualan per metode bayar (termasuk pajak)')} - ${d.sourceLabel}'),
        for (final e in byMethod.entries) kv(e.key, rupiah.format(e.value)),
        if (top.isNotEmpty) h(d.source == null ? tr('Menu terlaris') : '${tr('Menu terlaris')} - ${d.sourceLabel}'),
        for (final e in top)
          kv('${e.key}  (${qty[e.key]}x)', rupiah.format(e.value)),
        pw.SizedBox(height: 16),
        pw.Text(
          tr('Pajak (PB1) tidak dihitung sebagai pendapatan. HPP memakai harga beli rata-rata saat ini. Biaya dicatat sesuai tanggal input (basis kas).'),
          style: const pw.TextStyle(fontSize: 9),
        ),
      ],
    ),
  );
  return doc.save();
}


/// Daftar transaksi (A4 mendatar): untuk arsip & cek silang nomor pesanan aplikasi online.
Future<Uint8List> buildTransactionsPdf(ExportData d, String periodLabel) async {
  final rows = transactionRows(d);
  final fmt = DateFormat('dd/MM/yy HH:mm');
  final body = [
    for (final r in rows.skip(1))
      [
        r[0] is DateTime ? fmt.format(r[0]! as DateTime) : '',
        '${r[1] ?? ''}',
        '${r[2] ?? ''}',
        '${r[3] ?? ''}',
        '${r[4] ?? ''}',
        '${r[5] ?? ''}',
        rupiah.format(r[6] as num? ?? 0),
        '${r[7] ?? ''}',
      ],
  ];
  final total = d.soldOrders.where((o) => o.status != OrderStatus.refunded).fold<int>(0, (s, o) => s + o.total);
  final doc = pw.Document();
  doc.addPage(
    pw.MultiPage(
      pageFormat: PdfPageFormat.a4.landscape,
      margin: const pw.EdgeInsets.all(28),
      footer: (ctx) => pw.Align(
        alignment: pw.Alignment.centerRight,
        child: pw.Text(tr('Halaman {0}/{1}', [ctx.pageNumber, ctx.pagesCount]), style: const pw.TextStyle(fontSize: 9)),
      ),
      build: (_) => [
        pw.Text(tr('Daftar Transaksi'), style: pw.TextStyle(fontSize: 18, fontWeight: pw.FontWeight.bold)),
        pw.Text(tr('{0}  |  Sumber: {1}', [periodLabel, d.sourceLabel])),
        pw.Text(
          tr('{0} transaksi  |  Total lunas {1}  |  Dibuat {2}', [body.length, rupiah.format(total), DateFormat('d MMM yyyy HH:mm').format(DateTime.now())]),
          style: const pw.TextStyle(fontSize: 9),
        ),
        pw.SizedBox(height: 10),
        pw.TableHelper.fromTextArray(
          headers: [for (final h in rows.first) '$h'],
          data: body,
          headerStyle: pw.TextStyle(fontWeight: pw.FontWeight.bold, color: PdfColors.white, fontSize: 9),
          headerDecoration: pw.BoxDecoration(color: PdfColor.fromInt(AppColors.primary.toARGB32())),
          cellStyle: const pw.TextStyle(fontSize: 8.5),
          oddRowDecoration: const pw.BoxDecoration(color: PdfColor.fromInt(0xFFF6F3EE)),
          cellAlignments: {6: pw.Alignment.centerRight},
          cellPadding: const pw.EdgeInsets.symmetric(horizontal: 4, vertical: 3),
        ),
      ],
    ),
  );
  return doc.save();
}
