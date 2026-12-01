import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';

import '../../core/api/api_exception.dart';
import '../../core/format.dart';
import '../../core/theme/app_colors.dart';
import '../../core/ui/motion.dart';
import '../../core/ui/ui_kit.dart';
import '../../shell/app_bar.dart';
import '../auth/auth_providers.dart';
import 'accounting_api.dart';
import 'accounting_forms.dart';
import 'accounting_models.dart';

// Tahap 4: Aset tetap, Anggaran vs realisasi, Departemen, Catatan aktivitas.

int _money(String s) => int.tryParse(s.replaceAll(RegExp(r'[^0-9]'), '')) ?? 0;
String _plain(int v) => v == 0 ? '' : '$v';
final _digits = [FilteringTextInputFormatter.digitsOnly];
TextStyle get _muted => GoogleFonts.plusJakartaSans(fontSize: 12, color: AppColors.muted);

void _toast(BuildContext context, String m) =>
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));

Widget _box({required Widget child}) => Container(
  margin: const EdgeInsets.only(bottom: 10),
  padding: const EdgeInsets.all(14),
  decoration: BoxDecoration(
    color: AppColors.surface,
    borderRadius: BorderRadius.circular(16),
    border: Border.all(color: AppColors.border),
  ),
  child: child,
);

// ================================================================ aset tetap

class AccAssetsTab extends ConsumerStatefulWidget {
  const AccAssetsTab({super.key, this.outletId, this.outlets = const [], required this.startDate});
  final String? outletId;
  final List<OutletInfo> outlets;
  final String startDate;
  @override
  ConsumerState<AccAssetsTab> createState() => _AccAssetsTabState();
}

class _AccAssetsTabState extends ConsumerState<AccAssetsTab> {
  late Future<List<AccAsset>> _future = ref.read(accountingApiProvider).assets(outletId: widget.outletId);

  void _reload() => setState(() {
    _future = ref.read(accountingApiProvider).assets(outletId: widget.outletId);
  });

  @override
  void didUpdateWidget(covariant AccAssetsTab old) {
    super.didUpdateWidget(old);
    if (old.outletId != widget.outletId) _reload();
  }

