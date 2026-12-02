import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../core/api/api_exception.dart';
import '../../core/theme/app_colors.dart';
import '../../core/ui/motion.dart';
import '../../core/ui/ui_kit.dart';
import '../../shell/app_bar.dart';
import '../auth/auth_providers.dart';
import 'roster_api.dart';
import 'roster_grid.dart';
import 'roster_models.dart';
import 'roster_request_page.dart';
import 'package:rms_yow/core/l10n/l10n.dart';

/// Menu "Jadwal": Jadwal saya (karyawan), Jadwal outlet (lihat / susun), Pengajuan (penyusun &
/// akun bersama outlet).
class RosterPage extends ConsumerWidget {
  const RosterPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final user = ref.watch(appUserProvider).value;
    final outletId = ref.watch(activeOutletIdProvider);
    if (user == null || outletId == null) {
      return const Scaffold(body: Center(child: AppLoader()));
    }
    final manage = user.can('roster.manage');
    final tabs = <(String, Widget)>[
      if (user.outletId != null && user.canAny(const ['roster.request', 'roster.read']))
        (tr('Jadwal saya'), const MyRosterTab()),
      if (manage || user.can('roster.read'))
        (manage ? tr('Susun jadwal') : tr('Jadwal outlet'), RosterGridTab(outletId: outletId)),
      if (manage || user.can('roster.request_others'))
        (tr('Pengajuan'), OutletRequestsTab(outletId: outletId)),
    ];
    if (tabs.isEmpty) {
      return Scaffold(
        appBar: RmsAppBar(title: Text(tr('Jadwal kerja'))),
        body: EmptyState(
          icon: Icons.lock_outline,
          title: tr('Tidak ada akses'),
          message: tr('Minta owner memberi izin Jadwal kerja di Master role.'),
        ),
      );
    }
    return DefaultTabController(
      key: ValueKey(tabs.length),
      length: tabs.length,
      child: Scaffold(
        appBar: RmsAppBar(
          title: Text(tr('Jadwal kerja')),
          bottom: tabs.length > 1 ? TabBar(tabs: [for (final t in tabs) Tab(text: t.$1)]) : null,
        ),
        body: tabs.length > 1 ? TabBarView(children: [for (final t in tabs) t.$2]) : tabs.first.$2,
      ),
    );
  }
}

void _toast(BuildContext context, String msg) {
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
}

Tone requestTone(RosterRequest r) => switch (r.status) {
  'approved' => Tone.success,
  'rejected' || 'declined' => Tone.danger,
  'waiting_peer' || 'pending' => Tone.warning,
  _ => Tone.neutral,
};

// ---------------------------------------------------------------- jadwal saya

class MyRosterTab extends ConsumerStatefulWidget {
  const MyRosterTab({super.key});
  @override
  ConsumerState<MyRosterTab> createState() => _MyRosterTabState();
}

