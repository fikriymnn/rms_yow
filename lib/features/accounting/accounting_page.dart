import 'package:flutter/material.dart';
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
import '../client/client_providers.dart';
import 'accounting_api.dart';
import 'accounting_cashbank.dart';
import 'accounting_export.dart';
import 'accounting_forms.dart';
import 'accounting_models.dart';
import 'accounting_tabs3.dart';
import 'accounting_tabs4.dart';

void _toast(BuildContext context, String m) =>
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));

/// Menu "Akuntansi": laporan keuangan, jurnal, bagan akun, pengaturan. Data dari server.
class AccountingPage extends ConsumerStatefulWidget {
  const AccountingPage({super.key});
  @override
  ConsumerState<AccountingPage> createState() => _AccountingPageState();
}

class _AccountingPageState extends ConsumerState<AccountingPage> {
  AccSettings? _settings;
  String? _error;
  List<OutletInfo> _outlets = const [];
  String? _outletId; // owner: null = gabungan semua outlet
  DateTime _month = DateTime(DateTime.now().year, DateTime.now().month);

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final s = await ref.read(accountingApiProvider).settings();
      final owner = ref.read(sessionProvider).value?.user.isOwner ?? false;
      final outlets = owner
          ? [
              for (final m in await ref.read(apiClientProvider).get('/outlets') as List)
                OutletInfo.fromJson(Map<String, dynamic>.from(m as Map)),
            ]
          : const <OutletInfo>[];
      if (!mounted) return;
      setState(() {
        _settings = s;
        _outlets = outlets;
        _error = null;
      });
    } catch (e) {
      if (mounted) setState(() => _error = errorText(e));
    }
  }

  String get _from => accIso(_month);
  String get _to {
    final end = DateTime(_month.year, _month.month + 1, 0);
    final now = DateTime.now();
    return accIso(end.isAfter(now) ? DateTime(now.year, now.month, now.day) : end);
  }

  Future<void> _start() async {
    final s = await showStartDialog(context, ref, _settings);
    if (s != null && mounted) setState(() => _settings = s);
  }

  Widget _filterBar() {
    final now = DateTime.now();
    final isNow = _month.year == now.year && _month.month == now.month;
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 8, 16, 4),
      child: Wrap(
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 8,
        runSpacing: 6,
        children: [
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              IconButton(
                tooltip: 'Bulan sebelumnya',
                icon: const Icon(Icons.chevron_left_rounded),
                onPressed: () => setState(() => _month = DateTime(_month.year, _month.month - 1)),
              ),
              Text(
                accMonthTitle(_from.substring(0, 7)),
                style: GoogleFonts.plusJakartaSans(fontSize: 15, fontWeight: FontWeight.w700),
              ),
              IconButton(
                tooltip: 'Bulan berikutnya',
                icon: const Icon(Icons.chevron_right_rounded),
                onPressed: isNow ? null : () => setState(() => _month = DateTime(_month.year, _month.month + 1)),
              ),
            ],
          ),
          if (_outlets.length > 1)
            SizedBox(
              width: 220,
              child: DropdownButtonFormField<String?>(
                isExpanded: true,
                initialValue: _outletId,
                decoration: const InputDecoration(isDense: true, labelText: 'Outlet'),
                items: [
                  const DropdownMenuItem<String?>(value: null, child: Text('Semua outlet')),
                  for (final o in _outlets) DropdownMenuItem<String?>(value: o.id, child: Text(o.name)),
                ],
                onChanged: (v) => setState(() => _outletId = v),
              ),
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final user = ref.watch(appUserProvider).value;
    final manage = user?.can('accounting.manage') ?? false;
    final settingsTab = manage || (user?.can('accounting.close') ?? false);
    final s = _settings;
    if (s == null) {
      return Scaffold(
        appBar: RmsAppBar(title: const Text('Akuntansi')),
        body: _error != null
            ? EmptyState(
                icon: Icons.cloud_off_rounded,
                title: 'Gagal memuat',
                message: _error,
                actionLabel: 'Coba lagi',
                actionIcon: Icons.refresh_rounded,
                onAction: _load,
              )
            : const Center(child: AppLoader()),
      );
    }
    if (!s.started) {
      return Scaffold(
        appBar: RmsAppBar(title: const Text('Akuntansi')),
        body: EmptyState(
          icon: Icons.account_balance_outlined,
          title: 'Pembukuan belum dimulai',
          message: manage
              ? 'Tentukan tanggal mulai pembukuan. Semua transaksi sejak tanggal itu (penjualan, stok, '
                    'pembelian, biaya, kas, gaji) otomatis dijurnal.'
              : 'Owner belum memulai pembukuan.',
          actionLabel: manage ? 'Mulai pembukuan' : null,
          actionIcon: Icons.play_arrow_rounded,
          onAction: manage ? _start : null,
        ),
      );
    }
    // Akuntansi sederhana: Laporan, Jurnal Umum, Kas & Bank, Akun Perkiraan, Pengaturan.
    // Akuntansi lengkap (modul accounting_pro) menambah Utang/Piutang Usaha, Aset Tetap, Anggaran.
    final tabs = <(String, Widget)>[
      (
        'Laporan',
        AccReportsTab(
          settings: s,
          from: _from,
          to: _to,
          outletId: _outletId,
          outletName: _outletId == null
              ? (_outlets.length > 1 ? 'Semua outlet' : (_outlets.firstOrNull?.name ?? ref.read(activeOutletProvider)?.name ?? ''))
              : _outlets.where((o) => o.id == _outletId).firstOrNull?.name ?? '',
        ),
      ),
      ('Jurnal Umum', AccJournalsTab(settings: s, from: _from, to: _to, outletId: _outletId, outlets: _outlets)),
      (
        'Kas & Bank',
        AccCashBankTab(settings: s, from: _from, to: _to, outletId: _outletId, outlets: _outlets),
      ),
      if (s.pro && s.has('purchasing')) ('Utang Usaha', AccPayablesTab(at: _to, outletId: _outletId, outlets: _outlets)),
      if (s.pro) ('Piutang Usaha', AccReceivablesTab(at: _to, outletId: _outletId, outlets: _outlets)),
      if (s.pro) ('Aset Tetap', AccAssetsTab(outletId: _outletId, outlets: _outlets, startDate: s.startDate!)),
      if (s.pro) ('Anggaran', AccBudgetTab(month: _from.substring(0, 7), outletId: _outletId)),
      ('Akun Perkiraan', AccAccountsTab(from: _from, to: _to, outletId: _outletId)),
      if (settingsTab) ('Pengaturan', AccSettingsTab(settings: s, onChanged: _load)),
    ];
    return DefaultTabController(
      length: tabs.length,
      child: Scaffold(
        appBar: RmsAppBar(
          title: const Text('Akuntansi'),
          bottom: TabBar(isScrollable: true, tabs: [for (final t in tabs) Tab(text: t.$1)]),
        ),
        body: Column(
          children: [
            _filterBar(),
            Expanded(child: TabBarView(children: [for (final t in tabs) t.$2])),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------- laporan

class AccReportsTab extends ConsumerStatefulWidget {
  const AccReportsTab({
    super.key,
    required this.settings,
    required this.from,
    required this.to,
    this.outletId,
    this.outletName = '',
  });
  final AccSettings settings;
  final String from;
  final String to;
  final String? outletId;
  final String outletName;
  @override
  ConsumerState<AccReportsTab> createState() => _AccReportsTabState();
}

class _AccReportsTabState extends ConsumerState<AccReportsTab> {
  String _kind = 'pl'; // pl | bs | cf | tb | tax | pph21
  String? _dept; // laba rugi per departemen
  List<AccDepartment> _depts = const [];
  late Future<Object> _future = _load();

  @override
  void initState() {
    super.initState();
    if (widget.settings.pro) {
      // Departemen = Akuntansi lengkap
      ref.read(accountingApiProvider).departments().then((l) {
        if (mounted) setState(() => _depts = [for (final d in l) if (d.active) d]);
      });
    }
  }

  Future<Object> _load() {
    final api = ref.read(accountingApiProvider);
    final month = widget.from.substring(0, 7);
    return switch (_kind) {
      'bs' => api.balanceSheet(widget.to, outletId: widget.outletId),
      'tb' => api.trialBalance(widget.from, widget.to, outletId: widget.outletId),
      'cf' => api.cashFlow(widget.from, widget.to, outletId: widget.outletId),
      'tax' => api.taxReport(month, outletId: widget.outletId),
      'pph21' => api.pph21(month, outletId: widget.outletId),
      _ => api.profitLoss(widget.from, widget.to, outletId: widget.outletId, departmentId: _dept),
    };
  }

  String get _periodText => _kind == 'bs'
      ? 'Per ${accDate(widget.to)}'
      : (_kind == 'tax' || _kind == 'pph21')
      ? 'Masa ${accMonthTitle(widget.from.substring(0, 7))}'
      : '${accDate(widget.from)} – ${accDate(widget.to)}';

  Future<void> _export(Object d, bool pdf) async {
    try {
      final company = ref.read(clientProvider).value?.info.name ?? '';
      if (pdf) {
        await exportReportPdf(d, period: _periodText, outlet: widget.outletName, company: company);
      } else {
        await exportReportXlsx(d, period: _periodText, outlet: widget.outletName);
      }
    } catch (e) {
      if (mounted) _toast(context, errorText(e));
    }
  }

  void _reload() => setState(() {
    _future = _load();
  });

  @override
  void didUpdateWidget(covariant AccReportsTab old) {
    super.didUpdateWidget(old);
    if (old.from != widget.from || old.to != widget.to || old.outletId != widget.outletId) _reload();
  }

  void _ledger(String accountId) => Navigator.push(
    context,
    MaterialPageRoute<void>(
      builder: (_) => LedgerPage(accountId: accountId, from: widget.from, to: widget.to, outletId: widget.outletId),
    ),
  );

  TextStyle get _muted => GoogleFonts.plusJakartaSans(fontSize: 12, color: AppColors.muted);

  Widget _amountRow(String label, int amount, {int? compare, bool bold = false, VoidCallback? onTap, String? code}) {
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 7, horizontal: 4),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(label, style: GoogleFonts.plusJakartaSans(fontSize: 14, fontWeight: bold ? FontWeight.w800 : FontWeight.w500)),
                  if (code != null) Text(code, style: _muted),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(
                  rupiah.format(amount),
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 14,
                    fontWeight: bold ? FontWeight.w800 : FontWeight.w600,
                    color: amount < 0 ? AppColors.danger : AppColors.ink,
                  ),
                ),
                if (compare != null) Text('lalu ${rupiah.format(compare)}', style: _muted),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _card(String title, List<Widget> children) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: Container(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 6),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.only(left: 4, bottom: 4),
            child: Text(
              title.toUpperCase(),
              style: GoogleFonts.plusJakartaSans(fontSize: 12, fontWeight: FontWeight.w800, color: AppColors.muted, letterSpacing: .4),
            ),
          ),
          ...children,
        ],
      ),
    ),
  );

  List<Widget> _profitLoss(ProfitLoss p) {
    Widget sec(String key) {
      final s = p.section(key);
      if (s == null || s.rows.isEmpty) return const SizedBox.shrink();
      return _card(s.title, [
        for (final r in s.rows)
          _amountRow(r.name, r.amount, compare: r.compare, code: r.code, onTap: () => _ledger(r.accountId)),
        const Divider(height: 8),
        _amountRow('Total ${s.title.toLowerCase()}', s.total, compare: s.compareTotal, bold: true),
      ]);
    }

    return [
      sec('revenue'),
      sec('cogs'),
      _card('Laba kotor', [_amountRow('Pendapatan − Beban Pokok Penjualan', p.grossProfit, bold: true)]),
      sec('expense'),
      sec('other_income'),
      sec('other_expense'),
      Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(color: AppColors.primarySoft, borderRadius: BorderRadius.circular(16)),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Laba bersih', style: GoogleFonts.plusJakartaSans(fontSize: 15, fontWeight: FontWeight.w800)),
                  if (p.compareNet != null) Text('Periode lalu ${rupiah.format(p.compareNet)}', style: _muted),
                ],
              ),
            ),
            Text(
              rupiah.format(p.netProfit),
              style: GoogleFonts.plusJakartaSans(
                fontSize: 20,
                fontWeight: FontWeight.w800,
                color: p.netProfit < 0 ? AppColors.danger : AppColors.primary,
              ),
            ),
          ],
        ),
      ),
    ];
  }

  List<Widget> _balanceSheet(BalanceSheet b) {
    Widget sec(ReportSection s, {List<Widget> extra = const []}) => _card(s.title, [
      for (final r in s.rows) _amountRow(r.name, r.amount, code: r.code, onTap: () => _ledger(r.accountId)),
      ...extra,
      const Divider(height: 8),
      _amountRow('Total ${s.title.toLowerCase()}', s.total, bold: true),
    ]);
    return [
      if (!b.balanced)
        const Padding(
          padding: EdgeInsets.only(bottom: 12),
          child: InfoBanner('Neraca tidak seimbang. Periksa saldo awal.', tone: Tone.danger),
        ),
      sec(b.assets),
      sec(b.liabilities),
      sec(b.equity, extra: [_amountRow('Laba berjalan', b.currentEarnings)]),
      _card('Ringkasan', [
        _amountRow('Total aset', b.totalAssets, bold: true),
        _amountRow('Total liabilitas + ekuitas', b.totalLiabilitiesEquity, bold: true),
      ]),
    ];
  }

  List<Widget> _cashFlow(CashFlow c) => [
    _card('Kas & bank', [
      _amountRow('Saldo awal', c.opening, bold: true),
    ]),
    for (final s in c.sections)
      if (s.rows.isNotEmpty)
        _card(s.title, [
          for (final r in s.rows) _amountRow(r.name, r.amount, code: r.code, onTap: () => _ledger(r.accountId)),
          const Divider(height: 8),
          _amountRow('Kas bersih', s.total, bold: true),
        ]),
    _card('Ringkasan', [
      _amountRow('Kenaikan (penurunan) kas', c.netChange, bold: true),
      _amountRow('Saldo akhir', c.closing, bold: true),
    ]),
    _card('Saldo per akun kas & bank', [
      for (final a in c.accounts)
        _amountRow(a.name, a.closing, code: '${a.code} • awal ${rupiah.format(a.opening)}', onTap: () => _ledger(a.accountId)),
      Padding(
        padding: const EdgeInsets.fromLTRB(4, 4, 4, 8),
        child: Text(
          'Tambah rekening bank di tab Akun Perkiraan (tipe Aset, centang kas/bank). Pindah dana antar kas/bank '
          'lewat tab Kas & Bank → Transfer Bank.',
          style: _muted,
        ),
      ),
    ]),
  ];

  List<Widget> _tax(TaxReport t) => [
    if (t.rows.isEmpty)
      const EmptyState(icon: Icons.receipt_outlined, title: 'Tidak ada pajak penjualan di bulan ini')
    else
      for (final r in t.rows)
        _card('${r.name}${r.outletName.isEmpty ? '' : ' • ${r.outletName}'}', [
          _amountRow('Dasar pengenaan pajak', r.base, code: '${r.orders} pesanan lunas'),
          _amountRow('Pajak dipungut', r.tax),
          if (r.refunded > 0) _amountRow('Dikurangi refund', -r.refunded),
          const Divider(height: 8),
          _amountRow('Pajak bulan ini', r.net, bold: true),
        ]),
    if (t.accounts.isNotEmpty)
      _card('Utang pajak (jurnal)', [
        for (final a in t.accounts) ...[
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 6, 4, 0),
            child: Text('${a.code}  ${a.name}', style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.w700)),
          ),
          _amountRow('Terutang awal bulan', a.opening),
          _amountRow('Bertambah', a.accrued),
          _amountRow('Disetor / berkurang', -a.paid),
          _amountRow('Terutang akhir bulan', a.closing, bold: true),
        ],
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 4, 4, 8),
          child: Text('Catat setoran lewat Kas & Bank → Pembayaran (akun utang pajak).', style: _muted),
        ),
      ]),
  ];

  List<Widget> _pph21(Pph21Report p) => [
    if (p.rows.isEmpty)
      const EmptyState(icon: Icons.receipt_long_outlined, title: 'Tidak ada slip gaji terbit di bulan ini')
    else
      _card('Per karyawan', [
        for (final r in p.rows)
          _amountRow(r.userName, r.pph21,
              code: [if (r.position.isNotEmpty) r.position, r.outletName, 'bruto ${rupiah.format(r.gross)}'].join(' • ')),
        const Divider(height: 8),
        _amountRow('Total penghasilan bruto', p.totalGross),
        _amountRow('Total PPh 21', p.totalPph21, bold: true),
      ]),
    _card('Utang PPh 21', [
      _amountRow('Disetor bulan ini', p.paid),
      _amountRow('Terutang akhir bulan', p.outstanding, bold: true),
    ]),
  ];

  List<Widget> _trial(TrialBalance t) => [
    _card('Neraca saldo', [
      for (final r in t.rows)
        InkWell(
          onTap: () => _ledger(r.accountId),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 7, horizontal: 4),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(r.name, style: GoogleFonts.plusJakartaSans(fontSize: 14, fontWeight: FontWeight.w500)),
                      Text('${r.code} • D ${rupiah.format(r.debit)} • K ${rupiah.format(r.credit)}', style: _muted),
                    ],
                  ),
                ),
                Text(
                  rupiah.format(r.closing.abs()),
                  style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.w700),
                ),
                const SizedBox(width: 4),
                SizedBox(
                  width: 18,
                  child: Text(r.closing >= 0 ? 'D' : 'K', style: _muted, textAlign: TextAlign.right),
                ),
              ],
            ),
          ),
        ),
      const Divider(height: 8),
      _amountRow('Total debit', t.totalDebit, bold: true),
      _amountRow('Total kredit', t.totalCredit, bold: true),
    ]),
  ];

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
          child: Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final k in [
                ('pl', 'Laba/Rugi'),
                ('bs', 'Neraca'),
                ('cf', 'Arus Kas'),
                ('tb', 'Neraca Saldo'),
                ('tax', 'Pajak Penjualan'),
                if (widget.settings.has('payroll') && (ref.watch(appUserProvider).value?.can('payroll.manage') ?? false))
                  ('pph21', 'PPh 21'),
              ])
                ChoiceChip(
                  label: Text(k.$2),
                  selected: _kind == k.$1,
                  onSelected: (_) {
                    _kind = k.$1;
                    _reload();
                  },
                ),
            ],
          ),
        ),
        Expanded(
          child: FutureBuilder<Object>(
            future: _future,
            builder: (context, snap) {
              if (snap.hasError) {
                return EmptyState(
                  icon: Icons.error_outline,
                  title: 'Gagal memuat laporan',
                  message: errorText(snap.error!),
                  actionLabel: 'Coba lagi',
                  onAction: _reload,
                );
              }
              if (snap.connectionState != ConnectionState.done) return const Center(child: AppLoader());
              final d = snap.data!;
              return RefreshIndicator(
                onRefresh: () async => _reload(),
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 32),
                  children: [
                    if (_kind == 'pl' && _depts.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: DropdownButtonFormField<String?>(
                          isExpanded: true,
                          initialValue: _dept,
                          decoration: const InputDecoration(labelText: 'Departemen', isDense: true),
                          items: [
                            const DropdownMenuItem<String?>(value: null, child: Text('Semua departemen')),
                            for (final d in _depts) DropdownMenuItem<String?>(value: d.id, child: Text(d.name)),
                          ],
                          onChanged: (v) {
                            _dept = v;
                            _reload();
                          },
                        ),
                      ),
                    Row(
                      children: [
                        Expanded(child: Text(_periodText, style: _muted)),
                        TextButton.icon(
                          onPressed: () => _export(d, true),
                          icon: const Icon(Icons.picture_as_pdf_outlined, size: 18),
                          label: const Text('PDF'),
                        ),
                        TextButton.icon(
                          onPressed: () => _export(d, false),
                          icon: const Icon(Icons.table_view_outlined, size: 18),
                          label: const Text('Excel'),
                        ),
                      ],
                    ),
                    ...switch (d) {
                      ProfitLoss p => _profitLoss(p),
                      BalanceSheet b => _balanceSheet(b),
                      TrialBalance t => _trial(t),
                      CashFlow c => _cashFlow(c),
                      TaxReport t => _tax(t),
                      Pph21Report p => _pph21(p),
                      _ => const <Widget>[],
                    },
                  ],
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------- jurnal

class AccJournalsTab extends ConsumerStatefulWidget {
  const AccJournalsTab({
    super.key,
    required this.settings,
    required this.from,
    required this.to,
    this.outletId,
    this.outlets = const [],
  });
  final AccSettings settings;
  final String from;
  final String to;
  final String? outletId;
  final List<OutletInfo> outlets;
  @override
  ConsumerState<AccJournalsTab> createState() => _AccJournalsTabState();
}

class _AccJournalsTabState extends ConsumerState<AccJournalsTab> {
  String? _kind; // 'pending' = menunggu persetujuan (semua tanggal)
  String _q = '';
  late Future<List<Journal>> _future = _load();

  Future<List<Journal>> _load() => ref.read(accountingApiProvider).journals(
    widget.from,
    widget.to,
    outletId: widget.outletId,
    kind: _kind == 'pending' ? null : _kind,
    q: _q,
    status: _kind == 'pending' ? 'pending' : 'posted',
  );

  void _reload() => setState(() {
    _future = _load();
  });

  @override
  void didUpdateWidget(covariant AccJournalsTab old) {
    super.didUpdateWidget(old);
    if (old.from != widget.from || old.to != widget.to || old.outletId != widget.outletId) _reload();
  }

  Future<void> _new() async {
    final ok = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (_) => JournalFormPage(settings: widget.settings, outlets: widget.outlets, outletId: widget.outletId),
      ),
    );
    if (ok == true) _reload();
  }

  Future<void> _open(Journal j) async {
    final changed = await showJournalSheet(context, ref, j);
    if (changed == true) _reload();
  }

  @override
  Widget build(BuildContext context) {
    final canJournal = ref.watch(appUserProvider).value?.can('accounting.journal') ?? false;
    return Scaffold(
      backgroundColor: Colors.transparent,
      floatingActionButton: canJournal
          ? FloatingActionButton.extended(
              onPressed: _new,
              icon: const Icon(Icons.add_rounded),
              label: const Text('Jurnal Umum'),
            )
          : null,
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    decoration: const InputDecoration(isDense: true, prefixIcon: Icon(Icons.search), hintText: 'Cari keterangan / nomor'),
                    onSubmitted: (v) {
                      _q = v.trim();
                      _reload();
                    },
                  ),
                ),
                const SizedBox(width: 8),
                SizedBox(
                  width: 140,
                  child: DropdownButtonFormField<String?>(
                    isExpanded: true,
                    initialValue: _kind,
                    decoration: const InputDecoration(isDense: true),
                    items: [
                      const DropdownMenuItem<String?>(value: null, child: Text('Semua')),
                      for (final e in kJournalKindLabels.entries)
                        DropdownMenuItem<String?>(value: e.key, child: Text(e.value)),
                      if (widget.settings.pro)
                        const DropdownMenuItem<String?>(value: 'pending', child: Text('Menunggu persetujuan')),
                    ],
                    onChanged: (v) {
                      _kind = v;
                      _reload();
                    },
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: FutureBuilder<List<Journal>>(
              future: _future,
              builder: (context, snap) {
                if (snap.hasError) {
                  return EmptyState(icon: Icons.error_outline, title: 'Gagal memuat', message: errorText(snap.error!));
                }
                if (snap.connectionState != ConnectionState.done) return const Center(child: AppLoader());
                final list = snap.data!;
                if (list.isEmpty) {
                  return EmptyState(
                    icon: Icons.menu_book_outlined,
                    title: _kind == 'pending' ? 'Tidak ada jurnal menunggu persetujuan' : 'Belum ada jurnal di bulan ini',
                  );
                }
                return RefreshIndicator(
                  onRefresh: () async => _reload(),
                  child: ListView.separated(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 96),
                    itemCount: list.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 8),
                    itemBuilder: (_, i) {
                      final j = list[i];
                      return Material(
                        color: AppColors.surface,
                        borderRadius: BorderRadius.circular(14),
                        child: ListTile(
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                            side: BorderSide(color: AppColors.border),
                          ),
                          onTap: () => _open(j),
                          title: Text(j.memo, maxLines: 1, overflow: TextOverflow.ellipsis),
                          subtitle: Text(
                            [
                              accDate(j.date),
                              if (j.number.isNotEmpty) j.number,
                              kJournalKindLabels[j.kind] ?? j.kind,
                              if (j.outletName.isNotEmpty) j.outletName,
                            ].join(' • '),
                          ),
                          trailing: Text(rupiah.format(j.total), style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.w700)),
                        ),
                      );
                    },
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------- akun

class AccAccountsTab extends ConsumerStatefulWidget {
  const AccAccountsTab({super.key, required this.from, required this.to, this.outletId});
  final String from;
  final String to;
  final String? outletId;
  @override
  ConsumerState<AccAccountsTab> createState() => _AccAccountsTabState();
}

class _AccAccountsTabState extends ConsumerState<AccAccountsTab> {
  late Future<List<AccAccount>> _future = ref.read(accountingApiProvider).accounts();

  void _reload() => setState(() {
    _future = ref.read(accountingApiProvider).accounts();
  });

  Future<void> _edit([AccAccount? a]) async {
    final ok = await showAccountDialog(context, ref, a);
    if (ok == true) _reload();
  }

  @override
  Widget build(BuildContext context) {
    final manage = ref.watch(appUserProvider).value?.can('accounting.manage') ?? false;
    return Scaffold(
      backgroundColor: Colors.transparent,
      floatingActionButton: manage
          ? FloatingActionButton.extended(
              onPressed: () => _edit(),
              icon: const Icon(Icons.add_rounded),
              label: const Text('Tambah akun'),
            )
          : null,
      body: FutureBuilder<List<AccAccount>>(
        future: _future,
        builder: (context, snap) {
          if (snap.hasError) {
            return EmptyState(icon: Icons.error_outline, title: 'Gagal memuat', message: errorText(snap.error!));
          }
          if (snap.connectionState != ConnectionState.done) return const Center(child: AppLoader());
          final list = snap.data!;
          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 96),
            children: [
              Text(
                'Saldo semua outlet sampai hari ini. Ketuk akun untuk melihat buku besar bulan terpilih.',
                style: GoogleFonts.plusJakartaSans(fontSize: 12.5, color: AppColors.muted),
              ),
              for (final t in kAccTypeLabels.entries) ...[
                if (list.any((a) => a.type == t.key)) ...[
                  Padding(
                    padding: const EdgeInsets.fromLTRB(4, 16, 4, 6),
                    child: Text(
                      t.value.toUpperCase(),
                      style: GoogleFonts.plusJakartaSans(fontSize: 12, fontWeight: FontWeight.w800, color: AppColors.muted),
                    ),
                  ),
                  for (final a in list.where((a) => a.type == t.key))
                    ListTile(
                      dense: true,
                      tileColor: AppColors.surface,
                      enabled: a.active,
                      onTap: () => Navigator.push(
                        context,
                        MaterialPageRoute<void>(
                          builder: (_) => LedgerPage(
                            accountId: a.id,
                            from: widget.from,
                            to: widget.to,
                            outletId: widget.outletId,
                          ),
                        ),
                      ),
                      onLongPress: manage ? () => _edit(a) : null,
                      leading: Text(a.code, style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.w700)),
                      title: Text(a.active ? a.name : '${a.name} (nonaktif)'),
                      trailing: Text(rupiah.format(a.balance),
                          style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.w700,
                              color: a.balance < 0 ? AppColors.danger : AppColors.ink)),
                    ),
                ],
              ],
              if (manage)
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: Text('Tekan lama akun untuk mengubah / menonaktifkan.',
                      textAlign: TextAlign.center,
                      style: GoogleFonts.plusJakartaSans(fontSize: 12, color: AppColors.muted)),
                ),
            ],
          );
        },
      ),
    );
  }
}

