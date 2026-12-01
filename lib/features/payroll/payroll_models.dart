/// Data penggajian dari server (/payroll). Nominal profil gaji hanya untuk pengelola.
library;

const kSchemeLabels = {
  'monthly': 'Gaji pokok bulanan',
  'daily': 'Harian (dari absensi)',
  'monthly_daily': 'Gaji pokok + harian',
};

int _i(Object? v) => (v as num?)?.toInt() ?? 0;

/// Dasar perhitungan komponen gaji.
const kBasisLabels = {
  'per_day': 'Per hari hadir',
  'fixed': 'Tetap per periode',
  'sales_target': 'Bonus target omzet outlet',
  'absence': 'Per hari izin / sakit / alpa',
};
const kAbsenceLabels = {'leave': 'Izin', 'sick': 'Sakit', 'alpha': 'Alpa (ada jadwal, tidak absen)'};

/// Master komponen gaji klien (Penggajian → Komponen gaji).
class PayComponent {
  const PayComponent({
    this.id,
    required this.name,
    this.group = 'benefit',
    this.basis = 'fixed',
    this.absence,
    this.amount = 0,
    this.minDays = 0,
    this.noAlpha = false,
  });

  factory PayComponent.fromJson(Map<String, dynamic> m) => PayComponent(
    id: m['id'] as String?,
    name: m['name'] as String? ?? '',
    group: m['group'] as String? ?? 'benefit',
    basis: m['basis'] as String? ?? 'fixed',
    absence: m['absence'] as String?,
    amount: _i(m['amount']),
    minDays: _i(m['min_days']),
    noAlpha: m['no_alpha'] as bool? ?? false,
  );

  final String? id;
  final String name;
  final String group; // benefit | deduction
  final String basis; // per_day | fixed | sales_target | absence
  final String? absence; // leave | sick | alpha
  final int amount; // nominal bawaan
  final int minDays; // syarat: minimal hari hadir (0 = tanpa syarat)
  final bool noAlpha; // syarat: tanpa alpa

  bool get isDeduction => group == 'deduction';

  /// "Per hari hadir • Rp10.000"
  String get basisText => basis == 'absence'
      ? 'Per hari ${(kAbsenceLabels[absence] ?? '').split(' ').first.toLowerCase()}'
      : kBasisLabels[basis] ?? basis;

  String get rateSuffix => switch (basis) {
    'per_day' => '/hari hadir',
    'absence' => '/hari',
    _ => '',
  };

  List<String> get conditions => [
    if (minDays > 0) 'hadir min. $minDays hari',
    if (noAlpha) 'tanpa alpa',
  ];

  Map<String, dynamic> toJson() => {
    'id': ?id,
    'name': name,
    'group': group,
    'basis': basis,
    'absence': absence,
    'amount': amount,
    'min_days': minDays,
    'no_alpha': noAlpha,
  };
}

/// Komponen yang berlaku untuk satu karyawan + nominalnya.
typedef ProfileComponent = ({String id, int amount});

class PayProfile {
  const PayProfile({
    this.scheme = 'monthly',
    this.baseSalary = 0,
    this.dailyRate = 0,
    this.fixedAllowance = 0,
    this.lateDeductionEnabled = false,
    this.overtimeBonusEnabled = false,
    this.bpjsEnabled = false,
    this.bpjsAmount = 0,
    this.pph21Enabled = false,
    this.pph21Amount = 0,
    this.components = const [],
    this.joinDate,
    this.bankName = '',
    this.bankAccount = '',
  });

  final String scheme;
  final int baseSalary;
  final int dailyRate;
  final int fixedAllowance;
  /// Potongan terlambat memakai aturan bertingkat outlet.
  final bool lateDeductionEnabled;

  /// Bonus lembur = nominal yang diisi saat lembur di absensi disetujui.
  final bool overtimeBonusEnabled;
  final bool bpjsEnabled;
  final int bpjsAmount;
  final bool pph21Enabled;
  final int pph21Amount;
  final List<ProfileComponent> components;
  final String? joinDate; // YYYY-MM-DD
  final String bankName;
  final String bankAccount;

  bool get usesBase => scheme == 'monthly' || scheme == 'monthly_daily';
  bool get usesDaily => scheme == 'daily' || scheme == 'monthly_daily';

