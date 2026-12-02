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
import '../auth/auth_providers.dart';
import 'accounting_api.dart';
import 'accounting_forms.dart';
import 'accounting_models.dart';
import 'package:rms_yow/core/l10n/l10n.dart';

// Tahap 3: Utang supplier (umur utang, bayar), Piutang QRIS/EDC/online (pencairan), Bank (rekonsiliasi).

int _i(Object? v) => (v as num?)?.toInt() ?? 0;
int _money(String s) => int.tryParse(s.replaceAll(RegExp(r'[^0-9]'), '')) ?? 0;
Map<String, dynamic> _m(Object? v) => Map<String, dynamic>.from(v as Map);
final _digits = [FilteringTextInputFormatter.digitsOnly];

void _toast(BuildContext context, String m) =>
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));

/// Label tampilan (ikut bahasa aplikasi); kuncinya nilai yang tersimpan.
Map<String, String> get kAgeBuckets => {
  'current': tr('Belum jatuh tempo'),
  'd30': tr('1–30 hari'),
  'd60': tr('31–60 hari'),
  'd90': tr('61–90 hari'),
  'over': tr('> 90 hari'),
};

Map<String, int> _buckets(Object? v) => {for (final e in (v as Map? ?? const {}).entries) '${e.key}': _i(e.value)};

TextStyle get _muted => GoogleFonts.plusJakartaSans(fontSize: 12, color: AppColors.muted);

Future<List<AccAccount>> _cashAccounts(WidgetRef ref) async =>
    [for (final a in await ref.read(accountingApiProvider).accounts()) if (a.active && a.isCash) a];

Widget _bucketChips(Map<String, int> b, {bool receivable = false}) => Wrap(
  spacing: 6,
  runSpacing: 6,
  children: [
    for (final e in kAgeBuckets.entries)
      if ((b[e.key] ?? 0) != 0)
        StatusPill(
          '${receivable && e.key == 'current' ? tr('≤ 1 hari') : e.value}: ${rupiah.format(b[e.key])}',
          tone: switch (e.key) {
            'current' => Tone.success,
            'd30' => Tone.warning,
            _ => Tone.danger,
          },
        ),
  ],
);

Widget _cardBox({required Widget child}) => Container(
  margin: const EdgeInsets.only(bottom: 10),
  padding: const EdgeInsets.all(14),
  decoration: BoxDecoration(
    color: AppColors.surface,
    borderRadius: BorderRadius.circular(16),
    border: Border.all(color: AppColors.border),
  ),
  child: child,
);

// ================================================================ utang supplier

class AccPayablesTab extends ConsumerStatefulWidget {
  const AccPayablesTab({super.key, required this.at, this.outletId, this.outlets = const []});
  final String at;
  final String? outletId;
  final List<OutletInfo> outlets;
  @override
  ConsumerState<AccPayablesTab> createState() => _AccPayablesTabState();
}

class _AccPayablesTabState extends ConsumerState<AccPayablesTab> {
  late Future<Map<String, dynamic>> _future = _load();

  Future<Map<String, dynamic>> _load() async => _m(
    await ref
        .read(apiClientProvider)
        .get('/accounting/payables', query: {'at': widget.at, 'outlet_id': ?widget.outletId}),
  );

  void _reload() => setState(() {
    _future = _load();
  });

  @override
  void didUpdateWidget(covariant AccPayablesTab old) {
    super.didUpdateWidget(old);
    if (old.at != widget.at || old.outletId != widget.outletId) _reload();
  }

