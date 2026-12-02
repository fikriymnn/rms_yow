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
import 'roster_models.dart';
import 'package:rms_yow/core/l10n/l10n.dart';

/// Form pengajuan tukar / oper / izin. [onBehalf] = dari perangkat bersama outlet: pilih
/// karyawannya dulu, langsung diputuskan owner.
class RosterRequestPage extends ConsumerStatefulWidget {
  const RosterRequestPage({super.key, required this.outletId, this.shift, this.onBehalf = false});
  final String outletId;
  final RosterShift? shift;
  final bool onBehalf;
  @override
  ConsumerState<RosterRequestPage> createState() => _RosterRequestPageState();
}

class _RosterRequestPageState extends ConsumerState<RosterRequestPage> {
  List<RosterEmployee> _emps = [];
  List<RosterShift> _shifts = [];
  bool _loading = true;
  bool _saving = false;
  String? _error;

  String? _subject;
  String _kind = 'swap';
  String _leaveType = 'izin'; // izin | sakit (dipakai potongan gaji bila diatur)
  String? _shiftId;
  String? _peerId;
  String? _peerShiftId;
  final _reason = TextEditingController();

  @override
  void initState() {
    super.initState();
    _shiftId = widget.shift?.id;
    if (!widget.onBehalf) _subject = ref.read(appUserProvider).value?.uid;
    _load();
  }

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final now = DateTime.now();
    final api = ref.read(rosterApiProvider);
    try {
      final months = await Future.wait([
        api.month(widget.outletId, ym(now)),
        api.month(widget.outletId, ym(DateTime(now.year, now.month + 1))),
      ]);
      final ms = now.millisecondsSinceEpoch;
      if (!mounted) return;
      setState(() {
        _emps = months.first.employees;
        _shifts = [
          for (final m in months)
            if (m.published)
              for (final s in m.shifts)
                if (s.startAt > ms) s,
        ]..sort((a, b) => a.startAt.compareTo(b.startAt));
        _loading = false;
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = errorText(e);
          _loading = false;
        });
      }
    }
  }

  RosterShift? _byId(String? id) => id == null ? null : _shifts.where((s) => s.id == id).firstOrNull;
  bool _busyOn(String userId, String date, {String? except}) =>
      _shifts.any((s) => s.userId == userId && s.date == date && s.id != except);

  String? get _problem {
    if (_subject == null) return tr('Pilih karyawan');
    final s = _byId(_shiftId);
    if (s == null) return tr('Pilih shift yang diubah');
    if (_kind == 'leave') return null;
    if (_peerId == null) return tr('Pilih rekan');
    if (_kind == 'swap' && _byId(_peerShiftId) == null) return tr('Pilih shift rekan');
    return null;
  }

  Future<void> _submit() async {
    setState(() => _saving = true);
    try {
      await ref.read(rosterApiProvider).createRequest(
        kind: _kind,
        shiftId: _shiftId!,
        userId: widget.onBehalf ? _subject : null,
        peerId: _kind == 'give' ? _peerId : null,
        peerShiftId: _kind == 'swap' ? _peerShiftId : null,
        reason: _reason.text.trim(),
        leaveType: _kind == 'leave' ? _leaveType : null,
      );
      if (!mounted) return;
      final peerFirst = !widget.onBehalf && _kind != 'leave';
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(peerFirst ? tr('Terkirim. Menunggu persetujuan rekan, lalu owner.') : tr('Terkirim ke owner untuk disetujui.')),
        ),
      );
      Navigator.pop(context, true);
    } catch (e) {
      if (mounted) {
        setState(() => _saving = false);
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(errorText(e))));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final problem = _problem;
    return Scaffold(
      appBar: RmsAppBar(title: Text(tr('Ajukan perubahan jadwal'))),
      bottomNavigationBar: _loading || _error != null
          ? null
          : BottomActionBar(
              top: problem == null
                  ? null
                  : Text(problem, style: GoogleFonts.plusJakartaSans(fontSize: 12.5, color: AppColors.muted)),
              children: [
                FilledButton.icon(
                  onPressed: problem == null && !_saving ? _submit : null,
                  icon: const Icon(Icons.send_rounded),
                  label: Text(_saving ? tr('Mengirim…') : tr('Kirim pengajuan')),
                ),
              ],
            ),
      body: _loading
          ? const Center(child: AppLoader())
          : _error != null
          ? EmptyState(icon: Icons.cloud_off_rounded, title: tr('Jadwal belum bisa dimuat'), message: _error,
              actionLabel: tr('Coba lagi'), actionIcon: Icons.refresh_rounded, onAction: _load)
          : _form(),
    );
  }

  Widget _form() {
    final subject = _subject;
    final mine = [for (final s in _shifts) if (s.userId != null && s.userId == subject) s];
    final shift = _byId(_shiftId);
    final peers = [
      for (final e in _emps)
        if (e.id != subject && (_kind != 'give' || shift == null || !_busyOn(e.id, shift.date))) e,
    ];
    final peerShifts = [
      for (final s in _shifts)
        if (s.userId != null &&
            s.userId == _peerId &&
            s.id != shift?.id &&
            (subject == null || !_busyOn(subject, s.date, except: shift?.id)) &&
            (shift == null || !_busyOn(_peerId!, shift.date, except: s.id)))
          s,
    ];
    String empName(String id) => _emps.where((e) => e.id == id).firstOrNull?.name ?? '-';

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
      children: [
        InfoBanner(
          widget.onBehalf
              ? tr('Dari perangkat bersama outlet: pengajuan langsung diputuskan owner di menu Persetujuan.')
              : tr('Tukar & oper shift perlu persetujuan rekan dulu, lalu owner. Izin langsung ke owner.'),
        ),
        const SizedBox(height: 16),
        if (widget.onBehalf) ...[
          DropdownButtonFormField<String>(
            isExpanded: true,
            initialValue: _subject,
            decoration: InputDecoration(labelText: tr('Karyawan yang mengajukan')),
            items: [for (final e in _emps) DropdownMenuItem(value: e.id, child: Text(e.name, overflow: TextOverflow.ellipsis))],
            onChanged: (v) => setState(() {
              _subject = v;
              _shiftId = _peerId = _peerShiftId = null;
            }),
          ),
          const SizedBox(height: 16),
        ],
        Text(tr('Jenis perubahan'), style: GoogleFonts.plusJakartaSans(fontSize: 12.5, fontWeight: FontWeight.w700, color: AppColors.muted)),
        const SizedBox(height: 6),
        Wrap(
          spacing: 8,
          runSpacing: 6,
          children: [
            for (final k in const ['swap', 'give', 'leave'])
              ChoiceChip(
                label: Text(kindLabels[k]!),
                selected: _kind == k,
                onSelected: (_) => setState(() {
                  _kind = k;
                  _peerId = _peerShiftId = null;
                }),
              ),
          ],
        ),
        const SizedBox(height: 6),
        Text(
          switch (_kind) {
            'swap' => tr('Shift Anda ditukar dengan shift rekan (tanggal boleh berbeda).'),
            'give' => tr('Shift Anda diberikan ke rekan yang sedang libur di tanggal itu.'),
            _ => tr('Shift Anda dikosongkan dan menjadi shift terbuka yang bisa diambil rekan.'),
          },
          style: GoogleFonts.plusJakartaSans(fontSize: 12.5, color: AppColors.muted, height: 1.4),
        ),
        const SizedBox(height: 16),
        if (subject != null && mine.isEmpty)
          EmptyState(
            icon: Icons.event_busy_outlined,
            title: tr('Tidak ada shift mendatang'),
            message: tr('Hanya shift dari jadwal yang sudah terbit dan belum dimulai yang bisa diubah.'),
          )
        else if (subject != null) ...[
          DropdownButtonFormField<String>(
            isExpanded: true,
            initialValue: mine.any((s) => s.id == _shiftId) ? _shiftId : null,
            decoration: InputDecoration(labelText: tr('Shift yang diubah')),
            items: [for (final s in mine) DropdownMenuItem(value: s.id, child: Text(s.label, overflow: TextOverflow.ellipsis))],
            onChanged: (v) => setState(() {
              _shiftId = v;
              _peerShiftId = null;
            }),
          ),
          const SizedBox(height: 16),
          if (_kind == 'leave') ...[
            SegmentedButton<String>(
              segments: [
                ButtonSegment(value: 'izin', label: Text(tr('Izin')), icon: Icon(Icons.event_busy_outlined)),
                ButtonSegment(value: 'sakit', label: Text(tr('Sakit')), icon: Icon(Icons.sick_outlined)),
              ],
              selected: {_leaveType},
              onSelectionChanged: (v) => setState(() => _leaveType = v.first),
            ),
            const SizedBox(height: 16),
          ],
          if (_kind != 'leave') ...[
            DropdownButtonFormField<String>(
              isExpanded: true,
              initialValue: peers.any((e) => e.id == _peerId) ? _peerId : null,
              decoration: InputDecoration(
                labelText: _kind == 'swap' ? tr('Tukar dengan') : tr('Berikan ke'),
                helperText: _kind == 'give' && shift != null ? tr('Hanya rekan yang libur pada {0}', [shift.dayText]) : null,
              ),
              items: [for (final e in peers) DropdownMenuItem(value: e.id, child: Text(e.name, overflow: TextOverflow.ellipsis))],
              onChanged: (v) => setState(() {
                _peerId = v;
                _peerShiftId = null;
              }),
            ),
            const SizedBox(height: 16),
          ],
          if (_kind == 'swap' && _peerId != null)
            peerShifts.isEmpty
                ? InfoBanner(tr('{0} tidak punya shift yang bisa ditukar.', [empName(_peerId!)]), tone: Tone.warning)
                : DropdownButtonFormField<String>(
                    isExpanded: true,
                    initialValue: peerShifts.any((s) => s.id == _peerShiftId) ? _peerShiftId : null,
                    decoration: InputDecoration(labelText: tr('Shift {0}', [empName(_peerId!)])),
                    items: [
                      for (final s in peerShifts)
                        DropdownMenuItem(value: s.id, child: Text(s.label, overflow: TextOverflow.ellipsis)),
                    ],
                    onChanged: (v) => setState(() => _peerShiftId = v),
                  ),
          const SizedBox(height: 16),
          TextField(
            controller: _reason,
            maxLength: 255,
            maxLines: 2,
            decoration: InputDecoration(labelText: tr('Alasan (opsional)'), hintText: tr('mis. acara keluarga')),
          ),
        ],
      ],
    );
  }
}
