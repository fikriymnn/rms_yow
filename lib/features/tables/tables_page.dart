import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';
import 'package:uuid/uuid.dart';

import '../../core/db/meta_db.dart';
import '../../core/form_dialog.dart';
import '../../core/format.dart';
import '../../core/theme/app_colors.dart';
import '../../core/ui/ui_kit.dart';
import '../auth/auth_providers.dart';
import '../orders/order_models.dart';
import '../orders/order_providers.dart';
import '../pos/pos_page.dart';
import '../reservations/reservation.dart';
import '../reservations/reservation_providers.dart';
import '../reservations/reservations_page.dart';
import 'dining_table.dart';
import 'table_floor.dart';
import 'tables_providers.dart';
import 'table_hold.dart';
import 'package:rms_yow/core/ui/motion.dart';
import 'package:rms_yow/shell/app_bar.dart';
import 'package:rms_yow/core/l10n/l10n.dart';

enum _Filter { all, free, busy, booked }

/// Rp 125.000 -> "125rb", 1.250.000 -> "1,25jt" (muat di dalam gambar meja).
String _short(int v) {
  if (v >= 1000000) return '${NumberFormat('#,##0.##', 'id_ID').format(v / 1000000)}jt';
  if (v >= 1000) return '${(v / 1000).round()}rb';
  return '$v';
}

String _areaLabel(String a) => a.isEmpty ? tr('Utama') : a;

class TablesPage extends ConsumerStatefulWidget {
  const TablesPage({super.key});
  @override
  ConsumerState<TablesPage> createState() => _TablesPageState();
}

class _TablesPageState extends ConsumerState<TablesPage> {
  _Filter _filter = _Filter.all;
  bool _floor = true; // denah (gambar meja) / daftar kartu; diingat per perangkat
  String? _area;
  bool _editing = false;
  final _newAreas = <String>{}; // area yang baru dibuat di mode atur (belum ada mejanya)

  static const _prefKey = 'tables_view';

  @override
  void initState() {
    super.initState();
    ref.read(metaDbProvider).getMeta(_prefKey).then((m) {
      if (!mounted || m == null) return;
      setState(() {
        _floor = m['floor'] as bool? ?? true;
        _area = m['area'] as String?;
      });
    });
  }

  void _remember() =>
      ref.read(metaDbProvider).putMeta(_prefKey, {'floor': _floor, 'area': ?_area}).ignore();

