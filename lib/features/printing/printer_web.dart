import 'printer_settings.dart';
import 'package:rms_yow/core/l10n/l10n.dart';

Future<List<({String name, String mac})>> pairedPrinters() async => [];

Future<void> printBytes(PrinterSettings s, List<int> bytes) async =>
    throw UnsupportedError(tr('Cetak langsung tidak didukung di web'));
