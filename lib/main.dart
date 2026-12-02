import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/date_symbol_data_local.dart';

import 'app.dart';
import 'core/l10n/l10n.dart';
import 'features/notifications/push_background.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  GoogleFonts.config.allowRuntimeFetching = false;
  // data nama bulan/hari untuk DateFormat (mis. "21 Nov 2026" / "Rab, 2 Des")
  await initializeDateFormatting('id_ID');
  await initializeDateFormatting('en_US');
  // bahasa tampilan per perangkat (Akun → Bahasa) dimuat sebelum layar pertama; ini juga
  // mengatur Intl.defaultLocale sehingga semua DateFormat tanpa locale ikut bahasa itu
  final container = ProviderContainer();
  await loadLang(container);
  // push saat aplikasi tertutup: membacakan pengumuman pesanan (harus didaftarkan sebelum runApp)
  if (!kIsWeb) FirebaseMessaging.onBackgroundMessage(firebaseBackgroundHandler);
  runApp(UncontrolledProviderScope(container: container, child: const RmsApp()));
}