  void _toast(String m) => ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(m)));

  @override
  Widget build(BuildContext context) {
    ref.watch(minuteTickProvider); // segarkan indikator tiap menit & saat ganti hari
    final tables = ref.watch(tablesProvider).value ?? <DiningTable>[];
    final open = ref.watch(openOrdersProvider);
    final holds = ref.watch(activeHoldsProvider);
    final allOrders = ref.watch(ordersProvider).value ?? <Order>[];
    final user = ref.watch(appUserProvider).value;
    final canAdd = user?.can('tables.create') ?? false;
    final canEdit = user?.can('tables.update') ?? false;
    final canMove = user?.can('orders.update') ?? false;
    // modul Reservasi dimatikan -> izinnya dicabut -> tombol & filter booking disembunyikan
    final canReserve = user?.can('reservations.read') ?? false;
    final takeaways = open.where((o) => o.type == OrderType.takeaway).toList();

    TableHold? holdOf(String tableId) => holds.where((h) => h.tableId == tableId).firstOrNull;
    final reservations = ref.watch(reservationsProvider).value ?? <Reservation>[];
    final now = DateTime.now();
    final nowMs = now.millisecondsSinceEpoch;
    final dayStart = DateTime(now.year, now.month, now.day).millisecondsSinceEpoch;
    final dayEnd = DateTime(now.year, now.month, now.day + 1).millisecondsSinceEpoch;
    final hm = DateFormat('HH:mm');
    String clock(int ms) => hm.format(DateTime.fromMillisecondsSinceEpoch(ms));

    // booking hari ini (status Dipesan), urut jam
    final todayBookings =
        reservations
            .where((r) => r.status == ReservationStatus.booked && r.at >= dayStart && r.at < dayEnd)
            .toList()
          ..sort((a, b) => a.at.compareTo(b.at));
    List<Reservation> bookingsOf(String tableId) => todayBookings.where((r) => r.tableId == tableId).toList();
    Order? orderOf(String tableId) => open.where((o) => o.tableId == tableId).firstOrNull;

    void openPos({DiningTable? table, Order? order}) =>
        Navigator.push(context, MaterialPageRoute(builder: (_) => PosPage(table: table, order: order)));

    bool occupied(String id) => orderOf(id) != null || holdOf(id) != null;
    bool show(DiningTable t) => switch (_filter) {
      _Filter.all => true,
      _Filter.free => !occupied(t.id),
      _Filter.busy => occupied(t.id),
      _Filter.booked => bookingsOf(t.id).isNotEmpty,
    };

    // ---- area (ruangan/lantai)
    final areas = {for (final t in tables) t.area, ..._newAreas}.toList()..sort(naturalCompare);
    if (areas.isEmpty) areas.add('');
    final area = areas.contains(_area) ? _area! : areas.first;
    final multiArea = areas.length > 1;
    // denah menampilkan satu area; daftar kartu & hitungan filter mengikuti area bila ada beberapa
    final scope = _floor && multiArea ? tables.where((t) => t.area == area).toList() : tables;

    final busyCount = scope.where((t) => occupied(t.id)).length;
    final bookedCount = scope.where((t) => bookingsOf(t.id).isNotEmpty).length;
    final freeCount = scope.length - busyCount;
    final visible = scope.where(show).toList()..sort((a, b) => naturalCompare(a.name, b.name));
    final tableNames = {for (final t in tables) t.id: t.name};

    TableVisual visual(DiningTable t) {
      final o = orderOf(t.id);
      final h = holdOf(t.id);
      final b = bookingsOf(t.id);
      final overdue = b.isNotEmpty && nowMs > b.first.at + 15 * 60000;
      final soon = b.any((r) => r.at - nowMs <= 60 * 60000 && r.endAt > nowMs);
      if (o != null) {
        final m = ((nowMs - o.createdAt) / 60000).floor().clamp(0, 99999);
        return TableVisual(
          state: TableState.busy,
          sub: tr('{0} mnt · {1}', [m, _short(o.total)]),
          alert: m >= 45,
          bookedToo: b.isNotEmpty,
        );
      }
      if (h != null) return TableVisual(state: TableState.held, sub: tr('Lunas'), bookedToo: b.isNotEmpty);
      if (b.isNotEmpty) {
        return TableVisual(
          state: TableState.booked,
          sub: overdue ? tr('Telat {0}', [clock(b.first.at)]) : clock(b.first.at),
          soon: soon || overdue,
        );
      }
      return TableVisual(state: TableState.free, sub: tr('{0} kursi', [t.capacity]));
    }

    void tap(DiningTable t) {
      if (_editing) {
        _edit(context, t, occupied(t.id), areas);
        return;
      }
      final o = orderOf(t.id);
      final h = holdOf(t.id);
      (o == null && h != null) ? _holdSheet(context, t, h, openPos) : openPos(table: t, order: o);
    }

    void longPress(DiningTable t) => _actions(
      t,
      order: orderOf(t.id),
      hold: holdOf(t.id),
      bookings: bookingsOf(t.id),
      clock: clock,
      openPos: openPos,
      canMove: canMove,
      canEdit: canEdit,
      freeTables: [
        for (final x in tables)
          if (x.id != t.id && !occupied(x.id)) x,
      ]..sort((a, b) => naturalCompare(a.name, b.name)),
      areas: areas,
    );

    // ---- filter bergaya segmen (sekaligus legenda warna denah)
    Widget dot(Color fill, Color edge) => Container(
      width: 10,
      height: 10,
      margin: const EdgeInsets.only(right: 6),
      decoration: BoxDecoration(
        color: fill,
        shape: BoxShape.circle,
        border: Border.all(color: edge, width: 1.5),
      ),
    );
    final filters = Container(
      height: 44,
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(color: AppColors.sunken, borderRadius: BorderRadius.circular(14)),
      child: Row(
        children: [
          for (final (f, label, n, legend) in [
            (_Filter.all, tr('Semua'), scope.length, null),
            (_Filter.free, tr('Kosong'), freeCount, dot(AppColors.surface, AppColors.faint)),
            (_Filter.busy, tr('Terisi'), busyCount, dot(AppColors.ink, AppColors.ink)),
            if (canReserve) (_Filter.booked, 'Booking', bookedCount, dot(AppColors.primarySoft, AppColors.primary)),
          ])
            Expanded(
              child: Semantics(
                button: true,
                selected: _filter == f,
                label: '$label $n',
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () {
                    HapticFeedback.selectionClick();
                    setState(() => _filter = f);
                  },
                  child: AnimatedContainer(
                    duration: Motion.base,
                    curve: Motion.curve,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: _filter == f ? AppColors.surface : Colors.transparent,
                      borderRadius: BorderRadius.circular(10),
                      boxShadow: _filter == f
                          ? const [BoxShadow(color: Color(0x14171717), blurRadius: 6, offset: Offset(0, 2))]
                          : null,
                    ),
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 6),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            ?legend,
                            Text.rich(
                              TextSpan(
                                text: label,
                                children: [
                                  TextSpan(
                                    text: '  $n',
                                    style: TextStyle(
                                      color: _filter == f ? AppColors.primary : AppColors.faint,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                ],
                              ),
                              style: GoogleFonts.plusJakartaSans(
                                fontSize: 13,
                                fontWeight: _filter == f ? FontWeight.w800 : FontWeight.w600,
                                color: _filter == f ? AppColors.ink : AppColors.muted,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );

    // ---- tombol tampilan & atur denah
    final viewToggle = SegmentedButton<bool>(
      showSelectedIcon: false,
      style: const ButtonStyle(visualDensity: VisualDensity.compact),
      segments: [
        ButtonSegment(value: true, icon: Icon(Icons.chair_alt_outlined, size: 18), label: Text(tr('Denah'))),
        ButtonSegment(value: false, icon: Icon(Icons.grid_view_rounded, size: 18), label: Text(tr('Kartu'))),
      ],
      selected: {_floor},
      onSelectionChanged: (s) {
        setState(() {
          _floor = s.first;
          _editing = false;
        });
        _remember();
      },
    );

    final areaBar = (_floor && (multiArea || _editing))
        ? SizedBox(
            height: 44,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
              children: [
                for (final a in areas)
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: ChoiceChip(
                      label: Text(() {
                        final inA = tables.where((t) => t.area == a);
                        final busy = inA.where((t) => occupied(t.id)).length;
                        return '${_areaLabel(a)}  $busy/${inA.length}';
                      }()),
                      selected: a == area,
                      onSelected: (_) {
                        setState(() => _area = a);
                        _remember();
                      },
                    ),
                  ),
                if (_editing)
                  ActionChip(
                    avatar: const Icon(Icons.add_rounded, size: 18),
                    label: Text(tr('Area baru')),
                    onPressed: () async {
                      final r = await formDialog(
                        context,
                        tr('Area baru'),
                        [tr('Nama area')],
                        helpers: {0: tr('mis. Teras, Lantai 2, VIP')},
                        okLabel: tr('Buat'),
                      );
                      final n = r?.first.trim() ?? '';
                      if (n.isEmpty || !mounted) return;
                      setState(() {
                        _newAreas.add(n);
                        _area = n;
                      });
                    },
                  ),
              ],
            ),
          )
        : null;

    final Widget body;
    if (tables.isEmpty && _newAreas.isEmpty) {
      body = EmptyState(
        icon: Icons.table_restaurant_outlined,
        title: tr('Belum ada meja'),
        message: canAdd
            ? tr('Tambahkan meja agar pesanan makan di tempat bisa dicatat per meja. Setelah itu meja bisa ditata di Denah sesuai tata letak restoran.')
            : tr('Minta owner/manager menambahkan meja. Pesanan bawa pulang tetap bisa lewat tombol Takeaway.'),
        actionLabel: canAdd ? tr('Tambah meja') : null,
        actionIcon: Icons.add_rounded,
        onAction: canAdd ? () => _edit(context, null, false, areas, area: area) : null,
      );
    } else if (_floor) {
      final inArea = [for (final t in tables) if (t.area == area) t];
      body = Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: _editing ? AppColors.surface : AppColors.surfaceAlt,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: _editing ? AppColors.primary : AppColors.border, width: _editing ? 1.5 : 1),
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(19),
            child: inArea.isEmpty
                ? EmptyState(
                    icon: Icons.chair_alt_outlined,
                    title: tr('Area {0} masih kosong', [_areaLabel(area)]),
                    message: canAdd ? tr('Tambah meja ke area ini, lalu seret ke posisinya.') : null,
                    actionLabel: canAdd ? tr('Tambah meja') : null,
                    actionIcon: Icons.add_rounded,
                    onAction: canAdd ? () => _edit(context, null, false, areas, area: area) : null,
                  )
                : Stack(
                    children: [
                      Positioned.fill(
                        child: TableFloor(
                          areaKey: area,
                          tables: inArea,
                          visual: visual,
                          editing: _editing,
                          dimmed: (t) => !show(t),
                          onTap: tap,
                          onLongPress: _editing ? null : longPress,
                          onMoved: (t, p) => ref.read(tableRepositoryProvider).save(t.copyWith(x: p.dx, y: p.dy)),
                          onPlaceAll: (m) async {
                            final repo = ref.read(tableRepositoryProvider);
                            for (final t in inArea) {
                              final p = m[t.id];
                              if (p != null) await repo.save(t.copyWith(x: p.dx, y: p.dy));
                            }
                          },
                        ),
                      ),
                      if (!_editing)
                        Positioned(
                          right: 10,
                          bottom: 10,
                          child: Text(
                            tr('Cubit untuk perbesar'),
                            style: GoogleFonts.plusJakartaSans(fontSize: 11, color: AppColors.faint),
                          ),
                        ),
                    ],
                  ),
          ),
        ),
      );
    } else if (visible.isEmpty) {
      body = EmptyState(
        icon: Icons.filter_alt_off_outlined,
        title: tr('Tidak ada meja pada filter ini'),
        actionLabel: tr('Tampilkan semua meja'),
        actionIcon: Icons.select_all_rounded,
        onAction: () => setState(() => _filter = _Filter.all),
      );
    } else {
      body = GridView.builder(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 96),
        gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
          maxCrossAxisExtent: 190,
          // tinggi kartu ikut skala huruf HP agar isi tidak terpotong
          mainAxisExtent: 128 * textScaleOf(context),
          crossAxisSpacing: 10,
          mainAxisSpacing: 10,
        ),
        itemCount: visible.length,
        itemBuilder: (_, i) {
          final t = visible[i];
          final o = orderOf(t.id);
          final h = holdOf(t.id);
          final held = h == null ? null : allOrders.where((x) => x.id == h.id).firstOrNull;
          return Entrance(
            index: i,
            child: _TableCard(
              table: t,
              showArea: multiArea,
              order: o,
              hold: h,
              holdTotal: held?.total,
              bookings: bookingsOf(t.id),
              nowMs: nowMs,
              clock: clock,
              onTap: () => tap(t),
              onLongPress: () => longPress(t),
            ),
          );
        },
      );
    }

    // ---- bilah mode atur denah
    final editBar = Container(
      margin: const EdgeInsets.fromLTRB(16, 4, 16, 10),
      padding: const EdgeInsets.fromLTRB(14, 10, 10, 10),
      decoration: BoxDecoration(color: AppColors.primarySoft, borderRadius: BorderRadius.circular(16)),
      child: Wrap(
        spacing: 8,
        runSpacing: 8,
        crossAxisAlignment: WrapCrossAlignment.center,
        alignment: WrapAlignment.spaceBetween,
        children: [
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.open_with_rounded, size: 20, color: AppColors.primary),
                const SizedBox(width: 10),
                Flexible(
                  child: Text(
                    tr('Seret meja ke posisinya. Ketuk meja untuk mengubah nama, kursi, bentuk atau area.'),
                    style: GoogleFonts.plusJakartaSans(fontSize: 12.5, fontWeight: FontWeight.w600, color: AppColors.primaryDeep),
                  ),
                ),
              ],
            ),
          ),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              if (canAdd)
                OutlinedButton.icon(
                  onPressed: () => _edit(context, null, false, areas, area: area),
                  icon: const Icon(Icons.add_rounded, size: 18),
                  label: Text(tr('Tambah meja')),
                ),
              OutlinedButton.icon(
                onPressed: () => _resetLayout([for (final t in tables) if (t.area == area) t]),
                icon: const Icon(Icons.auto_awesome_mosaic_outlined, size: 18),
                label: Text(tr('Susun otomatis')),
              ),
              FilledButton.icon(
                onPressed: () => setState(() {
                  _editing = false;
                  _newAreas.removeWhere((a) => tables.any((t) => t.area == a));
                }),
                icon: const Icon(Icons.check_rounded, size: 18),
                label: Text(tr('Selesai')),
              ),
            ],
          ),
        ],
      ),
    );

    final toolbar = Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
      child: Row(
        children: [
          viewToggle,
          if (_floor && canEdit && tables.isNotEmpty)
            Expanded(
              child: Align(
                alignment: Alignment.centerRight,
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: TextButton.icon(
              onPressed: () {
                HapticFeedback.lightImpact();
                setState(() {
                  _editing = true;
                  _filter = _Filter.all;
                });
              },
              icon: const Icon(Icons.edit_location_alt_outlined, size: 18),
              label: Text(tr('Atur denah')),
                  ),
                ),
              ),
            ),
        ],
      ),
    );

    final hint = (!_editing && tables.isNotEmpty)
        ? Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
            child: Text(
              tr('Ketuk meja untuk memesan • tekan lama untuk pindah meja & pilihan lain'),
              maxLines: 2,
              style: GoogleFonts.plusJakartaSans(fontSize: 12, color: AppColors.muted),
            ),
          )
        : null;

    return PopScope(
      canPop: !_editing,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _editing) setState(() => _editing = false);
      },
      child: Scaffold(
        appBar: RmsAppBar(
          title: Text(_editing ? tr('Atur denah') : tr('Meja')),
          pageActions: _editing
              ? const []
              : [
                  if (canReserve)
                    PageAction(
                      icon: Icons.event_available_outlined,
                      label: tr('Reservasi'),
                      shortLabel: tr('Booking'),
                      onPressed: () =>
                          Navigator.push(context, MaterialPageRoute(builder: (_) => const ReservationsPage())),
                    ),
                  PageAction(
                    icon: Icons.shopping_bag_outlined,
                    label: tr('Takeaway'),
                    primary: true,
                    onPressed: () => openPos(),
                  ),
                ],
        ),
        // denah: tombol tambah ada di mode atur agar tidak menutupi meja di pojok kanan bawah
        floatingActionButton: canAdd && !_floor && tables.isNotEmpty
            ? FloatingActionButton.extended(
                onPressed: () => _edit(context, null, false, areas, area: area),
                icon: const Icon(Icons.add),
                label: Text(tr('Tambah meja')),
              )
            : null,
        body: LayoutBuilder(
          builder: (context, c) {
            final wide = c.maxWidth >= 1000;
            final main = Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (tables.isNotEmpty) ...[
                  if (_editing) editBar else ...[
                    toolbar,
                    Padding(padding: const EdgeInsets.fromLTRB(16, 0, 16, 10), child: filters),
                  ],
                  ?areaBar,
                  ?hint,
                ],
                // takeaway aktif: satu baris yang bisa digeser (banyak takeaway tidak mendorong meja)
                if (!wide && !_editing && takeaways.isNotEmpty)
                  SizedBox(
                    height: 56,
                    child: ListView.separated(
                      scrollDirection: Axis.horizontal,
                      padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
                      itemCount: takeaways.length,
                      separatorBuilder: (_, _) => const SizedBox(width: 8),
                      itemBuilder: (_, k) {
                        final o = takeaways[k];
                        return Center(
                          child: ActionChip(
                            avatar: const Icon(Icons.shopping_bag_outlined, size: 18),
                            label: Text('${o.customerName ?? o.number} • ${rupiah.format(o.total)}'),
                            onPressed: () => openPos(order: o),
                          ),
                        );
                      },
                    ),
                  ),
                Expanded(child: body),
              ],
            );
            if (!wide || _editing) return main;
            return Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: main),
                SizedBox(
                  width: 340,
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(0, 12, 12, 88),
                    children: [
                      SectionCard(
                        title: tr('Takeaway aktif'),
                        child: takeaways.isEmpty
                            ? EmptyState(icon: Icons.shopping_bag_outlined, title: tr('Tidak ada takeaway'))
                            : Column(
                                children: [
                                  for (final o in takeaways)
                                    InkWell(
                                      borderRadius: BorderRadius.circular(10),
                                      onTap: () => openPos(order: o),
                                      child: Padding(
                                        padding: const EdgeInsets.symmetric(vertical: 8),
                                        child: Row(
                                          children: [
                                            Expanded(
                                              child: Text(
                                                o.customerName == null ? o.number : '${o.customerName} · ${o.number}',
                                                style: GoogleFonts.plusJakartaSans(fontSize: 14, fontWeight: FontWeight.w600),
                                              ),
                                            ),
                                            Text(
                                              rupiah.format(o.total),
                                              style: GoogleFonts.plusJakartaSans(
                                                fontSize: 13.5,
                                                fontWeight: FontWeight.w700,
                                                color: AppColors.primary,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                      ),
                      const SizedBox(height: 12),
                      SectionCard(
                        title: tr('Booking hari ini'),
                        child: todayBookings.isEmpty
                            ? EmptyState(icon: Icons.event_available_outlined, title: tr('Tidak ada booking'))
                            : Column(
                                children: [
                                  for (final r in todayBookings)
                                    Padding(
                                      padding: const EdgeInsets.symmetric(vertical: 7),
                                      child: Row(
                                        children: [
                                          StatusPill(
                                            clock(r.at),
                                            tone: nowMs > r.at + 15 * 60000 ? Tone.danger : Tone.info,
                                          ),
                                          const SizedBox(width: 10),
                                          Expanded(
                                            child: Column(
                                              crossAxisAlignment: CrossAxisAlignment.start,
                                              children: [
                                                Text(
                                                  r.name,
                                                  maxLines: 1,
                                                  overflow: TextOverflow.ellipsis,
                                                  style: GoogleFonts.plusJakartaSans(
                                                    fontSize: 14,
                                                    fontWeight: FontWeight.w600,
                                                  ),
                                                ),
                                                Text(
                                                  tableNames[r.tableId] ?? tr('Belum pilih meja'),
                                                  style: GoogleFonts.plusJakartaSans(
                                                    fontSize: 12.5,
                                                    color: AppColors.muted,
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                ],
                              ),
                      ),
                    ],
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  /// Hapus posisi semua meja di area -> disusun ulang otomatis (lalu disimpan lagi oleh denah).
  Future<void> _resetLayout(List<DiningTable> inArea) async {
    final repo = ref.read(tableRepositoryProvider);
    for (final t in inArea) {
      await repo.save(
        DiningTable(id: t.id, name: t.name, capacity: t.capacity, area: t.area, shape: t.shape),
      );
    }
    HapticFeedback.mediumImpact();
  }

  /// Tekan lama: pilihan sesuai keadaan meja.
  Future<void> _actions(
    DiningTable t, {
    required Order? order,
    required TableHold? hold,
    required List<Reservation> bookings,
    required String Function(int) clock,
    required void Function({DiningTable? table, Order? order}) openPos,
    required bool canMove,
    required bool canEdit,
    required List<DiningTable> freeTables,
    required List<String> areas,
  }) async {
    HapticFeedback.mediumImpact();
    final status = order != null
        ? tr('Terisi • {0} • {1}', [order.number, rupiah.format(order.total)])
        : hold != null
        ? tr('Sudah dibayar ({0}) • pelanggan masih di meja', [hold.orderNumber])
        : tr('Kosong • {0} kursi', [t.capacity]);
    final a = await showChoiceSheet<String>(
      context: context,
      title: tr('Meja {0}', [t.name]),
      subtitle: [
        status,
        if (bookings.isNotEmpty) 'Booking: ${bookings.map((r) => '${clock(r.at)} ${r.name}').join(', ')}',
      ].join('\n'),
      choices: [
        if (order != null)
          SheetChoice(value: 'open', icon: Icons.receipt_long_outlined, label: tr('Buka pesanan'))
        else
          SheetChoice(
            value: 'new',
            icon: Icons.add_shopping_cart_rounded,
            label: hold != null ? tr('Tambah pesanan') : tr('Buat pesanan'),
          ),
        if (order != null && canMove)
          SheetChoice(
            value: 'move',
            icon: Icons.swap_horiz_rounded,
            label: tr('Pindah meja'),
            subtitle: freeTables.isEmpty ? tr('Tidak ada meja kosong') : tr('Pesanan ikut pindah ke meja kosong'),
            enabled: freeTables.isNotEmpty,
          ),
        if (hold != null)
          SheetChoice(value: 'free', icon: Icons.event_seat_outlined, label: tr('Kosongkan meja')),
        if (canEdit)
          SheetChoice(
            value: 'edit',
            icon: Icons.edit_outlined,
            label: tr('Ubah meja'),
            subtitle: tr('Nama, jumlah kursi, bentuk, area'),
          ),
      ],
    );
    if (!mounted) return;
    switch (a) {
      case 'open':
        openPos(table: t, order: order);
      case 'new':
        openPos(table: t);
      case 'free':
        await ref.read(tableHoldRepositoryProvider).save(hold!.release());
      case 'move':
        await _move(order!, t, freeTables);
      case 'edit':
        await _edit(context, t, order != null || hold != null, areas);
    }
  }

  Future<void> _move(Order order, DiningTable from, List<DiningTable> free) async {
    final multi = free.map((t) => t.area).toSet().length > 1;
    final to = await showChoiceSheet<DiningTable>(
      context: context,
      title: tr('Pindah dari meja {0}', [from.name]),
      subtitle: tr('Pilih meja kosong. Pesanan {0} beserta isinya ikut pindah.', [order.number]),
      choices: [
        for (final t in free)
          SheetChoice(
            value: t,
            icon: Icons.table_restaurant_outlined,
            label: tr('Meja {0}', [t.name]),
            subtitle: [if (multi) _areaLabel(t.area), tr('{0} kursi', [t.capacity])].join(' • '),
          ),
      ],
    );
    if (to == null || !mounted) return;
    await ref.read(orderRepositoryProvider).save(order.copyWith(tableId: to.id));
    HapticFeedback.mediumImpact();
    _toast(tr('Pesanan {0} dipindah ke meja {1}', [order.number, to.name]));
  }

  /// Tambah / ubah meja (lembar bawah dengan pratinjau gambar meja).
  Future<void> _edit(
    BuildContext context,
    DiningTable? existing,
    bool occupied,
    List<String> areas, {
    String? area,
  }) async {
    final all = ref.read(tablesProvider).value ?? const <DiningTable>[];
    String suggest() {
      var n = 0;
      for (final t in all) {
        final m = RegExp(r'(\d+)$').firstMatch(t.name);
        if (m != null) n = n > int.parse(m.group(1)!) ? n : int.parse(m.group(1)!);
      }
      return 'T${n + 1}';
    }

    final name = TextEditingController(text: existing?.name ?? suggest());
    final areaCtl = TextEditingController(text: existing?.area ?? area ?? '');
    var cap = existing?.capacity ?? 4;
    var shape = existing?.shape ?? TableShape.auto;
    String? error;
    final canDelete = existing != null && (ref.read(appUserProvider).value?.can('tables.delete') ?? false);

    final result = await showAppSheet<String>(
      context: context,
      title: existing == null ? tr('Meja baru') : tr('Ubah meja {0}', [existing.name]),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, set) {
          final preview = DiningTable(id: 'preview', name: name.text.trim().isEmpty ? '?' : name.text.trim(), capacity: cap, shape: shape);
          return Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(
                height: 150,
                alignment: Alignment.center,
                decoration: BoxDecoration(color: AppColors.surfaceAlt, borderRadius: BorderRadius.circular(16)),
                child: FittedBox(
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: TableArt(
                      table: preview,
                      visual: TableVisual(state: TableState.free, sub: tr('{0} kursi', [cap])),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              TextField(
                controller: name,
                autofocus: existing == null,
                textCapitalization: TextCapitalization.characters,
                onChanged: (_) => set(() => error = null),
                decoration: InputDecoration(labelText: tr('Nama meja'), hintText: tr('mis. T1, A3, VIP 1'), errorText: error),
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  Expanded(
                    child: Text(tr('Jumlah kursi'), style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.w700)),
                  ),
                  IconButton.filledTonal(
                    tooltip: tr('Kurangi kursi'),
                    onPressed: cap > 1 ? () => set(() => cap--) : null,
                    icon: const Icon(Icons.remove_rounded),
                  ),
                  SizedBox(
                    width: 44,
                    child: Text(
                      '$cap',
                      textAlign: TextAlign.center,
                      style: GoogleFonts.plusJakartaSans(fontSize: 20, fontWeight: FontWeight.w800),
                    ),
                  ),
                  IconButton.filledTonal(
                    tooltip: tr('Tambah kursi'),
                    onPressed: cap < 24 ? () => set(() => cap++) : null,
                    icon: const Icon(Icons.add_rounded),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              Text(tr('Bentuk'), style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.w700)),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final (s, label, icon) in [
                    (TableShape.auto, tr('Otomatis'), Icons.auto_awesome_outlined),
                    (TableShape.round, 'Bulat', Icons.circle_outlined),
                    (TableShape.square, 'Kotak', Icons.crop_square_rounded),
                    (TableShape.rect, tr('Panjang'), Icons.crop_16_9_rounded),
                  ])
                    ChoiceChip(
                      avatar: Icon(icon, size: 18),
                      showCheckmark: false, // ikon bentuk sudah jadi penanda; centang menimpa ikon
                      label: Text(label),
                      selected: shape == s,
                      onSelected: (_) => set(() => shape = s),
                    ),
                ],
              ),
              const SizedBox(height: 14),
              TextField(
                controller: areaCtl,
                textCapitalization: TextCapitalization.words,
                decoration: InputDecoration(
                  labelText: tr('Area (opsional)'),
                  hintText: tr('mis. Indoor, Teras, Lantai 2'),
                ),
                onChanged: (_) => set(() {}),
              ),
              if (areas.any((a) => a.isNotEmpty)) ...[
                const SizedBox(height: 8),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final a in areas)
                      ChoiceChip(
                        label: Text(_areaLabel(a)),
                        selected: areaCtl.text.trim() == a,
                        onSelected: (_) => set(() => areaCtl.text = a),
                      ),
                  ],
                ),
              ],
              const SizedBox(height: 20),
              Row(
                children: [
                  if (canDelete)
                    TextButton.icon(
                      style: TextButton.styleFrom(foregroundColor: AppColors.danger),
                      onPressed: occupied ? null : () => Navigator.pop(ctx, 'delete'),
                      icon: const Icon(Icons.delete_outline_rounded),
                      label: Text(occupied ? tr('Meja terisi') : tr('Hapus')),
                    ),
                  const Spacer(),
                  FilledButton.icon(
                    onPressed: () {
                      final n = name.text.trim();
                      final dup = all.any((t) => t.id != existing?.id && t.name.toLowerCase() == n.toLowerCase());
                      if (n.isEmpty || dup) {
                        set(() => error = n.isEmpty ? tr('Nama meja wajib diisi') : tr('Nama {0} sudah dipakai meja lain', [n]));
                        return;
                      }
                      Navigator.pop(ctx, 'save');
                    },
                    icon: const Icon(Icons.check_rounded),
                    label: Text(tr('Simpan')),
                  ),
                ],
              ),
            ],
          );
        },
      ),
    );
    final n = name.text.trim();
    final a = areaCtl.text.trim();
    disposeAfterClose([name, areaCtl]);
    if (!mounted) return;
    final repo = ref.read(tableRepositoryProvider);
    if (result == 'delete' && existing != null) {
      final ok = await showAppDialog<bool>(
        context: this.context,
        builder: (c) => AlertDialog(
          title: Text(tr('Hapus meja {0}?', [existing.name])),
          content: Text(tr('Riwayat pesanan lama tetap tersimpan. Meja ini hilang dari denah.')),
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
      if (ok == true) {
        await repo.remove(existing.id);
        _toast(tr('Meja {0} dihapus', [existing.name]));
      }
      return;
    }
    if (result != 'save') return;
    final base = existing ?? DiningTable(id: const Uuid().v4(), name: n);
    // pindah area -> posisi lama tidak berlaku, ditata otomatis di area baru
    final moved = existing != null && existing.area != a;
    await repo.save(
      moved
          ? DiningTable(id: base.id, name: n, capacity: cap, area: a, shape: shape)
          : base.copyWith(name: n, capacity: cap, area: a, shape: shape),
    );
    if (!mounted) return;
    if (existing == null && a != _area) setState(() => _area = a);
    _newAreas.remove(a);
  }

  Future<void> _holdSheet(
    BuildContext context,
    DiningTable t,
    TableHold h,
    void Function({DiningTable? table, Order? order}) openPos,
  ) async {
    final a = await showChoiceSheet<String>(
      context: context,
      title: tr('Meja {0}', [t.name]),
      subtitle: tr('Sudah dibayar ({0}) • pelanggan masih di meja', [h.orderNumber]),
      choices: [
        SheetChoice(value: 'add', icon: Icons.add_shopping_cart, label: tr('Tambah pesanan')),
        SheetChoice(
          value: 'free',
          icon: Icons.event_seat_outlined,
          label: tr('Kosongkan meja'),
          subtitle: tr('Pelanggan sudah pergi, meja siap dipakai lagi'),
        ),
      ],
    );
    if (a == 'add') openPos(table: t);
    if (a == 'free') await ref.read(tableHoldRepositoryProvider).save(h.release());
  }
}

class _TableCard extends StatelessWidget {
  const _TableCard({
    required this.table,
    required this.order,
    this.showArea = false,
    this.hold,
    this.holdTotal,
    required this.bookings,
    required this.nowMs,
    required this.clock,
    required this.onTap,
    this.onLongPress,
  });
  final DiningTable table;
  final bool showArea;
  final Order? order;
  final TableHold? hold;
  final int? holdTotal;
  final List<Reservation> bookings;
  final int nowMs;
  final String Function(int) clock;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;

  @override
  Widget build(BuildContext context) {
    final o = order;
    final busy = o != null || hold != null;
    final hasBooking = bookings.isNotEmpty;
    final overdue = hasBooking && nowMs > bookings.first.at + 15 * 60000;
    final soon = bookings.any((r) => r.at - nowMs <= 60 * 60000 && r.endAt > nowMs);
    final minutes = o != null ? ((nowMs - o.createdAt) / 60000).floor().clamp(0, 99999) : 0;
    final bookingLabel = bookings.length == 1
        ? '${clock(bookings.first.at)} · ${bookings.first.name}'
        : bookings.map((r) => clock(r.at)).join(', ');

    // warna per status: kosong putih, terisi hitam, sudah bayar sage, booking maroon muda
    final (Color bg, Color fg, Color sub, Color line) = o != null
        ? (AppColors.ink, AppColors.bg, AppColors.onInkMuted, AppColors.ink)
        : hold != null
        ? (AppColors.sageSoft, AppColors.sageInk, AppColors.sageInk, AppColors.sageSoft)
        : hasBooking
        ? (
            AppColors.primarySoft,
            AppColors.primaryDeep,
            AppColors.primary,
            soon || overdue ? AppColors.primary : AppColors.primarySoft,
          )
        : (AppColors.surface, AppColors.ink, AppColors.faint, AppColors.border);

    final state = o != null
        ? tr('Terisi')
        : hold != null
        ? tr('Sudah bayar')
        : hasBooking
        ? (overdue ? tr('Booking terlambat') : tr('Booking'))
        : tr('Kosong');
    final detail = o != null
        ? tr('{0} mnt · {1}', [minutes, rupiah.format(o.total)])
        : hold != null
        ? rupiah.format(holdTotal ?? 0)
        : hasBooking
        ? bookingLabel
        : tr('Siap dipakai');

    return Pressable(
      onTap: onTap,
      onLongPress: onLongPress,
      child: Semantics(
        button: true,
        label: '${table.name}, $state',
        child: AnimatedContainer(
          duration: Motion.base,
          curve: Motion.curve,
          padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: line, width: soon || overdue ? 2 : 1),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Text(
                      table.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 20,
                        fontWeight: FontWeight.w800,
                        letterSpacing: -0.5,
                        color: fg,
                      ),
                    ),
                  ),
                  Text(
                    tr('{0} kursi', [table.capacity]),
                    style: GoogleFonts.plusJakartaSans(fontSize: 11, fontWeight: FontWeight.w700, color: sub),
                  ),
                ],
              ),
              if (showArea)
                Text(
                  _areaLabel(table.area),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.plusJakartaSans(fontSize: 11, fontWeight: FontWeight.w600, color: sub),
                ),
              const Spacer(),
              Row(
                children: [
                  if (o != null && minutes >= 45) ...[
                    const PulseDot(color: Color(0xFFE59AA6), size: 6),
                    const SizedBox(width: 2),
                  ],
                  Expanded(
                    child: Text(
                      state,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.plusJakartaSans(fontSize: 12.5, fontWeight: FontWeight.w800, color: fg),
                    ),
                  ),
                  if (hasBooking && busy) Icon(Icons.event_available_rounded, size: 16, color: sub),
                ],
              ),
              const SizedBox(height: 2),
              Text(
                detail,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: GoogleFonts.plusJakartaSans(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: sub,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