  Future<void> _edit([AccAsset? a]) async {
    final ok = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (_) => AssetFormPage(asset: a, outlets: widget.outlets, outletId: widget.outletId, startDate: widget.startDate),
      ),
    );
    if (ok == true) _reload();
  }

  Future<void> _dispose(AccAsset a) async {
    final cash = [for (final x in await ref.read(accountingApiProvider).accounts()) if (x.active && x.isCash) x];
    if (!mounted) return;
    final amount = TextEditingController();
    final note = TextEditingController();
    String? account = cash.firstOrNull?.id;
    var day = DateTime.now();
    final ok = await showAppDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) => AlertDialog(
          title: Text('Lepas ${a.name}'),
          content: SingleChildScrollView(
            child: SizedBox(
              width: 400,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text('Nilai buku ${rupiah.format(a.bookValue)}. Isi 0 bila dibuang / rusak. Selisih harga jual dan nilai '
                      'buku dicatat sebagai laba / rugi pelepasan aset.', style: _muted),
                  const SizedBox(height: 12),
                  TextField(
                    controller: amount,
                    keyboardType: TextInputType.number,
                    inputFormatters: _digits,
                    onChanged: (_) => setS(() {}),
                    decoration: const InputDecoration(labelText: 'Harga jual', prefixText: 'Rp '),
                  ),
                  if (_money(amount.text) > 0) ...[
                    const SizedBox(height: 12),
                    AccountPicker(accounts: cash, value: account, label: 'Uang masuk ke', onChanged: (v) => setS(() => account = v)),
                  ],
                  const SizedBox(height: 12),
                  OutlinedButton.icon(
                    onPressed: () async {
                      final d = await showDatePicker(
                        context: ctx,
                        initialDate: day,
                        firstDate: DateTime.tryParse(a.acquiredDate) ?? DateTime(2020),
                        lastDate: DateTime.now(),
                      );
                      if (d != null) setS(() => day = d);
                    },
                    icon: const Icon(Icons.event_outlined, size: 18),
                    label: Text('Tanggal ${accDate(accIso(day))}'),
                  ),
                  const SizedBox(height: 12),
                  TextField(controller: note, maxLength: 255, decoration: const InputDecoration(labelText: 'Catatan', counterText: '')),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Batal')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Lepas aset')),
          ],
        ),
      ),
    );
    final amt = _money(amount.text), n = note.text.trim();
    disposeAfterClose([amount, note]);
    if (ok != true) return;
    try {
      await ref.read(accountingApiProvider).disposeAsset(a.id, date: accIso(day), amount: amt, accountId: amt > 0 ? account : null, note: n);
      if (mounted) _toast(context, 'Aset dilepas');
      _reload();
    } catch (e) {
      if (mounted) _toast(context, errorText(e));
    }
  }

  Future<void> _open(AccAsset a, bool manage) async {
    if (!manage) return;
    final v = await showChoiceSheet<String>(
      context: context,
      title: a.name,
      subtitle: 'Nilai buku ${rupiah.format(a.bookValue)}',
      choices: [
        if (!a.disposed) const SheetChoice(value: 'edit', icon: Icons.edit_outlined, label: 'Ubah'),
        if (!a.disposed) const SheetChoice(value: 'dispose', icon: Icons.sell_outlined, label: 'Jual / buang (lepas aset)'),
        const SheetChoice(value: 'delete', icon: Icons.delete_outline_rounded, label: 'Hapus (salah input)', destructive: true),
      ],
    );
    if (!mounted || v == null) return;
    if (v == 'edit') return _edit(a);
    if (v == 'dispose') return _dispose(a);
    try {
      await ref.read(accountingApiProvider).deleteAsset(a.id);
      _reload();
    } catch (e) {
      if (mounted) _toast(context, errorText(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    final manage = ref.watch(appUserProvider).value?.can('accounting.manage') ?? false;
    return Scaffold(
      backgroundColor: Colors.transparent,
      floatingActionButton: manage
          ? FloatingActionButton.extended(onPressed: () => _edit(), icon: const Icon(Icons.add_rounded), label: const Text('Tambah aset'))
          : null,
      body: FutureBuilder<List<AccAsset>>(
        future: _future,
        builder: (context, snap) {
          if (snap.hasError) return EmptyState(icon: Icons.error_outline, title: 'Gagal memuat', message: errorText(snap.error!));
          if (snap.connectionState != ConnectionState.done) return const Center(child: AppLoader());
          final list = snap.data!;
          final active = [for (final a in list) if (!a.disposed) a];
          return RefreshIndicator(
            onRefresh: () async => _reload(),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 96),
              children: [
                _box(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text('Nilai buku aset tetap', style: _muted),
                      Text(rupiah.format(active.fold<int>(0, (s, a) => s + a.bookValue)),
                          style: GoogleFonts.plusJakartaSans(fontSize: 22, fontWeight: FontWeight.w800, color: AppColors.primary)),
                      Text('Penyusutan per bulan ${rupiah.format(active.fold<int>(0, (s, a) => s + (a.monthsLeft > 0 ? a.monthly : 0)))} • '
                          'dijurnal otomatis tiap akhir bulan (garis lurus)', style: _muted),
                    ],
                  ),
                ),
                if (list.isEmpty)
                  const EmptyState(
                    icon: Icons.chair_outlined,
                    title: 'Belum ada aset tetap',
                    message: 'Peralatan dapur, mesin kopi, furnitur, renovasi, kendaraan, dll.',
                  ),
                for (final a in list)
                  _box(
                    child: InkWell(
                      onTap: () => _open(a, manage),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(a.name, style: GoogleFonts.plusJakartaSans(fontSize: 15, fontWeight: FontWeight.w700)),
                                Text(
                                  [
                                    if (a.category.isNotEmpty) a.category,
                                    'perolehan ${accDate(a.acquiredDate)} ${rupiah.format(a.cost)}',
                                    if (a.disposed)
                                      'dilepas ${accDate(a.disposedDate ?? '')}'
                                    else
                                      '${rupiah.format(a.monthly)}/bln • sisa ${a.monthsLeft} bln',
                                  ].join(' • '),
                                  style: _muted,
                                ),
                              ],
                            ),
                          ),
                          if (a.disposed)
                            const StatusPill('Dilepas')
                          else
                            Text(rupiah.format(a.bookValue), style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.w800)),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          );
        },
      ),
    );
  }
}

class AssetFormPage extends ConsumerStatefulWidget {
  const AssetFormPage({super.key, this.asset, this.outlets = const [], this.outletId, required this.startDate});
  final AccAsset? asset;
  final List<OutletInfo> outlets;
  final String? outletId;
  final String startDate;
  @override
  ConsumerState<AssetFormPage> createState() => _AssetFormPageState();
}

