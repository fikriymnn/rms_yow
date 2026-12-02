import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../auth/auth_providers.dart';
import '../purchasing/purchasing_page.dart';
import 'direct_purchases_page.dart';
import 'ingredients_tab.dart';
import 'recipes_tab.dart';
import 'stock_history_page.dart';
import 'stock_tab.dart';
import 'package:rms_yow/shell/app_bar.dart';
import 'package:rms_yow/core/l10n/l10n.dart';

class InventoryPage extends ConsumerWidget {
  const InventoryPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final user = ref.watch(appUserProvider).value;
    final showRecipes = user?.can('recipes.read') ?? false;
    // modul Pembelian dimatikan -> izinnya dicabut -> tombol Pembelian hilang
    final showPurchasing =
        user?.canAny(const ['purchase_orders.read', 'suppliers.read', 'goods_receipts.read']) ?? false;

    return DefaultTabController(
      length: showRecipes ? 3 : 2,
      child: Scaffold(
        appBar: RmsAppBar(
          // sama dengan nama menu di navigasi agar tidak membingungkan
          title: Text(tr('Stok')),
          // tombol berlabel (bukan ikon saja) agar mudah ditemukan pengguna baru
          pageActions: [
            if (user?.can('stock.read') ?? false)
              PageAction(
                icon: Icons.shopping_cart_outlined,
                label: tr('Belanja'),
                primary: true,
                onPressed: () => Navigator.push(
                  context,
                  MaterialPageRoute(builder: (_) => const DirectPurchasesPage()),
                ),
              ),
            PageAction(
              icon: Icons.history_rounded,
              label: tr('Riwayat stok'),
              shortLabel: tr('Riwayat'),
              onPressed: () => Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => const StockHistoryPage()),
              ),
            ),
            if (showPurchasing)
              PageAction(
                icon: Icons.local_shipping_outlined,
                label: tr('Pembelian (PO)'),
                shortLabel: tr('Pembelian'),
                onPressed: () => Navigator.push(
                  context,
                  MaterialPageRoute(builder: (_) => const PurchasingPage()),
                ),
              ),
          ],
          bottom: TabBar(
            tabs: [
              Tab(text: tr('Stok')),
              Tab(text: tr('Bahan')),
              if (showRecipes) Tab(text: tr('Resep')),
            ],
          ),
        ),
        body: TabBarView(
          children: [
            const StockTab(),
            const IngredientsTab(),
            if (showRecipes) const RecipesTab(),
          ],
        ),
      ),
    );
  }
}