  Future<void> _terms(String supplierId, String name, int days) async {
    final c = TextEditingController(text: '$days');
    final v = await showAppDialog<int>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(supplierId == '*' ? tr('Termin bawaan') : tr('Termin {0}', [name])),
        content: TextField(
          controller: c,
          autofocus: true,
          keyboardType: TextInputType.number,
          inputFormatters: _digits,
          decoration: InputDecoration(labelText: tr('Jatuh tempo (hari setelah barang diterima)'), suffixText: tr('hari')),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: Text(tr('Batal'))),
          FilledButton(onPressed: () => Navigator.pop(ctx, _money(c.text)), child: Text(tr('Simpan'))),
        ],
      ),
    );
    disposeAfterClose([c]);
    if (v == null) return;
    try {
      await ref.read(apiClientProvider).put('/accounting/payables/terms', data: {'supplier_id': supplierId, 'days': v});
      _reload();
    } catch (e) {
      if (mounted) _toast(context, errorText(e));
    }
  }

  Future<void> _pay(Map<String, dynamic> s) async {
    final cash = await _cashAccounts(ref);
    if (!mounted) return;
    final amount = TextEditingController(text: _i(s['total']) > 0 ? rupiahInput(_i(s['total'])) : '');
    final note = TextEditingController();
    String? account = cash.where((a) => a.code.startsWith('1-13')).firstOrNull?.id ?? cash.firstOrNull?.id;
    String? outlet = widget.outletId ??
        ((s['bills'] as List?)?.isNotEmpty == true ? _m((s['bills'] as List).first)['outlet_id'] as String? : null) ??
        widget.outlets.firstOrNull?.id ??
        ref.read(sessionProvider).value?.outlet?.id;
    var day = DateTime.now();
    final ok = await showAppDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) => AlertDialog(
          title: Text(tr('Bayar {0}', [s['name']])),
          content: SizedBox(width: 420, child: SingleChildScrollView(
            child: SizedBox(
              width: 400,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(tr('Sisa utang {0}. Pembayaran dialokasikan ke tagihan terlama.', [rupiah.format(_i(s['total']))]), style: _muted),
                  const SizedBox(height: 12),
                  TextField(
                    controller: amount,
                    keyboardType: TextInputType.number,
                    inputFormatters: const [ThousandsInputFormatter()],
                    decoration: InputDecoration(labelText: tr('Jumlah dibayar'), prefixText: tr('Rp ')),
                  ),
                  const SizedBox(height: 12),
                  AccountPicker(accounts: cash, value: account, label: tr('Dibayar dari'), onChanged: (v) => setS(() => account = v)),
                  if (widget.outlets.length > 1) ...[
                    const SizedBox(height: 12),
                    DropdownButtonFormField<String>(
                      isExpanded: true,
                      initialValue: widget.outlets.any((o) => o.id == outlet) ? outlet : null,
                      decoration: InputDecoration(labelText: tr('Outlet')),
                      items: [for (final o in widget.outlets) DropdownMenuItem(value: o.id, child: Text(o.name))],
                      onChanged: (v) => setS(() => outlet = v),
                    ),
                  ],
                  const SizedBox(height: 12),
                  OutlinedButton.icon(
                    onPressed: () async {
                      final d = await showDatePicker(
                        context: ctx,
                        initialDate: day,
                        firstDate: DateTime(2020),
                        lastDate: DateTime.now(),
                      );
                      if (d != null) setS(() => day = d);
                    },
                    icon: const Icon(Icons.event_outlined, size: 18),
                    label: Text(tr('Tanggal {0}', [accDate(accIso(day))])),
                  ),
                  const SizedBox(height: 12),
                  TextField(controller: note, maxLength: 200, decoration: InputDecoration(labelText: tr('Catatan'), counterText: '')),
                ],
              ),
            ),
          )),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(tr('Batal'))),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(tr('Bayar'))),
          ],
        ),
      ),
    );
    final amt = _money(amount.text), noteV = note.text.trim();
    disposeAfterClose([amount, note]);
    if (ok != true || !mounted) return;
    if (amt <= 0 || account == null) {
      _toast(context, tr('Isi jumlah dan akun kas/bank'));
      return;
    }
    try {
      await ref.read(apiClientProvider).post('/accounting/payables/pay', data: {
        'supplier_id': s['supplier_id'],
        'amount': amt,
        'date': accIso(day),
        'account_id': account,
        'outlet_id': outlet,
        'note': noteV,
      });
      if (mounted) _toast(context, tr('Pembayaran dicatat'));
      _reload();
    } catch (e) {
      if (mounted) _toast(context, errorText(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    final user = ref.watch(appUserProvider).value;
    final canPay = user?.can('accounting.journal') ?? false;
    final manage = user?.can('accounting.manage') ?? false;
    return FutureBuilder<Map<String, dynamic>>(
      future: _future,
      builder: (context, snap) {
        if (snap.hasError) {
          return EmptyState(icon: Icons.error_outline, title: tr('Gagal memuat'), message: errorText(snap.error!));
        }
        if (snap.connectionState != ConnectionState.done) return const Center(child: AppLoader());
        final d = snap.data!;
        final sups = [for (final s in (d['suppliers'] as List? ?? const [])) _m(s)];
        return RefreshIndicator(
          onRefresh: () async => _reload(),
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 32),
            children: [
              _cardBox(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Expanded(child: Text(tr('Total utang supplier per {0}', [accDate(widget.at)]), style: _muted)),
                        if (manage)
                          TextButton(
                            onPressed: () => _terms('*', '', _i(d['default_terms'])),
                            child: Text(tr('Termin bawaan {0} hari', [_i(d['default_terms'])])),
                          ),
                      ],
                    ),
                    Text(rupiah.format(_i(d['total'])),
                        style: GoogleFonts.plusJakartaSans(fontSize: 22, fontWeight: FontWeight.w800, color: AppColors.primary)),
                    const SizedBox(height: 8),
                    _bucketChips(_buckets(d['buckets'])),
                  ],
                ),
              ),
              if (sups.isEmpty)
                EmptyState(icon: Icons.local_shipping_outlined, title: tr('Tidak ada utang supplier'))
              else
                for (final s in sups)
                  _cardBox(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text('${s['name']}', style: GoogleFonts.plusJakartaSans(fontSize: 15, fontWeight: FontWeight.w700)),
                                  Text(tr('Termin {0} hari • sudah dibayar {1}', [_i(s['terms']), rupiah.format(_i(s['paid']))]), style: _muted),
                                ],
                              ),
                            ),
                            Text(rupiah.format(_i(s['total'])),
                                style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.w800,
                                    color: _i(s['total']) < 0 ? AppColors.success : AppColors.ink)),
                          ],
                        ),
                        const SizedBox(height: 8),
                        _bucketChips(_buckets(s['buckets'])),
                        for (final b in [for (final x in (s['bills'] as List? ?? const [])) _m(x)])
                          Padding(
                            padding: const EdgeInsets.only(top: 8),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    [
                                      '${b['number']}',
                                      if ('${b['invoice_no']}'.isNotEmpty) tr('faktur {0}', [b['invoice_no']]),
                                      tr('jatuh tempo {0}', [accDate('${b['due']}')]),
                                      if (_i(b['days_over']) > 0) tr('lewat {0} hari', [_i(b['days_over'])]),
                                    ].join(' • '),
                                    style: GoogleFonts.plusJakartaSans(
                                      fontSize: 12.5,
                                      color: _i(b['days_over']) > 0 ? AppColors.danger : AppColors.muted,
                                    ),
                                  ),
                                ),
                                Text(rupiah.format(_i(b['remaining'])), style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.w600)),
                              ],
                            ),
                          ),
                        if (canPay || manage)
                          Padding(
                            padding: const EdgeInsets.only(top: 10),
                            child: Wrap(
                              spacing: 8,
                              children: [
                                if (canPay && _i(s['total']) > 0)
                                  FilledButton.tonalIcon(
                                    onPressed: () => _pay(s),
                                    icon: const Icon(Icons.payments_outlined, size: 18),
                                    label: Text(tr('Bayar')),
                                  ),
                                if (manage)
                                  TextButton(
                                    onPressed: () => _terms('${s['supplier_id']}', '${s['name']}', _i(s['terms'])),
                                    child: Text(tr('Ubah termin')),
                                  ),
                              ],
                            ),
                          ),
                      ],
                    ),
                  ),
            ],
          ),
        );
      },
    );
  }
}

