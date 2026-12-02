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
import 'accounting_forms.dart';
import 'accounting_models.dart';
import 'accounting_tabs3.dart';
import 'package:rms_yow/core/l10n/l10n.dart';

// Kas & Bank ala Accurate: saldo kas/bank, Penerimaan, Pembayaran, Transfer Bank (semuanya jurnal manual),
// Rekonsiliasi Bank hanya di Akuntansi lengkap.

int _money(String s) => int.tryParse(s.replaceAll(RegExp(r'[^0-9]'), '')) ?? 0;
final _digits = [FilteringTextInputFormatter.digitsOnly];

void _toast(BuildContext context, String m) =>
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));

TextStyle get _muted => GoogleFonts.plusJakartaSans(fontSize: 12, color: AppColors.muted);

enum CashKind { receipt, payment, transfer }

extension on CashKind {
  String get title => switch (this) {
    CashKind.receipt => tr('Penerimaan'),
    CashKind.payment => tr('Pembayaran'),
    CashKind.transfer => 'Transfer Bank',
  };
  String get hint => switch (this) {
    CashKind.receipt => tr('Uang masuk ke kas/bank: setoran modal, pencairan QRIS/online, pendapatan lain'),
    CashKind.payment => tr('Uang keluar dari kas/bank: setor pajak, bayar gaji, prive, biaya yang belum tercatat'),
    CashKind.transfer => tr('Pindah dana antar kas/bank: setor kas laci ke bank, tarik tunai'),
  };
  IconData get icon => switch (this) {
    CashKind.receipt => Icons.south_west_rounded,
    CashKind.payment => Icons.north_east_rounded,
    CashKind.transfer => Icons.swap_horiz_rounded,
  };
}

class AccCashBankTab extends ConsumerStatefulWidget {
  const AccCashBankTab({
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
  ConsumerState<AccCashBankTab> createState() => _AccCashBankTabState();
}

class _AccCashBankTabState extends ConsumerState<AccCashBankTab> {
  late Future<List<AccAccount>> _future = _load();

  // saldo sampai akhir bulan terpilih, untuk outlet terpilih (kosong = gabungan)
  Future<List<AccAccount>> _load() async => [
    for (final a in await ref.read(accountingApiProvider).accounts(outletId: widget.outletId, at: widget.to))
      if (a.active && a.isCash) a,
  ];

  void _reload() => setState(() {
    _future = _load();
  });

  @override
  void didUpdateWidget(covariant AccCashBankTab old) {
    super.didUpdateWidget(old);
    if (old.outletId != widget.outletId || old.to != widget.to) _reload();
  }

  Future<void> _form(CashKind kind) async {
    final ok = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (_) => CashBankFormPage(kind: kind, settings: widget.settings, outlets: widget.outlets, outletId: widget.outletId),
      ),
    );
    if (ok == true) _reload();
  }

  void _ledger(String id) => Navigator.push(
    context,
    MaterialPageRoute<void>(
      builder: (_) => LedgerPage(accountId: id, from: widget.from, to: widget.to, outletId: widget.outletId),
    ),
  );

