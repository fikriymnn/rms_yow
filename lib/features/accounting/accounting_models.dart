/// Data akuntansi dari server (`/accounting`). Buku besar hanya ada di server.
library;

import 'package:intl/intl.dart';
import 'package:rms_yow/core/l10n/l10n.dart';

int _i(Object? v) => (v as num?)?.toInt() ?? 0;

Map<String, String> get kAccTypeLabels => {
  'asset': tr('Aset'),
  'liability': tr('Liabilitas'),
  'equity': tr('Ekuitas'),
  'revenue': tr('Pendapatan'),
  'cogs': tr('Beban Pokok Penjualan'),
  'expense': tr('Beban'),
  'other_income': tr('Pendapatan Lainnya'),
  'other_expense': tr('Beban Lainnya'),
};

/// Saldo normal debit?
bool isDebitType(String t) => const {'asset', 'cogs', 'expense', 'other_expense'}.contains(t);
bool isBalanceSheetType(String t) => const {'asset', 'liability', 'equity'}.contains(t);

class AccSettings {
  AccSettings.fromJson(Map<String, dynamic> m)
    : startDate = m['start_date'] as String?,
      serviceMode = m['service_mode'] as String? ?? 'employee',
      postedAt = _i(m['posted_at']),
      hasClosed = m['has_closed'] as bool? ?? false,
      journalApproval = m['journal_approval'] as bool? ?? false,
      pro = m['pro'] as bool? ?? true,
      modules = {for (final x in (m['modules'] as List? ?? const [])) x as String};
  final String? startDate;
  /// Modul Akuntansi lengkap aktif (utang-piutang, rekonsiliasi bank, aset, anggaran, departemen, persetujuan).
  final bool pro;
  /// Modul operasional aktif yang memengaruhi isi Akuntansi (inventory, purchasing, payroll, ...).
  final Set<String> modules;
  bool has(String module) => modules.contains(module);
  final String serviceMode; // employee | revenue
  final bool journalApproval; // jurnal manual selain owner menunggu persetujuan
  final int postedAt;
  final bool hasClosed;
  bool get started => startDate != null;
}

class AccAccount {
  AccAccount.fromJson(Map<String, dynamic> m)
    : id = m['id'] as String,
      code = m['code'] as String? ?? '',
      name = m['name'] as String? ?? '',
      type = m['type'] as String? ?? 'asset',
      isCash = m['is_cash'] as bool? ?? false,
      system = m['system'] as bool? ?? false,
      active = m['active'] as bool? ?? true,
      balance = _i(m['balance']),
      used = m['used'] as bool? ?? false;
  final String id;
  final String code;
  final String name;
  final String type;
  final bool isCash;
  final bool system;
  final bool active;
  final int balance;
  final bool used;

  String get label => '$code  $name';
}

class AccMappingItem {
  AccMappingItem.fromJson(Map<String, dynamic> m)
    : key = m['key'] as String,
      label = m['label'] as String? ?? '',
      accountId = m['account_id'] as String?;
  final String key;
  final String label;
  final String? accountId;
}

class JournalLine {
  JournalLine.fromJson(Map<String, dynamic> m)
    : accountId = m['account_id'] as String? ?? '',
      code = m['code'] as String? ?? '',
      name = m['name'] as String? ?? '',
      debit = _i(m['debit']),
      credit = _i(m['credit']),
      memo = m['memo'] as String? ?? '',
      departmentId = m['department_id'] as String?;
  final String accountId;
  final String code;
  final String name;
  final int debit;
  final int credit;
  final String memo;
  final String? departmentId;
}

Map<String, String> get kJournalKindLabels => {
  'auto': tr('Otomatis'),
  'manual': tr('Manual'),
  'opening': tr('Saldo awal'),
  'reversal': tr('Koreksi'),
  'settlement': tr('Pencairan'),
};

