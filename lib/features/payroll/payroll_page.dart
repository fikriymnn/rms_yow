import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../core/api/api_client.dart';
import '../../core/api/api_exception.dart';
import '../../core/format.dart';
import '../../core/theme/app_colors.dart';
import '../../core/ui/ui_kit.dart';
import '../auth/auth_providers.dart';
import 'late_rules_page.dart';
import 'pay_components_page.dart';
import 'payroll_models.dart';
import 'payslip_view.dart';
import 'package:rms_yow/core/ui/motion.dart';
import 'package:rms_yow/shell/app_bar.dart';
import 'package:rms_yow/core/l10n/l10n.dart';

/// Angka rupiah dari isian (abaikan titik, spasi, "Rp").
int parseMoney(String s) => int.tryParse(s.replaceAll(RegExp(r'[^0-9]'), '')) ?? 0;

/// Jabatan karyawan (mis. Barista); cadangan nama role.
String _job(PayEmployee e) => e.position.isNotEmpty ? e.position : e.roleLabel;

String _plain(int v) => v == 0 ? '' : rupiahInput(v);

final _digits = [FilteringTextInputFormatter.digitsOnly];

void _toast(BuildContext context, String m) =>
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));

/// Penggajian untuk owner / manager (izin payroll.manage).
class PayrollPage extends ConsumerStatefulWidget {
  const PayrollPage({super.key});
  @override
  ConsumerState<PayrollPage> createState() => _PayrollPageState();
}

class _PayrollPageState extends ConsumerState<PayrollPage> {
  List<OutletInfo> _outlets = const [];
  String? _outletId; // owner: outlet yang dipilih (null = semua)
  List<PayComponent> _components = const [];
  late Future<(List<PayRun>, List<PayEmployee>)> _future = _load();

  bool get _isOwner => ref.read(sessionProvider).value?.user.isOwner ?? false;

  Future<(List<PayRun>, List<PayEmployee>)> _load() async {
    final api = ref.read(apiClientProvider);
    final s = ref.read(sessionProvider).value!;
    if (_isOwner && _outlets.isEmpty) {
      _outlets = [
        for (final m in await api.get('/outlets') as List<dynamic>)
          OutletInfo.fromJson(m as Map<String, dynamic>),
      ];
      if (_outlets.length == 1) _outletId = _outlets.first.id;
    } else if (!_isOwner) {
      _outlets = [if (s.outlet != null) s.outlet!];
      _outletId = s.outlet?.id;
    }
    final q = {if (_outletId != null) 'outlet_id': _outletId};
    final runs = [
      for (final m in await api.get('/payroll/runs', query: q) as List<dynamic>)
        PayRun.fromJson(m as Map<String, dynamic>),
    ];
    final emps = [
      for (final m in await api.get('/payroll/employees', query: q) as List<dynamic>)
        PayEmployee.fromJson(m as Map<String, dynamic>),
    ];
    _components = [
      for (final m in await api.get('/payroll/components') as List<dynamic>)
        PayComponent.fromJson(Map<String, dynamic>.from(m as Map)),
    ];
    return (runs, emps);
  }

  void _reload() => setState(() { _future = _load(); });