  void _reconcile() => Navigator.push(
    context,
    MaterialPageRoute<void>(
      builder: (_) => Scaffold(
        appBar: RmsAppBar(title: Text(tr('Rekonsiliasi Bank'))),
        body: AccBankTab(from: widget.from, to: widget.to, outletId: widget.outletId),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final canJournal = ref.watch(appUserProvider).value?.can('accounting.journal') ?? false;
    Widget action(CashKind k) => Expanded(
      child: OutlinedButton.icon(
        onPressed: () => _form(k),
        icon: Icon(k.icon, size: 18),
        label: Text(k.title, overflow: TextOverflow.ellipsis),
      ),
    );
    return FutureBuilder<List<AccAccount>>(
      future: _future,
      builder: (context, snap) {
        if (snap.hasError) {
          return EmptyState(
            icon: Icons.error_outline,
            title: tr('Gagal memuat'),
            message: errorText(snap.error!),
            actionLabel: tr('Coba lagi'),
            onAction: _reload,
          );
        }
        if (snap.connectionState != ConnectionState.done) return const Center(child: AppLoader());
        final list = snap.data!;
        final total = list.fold(0, (s, a) => s + a.balance);
        return RefreshIndicator(
          onRefresh: () async => _reload(),
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 32),
            children: [
              if (canJournal) ...[
                Row(
                  children: [
                    action(CashKind.receipt),
                    const SizedBox(width: 8),
                    action(CashKind.payment),
                  ],
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    action(CashKind.transfer),
                    if (widget.settings.pro) ...[
                      const SizedBox(width: 8),
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: _reconcile,
                          icon: const Icon(Icons.fact_check_outlined, size: 18),
                          label: Text(tr('Rekonsiliasi Bank'), overflow: TextOverflow.ellipsis),
                        ),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 12),
              ],
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(color: AppColors.primarySoft, borderRadius: BorderRadius.circular(16)),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(tr('Total kas & bank'), style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.w800)),
                    ),
                    Text(
                      rupiah.format(total),
                      style: GoogleFonts.plusJakartaSans(fontSize: 18, fontWeight: FontWeight.w800, color: AppColors.primary),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              for (final a in list)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Material(
                    color: AppColors.surface,
                    borderRadius: BorderRadius.circular(14),
                    child: ListTile(
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                        side: BorderSide(color: AppColors.border),
                      ),
                      onTap: () => _ledger(a.id),
                      leading: Icon(
                        a.code.startsWith('1-13') ? Icons.account_balance_outlined : Icons.payments_outlined,
                        color: AppColors.primary,
                      ),
                      title: Text(a.name),
                      subtitle: Text(tr('{0} • ketuk untuk Histori Bank', [a.code])),
                      trailing: Text(
                        rupiah.format(a.balance),
                        style: GoogleFonts.plusJakartaSans(
                          fontWeight: FontWeight.w700,
                          color: a.balance < 0 ? AppColors.danger : AppColors.ink,
                        ),
                      ),
                    ),
                  ),
                ),
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                  '${tr(widget.outletId == null ? 'Saldo semua outlet sampai {0}.' : 'Saldo outlet terpilih sampai {0}.', [accDate(widget.to)])} '
                  '${tr('Penjualan, setoran kasir, pembayaran supplier dan biaya dari menu lain sudah otomatis tercatat. Tambah rekening bank lewat Akun Perkiraan (tipe Aset, centang kas/bank).')}',
                  style: _muted,
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _Detail {
  _Detail({this.accountId});
  String? accountId;
  String? departmentId;
  final amount = TextEditingController();
  final memo = TextEditingController();
  List<TextEditingController> get ctls => [amount, memo];
}

/// Form Penerimaan / Pembayaran / Transfer Bank. Disimpan sebagai jurnal manual (bisa butuh persetujuan).
class CashBankFormPage extends ConsumerStatefulWidget {
  const CashBankFormPage({
    super.key,
    required this.kind,
    required this.settings,
    this.outlets = const [],
    this.outletId,
  });
  final CashKind kind;
  final AccSettings settings;
  final List<OutletInfo> outlets;
  final String? outletId;
  @override
  ConsumerState<CashBankFormPage> createState() => _CashBankFormPageState();
}

class _CashBankFormPageState extends ConsumerState<CashBankFormPage> {
  List<AccAccount>? _accounts;
  List<AccDepartment> _depts = const [];
  DateTime _date = DateTime.now();
  late String? _outletId = widget.outletId ?? ref.read(sessionProvider).value?.outlet?.id;
  String? _bank; // kas/bank utama (Transfer: dari)
  String? _to; // Transfer: ke
  final _memo = TextEditingController();
  final _details = [_Detail()];
  final _transfer = TextEditingController();
  bool _saving = false;

  bool get _isTransfer => widget.kind == CashKind.transfer;

  @override
  void initState() {
    super.initState();
    _memo.text = widget.kind.title;
    ref.read(accountingApiProvider).accounts().then((l) {
      if (!mounted) return;
      final act = [for (final a in l) if (a.active) a];
      String? code(String c) => act.where((a) => a.code == c).firstOrNull?.id;
      setState(() {
        _accounts = act;
        _bank = _isTransfer ? code('1-1100') : code('1-1300');
        _to = _isTransfer ? code('1-1300') : null;
      });
    });
    if (widget.settings.pro) {
      ref.read(accountingApiProvider).departments().then((l) {
        if (mounted) setState(() => _depts = [for (final d in l) if (d.active) d]);
      });
    }
  }

  @override
  void dispose() {
    _memo.dispose();
    _transfer.dispose();
    for (final d in _details) {
      for (final c in d.ctls) {
        c.dispose();
      }
    }
    super.dispose();
  }

  int get _total => _isTransfer ? _money(_transfer.text) : _details.fold(0, (s, d) => s + _money(d.amount.text));

  /// Pilihan cepat akun lawan (Rincian) sesuai modul aktif.
  List<(String, String)> get _quick {
    final s = widget.settings;
    return switch (widget.kind) {
      CashKind.receipt => [
        ('3-1000', tr('Setoran modal')),
        ('1-1400', tr('Pencairan QRIS/EDC')),
        ('1-1500', tr('Pencairan GoFood/Grab')),
        ('7-1000', tr('Pendapatan lain')),
      ],
      CashKind.payment => [
        ('2-1300', tr('Setor PB1')),
        if (s.has('payroll')) ('2-1200', tr('Bayar gaji')),
        if (s.has('payroll')) ('2-1500', tr('Setor PPh 21')),
        if (s.serviceMode == 'employee') ('2-1600', tr('Bagikan service')),
        ('3-2000', tr('Prive')),
        ('6-5000', tr('Biaya bank')),
      ],
      CashKind.transfer => const [],
    };
  }

  void _pick(String code) {
    final id = _accounts?.where((a) => a.code == code).firstOrNull?.id;
    if (id == null) return;
    setState(() {
      final empty = _details.where((d) => d.accountId == null).firstOrNull;
      if (empty != null) {
        empty.accountId = id;
      } else {
        _details.add(_Detail(accountId: id));
      }
    });
  }

  Future<void> _save() async {
    final api = ref.read(accountingApiProvider);
    final memo = _memo.text.trim();
    final total = _total;
    if (_bank == null || memo.isEmpty || total <= 0) {
      _toast(context, tr('Lengkapi akun kas/bank, keterangan dan nilai'));
      return;
    }
    final List<({String accountId, int debit, int credit, String memo, String? departmentId})> lines;
    if (_isTransfer) {
      if (_to == null || _to == _bank) {
        _toast(context, tr('Pilih kas/bank tujuan yang berbeda'));
        return;
      }
      lines = [
        (accountId: _to!, debit: total, credit: 0, memo: '', departmentId: null),
        (accountId: _bank!, debit: 0, credit: total, memo: '', departmentId: null),
      ];
    } else {
      final det = [for (final d in _details) if (d.accountId != null && _money(d.amount.text) > 0) d];
      if (det.length != _details.where((d) => _money(d.amount.text) > 0).length || det.isEmpty) {
        _toast(context, tr('Setiap rincian bernilai harus punya akun'));
        return;
      }
      final inbound = widget.kind == CashKind.receipt;
      lines = [
        (accountId: _bank!, debit: inbound ? total : 0, credit: inbound ? 0 : total, memo: '', departmentId: null),
        for (final d in det)
          (
            accountId: d.accountId!,
            debit: inbound ? 0 : _money(d.amount.text),
            credit: inbound ? _money(d.amount.text) : 0,
            memo: d.memo.text.trim(),
            departmentId: d.departmentId,
          ),
      ];
    }
    setState(() => _saving = true);
    try {
      final j = await api.createJournal(date: accIso(_date), outletId: _outletId, memo: memo, lines: lines);
      if (!mounted) return;
      if (j.pending) _toast(context, tr('Diajukan, masuk buku setelah disetujui owner'));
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
    final cash = [for (final a in accs ?? const <AccAccount>[]) if (a.isCash) a];
    final others = [for (final a in accs ?? const <AccAccount>[]) if (!a.isCash) a];
    return Scaffold(
      appBar: RmsAppBar(title: Text(widget.kind.title)),
      bottomNavigationBar: BottomActionBar(
        top: Text(tr('Total {0}', [rupiah.format(_total)]), style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.w800)),
        children: [
          FilledButton.icon(
            onPressed: _saving || accs == null ? null : _save,
            icon: const Icon(Icons.save_outlined),
            label: Text(_saving ? tr('Menyimpan…') : tr('Simpan')),
          ),
        ],
      ),
      body: accs == null
          ? const Center(child: AppLoader())
          : ListView(
              padding: formPagePadding(context),
              children: [
                Text(widget.kind.hint, style: _muted),
                const SizedBox(height: 12),
                AccountPicker(
                  accounts: cash,
                  value: _bank,
                  label: _isTransfer ? tr('Dari kas/bank') : (widget.kind == CashKind.receipt ? tr('Masuk ke kas/bank') : tr('Dibayar dari kas/bank')),
                  onChanged: (v) => setState(() => _bank = v),
                ),
                if (_isTransfer) ...[
                  const SizedBox(height: 12),
                  AccountPicker(accounts: cash, value: _to, label: tr('Ke kas/bank'), onChanged: (v) => setState(() => _to = v)),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _transfer,
                    keyboardType: TextInputType.number,
                    inputFormatters: const [ThousandsInputFormatter()],
                    onChanged: (_) => setState(() {}),
                    decoration: InputDecoration(labelText: tr('Nilai transfer'), prefixText: tr('Rp ')),
                  ),
                ],
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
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
                    ),
                  ],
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
                if (!_isTransfer) ...[
                  const SizedBox(height: 16),
                  Text(tr('RINCIAN'), style: GoogleFonts.plusJakartaSans(fontSize: 12, fontWeight: FontWeight.w800, color: AppColors.muted)),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [for (final q in _quick) ActionChip(label: Text(q.$2), onPressed: () => _pick(q.$1))],
                  ),
                  for (var i = 0; i < _details.length; i++)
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
                                  key: ValueKey('cb_${identityHashCode(_details[i])}_${_details[i].accountId}'),
                                  accounts: others,
                                  value: _details[i].accountId,
                                  label: tr('Akun'),
                                  onChanged: (v) => setState(() => _details[i].accountId = v),
                                ),
                              ),
                              IconButton(
                                tooltip: tr('Hapus rincian'),
                                onPressed: _details.length <= 1
                                    ? null
                                    : () => setState(() {
                                        disposeAfterClose(_details[i].ctls);
                                        _details.removeAt(i);
                                      }),
                                icon: const Icon(Icons.close_rounded),
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          TextField(
                            controller: _details[i].amount,
                            keyboardType: TextInputType.number,
                            inputFormatters: const [ThousandsInputFormatter()],
                            onChanged: (_) => setState(() {}),
                            decoration: InputDecoration(labelText: tr('Nilai'), prefixText: tr('Rp '), isDense: true),
                          ),
                          const SizedBox(height: 8),
                          TextField(
                            controller: _details[i].memo,
                            decoration: InputDecoration(labelText: tr('Catatan (opsional)'), isDense: true),
                          ),
                          if (_depts.isNotEmpty) ...[
                            const SizedBox(height: 8),
                            DropdownButtonFormField<String?>(
                              isExpanded: true,
                              initialValue: _details[i].departmentId,
                              decoration: InputDecoration(labelText: tr('Departemen'), isDense: true),
                              items: [
                                DropdownMenuItem<String?>(value: null, child: Text(tr('Tanpa departemen'))),
                                for (final d in _depts) DropdownMenuItem<String?>(value: d.id, child: Text(d.name)),
                              ],
                              onChanged: (v) => setState(() => _details[i].departmentId = v),
                            ),
                          ],
                        ],
                      ),
                    ),
                  const SizedBox(height: 10),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton.icon(
                      onPressed: () => setState(() => _details.add(_Detail())),
                      icon: const Icon(Icons.add_rounded),
                      label: Text(tr('Tambah rincian')),
                    ),
                  ),
                ],
                const SizedBox(height: 80),
              ],
            ),
    );
  }
}
