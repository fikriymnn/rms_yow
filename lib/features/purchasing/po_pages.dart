import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';
import 'package:uuid/uuid.dart';

import '../../core/api/api_exception.dart';
import '../../core/form_dialog.dart';
import '../../core/format.dart';
import '../../core/theme/app_colors.dart';
import '../../core/ui/ui_extra.dart';
import '../../core/ui/ui_kit.dart';
import '../approvals/approval_providers.dart';
import '../auth/auth_providers.dart';
import '../inventory/inventory_models.dart';
import '../inventory/inventory_providers.dart';
import '../shifts/shift_providers.dart';
import 'purchasing_models.dart';
import 'purchasing_providers.dart';
import '../approvals/pending_requests_card.dart';
import 'package:rms_yow/core/ui/motion.dart';
import 'package:rms_yow/shell/app_bar.dart';
import 'package:rms_yow/core/l10n/l10n.dart';

String poStatusText(PurchaseOrder po, Map<String, double>? received) =>
    (po.status == PoStatus.ordered && received != null && received.isNotEmpty)
    ? tr('Diterima sebagian')
    : po.status.label;

Tone poTone(PurchaseOrder po, Map<String, double>? received) =>
    switch (po.status) {
      PoStatus.draft => Tone.neutral,
      PoStatus.pending => Tone.warning,
      PoStatus.ordered =>
        (received != null && received.isNotEmpty) ? Tone.warning : Tone.info,
      PoStatus.closed => Tone.success,
      PoStatus.cancelled => Tone.neutral,
      PoStatus.rejected => Tone.danger,
    };

/// Rata-rata persentase penerimaan per baris (0..1).
double poReceivedFraction(PurchaseOrder po, Map<String, double> rec) {
  if (po.lines.isEmpty) return 0;
  var sum = 0.0;
  for (final l in po.lines) {
    if (l.qty > 0) sum += math.min(1.0, (rec[l.ingredientId] ?? 0) / l.qty);
  }
  return sum / po.lines.length;
}

// ===================================================================== daftar PO

class PoTab extends ConsumerStatefulWidget {
  const PoTab({super.key});
  @override
  ConsumerState<PoTab> createState() => _PoTabState();
}

class _PoTabState extends ConsumerState<PoTab> {
  PoStatus? _filter;
  String? _selected;
  static DateFormat get _fmt => DateFormat('d MMM yyyy');