class _AssetFormPageState extends ConsumerState<AssetFormPage> {
  late final AccAsset? a = widget.asset;
  late final _name = TextEditingController(text: a?.name ?? '');
  late final _category = TextEditingController(text: a?.category ?? '');
  late final _cost = TextEditingController(text: _plain(a?.cost ?? 0));
  late final _salvage = TextEditingController(text: _plain(a?.salvage ?? 0));
  late final _life = TextEditingController(text: '${a?.lifeMonths ?? 48}');
  late final _accum = TextEditingController(text: _plain(a?.openingAccum ?? 0));
  late final _note = TextEditingController(text: a?.note ?? '');
  late DateTime _date = DateTime.tryParse(a?.acquiredDate ?? '') ?? DateTime.now();
  late String? _outlet = a?.outletId ?? widget.outletId ?? widget.outlets.firstOrNull?.id ?? ref.read(sessionProvider).value?.outlet?.id;
  late String? _dept = a?.departmentId;
  late String? _paid = a?.paidAccountId;
  List<AccAccount> _payAccounts = const [];
  List<AccDepartment> _depts = const [];
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final api = ref.read(accountingApiProvider);
    api.accounts().then((l) {
      if (mounted) {
        setState(() => _payAccounts = [for (final x in l) if (x.active && (x.isCash || x.type == 'liability')) x]);
      }
    });
    api.departments().then((l) {
      if (mounted) setState(() => _depts = [for (final d in l) if (d.active) d]);
    });
  }

  @override
  void dispose() {
    for (final c in [_name, _category, _cost, _salvage, _life, _accum, _note]) {
      c.dispose();
    }
    super.dispose();
  }

  bool get _old => accIso(_date).compareTo(widget.startDate) < 0;

  Future<void> _save() async {
    if (_name.text.trim().isEmpty || _money(_cost.text) <= 0 || _money(_life.text) <= 0) {
      _toast(context, 'Isi nama, harga perolehan, dan umur');
      return;
    }
    setState(() => _saving = true);
    try {
      await ref.read(accountingApiProvider).saveAsset(a?.id, {
        'name': _name.text.trim(),
        'category': _category.text.trim(),
        'outlet_id': _outlet,
        'department_id': _dept,
        'acquired_date': accIso(_date),
        'cost': _money(_cost.text),
        'salvage': _money(_salvage.text),
        'life_months': _money(_life.text),
        'paid_account_id': _old ? null : _paid,
        'opening_accum': _old ? _money(_accum.text) : 0,
        'note': _note.text.trim(),
      });
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) _toast(context, errorText(e));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final cost = _money(_cost.text), life = _money(_life.text);
    final monthly = life > 0 ? ((cost - _money(_salvage.text)) / life).ceil() : 0;
    Widget gap() => const SizedBox(height: 12);
    return Scaffold(
      appBar: RmsAppBar(title: Text(a == null ? 'Aset baru' : 'Ubah aset')),
      bottomNavigationBar: BottomActionBar(
        top: Text('Penyusutan ${rupiah.format(monthly < 0 ? 0 : monthly)} per bulan, mulai bulan setelah perolehan', style: _muted),
        children: [
          FilledButton.icon(
            onPressed: _saving ? null : _save,
            icon: const Icon(Icons.save_outlined),
            label: Text(_saving ? 'Menyimpan…' : 'Simpan aset'),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          TextField(controller: _name, maxLength: 100, decoration: const InputDecoration(labelText: 'Nama aset', counterText: '')),
          gap(),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final c in kAssetCategories)
                ChoiceChip(
                  label: Text(c.$1),
                  selected: _category.text == c.$1,
                  onSelected: (_) => setState(() {
                    _category.text = c.$1;
                    _life.text = '${c.$2}';
                  }),
                ),
            ],
          ),
          gap(),
          OutlinedButton.icon(
            onPressed: () async {
              final d = await showDatePicker(context: context, initialDate: _date, firstDate: DateTime(1990), lastDate: DateTime.now());
              if (d != null) setState(() => _date = d);
            },
            icon: const Icon(Icons.event_outlined, size: 18),
            label: Text('Tanggal perolehan ${accDate(accIso(_date))}'),
          ),
          gap(),
          TextField(
            controller: _cost,
            keyboardType: TextInputType.number,
            inputFormatters: _digits,
            onChanged: (_) => setState(() {}),
            decoration: const InputDecoration(labelText: 'Harga perolehan', prefixText: 'Rp '),
          ),
          gap(),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _life,
                  keyboardType: TextInputType.number,
                  inputFormatters: _digits,
                  onChanged: (_) => setState(() {}),
                  decoration: const InputDecoration(labelText: 'Umur', suffixText: 'bulan'),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: TextField(
                  controller: _salvage,
                  keyboardType: TextInputType.number,
                  inputFormatters: _digits,
                  onChanged: (_) => setState(() {}),
                  decoration: const InputDecoration(labelText: 'Nilai sisa', prefixText: 'Rp '),
                ),
              ),
            ],
          ),
          gap(),
          if (_old) ...[
            InfoBanner('Dibeli sebelum mulai pembukuan (${accDate(widget.startDate)}): dicatat sebagai saldo awal aset.'),
            gap(),
            TextField(
              controller: _accum,
              keyboardType: TextInputType.number,
              inputFormatters: _digits,
              decoration: const InputDecoration(
                labelText: 'Akumulasi penyusutan s.d. mulai pembukuan',
                prefixText: 'Rp ',
                helperText: 'Kosongkan bila belum pernah disusutkan',
              ),
            ),
          ] else
            DropdownButtonFormField<String?>(
              isExpanded: true,
              initialValue: _payAccounts.any((x) => x.id == _paid) ? _paid : null,
              decoration: const InputDecoration(labelText: 'Dibayar dari'),
              items: [
                const DropdownMenuItem<String?>(value: null, child: Text('Belum dibayar (utang supplier)')),
                for (final x in _payAccounts) DropdownMenuItem<String?>(value: x.id, child: Text(x.label, overflow: TextOverflow.ellipsis)),
              ],
              onChanged: (v) => setState(() => _paid = v),
            ),
          if (widget.outlets.length > 1) ...[
            gap(),
            DropdownButtonFormField<String?>(
              isExpanded: true,
              initialValue: _outlet,
              decoration: const InputDecoration(labelText: 'Outlet'),
              items: [
                const DropdownMenuItem<String?>(value: null, child: Text('Pusat')),
                for (final o in widget.outlets) DropdownMenuItem<String?>(value: o.id, child: Text(o.name)),
              ],
              onChanged: (v) => setState(() => _outlet = v),
            ),
          ],
          if (_depts.isNotEmpty) ...[
            gap(),
            DropdownButtonFormField<String?>(
              isExpanded: true,
              initialValue: _depts.any((d) => d.id == _dept) ? _dept : null,
              decoration: const InputDecoration(labelText: 'Departemen'),
              items: [
                const DropdownMenuItem<String?>(value: null, child: Text('Tanpa departemen')),
                for (final d in _depts) DropdownMenuItem<String?>(value: d.id, child: Text(d.name)),
              ],
              onChanged: (v) => setState(() => _dept = v),
            ),
          ],
          gap(),
          TextField(controller: _note, maxLength: 255, decoration: const InputDecoration(labelText: 'Catatan', counterText: '')),
          const SizedBox(height: 80),
        ],
      ),
    );
  }
}

