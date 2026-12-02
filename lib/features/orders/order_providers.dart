import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:rms_yow/features/orders/items_status.dart';

import '../../core/sync/local_first_repository.dart';
import '../auth/auth_providers.dart';
import 'order_models.dart';

class OrderRepository extends LocalFirstRepository<Order> {
  OrderRepository(super.ref);
  @override
  String get collection => 'orders';
  @override
  Order fromMap(Map<String, dynamic> m) => Order.fromMap(m);
  @override
  Map<String, dynamic> toMap(Order o) => o.toMap();
  @override
  String idOf(Order o) => o.id;
}

final orderRepositoryProvider = Provider<OrderRepository>(
  (ref) => OrderRepository(ref),
);

final ordersProvider = StreamProvider<List<Order>>(
  (ref) => ref.watch(orderRepositoryProvider).watchAll(),
);

final openOrdersProvider = Provider<List<Order>>(
  (ref) => (ref.watch(ordersProvider).value ?? [])
      .where((o) => o.status == OrderStatus.open)
      .toList(),
);

class ItemStatusRepository extends LocalFirstRepository<ItemStatus> {
  ItemStatusRepository(super.ref);
  @override
  String get collection => 'item_status';
  @override
  ItemStatus fromMap(Map<String, dynamic> m) => ItemStatus.fromMap(m);
  @override
  Map<String, dynamic> toMap(ItemStatus s) => s.toMap();
  @override
  String idOf(ItemStatus s) => s.id;

  /// Ubah status beberapa item sekaligus, mencatat waktu & nama petugas tahap itu.
  Future<void> setStatus(String orderId, Iterable<OrderItem> items, KitchenStatus to) async {
    // JANGAN ref.read(itemStatusDocsProvider): provider itu bergantung pada repository ini sendiri
    // (Riverpod 3: CircularDependencyError saat tombol Mulai / Semua siap ditekan)
    final by = ref.read(appUserProvider).value?.name ?? '';
    final now = DateTime.now().millisecondsSinceEpoch;
    for (final it in items) {
      final cur = await findById(it.id) ??
          ItemStatus(id: it.id, orderId: orderId, status: KitchenStatus.newItem);
      if (cur.status == to) continue;
      await save(cur.advance(to, at: now, by: by));
    }
  }
}

final itemStatusRepositoryProvider = Provider<ItemStatusRepository>(
  (ref) => ItemStatusRepository(ref),
);

/// itemId -> dokumen status lengkap (dengan waktu tiap tahap).
final itemStatusDocsProvider = StreamProvider<Map<String, ItemStatus>>(
  (ref) => ref
      .watch(itemStatusRepositoryProvider)
      .watchAll()
      .map((l) => {for (final s in l) s.id: s}),
);

/// itemId -> status. Item tanpa dokumen dianggap `newItem`.
final itemStatusProvider = Provider<AsyncValue<Map<String, KitchenStatus>>>(
  (ref) => ref
      .watch(itemStatusDocsProvider)
      .whenData((m) => {for (final e in m.entries) e.key: e.value.status}),
);
