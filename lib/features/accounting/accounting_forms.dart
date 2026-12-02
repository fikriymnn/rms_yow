import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../core/api/api_exception.dart';
import '../../core/format.dart';
import '../../core/theme/app_colors.dart';
import '../../core/ui/motion.dart';
import '../../core/ui/ui_kit.dart';
import '../../shell/app_bar.dart';
import '../auth/auth_providers.dart';
import 'accounting_api.dart';
import 'accounting_models.dart';
import 'package:rms_yow/core/l10n/l10n.dart';

int _money(String s) => int.tryParse(s.replaceAll(RegExp(r'[^0-9]'), '')) ?? 0;
String _plain(int v) => v == 0 ? '' : rupiahInput(v);
final _digits = [FilteringTextInputFormatter.digitsOnly];

void _toast(BuildContext context, String m) =>
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));

// ---------------------------------------------------------------- mulai pembukuan

/// Tanggal mulai + perlakuan service charge. Mengubahnya memposting ulang semua jurnal otomatis.
Future<AccSettings?> showStartDialog(BuildContext context, WidgetRef ref, AccSettings? cur) async {
  final now = DateTime.now();
  var start = DateTime.tryParse(cur?.startDate ?? '') ?? DateTime(now.year, now.month);
  var mode = cur?.serviceMode ?? 'employee';
  final ok = await showAppDialog<bool>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setS) => AlertDialog(
        title: Text(cur?.started == true ? tr('Pengaturan pembukuan') : tr('Mulai pembukuan')),
        content: SizedBox(width: 420, child: SingleChildScrollView(
          child: SizedBox(
            width: 420,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  tr('Transaksi sejak tanggal ini otomatis dijurnal. Biasanya tanggal 1 awal bulan / awal tahun. Saldo kas, bank, persediaan, dan utang pada tanggal ini diisi di Saldo awal.'),
                  style: GoogleFonts.plusJakartaSans(fontSize: 13, color: AppColors.muted, height: 1.4),
                ),
                const SizedBox(height: 12),
                OutlinedButton.icon(
                  onPressed: cur?.hasClosed == true
                      ? null
                      : () async {
                          final d = await showDatePicker(
                            context: ctx,
                            initialDate: start,
                            firstDate: DateTime(2020),
                            lastDate: DateTime(now.year, now.month, now.day),
                          );
                          if (d != null) setS(() => start = d);
                        },
                  icon: const Icon(Icons.event_outlined, size: 18),
                  label: Text(tr('Mulai {0}', [accDate(accIso(start))])),
                ),
                if (cur?.hasClosed == true)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Text(tr('Tanggal mulai terkunci karena sudah ada bulan yang ditutup.'),
                        style: GoogleFonts.plusJakartaSans(fontSize: 12, color: AppColors.muted)),
                  ),
                const SizedBox(height: 16),
                Text(tr('Service charge'), style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.w700)),
                const SizedBox(height: 8),
                SegmentedButton<String>(
                  segments: [
                    ButtonSegment(value: 'employee', label: Text(tr('Untuk karyawan'))),
                    ButtonSegment(value: 'revenue', label: Text(tr('Pendapatan'))),
                  ],
                  selected: {mode},
                  onSelectionChanged: (v) => setS(() => mode = v.first),
                ),
                const SizedBox(height: 6),
                Text(
                  mode == 'employee'
                      ? tr('Dicatat sebagai utang service charge ke karyawan, berkurang saat dibagikan.')
                      : tr('Service charge diakui sebagai pendapatan restoran.'),
                  style: GoogleFonts.plusJakartaSans(fontSize: 12, color: AppColors.muted),
                ),
              ],
            ),
          ),
        )),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(tr('Batal'))),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(tr('Simpan'))),
        ],
      ),
    ),
  );
  if (ok != true || !context.mounted) return null;
  try {
    final s = await ref
        .read(accountingApiProvider)
        .saveSettings(startDate: accIso(start), serviceMode: mode, journalApproval: cur?.journalApproval ?? false);
    if (context.mounted) _toast(context, tr('Disimpan. Jurnal otomatis disusun ulang.'));
    return s;
  } catch (e) {
    if (context.mounted) _toast(context, errorText(e));
    return null;
  }
}