  factory PayProfile.fromJson(Map<String, dynamic> m) => PayProfile(
    scheme: m['scheme'] as String? ?? 'monthly',
    baseSalary: _i(m['base_salary']),
    dailyRate: _i(m['daily_rate']),
    fixedAllowance: _i(m['fixed_allowance']),
    lateDeductionEnabled: m['late_deduction_enabled'] as bool? ?? false,
    overtimeBonusEnabled: m['overtime_bonus_enabled'] as bool? ?? false,
    bpjsEnabled: m['bpjs_enabled'] as bool? ?? false,
    bpjsAmount: _i(m['bpjs_amount']),
    pph21Enabled: m['pph21_enabled'] as bool? ?? false,
    pph21Amount: _i(m['pph21_amount']),
    components: [
      for (final c in (m['components'] as List? ?? const []))
        (id: (c as Map)['id'] as String, amount: _i(c['amount'])),
    ],
    joinDate: m['join_date'] as String?,
    bankName: m['bank_name'] as String? ?? '',
    bankAccount: m['bank_account'] as String? ?? '',
  );

  Map<String, dynamic> toJson() => {
    'scheme': scheme,
    'base_salary': baseSalary,
    'daily_rate': dailyRate,
    'fixed_allowance': fixedAllowance,
    'late_deduction_enabled': lateDeductionEnabled,
    'overtime_bonus_enabled': overtimeBonusEnabled,
    'bpjs_enabled': bpjsEnabled,
    'bpjs_amount': bpjsAmount,
    'pph21_enabled': pph21Enabled,
    'pph21_amount': pph21Amount,
    'components': [for (final c in components) {'id': c.id, 'amount': c.amount}],
    'join_date': joinDate,
    'bank_name': bankName,
    'bank_account': bankAccount,
  };
}

class PayEmployee {
  PayEmployee.fromJson(Map<String, dynamic> m)
    : userId = m['user_id'] as String,
      name = m['name'] as String? ?? '',
      position = m['position'] as String? ?? '',
      roleLabel = m['role_label'] as String? ?? '',
      outletId = m['outlet_id'] as String?,
      profile = m['profile'] == null
          ? null
          : PayProfile.fromJson(Map<String, dynamic>.from(m['profile'] as Map));

  final String userId;
  final String name;
  final String position;
  final String roleLabel;
  final String? outletId;
  final PayProfile? profile;
}

class PayLine {
  const PayLine({
    required this.kind,
    required this.label,
    required this.amount,
    this.id = '',
    this.qty,
    this.rate,
    this.auto = false,
    this.group,
    this.detail = '',
  });

  final String id;
  final String kind; // earning | deduction
  final String label;
  final double? qty;
  final int? rate;
  final int amount;
  final bool auto;
  final String? group; // hak | benefit | deduction (slip lama: kosong)
  final String detail; // mis. "26 hari kerja", "Target tercapai"

  bool get isEarning => kind == 'earning';

  /// Kelompok di slip: Hak (gaji), Benefit, Potongan.
  String get section => isEarning ? (group == 'hak' ? 'hak' : 'benefit') : 'deduction';

  factory PayLine.fromJson(Map<String, dynamic> m) => PayLine(
    id: m['id'] as String? ?? '',
    kind: m['kind'] as String? ?? 'earning',
    label: m['label'] as String? ?? '',
    qty: (m['qty'] as num?)?.toDouble(),
    rate: (m['rate'] as num?)?.toInt(),
    amount: _i(m['amount']),
    auto: m['auto'] as bool? ?? false,
    group: m['group'] as String?,
    detail: m['detail'] as String? ?? '',
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'kind': kind,
    'label': label,
    'amount': amount,
    'detail': detail,
  };
}

class Payslip {
  Payslip.fromJson(Map<String, dynamic> m)
    : id = m['id'] as String,
      runId = m['run_id'] as String? ?? '',
      userName = m['user_name'] as String? ?? '',
      position = m['position'] as String? ?? '',
      scheme = m['scheme'] as String? ?? 'monthly',
      days = _i((m['attendance'] as Map?)?['days']),
      minutes = _i((m['attendance'] as Map?)?['minutes']),
      lateCount = _i((m['attendance'] as Map?)?['late_count']),
      anomalyCount = _i((m['attendance'] as Map?)?['anomaly_count']),
      // lembur yang DISETUJUI (slip lama: lembur terhitung dari jadwal)
      overtimeMinutes = _i(
        (m['attendance'] as Map?)?['overtime_approved_minutes'] ??
            (m['attendance'] as Map?)?['overtime_minutes'],
      ),
      leaveDays = _i((m['attendance'] as Map?)?['leave_days']),
      sickDays = _i((m['attendance'] as Map?)?['sick_days']),
      alphaDays = _i((m['attendance'] as Map?)?['alpha_days']),
      joinDate = (m['info'] as Map?)?['join_date'] as String?,
      bankName = (m['info'] as Map?)?['bank_name'] as String? ?? '',
      bankAccount = (m['info'] as Map?)?['bank_account'] as String? ?? '',
      lines = [
        for (final l in (m['lines'] as List? ?? const []))
          PayLine.fromJson(Map<String, dynamic>.from(l as Map)),
      ],
      gross = _i(m['gross']),
      deductions = _i(m['deductions']),
      net = _i(m['net']),
      note = m['note'] as String? ?? '',
      periodStart = m['period_start'] as String?,
      periodEnd = m['period_end'] as String?,
      outletName = m['outlet_name'] as String?,
      publishedAt = (m['published_at'] as num?)?.toInt();

