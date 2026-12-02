import 'package:intl/intl.dart';

import '../orders/order_models.dart';
import 'printer_settings.dart';
import 'package:rms_yow/core/l10n/l10n.dart';

class RLine {
  const RLine(this.text, {this.bold = false});
  final String text;
  final bool bold;
}

final _num = NumberFormat.decimalPattern('id_ID');
String _n(int v) => _num.format(v);

// karakter non-ASCII diganti '?', printer thermal umumnya tidak mendukungnya
String _ascii(String t) =>
    String.fromCharCodes(t.runes.map((r) => r < 128 ? r : 63));

String _spaces(int n) => n <= 0 ? '' : ' ' * n;

List<String> _wrap(String text, int width) {
  final lines = <String>[];
  var cur = '';
  for (final word in text.split(' ')) {
    if (word.isEmpty) continue;
    var rest = word;
    while (rest.length > width) {
      if (cur.isNotEmpty) {
        lines.add(cur);
        cur = '';
      }
      lines.add(rest.substring(0, width));
      rest = rest.substring(width);
    }
    if (cur.isEmpty) {
      cur = rest;
    } else if (cur.length + 1 + rest.length <= width) {
      cur = '$cur $rest';
    } else {
      lines.add(cur);
      cur = rest;
    }
  }
  if (cur.isNotEmpty) lines.add(cur);
  return lines;
}

String _lr(String l, String r, int w) {
  final max = w - r.length - 1;
  final left = (max > 0 && l.length > max) ? l.substring(0, max) : l;
  return left + _spaces(w - left.length - r.length) + r;
}

List<String> _centerWrap(String t, int w) => [
  for (final l in _wrap(t, w)) _spaces((w - l.length) ~/ 2) + l,
];

List<RLine> buildReceipt({
  required Order order,
  required PrinterSettings s,
  String? tableName,
  String? cashier,
  bool copy = false,
}) {
  final w = s.cols;
  final out = <RLine>[];
  void add(String t, {bool bold = false}) =>
      out.add(RLine(_ascii(t), bold: bold));
  void center(String t, {bool bold = false}) {
    for (final l in _centerWrap(t, w)) {
      add(l, bold: bold);
    }
  }

  final line = '-' * w;
  final d = DateTime.fromMillisecondsSinceEpoch(
    order.paidAt ?? order.createdAt,
  );
  final queue = order.queueNo;
  final hasQueue = queue != null && queue.isNotEmpty;
  final type = hasQueue || (order.customerName != null && order.tableId == null && order.type == OrderType.dineIn)
      ? (order.type == OrderType.takeaway ? tr('Takeaway') : tr('Makan di sini'))
      : order.type == OrderType.takeaway
      ? 'Takeaway'
      : 'Dine-in ${tableName ?? ''}'.trim();

  center(s.shopName, bold: true);
  if (s.shopAddress.trim().isNotEmpty) center(s.shopAddress);
  if (s.shopPhone.trim().isNotEmpty) center('Telp. ${s.shopPhone}');
  add(line);
  if (hasQueue) {
    center(tr('NOMOR ANTRIAN'), bold: true);
    center('>>> $queue <<<', bold: true);
    add(line);
  } else if (order.customerName != null && order.tableId == null) {
    center(tr('ATAS NAMA'), bold: true);
    center('>>> ${order.customerName} <<<', bold: true);
    add(line);
  }
  add('No   : ${order.number}');
  add(tr('Tgl  : {0}', [DateFormat('dd/MM/yy HH:mm').format(d)]));
  add(tr('Tipe : {0}', [type]));
  if (order.source.isOnline) add('${order.source.label}: ${order.externalNo ?? '-'}');
  if (cashier != null && cashier.isNotEmpty) add(tr('Kasir: {0}', [cashier]));
  add(line);

  for (final it in order.items) {
    for (final l in _wrap(it.name, w)) {
      add(l);
    }
    add(_lr('  ${it.qty} x ${_n(it.price)}', _n(it.total), w));
    if (it.note.isNotEmpty) {
      for (final l in _wrap('* ${it.note}', w - 2)) {
        add('  $l');
      }
    }
  }
  add(line);

  add(_lr('Subtotal', _n(order.subtotal), w));
  if (order.discount > 0) add(_lr(tr('Diskon'), '-${_n(order.discount)}', w));
  for (final a in order.appliedCharges) {
    if (a.amount > 0) add(_lr(a.line.label, _n(a.amount), w));
  }
  add(_lr('TOTAL', _n(order.total), w), bold: true);
  if (order.payMethod != null) {
    add(
      _lr(
        tr('Bayar ({0})', [order.payMethod!.label.toUpperCase()]),
        _n(order.paidAmount),
        w,
      ),
    );
    if (order.payMethod == PayMethod.cash && order.paidAmount > order.total) {
      add(_lr(tr('Kembali'), _n(order.paidAmount - order.total), w));
    }
  }
  add(line);
  if (order.status == OrderStatus.refunded)
    center('*** REFUND ***', bold: true);
  if (copy) center('*** SALINAN ***', bold: true);
  if (s.footer.trim().isNotEmpty) center(s.footer);
  return out;
}