class Journal {
  Journal.fromJson(Map<String, dynamic> m)
    : id = m['id'] as String,
      number = m['number'] as String? ?? '',
      date = m['date'] as String? ?? '',
      outletId = m['outlet_id'] as String?,
      outletName = m['outlet_name'] as String? ?? '',
      kind = m['kind'] as String? ?? 'auto',
      source = m['source'] as String?,
      memo = m['memo'] as String? ?? '',
      status = m['status'] as String? ?? 'posted',
      total = _i(m['total']),
      createdByName = m['created_by_name'] as String? ?? '',
      lines = [
        for (final l in (m['lines'] as List? ?? const []))
          JournalLine.fromJson(Map<String, dynamic>.from(l as Map)),
      ];
  final String id;
  final String number;
  final String date;
  final String? outletId;
  final String outletName;
  final String kind;
  final String? source;
  final String memo;
  final String status;
  final int total;
  final String createdByName;
  final List<JournalLine> lines;

  bool get pending => status == 'pending';
  bool get editable => (kind == 'manual' || kind == 'opening') && status == 'posted';
}

class ReportRow {
  ReportRow.fromJson(Map<String, dynamic> m)
    : accountId = m['account_id'] as String? ?? '',
      code = m['code'] as String? ?? '',
      name = m['name'] as String? ?? '',
      type = m['type'] as String? ?? '',
      amount = _i(m['amount']),
      compare = (m['compare'] as num?)?.toInt();
  final String accountId;
  final String code;
  final String name;
  final String type;
  final int amount;
  final int? compare;
}

class ReportSection {
  ReportSection.fromJson(Map<String, dynamic> m)
    : key = m['key'] as String? ?? '',
      title = m['title'] as String? ?? '',
      rows = [
        for (final r in (m['rows'] as List? ?? const [])) ReportRow.fromJson(Map<String, dynamic>.from(r as Map)),
      ],
      total = _i(m['total']),
      compareTotal = (m['compare_total'] as num?)?.toInt();
  final String key;
  final String title;
  final List<ReportRow> rows;
  final int total;
  final int? compareTotal;
}

class ProfitLoss {
  ProfitLoss.fromJson(Map<String, dynamic> m)
    : sections = [
        for (final s in (m['sections'] as List? ?? const []))
          ReportSection.fromJson(Map<String, dynamic>.from(s as Map)),
      ],
      grossProfit = _i(m['gross_profit']),
      operatingProfit = _i(m['operating_profit']),
      netProfit = _i(m['net_profit']),
      compareNet = (m['compare_net'] as num?)?.toInt(),
      compareFrom = m['compare_from'] as String?,
      compareTo = m['compare_to'] as String?;
  final List<ReportSection> sections;
  final int grossProfit;
  final int operatingProfit;
  final int netProfit;
  final int? compareNet;
  final String? compareFrom;
  final String? compareTo;

  ReportSection? section(String key) => sections.where((s) => s.key == key).firstOrNull;
}

class BalanceSheet {
  BalanceSheet.fromJson(Map<String, dynamic> m)
    : assets = ReportSection.fromJson(Map<String, dynamic>.from(m['assets'] as Map)),
      liabilities = ReportSection.fromJson(Map<String, dynamic>.from(m['liabilities'] as Map)),
      equity = ReportSection.fromJson(Map<String, dynamic>.from(m['equity'] as Map)),
      currentEarnings = _i(m['current_earnings']),
      totalAssets = _i(m['total_assets']),
      totalLiabilitiesEquity = _i(m['total_liabilities_equity']),
      balanced = m['balanced'] as bool? ?? true;
  final ReportSection assets;
  final ReportSection liabilities;
  final ReportSection equity;
  final int currentEarnings;
  final int totalAssets;
  final int totalLiabilitiesEquity;
  final bool balanced;
}

