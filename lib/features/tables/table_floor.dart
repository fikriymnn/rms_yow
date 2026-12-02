import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../core/theme/app_colors.dart';
import '../../core/ui/motion.dart';
import 'dining_table.dart';
import 'package:rms_yow/core/l10n/l10n.dart';

// Denah meja interaktif: meja digambar sesuai bentuk & jumlah kursi, warna mengikuti status,
// bisa dicubit-perbesar / digeser. Mode atur: meja diseret ke posisinya (tersimpan per meja).

/// Keadaan meja untuk digambar.
enum TableState { free, busy, held, booked }

class TableVisual {
  const TableVisual({
    required this.state,
    required this.sub,
    this.alert = false,
    this.soon = false,
    this.bookedToo = false,
  });
  final TableState state;

  /// Baris kecil di bawah nama (mis. "32 mnt · 125rb", "19:00", "4 kursi").
  final String sub;

  /// Terisi ≥ 45 menit: titik merah berdenyut.
  final bool alert;

  /// Booking ≤ 1 jam lagi / terlambat: garis tepi tebal.
  final bool soon;

  /// Terisi dan ada booking hari ini.
  final bool bookedToo;
}

const _chairDepth = 9.0;
const _chairGap = 5.0;
const _pad = _chairDepth + _chairGap;
const _snap = 10.0;

({int top, int bottom, int left, int right}) _sides(DiningTable t) {
  final c = t.capacity.clamp(1, 24);
  switch (t.drawShape) {
    case TableShape.rect:
      final ends = c >= 6 ? 1 : 0;
      final rest = c - ends * 2;
      final top = (rest / 2).ceil();
      return (top: top, bottom: rest - top, left: ends, right: ends);
    case TableShape.square:
      // dibagi bergiliran: atas, bawah, kiri, kanan
      final s = [0, 0, 0, 0];
      for (var i = 0; i < c; i++) {
        s[i % 4]++;
      }
      return (top: s[0], bottom: s[1], left: s[2], right: s[3]);
    case TableShape.round || TableShape.auto:
      return (top: 0, bottom: 0, left: 0, right: 0);
  }
}

/// Ukuran daun meja (tanpa kursi).
Size tableTopSize(DiningTable t) {
  final c = t.capacity.clamp(1, 24);
  switch (t.drawShape) {
    case TableShape.round || TableShape.auto:
      final d = 62.0 + (c - 2).clamp(0, 10) * 7;
      return Size(d, d);
    case TableShape.square:
      final s = _sides(t);
      final per = math.max(math.max(s.top, s.bottom), math.max(s.left, s.right));
      final side = math.max(74.0, 18.0 + per * 30);
      return Size(side, side);
    case TableShape.rect:
      final s = _sides(t);
      return Size(math.max(104.0, 22.0 + math.max(s.top, s.bottom) * 34), 74);
  }
}

/// Ukuran meja + kursi di sekelilingnya.
Size tableFootprint(DiningTable t) {
  final s = tableTopSize(t);
  return Size(s.width + _pad * 2, s.height + _pad * 2);
}

/// Urutan alami: T2 sebelum T10.
int naturalCompare(String a, String b) {
  final re = RegExp(r'(\d+)|(\D+)');
  final x = re.allMatches(a.toLowerCase()).toList();
  final y = re.allMatches(b.toLowerCase()).toList();
  for (var i = 0; i < math.min(x.length, y.length); i++) {
    final p = x[i].group(0)!;
    final q = y[i].group(0)!;
    final pn = int.tryParse(p);
    final qn = int.tryParse(q);
    final r = pn != null && qn != null ? pn.compareTo(qn) : p.compareTo(q);
    if (r != 0) return r;
  }
  return x.length.compareTo(y.length);
}

