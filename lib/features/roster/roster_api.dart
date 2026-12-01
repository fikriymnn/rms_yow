import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api/api_client.dart';
import 'roster_models.dart';

/// Panggilan server modul Jadwal kerja (`/roster`). Data selalu dari server (bukan sinkron lokal)
/// karena jadwal disusun owner/manager dan berlaku untuk absen.
class RosterApi {
  RosterApi(this._api);
  final ApiClient _api;

  Future<RosterMe> me() async =>
      RosterMe.fromJson(Map<String, dynamic>.from(await _api.get('/roster/me') as Map));

  Future<RosterMonth> month(String outletId, String month) async => RosterMonth.fromJson(
    Map<String, dynamic>.from(
      await _api.get('/roster/month', query: {'outlet_id': outletId, 'month': month}) as Map,
    ),
  );

  Future<RosterHours> hours(String outletId) async => RosterHours.fromJson(
    Map<String, dynamic>.from(await _api.get('/roster/hours/$outletId') as Map),
  );

  Future<List<ShiftPattern>> patterns(String outletId) async => [
    for (final p in await _api.get('/roster/patterns/$outletId') as List)
      ShiftPattern.fromJson(Map<String, dynamic>.from(p as Map)),
  ];

  Future<void> savePatterns(String outletId, List<ShiftPattern> list) =>
      _api.put('/roster/patterns/$outletId', data: {'patterns': [for (final p in list) p.toJson()]});

  /// sel: (userId atau null untuk shift terbuka, tanggal, patternId atau null = libur)
  Future<RosterMonth> setCells(
    String outletId,
    String month,
    List<({String? userId, String date, String? patternId})> cells,
  ) async => RosterMonth.fromJson(
    Map<String, dynamic>.from(
      await _api.put(
            '/roster/month/cells',
            data: {
              'outlet_id': outletId,
              'month': month,
              'cells': [
                for (final c in cells)
                  {'user_id': c.userId, 'date': c.date, 'pattern_id': c.patternId},
              ],
            },
          )
          as Map,
    ),
  );

  Future<int> copyPrevious(String outletId, String month, {String mode = 'weekday', bool overwrite = false}) async {
    final r = await _api.post(
      '/roster/month/copy-previous',
      data: {'outlet_id': outletId, 'month': month, 'mode': mode, 'overwrite': overwrite},
    ) as Map;
    return (r['copied'] as num?)?.toInt() ?? 0;
  }

  Future<RosterMonth> publish(String outletId, String month) async => RosterMonth.fromJson(
    Map<String, dynamic>.from(
      await _api.post('/roster/month/publish', data: {'outlet_id': outletId, 'month': month}) as Map,
    ),
  );

  Future<void> deleteShift(String id) => _api.request('DELETE', '/roster/shifts/$id');

  Future<List<RosterRequest>> outletRequests(String outletId) async => [
    for (final r in await _api.get('/roster/requests', query: {'outlet_id': outletId}) as List)
      RosterRequest.fromJson(Map<String, dynamic>.from(r as Map)),
  ];

  Future<void> createRequest({
    required String kind,
    required String shiftId,
    String? userId,
    String? peerId,
    String? peerShiftId,
    String reason = '',
    String? leaveType, // izin | sakit (khusus kind leave)
  }) => _api.post(
    '/roster/requests',
    data: {
      'kind': kind,
      'shift_id': shiftId,
      'user_id': ?userId,
      'peer_id': ?peerId,
      'peer_shift_id': ?peerShiftId,
      'reason': reason,
      'leave_type': ?leaveType,
    },
  );

  Future<void> respond(String id, bool accept, {String note = ''}) =>
      _api.post('/roster/requests/$id/respond', data: {'accept': accept, 'note': note});

  Future<void> cancel(String id) => _api.post('/roster/requests/$id/cancel');
}

final rosterApiProvider = Provider<RosterApi>((ref) => RosterApi(ref.read(apiClientProvider)));
