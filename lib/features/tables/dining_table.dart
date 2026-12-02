/// Bentuk meja di denah. [auto] = dipilih dari jumlah kursi (≤2 bulat, ≤4 kotak, >4 panjang).
enum TableShape { auto, round, square, rect }

class DiningTable {
  const DiningTable({
    required this.id,
    required this.name,
    this.capacity = 4,
    this.area = '',
    this.shape = TableShape.auto,
    this.x,
    this.y,
  });
  final String id;
  final String name;
  final int capacity;

  /// Ruangan/lantai di denah (mis. "Indoor", "Teras", "Lantai 2"). Kosong = area utama.
  final String area;
  final TableShape shape;

  /// Posisi kiri-atas di denah (satuan piksel logis denah). null = belum ditata (diatur otomatis).
  final double? x;
  final double? y;

  bool get placed => x != null && y != null;

  /// Bentuk yang benar-benar digambar.
  TableShape get drawShape => shape != TableShape.auto
      ? shape
      : capacity <= 2
      ? TableShape.round
      : capacity <= 4
      ? TableShape.square
      : TableShape.rect;

  DiningTable copyWith({
    String? name,
    int? capacity,
    String? area,
    TableShape? shape,
    double? x,
    double? y,
  }) => DiningTable(
    id: id,
    name: name ?? this.name,
    capacity: capacity ?? this.capacity,
    area: area ?? this.area,
    shape: shape ?? this.shape,
    x: x ?? this.x,
    y: y ?? this.y,
  );

  factory DiningTable.fromMap(Map<String, dynamic> m) => DiningTable(
    id: m['id'] as String,
    name: m['name'] as String? ?? '',
    capacity: (m['capacity'] as num?)?.toInt() ?? 4,
    area: (m['area'] as String? ?? '').trim(),
    shape: TableShape.values.asNameMap()[m['shape']] ?? TableShape.auto,
    x: (m['x'] as num?)?.toDouble(),
    y: (m['y'] as num?)?.toDouble(),
  );

  Map<String, dynamic> toMap() => {
    'id': id,
    'name': name,
    'capacity': capacity,
    if (area.isNotEmpty) 'area': area,
    if (shape != TableShape.auto) 'shape': shape.name,
    'x': ?x,
    'y': ?y,
  };
}
