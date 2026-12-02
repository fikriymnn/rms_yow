import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../core/api/api_exception.dart';
import '../../core/theme/app_colors.dart';
import '../../core/ui/motion.dart';
import '../../core/ui/ui_kit.dart';
import '../../shell/app_bar.dart';
import '../attendance/outlet_schedule_page.dart';
import 'roster_api.dart';
import 'roster_models.dart';
import 'package:rms_yow/core/l10n/l10n.dart';

const _colors = ['#7D0B1E', '#B45309', '#4A5C44', '#1D4ED8', '#6D28D9', '#0F766E', '#171717', '#BE185D'];

/// Shift tetap outlet: nama, singkatan di kisi, jam, warna, minimal orang.
class ShiftPatternsPage extends ConsumerStatefulWidget {
  const ShiftPatternsPage({super.key, required this.outletId});
  final String outletId;
  @override
  ConsumerState<ShiftPatternsPage> createState() => _ShiftPatternsPageState();
}

class _ShiftPatternsPageState extends ConsumerState<ShiftPatternsPage> {
  List<ShiftPattern>? _list;
  RosterHours? _hours;
  bool _dirty = false;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final api = ref.read(rosterApiProvider);
      final (h, l) = (await api.hours(widget.outletId), await api.patterns(widget.outletId));
      if (mounted) {
        setState(() {
          _hours = h;
          // perubahan yang belum disimpan tidak ditimpa saat kembali dari Jadwal buka-tutup
          if (!_dirty) _list = l;
          _error = null;
        });
      }
    } catch (e) {
      if (mounted) setState(() => _error = errorText(e));
    }
  }

  Future<void> _edit([int? index]) async {
    final cur = index == null ? null : _list![index];
    final name = TextEditingController(text: cur?.name ?? '');
    final code = TextEditingController(text: cur?.code ?? '');
    final minStaff = TextEditingController(text: '${cur?.minStaff ?? 0}');
    final hours = _hours!;
    // shift baru: jam default = jam buka-tutup outlet (hari buka pertama)
    final first = hours.firstOpen;
    var start = _parse(cur?.start ?? first?.open ?? '08:00');
    var end = _parse(cur?.end ?? first?.close ?? '16:00');
    var color = cur?.color ?? _colors[(_list?.length ?? 0) % _colors.length];
    String t(TimeOfDay x) => '${x.hour.toString().padLeft(2, '0')}:${x.minute.toString().padLeft(2, '0')}';

    final ok = await showAppDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) {
          final fits = hours.daysFitting(start.hour * 60 + start.minute, end.hour * 60 + end.minute);
          final err = name.text.trim().isEmpty
              ? tr('Isi nama shift')
              : code.text.trim().isEmpty
              ? tr('Isi singkatan (1–4 huruf)')
              : t(start) == t(end)
              ? tr('Jam mulai dan selesai tidak boleh sama')
              : fits.isEmpty
              ? tr('Di luar jam buka-tutup outlet. Pilih jam di dalam jam operasional, atau ubah dulu Jadwal buka-tutup.')
              : null;
          Future<void> pick(bool isStart) async {
            final v = await showTimePicker(context: ctx, initialTime: isStart ? start : end);
            if (v == null) return;
            setS(() {
              if (isStart) {
                start = v;
              } else {
                end = v;
              }
            });
          }

          return AlertDialog(
            title: Text(cur == null ? tr('Shift baru') : tr('Ubah shift')),
            content: SizedBox(width: 420, child: SingleChildScrollView(
              child: SizedBox(
                width: 380,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    TextField(
                      controller: name,
                      textCapitalization: TextCapitalization.words,
                      maxLength: 40,
                      onChanged: (_) => setS(() {}),
                      decoration: InputDecoration(labelText: tr('Nama shift'), hintText: tr('mis. Pagi'), counterText: ''),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: code,
                      maxLength: 4,
                      textCapitalization: TextCapitalization.characters,
                      onChanged: (_) => setS(() {}),
                      decoration: InputDecoration(
                        labelText: tr('Singkatan di kisi jadwal'),
                        hintText: tr('mis. P'),
                        counterText: '',
                      ),
                    ),
                    const SizedBox(height: 12),
                    // Wrap (bukan ButtonRow): isi AlertDialog diukur intrinsik, LayoutBuilder tidak boleh
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        OutlinedButton.icon(
                          onPressed: () => pick(true),
                          icon: const Icon(Icons.login_rounded, size: 18),
                          label: Text(tr('Mulai {0}', [t(start)])),
                        ),
                        OutlinedButton.icon(
                          onPressed: () => pick(false),
                          icon: const Icon(Icons.logout_rounded, size: 18),
                          label: Text(tr('Selesai {0}', [t(end)])),
                        ),
                      ],
                    ),
                    if (end.hour * 60 + end.minute <= start.hour * 60 + start.minute)
                      Padding(
                        padding: const EdgeInsets.only(top: 6),
                        child: Text(
                          tr('Selesai keesokan harinya (lewat tengah malam).'),
                          style: GoogleFonts.plusJakartaSans(fontSize: 12, color: AppColors.muted),
                        ),
                      ),
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Text(
                        [
                          tr('Jam operasional: {0}', [hours.summary]),
                          if (hours.leadMin > 0 || hours.tailMin > 0)
                            tr('Boleh mulai {0} mnt sebelum buka, selesai {1} mnt setelah tutup.', [hours.leadMin, hours.tailMin]),
                          if (fits.isNotEmpty && fits.length < hours.openDays.length) tr('Hanya bisa dipakai: {0}', [fits.join(', ')]),
                        ].join('\n'),
                        style: GoogleFonts.plusJakartaSans(fontSize: 12, color: AppColors.muted, height: 1.4),
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: minStaff,
                      keyboardType: TextInputType.number,
                      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                      decoration: InputDecoration(
                        labelText: tr('Minimal orang per hari'),
                        helperText: tr('0 = tidak dicek. Hari yang kurang orang ditandai merah.'),
                      ),
                    ),
                    const SizedBox(height: 14),
                    Text(tr('Warna'), style: GoogleFonts.plusJakartaSans(fontSize: 12.5, fontWeight: FontWeight.w700, color: AppColors.muted)),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 10,
                      runSpacing: 10,
                      children: [
                        for (final c in _colors)
                          Semantics(
                            button: true,
                            selected: c == color,
                            label: tr('Warna {0}', [c]),
                            child: InkWell(
                              customBorder: const CircleBorder(),
                              onTap: () => setS(() => color = c),
                              child: Container(
                                width: 40,
                                height: 40,
                                decoration: BoxDecoration(
                                  color: hexColor(c),
                                  shape: BoxShape.circle,
                                  border: Border.all(color: c == color ? AppColors.ink : Colors.transparent, width: 3),
                                ),
                                child: c == color ? Icon(Icons.check_rounded, color: onColor(hexColor(c)), size: 20) : null,
                              ),
                            ),
                          ),
                      ],
                    ),
                    if (err != null && (name.text.isNotEmpty || fits.isEmpty))
                      Padding(
                        padding: const EdgeInsets.only(top: 10),
                        child: Text(err, style: GoogleFonts.plusJakartaSans(color: AppColors.danger, fontWeight: FontWeight.w600)),
                      ),
                  ],
                ),
              ),
            )),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(tr('Batal'))),
              FilledButton(onPressed: err == null ? () => Navigator.pop(ctx, true) : null, child: Text(tr('Simpan'))),
            ],
          );
        },
      ),
    );
    if (ok == true) {
      final p = ShiftPattern(
        id: cur?.id,
        name: name.text.trim(),
        code: code.text.trim().toUpperCase(),
        start: t(start),
        end: t(end),
        color: color,
        minStaff: int.tryParse(minStaff.text) ?? 0,
      );
      setState(() {
        final l = [...?_list];
        if (index == null) {
          l.add(p);
        } else {
          l[index] = p;
        }
        _list = l;
        _dirty = true;
      });
    }
    disposeAfterClose([name, code, minStaff]);
  }

  TimeOfDay _parse(String s) {
    final p = s.split(':');
    return TimeOfDay(hour: int.tryParse(p[0]) ?? 0, minute: int.tryParse(p.length > 1 ? p[1] : '0') ?? 0);
  }

  Future<void> _save() async {
    setState(() => _saving = true);
    try {
      await ref.read(rosterApiProvider).savePatterns(widget.outletId, _list ?? const []);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tr('Pola shift disimpan'))));
      setState(() => _dirty = false);
      await _load();
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(errorText(e))));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _openHours() async {
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => OutletSchedulePage(outletId: widget.outletId, outletName: _hours?.outletName ?? ''),
      ),
    );
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final list = _list;
    final hours = _hours;
    final ready = list != null && hours != null && hours.configured;
    return Scaffold(
      appBar: RmsAppBar(title: Text(tr('Pola shift'))),
      floatingActionButton: !ready
          ? null
          : FloatingActionButton.extended(
              onPressed: () => _edit(),
              icon: const Icon(Icons.add_rounded),
              label: Text(tr('Tambah shift')),
            ),
      bottomNavigationBar: _dirty
          ? BottomActionBar(
              children: [
                FilledButton.icon(
                  onPressed: _saving ? null : _save,
                  icon: const Icon(Icons.save_outlined),
                  label: Text(_saving ? tr('Menyimpan…') : tr('Simpan perubahan')),
                ),
              ],
            )
          : null,
      body: list != null && hours != null && !hours.configured
          ? EmptyState(
              icon: Icons.storefront_outlined,
              title: tr('Atur jam buka-tutup outlet dulu'),
              message: hours.canEdit
                  ? tr('Jam shift diambil dari jam buka-tutup outlet dan tidak boleh di luarnya.')
                  : tr('Jam shift diambil dari jam buka-tutup outlet. Minta owner mengaturnya di Absensi → Jadwal buka-tutup.'),
              actionLabel: hours.canEdit ? tr('Atur jam buka-tutup') : null,
              actionIcon: Icons.schedule_rounded,
              onAction: hours.canEdit ? _openHours : null,
            )
          : list == null || hours == null
          ? (_error != null
                ? EmptyState(icon: Icons.cloud_off_rounded, title: tr('Gagal memuat'), message: _error,
                    actionLabel: tr('Coba lagi'), actionIcon: Icons.refresh_rounded, onAction: _load)
                : const SkeletonList())
          : ListView(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 96),
              children: [
                InfoBanner(
                  tr('Jam operasional: {0}. Jam shift harus di dalam jam buka-tutup outlet. Mengubah jam di sini tidak mengubah jadwal yang sudah tersusun.', [hours.summary]),
                ),
                if (hours.canEdit)
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton.icon(
                      onPressed: _openHours,
                      icon: const Icon(Icons.schedule_rounded, size: 18),
                      label: Text(tr('Ubah jam buka-tutup')),
                    ),
                  ),
                const SizedBox(height: 12),
                if (list.isEmpty)
                  EmptyState(
                    icon: Icons.schedule_rounded,
                    title: tr('Belum ada shift'),
                    message: tr('Tambah shift dengan tombol di kanan bawah; jamnya otomatis mengikuti jam buka-tutup.'),
                  ),
                for (var i = 0; i < list.length; i++)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Material(
                      color: AppColors.surface,
                      borderRadius: BorderRadius.circular(16),
                      child: ListTile(
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(16),
                          side: BorderSide(color: AppColors.border),
                        ),
                        onTap: () => _edit(i),
                        leading: CircleAvatar(
                          backgroundColor: list[i].colorValue,
                          child: Text(list[i].code, style: GoogleFonts.plusJakartaSans(
                            fontWeight: FontWeight.w800, color: onColor(list[i].colorValue))),
                        ),
                        title: Text(list[i].name),
                        subtitle: Text(
                          [
                            list[i].minStaff > 0 ? '${list[i].timeText} • ${tr('minimal {0} orang', [list[i].minStaff])}' : list[i].timeText,
                            if (list[i].outsideDays.isNotEmpty)
                              '⚠ ${tr('Di luar jam buka-tutup, tidak bisa dipakai: {0}', [list[i].outsideDays.join(', ')])}',
                          ].join('\n'),
                        ),
                        trailing: IconButton(
                          tooltip: tr('Hapus shift'),
                          icon: Icon(Icons.delete_outline_rounded, color: AppColors.danger),
                          onPressed: () => setState(() {
                            _list = [...list]..removeAt(i);
                            _dirty = true;
                          }),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
    );
  }
}