// ================================================================ piutang

class AccReceivablesTab extends ConsumerStatefulWidget {
  const AccReceivablesTab({super.key, required this.at, this.outletId, this.outlets = const []});
  final String at;
  final String? outletId;
  final List<OutletInfo> outlets;
  @override
  ConsumerState<AccReceivablesTab> createState() => _AccReceivablesTabState();
}

class _AccReceivablesTabState extends ConsumerState<AccReceivablesTab> {
  late Future<Map<String, dynamic>> _future = _load();

  Future<Map<String, dynamic>> _load() async => _m(
    await ref
        .read(apiClientProvider)
        .get('/accounting/receivables', query: {'at': widget.at, 'outlet_id': ?widget.outletId}),
  );

  void _reload() => setState(() {
    _future = _load();
  });

  @override
  void didUpdateWidget(covariant AccReceivablesTab old) {
    super.didUpdateWidget(old);
    if (old.at != widget.at || old.outletId != widget.outletId) _reload();
  }

  Future<void> _settle(Map<String, dynamic> c) async {
    final cash = await _cashAccounts(ref);
    if (!mounted) return;
    final received = TextEditingController();
    final fee = TextEditingController();
    final note = TextEditingController();
    String? bank = cash.where((a) => a.code.startsWith('1-13')).firstOrNull?.id ?? cash.firstOrNull?.id;
    String? outlet = widget.outletId ?? widget.outlets.firstOrNull?.id ?? ref.read(sessionProvider).value?.outlet?.id;
    var day = DateTime.now();
    final online = !(c['channel'] == 'qris' || c['channel'] == 'card');
    final ok = await showAppDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) {
          final gross = _money(received.text) + _money(fee.text);
          return AlertDialog(
            title: Text(tr('Pencairan {0}', [c['label']])),
            content: SizedBox(width: 420, child: SingleChildScrollView(
              child: SizedBox(
                width: 400,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(tr('Belum cair {0}. Lihat laporan pencairan / mutasi rekening.', [rupiah.format(_i(c['outstanding']))]), style: _muted),
                    const SizedBox(height: 12),
                    TextField(
                      controller: received,
                      keyboardType: TextInputType.number,
                      inputFormatters: const [ThousandsInputFormatter()],
                      onChanged: (_) => setS(() {}),
                      decoration: InputDecoration(labelText: tr('Dana masuk ke rekening'), prefixText: tr('Rp ')),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: fee,
                      keyboardType: TextInputType.number,
                      inputFormatters: const [ThousandsInputFormatter()],
                      onChanged: (_) => setS(() {}),
                      decoration: InputDecoration(
                        labelText: online ? tr('Potongan komisi platform') : tr('Potongan MDR'),
                        prefixText: tr('Rp '),
                        helperText: tr('Piutang berkurang {0} (dana masuk + potongan)', [rupiah.format(gross)]),
                      ),
                    ),
                    const SizedBox(height: 12),
                    AccountPicker(accounts: cash, value: bank, label: tr('Masuk ke'), onChanged: (v) => setS(() => bank = v)),
                    if (widget.outlets.length > 1) ...[
                      const SizedBox(height: 12),
                      DropdownButtonFormField<String>(
                        isExpanded: true,
                        initialValue: widget.outlets.any((o) => o.id == outlet) ? outlet : null,
                        decoration: InputDecoration(labelText: tr('Outlet')),
                        items: [for (final o in widget.outlets) DropdownMenuItem(value: o.id, child: Text(o.name))],
                        onChanged: (v) => setS(() => outlet = v),
                      ),
                    ],
                    const SizedBox(height: 12),
                    OutlinedButton.icon(
                      onPressed: () async {
                        final d = await showDatePicker(
                          context: ctx,
                          initialDate: day,
                          firstDate: DateTime(2020),
                          lastDate: DateTime.now(),
                        );
                        if (d != null) setS(() => day = d);
                      },
                      icon: const Icon(Icons.event_outlined, size: 18),
                      label: Text(tr('Tanggal dana masuk {0}', [accDate(accIso(day))])),
                    ),
                    const SizedBox(height: 12),
                    TextField(controller: note, maxLength: 200, decoration: InputDecoration(labelText: tr('Catatan'), counterText: '')),
                  ],
                ),
              ),
            )),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(tr('Batal'))),
              FilledButton(onPressed: gross > 0 ? () => Navigator.pop(ctx, true) : null, child: Text(tr('Simpan'))),
            ],
          );
        },
      ),
    );
    final r = _money(received.text), f = _money(fee.text), n = note.text.trim();
    disposeAfterClose([received, fee, note]);
    if (ok != true || !mounted || bank == null) return;
    try {
      await ref.read(apiClientProvider).post('/accounting/receivables/settle', data: {
        'channel': c['channel'],
        'date': accIso(day),
        'outlet_id': outlet,
        'received': r,
        'fee': f,
        'bank_account_id': bank,
        'note': n,
      });
      if (mounted) _toast(context, tr('Pencairan dicatat'));
      _reload();
    } catch (e) {
      if (mounted) _toast(context, errorText(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    final canSettle = ref.watch(appUserProvider).value?.can('accounting.journal') ?? false;
    return FutureBuilder<Map<String, dynamic>>(
      future: _future,
      builder: (context, snap) {
        if (snap.hasError) {
          return EmptyState(icon: Icons.error_outline, title: tr('Gagal memuat'), message: errorText(snap.error!));
        }
        if (snap.connectionState != ConnectionState.done) return const Center(child: AppLoader());
        final d = snap.data!;
        final chans = [for (final c in (d['channels'] as List? ?? const [])) _m(c)];
        return RefreshIndicator(
          onRefresh: () async => _reload(),
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 32),
            children: [
              _cardBox(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(tr('Dana belum cair per {0}', [accDate(widget.at)]), style: _muted),
                    Text(rupiah.format(_i(d['total'])),
                        style: GoogleFonts.plusJakartaSans(fontSize: 22, fontWeight: FontWeight.w800, color: AppColors.primary)),
                    const SizedBox(height: 4),
                    Text(tr('Penjualan QRIS/EDC & GoFood/GrabFood/ShopeeFood menjadi piutang sampai dana masuk ke rekening.'), style: _muted),
                  ],
                ),
              ),
              if (chans.isEmpty)
                EmptyState(icon: Icons.qr_code_2_rounded, title: tr('Tidak ada piutang'))
              else
                for (final c in chans)
                  _cardBox(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text('${c['label']}', style: GoogleFonts.plusJakartaSans(fontSize: 15, fontWeight: FontWeight.w700)),
                                  Text(
                                    tr('Penjualan {0} • cair {1}', [rupiah.format(_i(c['sales'])), rupiah.format(_i(c['settled']))]) +
                                        (c['oldest'] != null ? ' • ${tr('tertua {0}', [accDate('${c['oldest']}')])}' : ''),
                                    style: _muted,
                                  ),
                                ],
                              ),
                            ),
                            Text(rupiah.format(_i(c['outstanding'])), style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.w800)),
                          ],
                        ),
                        const SizedBox(height: 8),
                        _bucketChips(_buckets(c['buckets']), receivable: true),
                        if (canSettle && _i(c['outstanding']) > 0)
                          Padding(
                            padding: const EdgeInsets.only(top: 10),
                            child: Align(
                              alignment: Alignment.centerLeft,
                              child: FilledButton.tonalIcon(
                                onPressed: () => _settle(c),
                                icon: const Icon(Icons.account_balance_outlined, size: 18),
                                label: Text(tr('Catat pencairan')),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
            ],
          ),
        );
      },
    );
  }
}