// ---------------------------------------------------------------- akun

Future<bool?> showAccountDialog(BuildContext context, WidgetRef ref, AccAccount? a) async {
  final code = TextEditingController(text: a?.code ?? '');
  final name = TextEditingController(text: a?.name ?? '');
  var type = a?.type ?? 'expense';
  var isCash = a?.isCash ?? false;
  final res = await showAppDialog<String>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setS) => AlertDialog(
        title: Text(a == null ? tr('Akun baru') : tr('Ubah akun')),
        content: SizedBox(width: 420, child: SingleChildScrollView(
          child: SizedBox(
            width: 400,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextField(
                  controller: code,
                  maxLength: 12,
                  decoration: InputDecoration(labelText: tr('Kode'), hintText: tr('mis. 1-1310'), counterText: ''),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: name,
                  maxLength: 80,
                  decoration: InputDecoration(labelText: tr('Nama akun'), hintText: tr('mis. Bank BCA'), counterText: ''),
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  isExpanded: true,
                  initialValue: type,
                  decoration: InputDecoration(
                    labelText: tr('Tipe'),
                    helperText: a?.used == true ? tr('Tipe akun yang sudah punya transaksi tidak bisa diubah') : null,
                  ),
                  items: [
                    for (final e in kAccTypeLabels.entries) DropdownMenuItem(value: e.key, child: Text(e.value)),
                  ],
                  onChanged: a?.used == true ? null : (v) => setS(() => type = v ?? type),
                ),
                if (type == 'asset')
                  CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    value: isCash,
                    title: Text(tr('Akun kas / bank')),
                    onChanged: (v) => setS(() => isCash = v ?? false),
                  ),
              ],
            ),
          ),
        )),
        actions: [
          if (a != null)
            TextButton(
              onPressed: () => Navigator.pop(ctx, a.active ? 'off' : 'on'),
              child: Text(a.active ? tr('Nonaktifkan') : tr('Aktifkan')),
            ),
          TextButton(onPressed: () => Navigator.pop(ctx), child: Text(tr('Batal'))),
          FilledButton(onPressed: () => Navigator.pop(ctx, 'save'), child: Text(tr('Simpan'))),
        ],
      ),
    ),
  );
  final codeV = code.text.trim(), nameV = name.text.trim();
  disposeAfterClose([code, name]);
  if (res == null || !context.mounted) return null;
  final api = ref.read(accountingApiProvider);
  try {
    if (res == 'save') {
      if (codeV.isEmpty || nameV.isEmpty) {
        _toast(context, tr('Isi kode dan nama akun'));
        return null;
      }
      await api.saveAccount(id: a?.id, code: codeV, name: nameV, type: type, isCash: type == 'asset' && isCash);
    } else {
      await api.setAccountActive(a!.id, res == 'on');
    }
    return true;
  } catch (e) {
    if (context.mounted) _toast(context, errorText(e));
    return null;
  }
}

/// Pilihan akun (aktif) untuk formulir.
class AccountPicker extends StatelessWidget {
  const AccountPicker({super.key, required this.accounts, required this.value, required this.onChanged, this.label});
  final List<AccAccount> accounts;
  final String? value;
  final ValueChanged<String?> onChanged;
  final String? label;

  @override
  Widget build(BuildContext context) => DropdownButtonFormField<String>(
    isExpanded: true,
    initialValue: accounts.any((a) => a.id == value) ? value : null,
    decoration: InputDecoration(labelText: label ?? tr('Akun'), isDense: true),
    items: [
      for (final a in accounts)
        DropdownMenuItem(value: a.id, child: Text(a.label, overflow: TextOverflow.ellipsis)),
    ],
    onChanged: onChanged,
  );
}

