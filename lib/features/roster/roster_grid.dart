import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';

import '../../core/api/api_exception.dart';
import '../../core/theme/app_colors.dart';
import '../../core/ui/motion.dart';
import '../../core/ui/ui_kit.dart';
import '../export/export_service.dart';
import 'roster_api.dart';
import 'roster_models.dart';
import 'roster_pdf.dart';
import 'shift_patterns_page.dart';

const _cellW = 46.0;
const _cellH = 48.0;
const _nameW = 128.0;

/// Kisi jadwal bulanan: baris karyawan × kolom tanggal. Penyusun (roster.manage) mengetuk sel
/// untuk memilih shift, mengisi pola mingguan per karyawan, menyalin bulan lalu, dan menerbitkan.
class RosterGridTab extends ConsumerStatefulWidget {
  const RosterGridTab({super.key, required this.outletId});
  final String outletId;
  @override
  ConsumerState<RosterGridTab> createState() => _RosterGridTabState();
}

class _RosterGridTabState extends ConsumerState<RosterGridTab> {
  DateTime _month = DateTime(DateTime.now().year, DateTime.now().month);
  RosterMonth? _data;
  String? _error;
  bool _busy = false;
  final _h = ScrollController();

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(covariant RosterGridTab old) {
    super.didUpdateWidget(old);
    if (old.outletId != widget.outletId) _load();
  }

  @override
  void dispose() {
    _h.dispose();
    super.dispose();
  }

  RosterApi get _api => ref.read(rosterApiProvider);

