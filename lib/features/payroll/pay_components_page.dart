import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../core/api/api_client.dart';
import '../../core/api/api_exception.dart';
import '../../core/format.dart';
import '../../core/theme/app_colors.dart';
import '../../core/ui/motion.dart';
import '../../core/ui/ui_kit.dart';
import '../../shell/app_bar.dart';
import '../auth/auth_providers.dart';
import 'payroll_models.dart';
import 'package:rms_yow/core/l10n/l10n.dart';

int _money(String s) => int.tryParse(s.replaceAll(RegExp(r'[^0-9]'), '')) ?? 0;

/// Master komponen gaji klien: Uang makan, Bonus bulanan, Tunjangan jabatan, Bonus target omzet,
/// Potongan izin / sakit / alpa, dll. Nominal di sini = nilai bawaan; nominal tiap karyawan diatur di
/// Gaji karyawan. Hanya owner yang mengubah.
class PayComponentsPage extends ConsumerStatefulWidget {
  const PayComponentsPage({super.key});
  @override
  ConsumerState<PayComponentsPage> createState() => _PayComponentsPageState();
}

class _PayComponentsPageState extends ConsumerState<PayComponentsPage> {
  List<PayComponent>? _list;
  String? _error;
  bool _dirty = false;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final l = [
        for (final m in await ref.read(apiClientProvider).get('/payroll/components') as List)
          PayComponent.fromJson(Map<String, dynamic>.from(m as Map)),
      ];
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