  Future<void> _settings() async {
    final api = ref.read(apiClientProvider);
    final cur = await api.get('/payroll/settings') as Map;
    if (!mounted) return;
    var day = (cur['period_start_day'] as num?)?.toInt() ?? 1;
    final ok = await showAppDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) => AlertDialog(
          title: Text(tr('Periode gaji')),
          content: SizedBox(width: 420, child: SingleChildScrollView(
            // HP kecil / keyboard terbuka: isi dialog bisa digulir, tidak overflow
            child: SizedBox(
              width: 380,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(tr('Tanggal mulai periode gaji setiap bulan.')),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<int>(
                    isExpanded: true, // pilihan bernama panjang tidak overflow
                    initialValue: day,
                    decoration: InputDecoration(labelText: tr('Mulai tanggal')),
                    items: [
                      for (var d = 1; d <= 28; d++)
                        DropdownMenuItem(
                          value: d,
                          child: Text(d == 1 ? tr('1 (tgl 1 s.d. akhir bulan)') : tr('{0} (s.d. tgl {1} bulan berikutnya)', [d, d - 1])),
                        ),
                    ],
                    onChanged: (v) => setS(() => day = v ?? 1),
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
    if (ok != true) return;
    try {
      await api.put('/payroll/settings', data: {'period_start_day': day});
      if (mounted) _toast(context, tr('Pengaturan periode disimpan'));
    } catch (e) {
      if (mounted) _toast(context, errorText(e));
    }
  }

  Future<void> _newRun() async {
    final api = ref.read(apiClientProvider);
    var startDay = 1;
    try {
      startDay = ((await api.get('/payroll/settings') as Map)['period_start_day'] as num).toInt();
    } catch (_) {}
    if (!mounted) return;
    var (start, end) = suggestedPeriod(startDay, DateTime.now());
    String? outletId = _outletId ?? (_outlets.length == 1 ? _outlets.first.id : null);
    final ok = await showAppDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) {
          Future<void> pick(bool isStart) async {
            final d = await showDatePicker(
              context: ctx,
              initialDate: isStart ? start : end,
              firstDate: DateTime(2024),
              lastDate: DateTime(2100),
            );
            if (d == null) return;
            setS(() {
              if (isStart) {
                start = d;
              } else {
                end = d;
              }
            });
          }

          final valid = outletId != null && !end.isBefore(start);
          return AlertDialog(
            title: Text(tr('Periode gaji baru')),
            content: SizedBox(width: 420, child: SingleChildScrollView(
              // HP kecil / keyboard terbuka: isi dialog bisa digulir, tidak overflow
              child: SizedBox(
                width: 400,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (_isOwner && _outlets.length > 1) ...[
                      DropdownButtonFormField<String>(
                        isExpanded: true, // pilihan bernama panjang tidak overflow
                        initialValue: outletId,
                        decoration: InputDecoration(labelText: tr('Outlet')),
                        items: [
                          for (final o in _outlets) DropdownMenuItem(value: o.id, child: Text(o.name)),
                        ],
                        onChanged: (v) => setS(() => outletId = v),
                      ),
                      const SizedBox(height: 12),
                    ],
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton(onPressed: () => pick(true), child: Text(tr('Mulai {0}', [fmtIsoDate(isoDate(start))]))),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: OutlinedButton(onPressed: () => pick(false), child: Text(tr('Akhir {0}', [fmtIsoDate(isoDate(end))]))),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Text(
                      tr('Slip dibuat untuk karyawan yang gajinya sudah diatur, dihitung dari absensi periode ini. Masih bisa diubah sebelum diterbitkan.'),
                      style: GoogleFonts.plusJakartaSans(fontSize: 12.5, color: AppColors.muted),
                    ),
                  ],
                ),
              ),
            )),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(tr('Batal'))),
              FilledButton(onPressed: valid ? () => Navigator.pop(ctx, true) : null, child: Text(tr('Buat'))),
            ],
          );
        },
      ),
    );
    if (ok != true || outletId == null) return;
    try {
      final r = PayRun.fromJson(
        Map<String, dynamic>.from(
          await api.post('/payroll/runs', data: {
            'outlet_id': outletId,
            'period_start': isoDate(start),
            'period_end': isoDate(end),
          }) as Map,
        ),
      );
      if (!mounted) return;
      await Navigator.push(context, MaterialPageRoute<void>(builder: (_) => PayRunPage(runId: r.id)));
      _reload();
    } catch (e) {
      if (mounted) _toast(context, errorText(e));
    }
  }

  Future<void> _editProfile(PayEmployee e) async {
    final saved = await showAppDialog<bool>(
      context: context,
      builder: (_) => _ProfileDialog(employee: e, components: _components),
    );
    if (saved == true) _reload();
  }

  Widget _runsTab(List<PayRun> runs) {
    if (runs.isEmpty) {
      return EmptyState(
        icon: Icons.receipt_long_outlined,
        title: tr('Belum ada periode gaji'),
        message: tr('Atur gaji karyawan di tab "Gaji karyawan", lalu buat periode gaji.'),
      );
    }
    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 96),
      itemCount: runs.length,
      separatorBuilder: (_, _) => const SizedBox(height: 10),
      itemBuilder: (_, i) {
        final r = runs[i];
        return Material(
          color: AppColors.surface,
          borderRadius: BorderRadius.circular(14),
          child: InkWell(
            borderRadius: BorderRadius.circular(14),
            onTap: () async {
              await Navigator.push(context, MaterialPageRoute<void>(builder: (_) => PayRunPage(runId: r.id)));
              _reload();
            },
            child: Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: AppColors.border),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(periodText(r.periodStart, r.periodEnd),
                            style: GoogleFonts.plusJakartaSans(fontSize: 15, fontWeight: FontWeight.w700)),
                        Text(tr('{0} • {1} karyawan • {2}', [r.outletName, r.count, rupiah.format(r.totalNet)]),
                            style: GoogleFonts.plusJakartaSans(fontSize: 12.5, color: AppColors.muted)),
                      ],
                    ),
                  ),
                  StatusPill(r.isDraft ? tr('Draft') : tr('Diterbitkan'), tone: r.isDraft ? Tone.warning : Tone.success),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _employeesTab(List<PayEmployee> emps) {
    if (emps.isEmpty) {
      return EmptyState(icon: Icons.people_outline, title: tr('Tidak ada karyawan yang bisa diatur'));
    }
    String summary(PayProfile p) => [
      kSchemeLabels[p.scheme] ?? p.scheme,
      if (p.usesBase) tr('pokok {0}', [rupiah.format(p.baseSalary)]),
      if (p.usesDaily) tr('{0}/hari', [rupiah.format(p.dailyRate)]),
      if (p.components.isNotEmpty) tr('{0} komponen', [p.components.length]),
    ].join(' • ');
    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
      itemCount: emps.length + 1,
      separatorBuilder: (_, _) => const SizedBox(height: 8),
      itemBuilder: (_, i) {
        if (i == 0) {
          return Text(
            tr('Nominal gaji hanya terlihat oleh pengelola. Karyawan hanya melihat slip gaji yang sudah diterbitkan.'),
            style: GoogleFonts.plusJakartaSans(fontSize: 12.5, color: AppColors.muted),
          );
        }
        final e = emps[i - 1];
        final p = e.profile;
        return ListTile(
          tileColor: AppColors.surface,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
            side: BorderSide(color: AppColors.border),
          ),
          title: Text(e.name, style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.w700)),
          subtitle: Text(p == null ? _job(e) : '${_job(e)} • ${summary(p)}'),
          trailing: p == null
              ? StatusPill(tr('Belum diatur'), tone: Tone.warning)
              : const Icon(Icons.chevron_right),
          onTap: () => _editProfile(e),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final owner = _isOwner;
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: RmsAppBar(
          title: Text(tr('Penggajian')),
          pageActions: [
            PageAction(
              icon: Icons.category_outlined,
              label: tr('Komponen gaji'),
              shortLabel: tr('Komponen'),
              onPressed: () async {
                await Navigator.push(
                  context,
                  MaterialPageRoute<void>(builder: (_) => const PayComponentsPage()),
                );
                _reload();
              },
            ),
            PageAction(
              icon: Icons.timer_off_outlined,
              label: tr('Aturan terlambat & lembur'),
              shortLabel: tr('Terlambat'),
              onPressed: () => Navigator.push(
                context,
                MaterialPageRoute<void>(
                  builder: (_) => LateRulesPage(outlets: _outlets, initialOutletId: _outletId),
                ),
              ),
            ),
            if (owner) PageAction(
              icon: Icons.tune,
              label: tr('Pengaturan periode'),
              shortLabel: tr('Periode'),
              onPressed: _settings,
            ),
          ],
          bottom: TabBar(tabs: [Tab(text: tr('Periode gaji')), Tab(text: tr('Gaji karyawan'))]),
        ),
        floatingActionButton: FloatingActionButton.extended(
          onPressed: _newRun,
          icon: const Icon(Icons.add),
          label: Text(tr('Periode baru')),
        ),
        body: Column(
          children: [
            if (owner && _outlets.length > 1)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                child: DropdownButtonFormField<String?>(
                  isExpanded: true, // pilihan bernama panjang tidak overflow
                  initialValue: _outletId,
                  decoration: InputDecoration(labelText: tr('Outlet'), isDense: true),
                  items: [
                    DropdownMenuItem<String?>(value: null, child: Text(tr('Semua outlet'))),
                    for (final o in _outlets) DropdownMenuItem<String?>(value: o.id, child: Text(o.name)),
                  ],
                  onChanged: (v) {
                    _outletId = v;
                    _reload();
                  },
                ),
              ),
            Expanded(
              child: FutureBuilder(
                future: _future,
                builder: (context, snap) {
                  if (snap.hasError) {
                    return EmptyState(icon: Icons.error_outline, title: tr('Gagal memuat'), message: errorText(snap.error!));
                  }
                  final d = snap.data;
                  if (d == null) return const Center(child: AppLoader());
                  return TabBarView(children: [_runsTab(d.$1), _employeesTab(d.$2)]);
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Pengaturan gaji satu karyawan.
class _ProfileDialog extends ConsumerStatefulWidget {
  const _ProfileDialog({required this.employee, required this.components});
  final PayEmployee employee;
  final List<PayComponent> components;
  @override
  ConsumerState<_ProfileDialog> createState() => _ProfileDialogState();
}

class _ProfileDialogState extends ConsumerState<_ProfileDialog> {
  late final PayProfile _p = widget.employee.profile ?? const PayProfile();
  late String _scheme = _p.scheme;
  late bool _bpjs = _p.bpjsEnabled;
  late bool _pph = _p.pph21Enabled;
  late final _base = TextEditingController(text: _plain(_p.baseSalary));
  late final _daily = TextEditingController(text: _plain(_p.dailyRate));
  late final _allow = TextEditingController(text: _plain(_p.fixedAllowance));
  late bool _lateOn = _p.lateDeductionEnabled;
  late bool _otOn = _p.overtimeBonusEnabled;
  late final _bpjsAmt = TextEditingController(text: _plain(_p.bpjsAmount));
  late final _pphAmt = TextEditingController(text: _plain(_p.pph21Amount));
  late final _bank = TextEditingController(text: _p.bankName);
  late final _account = TextEditingController(text: _p.bankAccount);
  late String? _joinDate = _p.joinDate;
  // komponen dari master: id -> (dipakai, nominal)
  late final Map<String, bool> _on = {
    for (final c in widget.components) c.id!: _p.components.any((x) => x.id == c.id),
  };
  late final Map<String, TextEditingController> _amt = {
    for (final c in widget.components)
      c.id!: TextEditingController(
        text: _plain(_p.components.where((x) => x.id == c.id).firstOrNull?.amount ?? c.amount),
      ),
  };
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    for (final c in [_base, _daily, _allow, _bpjsAmt, _pphAmt, _bank, _account, ..._amt.values]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _pickJoin() async {
    final d = await showDatePicker(
      context: context,
      initialDate: DateTime.tryParse(_joinDate ?? '') ?? DateTime.now(),
      firstDate: DateTime(1990),
      lastDate: DateTime(2100),
    );
    if (d != null) setState(() => _joinDate = isoDate(d));
  }

  bool get _usesBase => _scheme == 'monthly' || _scheme == 'monthly_daily';
  bool get _usesDaily => _scheme == 'daily' || _scheme == 'monthly_daily';

  String? _validate() {
    if (_usesBase && parseMoney(_base.text) <= 0) return tr('Gaji pokok wajib diisi');
    if (_usesDaily && parseMoney(_daily.text) <= 0) return tr('Tarif harian wajib diisi');
    if (_bpjs && parseMoney(_bpjsAmt.text) <= 0) return tr('Nominal potongan BPJS wajib diisi');
    if (_pph && parseMoney(_pphAmt.text) <= 0) return tr('Nominal potongan PPh 21 wajib diisi');
    return null;
  }

  Future<void> _save() async {
    final err = _validate();
    if (err != null) {
      setState(() => _error = err);
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    final p = PayProfile(
      scheme: _scheme,
      baseSalary: _usesBase ? parseMoney(_base.text) : 0,
      dailyRate: _usesDaily ? parseMoney(_daily.text) : 0,
      fixedAllowance: parseMoney(_allow.text),
      lateDeductionEnabled: _lateOn,
      overtimeBonusEnabled: _otOn,
      bpjsEnabled: _bpjs,
      bpjsAmount: _bpjs ? parseMoney(_bpjsAmt.text) : 0,
      pph21Enabled: _pph,
      pph21Amount: _pph ? parseMoney(_pphAmt.text) : 0,
      components: [
        for (final c in widget.components)
          if (_on[c.id] ?? false) (id: c.id!, amount: parseMoney(_amt[c.id]!.text)),
      ],
      joinDate: _joinDate,
      bankName: _bank.text.trim(),
      bankAccount: _account.text.trim(),
    );
    try {
      await ref.read(apiClientProvider).put('/payroll/employees/${widget.employee.userId}/profile', data: p.toJson());
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) setState(() => _error = errorText(e));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Widget _heading(String t) => Padding(
    padding: const EdgeInsets.only(bottom: 4),
    child: Text(
      t,
      style: GoogleFonts.plusJakartaSans(fontSize: 13, fontWeight: FontWeight.w800, color: AppColors.muted),
    ),
  );

  Widget _money(TextEditingController c, String label, {String? helper}) => Padding(
    padding: const EdgeInsets.only(top: 12),
    child: TextField(
      controller: c,
      keyboardType: TextInputType.number,
      inputFormatters: const [ThousandsInputFormatter()],
      decoration: InputDecoration(labelText: label, prefixText: tr('Rp '), helperText: helper),
    ),
  );

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(tr('Gaji {0}', [widget.employee.name])),
      content: SizedBox(
        width: 440,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              DropdownButtonFormField<String>(
                isExpanded: true, // pilihan bernama panjang tidak overflow
                initialValue: _scheme,
                decoration: InputDecoration(labelText: tr('Skema gaji')),
                items: [
                  for (final e in kSchemeLabels.entries) DropdownMenuItem(value: e.key, child: Text(e.value)),
                ],
                onChanged: (v) => setState(() => _scheme = v ?? 'monthly'),
              ),
              if (_usesBase) _money(_base, tr('Gaji pokok per periode')),
              if (_usesDaily)
                _money(
                  _daily,
                  _scheme == 'daily' ? tr('Upah per hari hadir') : tr('Uang harian per hari hadir'),
                  helper: tr('Dikali jumlah hari hadir dari absensi'),
                ),
              _money(_allow, tr('Tunjangan tetap (opsional)')),
              const SizedBox(height: 16),
              _heading(tr('Komponen gaji')),
              if (widget.components.isEmpty)
                Text(
                  tr('Belum ada komponen. Owner bisa menambahkannya di Penggajian → Komponen gaji (mis. Uang makan, Bonus bulanan, Potongan izin).'),
                  style: GoogleFonts.plusJakartaSans(fontSize: 12.5, color: AppColors.muted),
                ),
              for (final c in widget.components) ...[
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  value: _on[c.id] ?? false,
                  title: Text(c.name),
                  subtitle: Text(
                    [c.basisText, if (c.conditions.isNotEmpty) tr('syarat: {0}', [c.conditions.join(', ')])].join(' • '),
                  ),
                  onChanged: (v) => setState(() => _on[c.id!] = v ?? false),
                ),
                if (_on[c.id] ?? false)
                  Padding(
                    padding: const EdgeInsets.only(left: 16, bottom: 4),
                    child: TextField(
                      controller: _amt[c.id],
                      keyboardType: TextInputType.number,
                      inputFormatters: const [ThousandsInputFormatter()],
                      decoration: InputDecoration(
                        labelText: c.rateSuffix.isEmpty ? tr('Nominal') : '${tr('Nominal')} ${c.rateSuffix}',
                        prefixText: tr('Rp '),
                        isDense: true,
                      ),
                    ),
                  ),
              ],
              const SizedBox(height: 8),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                value: _lateOn,
                title: Text(tr('Potongan keterlambatan')),
                subtitle: Text(tr('Nominal mengikuti aturan potongan terlambat outlet')),
                onChanged: (v) => setState(() => _lateOn = v),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                value: _otOn,
                title: Text(tr('Bonus lembur')),
                subtitle: Text(tr('Dari lembur yang disetujui di Absensi, nominal diisi saat menyetujui')),
                onChanged: (v) => setState(() => _otOn = v),
              ),
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                value: _bpjs,
                title: Text(tr('Potong BPJS')),
                onChanged: (v) => setState(() => _bpjs = v ?? false),
              ),
              if (_bpjs) _money(_bpjsAmt, tr('Potongan BPJS (bagian karyawan)')),
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                value: _pph,
                title: Text(tr('Potong PPh 21')),
                onChanged: (v) => setState(() => _pph = v ?? false),
              ),
              if (_pph) _money(_pphAmt, tr('Potongan PPh 21 per periode')),
              const SizedBox(height: 16),
              _heading(tr('Data di slip')),
              OutlinedButton.icon(
                onPressed: _pickJoin,
                icon: const Icon(Icons.event_outlined, size: 18),
                label: Text(_joinDate == null ? tr('Tanggal join') : tr('Join {0}', [fmtIsoDate(_joinDate)])),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _bank,
                maxLength: 40,
                decoration: InputDecoration(labelText: tr('Bank'), hintText: tr('mis. BCA'), counterText: ''),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _account,
                maxLength: 40,
                keyboardType: TextInputType.number,
                decoration: InputDecoration(labelText: tr('No. rekening'), counterText: ''),
              ),
              if (_error != null) ...[
                const SizedBox(height: 12),
                Text(_error!, style: GoogleFonts.plusJakartaSans(color: AppColors.danger, fontWeight: FontWeight.w600)),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context, false), child: Text(tr('Batal'))),
        FilledButton(onPressed: _saving ? null : _save, child: Text(_saving ? tr('Menyimpan…') : tr('Simpan'))),
      ],
    );
  }
}

/// Detail satu periode gaji: daftar slip, hitung ulang, terbitkan.
class PayRunPage extends ConsumerStatefulWidget {
  const PayRunPage({super.key, required this.runId});
  final String runId;
  @override
  ConsumerState<PayRunPage> createState() => _PayRunPageState();
}

class _PayRunPageState extends ConsumerState<PayRunPage> {
  late Future<PayRun> _future = _load();
  bool _busy = false;

  Future<PayRun> _load() async => PayRun.fromJson(
    Map<String, dynamic>.from(await ref.read(apiClientProvider).get('/payroll/runs/${widget.runId}') as Map),
  );

  void _reload() => setState(() { _future = _load(); });

  Future<void> _act(Future<void> Function() job, String ok) async {
    setState(() => _busy = true);
    try {
      await job();
      if (mounted) _toast(context, ok);
      _reload();
    } catch (e) {
      if (mounted) _toast(context, errorText(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<bool> _confirm(String title, String body, String ok) async =>
      await showAppDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(title),
          content: Text(body),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(tr('Batal'))),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(ok)),
          ],
        ),
      ) ??
      false;

  Future<void> _setTarget(PayRun r) async {
    final c = TextEditingController(text: _plain(r.salesTarget));
    final v = await showAppDialog<int>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(tr('Target omzet periode')),
        content: SizedBox(width: 420, child: SingleChildScrollView(
          child: SizedBox(
            width: 380,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  tr('Omzet {0} periode ini: {1} (pesanan lunas, sebelum pajak & service). Bila mencapai target, karyawan yang punya komponen bonus target penjualan mendapat bonusnya.', [r.outletName, rupiah.format(r.salesTotal)]),
                  style: GoogleFonts.plusJakartaSans(fontSize: 13, color: AppColors.muted, height: 1.4),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: c,
                  autofocus: true,
                  keyboardType: TextInputType.number,
                  inputFormatters: const [ThousandsInputFormatter()],
                  decoration: InputDecoration(labelText: tr('Target omzet'), prefixText: tr('Rp '), helperText: tr('0 = tanpa target')),
                ),
              ],
            ),
          ),
        )),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: Text(tr('Batal'))),
          FilledButton(onPressed: () => Navigator.pop(ctx, parseMoney(c.text)), child: Text(tr('Simpan'))),
        ],
      ),
    );
    disposeAfterClose([c]);
    if (v == null) return;
    await _act(
      () => ref.read(apiClientProvider).put('/payroll/runs/${r.id}/sales-target', data: {'sales_target': v}),
      tr('Target omzet disimpan, slip dihitung ulang'),
    );
  }

  @override
  Widget build(BuildContext context) {
    final api = ref.read(apiClientProvider);
    return FutureBuilder<PayRun>(
      future: _future,
      builder: (context, snap) {
        final r = snap.data;
        return Scaffold(
          appBar: RmsAppBar(
            title: Text(r == null ? tr('Periode gaji') : periodText(r.periodStart, r.periodEnd)),
            pageActions: [
              if (r != null && r.slips.isNotEmpty) PageAction(
                icon: Icons.picture_as_pdf_outlined,
                label: tr('PDF semua slip'),
                shortLabel: 'PDF',
                onPressed: () => sharePayslipsPdf(
                  r.slips,
                  period: periodText(r.periodStart, r.periodEnd),
                  outlet: r.outletName,
                  periodStart: r.periodStart,
                ),
              ),
              if (r != null && r.isDraft) PageAction(
                icon: Icons.delete_outline,
                label: tr('Hapus draft'),
                shortLabel: tr('Hapus'),
                destructive: true,
                onPressed: _busy
                      ? null
                      : () async {
                          if (!await _confirm(tr('Hapus draft periode?'), tr('Semua slip di draft ini ikut terhapus.'), tr('Hapus'))) return;
                          try {
                            await api.request('DELETE', '/payroll/runs/${r.id}');
                            if (context.mounted) Navigator.pop(context);
                          } catch (e) {
                            if (context.mounted) _toast(context, errorText(e));
                          }
                        },
              ),
            ],
          ),
          bottomNavigationBar: r == null || !r.isDraft
              ? null
              : SafeArea(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                    child: Center(heightFactor: 1, child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 720), child: Row(
                      children: [
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: _busy ? null : () => _act(() => api.post('/payroll/runs/${r.id}/recalculate'), tr('Dihitung ulang dari absensi')),
                            icon: const Icon(Icons.refresh),
                            label: Text(tr('Hitung ulang')),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: FilledButton.icon(
                            onPressed: _busy
                                ? null
                                : () async {
                                    if (!await _confirm(
                                      tr('Terbitkan slip gaji?'),
                                      tr('Slip akan muncul di akun masing-masing karyawan dan tidak bisa diubah lagi.'),
                                      tr('Terbitkan'),
                                    )) {
                                      return;
                                    }
                                    await _act(() => api.post('/payroll/runs/${r.id}/publish'), tr('Slip gaji diterbitkan'));
                                  },
                            icon: const Icon(Icons.send_rounded),
                            label: Text(tr('Terbitkan')),
                          ),
                        ),
                      ],
                    ))),
                  ),
                ),
          body: snap.hasError
              ? EmptyState(icon: Icons.error_outline, title: tr('Gagal memuat'), message: errorText(snap.error!))
              : r == null
              ? const Center(child: AppLoader())
              : ListView(
                  padding: const EdgeInsets.all(16),
                  children: [
                    AdaptiveGrid(
                      minTileWidth: 160,
                      maxColumns: 3,
                      children: [
                        StatTile(icon: Icons.storefront_outlined, label: tr('Outlet'), value: r.outletName),
                        StatTile(icon: Icons.people_outline, label: tr('Karyawan'), value: '${r.count}'),
                        StatTile(icon: Icons.payments_outlined, label: tr('Total gaji diterima'), value: rupiah.format(r.totalNet)),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Material(
                      color: AppColors.surface,
                      borderRadius: BorderRadius.circular(14),
                      child: ListTile(
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                          side: BorderSide(color: AppColors.border),
                        ),
                        leading: Icon(
                          r.salesTarget > 0 && r.salesTotal >= r.salesTarget
                              ? Icons.emoji_events_outlined
                              : Icons.trending_up_rounded,
                          color: r.salesTarget > 0 && r.salesTotal >= r.salesTarget ? AppColors.success : AppColors.muted,
                        ),
                        title: Text(tr('Omzet {0}', [rupiah.format(r.salesTotal)])),
                        subtitle: Text(
                          r.salesTarget <= 0
                              ? tr('Target omzet belum diatur (untuk bonus target penjualan)')
                              : r.salesTotal >= r.salesTarget
                              ? tr('Target {0} tercapai', [rupiah.format(r.salesTarget)])
                              : tr('Target {0} • kurang {1}', [rupiah.format(r.salesTarget), rupiah.format(r.salesTarget - r.salesTotal)]),
                        ),
                        trailing: r.isDraft ? const Icon(Icons.edit_outlined, size: 18) : null,
                        onTap: r.isDraft && !_busy ? () => _setTarget(r) : null,
                      ),
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        StatusPill(r.isDraft ? tr('Draft: belum terlihat karyawan') : tr('Diterbitkan'),
                            tone: r.isDraft ? Tone.warning : Tone.success),
                      ],
                    ),
                    const SizedBox(height: 12),
                    if (r.slips.isEmpty)
                      EmptyState(
                        icon: Icons.receipt_long_outlined,
                        title: tr('Belum ada slip'),
                        message: tr('Atur gaji karyawan dulu, lalu tekan "Hitung ulang".'),
                      ),
                    for (final s in r.slips)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: ListTile(
                          tileColor: AppColors.surface,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                            side: BorderSide(color: AppColors.border),
                          ),
                          title: Text(s.userName, style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.w700)),
                          subtitle: Text(
                            [
                              tr('{0} hari hadir', [s.days]),
                              if (s.leaveDays > 0) tr('{0} hari izin', [s.leaveDays]),
                              if (s.sickDays > 0) tr('{0} hari sakit', [s.sickDays]),
                              if (s.alphaDays > 0) tr('{0} hari alpa', [s.alphaDays]),
                              kSchemeLabels[s.scheme] ?? s.scheme,
                            ].join(' • '),
                          ),
                          trailing: Text(rupiah.format(s.net),
                              style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.w800, color: AppColors.primary)),
                          onTap: () async {
                            await Navigator.push(
                              context,
                              MaterialPageRoute<void>(
                                builder: (_) => PayslipEditPage(slip: s, run: r),
                              ),
                            );
                            _reload();
                          },
                        ),
                      ),
                  ],
                ),
        );
      },
    );
  }
}

