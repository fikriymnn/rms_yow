import 'package:flutter/services.dart';
import 'package:intl/intl.dart';

final rupiah = NumberFormat.currency(
  locale: 'id_ID',
  symbol: 'Rp\u00A0', // spasi tak terputus: "Rp" tidak terpisah dari angkanya saat teks turun baris
  decimalDigits: 0,
);

final _q = NumberFormat('#,##0.##', 'id_ID');

/// Untuk tampilan: 1.250,5
String qtyText(double v) => _q.format(v);

/// Untuk isi awal field input: 1250.5
String qtyPlain(double v) =>
    v == v.roundToDouble() ? v.toInt().toString() : v.toString();

/// Terima "1,5" atau "1.5". Jangan pakai pemisah ribuan.
double? parseNum(String s) => double.tryParse(s.trim().replaceAll(',', '.'));

final _thousands = NumberFormat('#,##0', 'id_ID');

/// "136400" -> "136.400" saat diketik (isian nominal Rupiah). Baca nilainya dengan [parseRupiah].
class ThousandsInputFormatter extends TextInputFormatter {
  const ThousandsInputFormatter();
  @override
  TextEditingValue formatEditUpdate(TextEditingValue oldValue, TextEditingValue newValue) {
    final digits = newValue.text.replaceAll(RegExp(r'[^0-9]'), '');
    if (digits.isEmpty) return const TextEditingValue();
    final text = _thousands.format(int.parse(digits));
    return TextEditingValue(text: text, selection: TextSelection.collapsed(offset: text.length));
  }
}

/// Angka dari isian berformat ribuan ("136.400" -> 136400).
int parseRupiah(String s) => int.tryParse(s.replaceAll(RegExp(r'[^0-9]'), '')) ?? 0;

/// Teks awal isian nominal berformat ribuan.
String rupiahInput(int v) => _thousands.format(v);
