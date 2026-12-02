import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:rms_yow/core/sync/sync_controller.dart';
import 'package:rms_yow/features/auth/auth_providers.dart';

import '../../core/form_dialog.dart';
import '../../core/format.dart';
import '../../core/theme/app_colors.dart';
import '../../core/ui/ui_kit.dart';
import 'inventory_models.dart';
import 'inventory_providers.dart';
import 'direct_purchase_page.dart';
import 'stock_history_page.dart';
import 'package:rms_yow/core/l10n/l10n.dart';

enum _StockFilter { all, low }

class StockTab extends ConsumerStatefulWidget {
  const StockTab({super.key});
  @override
  ConsumerState<StockTab> createState() => _StockTabState();
}

class _StockTabState extends ConsumerState<StockTab> {
  _StockFilter _filter = _StockFilter.all;
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final ings = ref.watch(ingredientsProvider).value ?? <Ingredient>[];
    final levels = ref.watch(stockLevelsProvider);
    final canOps =
        ref.watch(appUserProvider).value?.can('stock.create') ?? false;
    bool low(Ingredient i) =>
        i.minStock > 0 && (levels[i.id] ?? 0) <= i.minStock;

    if (ings.isEmpty) {
      return EmptyState(
        icon: Icons.inventory_2_outlined,
        title: tr('Belum ada bahan'),
        message: tr('Tambahkan di tab Bahan.'),
      );
    }

    final lowCount = ings.where(low).length;
    final emptyCount = ings.where((i) => (levels[i.id] ?? 0) <= 0).length;
    final shown =
        ings
            .where(
              (i) =>
                  (_filter == _StockFilter.all || low(i)) &&
                  (_query.isEmpty || i.name.toLowerCase().contains(_query)),
            )
            .toList()
          ..sort((a, b) {
            final la = low(a) ? 0 : 1, lb = low(b) ? 0 : 1;
            return la != lb
                ? la.compareTo(lb)
                : a.name.toLowerCase().compareTo(b.name.toLowerCase());
          });

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        AdaptiveGrid(
          minTileWidth: 150,
          maxColumns: 3,
          children: [
            StatTile(
              icon: Icons.inventory_2_outlined,
              label: tr('Total bahan'),
              value: '${ings.length}',
            ),
            StatTile(
              icon: Icons.warning_amber_rounded,
              label: tr('Stok menipis'),
              value: '$lowCount',
              tone: lowCount > 0 ? Tone.warning : Tone.success,
            ),
            StatTile(
              icon: Icons.remove_shopping_cart_outlined,
              label: tr('Habis'),
              value: '$emptyCount',
              tone: emptyCount > 0 ? Tone.danger : Tone.success,
            ),
          ],
        ),
        const SizedBox(height: 12),
        TextField(
          onChanged: (v) => setState(() => _query = v.trim().toLowerCase()),
          decoration: InputDecoration(
            hintText: tr('Cari bahan'),
            isDense: true,
            prefixIcon: Icon(Icons.search),
          ),
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          children: [
            ChoiceChip(
              label: Text(tr('Semua')),
              selected: _filter == _StockFilter.all,
              onSelected: (_) => setState(() => _filter = _StockFilter.all),
            ),
            ChoiceChip(
              label: Text(tr('Perlu dibeli {0}', [lowCount])),
              selected: _filter == _StockFilter.low,
              onSelected: (_) => setState(() => _filter = _StockFilter.low),
            ),
          ],
        ),
        const SizedBox(height: 12),
        if (shown.isEmpty)
          EmptyState(
            icon: Icons.search_off,
            title: tr('Bahan tidak ditemukan'),
          )
        else
          AdaptiveGrid(
            minTileWidth: 340,
            maxColumns: 3,
            children: [
              for (final i in shown)
                _IngredientStockCard(
                  ingredient: i,
                  level: levels[i.id] ?? 0,
                  isLow: low(i),
                  onTap: canOps
                      ? () => _menu(context, ref, i)
                      : () => _history(context, ref, i),
                ),
            ],
          ),
      ],
    );
  }
}