/// Posisi semua meja di satu area. Meja yang belum ditata disusun rapi di bawah meja yang sudah ditata.
Map<String, Offset> layoutTables(List<DiningTable> tables, {double rowWidth = 640}) {
  final pos = <String, Offset>{};
  var bottom = 0.0;
  for (final t in tables) {
    if (!t.placed) continue;
    pos[t.id] = Offset(t.x!, t.y!);
    bottom = math.max(bottom, t.y! + tableFootprint(t).height);
  }
  final todo = [for (final t in tables) if (!t.placed) t]..sort((a, b) => naturalCompare(a.name, b.name));
  if (todo.isEmpty) return pos;
  var x = 24.0;
  var y = pos.isEmpty ? 24.0 : bottom + 32;
  var rowH = 0.0;
  for (final t in todo) {
    final f = tableFootprint(t);
    if (x > 24 && x + f.width > rowWidth) {
      x = 24;
      y += rowH + 24;
      rowH = 0;
    }
    pos[t.id] = Offset(x, y);
    x += f.width + 24;
    rowH = math.max(rowH, f.height);
  }
  return pos;
}

/// Lebar baris susunan otomatis yang pas dengan rasio layar (lebih lebar di tablet mendatar).
double autoRowWidth(Size viewport, List<DiningTable> tables) {
  // HP: baris selebar layar agar meja tampil ±85% ukuran asli (denah digeser ke bawah, bukan dikecilkan)
  if (viewport.width > 0 && viewport.width < 600 && tables.isNotEmpty) {
    final widest = tables.map((t) => tableFootprint(t).width).reduce(math.max);
    return math.max(viewport.width / 0.85, widest + 48);
  }
  if (tables.isEmpty) return 640;
  final area = tables.fold(0.0, (s, t) {
    final f = tableFootprint(t);
    return s + (f.width + 24) * (f.height + 24);
  });
  final ratio = viewport.height <= 0 ? 1.4 : (viewport.width / viewport.height).clamp(0.55, 2.4);
  final w = math.sqrt(area * ratio);
  final widest = tables.map((t) => tableFootprint(t).width).reduce(math.max);
  return math.max(w, widest + 48);
}

class TableFloor extends StatefulWidget {
  const TableFloor({
    super.key,
    required this.areaKey,
    required this.tables,
    required this.visual,
    required this.onTap,
    this.onLongPress,
    this.editing = false,
    this.onMoved,
    this.dimmed,
    this.selectedId,
    this.onPlaceAll,
  });

  /// Ganti nilai ini saat area berganti agar denah dipaskan ulang ke layar.
  final String areaKey;
  final List<DiningTable> tables;
  final TableVisual Function(DiningTable) visual;
  final void Function(DiningTable) onTap;
  final void Function(DiningTable)? onLongPress;
  final bool editing;

  /// Mode atur: meja selesai diseret ke posisi baru (sudah dibulatkan ke kisi).
  final void Function(DiningTable, Offset)? onMoved;

  /// Meja yang tidak cocok dengan filter digambar pudar.
  final bool Function(DiningTable)? dimmed;
  final String? selectedId;

  /// Saat mode atur dibuka: posisi susunan otomatis untuk meja yang belum ditata, agar tidak
  /// berpindah-pindah ketika meja lain diseret.
  final void Function(Map<String, Offset>)? onPlaceAll;

  @override
  State<TableFloor> createState() => _TableFloorState();
}

class _TableFloorState extends State<TableFloor> {
  final _tc = TransformationController();
  final _worldKey = GlobalKey();
  Object? _fitKey;
  double _fitScale = 1;

  // posisi sementara saat diseret / menunggu data tersimpan
  final _override = <String, Offset>{};
  String? _dragId;
  Offset _grab = Offset.zero;

  Map<String, Offset> _pos = const {};

  @override
  void didUpdateWidget(TableFloor old) {
    super.didUpdateWidget(old);
    if (widget.editing && (!old.editing || old.areaKey != widget.areaKey)) _placeAll();
  }

  @override
  void initState() {
    super.initState();
    if (widget.editing) _placeAll();
  }

  void _placeAll() => WidgetsBinding.instance.addPostFrameCallback((_) {
    if (!mounted || widget.onPlaceAll == null) return;
    final todo = {
      for (final t in widget.tables)
        if (!t.placed && _pos[t.id] != null) t.id: _pos[t.id]!,
    };
    if (todo.isNotEmpty) widget.onPlaceAll!(todo);
  });

  @override
  void dispose() {
    _tc.dispose();
    super.dispose();
  }

  Offset? _toWorld(Offset global) {
    final box = _worldKey.currentContext?.findRenderObject() as RenderBox?;
    return box?.globalToLocal(global);
  }