// ---------------------------------------------------------------- jurnal

/// Detail jurnal; jurnal manual / saldo awal bisa dibatalkan selama periodenya terbuka.
Future<bool?> showJournalSheet(BuildContext context, WidgetRef ref, Journal j) {
  final user = ref.read(appUserProvider).value;
  final canVoid = j.editable && (user?.can('accounting.journal') ?? false) && (j.kind == 'manual' || j.kind == 'settlement');
  final canDecide = j.pending && (ref.read(sessionProvider).value?.user.isOwner ?? false);
  Future<void> decide(BuildContext ctx, bool approve) async {
    try {
      await ref.read(accountingApiProvider).decideJournal(j.id, approve);
      if (ctx.mounted) Navigator.pop(ctx, true);
    } catch (e) {
      if (ctx.mounted) _toast(ctx, errorText(e));
    }
  }

  return showAppSheet<bool>(
    context: context,
    title: j.memo,
    subtitle: [
      accDate(j.date),
      if (j.number.isNotEmpty) j.number,
      kJournalKindLabels[j.kind] ?? j.kind,
      if (j.outletName.isNotEmpty) j.outletName,
      if (j.createdByName.isNotEmpty) tr('oleh {0}', [j.createdByName]),
      if (j.pending) tr('MENUNGGU PERSETUJUAN'),
    ].join(' • '),
    builder: (ctx) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final l in j.lines)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('${l.code}  ${l.name}', style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.w600)),
                      if (l.memo.isNotEmpty)
                        Text(l.memo, style: GoogleFonts.plusJakartaSans(fontSize: 12, color: AppColors.muted)),
                    ],
                  ),
                ),
                SizedBox(
                  width: 110,
                  child: Text(l.debit == 0 ? '' : rupiah.format(l.debit), textAlign: TextAlign.right),
                ),
                SizedBox(
                  width: 110,
                  child: Text(l.credit == 0 ? '' : rupiah.format(l.credit), textAlign: TextAlign.right),
                ),
              ],
            ),
          ),
        const Divider(),
        Row(
          children: [
            Expanded(child: Text(tr('Total'))),
            Text(rupiah.format(j.total), style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.w800)),
          ],
        ),
        if (j.kind == 'auto')
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Text(
              tr('Jurnal otomatis dari transaksi. Untuk mengubahnya, ubah transaksi asalnya.'),
              style: GoogleFonts.plusJakartaSans(fontSize: 12.5, color: AppColors.muted),
            ),
          ),
        if (canDecide)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    style: OutlinedButton.styleFrom(foregroundColor: AppColors.danger),
                    onPressed: () => decide(ctx, false),
                    child: Text(tr('Tolak')),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(child: FilledButton(onPressed: () => decide(ctx, true), child: Text(tr('Setujui')))),
              ],
            ),
          ),
        if (canVoid)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: OutlinedButton.icon(
              style: OutlinedButton.styleFrom(foregroundColor: AppColors.danger),
              onPressed: () async {
                try {
                  await ref.read(accountingApiProvider).voidJournal(j.id);
                  if (ctx.mounted) Navigator.pop(ctx, true);
                } catch (e) {
                  if (ctx.mounted) _toast(ctx, errorText(e));
                }
              },
              icon: const Icon(Icons.block_rounded),
              label: Text(tr('Batalkan jurnal')),
            ),
          ),
      ],
    ),
  );
}

class _LineCtl {
  String? departmentId;
  _LineCtl({this.accountId, int debit = 0, int credit = 0})
    : debit = TextEditingController(text: _plain(debit)),
      credit = TextEditingController(text: _plain(credit));
  String? accountId;
  final TextEditingController debit;
  final TextEditingController credit;
  final memo = TextEditingController();
  void dispose() {
    debit.dispose();
    credit.dispose();
    memo.dispose();
  }
}

