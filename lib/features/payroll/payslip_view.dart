import 'package:intl/intl.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

import '../../core/format.dart';
import '../../core/theme/app_colors.dart';
import '../attendance/attendance_models.dart';
import 'payroll_models.dart';
import 'package:rms_yow/core/l10n/l10n.dart';

/// Keterangan baris: dari server ("26 hari kerja", "Target tercapai"), atau dihitung (slip lama).
String lineDetail(PayLine l) => l.detail.isNotEmpty ? l.detail : _qty(l);

Map<String, String> get kSectionTitles => {'hak': tr('Hak karyawan'), 'benefit': tr('Benefit'), 'deduction': tr('Potongan')};

String _qty(PayLine l) {
  final q = l.qty;
  if (q == null) return '';
  final qs = q == q.roundToDouble() ? q.toInt().toString() : q.toStringAsFixed(2).replaceAll('.', ',');
  if (l.rate != null) return '$qs × ${rupiah.format(l.rate)}';
  return switch (l.id) {
    'auto_overtime' => tr('{0} jam disetujui', [qs]), // bonus lembur: nominal dari persetujuan absensi
    'auto_late' => tr('{0}x terlambat', [qs]),
    _ => '',
  };
}

/// Isi slip gaji (dipakai pengelola dan karyawan): Hak karyawan, Benefit, Potongan.
class PayslipView extends StatelessWidget {
  const PayslipView({super.key, required this.slip, this.period, this.outlet});
  final Payslip slip;
  final String? period;
  final String? outlet;

  Widget _section(String key, List<PayLine> lines) {
    final deduction = key == 'deduction';
    final total = lines.fold<int>(0, (s, l) => s + l.amount);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          kSectionTitles[key]!.toUpperCase(),
          style: GoogleFonts.plusJakartaSans(fontSize: 12.5, fontWeight: FontWeight.w700, color: AppColors.muted, letterSpacing: .4),
        ),
        const SizedBox(height: 6),
        if (lines.isEmpty) Text('–', style: GoogleFonts.plusJakartaSans(color: AppColors.muted)),
        for (final l in lines)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 5),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(l.label, style: GoogleFonts.plusJakartaSans(fontSize: 14, fontWeight: FontWeight.w600)),
                      if (lineDetail(l).isNotEmpty || l.rate != null)
                        Text(
                          [
                            if (lineDetail(l).isNotEmpty) lineDetail(l),
                            if (l.rate != null && l.detail.isNotEmpty) '× ${rupiah.format(l.rate)}',
                          ].join(' '),
                          style: GoogleFonts.plusJakartaSans(fontSize: 12, color: AppColors.muted),
                        ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  '${deduction && l.amount > 0 ? '− ' : ''}${rupiah.format(l.amount)}',
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: deduction ? AppColors.danger : (l.amount == 0 ? AppColors.muted : AppColors.ink),
                  ),
                ),
              ],
            ),
          ),
        if (lines.length > 1) ...[
          const Divider(height: 18),
          Row(
            children: [
              Expanded(
                child: Text(tr('Total {0}', [kSectionTitles[key]!.toLowerCase()]),
                    style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.w700)),
              ),
              Text(
                '${deduction && total > 0 ? '− ' : ''}${rupiah.format(total)}',
                style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.w800, color: deduction ? AppColors.danger : AppColors.ink),
              ),
            ],
          ),
        ],
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = slip;
    Widget chip(String t) => Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(color: AppColors.bg, borderRadius: BorderRadius.circular(20), border: Border.all(color: AppColors.border)),
      child: Text(t, style: GoogleFonts.plusJakartaSans(fontSize: 12.5, fontWeight: FontWeight.w600)),
    );
    final info = [
      if (s.joinDate != null) 'Join ${fmtIsoDate(s.joinDate)}',
      if (s.bankAccount.isNotEmpty) 'Rek. ${[s.bankName, s.bankAccount].where((x) => x.isNotEmpty).join(' ')}',
    ];
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(s.userName, style: GoogleFonts.plusJakartaSans(fontSize: 18, fontWeight: FontWeight.w800)),
          Text(
            [
              if (s.position.isNotEmpty) s.position,
              kSchemeLabels[s.scheme] ?? s.scheme,
              ?outlet,
            ].join(' • '),
            style: GoogleFonts.plusJakartaSans(fontSize: 13, color: AppColors.muted),
          ),
          if (period != null) ...[
            const SizedBox(height: 2),
            Text(tr('Periode {0}', [period]), style: GoogleFonts.plusJakartaSans(fontSize: 13, color: AppColors.muted)),
          ],
          if (info.isNotEmpty)
            Text(info.join(' • '), style: GoogleFonts.plusJakartaSans(fontSize: 13, color: AppColors.muted)),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              chip(tr('{0} hari hadir', [s.days])),
              chip(durationText(s.minutes)),
              if (s.lateCount > 0) chip(tr('{0}× terlambat', [s.lateCount])),
              if (s.leaveDays > 0) chip(tr('{0} hari izin', [s.leaveDays])),
              if (s.sickDays > 0) chip(tr('{0} hari sakit', [s.sickDays])),
              if (s.alphaDays > 0) chip(tr('{0} hari alpa', [s.alphaDays])),
              if (s.anomalyCount > 0) chip(tr('{0}× absen di luar jam kerja', [s.anomalyCount])),
              if (s.overtimeMinutes > 0) chip(tr('Lembur {0}', [durationText(s.overtimeMinutes)])),
            ],
          ),
          for (final k in const ['hak', 'benefit', 'deduction'])
            if (k != 'hak' || s.lines.any((l) => l.section == 'hak')) ...[
              const SizedBox(height: 18),
              _section(k, [for (final l in s.lines) if (l.section == k) l]),
            ],
          const SizedBox(height: 18),
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(color: AppColors.primarySoft, borderRadius: BorderRadius.circular(14)),
            child: Row(
              children: [
                Expanded(
                  child: Text(tr('Gaji diterima'), style: GoogleFonts.plusJakartaSans(fontSize: 15, fontWeight: FontWeight.w700)),
                ),
                Text(
                  rupiah.format(s.net),
                  style: GoogleFonts.plusJakartaSans(fontSize: 22, fontWeight: FontWeight.w800, color: AppColors.primary),
                ),
              ],
            ),
          ),
          if (s.note.isNotEmpty) ...[
            const SizedBox(height: 12),
            Text(tr('Catatan: {0}', [s.note]), style: GoogleFonts.plusJakartaSans(fontSize: 13, color: AppColors.muted)),
          ],
        ],
      ),
    );
  }
}