  void _fit(Size view, Size world) {
    var s = math.min(view.width / world.width, view.height / world.height);
    // muat seluruh denah terlalu kecil untuk dibaca (HP): paskan lebar, sisanya digeser ke bawah
    if (s < 0.8) s = math.min(1.0, view.width / world.width);
    s = s.clamp(0.3, 1.5);
    _fitScale = s;
    final dx = (view.width - world.width * s) / 2;
    final dy = math.max(0.0, (view.height - world.height * s) / 2);
    _tc.value = Matrix4.identity()
      ..translateByDouble(dx, dy, 0, 1)
      ..scaleByDouble(s, s, 1, 1);
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, c) {
      final view = Size(c.maxWidth, c.maxHeight);
      final pos = layoutTables(widget.tables, rowWidth: autoRowWidth(view, widget.tables));
      _pos = pos;
      // data tersimpan sudah sama dengan posisi sementara -> lepaskan
      _override.removeWhere((id, o) {
        final t = widget.tables.where((t) => t.id == id).firstOrNull;
        return id != _dragId && (t == null || (t.x == o.dx && t.y == o.dy));
      });
      Offset at(DiningTable t) => _override[t.id] ?? pos[t.id] ?? Offset.zero;

      var w = 320.0, h = 220.0;
      for (final t in widget.tables) {
        final p = at(t);
        final f = tableFootprint(t);
        w = math.max(w, p.dx + f.width + 24);
        h = math.max(h, p.dy + f.height + 24);
      }
      // ruang kosong untuk menggeser meja ke tepi
      if (widget.editing) {
        w = math.max(w + 160, view.width / math.max(_fitScale, 0.3));
        h = math.max(h + 160, view.height / math.max(_fitScale, 0.3));
      }
      final world = Size(w, h);

      final key = (widget.areaKey, view, widget.editing, widget.tables.length);
      if (key != _fitKey) {
        _fitKey = key;
        _fit(view, world);
      }

      return InteractiveViewer(
        transformationController: _tc,
        constrained: false,
        boundaryMargin: const EdgeInsets.all(160),
        minScale: math.min(0.3, _fitScale),
        maxScale: 2.5,
        child: SizedBox(
          key: _worldKey,
          width: world.width,
          height: world.height,
          child: CustomPaint(
            painter: _FloorPainter(dot: AppColors.border, editing: widget.editing),
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                for (final (i, t) in widget.tables.indexed)
                  AnimatedPositioned(
                    key: ValueKey(t.id),
                    duration: _dragId == t.id ? Duration.zero : Motion.base,
                    curve: Motion.curve,
                    left: at(t).dx,
                    top: at(t).dy,
                    child: _table(t, i),
                  ),
              ],
            ),
          ),
        ),
      );
    },
  );

  Widget _table(DiningTable t, int i) {
    final v = widget.visual(t);
    final dim = widget.dimmed?.call(t) ?? false;
    final dragging = _dragId == t.id;
    final art = TableArt(
      table: t,
      visual: v,
      selected: widget.selectedId == t.id || dragging,
      lifted: dragging,
      editing: widget.editing,
    );
    if (widget.editing) {
      return GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => widget.onTap(t),
        onPanStart: (d) {
          final p = _toWorld(d.globalPosition);
          if (p == null) return;
          final start = _override[t.id] ?? (t.placed ? Offset(t.x!, t.y!) : _pos[t.id] ?? Offset.zero);
          setState(() {
            _dragId = t.id;
            _override[t.id] = start;
            _grab = p - start;
          });
        },
        onPanUpdate: (d) {
          final p = _toWorld(d.globalPosition);
          if (p == null) return;
          final n = p - _grab;
          setState(() => _override[t.id] = Offset(math.max(0, n.dx), math.max(0, n.dy)));
        },
        onPanEnd: (_) => _drop(t),
        onPanCancel: () => _drop(t),
        child: art,
      );
    }
    return AnimatedOpacity(
      duration: Motion.base,
      opacity: dim ? 0.28 : 1,
      child: Entrance(
        index: i,
        child: Pressable(
          scale: 0.95,
          onTap: () => widget.onTap(t),
          onLongPress: widget.onLongPress == null ? null : () => widget.onLongPress!(t),
          child: art,
        ),
      ),
    );
  }

  void _drop(DiningTable t) {
    final o = _override[t.id];
    setState(() => _dragId = null);
    if (o == null) return;
    final snapped = Offset((o.dx / _snap).roundToDouble() * _snap, (o.dy / _snap).roundToDouble() * _snap);
    setState(() => _override[t.id] = snapped);
    widget.onMoved?.call(t, snapped);
  }
}