class _MyRosterTabState extends ConsumerState<MyRosterTab> {
  RosterMe? _me;
  String? _error;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final me = await ref.read(rosterApiProvider).me();
      if (mounted) {
        setState(() {
          _me = me;
          _error = null;
        });
      }
    } catch (e) {
      if (mounted) setState(() => _error = errorText(e));
    }
  }

  Future<void> _act(Future<void> Function() f, String ok) async {
    setState(() => _busy = true);
    try {
      await f();
      if (mounted) _toast(context, ok);
      await _load();
    } catch (e) {
      if (mounted) _toast(context, errorText(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _request(RosterShift s) async {
    final outletId = ref.read(activeOutletIdProvider);
    if (outletId == null) return;
    final done = await Navigator.push<bool>(
      context,
      MaterialPageRoute(builder: (_) => RosterRequestPage(outletId: outletId, shift: s)),
    );
    if (done == true) await _load();
  }

  Future<void> _claim(RosterShift s) async {
    final ok = await showAppDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(tr('Ambil shift ini?')),
        content: Text(tr('{0}\n\nPengajuan dikirim ke owner untuk disetujui.', [s.label])),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(tr('Batal'))),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(tr('Ajukan'))),
        ],
      ),
    );
    if (ok != true) return;
    await _act(
      () => ref.read(rosterApiProvider).createRequest(kind: 'claim', shiftId: s.id),
      tr('Pengajuan ambil shift dikirim ke owner'),
    );
  }

  @override
  Widget build(BuildContext context) {
    final me = _me;
    if (me == null) {
      return _error != null
          ? EmptyState(
              icon: Icons.cloud_off_rounded,
              title: tr('Jadwal belum bisa dimuat'),
              message: _error,
              actionLabel: tr('Coba lagi'),
              actionIcon: Icons.refresh_rounded,
              onAction: _load,
            )
          : const SkeletonList();
    }
    final now = DateTime.now().millisecondsSinceEpoch;
    final today = ymd(DateTime.now());
    final waiting = [for (final r in me.requests) if (r.canRespond) r];
    final mine = [for (final r in me.requests) if (!r.canRespond) r];
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
        children: [
          if (_busy) const LinearProgressIndicator(),
          if (me.enforcedToday)
            Padding(
              padding: EdgeInsets.only(bottom: 12),
              child: InfoBanner(
                tr('Absen masuk hanya bisa saat Anda punya shift, paling cepat 30 menit sebelum mulai.'),
                title: tr('Jadwal kerja berlaku'),
              ),
            ),
          if (waiting.isNotEmpty) ...[
            SectionTitle(tr('Perlu jawaban Anda'), subtitle: tr('Rekan mengajak tukar / oper shift')),
            for (final r in waiting) _RequestCard(r: r, onRespond: (a) => _act(
              () => ref.read(rosterApiProvider).respond(r.id, a),
              a ? tr('Disetujui, menunggu keputusan owner') : tr('Ajakan ditolak'),
            )),
            const SizedBox(height: 8),
          ],
          SectionTitle(
            tr('Shift saya'),
            subtitle: me.shifts.isEmpty ? null : tr('Ketuk shift untuk tukar, oper, atau izin'),
          ),
          if (me.shifts.isEmpty)
            EmptyState(
              icon: Icons.event_busy_outlined,
              title: tr('Belum ada jadwal terbit'),
              message: tr('Jadwal muncul di sini setelah owner/manager menerbitkannya.'),
            )
          else
            for (final s in me.shifts)
              _ShiftTile(
                s: s,
                today: s.date == today,
                onTap: s.startAt > now ? () => _request(s) : null,
              ),
          if (me.openShifts.isNotEmpty) ...[
            const SizedBox(height: 8),
            SectionTitle(tr('Shift terbuka'), subtitle: tr('Shift kosong yang bisa Anda ambil (disetujui owner)')),
            for (final s in me.openShifts)
              _ShiftTile(
                s: s,
                trailing: FilledButton.tonal(
                  onPressed: _busy ? null : () => _claim(s),
                  style: FilledButton.styleFrom(minimumSize: const Size(0, 40)),
                  child: Text(tr('Ambil')),
                ),
              ),
          ],
          if (mine.isNotEmpty) ...[
            const SizedBox(height: 8),
            SectionTitle(tr('Pengajuan saya')),
            for (final r in mine)
              _RequestCard(
                r: r,
                onCancel: r.canCancel
                    ? () => _act(() => ref.read(rosterApiProvider).cancel(r.id), tr('Pengajuan dibatalkan'))
                    : null,
              ),
          ],
        ],
      ),
    );
  }
}