/// Jurnal umum manual: setor pajak, pencairan QRIS / GoFood, setoran laci ke bank, prive, dll.
class JournalFormPage extends ConsumerStatefulWidget {
  const JournalFormPage({super.key, this.settings, this.outlets = const [], this.outletId});
  /// Menentukan contoh cepat & departemen yang tampil (sesuai modul aktif).
  final AccSettings? settings;
  final List<OutletInfo> outlets;
  final String? outletId;
  @override
  ConsumerState<JournalFormPage> createState() => _JournalFormPageState();
}

class _JournalFormPageState extends ConsumerState<JournalFormPage> {
  List<AccAccount>? _accounts;
  List<AccDepartment> _depts = const [];
  DateTime _date = DateTime.now();
  late String? _outletId = widget.outletId ?? ref.read(sessionProvider).value?.outlet?.id;
  final _memo = TextEditingController();
  final _lines = [_LineCtl(), _LineCtl()];
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    ref.read(accountingApiProvider).accounts().then((l) {
      if (mounted) setState(() => _accounts = [for (final a in l) if (a.active) a]);
    });
    if (widget.settings?.pro ?? true) {
      ref.read(accountingApiProvider).departments().then((l) {
        if (mounted) setState(() => _depts = [for (final d in l) if (d.active) d]);
      });
    }
  }

  @override
  void dispose() {
    _memo.dispose();
    for (final l in _lines) {
      l.dispose();
    }
    super.dispose();
  }

  int get _debit => _lines.fold(0, (s, l) => s + _money(l.debit.text));
  int get _credit => _lines.fold(0, (s, l) => s + _money(l.credit.text));

  /// Contoh cepat jurnal yang sering dipakai restoran.
  void _preset(String kind) {
    final a = _accounts ?? const <AccAccount>[];
    String? code(String c) => a.where((x) => x.code == c).firstOrNull?.id;
    final (memo, dr, cr) = switch (kind) {
      'deposit' => (tr('Setor kas laci ke bank'), '1-1300', '1-1100'),
      'transfer' => (tr('Transfer kas / bank'), '1-1300', '1-1200'),
      'qris' => (tr('Pencairan QRIS / EDC'), '1-1300', '1-1400'),
      'online' => (tr('Pencairan GoFood / GrabFood / ShopeeFood'), '1-1300', '1-1500'),
      'tax' => (tr('Setor PB1'), '2-1300', '1-1300'),
      'salary' => (tr('Bayar gaji'), '2-1200', '1-1300'),
      'service' => (tr('Bagikan service charge'), '2-1600', '1-1200'),
      _ => (tr('Prive / ambil uang pemilik'), '3-2000', '1-1200'),
    };
    setState(() {
      _memo.text = memo;
      // controller lama masih terpasang di TextField sampai frame berikut -> buang belakangan
      disposeAfterClose([for (final l in _lines) ...[l.debit, l.credit, l.memo]]);
      _lines
        ..clear()
        ..add(_LineCtl(accountId: code(dr)))
        ..add(_LineCtl(accountId: code(cr)));
      if (kind == 'qris' || kind == 'online') {
        _lines.insert(1, _LineCtl(accountId: code(kind == 'qris' ? '6-5000' : '6-4000')));
      }
    });
  }

  Future<void> _save() async {
    final lines = [
      for (final l in _lines)
        if (l.accountId != null && (_money(l.debit.text) > 0 || _money(l.credit.text) > 0))
          (
            accountId: l.accountId!,
            debit: _money(l.debit.text),
            credit: _money(l.credit.text),
            memo: l.memo.text.trim(),
            departmentId: l.departmentId,
          ),
    ];
    if (_memo.text.trim().isEmpty || lines.length < 2) {
      _toast(context, tr('Isi keterangan dan minimal 2 baris akun bernilai'));
      return;
    }
    if (_debit != _credit) {
      _toast(context, tr('Total debit dan kredit harus sama'));
      return;
    }
    if (lines.any((l) => l.debit > 0 && l.credit > 0)) {
      _toast(context, tr('Satu baris hanya debit ATAU kredit'));
      return;
    }
    setState(() => _saving = true);
    try {
      final j = await ref.read(accountingApiProvider).createJournal(
        date: accIso(_date),
        outletId: _outletId,
        memo: _memo.text.trim(),
        lines: lines,
      );
      if (!mounted) return;
      if (j.pending) _toast(context, tr('Jurnal diajukan, masuk buku setelah disetujui owner'));
      Navigator.pop(context, true);
    } catch (e) {
      if (mounted) _toast(context, errorText(e));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final accs = _accounts;
    final balanced = _debit == _credit && _debit > 0;
    return Scaffold(
      appBar: RmsAppBar(title: Text(tr('Jurnal Umum'))),
      bottomNavigationBar: BottomActionBar(
        top: Row(
          children: [
            Expanded(child: Text(tr('Debit {0} • Kredit {1}', [rupiah.format(_debit), rupiah.format(_credit)]))),
            StatusPill(balanced ? tr('Seimbang') : tr('Belum seimbang'), tone: balanced ? Tone.success : Tone.warning),
          ],
        ),
        children: [
          FilledButton.icon(
            onPressed: _saving || accs == null ? null : _save,
            icon: const Icon(Icons.save_outlined),
            label: Text(_saving ? tr('Menyimpan…') : tr('Simpan jurnal')),
          ),
        ],
      ),
      body: accs == null
          ? const Center(child: AppLoader())
          : ListView(
              padding: formPagePadding(context),
              children: [
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final p in [
                      ('deposit', tr('Setor ke bank')),
                      ('transfer', tr('Transfer kas/bank')),
                      ('qris', tr('Pencairan QRIS')),
                      ('online', tr('Pencairan GoFood/Grab')),
                      ('tax', tr('Setor PB1')),
                      if (widget.settings?.has('payroll') ?? true) ('salary', tr('Bayar gaji')),
                      if ((widget.settings?.serviceMode ?? 'employee') == 'employee') ('service', tr('Bagikan service')),
                      ('prive', tr('Prive')),
                    ])
                      ActionChip(label: Text(p.$2), onPressed: () => _preset(p.$1)),
                  ],
                ),
                const SizedBox(height: 12),
                OutlinedButton.icon(
                  onPressed: () async {
                    final d = await showDatePicker(
                      context: context,
                      initialDate: _date,
                      firstDate: DateTime(2020),
                      lastDate: DateTime.now(),
                    );
                    if (d != null) setState(() => _date = d);
                  },
                  icon: const Icon(Icons.event_outlined, size: 18),
                  label: Text(tr('Tanggal {0}', [accDate(accIso(_date))])),
                ),
                if (widget.outlets.length > 1) ...[
                  const SizedBox(height: 12),
                  DropdownButtonFormField<String?>(
                    isExpanded: true,
                    initialValue: _outletId,
                    decoration: InputDecoration(labelText: tr('Outlet')),
                    items: [
                      DropdownMenuItem<String?>(value: null, child: Text(tr('Pusat (tanpa outlet)'))),
                      for (final o in widget.outlets) DropdownMenuItem<String?>(value: o.id, child: Text(o.name)),
                    ],
                    onChanged: (v) => setState(() => _outletId = v),
                  ),
                ],
                const SizedBox(height: 12),
                TextField(
                  controller: _memo,
                  maxLength: 255,
                  decoration: InputDecoration(labelText: tr('Keterangan'), counterText: ''),
                ),
                const SizedBox(height: 8),
                for (var i = 0; i < _lines.length; i++)
                  Container(
                    margin: const EdgeInsets.only(top: 10),
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: AppColors.surface,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: AppColors.border),
                    ),
                    child: Column(
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: AccountPicker(
                                key: ValueKey('acc_${identityHashCode(_lines[i])}'),
                                accounts: accs,
                                value: _lines[i].accountId,
                                onChanged: (v) => setState(() => _lines[i].accountId = v),
                              ),
                            ),
                            IconButton(
                              tooltip: tr('Hapus baris'),
                              onPressed: _lines.length <= 2
                                  ? null
                                  : () => setState(() {
                                      disposeAfterClose([_lines[i].debit, _lines[i].credit, _lines[i].memo]);
                                      _lines.removeAt(i);
                                    }),
                              icon: const Icon(Icons.close_rounded),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Row(
                          children: [
                            Expanded(
                              child: TextField(
                                controller: _lines[i].debit,
                                keyboardType: TextInputType.number,
                                inputFormatters: const [ThousandsInputFormatter()],
                                onChanged: (_) => setState(() {}),
                                decoration: InputDecoration(labelText: tr('Debit'), prefixText: tr('Rp '), isDense: true),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: TextField(
                                controller: _lines[i].credit,
                                keyboardType: TextInputType.number,
                                inputFormatters: const [ThousandsInputFormatter()],
                                onChanged: (_) => setState(() {}),
                                decoration: InputDecoration(labelText: tr('Kredit'), prefixText: tr('Rp '), isDense: true),
                              ),
                            ),
                          ],
                        ),
                        if (_depts.isNotEmpty) ...[
                          const SizedBox(height: 8),
                          DropdownButtonFormField<String?>(
                            key: ValueKey('dept_${identityHashCode(_lines[i])}'),
                            isExpanded: true,
                            initialValue: _depts.any((d) => d.id == _lines[i].departmentId) ? _lines[i].departmentId : null,
                            decoration: InputDecoration(labelText: tr('Departemen'), isDense: true),
                            items: [
                              DropdownMenuItem<String?>(value: null, child: Text(tr('Tanpa departemen'))),
                              for (final d in _depts) DropdownMenuItem<String?>(value: d.id, child: Text(d.name)),
                            ],
                            onChanged: (v) => setState(() => _lines[i].departmentId = v),
                          ),
                        ],
                      ],
                    ),
                  ),
                const SizedBox(height: 10),
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    onPressed: () => setState(() => _lines.add(_LineCtl())),
                    icon: const Icon(Icons.add_rounded),
                    label: Text(tr('Tambah baris')),
                  ),
                ),
                const SizedBox(height: 80),
              ],
            ),
    );
  }
}

