import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:rms_yow/features/finance/expenses_tab.dart';

import '../auth/auth_providers.dart';
import '../charges/charges_tab.dart';
import '../export/export_tab.dart';
import 'profit_loss_tab.dart';
import 'package:rms_yow/shell/app_bar.dart';
import 'package:rms_yow/core/l10n/l10n.dart';

class FinancePage extends ConsumerWidget {
  const FinancePage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final showCharges =
        ref.watch(appUserProvider).value?.can('charges.read') ?? false;
    final tabs = [
      Tab(text: tr('Laba rugi')),
      Tab(text: tr('Biaya')),
      Tab(text: tr('Ekspor')),
      if (showCharges) Tab(text: tr('Pajak & biaya')),
    ];
    return DefaultTabController(
      key: ValueKey(tabs.length), // jumlah tab berubah bila izin berubah
      length: tabs.length,
      child: Scaffold(
        appBar: RmsAppBar(
          title: Text(tr('Keuangan')),
          // 4 tab di HP sempit: bisa digeser agar label tidak terpotong
          bottom: TabBar(
            tabs: tabs,
            isScrollable: tabs.length > 3,
            tabAlignment: tabs.length > 3 ? TabAlignment.start : TabAlignment.fill,
          ),
        ),
        body: TabBarView(
          children: [
            const ProfitLossTab(),
            const ExpensesTab(),
            const ExportTab(),
            if (showCharges) const ChargesTab(),
          ],
        ),
      ),
    );
  }
}