  void _open(PurchaseOrder po, bool wide) {
    if (wide) {
      setState(() => _selected = po.id);
      return;
    }
    Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => PoDetailPage(poId: po.id)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final all = ref.watch(purchaseOrdersProvider).value ?? <PurchaseOrder>[];
    final received = ref.watch(receivedByPoProvider);
    final pos = _filter == null
        ? all
        : all.where((p) => p.status == _filter).toList();

    return LayoutBuilder(
      builder: (context, c) {
        final wide = c.maxWidth >= 900;
        final master = Scaffold(
          backgroundColor: Colors.transparent,
          floatingActionButton: FloatingActionButton.extended(
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => const PoEditorPage()),
            ),
            icon: const Icon(Icons.add),
            label: Text(tr('Buat PO')),
          ),
          body: Column(
            children: [
              SizedBox(
                height: 56,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 10,
                  ),
                  children: [
                    for (final s in <PoStatus?>[null, ...PoStatus.values])
                      Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: ChoiceChip(
                          label: Text(s?.label ?? tr('Semua')),
                          selected: _filter == s,
                          onSelected: (_) => setState(() => _filter = s),
                        ),
                      ),
                  ],
                ),
              ),
              const Padding(
                padding: EdgeInsets.fromLTRB(12, 0, 12, 4),
                child: PendingRequestsCard(type: 'purchase_order', maxItems: 3),
              ),
              Expanded(
                child: pos.isEmpty
                    ? EmptyState(
                        icon: Icons.shopping_cart_outlined,
                        title: all.isEmpty
                            ? tr('Belum ada PO')
                            : tr('Tidak ada PO pada filter ini'),
                      )
                    : ListView.separated(
                        padding: const EdgeInsets.fromLTRB(12, 0, 12, 88),
                        itemCount: pos.length,
                        separatorBuilder: (_, __) => const SizedBox(height: 8),
                        itemBuilder: (_, i) {
                          final po = pos[i];
                          final rec = received[po.id];
                          final selected = wide && po.id == _selected;
                          return Material(
                            color: selected
                                ? AppColors.primarySoft
                                : AppColors.surface,
                            borderRadius: BorderRadius.circular(14),
                            clipBehavior: Clip.antiAlias,
                            child: InkWell(
                              onTap: () => _open(po, wide),
                              child: Container(
                                padding: const EdgeInsets.all(12),
                                decoration: BoxDecoration(
                                  borderRadius: BorderRadius.circular(14),
                                  border: Border.all(
                                    color: selected
                                        ? AppColors.primary
                                        : AppColors.border,
                                  ),
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      children: [
                                        Expanded(
                                          child: Text(
                                            po.number,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: GoogleFonts.plusJakartaSans(
                                              fontSize: 14.5,
                                              fontWeight: FontWeight.w700,
                                            ),
                                          ),
                                        ),
                                        StatusPill(
                                          poStatusText(po, rec),
                                          tone: poTone(po, rec),
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      po.supplierName,
                                      style: GoogleFonts.plusJakartaSans(
                                        fontSize: 13.5,
                                        fontWeight: FontWeight.w500,
                                      ),
                                    ),
                                    const SizedBox(height: 6),
                                    Row(
                                      children: [
                                        Expanded(
                                          child: Text(
                                            tr('{0} • {1} item', [_fmt.format(DateTime.fromMillisecondsSinceEpoch(po.createdAt)), po.lines.length]),
                                            style: GoogleFonts.plusJakartaSans(
                                              fontSize: 12,
                                              color: AppColors.muted,
                                            ),
                                          ),
                                        ),
                                        Text(
                                          rupiah.format(po.total),
                                          style: GoogleFonts.plusJakartaSans(
                                            fontSize: 14,
                                            fontWeight: FontWeight.w800,
                                            color: AppColors.primary,
                                          ),
                                        ),
                                      ],
                                    ),
                                    if (po.status == PoStatus.ordered &&
                                        rec != null &&
                                        rec.isNotEmpty) ...[
                                      const SizedBox(height: 8),
                                      ClipRRect(
                                        borderRadius: BorderRadius.circular(4),
                                        child: LinearProgressIndicator(
                                          value: poReceivedFraction(po, rec),
                                          minHeight: 5,
                                          color: AppColors.warning,
                                          backgroundColor: const Color(
                                            0xFFF7EBD6,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                            ),
                          );
                        },
                      ),
              ),
            ],
          ),
        );
        if (!wide) return master;
        return Row(
          children: [
            SizedBox(width: 420, child: master),
            const VerticalDivider(width: 1),
            Expanded(
              child: _selected == null
                  ? EmptyState(
                      icon: Icons.touch_app_outlined,
                      title: tr('Pilih PO'),
                      message: tr('Rinciannya tampil di sini'),
                    )
                  : PoDetailView(key: ValueKey(_selected), poId: _selected!),
            ),
          ],
        );
      },
    );
  }
}

// ===================================================================== editor PO

class PoEditorPage extends ConsumerStatefulWidget {
  const PoEditorPage({super.key, this.po});
  final PurchaseOrder? po;
  @override
  ConsumerState<PoEditorPage> createState() => _PoEditorPageState();
}

class _PoEditorPageState extends ConsumerState<PoEditorPage> {
  late final String _id = widget.po?.id ?? const Uuid().v4();
  late final String _number = widget.po?.number ?? newNumber('PO');
  late String? _supplierId = widget.po?.supplierId;
  late final List<PoLine> _lines = [...?widget.po?.lines];
  late final TextEditingController _note = TextEditingController(
    text: widget.po?.note,
  );

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  void _toast(String m) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));
  }

  Future<void> _addLine() async {
    final ings = (ref.read(ingredientsProvider).value ?? <Ingredient>[])
        .where((i) => !_lines.any((l) => l.ingredientId == i.id))
        .toList();
    if (ings.isEmpty) {
      _toast(tr('Tidak ada bahan lain. Tambahkan di Stok → Bahan.'));
      return;
    }
    final ing = await showAppDialog<Ingredient>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: Text(tr('Pilih bahan')),
        children: [
          for (final i in ings)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(ctx, i),
              child: Text(i.name),
            ),
        ],
      ),
    );
    if (ing == null || !mounted) return;
    final unit = ing.buyUnit.isEmpty ? ing.unit : ing.buyUnit;
    final factor = ing.buyUnit.isEmpty ? 1.0 : ing.buyFactor;
    final avg = ref.read(avgCostProvider)[ing.id];
    final r = await formDialog(
      context,
      ing.name,
      [tr('Jumlah'), tr('Harga per {0}', [unit])],
      initial: ['', avg == null ? '' : rupiahInput((avg * factor).round())],
      numeric: {0},
      money: {1},
      suffixes: {0: unit},
      helpers: {if (avg != null) 1: tr('Terisi dari harga beli rata-rata, ubah bila berbeda')},
    );
    if (r == null) return;
    final q = parseNum(r[0]), p = r[1].isEmpty ? null : parseRupiah(r[1]);
    if (q == null || q <= 0 || p == null || p < 0) {
      _toast(tr('Jumlah dan harga harus diisi'));
      return;
    }
    setState(
      () => _lines.add(
        PoLine(
          ingredientId: ing.id,
          name: ing.name,
          unitLabel: unit,
          factor: factor,
          qty: q,
          unitPrice: p.round(),
        ),
      ),
    );
  }

  Future<void> _editLine(int i) async {
    final l = _lines[i];
    final r = await formDialog(
      context,
      l.name,
      [tr('Jumlah'), tr('Harga per {0}', [l.unitLabel])],
      initial: [qtyPlain(l.qty), rupiahInput(l.unitPrice)],
      numeric: {0},
      money: {1},
      suffixes: {0: l.unitLabel},
    );
    if (r == null) return;
    final q = parseNum(r[0]), p = r[1].isEmpty ? null : parseRupiah(r[1]);
    if (q == null || q <= 0 || p == null || p < 0) return;
    setState(() => _lines[i] = l.copyWith(qty: q, unitPrice: p.round()));
  }

  Future<bool> _save({required bool order, bool pop = true}) async {
    final me = ref.read(appUserProvider).value;
    if (me == null) return false;
    final suppliers = ref.read(suppliersProvider).value ?? <Supplier>[];
    final sup = suppliers.where((s) => s.id == _supplierId).firstOrNull;
    if (sup == null || _lines.isEmpty) {
      _toast(tr('Pilih supplier dan tambahkan minimal satu bahan'));
      return false;
    }
    await ref
        .read(poRepositoryProvider)
        .save(
          PurchaseOrder(
            id: _id,
            number: _number,
            supplierId: sup.id,
            supplierName: sup.name,
            createdAt:
                widget.po?.createdAt ?? DateTime.now().millisecondsSinceEpoch,
            status: order ? PoStatus.ordered : PoStatus.draft,
            lines: _lines,
            note: _note.text.trim(),
            createdBy: (widget.po?.createdBy.isNotEmpty ?? false)
                ? widget.po!.createdBy
                : me.uid,
            createdByName: (widget.po?.createdBy.isNotEmpty ?? false)
                ? widget.po!.createdByName
                : me.name,
          ),
        );
    if (pop && mounted) Navigator.pop(context);
    return true;
  }

  Future<void> _submit() async {
    if (!await _save(order: false, pop: false)) return;
    if (!mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    try {
      await submitPurchaseOrder(ref, _id);
      messenger.showSnackBar(
        SnackBar(content: Text(tr('PO diajukan untuk persetujuan'))),
      );
      if (mounted) Navigator.pop(context);
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(errorText(e))));
    }
  }

  String? _chainNote(AppUser? u, Map<String, String>? labels) {
    if (u == null || u.can('purchase_orders.direct_order')) return null;
    final l1 = labels?['l1'] ?? tr('penyetuju tingkat 1');
    final last = labels?['final'] ?? 'owner';
    return u.can('approvals.approve_l1')
        ? tr('Pengajuan diteruskan langsung ke {0}.', [last])
        : tr('Pengajuan diteruskan ke {0}, lalu ke {1}.', [l1, last]);
  }

  Widget _lineTile(int i) {
    final l = _lines[i];
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      decoration: BoxDecoration(
        color: AppColors.bg,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.border),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () => _editLine(i),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 4, 8),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      l.name,
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    Text(
                      '${qtyText(l.qty)} ${l.unitLabel} × ${rupiah.format(l.unitPrice)}',
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 12.5,
                        color: AppColors.muted,
                      ),
                    ),
                  ],
                ),
              ),
              Text(
                rupiah.format(l.total),
                style: GoogleFonts.plusJakartaSans(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                ),
              ),
              IconButton(
                tooltip: tr('Hapus'),
                icon: const Icon(Icons.close, size: 20),
                onPressed: () => setState(() => _lines.removeAt(i)),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _summary({
    required bool isOwner,
    required int total,
    required bool card,
  }) {
    final chain = _chainNote(
      ref.watch(appUserProvider).value,
      ref.watch(approverLabelsProvider).value,
    );
    final content = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Text(
              tr('Total PO'),
              style: GoogleFonts.plusJakartaSans(
                fontSize: 14,
                fontWeight: FontWeight.w600,
                color: AppColors.muted,
              ),
            ),
            const Spacer(),
            Text(
              rupiah.format(total),
              style: GoogleFonts.plusJakartaSans(
                fontSize: 22,
                fontWeight: FontWeight.w800,
                color: AppColors.primary,
              ),
            ),
          ],
        ),
        if (chain != null) ...[
          const SizedBox(height: 8),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(Icons.info_outline, size: 15, color: AppColors.muted),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  chain,
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 12,
                    color: AppColors.muted,
                  ),
                ),
              ),
            ],
          ),
        ],
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: OutlinedButton(
                onPressed: () => _save(order: false),
                child: Text(tr('Simpan draft')),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: FilledButton(
                onPressed: () => isOwner ? _save(order: true) : _submit(),
                child: Text(isOwner ? tr('Pesan') : tr('Ajukan')),
              ),
            ),
          ],
        ),
      ],
    );
    if (card) {
      return Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: AppColors.surface,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: AppColors.border),
        ),
        child: content,
      );
    }
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
      decoration: BoxDecoration(
        color: AppColors.surface,
        border: Border(top: BorderSide(color: AppColors.border)),
      ),
      child: SafeArea(top: false, child: content),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isOwner =
        ref.watch(appUserProvider).value?.can('purchase_orders.direct_order') ??
        false;
    final suppliers = ref.watch(suppliersProvider).value ?? <Supplier>[];
    final total = _lines.fold<int>(0, (s, l) => s + l.total);
    final wide = MediaQuery.sizeOf(context).width >= 900;

    final supplierCard = SectionCard(
      title: tr('Supplier'),
      child: suppliers.isEmpty
          ? Text(
              tr('Tambahkan supplier dulu di tab Supplier.'),
              style: GoogleFonts.plusJakartaSans(fontSize: 13.5, color: AppColors.muted),
            )
          : DropdownButtonFormField<String>(
              initialValue: _supplierId,
              isExpanded: true,
              decoration: InputDecoration(hintText: tr('Pilih supplier')),
              items: [
                for (final s in suppliers)
                  DropdownMenuItem(value: s.id, child: Text(s.name)),
              ],
              onChanged: (v) => setState(() => _supplierId = v),
            ),
    );

    final itemsCard = SectionCard(
      title: tr('Item ({0})', [_lines.length]),
      trailing: TextButton.icon(
        onPressed: _addLine,
        icon: const Icon(Icons.add, size: 18),
        label: Text(tr('Tambah bahan')),
      ),
      child: _lines.isEmpty
          ? EmptyState(
              icon: Icons.inventory_2_outlined,
              title: tr('Belum ada item'),
              message: tr('Ketuk "Tambah bahan"'),
            )
          : Column(
              children: [for (var i = 0; i < _lines.length; i++) _lineTile(i)],
            ),
    );

    final noteCard = SectionCard(
      title: tr('Catatan'),
      child: TextField(
        controller: _note,
        maxLines: 2,
        decoration: InputDecoration(hintText: tr('Opsional')),
      ),
    );

    final form = ListView(
      padding: EdgeInsets.fromLTRB(16, 16, 16, wide ? 16 : 24),
      children: [
        supplierCard,
        const SizedBox(height: 12),
        itemsCard,
        const SizedBox(height: 12),
        noteCard,
      ],
    );

    return Scaffold(
      appBar: RmsAppBar(title: Text(widget.po == null ? tr('PO baru') : _number)),
      body: wide
          ? Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: form),
                SizedBox(
                  width: 380,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(0, 16, 16, 16),
                    child: _summary(isOwner: isOwner, total: total, card: true),
                  ),
                ),
              ],
            )
          : form,
      bottomNavigationBar: wide
          ? null
          : _summary(isOwner: isOwner, total: total, card: false),
    );
  }
}