// ---------------------------------------------------------------- saldo awal

class OpeningPage extends ConsumerStatefulWidget {
  const OpeningPage({super.key});
  @override
  ConsumerState<OpeningPage> createState() => _OpeningPageState();
}

class _OpeningPageState extends ConsumerState<OpeningPage> {
  List<AccAccount>? _accounts;
  final Map<String, TextEditingController> _amt = {};
  String? _error;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final api = ref.read(accountingApiProvider);
      final accs = [for (final a in await api.accounts()) if (a.active && isBalanceSheetType(a.type)) a];
      final op = await api.opening();
      final vals = <String, int>{};
      for (final l in op?.lines ?? const <JournalLine>[]) {
        final a = accs.where((x) => x.id == l.accountId).firstOrNull;
        if (a == null) continue;
        vals[a.id] = isDebitType(a.type) ? l.debit - l.credit : l.credit - l.debit;
      }
      if (!mounted) return;
      setState(() {
        _accounts = accs;
        for (final a in accs) {
          _amt[a.id] = TextEditingController(text: _plain(vals[a.id] ?? 0));
        }
      });
    } catch (e) {
      if (mounted) setState(() => _error = errorText(e));
    }
  }

  @override
  void dispose() {
    for (final c in _amt.values) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    // modal pemilik diisi otomatis dari selisih aset - kewajiban (kecuali diisi sendiri)
    final lines = <({String accountId, int debit, int credit})>[];
    for (final a in _accounts!) {
      final v = _money(_amt[a.id]!.text);
      if (v == 0) continue;
      lines.add(isDebitType(a.type) ? (accountId: a.id, debit: v, credit: 0) : (accountId: a.id, debit: 0, credit: v));
    }
    setState(() => _saving = true);
    try {
      await ref.read(accountingApiProvider).saveOpening(lines);
      if (!mounted) return;
      _toast(context, tr('Saldo awal disimpan'));
      Navigator.pop(context);
    } catch (e) {
      if (mounted) _toast(context, errorText(e));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final accs = _accounts;
    return Scaffold(
      appBar: RmsAppBar(title: Text(tr('Saldo awal'))),
      bottomNavigationBar: accs == null
          ? null
          : BottomActionBar(
              children: [
                FilledButton.icon(
                  onPressed: _saving ? null : _save,
                  icon: const Icon(Icons.save_outlined),
                  label: Text(_saving ? tr('Menyimpan…') : tr('Simpan saldo awal')),
                ),
              ],
            ),
      body: accs == null
          ? (_error != null ? EmptyState(icon: Icons.error_outline, title: tr('Gagal memuat'), message: _error) : const Center(child: AppLoader()))
          : ListView(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
              children: [
                InfoBanner(
                  tr('Isi saldo pada tanggal mulai pembukuan (lihat rekening koran, hitung kas, stok, dan utang). Modal pemilik terisi otomatis dari selisih aset dan liabilitas bila tidak diisi.'),
                ),
                for (final t in const ['asset', 'liability', 'equity']) ...[
                  Padding(
                    padding: const EdgeInsets.fromLTRB(4, 16, 4, 4),
                    child: Text(kAccTypeLabels[t]!.toUpperCase(),
                        style: GoogleFonts.plusJakartaSans(fontSize: 12, fontWeight: FontWeight.w800, color: AppColors.muted)),
                  ),
                  for (final a in accs.where((a) => a.type == t))
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: TextField(
                        controller: _amt[a.id],
                        keyboardType: TextInputType.number,
                        inputFormatters: const [ThousandsInputFormatter()],
                        decoration: InputDecoration(labelText: a.label, prefixText: tr('Rp '), isDense: true),
                      ),
                    ),
                ],
              ],
            ),
    );
  }
}