class TrialRow {
  TrialRow.fromJson(Map<String, dynamic> m)
    : accountId = m['account_id'] as String? ?? '',
      code = m['code'] as String? ?? '',
      name = m['name'] as String? ?? '',
      type = m['type'] as String? ?? '',
      opening = _i(m['opening']),
      debit = _i(m['debit']),
      credit = _i(m['credit']),
      closing = _i(m['closing']);
  final String accountId;
  final String code;
  final String name;
  final String type;
  final int opening; // debit - kredit
  final int debit;
  final int credit;
  final int closing;
}

class TrialBalance {
  TrialBalance.fromJson(Map<String, dynamic> m)
    : rows = [
        for (final r in (m['rows'] as List? ?? const [])) TrialRow.fromJson(Map<String, dynamic>.from(r as Map)),
      ],
      totalDebit = _i(m['total_debit']),
      totalCredit = _i(m['total_credit']);
  final List<TrialRow> rows;
  final int totalDebit;
  final int totalCredit;
}

class LedgerRow {
  LedgerRow.fromJson(Map<String, dynamic> m)
    : date = m['date'] as String? ?? '',
      journalId = m['journal_id'] as String? ?? '',
      number = m['number'] as String? ?? '',
      memo = m['memo'] as String? ?? '',
      debit = _i(m['debit']),
      credit = _i(m['credit']),
      balance = _i(m['balance']);
  final String date;
  final String journalId;
  final String number;
  final String memo;
  final int debit;
  final int credit;
  final int balance;
}

class Ledger {
  Ledger.fromJson(Map<String, dynamic> m)
    : account = AccAccount.fromJson(Map<String, dynamic>.from(m['account'] as Map)),
      opening = _i(m['opening']),
      closing = _i(m['closing']),
      rows = [
        for (final r in (m['rows'] as List? ?? const [])) LedgerRow.fromJson(Map<String, dynamic>.from(r as Map)),
      ];
  final AccAccount account;
  final int opening;
  final int closing;
  final List<LedgerRow> rows;
}

class AccPeriod {
  AccPeriod.fromJson(Map<String, dynamic> m)
    : month = m['month'] as String? ?? '',
      closed = m['closed'] as bool? ?? false;
  final String month;
  final bool closed;
}