// ---------------------------------------------------------------- pengaturan

class AccSettingsTab extends ConsumerStatefulWidget {
  const AccSettingsTab({super.key, required this.settings, required this.onChanged});
  final AccSettings settings;
  final Future<void> Function() onChanged;
  @override
  ConsumerState<AccSettingsTab> createState() => _AccSettingsTabState();
}

class _AccSettingsTabState extends ConsumerState<AccSettingsTab> {
  late Future<List<AccPeriod>> _periods = ref.read(accountingApiProvider).periods();
  bool _busy = false;

  Future<void> _toggle(AccPeriod p) async {
    final close = !p.closed;
    final ok = await showAppDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('${close ? 'Tutup' : 'Buka'} buku ${accMonthTitle(p.month)}?'),
        content: Text(
          close
              ? 'Transaksi bertanggal di bulan ini tidak bisa diubah lagi. Transaksi yang datang terlambat dicatat '
                    'di bulan berikutnya.'
              : 'Bulan ini bisa diubah lagi dan jurnal otomatisnya bisa berubah.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Batal')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(close ? 'Tutup buku' : 'Buka')),
        ],
      ),
    );
    if (ok != true) return;
    setState(() => _busy = true);
    try {
      await ref.read(accountingApiProvider).setPeriod(p.month, close: close);
      if (!mounted) return;
      setState(() {
        _periods = ref.read(accountingApiProvider).periods();
      });
    } catch (e) {
      if (mounted) _toast(context, errorText(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final user = ref.watch(appUserProvider).value;
    final manage = user?.can('accounting.manage') ?? false;
    final canClose = user?.can('accounting.close') ?? false;
    final s = widget.settings;
    Widget tile(IconData icon, String title, String sub, VoidCallback? onTap) => Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(14),
        child: ListTile(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: BorderSide(color: AppColors.border)),
          leading: Icon(icon, color: AppColors.primary),
          title: Text(title),
          subtitle: Text(sub),
          trailing: onTap == null ? null : const Icon(Icons.chevron_right),
          onTap: onTap,
        ),
      ),
    );
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 32),
      children: [
        if (manage) ...[
          tile(
            Icons.event_outlined,
            'Mulai pembukuan & service charge',
            'Mulai ${accDate(s.startDate!)} • service charge '
                '${s.serviceMode == 'revenue' ? 'pendapatan restoran' : 'dibagikan ke karyawan'}',
            () async {
              final r = await showStartDialog(context, ref, s);
              if (r != null) await widget.onChanged();
            },
          ),
          tile(Icons.account_balance_wallet_outlined, 'Saldo Awal',
              'Kas, bank, persediaan, utang, modal per ${accDate(s.startDate!)}', () {
            Navigator.push(context, MaterialPageRoute<void>(builder: (_) => const OpeningPage()));
          }),
          tile(Icons.alt_route_rounded, 'Akun Default (Preferensi)',
              'Akun yang dipakai jurnal otomatis dari modul yang aktif', () {
            Navigator.push(context, MaterialPageRoute<void>(builder: (_) => const MappingsPage()));
          }),
          if (s.pro) ...[
          tile(Icons.workspaces_outline, 'Departemen', 'Pusat biaya untuk laba rugi per departemen', () {
            Navigator.push(context, MaterialPageRoute<void>(builder: (_) => const DepartmentsPage()));
          }),
          tile(Icons.history_rounded, 'Log Aktivitas Jurnal', 'Siapa mencatat, menyetujui, membatalkan, mengubah', () {
            Navigator.push(context, MaterialPageRoute<void>(builder: (_) => const AuditPage()));
          }),
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Material(
              color: AppColors.surface,
              borderRadius: BorderRadius.circular(14),
              child: SwitchListTile(
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: BorderSide(color: AppColors.border)),
                value: s.journalApproval,
                title: const Text('Persetujuan jurnal manual'),
                subtitle: const Text('Jurnal manual dari selain owner masuk buku setelah disetujui owner'),
                onChanged: _busy
                    ? null
                    : (v) async {
                        setState(() => _busy = true);
                        try {
                          await ref.read(accountingApiProvider).saveSettings(
                            startDate: s.startDate!,
                            serviceMode: s.serviceMode,
                            journalApproval: v,
                          );
                          await widget.onChanged();
                        } catch (e) {
                          if (context.mounted) _toast(context, errorText(e));
                        } finally {
                          if (mounted) setState(() => _busy = false);
                        }
                      },
              ),
            ),
          ),
          ],
        ],
        if (canClose) ...[
          const SizedBox(height: 8),
          Text('TUTUP BUKU',
              style: GoogleFonts.plusJakartaSans(fontSize: 12, fontWeight: FontWeight.w800, color: AppColors.muted)),
          const SizedBox(height: 6),
          FutureBuilder<List<AccPeriod>>(
            future: _periods,
            builder: (context, snap) {
              if (snap.hasError) return Text(errorText(snap.error!));
              if (!snap.hasData) return const Center(child: AppLoader());
              final now = DateTime.now();
              final cur = accIso(DateTime(now.year, now.month)).substring(0, 7);
              return Column(
                children: [
                  for (final p in snap.data!)
                    SwitchListTile(
                      contentPadding: const EdgeInsets.symmetric(horizontal: 4),
                      value: p.closed,
                      title: Text(accMonthTitle(p.month)),
                      subtitle: Text(p.closed ? 'Ditutup (terkunci)' : (p.month == cur ? 'Bulan berjalan' : 'Terbuka')),
                      onChanged: _busy || p.month == cur ? null : (_) => _toggle(p),
                    ),
                ],
              );
            },
          ),
        ],
      ],
    );
  }
}
