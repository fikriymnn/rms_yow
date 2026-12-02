import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api/api_client.dart';
import 'accounting_models.dart';

Map<String, dynamic> _m(Object? v) => Map<String, dynamic>.from(v as Map);

/// Panggilan server modul Akuntansi (`/accounting`). Laporan dihitung server (buku besar hanya di server).
class AccountingApi {
  AccountingApi(this._api);
  final ApiClient _api;

  Map<String, dynamic> _range(String from, String to, String? outletId) => {
    'date_from': from,
    'date_to': to,
    'outlet_id': ?outletId,
  };

  Future<AccSettings> settings() async => AccSettings.fromJson(_m(await _api.get('/accounting/settings')));

  Future<AccSettings> saveSettings({
    required String startDate,
    required String serviceMode,
    bool journalApproval = false,
  }) async => AccSettings.fromJson(
    _m(
      await _api.put(
        '/accounting/settings',
        data: {'start_date': startDate, 'service_mode': serviceMode, 'journal_approval': journalApproval},
      ),
    ),
  );

  /// [outletId] kosong = gabungan (owner); [at] = saldo sampai tanggal itu (kosong = semua).
  Future<List<AccAccount>> accounts({String? outletId, String? at}) async => [
    for (final a in await _api.get('/accounting/accounts', query: {'outlet_id': ?outletId, 'at': ?at}) as List)
      AccAccount.fromJson(_m(a)),
  ];

  Future<void> saveAccount({String? id, required String code, required String name, required String type, bool isCash = false}) {
    final body = {'code': code, 'name': name, 'type': type, 'is_cash': isCash};
    return id == null ? _api.post('/accounting/accounts', data: body) : _api.put('/accounting/accounts/$id', data: body);
  }

  Future<void> setAccountActive(String id, bool active) =>
      _api.request('POST', '/accounting/accounts/$id/active', query: {'active': active});

  Future<List<AccMappingItem>> mappings() async => [
    for (final a in await _api.get('/accounting/mappings') as List) AccMappingItem.fromJson(_m(a)),
  ];

  Future<void> saveMappings(Map<String, String> m) => _api.put('/accounting/mappings', data: {'mappings': m});

  Future<List<Journal>> journals(
    String from,
    String to, {
    String? outletId,
    String? kind,
    String? q,
    String status = 'posted',
  }) async => [
    for (final j in await _api.get(
          '/accounting/journals',
          query: {
            ..._range(from, to, outletId),
            'kind': ?kind,
            if (q != null && q.isNotEmpty) 'q': q,
            'status': status,
          },
        ) as List)
      Journal.fromJson(_m(j)),
  ];

  Future<Journal> journal(String id) async => Journal.fromJson(_m(await _api.get('/accounting/journals/$id')));

  Future<Journal> createJournal({
    required String date,
    String? outletId,
    required String memo,
    required List<({String accountId, int debit, int credit, String memo, String? departmentId})> lines,
  }) async => Journal.fromJson(
    _m(
      await _api.post(
        '/accounting/journals',
        data: {
          'date': date,
          'outlet_id': outletId,
          'memo': memo,
          'lines': [
            for (final l in lines)
              {
                'account_id': l.accountId,
                'debit': l.debit,
                'credit': l.credit,
                'memo': l.memo,
                'department_id': l.departmentId,
              },
          ],
        },
      ),
    ),
  );

  Future<void> voidJournal(String id) => _api.post('/accounting/journals/$id/void');

  Future<Journal?> opening() async {
    final r = await _api.get('/accounting/opening');
    return r == null ? null : Journal.fromJson(_m(r));
  }

  Future<void> saveOpening(List<({String accountId, int debit, int credit})> lines) => _api.put(
    '/accounting/opening',
    data: {
      'lines': [for (final l in lines) {'account_id': l.accountId, 'debit': l.debit, 'credit': l.credit}],
    },
  );

  Future<List<AccPeriod>> periods() async => [
    for (final p in await _api.get('/accounting/periods') as List) AccPeriod.fromJson(_m(p)),
  ];

