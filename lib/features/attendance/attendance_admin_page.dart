import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';
import 'package:rms_yow/features/attendance/outlet_schedule_page.dart';

import '../../core/api/api_client.dart';
import '../../core/api/api_exception.dart';
import '../../core/format.dart';
import '../../core/reason_dialog.dart';
import '../../core/theme/app_colors.dart';
import '../../core/ui/ui_kit.dart';
import '../auth/auth_providers.dart';
import '../export/xlsx_writer.dart';
import '../export/export_service.dart';
import '../export/period_chips.dart';
import 'attendance_models.dart';
import 'package:rms_yow/core/ui/motion.dart';
import 'package:rms_yow/shell/app_bar.dart';
import 'package:rms_yow/core/l10n/l10n.dart';

class _SummaryRow {
  _SummaryRow.fromJson(Map<String, dynamic> m)
    : userId = m['user_id'] as String,
      userName = m['user_name'] as String? ?? '',
      records = (m['records'] as num?)?.toInt() ?? 0,
      minutes = (m['minutes'] as num?)?.toInt() ?? 0,
      openCount = (m['open_count'] as num?)?.toInt() ?? 0,
      lateCount = (m['late_count'] as num?)?.toInt() ?? 0,
      lateMinutes = (m['late_minutes'] as num?)?.toInt() ?? 0,
      earlyOutCount = (m['early_out_count'] as num?)?.toInt() ?? 0,
      overtimeMinutes = (m['overtime_minutes'] as num?)?.toInt() ?? 0;

  final String userId;
  final String userName;
  final int records;
  final int minutes;
  final int openCount;
  final int lateCount;
  final int lateMinutes;
  final int earlyOutCount;
  final int overtimeMinutes;
}

String _statusLabel(String s) => switch (s) {
  'ok' => 'OK',
  'suspicious' => tr('Mencurigakan'),
  _ => tr('Belum ditinjau'),
};

Tone _reviewTone(String s) => switch (s) {
  'ok' => Tone.success,
  'suspicious' => Tone.danger,
  _ => Tone.neutral,
};

String _initials(String name) {
  final p = name
      .trim()
      .split(RegExp(r'\s+'))
      .where((e) => e.isNotEmpty)
      .toList();
  if (p.isEmpty) return '?';
  return (p.first[0] + (p.length > 1 ? p.last[0] : '')).toUpperCase();
}

class AttendanceAdminPage extends ConsumerStatefulWidget {
  const AttendanceAdminPage({super.key});
  @override
  ConsumerState<AttendanceAdminPage> createState() =>
      _AttendanceAdminPageState();
}

class _AttendanceAdminPageState extends ConsumerState<AttendanceAdminPage> {
  static const _page = 100;
  static DateFormat get _hm => DateFormat('HH:mm');
  static DateFormat get _day => DateFormat('EEE, d MMM');
  static DateFormat get _ymd => DateFormat('yyyy-MM-dd');
  static DateFormat get _stamp => DateFormat('yyyyMMdd');

  DateTimeRange _range = PeriodChips.thisMonth();
  String? _status; // null | pending | ok | suspicious
  List<AttendanceRecord> _items = [];
  List<_SummaryRow> _summary = [];
  bool _loading = true;
  bool _loadingMore = false;
  bool _hasMore = false;
  Object? _error;
  String? _selectedId; // layar lebar: catatan yang dibuka di panel kanan

  @override
  void initState() {
    super.initState();
    Future.microtask(_reload);
  }

  int get _since => _range.start.millisecondsSinceEpoch;
  int get _until => DateTime(
    _range.end.year,
    _range.end.month,
    _range.end.day + 1,
  ).millisecondsSinceEpoch;

  Map<String, dynamic> _base() {
    final outlet = ref.read(activeOutletIdProvider);
    return {'since': _since, 'until': _until, 'outlet_id': ?outlet};
  }

  List<AttendanceRecord> _parse(dynamic data) => [
    for (final m in data as List<dynamic>)
      AttendanceRecord.fromJson(m as Map<String, dynamic>),
  ];