// ===================================================================== detail PO

/// Halaman penuh (HP). Di layar lebar, PoDetailView dipakai langsung di panel kanan.
class PoDetailPage extends StatelessWidget {
  const PoDetailPage({super.key, required this.poId});
  final String poId;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: RmsAppBar(title: Text(tr('Detail PO'))),
    body: PoDetailView(poId: poId),
  );
}

class _PoSteps extends StatelessWidget {
  const _PoSteps(this.po);
  final PurchaseOrder po;

  @override
  Widget build(BuildContext context) {
    if (po.status == PoStatus.rejected || po.status == PoStatus.cancelled) {
      return const SizedBox.shrink();
    }
    final labels = [tr('Draft'), tr('Diajukan'), tr('Dipesan'), tr('Selesai')];
    final current = switch (po.status) {
      PoStatus.draft => 0,
      PoStatus.pending => 1,
      PoStatus.ordered => 2,
      _ => 3,
    };
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (var i = 0; i < labels.length; i++) ...[
          if (i > 0)
            Expanded(
              child: Padding(
                padding: const EdgeInsets.only(top: 11),
                child: Container(
                  height: 2,
                  color: i <= current ? AppColors.primary : AppColors.border,
                ),
              ),
            ),
          Column(
            children: [
              Container(
                width: 24,
                height: 24,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: i <= current ? AppColors.primary : AppColors.surface,
                  border: Border.all(
                    color: i <= current ? AppColors.primary : AppColors.border,
                    width: 2,
                  ),
                ),
                child: i < current
                    ? const Icon(Icons.check, size: 14, color: Colors.white)
                    : i == current
                    ? Center(
                        child: Container(
                          width: 8,
                          height: 8,
                          decoration: const BoxDecoration(
                            color: Colors.white,
                            shape: BoxShape.circle,
                          ),
                        ),
                      )
                    : null,
              ),
              const SizedBox(height: 4),
              Text(
                labels[i],
                style: GoogleFonts.plusJakartaSans(
                  fontSize: 11,
                  fontWeight: i == current ? FontWeight.w700 : FontWeight.w500,
                  color: i <= current ? AppColors.ink : AppColors.muted,
                ),
              ),
            ],
          ),
        ],
      ],
    );
  }
}