/// Lantai: titik-titik halus seperti kertas denah.
class _FloorPainter extends CustomPainter {
  _FloorPainter({required this.dot, required this.editing});
  final Color dot;
  final bool editing;

  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()..color = dot.withValues(alpha: editing ? 0.9 : 0.55);
    final step = editing ? 20.0 : 28.0;
    for (var x = step / 2; x < size.width; x += step) {
      for (var y = step / 2; y < size.height; y += step) {
        canvas.drawCircle(Offset(x, y), editing ? 1.2 : 1, p);
      }
    }
  }

  @override
  bool shouldRepaint(_FloorPainter o) => o.dot != dot || o.editing != editing;
}

({Color top, Color edge, Color chair, Color text, Color sub}) _colors(TableState s) => switch (s) {
  TableState.free => (
    top: AppColors.surface,
    edge: AppColors.border,
    chair: AppColors.border,
    text: AppColors.ink,
    sub: AppColors.muted,
  ),
  TableState.busy => (
    top: AppColors.ink,
    edge: AppColors.ink,
    chair: AppColors.inkSoft,
    text: AppColors.bg,
    sub: AppColors.onInkMuted,
  ),
  TableState.held => (
    top: AppColors.sageSoft,
    edge: AppColors.sage,
    chair: AppColors.sage,
    text: AppColors.sageInk,
    sub: AppColors.sageInk,
  ),
  TableState.booked => (
    top: AppColors.primarySoft,
    edge: AppColors.primary,
    chair: AppColors.primary.withValues(alpha: 0.45),
    text: AppColors.primaryDeep,
    sub: AppColors.primary,
  ),
};

/// Gambar satu meja: daun meja + kursi + nama + keterangan + lencana.
class TableArt extends StatelessWidget {
  const TableArt({
    super.key,
    required this.table,
    required this.visual,
    this.selected = false,
    this.lifted = false,
    this.editing = false,
  });
  final DiningTable table;
  final TableVisual visual;
  final bool selected;
  final bool lifted;
  final bool editing;