  Future<void> _save() async {
    setState(() => _saving = true);
    try {
      await ref
          .read(apiClientProvider)
          .put('/payroll/components', data: {'components': [for (final c in _list!) c.toJson()]});
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tr('Komponen gaji disimpan'))));
      setState(() => _dirty = false);
      await _load();
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(errorText(e))));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _edit([int? index]) async {
    final cur = index == null ? null : _list![index];
    final name = TextEditingController(text: cur?.name ?? '');
    final amount = TextEditingController(text: (cur?.amount ?? 0) == 0 ? '' : rupiahInput(cur!.amount));
    final minDays = TextEditingController(text: (cur?.minDays ?? 0) == 0 ? '' : '${cur!.minDays}');
    var group = cur?.group ?? 'benefit';
    var basis = cur?.basis ?? 'fixed';
    var absence = cur?.absence ?? 'leave';
    var noAlpha = cur?.noAlpha ?? false;
    const presets = <(String, String, String, String?)>[
      ('Uang makan', 'benefit', 'per_day', null),
      ('Uang transport', 'benefit', 'per_day', null),
      ('Bonus bulanan', 'benefit', 'fixed', null),
      ('Tunjangan jabatan', 'benefit', 'fixed', null),
      ('Bonus target penjualan', 'benefit', 'sales_target', null),
      ('Potongan izin', 'deduction', 'absence', 'leave'),
      ('Potongan sakit', 'deduction', 'absence', 'sick'),
      ('Potongan alpa', 'deduction', 'absence', 'alpha'),
    ];

    final ok = await showAppDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) {
          final isDed = basis == 'absence' || group == 'deduction';
          final err = name.text.trim().isEmpty ? tr('Isi nama komponen') : null;
          String helper() => switch (basis) {
            'per_day' => tr('Nominal × jumlah hari hadir dari absensi.'),
            'sales_target' =>
              tr('Diberikan bila omzet outlet dalam periode gaji mencapai target. Target diatur di tiap periode gaji.'),
            'absence' => switch (absence) {
              'alpha' => tr('Nominal × hari alpa: ada shift di Jadwal yang sudah terbit, tetapi tidak absen.'),
              'sick' => tr('Nominal × hari sakit: pengajuan "Sakit" di Jadwal yang disetujui owner. Isi 0 bila tidak dipotong.'),
              _ => tr('Nominal × hari izin: pengajuan "Izin" di Jadwal yang disetujui owner. Isi 0 bila tidak dipotong.'),
            },
            _ => tr('Nominal tetap tiap periode gaji.'),
          };
          return AlertDialog(
            title: Text(cur == null ? tr('Komponen baru') : tr('Ubah komponen')),
            content: SizedBox(width: 420, child: SingleChildScrollView(
              child: SizedBox(
                width: 420,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (cur == null) ...[
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: [
                          for (final p in presets)
                            ActionChip(
                              label: Text(p.$1),
                              onPressed: () => setS(() {
                                name.text = p.$1;
                                group = p.$2;
                                basis = p.$3;
                                if (p.$4 != null) absence = p.$4!;
                              }),
                            ),
                        ],
                      ),
                      const SizedBox(height: 12),
                    ],
                    TextField(
                      controller: name,
                      maxLength: 40,
                      textCapitalization: TextCapitalization.sentences,
                      onChanged: (_) => setS(() {}),
                      decoration: InputDecoration(labelText: tr('Nama di slip'), counterText: ''),
                    ),
                    const SizedBox(height: 12),
                    DropdownButtonFormField<String>(
                      isExpanded: true,
                      initialValue: basis,
                      decoration: InputDecoration(labelText: tr('Cara hitung')),
                      items: [
                        for (final e in kBasisLabels.entries) DropdownMenuItem(value: e.key, child: Text(e.value)),
                      ],
                      onChanged: (v) => setS(() {
                        basis = v ?? 'fixed';
                        if (basis == 'absence') group = 'deduction';
                        if (basis == 'sales_target') group = 'benefit';
                      }),
                    ),
                    if (basis == 'absence') ...[
                      const SizedBox(height: 12),
                      DropdownButtonFormField<String>(
                        isExpanded: true,
                        initialValue: absence,
                        decoration: InputDecoration(labelText: tr('Dihitung dari')),
                        items: [
                          for (final e in kAbsenceLabels.entries)
                            DropdownMenuItem(value: e.key, child: Text(e.value)),
                        ],
                        onChanged: (v) => setS(() => absence = v ?? 'leave'),
                      ),
                    ],
                    if (basis == 'per_day' || basis == 'fixed') ...[
                      const SizedBox(height: 12),
                      SegmentedButton<String>(
                        segments: [
                          ButtonSegment(value: 'benefit', label: Text(tr('Penerimaan'))),
                          ButtonSegment(value: 'deduction', label: Text(tr('Potongan'))),
                        ],
                        selected: {group},
                        onSelectionChanged: (v) => setS(() => group = v.first),
                      ),
                    ],
                    const SizedBox(height: 12),
                    TextField(
                      controller: amount,
                      keyboardType: TextInputType.number,
                      inputFormatters: const [ThousandsInputFormatter()],
                      decoration: InputDecoration(
                        labelText: tr('Nominal bawaan'),
                        prefixText: tr('Rp '),
                        helperText: helper(),
                        helperMaxLines: 3,
                      ),
                    ),
                    if (!isDed) ...[
                      const SizedBox(height: 12),
                      Text(
                        tr('Syarat (opsional)'),
                        style: GoogleFonts.plusJakartaSans(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                          color: AppColors.muted,
                        ),
                      ),
                      TextField(
                        controller: minDays,
                        keyboardType: TextInputType.number,
                        inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                        decoration: InputDecoration(
                          labelText: tr('Minimal hari hadir'),
                          helperText: tr('Kosong = tanpa syarat. Kurang dari ini = tidak diberikan.'),
                        ),
                      ),
                      CheckboxListTile(
                        contentPadding: EdgeInsets.zero,
                        value: noAlpha,
                        title: Text(tr('Batal bila ada alpa')),
                        subtitle: Text(tr('Ada shift di jadwal terbit tetapi tidak absen')),
                        onChanged: (v) => setS(() => noAlpha = v ?? false),
                      ),
                    ],
                    if (err != null && name.text.isNotEmpty)
                      Text(err, style: GoogleFonts.plusJakartaSans(color: AppColors.danger)),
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
      final isDed = basis == 'absence' || group == 'deduction';
      final c = PayComponent(
        id: cur?.id,
        name: name.text.trim(),
        group: isDed ? 'deduction' : 'benefit',
        basis: basis,
        absence: basis == 'absence' ? absence : null,
        amount: _money(amount.text),
        minDays: isDed ? 0 : _money(minDays.text),
        noAlpha: !isDed && noAlpha,
      );
      setState(() {
        final l = [...?_list];
        if (index == null) {
          l.add(c);
        } else {
          l[index] = c;
        }
        _list = l;
        _dirty = true;
      });
    }
    disposeAfterClose([name, amount, minDays]);
  }

  void _move(int i, int d) {
    final l = [..._list!];
    final j = i + d;
    if (j < 0 || j >= l.length) return;
    final x = l.removeAt(i);
    l.insert(j, x);
    setState(() {
      _list = l;
      _dirty = true;
    });
  }

  @override
  Widget build(BuildContext context) {
    final owner = ref.watch(sessionProvider).value?.user.isOwner ?? false;
    final list = _list;
    return Scaffold(
      appBar: RmsAppBar(title: Text(tr('Komponen gaji'))),
      floatingActionButton: owner && list != null
          ? FloatingActionButton.extended(
              onPressed: () => _edit(),
              icon: const Icon(Icons.add_rounded),
              label: Text(tr('Tambah komponen')),
            )
          : null,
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
      body: list == null
          ? (_error != null
                ? EmptyState(
                    icon: Icons.cloud_off_rounded,
                    title: tr('Gagal memuat'),
                    message: _error,
                    actionLabel: tr('Coba lagi'),
                    actionIcon: Icons.refresh_rounded,
                    onAction: _load,
                  )
                : const SkeletonList())
          : ListView(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 96),
              children: [
                InfoBanner(
                  owner
                      ? tr('Komponen tampil di slip sesuai urutan di sini. Centang komponen yang berlaku untuk tiap karyawan di tab Gaji karyawan (nominalnya bisa beda per orang). Menghapus komponen tidak mengubah slip yang sudah terbit.')
                      : tr('Daftar komponen gaji klien. Hanya owner yang bisa mengubahnya.'),
                ),
                const SizedBox(height: 12),
                if (list.isEmpty)
                  EmptyState(
                    icon: Icons.category_outlined,
                    title: tr('Belum ada komponen'),
                    message: owner
                        ? tr('Contoh: Uang makan per hari hadir, Bonus bulanan, Tunjangan jabatan, Bonus target penjualan, Potongan izin.')
                        : tr('Owner belum menambahkan komponen gaji.'),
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
                        onTap: owner ? () => _edit(i) : null,
                        leading: Icon(
                          list[i].isDeduction ? Icons.remove_circle_outline : Icons.add_circle_outline,
                          color: list[i].isDeduction ? AppColors.danger : AppColors.success,
                        ),
                        title: Text(list[i].name),
                        subtitle: Text(
                          [
                            list[i].basisText,
                            if (list[i].amount > 0) '${rupiah.format(list[i].amount)}${list[i].rateSuffix}',
                            if (list[i].conditions.isNotEmpty) tr('syarat: {0}', [list[i].conditions.join(', ')]),
                          ].join(' • '),
                        ),
                        trailing: !owner
                            ? null
                            : Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  IconButton(
                                    tooltip: tr('Naikkan'),
                                    icon: const Icon(Icons.arrow_upward_rounded, size: 20),
                                    onPressed: i == 0 ? null : () => _move(i, -1),
                                  ),
                                  IconButton(
                                    tooltip: tr('Hapus'),
                                    icon: Icon(Icons.delete_outline_rounded, color: AppColors.danger),
                                    onPressed: () => setState(() {
                                      _list = [...list]..removeAt(i);
                                      _dirty = true;
                                    }),
                                  ),
                                ],
                              ),
                      ),
                    ),
                  ),
              ],
            ),
    );
  }
}