// ---------------------------------------------------------------- pemetaan

class MappingsPage extends ConsumerStatefulWidget {
  const MappingsPage({super.key});
  @override
  ConsumerState<MappingsPage> createState() => _MappingsPageState();
}

class _MappingsPageState extends ConsumerState<MappingsPage> {
  List<AccAccount>? _accounts;
  List<AccMappingItem> _items = const [];
  final Map<String, String> _changed = {};
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final api = ref.read(accountingApiProvider);
      final accs = [for (final a in await api.accounts()) if (a.active) a];
      final items = await api.mappings();
      if (mounted) {
        setState(() {
          _accounts = accs;
          _items = items;
        });
      }
    } catch (e) {
      if (mounted) setState(() => _error = errorText(e));
    }
  }

  Future<void> _save() async {
    setState(() => _saving = true);
    try {
      await ref.read(accountingApiProvider).saveMappings(_changed);
      if (!mounted) return;
      _toast(context, tr('Pemetaan disimpan. Jurnal otomatis disusun ulang.'));
      Navigator.pop(context);
    } catch (e) {
      if (mounted) _toast(context, errorText(e));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final accs = _accounts;
    return Scaffold(
      appBar: RmsAppBar(title: Text(tr('Akun Default'))),
      bottomNavigationBar: _changed.isEmpty
          ? null
          : BottomActionBar(
              children: [
                FilledButton.icon(
                  onPressed: _saving ? null : _save,
                  icon: const Icon(Icons.save_outlined),
                  label: Text(_saving ? tr('Menyimpan…') : tr('Simpan ({0})', [_changed.length])),
                ),
              ],
            ),
      body: accs == null
          ? (_error != null ? EmptyState(icon: Icons.error_outline, title: tr('Gagal memuat'), message: _error) : const Center(child: AppLoader()))
          : ListView(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
              children: [
                InfoBanner(
                  tr('Akun yang dipakai saat transaksi RMS dijurnal otomatis. Mengubahnya menyusun ulang jurnal otomatis (bulan yang sudah ditutup dikoreksi di bulan berjalan).'),
                ),
                for (final m in _items)
                  Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: AccountPicker(
                      accounts: accs,
                      label: m.label,
                      value: _changed[m.key] ?? m.accountId,
                      onChanged: (v) => setState(() {
                        if (v == null || v == m.accountId) {
                          _changed.remove(m.key);
                        } else {
                          _changed[m.key] = v;
                        }
                      }),
                    ),
                  ),
              ],
            ),
    );
  }
}

