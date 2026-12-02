import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api/api_exception.dart';
import '../../core/db/meta_db.dart';
import '../notifications/notification_service.dart';
import 'dart:async'; // di paling atas
import '../../core/api/api_client.dart';
import '../roles/role_models.dart';
import '../client/client_models.dart';
import '../client/client_providers.dart';
import '../../core/config/app_config.dart';
import 'package:rms_yow/core/l10n/l10n.dart';

enum AppRole {
  owner,
  manager,
  head_chef,
  cashier,
  waiter,
  kitchen,
  warehouse,

  /// Peran buatan owner. Hak aksesnya ada di AppUser.permissions.
  custom,
}

class AppUser {
  const AppUser({
    required this.uid,
    required this.name,
    required this.role,
    this.roleKey = '',
    this.roleName = '',
    this.permissions = const {},
    this.username = '',
    this.outletId,
    this.mustChangePassword = false,
  });
  final String uid;
  final String name;

  /// Hanya untuk peran bawaan; peran buatan owner = [AppRole.custom].
  /// Jangan dipakai memutuskan akses: pakai [can].
  final AppRole role;
  final String roleKey; // = roles.key di server
  final String roleName; // nama tampilan dari master role
  final Set<String> permissions; // izin efektif, mis. "menu.create"
  final String username;
  final String? outletId;
  final bool mustChangePassword;

  bool get isOwner => roleKey == 'owner';
  bool can(String permission) => permissions.contains(permission);
  bool canAny(Iterable<String> perms) => perms.any(permissions.contains);
  bool get canPay => can('orders.pay');
  String get roleLabel =>
      localRoleName(roleKey, roleName.isNotEmpty ? roleName : (kBuiltInRoleLabels[roleKey] ?? ''));

  /// Berubah bila himpunan izin berubah (memicu unduh ulang data sinkron).
  String get permSignature => (permissions.toList()..sort()).join(',');

  factory AppUser.fromJson(Map<String, dynamic> m) {
    final key = m['role'] as String? ?? '';
    return AppUser(
      uid: m['id'] as String,
      username: m['username'] as String? ?? '',
      name: m['name'] as String? ?? '-',
      role: AppRole.values.firstWhere(
        (r) => r.name == key,
        orElse: () => AppRole.custom,
      ),
      roleKey: key,
      roleName: m['role_name'] as String? ?? '',
      permissions: {
        for (final p in (m['permissions'] as List<dynamic>? ?? const []))
          p as String,
      },
      outletId: m['outlet_id'] as String?,
      mustChangePassword: m['must_change_password'] as bool? ?? false,
    );
  }

  Map<String, dynamic> toJson() => {
    'id': uid,
    'username': username,
    'name': name,
    'role': roleKey,
    'role_name': roleName,
    'permissions': permissions.toList()..sort(),
    'outlet_id': outletId,
    'must_change_password': mustChangePassword,
  };
}

class OutletInfo {
  const OutletInfo({
    required this.id,
    required this.name,
    this.lat,
    this.lng,
    this.radiusM = 100,
    this.serviceMode = 'restaurant',
  });
  final String id;
  final String name;
  final double? lat;
  final double? lng;
  final int radiusM;

  /// restaurant = pilih meja; foodcourt = bayar langsung dengan nomor antrian dari kasir.
  final String serviceMode;
  bool get isFoodcourt => serviceMode == 'foodcourt';

  bool sameAs(OutletInfo? o) =>
      o != null &&
      o.id == id &&
      o.name == name &&
      o.lat == lat &&
      o.lng == lng &&
      o.radiusM == radiusM &&
      o.serviceMode == serviceMode;

  factory OutletInfo.fromJson(Map<String, dynamic> m) => OutletInfo(
    id: m['id'] as String,
    name: m['name'] as String? ?? '',
    lat: (m['lat'] as num?)?.toDouble(),
    lng: (m['lng'] as num?)?.toDouble(),
    radiusM: (m['radius_m'] as num?)?.toInt() ?? 100,
    serviceMode: m['service_mode'] as String? ?? 'restaurant',
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'lat': lat,
    'lng': lng,
    'radius_m': radiusM,
    'service_mode': serviceMode,
  };
}

class Session {
  const Session({
    required this.baseUrl,
    required this.accessToken,
    required this.refreshToken,
    required this.user,
    this.outlet,
  });
  final String baseUrl;
  final String accessToken;
  final String refreshToken;
  final AppUser user;
  final OutletInfo? outlet;

