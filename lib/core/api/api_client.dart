import 'dart:async';
import 'dart:typed_data';

import 'package:dio/dio.dart';

import '../l10n/l10n.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../features/auth/auth_providers.dart';
import '../../features/client/client_providers.dart';
import 'api_exception.dart';

final apiClientProvider = Provider<ApiClient>((ref) => ApiClient(ref));

enum _Refresh { ok, rejected, unreachable, blocked }

const _kBlockedMsg = 'Langganan berakhir. Hubungi CS untuk perpanjangan.';

class ApiClient {
  ApiClient(this._ref);
  final Ref _ref;
  Dio? _dio;
  String? _dioBase;
  Completer<_Refresh>? _refreshing;

  Dio _dioFor(String base) {
    if (_dio == null || _dioBase != base) {
      _dioBase = base;
      _dio = Dio(
        BaseOptions(
          baseUrl: base,
          connectTimeout: const Duration(seconds: 8),
          receiveTimeout: const Duration(seconds: 30),
          validateStatus: (_) => true, // status error ditangani manual
        ),
      );
    }
    return _dio!;
  }

  Session _session() {
    final s = _ref.read(sessionProvider).value;
    if (s == null) throw ApiException(401, 'Belum login');
    return s;
  }

  Future<Response<dynamic>> _call(
    Session s,
    String method,
    String path,
    Map<String, dynamic>? query,
    Object? data,
    ResponseType? responseType,
  ) => _dioFor(s.baseUrl).request<dynamic>(
    path,
    queryParameters: query,
    data: data,
    options: Options(
      method: method,
      responseType: responseType,
      // server menerjemahkan pesan error / notifikasi sesuai bahasa perangkat
      headers: {'Authorization': 'Bearer ${s.accessToken}', 'Accept-Language': currentLang.name},
    ),
  );

  /// Jaringan putus -> DioException (dianggap offline). Status >= 400 -> ApiException.
  /// [dataBuilder] dipakai untuk FormData: dibuat ulang tiap percobaan (tidak bisa dikirim dua kali).
  Future<dynamic> request(
    String method,
    String path, {
    Map<String, dynamic>? query,
    Object? data,
    Object? Function()? dataBuilder,
    ResponseType? responseType,
  }) async {
    var s = _session();
    var res = await _call(
      s,
      method,
      path,
      query,
      dataBuilder?.call() ?? data,
      responseType,
    );
    if (res.statusCode == 401) {
      final r = await _refresh();
      if (r == _Refresh.unreachable) {
        throw DioException(
          requestOptions: res.requestOptions,
          type: DioExceptionType.connectionError,
        );
      }
      if (r == _Refresh.rejected) {
        throw ApiException(401, 'Sesi berakhir, silakan login ulang');
      }
      if (r == _Refresh.blocked) throw ApiException(402, _kBlockedMsg);
      s = _session();
      res = await _call(
        s,
        method,
        path,
        query,
        dataBuilder?.call() ?? data,
        responseType,
      );
    }
    final code = res.statusCode ?? 0;
    if (code == 402) {
      // langganan klien habis/ditangguhkan: aplikasi pindah ke layar "Hubungi CS"
      unawaited(_ref.read(clientProvider.notifier).onPaymentRequired());
    }
    if (code >= 400) throw ApiException(code, apiDetail(res.data, code));
    return res.data;
  }

  Future<Uint8List> getBytes(String path) async {
    final data = await request('GET', path, responseType: ResponseType.bytes);
    return Uint8List.fromList((data as List).cast<int>());
  }

  Future<dynamic> get(String path, {Map<String, dynamic>? query}) =>
      request('GET', path, query: query);
  Future<dynamic> post(String path, {Object? data}) =>
      request('POST', path, data: data);
  Future<dynamic> put(String path, {Object? data}) =>
      request('PUT', path, data: data);

  Future<_Refresh> _refresh() {
    final running = _refreshing;
    if (running != null) return running.future;
    final c = _refreshing = Completer<_Refresh>();
    () async {
      try {
        final s = _session();
        final res = await _dioFor(s.baseUrl).post<dynamic>(
          '/auth/refresh',
          data: {'refresh_token': s.refreshToken},
        );
        if (res.statusCode == 200) {
          final token = (res.data as Map)['access_token'] as String;
          await _ref.read(sessionProvider.notifier).updateAccessToken(token);
          c.complete(_Refresh.ok);
        } else if (res.statusCode == 402) {
          unawaited(_ref.read(clientProvider.notifier).onPaymentRequired());
          c.complete(_Refresh.blocked);
        } else if (res.statusCode == 401) {
          await _ref
              .read(sessionProvider.notifier)
              .expire(); // refresh token ditolak
          c.complete(_Refresh.rejected);
        } else {
          c.complete(_Refresh.unreachable);
        }
      } catch (_) {
        c.complete(_Refresh.unreachable); // offline: jangan keluarkan pengguna
      } finally {
        _refreshing = null;
      }
    }();
    return c.future;
  }
}