  Future<void> setPeriod(String month, {required bool close}) =>
      _api.post('/accounting/periods/${close ? 'close' : 'open'}', data: {'month': month});

  Future<ProfitLoss> profitLoss(String from, String to, {String? outletId, String? departmentId}) async =>
      ProfitLoss.fromJson(
        _m(
          await _api.get(
            '/accounting/reports/profit-loss',
            query: {..._range(from, to, outletId), 'compare': true, 'department_id': ?departmentId},
          ),
        ),
      );

  Future<void> decideJournal(String id, bool approve) =>
      _api.post('/accounting/journals/$id/${approve ? 'approve' : 'reject'}');

  Future<List<AccDepartment>> departments() async => [
    for (final d in await _api.get('/accounting/departments') as List) AccDepartment.fromJson(_m(d)),
  ];

  Future<void> saveDepartment(String? id, String name, bool active) => id == null
      ? _api.post('/accounting/departments', data: {'name': name, 'active': active})
      : _api.put('/accounting/departments/$id', data: {'name': name, 'active': active});

  Future<List<AccAsset>> assets({String? outletId}) async => [
    for (final a in await _api.get('/accounting/assets', query: {'outlet_id': ?outletId}) as List) AccAsset.fromJson(_m(a)),
  ];

  Future<void> saveAsset(String? id, Map<String, dynamic> body) =>
      id == null ? _api.post('/accounting/assets', data: body) : _api.put('/accounting/assets/$id', data: body);

  Future<void> disposeAsset(String id, {required String date, int amount = 0, String? accountId, String note = ''}) =>
      _api.post('/accounting/assets/$id/dispose', data: {'date': date, 'amount': amount, 'account_id': accountId, 'note': note});

  Future<void> deleteAsset(String id) => _api.request('DELETE', '/accounting/assets/$id');

  Future<BudgetReport> budget(int year, {String? outletId}) async => BudgetReport.fromJson(
    _m(await _api.get('/accounting/budget', query: {'year': year, 'outlet_id': ?outletId})),
  );

  Future<void> saveBudget(String accountId, int year, List<int> amounts, {String? outletId}) => _api.put(
    '/accounting/budget',
    data: {'account_id': accountId, 'year': year, 'amounts': amounts, 'outlet_id': outletId},
  );

  Future<List<AccAuditItem>> audit() async => [
    for (final a in await _api.get('/accounting/audit') as List) AccAuditItem.fromJson(_m(a)),
  ];

  Future<BalanceSheet> balanceSheet(String at, {String? outletId}) async => BalanceSheet.fromJson(
    _m(await _api.get('/accounting/reports/balance-sheet', query: {'at': at, 'outlet_id': ?outletId})),
  );

  Future<TrialBalance> trialBalance(String from, String to, {String? outletId}) async => TrialBalance.fromJson(
    _m(await _api.get('/accounting/reports/trial-balance', query: _range(from, to, outletId))),
  );

  Future<TaxReport> taxReport(String month, {String? outletId}) async => TaxReport.fromJson(
    _m(await _api.get('/accounting/reports/tax', query: {'month': month, 'outlet_id': ?outletId})),
  );

  Future<Pph21Report> pph21(String month, {String? outletId}) async => Pph21Report.fromJson(
    _m(await _api.get('/accounting/reports/pph21', query: {'month': month, 'outlet_id': ?outletId})),
  );

  Future<CashFlow> cashFlow(String from, String to, {String? outletId}) async => CashFlow.fromJson(
    _m(await _api.get('/accounting/reports/cash-flow', query: _range(from, to, outletId))),
  );

  Future<Ledger> ledger(String accountId, String from, String to, {String? outletId}) async => Ledger.fromJson(
    _m(await _api.get('/accounting/reports/ledger/$accountId', query: _range(from, to, outletId))),
  );
}

final accountingApiProvider = Provider<AccountingApi>((ref) => AccountingApi(ref.read(apiClientProvider)));