  final String id;
  final String runId;
  final String userName;
  final String position;
  final String scheme;
  final int days;
  final int minutes;
  final int lateCount;

  /// Absen di luar jam kerja (masuk terlalu awal / pulang cepat / pulang jauh melewati jadwal).
  final int anomalyCount;
  final int overtimeMinutes;
  final int leaveDays;
  final int sickDays;
  final int alphaDays; // ada shift di jadwal terbit, tidak absen
  final String? joinDate;
  final String bankName;
  final String bankAccount;
  final List<PayLine> lines;
  final int gross;
  final int deductions;
  final int net;
  final String note;
  final String? periodStart;
  final String? periodEnd;
  final String? outletName;
  final int? publishedAt;
}

class PayRun {
  PayRun.fromJson(Map<String, dynamic> m)
    : id = m['id'] as String,
      outletId = m['outlet_id'] as String? ?? '',
      outletName = m['outlet_name'] as String? ?? '',
      periodStart = m['period_start'] as String? ?? '',
      periodEnd = m['period_end'] as String? ?? '',
      status = m['status'] as String? ?? 'draft',
      count = _i(m['count']),
      totalNet = _i(m['total_net']),
      publishedAt = (m['published_at'] as num?)?.toInt(),
      salesTarget = _i(m['sales_target']),
      salesTotal = _i(m['sales_total']),
      slips = [
        for (final s in (m['slips'] as List? ?? const []))
          Payslip.fromJson(Map<String, dynamic>.from(s as Map)),
      ];

  final String id;
  final String outletId;
  final String outletName;
  final String periodStart;
  final String periodEnd;
  final String status;
  final int count;
  final int totalNet;
  final int? publishedAt;
  final int salesTarget; // target omzet outlet periode ini (bonus target penjualan)
  final int salesTotal; // omzet periode saat terakhir dihitung
  final List<Payslip> slips;

  bool get isDraft => status == 'draft';
}

const _bulan = ['Jan', 'Feb', 'Mar', 'Apr', 'Mei', 'Jun', 'Jul', 'Agu', 'Sep', 'Okt', 'Nov', 'Des'];

/// "2026-11-01" -> "1 Nov 2026"
String fmtIsoDate(String? iso) {
  final d = DateTime.tryParse(iso ?? '');
  if (d == null) return iso ?? '';
  return '${d.day} ${_bulan[d.month - 1]} ${d.year}';
}

String periodText(String? start, String? end) => '${fmtIsoDate(start)} – ${fmtIsoDate(end)}';

String isoDate(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

/// Periode berjalan dari tanggal mulai (1..28): mis. 21 -> 21 bulan lalu s.d. 20 bulan ini.
(DateTime, DateTime) suggestedPeriod(int startDay, DateTime now) {
  if (startDay <= 1) {
    final s = DateTime(now.year, now.month, 1);
    return (s, DateTime(now.year, now.month + 1, 0));
  }
  final s = now.day >= startDay
      ? DateTime(now.year, now.month, startDay)
      : DateTime(now.year, now.month - 1, startDay);
  return (s, DateTime(s.year, s.month + 1, startDay - 1));
}

/// Satu tingkat potongan keterlambatan: terlambat >= [minMinutes] menit dipotong [amount].
class LateTier {
  const LateTier(this.minMinutes, this.amount);
  final int minMinutes;
  final int amount;

  factory LateTier.fromJson(Map<String, dynamic> m) =>
      LateTier(_i(m['min_minutes']), _i(m['amount']));

  Map<String, dynamic> toJson() => {'min_minutes': minMinutes, 'amount': amount};
}