  Session withAccessToken(String t) => Session(
    baseUrl: baseUrl,
    accessToken: t,
    refreshToken: refreshToken,
    user: user,
    outlet: outlet,
  );

  factory Session.fromJson(Map<String, dynamic> m) => Session(
    baseUrl: m['baseUrl'] as String,
    accessToken: m['accessToken'] as String,
    refreshToken: m['refreshToken'] as String,
    user: AppUser.fromJson(m['user'] as Map<String, dynamic>),
    outlet: m['outlet'] == null
        ? null
        : OutletInfo.fromJson(m['outlet'] as Map<String, dynamic>),
  );

  Map<String, dynamic> toJson() => {
    'baseUrl': baseUrl,
    'accessToken': accessToken,
    'refreshToken': refreshToken,
    'user': user.toJson(),
    'outlet': outlet?.toJson(),
  };

  Session withUser(AppUser u) => Session(
    baseUrl: baseUrl,
    accessToken: accessToken,
    refreshToken: refreshToken,
    user: u,
    outlet: outlet,
  );

  Session withOutlet(OutletInfo? o) => Session(
    baseUrl: baseUrl,
    accessToken: accessToken,
    refreshToken: refreshToken,
    user: user,
    outlet: o,
  );
}

/// Alamat server: diatur di core/config/app_config.dart (kApiUrl).
String defaultServerUrl() => kApiUrl;

String normalizeBaseUrl(String raw) {
  var s = raw.trim();
  if (s.isEmpty) return defaultServerUrl();
  if (!s.startsWith('http://') && !s.startsWith('https://')) s = 'http://$s';
  while (s.endsWith('/')) {
    s = s.substring(0, s.length - 1);
  }
  return s;
}

class SessionNotifier extends AsyncNotifier<Session?> {
  @override
  Future<Session?> build() async {
    final m = await ref.read(metaDbProvider).getMeta('session');
    if (m == null) return null;
    // Izin bisa berubah sejak sesi terakhir disimpan: segarkan di latar belakang.
    unawaited(
      Future<void>.delayed(const Duration(milliseconds: 500), refreshProfile),
    );
    return Session.fromJson(m);
  }

  /// Ambil ulang profil + izin dari server (owner bisa mengubah role kapan saja).
  /// Gagal/offline: pakai izin terakhir. Server tetap yang memutuskan.
  Future<void> refreshProfile() async {
    final cur = state.value;
    if (cur == null) return;
    try {
      final m =
          await ref.read(apiClientProvider).get('/auth/me')
              as Map<String, dynamic>;
      final u = AppUser.fromJson(m);
      final old = cur.user;
      final outlet = m['outlet'] == null
          ? null
          : OutletInfo.fromJson(m['outlet'] as Map<String, dynamic>);
      if (u.isOwner) await _refreshOwnerOutlet();
      // tema warna klien diganti owner di perangkat lain: terapkan di sini dalam <= 1 menit
      final mc = m['client'];
      if (mc is Map) {
        final info = ClientInfo.fromJson(Map<String, dynamic>.from(mc));
        if (info.theme != ref.read(clientProvider).value?.info.theme) {
          await ref.read(clientProvider.notifier).applyInfo(info);
        }
      }
      final userSame =
          u.permSignature == old.permSignature &&
          u.roleKey == old.roleKey &&
          u.roleName == old.roleName &&
          u.name == old.name;
      // outlet (tipe, lokasi, radius) bisa diubah owner kapan saja
      final outletSame = outlet == null || outlet.sameAs(cur.outlet);
      if (userSame && outletSame) return;
      var next = (state.value ?? cur).withUser(u);
      if (outlet != null) next = next.withOutlet(outlet);
      await ref.read(metaDbProvider).putMeta('session', next.toJson());
      state = AsyncData(next);
    } catch (_) {
      /* offline */
    }
  }

  /// Owner memilih outletnya sendiri: ambil data terbarunya dari daftar outlet.
  Future<void> _refreshOwnerOutlet() async {
    final cur = ref.read(ownerOutletProvider).value;
    if (cur == null) return;
    final list =
        await ref.read(apiClientProvider).get('/outlets') as List<dynamic>;
    for (final e in list) {
      final fresh = OutletInfo.fromJson(e as Map<String, dynamic>);
      if (fresh.id == cur.id && !fresh.sameAs(cur)) {
        await ref.read(ownerOutletProvider.notifier).select(fresh);
      }
    }
  }