// ================================================================ anggaran

class AccBudgetTab extends ConsumerStatefulWidget {
  const AccBudgetTab({super.key, required this.month, this.outletId});
  final String month; // YYYY-MM
  final String? outletId;
  @override
  ConsumerState<AccBudgetTab> createState() => _AccBudgetTabState();
}

class _AccBudgetTabState extends ConsumerState<AccBudgetTab> {
  late Future<BudgetReport> _future = _load();
  int get _year => int.parse(widget.month.substring(0, 4));
  int get _m => int.parse(widget.month.substring(5, 7));

  Future<BudgetReport> _load() => ref.read(accountingApiProvider).budget(_year, outletId: widget.outletId);

  void _reload() => setState(() {
    _future = _load();
  });

  @override
  void didUpdateWidget(covariant AccBudgetTab old) {
    super.didUpdateWidget(old);
    if (old.month.substring(0, 4) != widget.month.substring(0, 4) || old.outletId != widget.outletId) _reload();
  }

  Future<void> _edit({BudgetRow? row}) async {
    String? accountId = row?.accountId;
    List<AccAccount> accs = const [];
    if (row == null) {
      accs = [
        for (final a in await ref.read(accountingApiProvider).accounts())
          if (a.active && !isBalanceSheetType(a.type)) a,
      ];
      if (!mounted) return;
    }
    final ctl = [for (var i = 0; i < 12; i++) TextEditingController(text: _plain(row?.budget[i] ?? 0))];
    final same = TextEditingController();
    final ok = await showAppDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) => AlertDialog(
          title: Text(row == null ? 'Tambah anggaran $_year' : 'Anggaran ${row.name} $_year'),
          content: SingleChildScrollView(
            child: SizedBox(
              width: 420,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (row == null) ...[
                    AccountPicker(accounts: accs, value: accountId, label: 'Akun pendapatan / beban', onChanged: (v) => setS(() => accountId = v)),
                    const SizedBox(height: 12),
                  ],
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: same,
                          keyboardType: TextInputType.number,
                          inputFormatters: _digits,
                          decoration: const InputDecoration(labelText: 'Sama tiap bulan', prefixText: 'Rp ', isDense: true),
                        ),
                      ),
                      TextButton(
                        onPressed: () => setS(() {
                          for (final c in ctl) {
                            c.text = same.text;
                          }
                        }),
                        child: const Text('Isi semua'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  for (var i = 0; i < 12; i++)
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: TextField(
                        controller: ctl[i],
                        keyboardType: TextInputType.number,
                        inputFormatters: _digits,
                        decoration: InputDecoration(
                          labelText: DateFormat('MMMM', 'id_ID').format(DateTime(_year, i + 1)),
                          prefixText: 'Rp ',
                          isDense: true,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Batal')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Simpan')),
          ],
        ),
      ),
    );
    final amounts = [for (final c in ctl) _money(c.text)];
    disposeAfterClose([...ctl, same]);
    if (ok != true || accountId == null) return;
    try {
      await ref.read(accountingApiProvider).saveBudget(accountId!, _year, amounts, outletId: widget.outletId);
      _reload();
    } catch (e) {
      if (mounted) _toast(context, errorText(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    final manage = ref.watch(appUserProvider).value?.can('accounting.manage') ?? false;
    return Scaffold(
      backgroundColor: Colors.transparent,
      floatingActionButton: manage
          ? FloatingActionButton.extended(onPressed: () => _edit(), icon: const Icon(Icons.add_rounded), label: const Text('Tambah anggaran'))
          : null,
      body: FutureBuilder<BudgetReport>(
        future: _future,
        builder: (context, snap) {
          if (snap.hasError) return EmptyState(icon: Icons.error_outline, title: 'Gagal memuat', message: errorText(snap.error!));
          if (snap.connectionState != ConnectionState.done) return const Center(child: AppLoader());
          final rows = [for (final r in snap.data!.rows) if (r.budget.any((v) => v != 0)) r];
          final m = _m - 1;
          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 96),
            children: [
              Text('Bulan ${accMonthTitle(widget.month)} dan total s.d. bulan ini (tahun $_year). Hijau = sesuai rencana.', style: _muted),
              const SizedBox(height: 8),
              if (rows.isEmpty)
                const EmptyState(icon: Icons.savings_outlined, title: 'Belum ada anggaran', message: 'Tambahkan anggaran pendapatan / beban per bulan.'),
              for (final r in rows) ...[
                Builder(builder: (_) {
                  final isIncome = r.type == 'revenue' || r.type == 'other_income';
                  final b = r.budget[m], act = r.actual[m];
                  final yb = r.budget.take(m + 1).fold<int>(0, (s, v) => s + v);
                  final ya = r.actual.take(m + 1).fold<int>(0, (s, v) => s + v);
                  bool good(int bud, int a) => isIncome ? a >= bud : a <= bud;
                  Widget line(String label, int bud, int a) => Row(
                    children: [
                      SizedBox(width: 92, child: Text(label, style: _muted)),
                      Expanded(child: Text('${rupiah.format(a)} / ${rupiah.format(bud)}')),
                      Text(
                        bud == 0 ? '-' : '${(a * 100 / bud).round()}%',
                        style: GoogleFonts.plusJakartaSans(
                          fontWeight: FontWeight.w800,
                          color: good(bud, a) ? AppColors.success : AppColors.danger,
                        ),
                      ),
                    ],
                  );
                  return _box(
                    child: InkWell(
                      onTap: manage ? () => _edit(row: r) : null,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Text('${r.code}  ${r.name}', style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.w700)),
                          const SizedBox(height: 6),
                          line('Bulan ini', b, act),
                          const SizedBox(height: 2),
                          line('S.d. bulan ini', yb, ya),
                          const SizedBox(height: 6),
                          ClipRRect(
                            borderRadius: BorderRadius.circular(6),
                            child: LinearProgressIndicator(
                              value: b == 0 ? 0 : (act / b).clamp(0, 1).toDouble(),
                              minHeight: 6,
                              color: good(b, act) ? AppColors.success : AppColors.danger,
                              backgroundColor: AppColors.border,
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                }),
              ],
            ],
          );
        },
      ),
    );
  }
}

// ================================================================ departemen

class DepartmentsPage extends ConsumerStatefulWidget {
  const DepartmentsPage({super.key});
  @override
  ConsumerState<DepartmentsPage> createState() => _DepartmentsPageState();
}

class _DepartmentsPageState extends ConsumerState<DepartmentsPage> {
  late Future<List<AccDepartment>> _future = ref.read(accountingApiProvider).departments();

  void _reload() => setState(() {
    _future = ref.read(accountingApiProvider).departments();
  });

  Future<void> _edit([AccDepartment? d]) async {
    final c = TextEditingController(text: d?.name ?? '');
    var active = d?.active ?? true;
    final ok = await showAppDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) => AlertDialog(
          title: Text(d == null ? 'Departemen baru' : 'Ubah departemen'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(controller: c, autofocus: true, maxLength: 60, decoration: const InputDecoration(labelText: 'Nama', hintText: 'mis. Dapur, Bar, Pelayanan', counterText: '')),
              if (d != null)
                SwitchListTile(contentPadding: EdgeInsets.zero, value: active, title: const Text('Aktif'), onChanged: (v) => setS(() => active = v)),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Batal')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Simpan')),
          ],
        ),
      ),
    );
    final name = c.text.trim();
    disposeAfterClose([c]);
    if (ok != true || name.isEmpty) return;
    try {
      await ref.read(accountingApiProvider).saveDepartment(d?.id, name, active);
      _reload();
    } catch (e) {
      if (mounted) _toast(context, errorText(e));
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: RmsAppBar(title: const Text('Departemen')),
    floatingActionButton: FloatingActionButton.extended(onPressed: () => _edit(), icon: const Icon(Icons.add_rounded), label: const Text('Tambah departemen')),
    body: FutureBuilder<List<AccDepartment>>(
      future: _future,
      builder: (context, snap) {
        if (snap.hasError) return EmptyState(icon: Icons.error_outline, title: 'Gagal memuat', message: errorText(snap.error!));
        if (!snap.hasData) return const Center(child: AppLoader());
        return ListView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 96),
          children: [
            const InfoBanner(
              'Departemen / pusat biaya dipakai untuk laporan laba rugi per departemen. Pilih departemen di baris jurnal '
              'manual dan di aset tetap.',
            ),
            const SizedBox(height: 8),
            if (snap.data!.isEmpty) const EmptyState(icon: Icons.workspaces_outline, title: 'Belum ada departemen'),
            for (final d in snap.data!)
              ListTile(
                title: Text(d.name),
                subtitle: d.active ? null : const Text('Nonaktif'),
                trailing: const Icon(Icons.edit_outlined, size: 18),
                onTap: () => _edit(d),
              ),
          ],
        );
      },
    ),
  );
}