// ================================================================ rekonsiliasi bank

class AccBankTab extends ConsumerStatefulWidget {
  const AccBankTab({super.key, required this.from, required this.to, this.outletId});
  final String from;
  final String to;
  final String? outletId;
  @override
  ConsumerState<AccBankTab> createState() => _AccBankTabState();
}

class _AccBankTabState extends ConsumerState<AccBankTab> {
  List<AccAccount>? _cash;
  String? _account;
  Future<Map<String, dynamic>>? _future;

  @override
  void initState() {
    super.initState();
    _cashAccounts(ref).then((l) {
      if (!mounted) return;
      setState(() {
        _cash = l;
        _account = l.where((a) => a.code.startsWith('1-13')).firstOrNull?.id ?? l.firstOrNull?.id;
        _future = _load();
      });
    });
  }

  Future<Map<String, dynamic>>? _load() {
    final a = _account;
    if (a == null) return null;
    return ref
        .read(apiClientProvider)
        .get('/accounting/bank/$a', query: {'date_from': widget.from, 'date_to': widget.to})
        .then(_m);
  }

  void _reload() => setState(() {
    _future = _load();
  });

  @override
  void didUpdateWidget(covariant AccBankTab old) {
    super.didUpdateWidget(old);
    if (old.from != widget.from || old.to != widget.to) _reload();
  }