class _IngredientStockCard extends StatelessWidget {
  const _IngredientStockCard({
    required this.ingredient,
    required this.level,
    required this.isLow,
    required this.onTap,
  });
  final Ingredient ingredient;
  final double level;
  final bool isLow;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final i = ingredient;
    final empty = level <= 0;
    final ratio = i.minStock > 0
        ? (level / (i.minStock * 2)).clamp(0.0, 1.0).toDouble()
        : null;
    final color = isLow ? AppColors.danger : AppColors.ink;
    return Material(
      color: AppColors.surface,
      borderRadius: BorderRadius.circular(14),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: isLow ? AppColors.danger : AppColors.border,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      i.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  if (isLow)
                    StatusPill(
                      empty ? tr('Habis') : tr('Menipis'),
                      tone: empty ? Tone.danger : Tone.warning,
                    ),
                ],
              ),
              const SizedBox(height: 8),
              Row(
                crossAxisAlignment: CrossAxisAlignment.baseline,
                textBaseline: TextBaseline.alphabetic,
                children: [
                  Flexible(
                    child: Text(
                      qtyText(level),
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 24,
                        fontWeight: FontWeight.w800,
                        color: color,
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Text(
                    i.unit,
                    style: GoogleFonts.plusJakartaSans(
                      fontSize: 13,
                      color: AppColors.muted,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              if (ratio != null) ...[
                ClipRRect(
                  borderRadius: BorderRadius.circular(4),
                  child: LinearProgressIndicator(
                    value: ratio,
                    minHeight: 6,
                    color: isLow ? AppColors.danger : AppColors.success,
                    backgroundColor: isLow
                        ? const Color(0xFFFBE3E1)
                        : AppColors.sageSoft,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  tr('Minimum {0} {1}', [qtyText(i.minStock), i.unit]),
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 12,
                    color: AppColors.muted,
                  ),
                ),
              ] else
                Text(
                  tr('Tanpa minimum'),
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 12,
                    color: AppColors.muted,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

void _toast(BuildContext c, String m) {
  if (!c.mounted) return;
  ScaffoldMessenger.of(c).showSnackBar(SnackBar(content: Text(m)));
}

Future<void> _menu(BuildContext context, WidgetRef ref, Ingredient i) async {
  final isOwner =
      ref.read(appUserProvider).value?.can('stock.purchase_direct') ?? false;
  final level = ref.read(stockLevelsProvider)[i.id] ?? 0;
  final a = await showModalBottomSheet<String>(
    context: context,
    // daftar aksi bisa lebih tinggi dari 9/16 layar HP: boleh tinggi + digulir
    isScrollControlled: true,
    useSafeArea: true,
    builder: (ctx) => SafeArea(
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              title: Text(
                i.name,
                style: GoogleFonts.plusJakartaSans(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                ),
              ),
              subtitle: Text(tr('Stok saat ini {0} {1}', [qtyText(level), i.unit])),
            ),
            const Divider(height: 1),
            if (isOwner)
              ListTile(
                leading: const Icon(Icons.add_shopping_cart_rounded),
                title: Text(tr('Belanja langsung (tanpa PO)')),
                subtitle: Text(tr('Bisa sekaligus beberapa bahan')),
                onTap: () => Navigator.pop(ctx, 'in'),
              )
            else if (ref.read(appUserProvider).value?.can('purchase_orders.create') ?? false)
              ListTile(
                leading: Icon(Icons.info_outline),
                title: Text(
                  tr('Pembelian bahan dilakukan lewat PO (menu Pembelian)'),
                ),
              ),
            ListTile(
              leading: const Icon(Icons.delete_outline),
              title: Text(tr('Waste / rusak')),
              onTap: () => Navigator.pop(ctx, 'waste'),
            ),
            ListTile(
              leading: const Icon(Icons.history),
              title: Text(tr('Riwayat mutasi')),
              onTap: () => Navigator.pop(ctx, 'history'),
            ),
          ],
        ),
      ),
    ),
  );
  if (a == null || !context.mounted) return;
  switch (a) {
    case 'in':
      await Navigator.push(
        context,
        MaterialPageRoute<void>(builder: (_) => DirectPurchasePage(initial: i)),
      );
    case 'waste':
      await _waste(context, ref, i);
    case 'history':
      await _history(context, ref, i);
  }
}

Future<void> _waste(BuildContext context, WidgetRef ref, Ingredient i) async {
  final r = await formDialog(
    context,
    tr('Waste: {0}', [i.name]),
    [tr('Jumlah'), tr('Alasan')],
    numeric: {0},
    suffixes: {0: i.unit},
    helpers: {1: tr('mis. basi, tumpah, rusak')},
  );
  if (r == null) return;
  final q = parseNum(r[0]);
  if (q == null || q <= 0 || r[1].length < 3) {
    _toast(context, tr('Jumlah dan alasan (min. 3 huruf) wajib diisi'));
    return;
  }
  await ref
      .read(stockRepositoryProvider)
      .record(
        ingredientId: i.id,
        type: StockMoveType.waste,
        qty: -q,
        note: r[1],
      );
}

Future<void> _history(BuildContext context, WidgetRef ref, Ingredient i) async {
  final moves = await loadStockMoves(
    ref.read(databaseProvider),
    ingredientId: i.id,
    limit: 40,
  );
  if (!context.mounted) return;
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (ctx) => DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.65,
      builder: (_, sc) => ListView(
        controller: sc,
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        children: [
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    tr('Riwayat {0}', [i.name]),
                    style: GoogleFonts.plusJakartaSans(
                      fontSize: 17,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                TextButton(
                  onPressed: () {
                    Navigator.pop(ctx);
                    Navigator.push(
                      context,
                      MaterialPageRoute<void>(builder: (_) => const StockHistoryPage()),
                    );
                  },
                  child: Text(tr('Semua bahan')),
                ),
              ],
            ),
          ),
          if (moves.isEmpty)
            EmptyState(icon: Icons.history, title: tr('Belum ada mutasi')),
          for (final m in moves) StockMoveTile(move: m, unit: i.unit),
          if (moves.length == 40)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                tr('Menampilkan 40 mutasi terakhir. Riwayat lengkap ada di Riwayat stok.'),
                textAlign: TextAlign.center,
                style: GoogleFonts.plusJakartaSans(fontSize: 12, color: AppColors.muted),
              ),
            ),
        ],
      ),
    ),
  );
}