  void _toast(String m) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));
  }

  Future<void> _reload() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final api = ref.read(apiClientProvider);
      final results = await Future.wait<dynamic>([
        api.get(
          '/attendance',
          query: {
            ..._base(),
            if (_status != null) 'review_status': _status,
            'limit': _page,
            'offset': 0,
          },
        ),
        api.get('/attendance/summary', query: _base()),
      ]);
      final list = _parse(results[0]);
      final sum = [
        for (final m in results[1] as List<dynamic>)
          _SummaryRow.fromJson(m as Map<String, dynamic>),
      ];
      if (!mounted) return;
      setState(() {
        _items = list;
        _hasMore = list.length == _page;
        _summary = sum;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e;
        _loading = false;
      });
    }
  }

  Future<void> _more() async {
    if (_loadingMore) return;
    setState(() {
      _loadingMore = true;
    });
    try {
      final data = await ref
          .read(apiClientProvider)
          .get(
            '/attendance',
            query: {
              ..._base(),
              if (_status != null) 'review_status': _status,
              'limit': _page,
              'offset': _items.length,
            },
          );
      final more = _parse(data);
      if (!mounted) return;
      setState(() {
        _items = [..._items, ...more];
        _hasMore = more.length == _page;
        _loadingMore = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loadingMore = false;
      });
      _toast(errorText(e));
    }
  }

  Future<void> _run(Future<dynamic> Function() job, {String? ok}) async {
    try {
      await job();
      if (ok != null) _toast(ok);
      await _reload();
    } catch (e) {
      _toast(errorText(e));
    }
  }

  // ---------- aksi ----------

  Future<void> _review(AttendanceRecord r, String status) async {
    var note = '';
    if (status == 'suspicious') {
      final reason = await askReason(context, tr('Alasan menandai mencurigakan'));
      if (reason == null) return;
      note = reason;
    }
    await _run(
      () => ref
          .read(apiClientProvider)
          .request(
            'PATCH',
            '/attendance/${r.id}/review',
            data: {'status': status, 'note': note},
          ),
      ok: tr('Tinjauan disimpan'),
    );
  }

  Widget _timeTile(
    IconData icon,
    String label,
    String value,
    VoidCallback onTap,
  ) => InkWell(
    borderRadius: BorderRadius.circular(12),
    onTap: onTap,
    child: Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.bg,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.border),
      ),
      child: Row(
        children: [
          Icon(icon, size: 20, color: AppColors.primary),
          const SizedBox(width: 10),
          Text(
            label,
            style: GoogleFonts.plusJakartaSans(fontSize: 13.5, color: AppColors.muted),
          ),
          const Spacer(),
          Text(
            value,
            style: GoogleFonts.plusJakartaSans(fontSize: 15, fontWeight: FontWeight.w700),
          ),
          const SizedBox(width: 6),
          Icon(Icons.edit_outlined, size: 16, color: AppColors.muted),
        ],
      ),
    ),
  );

  /// Pilih tanggal lalu jam (absen bisa melewati tengah malam / beberapa hari).
  Future<DateTime?> _pickDateTime(BuildContext ctx, DateTime initial) async {
    final d = await showDatePicker(
      context: ctx,
      initialDate: initial,
      firstDate: initial.subtract(const Duration(days: 60)),
      lastDate: DateTime.now(),
    );
    if (d == null || !ctx.mounted) return null;
    final t = await showTimePicker(
      context: ctx,
      initialTime: TimeOfDay.fromDateTime(initial),
    );
    if (t == null) return null;
    return DateTime(d.year, d.month, d.day, t.hour, t.minute);
  }

  Future<void> _correct(AttendanceRecord r) async {
    final fmt = DateFormat('EEE, d MMM • HH:mm');
    var inAt = DateTime.fromMillisecondsSinceEpoch(r.clockInAt);
    DateTime? outAt = r.clockOutAt == null
        ? null
        : DateTime.fromMillisecondsSinceEpoch(r.clockOutAt!);

    final ok = await showAppDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) {
          final out = outAt;
          final valid = out == null || out.isAfter(inAt);
          final mins = out == null ? null : out.difference(inAt).inMinutes;
          return AlertDialog(
            title: Text(tr('Koreksi {0}', [r.userName])),
            content: SizedBox(width: 420, child: SingleChildScrollView(
              // HP kecil / keyboard terbuka: isi dialog bisa digulir, tidak overflow
              child: SizedBox(
                width: 400,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _timeTile(Icons.login, tr('Masuk'), fmt.format(inAt), () async {
                      final v = await _pickDateTime(ctx, inAt);
                      if (v != null) setS(() => inAt = v);
                    }),
                    const SizedBox(height: 8),
                    _timeTile(
                      Icons.logout,
                      tr('Pulang'),
                      out == null ? tr('belum diisi') : fmt.format(out),
                      () async {
                        final v = await _pickDateTime(ctx, out ?? inAt);
                        if (v != null) setS(() => outAt = v);
                      },
                    ),
                    const SizedBox(height: 12),
                    Text(
                      !valid
                          ? tr('Waktu pulang harus setelah waktu masuk.')
                          : mins == null
                          ? tr('Belum ada waktu pulang.')
                          : tr('Durasi kerja: {0}', [durationText(mins)]),
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w600,
                        color: valid ? AppColors.ink : AppColors.danger,
                      ),
                    ),
                  ],
                ),
              ),
            )),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: Text(tr('Batal')),
              ),
              FilledButton(
                onPressed: valid ? () => Navigator.pop(ctx, true) : null,
                child: Text(tr('Lanjut')),
              ),
            ],
          );
        },
      ),
    );
    if (ok != true || !mounted) return;
    final reason = await askReason(context, tr('Alasan koreksi'));
    if (reason == null) return;

    final body = <String, dynamic>{'reason': reason};
    if (inAt.millisecondsSinceEpoch != r.clockInAt) {
      body['clock_in_at'] = inAt.millisecondsSinceEpoch;
    }
    final out = outAt;
    if (out != null && out.millisecondsSinceEpoch != r.clockOutAt) {
      body['clock_out_at'] = out.millisecondsSinceEpoch;
    }
    if (body.length == 1) {
      _toast(tr('Tidak ada perubahan'));
      return;
    }
    await _run(
      () => ref
          .read(apiClientProvider)
          .request('PATCH', '/attendance/${r.id}', data: body),
      ok: tr('Koreksi disimpan'),
    );
  }

  /// Setujui jam lebih: menit yang disetujui + nominal bonus (jadi "Bonus lembur" di slip gaji).
  Future<void> _approveOvertime(AttendanceRecord r) async {
    // tarif lembur outlet (Penggajian -> Aturan terlambat & lembur); gagal = isi manual
    Map? rule;
    try {
      rule = await ref.read(apiClientProvider).get('/attendance/overtime-rule/${r.outletId}') as Map?;
    } catch (_) {}
    int suggest(int mins) {
      final rate = (rule?['rate_per_hour'] as num?)?.toInt() ?? 0;
      final minM = (rule?['min_minutes'] as num?)?.toInt() ?? 30;
      final block = (rule?['block_minutes'] as num?)?.toInt() ?? 30;
      if (rate <= 0 || mins <= 0 || mins < minM) return 0;
      return (rate * (mins ~/ block * block) / 60).round();
    }
    if (!mounted) return;
    final approved = r.overtimeStatus == 'approved';
    final initMin = approved ? r.overtimeApprovedMin : r.overtimeMin;
    final minC = TextEditingController(text: initMin > 0 ? '$initMin' : '');
    final bonusC = TextEditingController(
      text: approved && (r.overtimeBonus ?? 0) > 0 ? rupiahInput(r.overtimeBonus!) : '',
    );
    final noteC = TextEditingController(text: approved ? r.overtimeNote : '');
    final ok = await showAppDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) {
          final mins = int.tryParse(minC.text.trim()) ?? 0;
          final worked = r.minutes ?? 0;
          final err = mins <= 0
              ? tr('Isi menit lembur yang disetujui')
              : (mins > worked ? tr('Melebihi lama kerja ({0})', [durationText(worked)]) : null);
          return AlertDialog(
            title: Text(tr('Setujui lembur {0}', [r.userName])),
            content: SizedBox(width: 420, child: SingleChildScrollView(
              // HP kecil / keyboard terbuka: isi dialog bisa digulir, tidak overflow
              child: SizedBox(
                width: 400,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      r.overtimeMin > 0
                          ? tr('Terhitung lembur {0} dari jadwal pulang. Anda bisa menyetujui sebagian saja.', [durationText(r.overtimeMin)])
                          : tr('Tidak ada lembur terhitung dari jadwal. Isi menit lembur secara manual.'),
                      style: GoogleFonts.plusJakartaSans(fontSize: 13, color: AppColors.muted, height: 1.4),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: minC,
                      keyboardType: TextInputType.number,
                      onChanged: (_) => setS(() {}),
                      decoration: InputDecoration(
                        labelText: tr('Menit lembur disetujui'),
                        suffixText: tr('menit'),
                        helperText: mins > 0 ? '= ${durationText(mins)}' : null,
                        errorText: minC.text.isEmpty ? null : err,
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: bonusC,
                      keyboardType: TextInputType.number,
                      inputFormatters: const [ThousandsInputFormatter()],
                      onChanged: (_) => setS(() {}),
                      decoration: InputDecoration(
                        labelText: tr('Bonus lembur'),
                        prefixText: tr('Rp '),
                        helperMaxLines: 3,
                        helperText: ((rule?['rate_per_hour'] as num?) ?? 0) > 0
                            ? tr('Kosongkan = otomatis {0} (tarif {1}/jam). Masuk ke slip gaji bila "Bonus lembur" karyawan aktif.', [
                                rupiah.format(suggest(mins)),
                                rupiah.format((rule?['rate_per_hour'] as num).toInt()),
                              ])
                            : tr('Tarif lembur belum diatur (Penggajian → Aturan terlambat & lembur). Masuk ke slip gaji bila "Bonus lembur" karyawan aktif.'),
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: noteC,
                      maxLength: 255,
                      decoration: InputDecoration(labelText: tr('Catatan (opsional)')),
                    ),
                  ],
                ),
              ),
            )),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(tr('Batal'))),
              FilledButton(
                onPressed: err == null ? () => Navigator.pop(ctx, true) : null,
                child: Text(tr('Setujui')),
              ),
            ],
          );
        },
      ),
    );
    final mins = int.tryParse(minC.text.trim()) ?? 0;
    // kosong = server menghitung dari tarif lembur outlet
    final bonus = int.tryParse(bonusC.text.replaceAll(RegExp(r'[^0-9]'), ''));
    final note = noteC.text.trim();
    disposeAfterClose([minC, bonusC, noteC]);
    if (ok != true) return;
    await _run(
      () => ref.read(apiClientProvider).request(
        'PATCH',
        '/attendance/${r.id}/overtime',
        data: {'approve': true, 'minutes': mins, 'bonus': bonus, 'note': note},
      ),
      ok: tr('Lembur disetujui'),
    );
  }

  Future<void> _decideOvertime(AttendanceRecord r, bool? approve) async {
    var note = '';
    if (approve == false) {
      final reason = await askReason(context, tr('Alasan menolak lembur'));
      if (reason == null) return;
      note = reason;
    }
    await _run(
      () => ref.read(apiClientProvider).request(
        'PATCH',
        '/attendance/${r.id}/overtime',
        data: {'approve': approve, 'note': note},
      ),
      ok: approve == false ? tr('Lembur ditolak') : tr('Keputusan lembur dibatalkan'),
    );
  }

  Future<void> _handle(AttendanceRecord r, String action) async {
    switch (action) {
      case 'correct':
        await _correct(r);
      case 'ot_approve':
        await _approveOvertime(r);
      case 'ot_reject':
        await _decideOvertime(r, false);
      case 'ot_reset':
        await _decideOvertime(r, null);
      default:
        await _review(r, action);
    }
  }

  Future<void> _openSheet(AttendanceRecord r) async {
    final action = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.88,
        maxChildSize: 0.95,
        builder: (_, sc) => ListView(
          controller: sc,
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
          children: _detailChildren(r, (a) => Navigator.pop(ctx, a)),
        ),
      ),
    );
    if (action == null || !mounted) return;
    await _handle(r, action);
  }

  // ---------- ekspor ----------

  Future<void> _export(bool summary) async {
    try {
      final api = ref.read(apiClientProvider);
      final List<List<Object?>> rows;
      if (summary) {
        rows = [
          [
            tr('Karyawan'),
            tr('Jumlah catatan'),
            tr('Total jam'),
            tr('Belum pulang'),
            tr('Terlambat (kali)'),
            tr('Terlambat (menit)'),
            tr('Pulang cepat (kali)'),
            tr('Lembur (menit)'),
          ],
          for (final s in _summary)
            [
              s.userName,
              s.records,
              double.parse((s.minutes / 60).toStringAsFixed(2)),
              s.openCount,
              s.lateCount,
              s.lateMinutes,
              s.earlyOutCount,
              s.overtimeMinutes,
            ],
        ];
      } else {
        final all = <AttendanceRecord>[];
        for (var offset = 0; offset < 5000; offset += 500) {
          final page = _parse(
            await api.get(
              '/attendance',
              query: {
                ..._base(),
                if (_status != null) 'review_status': _status,
                'limit': 500,
                'offset': offset,
              },
            ),
          );
          all.addAll(page);
          if (page.length < 500) break;
        }
        rows = [
          [
            'Karyawan',
            'Tanggal',
            'Masuk',
            'Pulang',
            tr('Durasi (jam)'),
            'Jarak masuk (m)',
            'Jarak pulang (m)',
            'Tanda',
            'Status tinjauan',
            'Catatan tinjauan',
            tr('Dikoreksi'),
            'Sumber',
            'Jadwal masuk',
            tr('Terlambat (menit)'),
            'Jadwal pulang',
            tr('Pulang cepat (menit)'),
            tr('Lembur (menit)'),
          ],
          for (final r in all)
            [
              r.userName,
              _ymd.format(DateTime.fromMillisecondsSinceEpoch(r.clockInAt)),
              _hm.format(DateTime.fromMillisecondsSinceEpoch(r.clockInAt)),
              r.clockOutAt == null
                  ? ''
                  : _hm.format(
                      DateTime.fromMillisecondsSinceEpoch(r.clockOutAt!),
                    ),
              r.minutes == null
                  ? null
                  : double.parse((r.minutes! / 60).toStringAsFixed(2)),
              r.inDistanceM,
              r.outDistanceM,
              [...r.inFlags, ...r.outFlags].join(', '),
              r.reviewStatus,
              r.reviewNote,
              r.edited ? 'ya' : 'tidak',
              r.viaKiosk ? 'kiosk' : 'HP sendiri',
              r.schedInAt == null
                  ? ''
                  : _hm.format(
                      DateTime.fromMillisecondsSinceEpoch(r.schedInAt!),
                    ),
              r.lateMin,
              r.schedOutAt == null
                  ? ''
                  : _hm.format(
                      DateTime.fromMillisecondsSinceEpoch(r.schedOutAt!),
                    ),
              r.earlyOutMin,
              r.overtimeMin,
            ],
        ];
      }
      if (rows.length <= 1) {
        _toast(tr('Tidak ada data pada periode ini'));
        return;
      }
      await shareBytes(
        'rms_absensi_${summary ? 'rekap_' : ''}${_stamp.format(_range.start)}_${_stamp.format(_range.end)}.xlsx',
        'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
        buildXlsx([XlsxSheet(summary ? 'Rekap absensi' : 'Absensi', rows)], headerArgb: AppColors.primaryHex),
      );
    } catch (e) {
      _toast(errorText(e));
    }
  }

  // ---------- tampilan ----------

  Widget _errorView() => Center(
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(errorText(_error!)),
        const SizedBox(height: 12),
        FilledButton(onPressed: _reload, child: Text(tr('Coba lagi'))),
      ],
    ),
  );

  Widget _info(String k, String v, {Color? color}) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 4),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 100,
          child: Text(
            k,
            style: GoogleFonts.plusJakartaSans(fontSize: 13, color: AppColors.muted),
          ),
        ),
        Expanded(
          child: Text(
            v,
            style: GoogleFonts.plusJakartaSans(
              fontSize: 13.5,
              fontWeight: FontWeight.w600,
              color: color ?? AppColors.ink,
            ),
          ),
        ),
      ],
    ),
  );

  List<Widget> _detailChildren(
    AttendanceRecord r,
    ValueChanged<String> onAction,
  ) {
    final inDt = DateTime.fromMillisecondsSinceEpoch(r.clockInAt);
    final outDt = r.clockOutAt == null
        ? null
        : DateTime.fromMillisecondsSinceEpoch(r.clockOutAt!);
    final flags = [
      ...r.inFlags,
      ...r.outFlags,
    ].map((f) => f == 'late_sync' ? tr('dikirim terlambat') : f).join(', ');
    return [
      Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: AppColors.surface,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: AppColors.border),
        ),
        child: Row(
          children: [
            CircleAvatar(
              radius: 24,
              backgroundColor: AppColors.primary,
              child: Text(
                _initials(r.userName),
                style: GoogleFonts.plusJakartaSans(
                  fontSize: 15,
                  fontWeight: FontWeight.w800,
                  color: Colors.white,
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    r.userName,
                    style: GoogleFonts.plusJakartaSans(
                      fontSize: 17,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  Text(
                    DateFormat('EEEE, d MMM yyyy').format(inDt),
                    style: GoogleFonts.plusJakartaSans(
                      fontSize: 13,
                      color: AppColors.muted,
                    ),
                  ),
                ],
              ),
            ),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                StatusPill(
                  _statusLabel(r.reviewStatus),
                  tone: _reviewTone(r.reviewStatus),
                ),
                if (r.stale) ...[
                  const SizedBox(height: 4),
                  StatusPill(tr('Lupa pulang'), tone: Tone.danger),
                ],
              ],
            ),
          ],
        ),
      ),
      const SizedBox(height: 12),
      SectionCard(
        title: tr('Foto verifikasi'),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: _PhotoBox(
                recordId: r.id,
                kind: 'in',
                available: r.hasInPhoto,
                label: tr('Masuk {0}', [_hm.format(inDt)]),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: _PhotoBox(
                recordId: r.id,
                kind: 'out',
                available: r.hasOutPhoto,
                label: outDt == null ? tr('Pulang') : tr('Pulang {0}', [_hm.format(outDt)]),
              ),
            ),
          ],
        ),
      ),
      const SizedBox(height: 12),
      SectionCard(
        title: tr('Rincian'),
        child: Column(
          children: [
            if (r.minutes != null) _info(tr('Durasi'), durationText(r.minutes!)),
            if (r.schedInAt != null)
              _info(
                tr('Jadwal'),
                '${_hm.format(DateTime.fromMillisecondsSinceEpoch(r.schedInAt!))}'
                    ' - ${r.schedOutAt == null ? '...' : _hm.format(DateTime.fromMillisecondsSinceEpoch(r.schedOutAt!))}',
              ),
            if (r.inStatus != null)
              _info(
                tr('Masuk'),
                punctualityText(r, out: false) ?? '-',
                color: r.inStatus == 'late' ? AppColors.danger : null,
              ),
            if (r.outStatus != null)
              _info(
                tr('Pulang'),
                punctualityText(r, out: true) ?? '-',
                color: r.outStatus == 'early' ? AppColors.danger : null,
              ),
            _info(
              tr('Jarak masuk'),
              r.inDistanceM == null
                  ? '-'
                  : tr('±{0} m dari titik outlet', [r.inDistanceM]),
            ),
            if (r.outDistanceM != null)
              _info(tr('Jarak pulang'), tr('±{0} m dari titik outlet', [r.outDistanceM])),
            if (flags.isNotEmpty) _info(tr('Tanda'), flags),
            if (r.stale)
              _info(
                tr('Peringatan'),
                tr('Belum absen pulang lebih dari 16 jam'),
                color: AppColors.danger,
              ),
            if (r.edited) _info(tr('Riwayat'), tr('Pernah dikoreksi manager')),
            if (r.viaKiosk) _info(tr('Sumber'), tr('Tablet kiosk (absen bersama)')),
            if (r.overtimeStatus == 'approved')
              _info(
                tr('Lembur'),
                (r.overtimeBonus ?? 0) > 0
                    ? tr('Disetujui {0} • bonus {1}', [durationText(r.overtimeApprovedMin), rupiah.format(r.overtimeBonus ?? 0)])
                    : tr('Disetujui {0}', [durationText(r.overtimeApprovedMin)]),
                color: AppColors.success,
              )
            else if (r.overtimeStatus == 'rejected')
              _info(tr('Lembur'), tr('Ditolak'), color: AppColors.danger)
            else if (r.overtimeMin > 0)
              _info(tr('Lembur'), tr('Menunggu persetujuan')),
            if (r.overtimeStatus != null && r.overtimeNote.isNotEmpty)
              _info(tr('Catatan lembur'), r.overtimeNote),
            _info(tr('Tinjauan'), _statusLabel(r.reviewStatus)),
            if (r.reviewNote.isNotEmpty) _info(tr('Catatan'), r.reviewNote),
          ],
        ),
      ),
      const SizedBox(height: 12),
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          if (r.reviewStatus != 'ok')
            FilledButton.tonalIcon(
              icon: const Icon(Icons.check_circle_outline),
              label: Text(tr('Tandai OK')),
              onPressed: () => onAction('ok'),
            ),
          if (r.reviewStatus != 'suspicious')
            FilledButton.tonalIcon(
              style: FilledButton.styleFrom(foregroundColor: AppColors.danger),
              icon: const Icon(Icons.report_outlined),
              label: Text(tr('Mencurigakan')),
              onPressed: () => onAction('suspicious'),
            ),
          if (r.reviewStatus != 'pending')
            OutlinedButton(
              onPressed: () => onAction('pending'),
              child: Text(tr('Reset tinjauan')),
            ),
          OutlinedButton.icon(
            icon: const Icon(Icons.edit_outlined),
            label: Text(tr('Koreksi jam')),
            onPressed: () => onAction('correct'),
          ),
        ],
      ),
      if (r.clockOutAt != null) ...[
        const SizedBox(height: 16),
        Text(tr('Lembur'), style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.w700)),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            FilledButton.tonalIcon(
              icon: const Icon(Icons.more_time),
              label: Text(r.overtimeStatus == 'approved' ? tr('Ubah lembur') : tr('Setujui lembur')),
              onPressed: () => onAction('ot_approve'),
            ),
            if (r.overtimeStatus != 'rejected' && (r.overtimeMin > 0 || r.overtimeStatus == 'approved'))
              FilledButton.tonalIcon(
                style: FilledButton.styleFrom(foregroundColor: AppColors.danger),
                icon: const Icon(Icons.block),
                label: Text(tr('Tolak lembur')),
                onPressed: () => onAction('ot_reject'),
              ),
            if (r.overtimeStatus != null)
              OutlinedButton(
                onPressed: () => onAction('ot_reset'),
                child: Text(tr('Batalkan keputusan lembur')),
              ),
          ],
        ),
      ],
    ];
  }

  Widget _recordCard(
    AttendanceRecord r, {
    required bool selected,
    required VoidCallback onTap,
  }) {
    final inDt = DateTime.fromMillisecondsSinceEpoch(r.clockInAt);
    final outDt = r.clockOutAt == null
        ? null
        : DateTime.fromMillisecondsSinceEpoch(r.clockOutAt!);
    final late =
        r.inFlags.contains('late_sync') || r.outFlags.contains('late_sync');
    return Material(
      color: selected ? AppColors.primarySoft : AppColors.surface,
      borderRadius: BorderRadius.circular(14),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: r.stale
                  ? AppColors.danger
                  : (selected ? AppColors.primary : AppColors.border),
            ),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              CircleAvatar(
                radius: 20,
                backgroundColor: AppColors.primary,
                child: Text(
                  _initials(r.userName),
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 13,
                    fontWeight: FontWeight.w800,
                    color: Colors.white,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            r.userName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: GoogleFonts.plusJakartaSans(
                              fontSize: 14.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        StatusPill(
                          _statusLabel(r.reviewStatus),
                          tone: _reviewTone(r.reviewStatus),
                        ),
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${_day.format(inDt)} • ${_hm.format(inDt)} - ${outDt == null ? '...' : _hm.format(outDt)}'
                      '${r.minutes == null ? '' : ' • ${durationText(r.minutes!)}'}',
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 12.5,
                        color: AppColors.muted,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      children: [
                        if (r.stale)
                          StatusPill(
                            tr('Lupa absen pulang'),
                            tone: Tone.danger,
                          ),
                        if (r.edited)
                          StatusPill(tr('Dikoreksi'), tone: Tone.info),
                        if (r.viaKiosk) StatusPill(tr('Via kiosk')),
                        // di luar jam kerja: tinjau sebelum menerbitkan slip gaji
                        for (final a in r.anomalyLabels)
                          if (a != tr('Pulang sebelum jam kerja selesai'))
                            StatusPill(tr('Anomali: {0}', [a]), tone: Tone.danger),
                        if (r.inStatus == 'late')
                          StatusPill(
                            tr('Terlambat {0}', [minText(r.lateMin)]),
                            tone: Tone.warning,
                          ),
                        if (r.outStatus == 'early')
                          StatusPill(
                            tr('Pulang cepat {0}', [minText(r.earlyOutMin)]),
                            tone: Tone.warning,
                          ),
                        if (r.outStatus == 'overtime')
                          StatusPill(
                            tr('Lembur {0}', [minText(r.overtimeMin)]),
                            tone: Tone.info,
                          ),
                        if (late)
                          StatusPill(
                            tr('Dikirim terlambat'),
                            tone: Tone.warning,
                          ),
                        if (r.inDistanceM != null)
                          StatusPill(tr('Masuk ±{0} m', [r.inDistanceM])),
                        if (r.outDistanceM != null)
                          StatusPill(tr('Pulang ±{0} m', [r.outDistanceM])),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _recordsTab() {
    if (_loading) return const Center(child: AppLoader());
    if (_error != null) return _errorView();
    return LayoutBuilder(
      builder: (context, c) {
        final wide = c.maxWidth >= 900;
        final pending = _items.where((r) => r.reviewStatus == 'pending').length;
        final stale = _items.where((r) => r.stale).length;

        final listView = RefreshIndicator(
          onRefresh: _reload,
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.all(16),
            children: [
              AdaptiveGrid(
                minTileWidth: 120,
                maxColumns: 3,
                children: [
                  StatTile(
                    icon: Icons.fact_check_outlined,
                    label: tr('Catatan'),
                    value: '${_items.length}',
                  ),
                  StatTile(
                    icon: Icons.hourglass_top,
                    label: tr('Perlu ditinjau'),
                    value: '$pending',
                    tone: pending > 0 ? Tone.warning : Tone.success,
                  ),
                  StatTile(
                    icon: Icons.warning_amber_rounded,
                    label: tr('Lupa pulang'),
                    value: '$stale',
                    tone: stale > 0 ? Tone.danger : Tone.success,
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 4,
                children: [
                  for (final (label, value) in [
                    (tr('Semua'), null),
                    (tr('Perlu ditinjau'), 'pending'),
                    (tr('Mencurigakan'), 'suspicious'),
                    ('OK', 'ok'),
                  ])
                    ChoiceChip(
                      label: Text(label),
                      selected: _status == value,
                      onSelected: (_) {
                        setState(() {
                          _status = value;
                        });
                        _reload();
                      },
                    ),
                ],
              ),
              const SizedBox(height: 12),
              if (_items.isEmpty)
                EmptyState(
                  icon: Icons.fact_check_outlined,
                  title: tr('Tidak ada catatan pada periode ini'),
                ),
              for (final r in _items)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: _recordCard(
                    r,
                    selected: wide && r.id == _selectedId,
                    onTap: () {
                      if (wide) {
                        setState(() => _selectedId = r.id);
                      } else {
                        _openSheet(r);
                      }
                    },
                  ),
                ),
              if (_hasMore)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: OutlinedButton(
                    onPressed: _loadingMore ? null : _more,
                    child: Text(
                      _loadingMore ? tr('Memuat...') : tr('Muat lebih banyak'),
                    ),
                  ),
                ),
              const SizedBox(height: 24),
            ],
          ),
        );
        if (!wide) return listView;

        final sel = _items.where((r) => r.id == _selectedId).firstOrNull;
        return Row(
          children: [
            SizedBox(width: 460, child: listView),
            const VerticalDivider(width: 1),
            Expanded(
              child: sel == null
                  ? EmptyState(
                      icon: Icons.touch_app_outlined,
                      title: tr('Pilih catatan'),
                      message: tr('Foto dan rinciannya tampil di sini'),
                    )
                  : ListView(
                      key: ValueKey(sel.id),
                      padding: const EdgeInsets.all(16),
                      children: _detailChildren(sel, (a) => _handle(sel, a)),
                    ),
            ),
          ],
        );
      },
    );
  }

  Widget _summaryTab() {
    if (_loading) return const Center(child: AppLoader());
    if (_error != null) return _errorView();
    final totalMin = _summary.fold<int>(0, (s, e) => s + e.minutes);
    final openAll = _summary.fold<int>(0, (s, e) => s + e.openCount);
    final lateAll = _summary.fold<int>(0, (s, e) => s + e.lateCount);
    return RefreshIndicator(
      onRefresh: _reload,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(16),
        children: [
          AdaptiveGrid(
            minTileWidth: 150,
            maxColumns: 3,
            children: [
              StatTile(
                icon: Icons.groups_outlined,
                label: tr('Karyawan'),
                value: '${_summary.length}',
              ),
              StatTile(
                icon: Icons.schedule,
                label: tr('Total jam kerja'),
                value: durationText(totalMin),
                tone: Tone.success,
              ),
              StatTile(
                icon: Icons.warning_amber_rounded,
                label: tr('Belum pulang'),
                value: '$openAll',
                tone: openAll > 0 ? Tone.danger : Tone.success,
              ),
              StatTile(
                icon: Icons.alarm,
                label: tr('Terlambat'),
                value: '$lateAll',
                tone: lateAll > 0 ? Tone.warning : Tone.success,
              ),
            ],
          ),
          const SizedBox(height: 12),
          if (_summary.isEmpty)
            EmptyState(
              icon: Icons.groups_outlined,
              title: tr('Belum ada absensi pada periode ini'),
            )
          else
            AdaptiveGrid(
              minTileWidth: 340,
              maxColumns: 3,
              children: [
                for (final s in _summary)
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: AppColors.surface,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: AppColors.border),
                    ),
                    child: Row(
                      children: [
                        CircleAvatar(
                          radius: 20,
                          backgroundColor: AppColors.primary,
                          child: Text(
                            _initials(s.userName),
                            style: GoogleFonts.plusJakartaSans(
                              fontSize: 13,
                              fontWeight: FontWeight.w800,
                              color: Colors.white,
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                s.userName,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: GoogleFonts.plusJakartaSans(
                                  fontSize: 14.5,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              Text(
                                tr('{0} catatan', [s.records]),
                                style: GoogleFonts.plusJakartaSans(
                                  fontSize: 12.5,
                                  color: AppColors.muted,
                                ),
                              ),
                              Padding(
                                padding: const EdgeInsets.only(top: 4),
                                child: Wrap(
                                  spacing: 6,
                                  runSpacing: 4,
                                  children: [
                                    if (s.openCount > 0)
                                      StatusPill(
                                        tr('{0} belum pulang', [s.openCount]),
                                        tone: Tone.danger,
                                      ),
                                    if (s.lateCount > 0)
                                      StatusPill(
                                        tr('Terlambat {0}× • {1}', [s.lateCount, minText(s.lateMinutes)]),
                                        tone: Tone.warning,
                                      ),
                                    if (s.earlyOutCount > 0)
                                      StatusPill(
                                        tr('Pulang cepat {0}×', [s.earlyOutCount]),
                                        tone: Tone.warning,
                                      ),
                                    if (s.overtimeMinutes > 0)
                                      StatusPill(
                                        tr('Lembur {0}', [minText(s.overtimeMinutes)]),
                                        tone: Tone.info,
                                      ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                        Text(
                          durationText(s.minutes),
                          style: GoogleFonts.plusJakartaSans(
                            fontSize: 16,
                            fontWeight: FontWeight.w800,
                            color: AppColors.primary,
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final outlet = ref.watch(activeOutletProvider);
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: RmsAppBar(
          title: Text(outlet == null ? tr('Absensi') : '${tr('Absensi')} • ${outlet.name}'),
          pageActions: [
            if (ref.watch(appUserProvider).value?.can('attendance.schedule') ?? false) PageAction(
              icon: Icons.calendar_month_outlined,
              label: tr('Jadwal buka-tutup'),
              shortLabel: tr('Jadwal'),
              onPressed: () {
                  final id = ref.read(activeOutletIdProvider);
                  if (id == null) return;
                  Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => OutletSchedulePage(
                        outletId: id,
                        outletName: outlet?.name ?? '',
                      ),
                    ),
                  );
                },
            ),
            PageAction(
              icon: Icons.ios_share,
              label: tr('Ekspor Excel'),
              shortLabel: tr('Ekspor'),
              onPressed: () async {
                final summary = await showChoiceSheet<bool>(
                  context: context,
                  title: tr('Ekspor ke Excel'),
                  choices: [
                    SheetChoice(
                      value: false,
                      icon: Icons.list_alt_rounded,
                      label: tr('Ekspor catatan'),
                      subtitle: tr('Setiap absen masuk & pulang'),
                    ),
                    SheetChoice(
                      value: true,
                      icon: Icons.summarize_outlined,
                      label: tr('Ekspor rekap'),
                      subtitle: tr('Ringkasan per karyawan'),
                    ),
                  ],
                );
                if (summary != null) await _export(summary);
              },
            ),
          ],
          bottom: TabBar(
            tabs: [
              Tab(text: tr('Catatan')),
              Tab(text: tr('Rekap')),
            ],
          ),
        ),
        body: Column(
          children: [
            Container(
              width: double.infinity,
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
              decoration: BoxDecoration(
                color: AppColors.surface,
                border: Border(bottom: BorderSide(color: AppColors.border)),
              ),
              child: Align(
                alignment: Alignment.centerLeft,
                child: PeriodChips(
                  range: _range,
                  onChanged: (r) {
                    setState(() {
                      _range = r;
                    });
                    _reload();
                  },
                ),
              ),
            ),
            Expanded(
              child: TabBarView(children: [_recordsTab(), _summaryTab()]),
            ),
          ],
        ),
      ),
    );
  }
}

class _PhotoBox extends ConsumerStatefulWidget {
  const _PhotoBox({
    required this.recordId,
    required this.kind,
    required this.available,
    required this.label,
  });
  final String recordId;
  final String kind; // in | out
  final bool available;
  final String label;

  @override
  ConsumerState<_PhotoBox> createState() => _PhotoBoxState();
}

class _PhotoBoxState extends ConsumerState<_PhotoBox> {
  Future<Uint8List>? _future;

  @override
  void initState() {
    super.initState();
    if (widget.available) {
      _future = ref
          .read(apiClientProvider)
          .getBytes('/attendance/${widget.recordId}/photo/${widget.kind}');
    }
  }

  Widget _placeholder(IconData icon, String text) => Center(
    child: Padding(
      padding: const EdgeInsets.all(8),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, color: AppColors.muted, size: 28),
          const SizedBox(height: 4),
          Text(
            text,
            textAlign: TextAlign.center,
            style: GoogleFonts.plusJakartaSans(fontSize: 11.5, color: AppColors.muted),
          ),
        ],
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final Widget body;
    if (_future == null) {
      body = _placeholder(Icons.no_photography_outlined, tr('Tidak ada foto'));
    } else {
      body = FutureBuilder<Uint8List>(
        future: _future,
        builder: (ctx, snap) {
          if (snap.connectionState != ConnectionState.done) {
            return const Center(child: AppLoader());
          }
          if (snap.hasError) {
            return _placeholder(
              Icons.hide_image_outlined,
              tr('Foto tidak tersedia (foto disimpan 2 hari, lalu dihapus otomatis)'),
            );
          }
          final bytes = snap.data!;
          return GestureDetector(
            onTap: () => showAppDialog<void>(
              context: ctx,
              builder: (_) =>
                  Dialog(child: InteractiveViewer(child: Image.memory(bytes))),
            ),
            child: Image.memory(
              bytes,
              fit: BoxFit.cover,
              width: double.infinity,
              height: double.infinity,
              gaplessPlayback: true,
            ),
          );
        },
      );
    }
    return Column(
      children: [
        Text(
          widget.label,
          style: GoogleFonts.plusJakartaSans(fontSize: 13, fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 6),
        AspectRatio(
          aspectRatio: 1,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: ColoredBox(color: AppColors.bg, child: body),
          ),
        ),
      ],
    );
  }
}