// ---------------------------------------------------------------- buku besar

class LedgerPage extends ConsumerStatefulWidget {
  const LedgerPage({super.key, required this.accountId, required this.from, required this.to, this.outletId});
  final String accountId;
  final String from;
  final String to;
  final String? outletId;
  @override
  ConsumerState<LedgerPage> createState() => _LedgerPageState();
}

class _LedgerPageState extends ConsumerState<LedgerPage> {
  late final Future<Ledger> _future = ref
      .read(accountingApiProvider)
      .ledger(widget.accountId, widget.from, widget.to, outletId: widget.outletId);

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<Ledger>(
      future: _future,
      builder: (context, snap) {
        final l = snap.data;
        final muted = GoogleFonts.plusJakartaSans(fontSize: 12, color: AppColors.muted);
        return Scaffold(
          appBar: RmsAppBar(title: Text(l == null ? tr('Buku besar') : l.account.label)),
          body: snap.hasError
              ? EmptyState(icon: Icons.error_outline, title: tr('Gagal memuat'), message: errorText(snap.error!))
              : l == null
              ? const Center(child: AppLoader())
              : ListView(
                  padding: const EdgeInsets.all(16),
                  children: [
                    Text('${accDate(widget.from)} – ${accDate(widget.to)}', style: muted),
                    const SizedBox(height: 8),
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(tr('Saldo awal')),
                      trailing: Text(rupiah.format(l.opening), style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.w700)),
                    ),
                    const Divider(height: 1),
                    if (l.rows.isEmpty)
                      Padding(
                        padding: EdgeInsets.symmetric(vertical: 24),
                        child: Center(child: Text(tr('Tidak ada mutasi di periode ini'))),
                      ),
                    for (final r in l.rows)
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        dense: true,
                        title: Text(r.memo, maxLines: 2, overflow: TextOverflow.ellipsis),
                        subtitle: Text([accDate(r.date), if (r.number.isNotEmpty) r.number].join(' • ')),
                        trailing: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            Text(
                              r.debit > 0 ? 'D ${rupiah.format(r.debit)}' : 'K ${rupiah.format(r.credit)}',
                              style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.w600),
                            ),
                            Text(rupiah.format(r.balance), style: muted),
                          ],
                        ),
                        onTap: () async {
                          final j = await ref.read(accountingApiProvider).journal(r.journalId);
                          if (context.mounted) await showJournalSheet(context, ref, j);
                        },
                      ),
                    const Divider(height: 1),
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(tr('Saldo akhir')),
                      trailing: Text(rupiah.format(l.closing),
                          style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.w800, color: AppColors.primary)),
                    ),
                  ],
                ),
        );
      },
    );
  }
}
