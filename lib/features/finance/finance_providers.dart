import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api/api_client.dart';
import '../../core/sync/local_first_repository.dart';
import '../auth/auth_providers.dart';
import '../client/client_providers.dart';
import 'expense.dart';

class ExpenseRepository extends LocalFirstRepository<Expense> {
  ExpenseRepository(super.ref);
  @override
  String get collection => 'expenses';
  @override
  Expense fromMap(Map<String, dynamic> m) => Expense.fromMap(m);
  @override
  Map<String, dynamic> toMap(Expense e) => e.toMap();
  @override
  String idOf(Expense e) => e.id;
}

final expenseRepositoryProvider = Provider<ExpenseRepository>(
  (ref) => ExpenseRepository(ref),
);

final expensesProvider = StreamProvider<List<Expense>>(
  (ref) => ref
      .watch(expenseRepositoryProvider)
      .watchAll()
      .map((l) => l..sort((a, b) => b.at.compareTo(a.at))),
);

/// Beban gaji dari slip TERBIT (server, modul Penggajian) untuk laba rugi Keuangan. Kunci: (dari, sampai) yyyy-MM-dd.
/// null = tidak berlaku (modul mati / tanpa izin finance.read); error = offline -> laba rugi memberi catatan.
final payrollCostProvider = FutureProvider.autoDispose.family<int?, (String, String)>((ref, r) async {
  if (!ref.watch(moduleEnabledProvider('payroll'))) return null;
  final user = ref.watch(appUserProvider).value;
  if (user == null || !user.can('finance.read')) return null;
  return fetchPayrollCost(ref.read(apiClientProvider), r.$1, r.$2, ref.watch(activeOutletIdProvider));
});

Future<int> fetchPayrollCost(ApiClient api, String from, String to, String? outletId) async {
  final res = await api.get(
    '/payroll/cost-summary',
    query: {'date_from': from, 'date_to': to, 'outlet_id': ?outletId},
  );
  return ((res as Map)['total'] as num).toInt();
}
