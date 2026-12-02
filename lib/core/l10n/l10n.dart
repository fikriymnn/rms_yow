import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../features/notifications/notification_service.dart';
import '../db/meta_db.dart';
import 'en.dart';

/// Bahasa tampilan aplikasi (per perangkat). Data di server/database tidak ikut diterjemahkan.
enum AppLang {
  id('Bahasa Indonesia', 'id_ID'),
  en('English', 'en_US');

  const AppLang(this.label, this.intl);
  final String label;
  final String intl;

  Locale get locale => this == AppLang.en ? const Locale('en', 'US') : const Locale('id', 'ID');
}

AppLang _current = AppLang.id;

/// Bahasa aktif (dibaca [tr] di mana saja, termasuk di luar widget).
AppLang get currentLang => _current;

/// Terjemahkan teks UI. Kuncinya teks bahasa Indonesia; `{0}`, `{1}`, ... diisi [args].
/// Teks yang belum ada di kamus tetap tampil dalam bahasa Indonesia.
///
/// ```dart
/// Text(tr('Simpan'))                       // "Save"
/// Text(tr('Meja {0}', [t.name]))           // "Table T1"
/// ```
String tr(String id, [List<Object?> args = const []]) {
  var s = _current == AppLang.en ? (kEn[id] ?? id) : id;
  for (var i = 0; i < args.length; i++) {
    s = s.replaceAll('{$i}', '${args[i]}');
  }
  return s;
}

/// Pilih teks per bahasa langsung (untuk kalimat dengan tata bahasa yang berbeda).
String trBoth(String id, String en) => _current == AppLang.en ? en : id;

void applyLang(AppLang l) {
  _current = l;
  Intl.defaultLocale = l.intl; // tanggal & angka ikut bahasa ("Wed, 2 Dec" / "Rab, 2 Des")
}

const _prefKey = 'app_lang';

/// Bahasa tersimpan di perangkat; belum pernah dipilih = Bahasa Indonesia (pengguna lama tidak tiba-tiba
/// berganti bahasa walau HP-nya berbahasa Inggris). Ganti di Akun → Bahasa / Language.
AppLang langFromPref(Map<String, dynamic>? m) =>
    AppLang.values.asNameMap()[m?['lang'] as String?] ?? AppLang.id;

class LangNotifier extends Notifier<AppLang> {
  @override
  AppLang build() => _current;

  Future<void> set(AppLang l) async {
    if (l == state) return;
    applyLang(l);
    state = l;
    await ref.read(metaDbProvider).putMeta(_prefKey, {'lang': l.name});
    // push berikutnya dikirim server dalam bahasa ini
    unawaited(ref.read(notificationServiceProvider).syncVoice().catchError((_) {}));
    // bangun ulang seluruh tampilan (termasuk widget const & halaman di bawah navigator)
    WidgetsBinding.instance.addPostFrameCallback((_) => WidgetsBinding.instance.reassembleApplication());
  }
}

final langProvider = NotifierProvider<LangNotifier, AppLang>(LangNotifier.new);

/// Muat bahasa tersimpan sebelum tampilan pertama (dipanggil di main).
Future<void> loadLang(ProviderContainer c) async {
  try {
    applyLang(langFromPref(await c.read(metaDbProvider).getMeta(_prefKey)));
  } catch (_) {
    applyLang(AppLang.id);
  }
}

/// Nama role untuk tampilan. Role bawaan yang namanya belum diganti owner diterjemahkan dari key-nya;
/// nama buatan owner ditampilkan apa adanya. Database tidak berubah.
String localRoleName(String key, [String name = '']) {
  const defaults = {
    'owner': ('Owner', 'Owner', {'Owner', 'Pemilik'}),
    'manager': ('Manager', 'Manager', {'Manager'}),
    'cashier': ('Kasir', 'Cashier', {'Kasir', 'Cashier'}),
    'waiter': ('Pelayan', 'Waiter', {'Waiter', 'Pelayan'}),
    'kitchen': ('Dapur', 'Kitchen', {'Kitchen', 'Dapur'}),
    'warehouse': ('Gudang', 'Warehouse', {'Gudang', 'Warehouse'}),
    'kiosk': ('Absen bersama', 'Shared kiosk', {'Absen bersama', 'Shared kiosk'}),
    'head_chef': ('Kepala dapur', 'Head Chef', {'Head Chef', 'Kepala dapur'}),
    'supervisor': ('Supervisor', 'Supervisor', {'Supervisor'}),
    'purchasing': ('Purchasing', 'Purchasing', {'Purchasing', 'Pembelian'}),
  };
  final d = defaults[key];
  if (d == null) return name.isNotEmpty ? name : key;
  if (name.isNotEmpty && !d.$3.contains(name)) return name; // sudah diganti owner
  return _current == AppLang.en ? d.$2 : d.$1;
}

/// Nama hari Senin..Minggu sesuai bahasa aplikasi (2024-01-01 = Senin).
List<String> get weekdayNames => [for (var i = 0; i < 7; i++) DateFormat('EEEE').format(DateTime(2024, 1, 1 + i))];

/// Nama hari singkat Sen..Min / Mon..Sun sesuai bahasa aplikasi.
List<String> get weekdayShortNames => [for (var i = 0; i < 7; i++) DateFormat('E').format(DateTime(2024, 1, 1 + i))];