class PoDetailView extends ConsumerWidget {
  const PoDetailView({super.key, required this.poId});
  final String poId;

  Future<bool> _confirm(BuildContext c, String title) async =>
      await showAppDialog<bool>(
        context: c,
        builder: (ctx) => AlertDialog(
          title: Text(title),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text(tr('Batal')),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(tr('Ya')),
            ),
          ],
        ),
      ) ??
      false;

  Future<void> _submit(
    BuildContext context,
    WidgetRef ref,
    PurchaseOrder po,
  ) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      await submitPurchaseOrder(ref, po.id);
      messenger.showSnackBar(
        SnackBar(content: Text(tr('PO diajukan untuk persetujuan'))),
      );
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(errorText(e))));
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final user = ref.watch(appUserProvider).value;
    final isOwner = user?.can('purchase_orders.direct_order') ?? false;
    final canReceive = user?.can('goods_receipts.create') ?? false;
    final po = (ref.watch(purchaseOrdersProvider).value ?? <PurchaseOrder>[])
        .where((p) => p.id == poId)
        .firstOrNull;
    if (po == null) return const Center(child: AppLoader());

    final fmt = DateFormat('d MMM yyyy HH:mm');
    final received =
        ref.watch(receivedByPoProvider)[po.id] ?? <String, double>{};
    final receipts = (ref.watch(receiptsProvider).value ?? <GoodsReceipt>[])
        .where((r) => r.poId == po.id)
        .toList();
    final repo = ref.read(poRepositoryProvider);
    final showProgress =
        po.status == PoStatus.ordered || po.status == PoStatus.closed;

    final canCancel =
        (po.status == PoStatus.draft || po.status == PoStatus.ordered) &&
        receipts.isEmpty;
    final actions = <Widget>[
      if (canCancel)
        TextButton(
          style: TextButton.styleFrom(foregroundColor: AppColors.danger),
          onPressed: () async {
            if (await _confirm(context, tr('Batalkan PO ini?'))) {
              await repo.save(po.copyWith(status: PoStatus.cancelled));
            }
          },
          child: Text(tr('Batalkan')),
        ),
      if (po.status == PoStatus.draft) ...[
        OutlinedButton(
          onPressed: () => Navigator.push(
            context,
            MaterialPageRoute(builder: (_) => PoEditorPage(po: po)),
          ),
          child: Text(tr('Edit')),
        ),
        if (isOwner)
          FilledButton(
            onPressed: () => repo.save(po.copyWith(status: PoStatus.ordered)),
            child: Text(tr('Pesan')),
          )
        else
          FilledButton(
            onPressed: () => _submit(context, ref, po),
            child: Text(tr('Ajukan')),
          ),
      ],
      if (po.status == PoStatus.ordered) ...[
        OutlinedButton(
          onPressed: () async {
            if (await _confirm(context, tr('Tutup PO ini (sisa tidak dikirim)?'))) {
              await repo.save(po.copyWith(status: PoStatus.closed));
            }
          },
          child: Text(tr('Tutup PO')),
        ),
        if (canReceive)
          FilledButton(
            onPressed: () => showReceiveDialog(context, ref, po, received),
            child: Text(tr('Terima barang')),
          ),
      ],
    ];

    Widget banner(IconData icon, String text, Color bg, Color fg) => Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 18, color: fg),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              text,
              style: GoogleFonts.plusJakartaSans(fontSize: 13, color: fg),
            ),
          ),
        ],
      ),
    );

    return Column(
      children: [
        Expanded(
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              if (po.status == PoStatus.pending)
                banner(
                  Icons.hourglass_top,
                  tr('Menunggu persetujuan. Pantau di tab Persetujuan.'),
                  const Color(0xFFF7EBD6),
                  const Color(0xFF8A5A12),
                ),
              if (po.status == PoStatus.rejected)
                banner(
                  Icons.cancel_outlined,
                  tr('Ditolak. Alasannya ada di Persetujuan → Pengajuan saya. Buat PO baru bila perlu.'),
                  AppColors.roseSoft,
                  AppColors.primary,
                ),
              if (po.status == PoStatus.cancelled)
                banner(
                  Icons.block,
                  tr('PO ini dibatalkan.'),
                  AppColors.divider,
                  AppColors.muted,
                ),
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: AppColors.surface,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: AppColors.border),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                po.number,
                                style: GoogleFonts.plusJakartaSans(
                                  fontSize: 18,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                              Text(
                                po.supplierName,
                                style: GoogleFonts.plusJakartaSans(
                                  fontSize: 13.5,
                                  color: AppColors.muted,
                                ),
                              ),
                            ],
                          ),
                        ),
                        StatusPill(
                          poStatusText(po, received),
                          tone: poTone(po, received),
                        ),
                      ],
                    ),
                    if (po.status != PoStatus.rejected &&
                        po.status != PoStatus.cancelled) ...[
                      const SizedBox(height: 16),
                      _PoSteps(po),
                    ],
                    const SizedBox(height: 12),
                    const Divider(height: 1),
                    const SizedBox(height: 8),
                    KvRow(
                      tr('Tanggal'),
                      fmt.format(
                        DateTime.fromMillisecondsSinceEpoch(po.createdAt),
                      ),
                    ),
                    if (po.createdByName.isNotEmpty)
                      KvRow(tr('Dibuat oleh'), po.createdByName),
                    KvRow(
                      tr('Total PO'),
                      rupiah.format(po.total),
                      bold: true,
                      color: AppColors.primary,
                    ),
                    if (po.note.isNotEmpty) KvRow(tr('Catatan'), po.note),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              SectionCard(
                title: tr('Item ({0})', [po.lines.length]),
                child: Column(
                  children: [
                    for (final l in po.lines)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 7),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        l.name,
                                        style: GoogleFonts.plusJakartaSans(
                                          fontSize: 14,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                      Text(
                                        '${qtyText(l.qty)} ${l.unitLabel} × ${rupiah.format(l.unitPrice)}',
                                        style: GoogleFonts.plusJakartaSans(
                                          fontSize: 12.5,
                                          color: AppColors.muted,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                Column(
                                  crossAxisAlignment: CrossAxisAlignment.end,
                                  children: [
                                    Text(
                                      rupiah.format(l.total),
                                      style: GoogleFonts.plusJakartaSans(
                                        fontSize: 14,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                    if (showProgress)
                                      Text(
                                        tr('Diterima {0}/{1}', [qtyText(received[l.ingredientId] ?? 0), qtyText(l.qty)]),
                                        style: GoogleFonts.plusJakartaSans(
                                          fontSize: 12,
                                          color: AppColors.muted,
                                        ),
                                      ),
                                  ],
                                ),
                              ],
                            ),
                            if (showProgress && l.qty > 0) ...[
                              const SizedBox(height: 6),
                              ClipRRect(
                                borderRadius: BorderRadius.circular(4),
                                child: LinearProgressIndicator(
                                  value: math.min(
                                    1.0,
                                    (received[l.ingredientId] ?? 0) / l.qty,
                                  ),
                                  minHeight: 5,
                                  color: AppColors.success,
                                  backgroundColor: AppColors.sageSoft,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                  ],
                ),
              ),
              if (receipts.isNotEmpty) ...[
                const SizedBox(height: 12),
                SectionCard(
                  title: tr('Penerimaan ({0})', [receipts.length]),
                  child: Column(
                    children: [
                      for (final r in receipts)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 7),
                          child: Row(
                            children: [
                              Container(
                                padding: const EdgeInsets.all(8),
                                decoration: BoxDecoration(
                                  color: AppColors.sageSoft,
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                child: Icon(
                                  Icons.inventory_2_outlined,
                                  size: 18,
                                  color: AppColors.sageInk,
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      r.number,
                                      style: GoogleFonts.plusJakartaSans(
                                        fontSize: 14,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                    Text(
                                      '${fmt.format(DateTime.fromMillisecondsSinceEpoch(r.at))}'
                                      '${r.invoiceNo.isEmpty ? '' : ' • Faktur ${r.invoiceNo}'}',
                                      style: GoogleFonts.plusJakartaSans(
                                        fontSize: 12,
                                        color: AppColors.muted,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              Text(
                                rupiah.format(r.total),
                                style: GoogleFonts.plusJakartaSans(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ],
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
        if (actions.isNotEmpty)
          Container(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
            decoration: BoxDecoration(
              color: AppColors.surface,
              border: Border(top: BorderSide(color: AppColors.border)),
            ),
            child: SafeArea(
              top: false,
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                alignment: WrapAlignment.end,
                children: actions,
              ),
            ),
          ),
      ],
    );
  }
}

// ===================================================================== terima barang

Future<void> showReceiveDialog(
  BuildContext context,
  WidgetRef ref,
  PurchaseOrder po,
  Map<String, double> before,
) async {
  final user = ref.read(appUserProvider).value;
  final shift = await resolveCurrentShift(ref);
  final canDrawer = shift != null && (user?.canPay ?? false);
  final qty = [
    for (final l in po.lines)
      TextEditingController(
        text: qtyPlain(math.max(0, l.qty - (before[l.ingredientId] ?? 0))),
      ),
  ];
  final price = [
    for (final l in po.lines) TextEditingController(text: rupiahInput(l.unitPrice)),
  ];
  final invoice = TextEditingController();
  final paid = TextEditingController();
  var fromDrawer = false;
  final canPay = user?.can('supplier_payments.create') ?? false;

  int lineTotal(int i) =>
      ((parseNum(qty[i].text) ?? 0) * parseRupiah(price[i].text))
          .round();

  final ok = await showAppDialog<bool>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setS) {
        final total = [
          for (var i = 0; i < po.lines.length; i++) lineTotal(i),
        ].fold<int>(0, (a, b) => a + b);
        final paidNow = parseRupiah(paid.text);
        final drawerOn = fromDrawer && paidNow > 0;
        final valid =
            total > 0 &&
            paidNow >= 0 &&
            paidNow <= total &&
            (!drawerOn || canDrawer);

        return AlertDialog(
          title: Text(tr('Terima barang')),
          content: SizedBox(
            width: 460,
            child: ListView(
              shrinkWrap: true,
              children: [
                for (var i = 0; i < po.lines.length; i++)
                  Container(
                    margin: const EdgeInsets.only(bottom: 10),
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: AppColors.bg,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: AppColors.border),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                '${po.lines[i].name} (${po.lines[i].unitLabel})',
                                style: GoogleFonts.plusJakartaSans(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                            Text(
                              tr('Dipesan {0} • sudah {1}', [qtyText(po.lines[i].qty), qtyText(before[po.lines[i].ingredientId] ?? 0)]),
                              style: GoogleFonts.plusJakartaSans(
                                fontSize: 11.5,
                                color: AppColors.muted,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Row(
                          children: [
                            Expanded(
                              child: TextField(
                                controller: qty[i],
                                keyboardType:
                                    const TextInputType.numberWithOptions(
                                      decimal: true,
                                    ),
                                decoration: InputDecoration(
                                  labelText: tr('Diterima'),
                                  isDense: true,
                                ),
                                onChanged: (_) => setS(() {}),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: TextField(
                                controller: price[i],
                                keyboardType: TextInputType.number,
                                inputFormatters: const [ThousandsInputFormatter()],
                                decoration: InputDecoration(
                                  labelText: tr('Harga/satuan'),
                                  prefixText: tr('Rp '),
                                  isDense: true,
                                ),
                                onChanged: (_) => setS(() {}),
                              ),
                            ),
                          ],
                        ),
                        Align(
                          alignment: Alignment.centerRight,
                          child: Padding(
                            padding: const EdgeInsets.only(top: 6),
                            child: Text(
                              rupiah.format(lineTotal(i)),
                              style: GoogleFonts.plusJakartaSans(
                                fontSize: 13,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                TextField(
                  controller: invoice,
                  decoration: InputDecoration(
                    labelText: tr('No. faktur / nota (opsional)'),
                  ),
                ),
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.symmetric(
                    vertical: 12,
                    horizontal: 14,
                  ),
                  decoration: BoxDecoration(
                    color: AppColors.primarySoft,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Row(
                    children: [
                      Text(
                        tr('Total diterima'),
                        style: GoogleFonts.plusJakartaSans(
                          fontSize: 13.5,
                          color: AppColors.muted,
                        ),
                      ),
                      const Spacer(),
                      Text(
                        rupiah.format(total),
                        style: GoogleFonts.plusJakartaSans(
                          fontSize: 20,
                          fontWeight: FontWeight.w800,
                          color: AppColors.primary,
                        ),
                      ),
                    ],
                  ),
                ),
                if (canPay) ...[
                  const SizedBox(height: 12),
                  TextField(
                    controller: paid,
                    keyboardType: TextInputType.number,
                    inputFormatters: const [ThousandsInputFormatter()],
                    decoration: InputDecoration(
                      labelText: tr('Dibayar sekarang (Rp)'),
                      prefixText: tr('Rp '),
                    ),
                    onChanged: (_) => setS(() {}),
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(tr('Dibayar dari kas laci')),
                    subtitle: Text(
                      canDrawer
                          ? tr('Mengurangi kas shift berjalan')
                          : tr('Butuh shift aktif milik Anda'),
                    ),
                    value: fromDrawer,
                    onChanged: (canDrawer && paidNow > 0)
                        ? (v) => setS(() => fromDrawer = v)
                        : null,
                  ),
                  if (paidNow > total)
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: AppColors.roseSoft,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text(
                        tr('Pembayaran melebihi total'),
                        style: GoogleFonts.plusJakartaSans(
                          fontSize: 13,
                          color: AppColors.primary,
                        ),
                      ),
                    )
                  else if (total > paidNow)
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: const Color(0xFFF7EBD6),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text(
                        tr('Sisa menjadi hutang: {0}', [rupiah.format(total - paidNow)]),
                        style: GoogleFonts.plusJakartaSans(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: const Color(0xFF8A5A12),
                        ),
                      ),
                    ),
                ],
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text(tr('Batal')),
            ),
            FilledButton(
              onPressed: valid ? () => Navigator.pop(ctx, true) : null,
              child: Text(tr('Terima')),
            ),
          ],
        );
      },
    ),
  );
  if (ok != true) return;

  final received = <PoLine>[];
  for (var i = 0; i < po.lines.length; i++) {
    final q = parseNum(qty[i].text) ?? 0;
    if (q <= 0) continue;
    received.add(
      po.lines[i].copyWith(
        qty: q,
        unitPrice: price[i].text.trim().isEmpty ? po.lines[i].unitPrice : parseRupiah(price[i].text),
      ),
    );
  }
  if (received.isEmpty) return;
  final paidNow = parseRupiah(paid.text);
  await receiveGoods(
    ref,
    po: po,
    received: received,
    receivedBefore: before,
    invoiceNo: invoice.text.trim(),
    paidNow: paidNow,
    fromDrawer: fromDrawer && paidNow > 0,
  );
  if (context.mounted) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(tr('Barang diterima, stok diperbarui'))),
    );
  }
}
