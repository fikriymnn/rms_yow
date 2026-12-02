import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api/api_client.dart';
import '../../core/api/api_exception.dart';
import '../../core/form_dialog.dart';
import 'package:rms_yow/core/l10n/l10n.dart';

final _pinRe = RegExp(r'^\d{4,6}$');

/// Manager/owner mengatur PIN absensi karyawan.
/// Mengembalikan pesan untuk ditampilkan, atau null bila dibatalkan.
Future<String?> promptSetPin(
  BuildContext context,
  WidgetRef ref, {
  required String userId,
  required String name,
}) async {
  final r = await formDialog(
    context,
    tr('PIN absensi {0}', [name]),
    [tr('PIN baru (4–6 angka)')],
    obscure: {0},
    digits: {0},
    okLabel: tr('Simpan'),
    hint: tr('PIN dipakai karyawan saat absen di tablet bersama.'),
  );
  if (r == null) return null;
  if (!_pinRe.hasMatch(r[0])) return tr('PIN harus 4–6 angka');
  try {
    await ref
        .read(apiClientProvider)
        .request(
          'PUT',
          '/attendance/pin/$userId',
          dataBuilder: () => {'pin': r[0]},
        );
    return tr('PIN {0} disimpan', [name]);
  } catch (e) {
    return errorText(e);
  }
}

/// Karyawan mengatur PIN sendiri (butuh password akun).
Future<String?> promptSetMyPin(BuildContext context, WidgetRef ref) async {
  final r = await formDialog(
    context,
    tr('PIN absensi saya'),
    [tr('Password akun'), tr('PIN baru (4–6 angka)')],
    digits: {1},
    obscure: {0, 1},
    okLabel: tr('Simpan'),
    hint: tr('PIN dipakai saat absen di tablet bersama.'),
  );
  if (r == null) return null;
  if (r[0].isEmpty) return tr('Password wajib diisi');
  if (!_pinRe.hasMatch(r[1])) return tr('PIN harus 4–6 angka');
  try {
    await ref
        .read(apiClientProvider)
        .request(
          'PUT',
          '/attendance/pin/me',
          dataBuilder: () => {'password': r[0], 'pin': r[1]},
        );
    return tr('PIN absensi disimpan');
  } catch (e) {
    return errorText(e);
  }
}
