import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/sync/local_first_repository.dart';
import 'dining_table.dart';
import 'table_floor.dart';

class TableRepository extends LocalFirstRepository<DiningTable> {
  TableRepository(super.ref);
  @override
  String get collection => 'tables';
  @override
  DiningTable fromMap(Map<String, dynamic> m) => DiningTable.fromMap(m);
  @override
  Map<String, dynamic> toMap(DiningTable t) => t.toMap();
  @override
  String idOf(DiningTable t) => t.id;
}

final tableRepositoryProvider = Provider<TableRepository>(
  (ref) => TableRepository(ref),
);

final tablesProvider = StreamProvider<List<DiningTable>>(
  (ref) => ref
      .watch(tableRepositoryProvider)
      .watchAll()
      .map(
        (l) => l
          ..sort((a, b) => naturalCompare(a.name, b.name)), // T2 sebelum T10
      ),
);