/// Bagikan / simpan satu slip gaji sebagai PDF.
Future<void> sharePayslipPdf(Payslip s, {String? period, String? outlet}) =>
    sharePayslipsPdf([s], period: period, outlet: outlet, periodStart: s.periodStart);

/// "2026-07-01" -> "01/Juli/2026" (seperti slip kertas)
String _joinText(String? iso) {
  final d = DateTime.tryParse(iso ?? '');
  if (d == null) return '-';
  return DateFormat('dd/MMMM/y').format(d); // ikut bahasa aplikasi
}

/// PDF slip gaji (satu halaman A4 per karyawan), tata letak seperti slip kertas klien:
/// judul rahasia, data karyawan, tabel Hak / Benefit / Potongan, total diterima.
Future<void> sharePayslipsPdf(
  List<Payslip> slips, {
  String? period,
  String? outlet,
  String? periodStart,
}) async {
  final doc = pw.Document();
  String rp(int v) => rupiah.format(v).replaceAll(' ', '');
  const green = PdfColor.fromInt(0xFFB6D7A8);
  const blue = PdfColor.fromInt(0xFFA4C2F4);
  const yellow = PdfColor.fromInt(0xFFFFFF00);
  const lime = PdfColor.fromInt(0xFF00FF00);
  const red = PdfColor.fromInt(0xFFD32F2F);
  final b = pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 9);
  const n = pw.TextStyle(fontSize: 9);

  pw.Widget cell(String t, {pw.TextStyle? style, pw.TextAlign align = pw.TextAlign.left, PdfColor? bg}) =>
      pw.Container(
        color: bg,
        padding: const pw.EdgeInsets.symmetric(horizontal: 4, vertical: 3),
        child: pw.Text(t, style: style ?? n, textAlign: align),
      );

  for (final s in slips) {
    final rows = <pw.TableRow>[
      pw.TableRow(
        decoration: const pw.BoxDecoration(color: blue),
        children: [
          cell('ITEM', style: b, align: pw.TextAlign.center),
          cell(tr('DETAIL/KETERANGAN'), style: b, align: pw.TextAlign.center),
          cell('', style: b),
          cell('TOTAL', style: b, align: pw.TextAlign.center),
        ],
      ),
    ];
    var no = 0;
    for (final k in const ['hak', 'benefit', 'deduction']) {
      final lines = [for (final l in s.lines) if (l.section == k) l];
      if (lines.isEmpty && k == 'hak') continue;
      rows.add(
        pw.TableRow(
          decoration: const pw.BoxDecoration(color: blue),
          children: [cell(kSectionTitles[k]!.toUpperCase(), style: b), cell(''), cell(''), cell('')],
        ),
      );
      for (final l in lines) {
        no++;
        final ded = k == 'deduction';
        rows.add(
          pw.TableRow(
            children: [
              cell('$no. ${l.label.toUpperCase()}'),
              cell(lineDetail(l).isEmpty ? '-' : lineDetail(l).toUpperCase(), style: b),
              cell(l.rate != null ? rp(l.rate!) : '', style: b, align: pw.TextAlign.right),
              cell(
                rp(l.amount),
                style: ded ? pw.TextStyle(fontSize: 9, fontWeight: pw.FontWeight.bold, color: red) : b,
                align: pw.TextAlign.right,
              ),
            ],
          ),
        );
      }
    }
    rows.add(
      pw.TableRow(
        children: [
          cell(tr('TOTAL GAJI DITERIMA'), style: pw.TextStyle(fontSize: 11, fontWeight: pw.FontWeight.bold), bg: yellow),
          cell('', bg: yellow),
          cell('', bg: yellow),
          cell(rp(s.net), style: pw.TextStyle(fontSize: 11, fontWeight: pw.FontWeight.bold),
              align: pw.TextAlign.right, bg: lime),
        ],
      ),
    );

    pw.Widget info(String k, String v) => pw.Padding(
      padding: const pw.EdgeInsets.symmetric(vertical: 2),
      child: pw.Row(children: [pw.SizedBox(width: 110, child: pw.Text(k, style: b)), pw.Text(v, style: b)]),
    );

    doc.addPage(
      pw.Page(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.fromLTRB(40, 40, 40, 40),
        build: (_) => pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.stretch,
          children: [
            pw.Container(
              color: green,
              padding: const pw.EdgeInsets.symmetric(vertical: 8),
              alignment: pw.Alignment.center,
              child: pw.Text(tr('DOKUMEN PRIBADI DAN RAHASIA'),
                  style: pw.TextStyle(fontSize: 12, fontWeight: pw.FontWeight.bold)),
            ),
            pw.SizedBox(height: 14),
            info(tr('SLIP GAJI'), (outlet ?? '').toUpperCase()),
            info(tr('PERIODE :'), (period ?? '').toUpperCase()),
            pw.SizedBox(height: 12),
            info(tr('NAMA'), s.userName.toUpperCase()),
            info(tr('JABATAN'), s.position.isEmpty ? '-' : s.position.toUpperCase()),
            info(tr('TANGGAL JOIN'), _joinText(s.joinDate)),
            info(tr('NO REKENING'),
                s.bankAccount.isEmpty ? '-' : [s.bankName, s.bankAccount].where((x) => x.isNotEmpty).join(' ').toUpperCase()),
            pw.SizedBox(height: 14),
            pw.Table(
              border: pw.TableBorder.all(width: .6),
              columnWidths: const {
                0: pw.FlexColumnWidth(3.6),
                1: pw.FlexColumnWidth(2.6),
                2: pw.FlexColumnWidth(1.4),
                3: pw.FlexColumnWidth(2.6),
              },
              children: rows,
            ),
            pw.SizedBox(height: 10),
            pw.Text(
              [
                tr('Kehadiran: {0} hari hadir', [s.days]),
                if (s.lateCount > 0) tr('{0}x terlambat', [s.lateCount]),
                if (s.leaveDays > 0) tr('{0} hari izin', [s.leaveDays]),
                if (s.sickDays > 0) tr('{0} hari sakit', [s.sickDays]),
                if (s.alphaDays > 0) tr('{0} hari alpa', [s.alphaDays]),
                if (s.overtimeMinutes > 0) tr('lembur {0}', [durationText(s.overtimeMinutes)]),
              ].join(', '),
              style: const pw.TextStyle(fontSize: 8.5, color: PdfColors.grey700),
            ),
            if (s.note.isNotEmpty) ...[
              pw.SizedBox(height: 6),
              pw.Text(tr('Catatan: {0}', [s.note]), style: n),
            ],
          ],
        ),
      ),
    );
  }
  String safe(String x) => x.replaceAll(RegExp(r'[^A-Za-z0-9]+'), '-');
  final tag = periodStart ?? slips.first.periodStart ?? slips.first.runId;
  final name = slips.length == 1
      ? 'slip-gaji-${safe(slips.first.userName)}-$tag.pdf'
      : 'slip-gaji-${safe(outlet ?? 'outlet')}-$tag.pdf';
  await Printing.sharePdf(bytes: await doc.save(), filename: name);
}