  @override
  Widget build(BuildContext context) {
    final foot = tableFootprint(table);
    final top = tableTopSize(table);
    final col = _colors(visual.state);
    final round = table.drawShape == TableShape.round;
    final small = top.width < 80;
    // meja kecil: cukup bagian pertama ("18 mnt"), nominal tampil di lembar tekan lama
    final subText = small ? visual.sub.split(' · ').first : visual.sub;
    final state = switch (visual.state) {
      TableState.free => tr('kosong'),
      TableState.busy => tr('terisi'),
      TableState.held => tr('sudah bayar'),
      TableState.booked => tr('ada booking'),
    };
    return Semantics(
      button: true,
      label: tr('Meja {0}, {1} kursi, {2}, {3}', [table.name, table.capacity, state, visual.sub]),
      excludeSemantics: true,
      child: AnimatedScale(
        scale: lifted ? 1.06 : 1,
        duration: Motion.fast,
        child: SizedBox(
          width: foot.width,
          height: foot.height,
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              Positioned.fill(
                child: CustomPaint(
                  painter: _TablePainter(
                    table: table,
                    top: col.top,
                    edge: selected ? AppColors.primary : col.edge,
                    edgeWidth: selected || visual.soon ? 2.5 : (visual.state == TableState.free ? 1.2 : 1.6),
                    chair: col.chair,
                    shadow: lifted ? 0.22 : (visual.state == TableState.free ? 0.05 : 0.12),
                  ),
                ),
              ),
              Positioned(
                left: _pad,
                top: _pad,
                width: top.width,
                height: top.height,
                child: Padding(
                  padding: EdgeInsets.all(round ? top.width * 0.16 : 6),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          table.name,
                          maxLines: 1,
                          style: GoogleFonts.plusJakartaSans(
                            fontSize: small ? 15 : 17,
                            fontWeight: FontWeight.w800,
                            letterSpacing: -0.4,
                            height: 1.1,
                            color: col.text,
                          ),
                        ),
                      ),
                      const SizedBox(height: 1),
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          subText,
                          maxLines: 1,
                          style: GoogleFonts.plusJakartaSans(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w700,
                            color: col.sub,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              if (visual.alert || visual.bookedToo)
                Positioned(
                  right: round ? foot.width * 0.12 : 2,
                  top: round ? foot.height * 0.12 : 2,
                  child: Container(
                    padding: const EdgeInsets.all(3),
                    decoration: BoxDecoration(
                      color: AppColors.surface,
                      shape: BoxShape.circle,
                      border: Border.all(color: AppColors.border),
                    ),
                    child: visual.alert
                        ? const PulseDot(color: AppColors.danger, size: 7)
                        : Icon(Icons.event_available_rounded, size: 11, color: AppColors.primary),
                  ),
                ),
              if (editing)
                Positioned(
                  right: 0,
                  bottom: 0,
                  child: Icon(Icons.open_with_rounded, size: 14, color: selected ? AppColors.primary : AppColors.faint),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _TablePainter extends CustomPainter {
  _TablePainter({
    required this.table,
    required this.top,
    required this.edge,
    required this.edgeWidth,
    required this.chair,
    required this.shadow,
  });
  final DiningTable table;
  final Color top;
  final Color edge;
  final double edgeWidth;
  final Color chair;
  final double shadow;

  @override
  void paint(Canvas canvas, Size size) {
    final ts = tableTopSize(table);
    final rect = Rect.fromLTWH(_pad, _pad, ts.width, ts.height);
    final chairPaint = Paint()..color = chair;
    const len = 22.0;

    void chairAt(Offset c, double angle) {
      canvas.save();
      canvas.translate(c.dx, c.dy);
      canvas.rotate(angle);
      canvas.drawRRect(
        RRect.fromRectAndRadius(Rect.fromCenter(center: Offset.zero, width: len, height: _chairDepth), const Radius.circular(5)),
        chairPaint,
      );
      canvas.restore();
    }

    final center = rect.center;
    if (table.drawShape == TableShape.round) {
      final n = table.capacity.clamp(1, 24);
      final r = ts.width / 2 + _chairGap + _chairDepth / 2;
      for (var i = 0; i < n; i++) {
        final a = -math.pi / 2 + 2 * math.pi * i / n;
        chairAt(center + Offset(math.cos(a), math.sin(a)) * r, a + math.pi / 2);
      }
    } else {
      final s = _sides(table);
      void row(int n, double y, bool horizontal, double from, double to) {
        for (var i = 0; i < n; i++) {
          final t = from + (to - from) * (i + 1) / (n + 1);
          chairAt(horizontal ? Offset(t, y) : Offset(y, t), horizontal ? 0 : math.pi / 2);
        }
      }

      row(s.top, _chairDepth / 2, true, rect.left, rect.right);
      row(s.bottom, size.height - _chairDepth / 2, true, rect.left, rect.right);
      row(s.left, _chairDepth / 2, false, rect.top, rect.bottom);
      row(s.right, size.width - _chairDepth / 2, false, rect.top, rect.bottom);
    }

    final shape = table.drawShape == TableShape.round
        ? (Path()..addOval(rect))
        : (Path()..addRRect(RRect.fromRectAndRadius(rect, const Radius.circular(16))));
    if (shadow > 0) {
      canvas.drawShadow(shape.shift(const Offset(0, 1)), Colors.black.withValues(alpha: shadow), 6, false);
    }
    canvas.drawPath(shape, Paint()..color = top);
    canvas.drawPath(
      shape,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = edgeWidth
        ..color = edge,
    );
  }

  @override
  bool shouldRepaint(_TablePainter o) =>
      o.table != table ||
      o.top != top ||
      o.edge != edge ||
      o.edgeWidth != edgeWidth ||
      o.chair != chair ||
      o.shadow != shadow;
}