// ================================================================ catatan aktivitas

class AuditPage extends ConsumerWidget {
  const AuditPage({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) => Scaffold(
    appBar: RmsAppBar(title: const Text('Catatan aktivitas')),
    body: FutureBuilder<List<AccAuditItem>>(
      future: ref.read(accountingApiProvider).audit(),
      builder: (context, snap) {
        if (snap.hasError) return EmptyState(icon: Icons.error_outline, title: 'Gagal memuat', message: errorText(snap.error!));
        if (!snap.hasData) return const Center(child: AppLoader());
        final list = snap.data!;
        if (list.isEmpty) return const EmptyState(icon: Icons.history, title: 'Belum ada aktivitas');
        final fmt = DateFormat('d MMM yyyy HH:mm', 'id_ID');
        return ListView.separated(
          padding: const EdgeInsets.all(16),
          itemCount: list.length,
          separatorBuilder: (_, _) => const Divider(height: 1),
          itemBuilder: (_, i) {
            final x = list[i];
            return ListTile(
              contentPadding: EdgeInsets.zero,
              dense: true,
              title: Text('${kAuditLabels[x.action] ?? x.action}${x.ref.isEmpty ? '' : ' ${x.ref}'}'),
              subtitle: Text([
                x.userName,
                fmt.format(DateTime.fromMillisecondsSinceEpoch(x.at)),
                if (x.detail.isNotEmpty) x.detail,
              ].join(' • ')),
            );
          },
        );
      },
    ),
  );
}
