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
import 'package:rms_yow/core/l10n/l10n.dart';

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
                tooltip: tr('Bulan sebelumnya'),
                icon: const Icon(Icons.chevron_left_rounded),
                onPressed: () => setState(() => _month = DateTime(_month.year, _month.month - 1)),
              ),
              Text(
                accMonthTitle(_from.substring(0, 7)),
                style: GoogleFonts.plusJakartaSans(fontSize: 15, fontWeight: FontWeight.w700),
              ),
              IconButton(
                tooltip: tr('Bulan berikutnya'),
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
                decoration: InputDecoration(isDense: true, labelText: tr('Outlet')),
                items: [
                  DropdownMenuItem<String?>(value: null, child: Text(tr('Semua outlet'))),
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
        appBar: RmsAppBar(title: Text(tr('Akuntansi'))),
        body: _error != null
            ? EmptyState(
                icon: Icons.cloud_off_rounded,
                title: tr('Gagal memuat'),
                message: _error,
                actionLabel: tr('Coba lagi'),
                actionIcon: Icons.refresh_rounded,
                onAction: _load,
              )
            : const Center(child: AppLoader()),
      );
    }
    if (!s.started) {
      return Scaffold(
        appBar: RmsAppBar(title: Text(tr('Akuntansi'))),
        body: EmptyState(
          icon: Icons.account_balance_outlined,
          title: tr('Pembukuan belum dimulai'),
          message: manage
              ? tr('Tentukan tanggal mulai pembukuan. Semua transaksi sejak tanggal itu (penjualan, stok, pembelian, biaya, kas, gaji) otomatis dijurnal.')
              : tr('Owner belum memulai pembukuan.'),
          actionLabel: manage ? tr('Mulai pembukuan') : null,
          actionIcon: Icons.play_arrow_rounded,
          onAction: manage ? _start : null,
        ),
      );
    }
    // Akuntansi sederhana: Laporan, Jurnal Umum, Kas & Bank, Akun Perkiraan, Pengaturan.
    // Akuntansi lengkap (modul accounting_pro) menambah Utang/Piutang Usaha, Aset Tetap, Anggaran.
    final tabs = <(String, Widget)>[
      (
        tr('Laporan'),
        AccReportsTab(
          settings: s,
          from: _from,
          to: _to,
          outletId: _outletId,
          outletName: _outletId == null
              ? (_outlets.length > 1 ? tr('Semua outlet') : (_outlets.firstOrNull?.name ?? ref.read(activeOutletProvider)?.name ?? ''))
              : _outlets.where((o) => o.id == _outletId).firstOrNull?.name ?? '',
        ),
      ),
      (tr('Jurnal Umum'), AccJournalsTab(settings: s, from: _from, to: _to, outletId: _outletId, outlets: _outlets)),
      (
        tr('Kas & Bank'),
        AccCashBankTab(settings: s, from: _from, to: _to, outletId: _outletId, outlets: _outlets),
      ),
      if (s.pro && s.has('purchasing')) (tr('Utang Usaha'), AccPayablesTab(at: _to, outletId: _outletId, outlets: _outlets)),
      if (s.pro) (tr('Piutang Usaha'), AccReceivablesTab(at: _to, outletId: _outletId, outlets: _outlets)),
      if (s.pro) (tr('Aset Tetap'), AccAssetsTab(outletId: _outletId, outlets: _outlets, startDate: s.startDate!)),
      if (s.pro) (tr('Anggaran'), AccBudgetTab(month: _from.substring(0, 7), outletId: _outletId)),
      (tr('Akun Perkiraan'), AccAccountsTab(from: _from, to: _to, outletId: _outletId)),
      if (settingsTab) (tr('Pengaturan'), AccSettingsTab(settings: s, onChanged: _load)),
    ];
    return DefaultTabController(
      length: tabs.length,
      child: Scaffold(
        appBar: RmsAppBar(
          title: Text(tr('Akuntansi')),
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
      ? tr('Masa {0}', [accMonthTitle(widget.from.substring(0, 7))])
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
                if (compare != null) Text(tr('lalu {0}', [rupiah.format(compare)]), style: _muted),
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
        _amountRow(tr('Total {0}', [s.title.toLowerCase()]), s.total, compare: s.compareTotal, bold: true),
      ]);
    }

    return [
      sec('revenue'),
      sec('cogs'),
      _card(tr('Laba kotor'), [_amountRow(tr('Pendapatan − Beban Pokok Penjualan'), p.grossProfit, bold: true)]),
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
                  Text(tr('Laba bersih'), style: GoogleFonts.plusJakartaSans(fontSize: 15, fontWeight: FontWeight.w800)),
                  if (p.compareNet != null) Text(tr('Periode lalu {0}', [rupiah.format(p.compareNet)]), style: _muted),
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
      _amountRow(tr('Total {0}', [s.title.toLowerCase()]), s.total, bold: true),
    ]);
    return [
      if (!b.balanced)
        Padding(
          padding: EdgeInsets.only(bottom: 12),
          child: InfoBanner(tr('Neraca tidak seimbang. Periksa saldo awal.'), tone: Tone.danger),
        ),
      sec(b.assets),
      sec(b.liabilities),
      sec(b.equity, extra: [_amountRow(tr('Laba berjalan'), b.currentEarnings)]),
      _card(tr('Ringkasan'), [
        _amountRow(tr('Total aset'), b.totalAssets, bold: true),
        _amountRow(tr('Total liabilitas + ekuitas'), b.totalLiabilitiesEquity, bold: true),
      ]),
    ];
  }

  List<Widget> _cashFlow(CashFlow c) => [
    _card(tr('Kas & bank'), [
      _amountRow(tr('Saldo awal'), c.opening, bold: true),
    ]),
    for (final s in c.sections)
      if (s.rows.isNotEmpty)
        _card(s.title, [
          for (final r in s.rows) _amountRow(r.name, r.amount, code: r.code, onTap: () => _ledger(r.accountId)),
          const Divider(height: 8),
          _amountRow(tr('Kas bersih'), s.total, bold: true),
        ]),
    _card(tr('Ringkasan'), [
      _amountRow(tr('Kenaikan (penurunan) kas'), c.netChange, bold: true),
      _amountRow(tr('Saldo akhir'), c.closing, bold: true),
    ]),
    _card(tr('Saldo per akun kas & bank'), [
      for (final a in c.accounts)
        _amountRow(a.name, a.closing, code: tr('{0} • awal {1}', [a.code, rupiah.format(a.opening)]), onTap: () => _ledger(a.accountId)),
      Padding(
        padding: const EdgeInsets.fromLTRB(4, 4, 4, 8),
        child: Text(
          tr('Tambah rekening bank di tab Akun Perkiraan (tipe Aset, centang kas/bank). Pindah dana antar kas/bank lewat tab Kas & Bank → Transfer Bank.'),
          style: _muted,
        ),
      ),
    ]),
  ];

  List<Widget> _tax(TaxReport t) => [
    if (t.rows.isEmpty)
      EmptyState(icon: Icons.receipt_outlined, title: tr('Tidak ada pajak penjualan di bulan ini'))
    else
      for (final r in t.rows)
        _card('${r.name}${r.outletName.isEmpty ? '' : ' • ${r.outletName}'}', [
          _amountRow(tr('Dasar pengenaan pajak'), r.base, code: tr('{0} pesanan lunas', [r.orders])),
          _amountRow(tr('Pajak dipungut'), r.tax),
          if (r.refunded > 0) _amountRow(tr('Dikurangi refund'), -r.refunded),
          const Divider(height: 8),
          _amountRow(tr('Pajak bulan ini'), r.net, bold: true),
        ]),
    if (t.accounts.isNotEmpty)
      _card(tr('Utang pajak (jurnal)'), [
        for (final a in t.accounts) ...[
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 6, 4, 0),
            child: Text('${a.code}  ${a.name}', style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.w700)),
          ),
          _amountRow(tr('Terutang awal bulan'), a.opening),
          _amountRow(tr('Bertambah'), a.accrued),
          _amountRow(tr('Disetor / berkurang'), -a.paid),
          _amountRow(tr('Terutang akhir bulan'), a.closing, bold: true),
        ],
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 4, 4, 8),
          child: Text(tr('Catat setoran lewat Kas & Bank → Pembayaran (akun utang pajak).'), style: _muted),
        ),
      ]),
  ];

  List<Widget> _pph21(Pph21Report p) => [
    if (p.rows.isEmpty)
      EmptyState(icon: Icons.receipt_long_outlined, title: tr('Tidak ada slip gaji terbit di bulan ini'))
    else
      _card(tr('Per karyawan'), [
        for (final r in p.rows)
          _amountRow(r.userName, r.pph21,
              code: [if (r.position.isNotEmpty) r.position, r.outletName, tr('bruto {0}', [rupiah.format(r.gross)])].join(' • ')),
        const Divider(height: 8),
        _amountRow(tr('Total penghasilan bruto'), p.totalGross),
        _amountRow(tr('Total PPh 21'), p.totalPph21, bold: true),
      ]),
    _card(tr('Utang PPh 21'), [
      _amountRow(tr('Disetor bulan ini'), p.paid),
      _amountRow(tr('Terutang akhir bulan'), p.outstanding, bold: true),
    ]),
  ];

  List<Widget> _trial(TrialBalance t) => [
    _card(tr('Neraca saldo'), [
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
      _amountRow(tr('Total debit'), t.totalDebit, bold: true),
      _amountRow(tr('Total kredit'), t.totalCredit, bold: true),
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
                ('pl', tr('Laba/Rugi')),
                ('bs', tr('Neraca')),
                ('cf', tr('Arus Kas')),
                ('tb', tr('Neraca Saldo')),
                ('tax', tr('Pajak Penjualan')),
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
                  title: tr('Gagal memuat laporan'),
                  message: errorText(snap.error!),
                  actionLabel: tr('Coba lagi'),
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
                          decoration: InputDecoration(labelText: tr('Departemen'), isDense: true),
                          items: [
                            DropdownMenuItem<String?>(value: null, child: Text(tr('Semua departemen'))),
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
                          label: Text(tr('Excel')),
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
              label: Text(tr('Jurnal Umum')),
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
                    decoration: InputDecoration(isDense: true, prefixIcon: Icon(Icons.search), hintText: tr('Cari keterangan / nomor')),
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
                      DropdownMenuItem<String?>(value: null, child: Text(tr('Semua'))),
                      for (final e in kJournalKindLabels.entries)
                        DropdownMenuItem<String?>(value: e.key, child: Text(e.value)),
                      if (widget.settings.pro)
                        DropdownMenuItem<String?>(value: 'pending', child: Text(tr('Menunggu persetujuan'))),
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
                  return EmptyState(icon: Icons.error_outline, title: tr('Gagal memuat'), message: errorText(snap.error!));
                }
                if (snap.connectionState != ConnectionState.done) return const Center(child: AppLoader());
                final list = snap.data!;
                if (list.isEmpty) {
                  return EmptyState(
                    icon: Icons.menu_book_outlined,
                    title: _kind == 'pending' ? tr('Tidak ada jurnal menunggu persetujuan') : tr('Belum ada jurnal di bulan ini'),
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
  late Future<List<AccAccount>> _future = _load();

  // saldo sampai akhir bulan terpilih, untuk outlet terpilih
  Future<List<AccAccount>> _load() =>
      ref.read(accountingApiProvider).accounts(outletId: widget.outletId, at: widget.to);

  void _reload() => setState(() {
    _future = _load();
  });

  @override
  void didUpdateWidget(covariant AccAccountsTab old) {
    super.didUpdateWidget(old);
    if (old.outletId != widget.outletId || old.to != widget.to) _reload();
  }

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
              label: Text(tr('Tambah akun')),
            )
          : null,
      body: FutureBuilder<List<AccAccount>>(
        future: _future,
        builder: (context, snap) {
          if (snap.hasError) {
            return EmptyState(icon: Icons.error_outline, title: tr('Gagal memuat'), message: errorText(snap.error!));
          }
          if (snap.connectionState != ConnectionState.done) return const Center(child: AppLoader());
          final list = snap.data!;
          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 96),
            children: [
              Text(
                tr(widget.outletId == null
                        ? 'Saldo semua outlet sampai {0}. Ketuk akun untuk melihat buku besar bulan terpilih.'
                        : 'Saldo outlet terpilih sampai {0}. Ketuk akun untuk melihat buku besar bulan terpilih.',
                    [accDate(widget.to)]),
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
                      title: Text(a.active ? a.name : tr('{0} (nonaktif)', [a.name])),
                      trailing: Text(rupiah.format(a.balance),
                          style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.w700,
                              color: a.balance < 0 ? AppColors.danger : AppColors.ink)),
                    ),
                ],
              ],
              if (manage)
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: Text(tr('Tekan lama akun untuk mengubah / menonaktifkan.'),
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
        title: Text(tr(close ? 'Tutup buku {0}?' : 'Buka buku {0}?', [accMonthTitle(p.month)])),
        content: Text(
          close
              ? tr('Transaksi bertanggal di bulan ini tidak bisa diubah lagi. Transaksi yang datang terlambat dicatat di bulan berikutnya.')
              : tr('Bulan ini bisa diubah lagi dan jurnal otomatisnya bisa berubah.'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(tr('Batal'))),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(close ? tr('Tutup buku') : tr('Buka'))),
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
            tr('Mulai pembukuan & service charge'),
            tr(s.serviceMode == 'revenue' ? 'Mulai {0} • service charge pendapatan restoran' : 'Mulai {0} • service charge dibagikan ke karyawan',
                [accDate(s.startDate!)]),
            () async {
              final r = await showStartDialog(context, ref, s);
              if (r != null) await widget.onChanged();
            },
          ),
          tile(Icons.account_balance_wallet_outlined, tr('Saldo Awal'),
              tr('Kas, bank, persediaan, utang, modal per {0}', [accDate(s.startDate!)]), () {
            Navigator.push(context, MaterialPageRoute<void>(builder: (_) => const OpeningPage()));
          }),
          tile(Icons.alt_route_rounded, tr('Akun Default (Preferensi)'),
              tr('Akun yang dipakai jurnal otomatis dari modul yang aktif'), () {
            Navigator.push(context, MaterialPageRoute<void>(builder: (_) => const MappingsPage()));
          }),
          if (s.pro) ...[
          tile(Icons.workspaces_outline, tr('Departemen'), tr('Pusat biaya untuk laba rugi per departemen'), () {
            Navigator.push(context, MaterialPageRoute<void>(builder: (_) => const DepartmentsPage()));
          }),
          tile(Icons.history_rounded, tr('Log Aktivitas Jurnal'), tr('Siapa mencatat, menyetujui, membatalkan, mengubah'), () {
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
                title: Text(tr('Persetujuan jurnal manual')),
                subtitle: Text(tr('Jurnal manual dari selain owner masuk buku setelah disetujui owner')),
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
          Text(tr('TUTUP BUKU'),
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
                      subtitle: Text(p.closed ? tr('Ditutup (terkunci)') : (p.month == cur ? tr('Bulan berjalan') : tr('Terbuka'))),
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