/// Slip satu karyawan: komponen otomatis + komponen manual (draft bisa diubah).
class PayslipEditPage extends ConsumerStatefulWidget {
  const PayslipEditPage({super.key, required this.slip, required this.run});
  final Payslip slip;
  final PayRun run;
  @override
  ConsumerState<PayslipEditPage> createState() => _PayslipEditPageState();
}

class _PayslipEditPageState extends ConsumerState<PayslipEditPage> {
  late Payslip _slip = widget.slip;
  bool _saving = false;

  List<PayLine> get _manual => _slip.lines.where((l) => !l.auto).toList();

  Future<void> _save(List<PayLine> manual, String note) async {
    setState(() => _saving = true);
    try {
      final res = await ref.read(apiClientProvider).put(
        '/payroll/payslips/${_slip.id}/manual',
        data: {'lines': [for (final l in manual) l.toJson()], 'note': note},
      );
      setState(() => _slip = Payslip.fromJson(Map<String, dynamic>.from(res as Map)));
    } catch (e) {
      if (mounted) _toast(context, errorText(e));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _editLine([PayLine? line]) async {
    var kind = line?.kind ?? 'earning';
    final label = TextEditingController(text: line?.label);
    final amount = TextEditingController(text: _plain(line?.amount ?? 0));
    const presets = ['Service charge', 'Bonus', 'Insentif', 'Kasbon', 'Potongan lain'];
    final res = await showAppDialog<String>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) => AlertDialog(
          title: Text(line == null ? tr('Tambah komponen') : tr('Ubah komponen')),
          content: SizedBox(width: 420, child: SingleChildScrollView(
            // HP kecil / keyboard terbuka: isi dialog bisa digulir, tidak overflow
            child: SizedBox(
              width: 400,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SegmentedButton<String>(
                    segments: [
                      ButtonSegment(value: 'earning', label: Text(tr('Pendapatan'))),
                      ButtonSegment(value: 'deduction', label: Text(tr('Potongan'))),
                    ],
                    selected: {kind},
                    onSelectionChanged: (v) => setS(() => kind = v.first),
                  ),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final p in presets)
                        ActionChip(
                          label: Text(p),
                          onPressed: () => setS(() {
                            label.text = p;
                            kind = (p == 'Kasbon' || p == 'Potongan lain') ? 'deduction' : 'earning';
                          }),
                        ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  TextField(controller: label, decoration: InputDecoration(labelText: tr('Nama komponen'))),
                  const SizedBox(height: 12),
                  TextField(
                    controller: amount,
                    keyboardType: TextInputType.number,
                    inputFormatters: const [ThousandsInputFormatter()],
                    decoration: InputDecoration(labelText: tr('Nominal'), prefixText: tr('Rp ')),
                  ),
                ],
              ),
            ),
          )),
          actions: [
            if (line != null)
              TextButton(
                style: TextButton.styleFrom(foregroundColor: AppColors.danger),
                onPressed: () => Navigator.pop(ctx, 'delete'),
                child: Text(tr('Hapus')),
              ),
            TextButton(onPressed: () => Navigator.pop(ctx), child: Text(tr('Batal'))),
            FilledButton(onPressed: () => Navigator.pop(ctx, 'save'), child: Text(tr('Simpan'))),
          ],
        ),
      ),
    );
    if (res == null) return;
    final manual = _manual;
    final idx = line == null ? -1 : manual.indexWhere((l) => l.id == line.id);
    if (res == 'delete') {
      if (idx >= 0) manual.removeAt(idx);
    } else {
      final amt = parseMoney(amount.text);
      if (label.text.trim().isEmpty || amt <= 0) {
        if (mounted) _toast(context, tr('Isi nama dan nominal komponen'));
        return;
      }
      final nl = PayLine(id: line?.id ?? '', kind: kind, label: label.text.trim(), amount: amt);
      if (idx >= 0) {
        manual[idx] = nl;
      } else {
        manual.add(nl);
      }
    }
    await _save(manual, _slip.note);
  }

  Future<void> _editNote() async {
    final c = TextEditingController(text: _slip.note);
    final v = await showAppDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(tr('Catatan di slip')),
        content: TextField(controller: c, maxLines: 3, maxLength: 500),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: Text(tr('Batal'))),
          FilledButton(onPressed: () => Navigator.pop(ctx, c.text.trim()), child: Text(tr('Simpan'))),
        ],
      ),
    );
    if (v != null) await _save(_manual, v);
  }

  @override
  Widget build(BuildContext context) {
    final draft = widget.run.isDraft;
    final period = periodText(widget.run.periodStart, widget.run.periodEnd);
    return Scaffold(
      appBar: RmsAppBar(
        title: Text(tr('Slip gaji')),
        pageActions: [
          PageAction(
            icon: Icons.ios_share,
            label: tr('Bagikan PDF'),
            shortLabel: tr('Bagikan'),
            onPressed: () => sharePayslipsPdf(
              [_slip],
              period: period,
              outlet: widget.run.outletName,
              periodStart: widget.run.periodStart,
            ),
          ),
        ],
      ),
      body: ListView(
        padding: formPagePadding(context, maxWidth: 760),
        children: [
          if (draft) ...[
            Text(
              tr('Komponen dari pengaturan gaji & absensi dihitung otomatis. Tambahkan komponen lain (service charge, bonus, kasbon, dll.) di bawah.'),
              style: GoogleFonts.plusJakartaSans(fontSize: 12.5, color: AppColors.muted),
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                FilledButton.tonalIcon(
                  onPressed: _saving ? null : () => _editLine(),
                  icon: const Icon(Icons.add),
                  label: Text(tr('Komponen')),
                ),
                OutlinedButton.icon(
                  onPressed: _saving ? null : _editNote,
                  icon: const Icon(Icons.notes),
                  label: Text(tr('Catatan')),
                ),
              ],
            ),
            if (_manual.isNotEmpty) ...[
              const SizedBox(height: 10),
              for (final l in _manual)
                ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(l.isEarning ? Icons.add_circle_outline : Icons.remove_circle_outline,
                      color: l.isEarning ? AppColors.success : AppColors.danger),
                  title: Text(l.label),
                  subtitle: Text(rupiah.format(l.amount)),
                  trailing: const Icon(Icons.edit_outlined, size: 18),
                  onTap: _saving ? null : () => _editLine(l),
                ),
            ],
            const SizedBox(height: 12),
          ],
          PayslipView(slip: _slip, period: period, outlet: widget.run.outletName),
        ],
      ),
    );
  }
}