class _ShiftTile extends StatelessWidget {
  const _ShiftTile({required this.s, this.today = false, this.onTap, this.trailing});
  final RosterShift s;
  final bool today;
  final VoidCallback? onTap;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final c = s.colorValue;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: onTap,
          child: Container(
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: today ? AppColors.primary : AppColors.border, width: today ? 2 : 1),
            ),
            child: Row(
              children: [
                Container(
                  width: 44,
                  height: 44,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(color: c, borderRadius: BorderRadius.circular(12)),
                  child: Text(
                    s.code,
                    style: GoogleFonts.plusJakartaSans(fontSize: 15, fontWeight: FontWeight.w800, color: onColor(c)),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        today ? tr('Hari ini • {0}', [s.dayText]) : s.dayText,
                        style: GoogleFonts.plusJakartaSans(fontSize: 14.5, fontWeight: FontWeight.w700),
                      ),
                      Text(
                        '${s.name} ${s.start}–${s.end}${s.note.isEmpty ? '' : ' • ${s.note}'}',
                        style: GoogleFonts.plusJakartaSans(fontSize: 12.5, color: AppColors.muted),
                      ),
                    ],
                  ),
                ),
                if (trailing != null) trailing!
                else if (onTap != null) Icon(Icons.chevron_right_rounded, color: AppColors.faint),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _RequestCard extends StatelessWidget {
  const _RequestCard({required this.r, this.onRespond, this.onCancel});
  final RosterRequest r;
  final ValueChanged<bool>? onRespond;
  final VoidCallback? onCancel;

  @override
  Widget build(BuildContext context) {
    final lines = <String>[
      if (r.shift != null) r.shift!.label,
      if (r.peerShift != null) '⇄ ${r.peerShift!.label}',
      if (r.reason.isNotEmpty) tr('Alasan: {0}', [r.reason]),
      if (r.note.isNotEmpty) tr('Catatan: {0}', [r.note]),
      if (r.requesterId != r.userId) tr('Diajukan oleh {0}', [r.requesterName]),
    ];
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: SectionCard(
        title: '${r.kindLabel} • ${r.summary}',
        trailing: StatusPill(r.statusLabel, tone: requestTone(r)),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final l in lines)
              Padding(
                padding: const EdgeInsets.only(bottom: 2),
                child: Text(l, style: GoogleFonts.plusJakartaSans(fontSize: 13, color: AppColors.muted)),
              ),
            if (onRespond != null) ...[
              const SizedBox(height: 10),
              ButtonRow(
                minButtonWidth: 120,
                children: [
                  OutlinedButton(onPressed: () => onRespond!(false), child: Text(tr('Tolak'))),
                  FilledButton(onPressed: () => onRespond!(true), child: Text(tr('Setuju'))),
                ],
              ),
            ],
            if (onCancel != null)
              Align(
                alignment: Alignment.centerRight,
                child: TextButton.icon(
                  onPressed: onCancel,
                  icon: const Icon(Icons.close_rounded, size: 18),
                  label: Text(tr('Batalkan pengajuan')),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------- pengajuan outlet

class OutletRequestsTab extends ConsumerStatefulWidget {
  const OutletRequestsTab({super.key, required this.outletId});
  final String outletId;
  @override
  ConsumerState<OutletRequestsTab> createState() => _OutletRequestsTabState();
}

class _OutletRequestsTabState extends ConsumerState<OutletRequestsTab> {
  List<RosterRequest>? _list;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(covariant OutletRequestsTab old) {
    super.didUpdateWidget(old);
    if (old.outletId != widget.outletId) _load();
  }

  Future<void> _load() async {
    try {
      final l = await ref.read(rosterApiProvider).outletRequests(widget.outletId);
      if (mounted) {
        setState(() {
          _list = l;
          _error = null;
        });
      }
    } catch (e) {
      if (mounted) setState(() => _error = errorText(e));
    }
  }

  Future<void> _new() async {
    final done = await Navigator.push<bool>(
      context,
      MaterialPageRoute(builder: (_) => RosterRequestPage(outletId: widget.outletId, onBehalf: true)),
    );
    if (done == true) await _load();
  }

  Future<void> _cancel(RosterRequest r) async {
    try {
      await ref.read(rosterApiProvider).cancel(r.id);
      await _load();
    } catch (e) {
      if (mounted) _toast(context, errorText(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    final user = ref.watch(appUserProvider).value;
    final canNew = user?.canAny(const ['roster.request_others', 'roster.manage']) ?? false;
    final list = _list;
    return Scaffold(
      floatingActionButton: canNew
          ? FloatingActionButton.extended(
              onPressed: _new,
              icon: const Icon(Icons.swap_horiz_rounded),
              label: Text(tr('Ajukan perubahan')),
            )
          : null,
      body: list == null
          ? (_error != null
                ? EmptyState(
                    icon: Icons.cloud_off_rounded,
                    title: tr('Pengajuan belum bisa dimuat'),
                    message: _error,
                    actionLabel: tr('Coba lagi'),
                    actionIcon: Icons.refresh_rounded,
                    onAction: _load,
                  )
                : const SkeletonList())
          : RefreshIndicator(
              onRefresh: _load,
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 96),
                children: [
                  InfoBanner(
                    tr('Pengajuan dari perangkat bersama outlet langsung diputuskan owner di menu Persetujuan. Pengajuan dari akun karyawan sendiri menunggu persetujuan rekannya dulu.'),
                  ),
                  const SizedBox(height: 12),
                  if (list.isEmpty)
                    EmptyState(
                      icon: Icons.swap_horiz_rounded,
                      title: tr('Belum ada pengajuan'),
                      message: canNew
                          ? tr('Tukar shift, oper shift, dan izin karyawan muncul di sini. Buat lewat tombol Ajukan perubahan.')
                          : tr('Tukar shift, oper shift, dan izin karyawan muncul di sini.'),
                    )
                  else
                    for (final r in list)
                      _RequestCard(r: r, onCancel: r.canCancel ? () => _cancel(r) : null),
                ],
              ),
            ),
    );
  }
}