  Future<void> _run(Future<void> Function() job, [String? ok]) async {
    try {
      await job();
      if (ok != null && mounted) _toast(context, ok);
      _reload();
    } catch (e) {
      if (mounted) _toast(context, errorText(e));
    }
  }

  Future<void> _import() async {
    final c = TextEditingController();
    final year = TextEditingController(text: widget.to.substring(0, 4));
    final ok = await showAppDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(tr('Impor mutasi rekening')),
        content: SizedBox(width: 420, child: SingleChildScrollView(
          child: SizedBox(
            width: 480,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  tr('Unduh mutasi rekening (CSV) dari internet banking, buka, lalu salin seluruh isinya ke sini. Perlu kolom tanggal, keterangan, dan jumlah (atau debit & kredit). Mutasi yang sama tidak diimpor dua kali.'),
                  style: _muted,
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: c,
                  minLines: 6,
                  maxLines: 12,
                  style: GoogleFonts.robotoMono(fontSize: 12),
                  decoration: InputDecoration(hintText: tr('Tanggal,Keterangan,Jumlah\n03/11/2026,TRSF QRIS,99300')),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: year,
                  keyboardType: TextInputType.number,
                  inputFormatters: _digits,
                  decoration: InputDecoration(labelText: tr('Tahun (untuk tanggal tanpa tahun, mis. 03/11)')),
                ),
              ],
            ),
          ),
        )),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(tr('Batal'))),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(tr('Impor'))),
        ],
      ),
    );
    final text = c.text, y = int.tryParse(year.text);
    disposeAfterClose([c, year]);
    if (ok != true || text.trim().isEmpty) return;
    try {
      final r = _m(await ref.read(apiClientProvider).post('/accounting/bank/$_account/import', data: {'text': text, 'year': ?y}));
      if (mounted) {
        _toast(context, tr('{0} mutasi diimpor, {1} otomatis cocok', [_i(r['imported']), _i(r['matched'])]) +
            (_i(r['duplicates']) > 0 ? ', ${tr('{0} sudah ada', [_i(r['duplicates'])])}' : ''));
      }
      _reload();
    } catch (e) {
      if (mounted) _toast(context, errorText(e));
    }
  }

  Future<void> _openLine(Map<String, dynamic> line, List<Map<String, dynamic>> book) async {
    final api = ref.read(apiClientProvider);
    if (line['matched_line_id'] != null) {
      final v = await showChoiceSheet<String>(
        context: context,
        title: '${line['description']}',
        subtitle: tr('Cocok dengan: {0}', [line['matched_memo']]),
        choices: [SheetChoice(value: 'unmatch', icon: Icons.link_off_rounded, label: tr('Lepas pasangan'))],
      );
      if (v == 'unmatch') await _run(() => api.post('/accounting/bank/lines/${line['id']}/unmatch'));
      return;
    }
    final amt = _i(line['amount']);
    final same = [for (final b in book) if (_i(b['amount']) == amt) b];
    final v = await showChoiceSheet<String>(
      context: context,
      title: '${line['description']}',
      subtitle: '${accDate('${line['date']}')} • ${rupiah.format(amt)}',
      choices: [
        for (final b in same)
          SheetChoice(
            value: 'm:${b['line_id']}',
            icon: Icons.link_rounded,
            label: tr('Cocokkan: {0}', [b['memo']]),
            subtitle: '${accDate('${b['date']}')} • ${rupiah.format(_i(b['amount']))}',
          ),
        SheetChoice(value: 'journal', icon: Icons.post_add_rounded, label: tr('Buat jurnal'), subtitle: tr('Biaya admin, bunga, transfer masuk, dll.')),
        SheetChoice(value: 'delete', icon: Icons.delete_outline_rounded, label: tr('Hapus baris impor'), destructive: true),
      ],
    );
    if (v == null) return;
    if (v.startsWith('m:')) {
      await _run(() => api.post('/accounting/bank/match', data: {'bank_line_id': line['id'], 'line_id': v.substring(2)}), tr('Dicocokkan'));
    } else if (v == 'delete') {
      await _run(() => api.request('DELETE', '/accounting/bank/lines/${line['id']}'));
    } else if (v == 'journal' && mounted) {
      final accs = [for (final a in await ref.read(accountingApiProvider).accounts()) if (a.active && a.id != _account) a];
      if (!mounted) return;
      String? counter = accs.where((a) => a.code == (amt < 0 ? '6-5000' : '7-1000')).firstOrNull?.id;
      final memo = TextEditingController(text: '${line['description']}');
      final ok = await showAppDialog<bool>(
        context: context,
        builder: (ctx) => StatefulBuilder(
          builder: (ctx, setS) => AlertDialog(
            title: Text(tr('Jurnal dari mutasi bank')),
            content: SizedBox(
              width: 420,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text('${amt < 0 ? 'Keluar' : 'Masuk'} ${rupiah.format(amt.abs())} • ${accDate('${line['date']}')}', style: _muted),
                  const SizedBox(height: 12),
                  AccountPicker(accounts: accs, value: counter, label: tr('Akun lawan'), onChanged: (x) => setS(() => counter = x)),
                  const SizedBox(height: 12),
                  TextField(controller: memo, decoration: InputDecoration(labelText: tr('Keterangan'))),
                ],
              ),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(tr('Batal'))),
              FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(tr('Simpan'))),
            ],
          ),
        ),
      );
      final memoV = memo.text.trim();
      disposeAfterClose([memo]);
      if (ok == true && counter != null) {
        await _run(
          () => api.post('/accounting/bank/lines/${line['id']}/journal',
              data: {'counter_account_id': counter, 'memo': memoV, 'outlet_id': widget.outletId}),
          tr('Jurnal dibuat & dicocokkan'),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final cash = _cash;
    final canEdit = ref.watch(appUserProvider).value?.can('accounting.journal') ?? false;
    if (cash == null) return const Center(child: AppLoader());
    if (cash.isEmpty) {
      return EmptyState(icon: Icons.account_balance_outlined, title: tr('Belum ada akun kas / bank'));
    }
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
          child: Row(
            children: [
              Expanded(
                child: AccountPicker(
                  accounts: cash,
                  value: _account,
                  label: tr('Rekening'),
                  onChanged: (v) {
                    _account = v;
                    _reload();
                  },
                ),
              ),
              if (canEdit) ...[
                const SizedBox(width: 8),
                IconButton.filledTonal(tooltip: tr('Impor mutasi'), onPressed: _import, icon: const Icon(Icons.upload_file_rounded)),
                IconButton(
                  tooltip: tr('Cocokkan otomatis'),
                  onPressed: () => _run(() => ref.read(apiClientProvider).post('/accounting/bank/${_account}/auto-match'), tr('Dicocokkan otomatis')),
                  icon: const Icon(Icons.auto_fix_high_rounded),
                ),
              ],
            ],
          ),
        ),
        Expanded(
          child: FutureBuilder<Map<String, dynamic>>(
            future: _future,
            builder: (context, snap) {
              if (snap.hasError) {
                return EmptyState(icon: Icons.error_outline, title: tr('Gagal memuat'), message: errorText(snap.error!));
              }
              if (snap.connectionState != ConnectionState.done || snap.data == null) {
                return const Center(child: AppLoader());
              }
              final d = snap.data!;
              final stmt = [for (final x in (d['statement'] as List? ?? const [])) _m(x)];
              final book = [for (final x in (d['unmatched_book'] as List? ?? const [])) _m(x)];
              final diff = _i(d['statement_total']) - _i(d['book_total']);
              return RefreshIndicator(
                onRefresh: () async => _reload(),
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 32),
                  children: [
                    _cardBox(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Row(children: [
                            Expanded(child: Text(tr('Mutasi rekening koran'), style: _muted)),
                            Text(rupiah.format(_i(d['statement_total']))),
                          ]),
                          Row(children: [
                            Expanded(child: Text(tr('Mutasi di buku'), style: _muted)),
                            Text(rupiah.format(_i(d['book_total']))),
                          ]),
                          const Divider(),
                          Row(children: [
                            Expanded(
                              child: Text(tr('Selisih'), style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.w700)),
                            ),
                            Text(rupiah.format(diff),
                                style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.w800,
                                    color: diff == 0 ? AppColors.success : AppColors.danger)),
                          ]),
                          const SizedBox(height: 8),
                          Wrap(spacing: 6, children: [
                            StatusPill(tr('{0} cocok', [_i(d['matched'])]), tone: Tone.success),
                            if (_i(d['unmatched_statement']) > 0)
                              StatusPill(tr('{0} mutasi belum cocok', [_i(d['unmatched_statement'])]), tone: Tone.warning),
                            if (book.isNotEmpty) StatusPill(tr('{0} catatan buku belum ada di rekening', [book.length]), tone: Tone.warning),
                          ]),
                        ],
                      ),
                    ),
                    if (stmt.isEmpty)
                      EmptyState(
                        icon: Icons.upload_file_rounded,
                        title: tr('Belum ada mutasi rekening periode ini'),
                        message: tr('Impor mutasi dari internet banking dengan tombol unggah di atas.'),
                      ),
                    for (final s in stmt)
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        dense: true,
                        leading: Icon(
                          s['matched_line_id'] != null ? Icons.check_circle_rounded : Icons.radio_button_unchecked,
                          color: s['matched_line_id'] != null ? AppColors.success : AppColors.warning,
                        ),
                        title: Text('${s['description']}', maxLines: 2, overflow: TextOverflow.ellipsis),
                        subtitle: Text([
                          accDate('${s['date']}'),
                          if ('${s['matched_memo']}'.isNotEmpty) '↔ ${s['matched_memo']}',
                        ].join(' • ')),
                        trailing: Text(rupiah.format(_i(s['amount'])),
                            style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.w700,
                                color: _i(s['amount']) < 0 ? AppColors.danger : AppColors.ink)),
                        onTap: canEdit ? () => _openLine(s, book) : null,
                      ),
                    if (book.isNotEmpty) ...[
                      const SizedBox(height: 12),
                      Text(tr('CATATAN BUKU BELUM ADA DI REKENING'),
                          style: GoogleFonts.plusJakartaSans(fontSize: 12, fontWeight: FontWeight.w800, color: AppColors.muted)),
                      for (final b in book)
                        ListTile(
                          contentPadding: EdgeInsets.zero,
                          dense: true,
                          title: Text('${b['memo']}', maxLines: 2, overflow: TextOverflow.ellipsis),
                          subtitle: Text(accDate('${b['date']}')),
                          trailing: Text(rupiah.format(_i(b['amount']))),
                        ),
                    ],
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