/// Struk dapur: nomor antrian / meja dan item beserta catatan, tanpa harga.
/// [items]: hanya item ini (mis. tambahan saat Open Bill); null = semua item order.
/// [addition]: tandai sebagai pesanan tambahan.
List<RLine> buildKitchenSlip({
  required Order order,
  required PrinterSettings s,
  String? cashier,
  String? tableName,
  List<OrderItem>? items,
  bool addition = false,
}) {
  final list = items ?? order.items;
  final w = s.cols;
  final out = <RLine>[];
  void add(String t, {bool bold = false}) =>
      out.add(RLine(_ascii(t), bold: bold));
  void center(String t, {bool bold = false}) {
    for (final l in _centerWrap(t, w)) {
      add(l, bold: bold);
    }
  }

  final line = '-' * w;
  final queue = order.queueNo;
  final d = DateTime.fromMillisecondsSinceEpoch(
    order.paidAt ?? order.createdAt,
  );

  final hasQueue = queue != null && queue.isNotEmpty;
  center(tr('*** DAPUR ***'), bold: true);
  if (addition) center(tr('+ PESANAN TAMBAHAN +'), bold: true);
  final byName = !hasQueue && order.customerName != null && order.tableId == null;
  if (hasQueue || byName) {
    center(hasQueue ? tr('NOMOR ANTRIAN') : tr('ATAS NAMA'), bold: true);
    center('>>> ${hasQueue ? queue : order.customerName} <<<', bold: true);
    if (order.source.isOnline) {
      center('${order.source.label.toUpperCase()} ${order.externalNo ?? ''}'.trim(), bold: true);
    } else if (order.type == OrderType.takeaway) {
      center('TAKEAWAY', bold: true);
    }
  } else if (order.source.isOnline) {
    center('${order.source.label.toUpperCase()} ${order.externalNo ?? ''}'.trim(), bold: true);
  } else if (order.type == OrderType.takeaway) {
    center('TAKEAWAY', bold: true);
  } else if (tableName != null && tableName.isNotEmpty) {
    center(tr('MEJA {0}', [tableName]), bold: true);
  }
  add(line);
  add('No   : ${order.number}');
  add(tr('Jam  : {0}', [DateFormat('dd/MM/yy HH:mm').format(addition ? DateTime.now() : d)]));
  if (cashier != null && cashier.isNotEmpty) add(tr('Kasir: {0}', [cashier]));
  add(line);
  for (final it in list) {
    for (final l in _wrap('${it.qty} x ${it.name}', w)) {
      add(l, bold: true);
    }
    if (it.note.isNotEmpty) {
      for (final l in _wrap('* ${it.note}', w - 2)) {
        add('  $l');
      }
    }
  }
  add(line);
  add(tr('Total item: {0}', [list.fold<int>(0, (s, i) => s + i.qty)]));
  return out;
}

/// Struk uji: penggaris angka untuk memeriksa lebar kolom.
List<RLine> testLines(PrinterSettings s) {
  final w = s.cols;
  final ruler = List.generate(w, (i) => '${(i + 1) % 10}').join();
  return [
    for (final l in _centerWrap(tr('TES CETAK'), w)) RLine(l, bold: true),
    for (final l in _centerWrap(s.shopName, w)) RLine(_ascii(l)),
    if (s.shopAddress.trim().isNotEmpty)
      for (final l in _centerWrap(s.shopAddress, w)) RLine(_ascii(l)),
    if (s.shopPhone.trim().isNotEmpty)
      for (final l in _centerWrap('Telp. ${s.shopPhone}', w)) RLine(_ascii(l)),
    RLine('-' * w),
    RLine(ruler),
    RLine('-' * w),
    RLine(_lr(tr('Contoh item'), '10.000', w)),
    RLine(_lr('TOTAL', '10.000', w), bold: true),
    RLine(tr('Lebar: {0} karakter', [w])),
    if (s.footer.trim().isNotEmpty)
      for (final l in _centerWrap(s.footer, w)) RLine(_ascii(l)),
  ];
}