String accIso(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

/// "2026-11" -> "November 2026"
String accMonthTitle(String ym) {
  final p = ym.split('-');
  if (p.length < 2) return ym;
  final y = int.tryParse(p[0]), m = int.tryParse(p[1]);
  if (y == null || m == null) return ym;
  return DateFormat('MMMM y').format(DateTime(y, m)); // ikut bahasa aplikasi
}

/// "2026-11-03" -> "3 Nov 2026"
String accDate(String iso) {
  final d = DateTime.tryParse(iso);
  if (d == null) return iso;
  return DateFormat('d MMM y').format(d); // ikut bahasa aplikasi
}

// ---------------------------------------------------------------- tahap 2: pajak, PPh 21, arus kas

class TaxRow {
  TaxRow.fromJson(Map<String, dynamic> m)
    : name = m['name'] as String? ?? '',
      outletName = m['outlet_name'] as String? ?? '',
      orders = _i(m['orders']),
      base = _i(m['base']),
      tax = _i(m['tax']),
      refunded = _i(m['refunded']),
      net = _i(m['net']);
  final String name;
  final String outletName;
  final int orders;
  final int base;
  final int tax;
  final int refunded;
  final int net;
}

class TaxAccountRow {
  TaxAccountRow.fromJson(Map<String, dynamic> m)
    : code = m['code'] as String? ?? '',
      name = m['name'] as String? ?? '',
      opening = _i(m['opening']),
      accrued = _i(m['accrued']),
      paid = _i(m['paid']),
      closing = _i(m['closing']);
  final String code;
  final String name;
  final int opening;
  final int accrued;
  final int paid;
  final int closing;
}

class TaxReport {
  TaxReport.fromJson(Map<String, dynamic> m)
    : month = m['month'] as String? ?? '',
      rows = [for (final r in (m['rows'] as List? ?? const [])) TaxRow.fromJson(Map<String, dynamic>.from(r as Map))],
      totalBase = _i(m['total_base']),
      totalTax = _i(m['total_tax']),
      accounts = [
        for (final r in (m['accounts'] as List? ?? const [])) TaxAccountRow.fromJson(Map<String, dynamic>.from(r as Map)),
      ];
  final String month;
  final List<TaxRow> rows;
  final int totalBase;
  final int totalTax;
  final List<TaxAccountRow> accounts;
}

class Pph21Row {
  Pph21Row.fromJson(Map<String, dynamic> m)
    : userName = m['user_name'] as String? ?? '',
      position = m['position'] as String? ?? '',
      outletName = m['outlet_name'] as String? ?? '',
      period = m['period'] as String? ?? '',
      gross = _i(m['gross']),
      pph21 = _i(m['pph21']),
      net = _i(m['net']);
  final String userName;
  final String position;
  final String outletName;
  final String period;
  final int gross;
  final int pph21;
  final int net;
}

class Pph21Report {
  Pph21Report.fromJson(Map<String, dynamic> m)
    : month = m['month'] as String? ?? '',
      rows = [for (final r in (m['rows'] as List? ?? const [])) Pph21Row.fromJson(Map<String, dynamic>.from(r as Map))],
      totalGross = _i(m['total_gross']),
      totalPph21 = _i(m['total_pph21']),
      paid = _i(m['paid']),
      outstanding = _i(m['outstanding']);
  final String month;
  final List<Pph21Row> rows;
  final int totalGross;
  final int totalPph21;
  final int paid;
  final int outstanding;
}

class FlowRow {
  FlowRow.fromJson(Map<String, dynamic> m)
    : accountId = m['account_id'] as String? ?? '',
      code = m['code'] as String? ?? '',
      name = m['name'] as String? ?? '',
      amount = _i(m['amount']);
  final String accountId;
  final String code;
  final String name;
  final int amount;
}

class FlowSection {
  FlowSection.fromJson(Map<String, dynamic> m)
    : title = m['title'] as String? ?? '',
      rows = [for (final r in (m['rows'] as List? ?? const [])) FlowRow.fromJson(Map<String, dynamic>.from(r as Map))],
      total = _i(m['total']);
  final String title;
  final List<FlowRow> rows;
  final int total;
}

class CashAccountRow {
  CashAccountRow.fromJson(Map<String, dynamic> m)
    : accountId = m['account_id'] as String? ?? '',
      code = m['code'] as String? ?? '',
      name = m['name'] as String? ?? '',
      opening = _i(m['opening']),
      closing = _i(m['closing']);
  final String accountId;
  final String code;
  final String name;
  final int opening;
  final int closing;
}

class CashFlow {
  CashFlow.fromJson(Map<String, dynamic> m)
    : opening = _i(m['opening']),
      sections = [
        for (final s in (m['sections'] as List? ?? const [])) FlowSection.fromJson(Map<String, dynamic>.from(s as Map)),
      ],
      netChange = _i(m['net_change']),
      closing = _i(m['closing']),
      accounts = [
        for (final r in (m['accounts'] as List? ?? const [])) CashAccountRow.fromJson(Map<String, dynamic>.from(r as Map)),
      ];
  final int opening;
  final List<FlowSection> sections;
  final int netChange;
  final int closing;
  final List<CashAccountRow> accounts;
}

// ---------------------------------------------------------------- tahap 4

class AccDepartment {
  AccDepartment.fromJson(Map<String, dynamic> m)
    : id = m['id'] as String,
      name = m['name'] as String? ?? '',
      active = m['active'] as bool? ?? true;
  final String id;
  final String name;
  final bool active;
}

class AccAsset {
  AccAsset.fromJson(Map<String, dynamic> m)
    : id = m['id'] as String,
      name = m['name'] as String? ?? '',
      category = m['category'] as String? ?? '',
      outletId = m['outlet_id'] as String?,
      departmentId = m['department_id'] as String?,
      acquiredDate = m['acquired_date'] as String? ?? '',
      cost = _i(m['cost']),
      salvage = _i(m['salvage']),
      lifeMonths = _i(m['life_months']),
      paidAccountId = m['paid_account_id'] as String?,
      openingAccum = _i(m['opening_accum']),
      status = m['status'] as String? ?? 'active',
      disposedDate = m['disposed_date'] as String?,
      disposalAmount = _i(m['disposal_amount']),
      note = m['note'] as String? ?? '',
      monthly = _i(m['monthly']),
      accumulated = _i(m['accumulated']),
      bookValue = _i(m['book_value']),
      monthsLeft = _i(m['months_left']);
  final String id;
  final String name;
  final String category;
  final String? outletId;
  final String? departmentId;
  final String acquiredDate;
  final int cost;
  final int salvage;
  final int lifeMonths;
  final String? paidAccountId;
  final int openingAccum;
  final String status;
  final String? disposedDate;
  final int disposalAmount;
  final String note;
  final int monthly;
  final int accumulated;
  final int bookValue;
  final int monthsLeft;
  bool get disposed => status == 'disposed';
}

/// Kategori aset bawaan + umur ekonomis (bulan), mengikuti kelompok penyusutan pajak yang umum.
const kAssetCategories = <(String, int)>[
  ('Peralatan dapur', 48),
  ('Furnitur', 48),
  ('Elektronik & komputer', 48),
  ('Mesin kopi / mesin besar', 96),
  ('Kendaraan', 96),
  ('Renovasi / bangunan', 240),
];

class BudgetRow {
  BudgetRow.fromJson(Map<String, dynamic> m)
    : accountId = m['account_id'] as String,
      code = m['code'] as String? ?? '',
      name = m['name'] as String? ?? '',
      type = m['type'] as String? ?? '',
      budget = [for (final v in (m['budget'] as List? ?? const [])) _i(v)],
      actual = [for (final v in (m['actual'] as List? ?? const [])) _i(v)];
  final String accountId;
  final String code;
  final String name;
  final String type;
  final List<int> budget;
  final List<int> actual;
}

class BudgetReport {
  BudgetReport.fromJson(Map<String, dynamic> m)
    : year = _i(m['year']),
      rows = [for (final r in (m['rows'] as List? ?? const [])) BudgetRow.fromJson(Map<String, dynamic>.from(r as Map))];
  final int year;
  final List<BudgetRow> rows;
}

class AccAuditItem {
  AccAuditItem.fromJson(Map<String, dynamic> m)
    : at = _i(m['at']),
      userName = m['user_name'] as String? ?? '',
      action = m['action'] as String? ?? '',
      ref = m['ref'] as String? ?? '',
      detail = m['detail'] as String? ?? '';
  final int at;
  final String userName;
  final String action;
  final String ref;
  final String detail;
}

Map<String, String> get kAuditLabels => {
  'journal.create': tr('Mencatat jurnal'),
  'journal.pending': tr('Mengajukan jurnal'),
  'journal.approve': tr('Menyetujui jurnal'),
  'journal.reject': tr('Menolak jurnal'),
  'journal.void': tr('Membatalkan jurnal'),
  'opening': tr('Mengubah saldo awal'),
  'settings': tr('Mengubah pengaturan'),
  'mappings': tr('Mengubah pemetaan'),
  'period.close': tr('Menutup buku'),
  'period.open': tr('Membuka buku'),
  'account.create': tr('Menambah akun'),
  'account.update': tr('Mengubah akun'),
  'account.activate': tr('Mengaktifkan akun'),
  'account.deactivate': tr('Menonaktifkan akun'),
  'asset.create': tr('Menambah aset'),
  'asset.update': tr('Mengubah aset'),
  'asset.dispose': tr('Melepas aset'),
  'asset.delete': tr('Menghapus aset'),
  'budget': tr('Mengubah anggaran'),
  'department': tr('Mengubah departemen'),
  'supplier.pay': tr('Membayar supplier'),
  'settlement': tr('Mencatat pencairan'),
};