  /// Login RMS di perangkat yang sudah diaktivasi untuk satu klien.
  Future<void> login({required String username, required String password}) async {
    final client = ref.read(clientProvider).value;
    if (client == null) {
      throw ApiException(null, tr('Perangkat belum diaktivasi untuk klien mana pun'));
    }
    final base = client.baseUrl;
    final dio = Dio(
      BaseOptions(
        headers: {'Accept-Language': currentLang.name},
        baseUrl: base,
        connectTimeout: const Duration(seconds: 8),
        receiveTimeout: const Duration(seconds: 20),
        validateStatus: (_) => true,
      ),
    );
    final Response<dynamic> res;
    try {
      res = await dio.post<dynamic>(
        '/auth/login',
        data: {'username': username.trim(), 'password': password},
        options: Options(headers: {'X-Device-Token': client.deviceToken}),
      );
    } on DioException {
      throw ApiException(
        null,
        tr('Tidak bisa terhubung ke server. Periksa jaringan lalu coba lagi.'),
      );
    }
    if (res.statusCode == 402) {
      await ref.read(clientProvider.notifier).onPaymentRequired();
    } else if (res.statusCode == 401) {
      // bisa jadi perangkat dicabut: status klien diperiksa ulang
      unawaited(ref.read(clientProvider.notifier).refreshStatus());
    }
    if (res.statusCode != 200) {
      throw ApiException(res.statusCode, apiDetail(res.data, res.statusCode));
    }
    final m = res.data as Map<String, dynamic>;
    final session = Session(
      baseUrl: base,
      accessToken: m['access_token'] as String,
      refreshToken: m['refresh_token'] as String,
      user: AppUser.fromJson(m['user'] as Map<String, dynamic>),
      outlet: m['outlet'] == null
          ? null
          : OutletInfo.fromJson(m['outlet'] as Map<String, dynamic>),
    );
    final meta = ref.read(metaDbProvider);
    final old = await meta.getMeta('server_url');
    if (old?['url'] != base) {
      await meta.removeMeta(
        'active_outlet',
      ); // outlet pilihan milik server lain
      ref.invalidate(ownerOutletProvider);
    }
    await meta.putMeta('server_url', {'url': base});
    await meta.putMeta('session', session.toJson());
    state = AsyncData(session);
  }

  Future<void> updateAccessToken(String token) async {
    final s = state.value;
    if (s == null) return;
    final n = s.withAccessToken(token);
    await ref.read(metaDbProvider).putMeta('session', n.toJson());
    state = AsyncData(n);
  }

  /// Sesi dihapus. Data di database outlet TIDAK dihapus (yang belum terkirim tetap aman).
  Future<void> expire() async {
    await ref.read(metaDbProvider).removeMeta('session');
    state = const AsyncData(null);
  }

  Future<void> logout() async {
    final s = state.value;
    await ref.read(notificationServiceProvider).unregister();
    if (s != null) {
      try {
        await Dio(
          BaseOptions(
            headers: {'Accept-Language': currentLang.name},
            baseUrl: s.baseUrl,
            connectTimeout: const Duration(seconds: 4),
            validateStatus: (_) => true,
          ),
        ).post<dynamic>(
          '/auth/logout',
          data: {'refresh_token': s.refreshToken},
        );
      } catch (_) {
        /* offline: tetap keluar */
      }
    }
    await expire();
  }
}

final sessionProvider = AsyncNotifierProvider<SessionNotifier, Session?>(
  SessionNotifier.new,
);

final appUserProvider = FutureProvider<AppUser?>((ref) async {
  final s = await ref.watch(sessionProvider.future);
  return s?.user;
});

/// Outlet pilihan owner (non-owner selalu outletnya sendiri).
class OwnerOutletNotifier extends AsyncNotifier<OutletInfo?> {
  @override
  Future<OutletInfo?> build() async {
    final m = await ref.read(metaDbProvider).getMeta('active_outlet');
    return m == null ? null : OutletInfo.fromJson(m);
  }

  Future<void> select(OutletInfo o) async {
    await ref.read(metaDbProvider).putMeta('active_outlet', o.toJson());
    state = AsyncData(o);
  }
}

final ownerOutletProvider =
    AsyncNotifierProvider<OwnerOutletNotifier, OutletInfo?>(
      OwnerOutletNotifier.new,
    );

final activeOutletProvider = Provider<OutletInfo?>((ref) {
  final s = ref.watch(sessionProvider).value;
  if (s == null) return null;
  if (s.user.isOwner) return ref.watch(ownerOutletProvider).value;
  return s.outlet;
});

final activeOutletIdProvider = Provider<String?>(
  (ref) => ref.watch(activeOutletProvider)?.id,
);