  Future<void> _load({bool scrollToday = true}) async {
    try {
      final d = await _api.month(widget.outletId, ym(_month));
      if (!mounted) return;
      setState(() {
        _data = d;
        _error = null;
      });
      if (scrollToday) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          final now = DateTime.now();
          if (_h.hasClients && now.year == _month.year && now.month == _month.month) {
            final x = ((now.day - 3) * _cellW).clamp(0.0, _h.position.maxScrollExtent);
            _h.jumpTo(x);
          }
        });
      }
    } catch (e) {
      if (mounted) setState(() => _error = errorText(e));
    }
  }

  void _shift(int delta) {
    setState(() {
      _month = DateTime(_month.year, _month.month + delta);
      _data = null;
    });
    _load();
  }

  Future<void> _run(Future<void> Function() f, {String? ok}) async {
    setState(() => _busy = true);
    try {
      await f();
      if (ok != null && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(ok)));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(errorText(e))));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _setCells(List<({String? userId, String date, String? patternId})> cells) => _run(() async {
    final d = await _api.setCells(widget.outletId, ym(_month), cells);
    if (mounted) setState(() => _data = d);
  });

  // ---- aksi penyusun ----

  void _closedInfo(DateTime day) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          'Outlet tutup pada ${DateFormat('EEEE', 'id_ID').format(day)} (Jadwal buka-tutup), '
          'jadi tidak bisa diberi shift.',
        ),
      ),
    );
  }

  Future<void> _tapCell(RosterMonth m, RosterEmployee e, DateTime day, RosterShift? cur) async {
    if (!m.canManage) return;
    if (m.closedOn(day) && cur == null) return _closedInfo(day);
    if (m.patterns.isEmpty) return _openPatterns();
    final usable = [for (final p in m.patterns) if (p.usableOn(day)) p];
    final hidden = m.patterns.length - usable.length;
    final notes = [
      if (m.published) 'Jadwal sudah terbit: karyawan akan dikabari perubahan ini.',
      if (hidden > 0) '$hidden shift tidak ditampilkan karena di luar jam buka-tutup hari ini.',
    ];
    final v = await showChoiceSheet<String>(
      context: context,
      title: '${e.name} • ${DateFormat('EEEE, d MMM', 'id_ID').format(day)}',
      subtitle: notes.isEmpty ? null : notes.join('\n'),
      choices: [
        for (final p in usable)
          SheetChoice(
            value: p.id!,
            icon: cur?.patternId == p.id ? Icons.check_circle_rounded : Icons.schedule_rounded,
            label: '${p.name} (${p.code})',
            subtitle: p.timeText,
          ),
        const SheetChoice(value: '', icon: Icons.weekend_outlined, label: 'Libur', subtitle: 'Tanpa shift'),
      ],
    );
    if (v == null) return;
    final pid = v.isEmpty ? null : v;
    if (pid == cur?.patternId) return;
    await _setCells([(userId: e.id, date: ymd(day), patternId: pid)]);
  }

  /// Isi sebulan untuk satu karyawan dari pola mingguan (Sen–Min).
  Future<void> _fillRow(RosterMonth m, RosterEmployee e) async {
    if (!m.canManage || m.patterns.isEmpty) return;
    const names = ['Senin', 'Selasa', 'Rabu', 'Kamis', 'Jumat', 'Sabtu', 'Minggu'];
    // usulan awal: pola terbanyak di baris ini per hari dalam minggu
    final row = m.byUser[e.id] ?? {};
    final week = List<String?>.filled(7, null);
    for (var w = 0; w < 7; w++) {
      final counts = <String, int>{};
      final allowed = {for (final p in m.patterns) if (!p.outsideDays.contains(weekdayShort[w])) p.id};
      for (final s in row.values) {
        if (s.day.weekday - 1 == w && s.patternId != null && allowed.contains(s.patternId)) {
          counts[s.patternId!] = (counts[s.patternId!] ?? 0) + 1;
        }
      }
      if (counts.isNotEmpty) {
        week[w] = (counts.entries.toList()..sort((a, b) => b.value.compareTo(a.value))).first.key;
      }
    }
    final ok = await showAppDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) => AlertDialog(
          title: Text('Pola mingguan ${e.name}'),
          content: SingleChildScrollView(
            child: SizedBox(
              width: 380,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'Diterapkan ke semua tanggal ${monthTitle(_month)}. Sel yang sudah diisi ikut diganti. '
                    'Hari outlet tutup otomatis libur.',
                    style: GoogleFonts.plusJakartaSans(fontSize: 13, color: AppColors.muted, height: 1.4),
                  ),
                  const SizedBox(height: 12),
                  for (var w = 0; w < 7; w++)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: DropdownButtonFormField<String>(
                        isExpanded: true,
                        initialValue: week[w] ?? '',
                        decoration: InputDecoration(labelText: names[w], isDense: true),
                        items: [
                          const DropdownMenuItem(value: '', child: Text('Libur')),
                          // hanya shift yang muat di jam buka-tutup hari itu
                          for (final p in m.patterns)
                            if (!p.outsideDays.contains(weekdayShort[w]))
                              DropdownMenuItem(
                                value: p.id!,
                                child: Text('${p.name} ${p.timeText}', overflow: TextOverflow.ellipsis),
                              ),
                        ],
                        onChanged: (v) => setS(() => week[w] = (v == null || v.isEmpty) ? null : v),
                      ),
                    ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Batal')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Terapkan')),
          ],
        ),
      ),
    );
    if (ok != true) return;
    await _setCells([
      // hari outlet tutup selalu libur
      for (final d in m.days)
        (
          userId: e.id,
          date: ymd(d),
          patternId: m.closedOn(d) ||
                  !(m.patterns.where((p) => p.id == week[d.weekday - 1]).firstOrNull?.usableOn(d) ?? false)
              ? null
              : week[d.weekday - 1],
        ),
    ]);
  }

  Future<void> _openDay(RosterMonth m, DateTime day) async {
    if (!m.canManage) return;
    if (m.closedOn(day)) return _closedInfo(day);
    final open = [for (final s in m.openShifts) if (s.date == ymd(day)) s];
    final v = await showChoiceSheet<String>(
      context: context,
      title: 'Shift terbuka • ${DateFormat('EEEE, d MMM', 'id_ID').format(day)}',
      subtitle: 'Shift tanpa orang yang bisa diambil karyawan yang libur (disetujui owner).',
      choices: [
        for (final s in open)
          SheetChoice(
            value: 'del:${s.id}',
            icon: Icons.delete_outline_rounded,
            label: 'Hapus ${s.name} ${s.start}–${s.end}',
            destructive: true,
          ),
        for (final p in m.patterns)
          if (p.usableOn(day))
            SheetChoice(value: 'add:${p.id}', icon: Icons.add_rounded, label: 'Tambah ${p.name}', subtitle: p.timeText),
      ],
    );
    if (v == null) return;
    if (v.startsWith('del:')) {
      await _run(() async {
        await _api.deleteShift(v.substring(4));
        await _load(scrollToday: false);
      });
    } else {
      await _setCells([(userId: null, date: ymd(day), patternId: v.substring(4))]);
    }
  }

  Future<void> _openPatterns() async {
    await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => ShiftPatternsPage(outletId: widget.outletId)),
    );
    await _load(scrollToday: false);
  }

  Future<void> _copy(RosterMonth m) async {
    final hasData = m.shifts.isNotEmpty;
    final mode = await showChoiceSheet<String>(
      context: context,
      title: 'Ambil dari ${monthTitle(DateTime(_month.year, _month.month - 1))}',
      subtitle: hasData ? 'Jadwal yang sudah ada di bulan ini akan diganti.' : null,
      choices: const [
        SheetChoice(
          value: 'weekday',
          icon: Icons.view_week_outlined,
          label: 'Ikuti pola hari (disarankan)',
          subtitle: 'Senin ikut Senin, libur rutin tetap di hari yang sama',
        ),
        SheetChoice(
          value: 'date',
          icon: Icons.calendar_today_outlined,
          label: 'Ikuti tanggal',
          subtitle: 'Tanggal 1 ikut tanggal 1, dan seterusnya',
        ),
      ],
    );
    if (mode == null) return;
    await _run(() async {
      final n = await _api.copyPrevious(widget.outletId, ym(_month), mode: mode, overwrite: hasData);
      await _load(scrollToday: false);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('$n shift disalin. Periksa lalu terbitkan.')),
        );
      }
    });
  }

  Future<void> _publish(RosterMonth m) async {
    final ok = await showAppDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Terbitkan jadwal ${monthTitle(_month)}?'),
        content: SingleChildScrollView(
          child: Text(
            '${m.warnings.isEmpty ? '' : 'Masih ada ${m.warnings.length} peringatan susunan.\n\n'}'
            'Setelah terbit, karyawan dikabari dan hanya bisa absen saat punya shift '
            '(paling cepat 30 menit sebelum mulai). Perubahan selanjutnya tetap bisa dilakukan '
            'per sel atau lewat pengajuan tukar shift.',
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Batal')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Terbitkan')),
        ],
      ),
    );
    if (ok != true) return;
    await _run(() async {
      final d = await _api.publish(widget.outletId, ym(_month));
      if (mounted) setState(() => _data = d);
    }, ok: 'Jadwal terbit. Karyawan sudah dikabari.');
  }

  Future<void> _pdf(RosterMonth m) => _run(() async {
    final bytes = await buildRosterPdf(m);
    await shareBytes('jadwal-${m.outletName}-${m.month}.pdf'.replaceAll(' ', '_'), 'application/pdf', bytes);
  });

  // ---- tampilan ----

  @override
  Widget build(BuildContext context) {
    final m = _data;
    final header = Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
      child: Row(
        children: [
          IconButton(tooltip: 'Bulan sebelumnya', onPressed: () => _shift(-1), icon: const Icon(Icons.chevron_left_rounded)),
          Expanded(
            child: Column(
              children: [
                Text(
                  monthTitle(_month),
                  textAlign: TextAlign.center,
                  style: GoogleFonts.plusJakartaSans(fontSize: 16, fontWeight: FontWeight.w800),
                ),
                if (m != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: StatusPill(
                      switch (m.status) {
                        'published' => 'Terbit',
                        'draft' => 'Draf (belum terlihat karyawan)',
                        _ => 'Belum disusun',
                      },
                      tone: m.published ? Tone.success : Tone.warning,
                    ),
                  ),
              ],
            ),
          ),
          IconButton(tooltip: 'Bulan berikutnya', onPressed: () => _shift(1), icon: const Icon(Icons.chevron_right_rounded)),
        ],
      ),
    );
    if (m == null) {
      return Column(
        children: [
          header,
          Expanded(
            child: _error != null
                ? EmptyState(
                    icon: Icons.cloud_off_rounded,
                    title: 'Jadwal belum bisa dimuat',
                    message: _error,
                    actionLabel: 'Coba lagi',
                    actionIcon: Icons.refresh_rounded,
                    onAction: _load,
                  )
                : const SkeletonList(),
          ),
        ],
      );
    }
    final actions = <Widget>[
      if (m.canManage) ...[
        _ToolButton(icon: Icons.tune_rounded, label: 'Pola shift', onTap: _openPatterns),
        _ToolButton(icon: Icons.content_copy_rounded, label: 'Ambil bulan lalu', onTap: () => _copy(m)),
        if (m.shifts.isNotEmpty)
          _ToolButton(
            icon: Icons.campaign_outlined,
            label: m.published ? 'Sudah terbit' : 'Terbitkan',
            primary: !m.published,
            onTap: m.published ? null : () => _publish(m),
          ),
      ],
      if (m.shifts.isNotEmpty) _ToolButton(icon: Icons.picture_as_pdf_outlined, label: 'PDF', onTap: () => _pdf(m)),
    ];
    return RefreshIndicator(
      onRefresh: () => _load(scrollToday: false),
      child: ListView(
        padding: const EdgeInsets.only(bottom: 32),
        children: [
          header,
          if (_busy) const LinearProgressIndicator(),
          if (actions.isNotEmpty)
            SizedBox(
              height: 56,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                itemCount: actions.length,
                separatorBuilder: (_, _) => const SizedBox(width: 8),
                itemBuilder: (_, i) => actions[i],
              ),
            ),
          if (m.patterns.isEmpty)
            Padding(
              padding: const EdgeInsets.all(16),
              child: EmptyState(
                icon: Icons.schedule_rounded,
                title: 'Belum ada pola shift',
                message: m.canManage
                    ? 'Buat shift tetap outlet dulu lewat tombol Pola shift di atas.'
                    : 'Owner/manager belum menyusun jadwal outlet ini.',
              ),
            )
          else ...[
            _Legend(patterns: m.patterns),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: Text(
                m.hoursSummary.isEmpty
                    ? 'Jam buka-tutup outlet belum diatur (Absensi → Jadwal buka-tutup).'
                    : 'Jam operasional: ${m.hoursSummary}'
                          '${m.leadMin > 0 || m.tailMin > 0 ? ' (datang ${m.leadMin} mnt sebelum buka, pulang ${m.tailMin} mnt setelah tutup)' : ''}',
                style: GoogleFonts.plusJakartaSans(fontSize: 12, color: AppColors.muted, height: 1.4),
              ),
            ),
            if (m.canManage && m.warnings.isNotEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                child: _Warnings(m.warnings),
              ),
            if (m.canManage)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                child: Text(
                  'Ketuk sel untuk memilih shift • ketuk nama untuk isi pola mingguan sebulan',
                  style: GoogleFonts.plusJakartaSans(fontSize: 12, color: AppColors.muted),
                ),
              ),
            if (m.employees.isEmpty)
              const EmptyState(
                icon: Icons.people_outline,
                title: 'Belum ada karyawan di outlet ini',
                message: 'Tambahkan di Data Master → Karyawan.',
              )
            else if (!m.canManage && !m.published)
              const EmptyState(
                icon: Icons.event_busy_outlined,
                title: 'Jadwal bulan ini belum terbit',
              )
            else
              _grid(m),
          ],
        ],
      ),
    );
  }

  Widget _grid(RosterMonth m) {
    final days = m.days;
    final byUser = m.byUser;
    final today = ymd(DateTime.now());
    TextStyle small(Color c, {FontWeight w = FontWeight.w600}) =>
        GoogleFonts.plusJakartaSans(fontSize: 11, fontWeight: w, color: c);

    Widget nameCell(RosterEmployee e) => InkWell(
      onTap: m.canManage ? () => _fillRow(m, e) : null,
      child: Container(
        width: _nameW,
        height: _cellH,
        padding: const EdgeInsets.symmetric(horizontal: 10),
        alignment: Alignment.centerLeft,
        decoration: BoxDecoration(
          color: AppColors.surface,
          border: Border(bottom: BorderSide(color: AppColors.divider), right: BorderSide(color: AppColors.border)),
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(e.name, maxLines: 1, overflow: TextOverflow.ellipsis,
                style: GoogleFonts.plusJakartaSans(fontSize: 13, fontWeight: FontWeight.w700)),
            if (e.position.isNotEmpty)
              Text(e.position, maxLines: 1, overflow: TextOverflow.ellipsis, style: small(AppColors.muted)),
          ],
        ),
      ),
    );

    Widget cell(RosterEmployee e, DateTime d) {
      final s = byUser[e.id]?[ymd(d)];
      final isToday = ymd(d) == today;
      final closed = m.closedOn(d);
      final c = s?.colorValue;
      return InkWell(
        onTap: m.canManage ? () => _tapCell(m, e, d, s) : null,
        child: Container(
          width: _cellW,
          height: _cellH,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: closed
                ? AppColors.sunken
                : (isToday ? AppColors.primarySoft.withValues(alpha: 0.5) : null),
            border: Border(bottom: BorderSide(color: AppColors.divider), right: BorderSide(color: AppColors.divider)),
          ),
          child: s == null
              ? Text(closed ? '' : '–', style: small(AppColors.faint))
              : Container(
                  width: 36,
                  height: 32,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(color: c, borderRadius: BorderRadius.circular(9)),
                  child: Text(s.code, style: small(onColor(c!), w: FontWeight.w800)),
                ),
        ),
      );
    }

    Widget dayHead(DateTime d) {
      final isToday = ymd(d) == today;
      final weekend = d.weekday >= 6;
      final closed = m.closedOn(d);
      return Container(
        width: _cellW,
        height: _cellH,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: isToday ? AppColors.primary : AppColors.sunken,
          border: Border(right: BorderSide(color: AppColors.divider)),
        ),
        // FittedBox: 3 baris (hari, tanggal, "Tutup") tetap muat di tinggi sel
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(DateFormat('E', 'id_ID').format(d).substring(0, 3),
                style: small(isToday ? Colors.white : (weekend ? AppColors.primary : AppColors.muted))),
            Text('${d.day}', style: GoogleFonts.plusJakartaSans(
              fontSize: 14, fontWeight: FontWeight.w800,
              color: isToday ? Colors.white : (closed ? AppColors.faint : AppColors.ink))),
            if (closed) Text('Tutup', style: small(isToday ? Colors.white : AppColors.faint)),
          ],
          ),
        ),
      );
    }

    // baris bawah: jumlah orang per hari (merah bila ada shift yang kurang orang) + shift terbuka
    Widget countCell(DateTime d) {
      final key = ymd(d);
      var n = 0;
      var short = false;
      for (final p in m.patterns) {
        final c = m.shifts.where((s) => s.date == key && s.userId != null && s.patternId == p.id).length;
        n += c;
        if (p.minStaff > 0 && c < p.minStaff) short = true;
      }
      final open = m.openShifts.where((s) => s.date == key).length;
      if (m.closedOn(d)) short = false;
      return InkWell(
        onTap: m.canManage ? () => _openDay(m, d) : null,
        child: Container(
          width: _cellW,
          height: _cellH,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: short ? const Color(0xFFFBE3E1) : AppColors.surfaceAlt,
            border: Border(right: BorderSide(color: AppColors.divider)),
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text('$n', style: small(short ? AppColors.danger : AppColors.ink, w: FontWeight.w800)),
              if (open > 0) Text('+$open', style: small(AppColors.warning, w: FontWeight.w800)),
            ],
          ),
        ),
      );
    }

    Widget label(String t, {Color? bg}) => Container(
      width: _nameW,
      height: _cellH,
      padding: const EdgeInsets.symmetric(horizontal: 10),
      alignment: Alignment.centerLeft,
      decoration: BoxDecoration(color: bg ?? AppColors.sunken, border: Border(right: BorderSide(color: AppColors.border))),
      child: Text(t, maxLines: 2, overflow: TextOverflow.ellipsis,
          style: GoogleFonts.plusJakartaSans(fontSize: 11.5, fontWeight: FontWeight.w700, color: AppColors.muted)),
    );

    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 12),
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.border),
      ),
      // kolom nama tetap; tanggal digeser ke samping
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Column(
            children: [
              label('Karyawan'),
              for (final e in m.employees) nameCell(e),
              label('Jumlah orang', bg: AppColors.surfaceAlt),
            ],
          ),
          Expanded(
            child: SingleChildScrollView(
              controller: _h,
              scrollDirection: Axis.horizontal,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(children: [for (final d in days) dayHead(d)]),
                  for (final e in m.employees) Row(children: [for (final d in days) cell(e, d)]),
                  Row(children: [for (final d in days) countCell(d)]),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ToolButton extends StatelessWidget {
  const _ToolButton({required this.icon, required this.label, required this.onTap, this.primary = false});
  final IconData icon;
  final String label;
  final VoidCallback? onTap;
  final bool primary;

  @override
  Widget build(BuildContext context) => primary
      ? FilledButton.icon(
          onPressed: onTap,
          icon: Icon(icon, size: 18),
          label: Text(label),
          style: FilledButton.styleFrom(minimumSize: const Size(0, 44), padding: const EdgeInsets.symmetric(horizontal: 14)),
        )
      : OutlinedButton.icon(
          onPressed: onTap,
          icon: Icon(icon, size: 18),
          label: Text(label),
          style: OutlinedButton.styleFrom(minimumSize: const Size(0, 44), padding: const EdgeInsets.symmetric(horizontal: 14)),
        );
}

class _Legend extends StatelessWidget {
  const _Legend({required this.patterns});
  final List<ShiftPattern> patterns;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
    child: Wrap(
      spacing: 8,
      runSpacing: 6,
      children: [
        for (final p in patterns)
          Container(
            padding: const EdgeInsets.fromLTRB(4, 4, 10, 4),
            decoration: BoxDecoration(
              color: AppColors.surface,
              borderRadius: BorderRadius.circular(999),
              border: Border.all(color: AppColors.border),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 24,
                  height: 24,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(color: p.colorValue, shape: BoxShape.circle),
                  child: Text(p.code, style: GoogleFonts.plusJakartaSans(
                    fontSize: 10.5, fontWeight: FontWeight.w800, color: onColor(p.colorValue))),
                ),
                const SizedBox(width: 6),
                Flexible(
                  child: Text(
                    '${p.name} ${p.timeText}${p.minStaff > 0 ? ' • min ${p.minStaff}' : ''}',
                    style: GoogleFonts.plusJakartaSans(fontSize: 12, fontWeight: FontWeight.w600),
                  ),
                ),
              ],
            ),
          ),
      ],
    ),
  );
}

class _Warnings extends StatefulWidget {
  const _Warnings(this.items);
  final List<String> items;
  @override
  State<_Warnings> createState() => _WarningsState();
}

class _WarningsState extends State<_Warnings> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    final shown = _open ? widget.items : widget.items.take(3).toList();
    return InfoBanner(
      shown.join('\n'),
      title: '${widget.items.length} peringatan susunan',
      tone: Tone.warning,
      actionLabel: widget.items.length > 3 ? (_open ? 'Ringkas' : 'Lihat semua') : null,
      onAction: widget.items.length > 3 ? () => setState(() => _open = !_open) : null,
    );
  }
}
