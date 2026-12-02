import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:uuid/uuid.dart';

import '../../core/format.dart';
import '../../core/theme/app_colors.dart';
import '../../core/ui/ui_kit.dart';
import '../auth/auth_providers.dart';
import '../client/client_providers.dart';
import 'category_field.dart';
import 'menu_availability.dart';
import 'menu_item.dart';
import 'menu_providers.dart';
import 'package:rms_yow/core/ui/motion.dart';
import 'package:rms_yow/shell/app_bar.dart';
import 'package:rms_yow/core/l10n/l10n.dart';

class MenuPage extends ConsumerStatefulWidget {
  const MenuPage({super.key});
  @override
  ConsumerState<MenuPage> createState() => _MenuPageState();
}

class _MenuPageState extends ConsumerState<MenuPage> {
  String _query = '';
  String _category = 'Semua';

  @override
  Widget build(BuildContext context) {
    final items = ref.watch(menuMasterProvider);
    final avail = ref.watch(availabilityProvider);
    final user = ref.watch(appUserProvider).value;
    final isOwner =
        user?.can('menu.update') ?? false; // boleh ubah menu langsung
    final canToggle = user?.can('menu.availability') ?? false;
    final repo = ref.read(menuRepositoryProvider);
    final availRepo = ref.read(availabilityRepositoryProvider);

    return Scaffold(
      appBar: RmsAppBar(title: Text(tr('Menu'))),
      floatingActionButton: isOwner
          ? FloatingActionButton.extended(
              onPressed: () => _edit(context, repo, null),
              icon: const Icon(Icons.add),
              label: Text(tr('Tambah menu')),
            )
          : null,
      body: items.when(
        loading: () => const SkeletonList(),
        error: (e, _) => Center(child: Text('$e')),
        data: (list) {
          if (list.isEmpty) {
            return EmptyState(
              icon: Icons.restaurant_menu,
              title: tr('Belum ada menu'),
            );
          }
          final cats = [
            'Semua',
            ...{for (final m in list) m.category},
          ];
          final shown = list
              .where(
                (m) =>
                    (_category == 'Semua' || m.category == _category) &&
                    (_query.isEmpty || m.name.toLowerCase().contains(_query)),
              )
              .toList();
          final off = list.where((m) => !(avail[m.id] ?? true)).length;

          Widget card(MenuItem m) {
            final on = avail[m.id] ?? true;
            return Material(
              color: on ? AppColors.surface : AppColors.divider,
              borderRadius: BorderRadius.circular(14),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: isOwner ? () => _edit(context, repo, m) : null,
                child: Container(
                  padding: const EdgeInsets.fromLTRB(14, 10, 8, 10),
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
                            Text(
                              m.name,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: GoogleFonts.plusJakartaSans(
                                fontSize: 14.5,
                                fontWeight: FontWeight.w700,
                                color: on ? AppColors.ink : AppColors.muted,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              m.category,
                              style: GoogleFonts.plusJakartaSans(
                                fontSize: 12,
                                color: AppColors.muted,
                              ),
                            ),
                            const SizedBox(height: 4),
                            // Wrap: label "Habis" turun baris bila tidak muat (HP sempit)
                            Wrap(
                              spacing: 8,
                              runSpacing: 4,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                Text(
                                  rupiah.format(m.price),
                                  style: GoogleFonts.plusJakartaSans(
                                    fontSize: 14,
                                    fontWeight: FontWeight.w800,
                                    color: on
                                        ? AppColors.primary
                                        : AppColors.muted,
                                  ),
                                ),
                                if (!on)
                                  StatusPill(
                                    tr('Habis di outlet ini'),
                                    tone: Tone.danger,
                                  ),
                              ],
                            ),
                          ],
                        ),
                      ),
                      Switch(
                        value: on,
                        onChanged: canToggle
                            ? (v) => availRepo.save(
                                MenuAvailability(id: m.id, available: v),
                              )
                            : null,
                      ),
                    ],
                  ),
                ),
              ),
            );
          }

          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 96),
            children: [
              if (!isOwner)
                Container(
                  margin: const EdgeInsets.only(bottom: 12),
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: AppColors.primarySoft,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(
                        Icons.info_outline,
                        size: 18,
                        color: AppColors.primary,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          (user?.can('proposals.create') ?? false)
                              ? tr('Menu aktif hanya diubah owner. Untuk menu baru atau perubahan harga, ajukan lewat tab Usulan. Anda bisa menandai item habis/tersedia (86) di outlet ini.')
                              : tr('Menu dikelola owner. Anda bisa menandai item habis/tersedia di outlet ini.'),
                          style: GoogleFonts.plusJakartaSans(
                            fontSize: 12.5,
                            color: AppColors.ink,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              Row(
                children: [
                  StatusPill(tr('{0} menu', [list.length]), tone: Tone.info),
                  const SizedBox(width: 8),
                  if (off > 0) StatusPill(tr('{0} habis', [off]), tone: Tone.danger),
                ],
              ),
              const SizedBox(height: 12),
              TextField(
                onChanged: (v) =>
                    setState(() => _query = v.trim().toLowerCase()),
                decoration: InputDecoration(
                  hintText: tr('Cari menu'),
                  isDense: true,
                  prefixIcon: Icon(Icons.search),
                ),
              ),
              SizedBox(
                height: 56,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  children: [
                    for (final c in cats)
                      Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: ChoiceChip(
                          label: Text(c == 'Semua' ? tr('Semua') : c),
                          selected: _category == c,
                          onSelected: (_) => setState(() => _category = c),
                        ),
                      ),
                  ],
                ),
              ),
              if (shown.isEmpty)
                EmptyState(
                  icon: Icons.search_off,
                  title: tr('Menu tidak ditemukan'),
                )
              else
                AdaptiveGrid(
                  minTileWidth: 340,
                  maxColumns: 3,
                  children: [for (final m in shown) card(m)],
                ),
            ],
          );
        },
      ),
    );
  }

  Future<void> _edit(
    BuildContext context,
    MenuRepository repo,
    MenuItem? existing,
  ) async {
    final name = TextEditingController(text: existing?.name);
    final cat = TextEditingController(text: existing?.category);
    final price = TextEditingController(text: existing == null ? null : rupiahInput(existing.price));
    final recipesOn = ref.read(moduleEnabledProvider('recipes'));
    final categories = ref.read(menuCategoriesProvider);
    var useRecipe = !(existing?.noRecipe ?? false);
    await showAppDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
        title: Text(existing == null ? tr('Menu baru') : tr('Edit menu')),
        content: SizedBox(width: 420, child: SingleChildScrollView(
          // HP kecil / keyboard terbuka: isi dialog bisa digulir, tidak overflow
          child: SizedBox(
            width: 380,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: name,
                  decoration: InputDecoration(labelText: tr('Nama')),
                ),
                const SizedBox(height: 12),
                CategoryField(controller: cat, categories: categories),
                const SizedBox(height: 12),
                TextField(
                  controller: price,
                  keyboardType: TextInputType.number,
                  inputFormatters: const [ThousandsInputFormatter()],
                  decoration: InputDecoration(
                    labelText: tr('Harga (Rp)'),
                    prefixText: tr('Rp '),
                  ),
                ),
                if (recipesOn) ...[
                  const SizedBox(height: 8),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(tr('Pakai resep')),
                    subtitle: Text(
                      useRecipe
                          ? tr('Stok bahan dipotong sesuai resep dan HPP dihitung.')
                          : tr('Tanpa resep: tidak memotong stok bahan (mis. minuman kemasan).'),
                    ),
                    value: useRecipe,
                    onChanged: (v) => setLocal(() => useRecipe = v),
                  ),
                ],
              ],
            ),
          ),
        )),
        actions: [
          if (existing != null)
            TextButton(
              style: TextButton.styleFrom(foregroundColor: AppColors.danger),
              onPressed: () async {
                final ok = await showAppDialog<bool>(
                  context: ctx,
                  builder: (c) => AlertDialog(
                    title: Text(tr('Hapus {0}?', [existing.name])),
                    content: Text(
                      tr('Menu hilang dari kasir. Riwayat penjualan lama tetap tersimpan. Kalau hanya sedang habis, cukup matikan sakelar di daftar menu.'),
                    ),
                    actions: [
                      TextButton(onPressed: () => Navigator.pop(c, false), child: Text(tr('Batal'))),
                      FilledButton(
                        style: FilledButton.styleFrom(backgroundColor: AppColors.danger),
                        onPressed: () => Navigator.pop(c, true),
                        child: Text(tr('Hapus')),
                      ),
                    ],
                  ),
                );
                if (ok != true) return;
                repo.remove(existing.id);
                if (ctx.mounted) Navigator.pop(ctx);
              },
              child: Text(tr('Hapus')),
            ),
          FilledButton(
            onPressed: () {
              if (name.text.trim().isEmpty) return;
              final item =
                  (existing ??
                          MenuItem(
                            id: const Uuid().v4(),
                            name: '',
                            category: '',
                            price: 0,
                          ))
                      .copyWith(
                        name: name.text.trim(),
                        category: normalizeCategory(cat.text, categories),
                        price: parseRupiah(price.text),
                        noRecipe: recipesOn ? !useRecipe : null,
                      );
              repo.save(item);
              Navigator.pop(ctx);
            },
            child: Text(tr('Simpan')),
          ),
        ],
      ),
      ),
    );
  }
}
