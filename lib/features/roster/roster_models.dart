import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:rms_yow/core/l10n/l10n.dart';

/// Pola shift tetap outlet (mis. Pagi 07.00–15.00).
class ShiftPattern {
  const ShiftPattern({
    this.id,
    required this.name,
    required this.code,
    required this.start,
    required this.end,
    this.color = '#7D0B1E',
    this.minStaff = 0,
    this.hours = 0,
    this.outsideDays = const [],
  });

  factory ShiftPattern.fromJson(Map<String, dynamic> m) => ShiftPattern(
    id: m['id'] as String?,
    name: m['name'] as String? ?? '',
    code: m['code'] as String? ?? '',
    start: m['start'] as String? ?? '00:00',
    end: m['end'] as String? ?? '00:00',
    color: m['color'] as String? ?? '#7D0B1E',
    minStaff: (m['min_staff'] as num?)?.toInt() ?? 0,
    hours: (m['hours'] as num?)?.toDouble() ?? 0,
    outsideDays: [for (final d in (m['outside_days'] as List? ?? const [])) '$d'],
  );

  final String? id;
  final String name;
  final String code;
  final String start; // HH:MM
  final String end;
  final String color; // #RRGGBB
  final int minStaff;
  final double hours;

  /// Hari (Sen..Min) yang jam shift ini di luar jam buka-tutup outlet.
  final List<String> outsideDays;

  Color get colorValue => hexColor(color);
  String get timeText => '$start–$end';

  /// Boleh dipakai pada tanggal itu (jam shift di dalam jam buka-tutup hari tersebut).
  bool usableOn(DateTime d) => !outsideDays.contains(weekdayShort[d.weekday - 1]);

  Map<String, dynamic> toJson() => {
    if (id != null) 'id': id,
    'name': name,
    'code': code,
    'start': start,
    'end': end,
    'color': color,
    'min_staff': minStaff,
  };
}

const weekdayShort = ['Sen', 'Sel', 'Rab', 'Kam', 'Jum', 'Sab', 'Min'];

Color hexColor(String hex) {
  final v = int.tryParse(hex.replaceFirst('#', ''), radix: 16) ?? 0x7D0B1E;
  return Color(0xFF000000 | v);
}

/// Teks terang/gelap yang terbaca di atas warna shift.
Color onColor(Color c) => c.computeLuminance() > 0.55 ? const Color(0xFF171717) : Colors.white;

class RosterShift {
  RosterShift.fromJson(Map<String, dynamic> m)
    : id = m['id'] as String,
      userId = m['user_id'] as String?,
      date = m['date'] as String,
      patternId = m['pattern_id'] as String?,
      name = m['name'] as String? ?? '',
      code = m['code'] as String? ?? '',
      color = m['color'] as String? ?? '#7D0B1E',
      start = m['start'] as String? ?? '',
      end = m['end'] as String? ?? '',
      startAt = (m['start_at'] as num).toInt(),
      endAt = (m['end_at'] as num).toInt(),
      source = m['source'] as String? ?? 'plan',
      note = m['note'] as String? ?? '';

  final String id;
  final String? userId; // null = shift terbuka
  final String date; // YYYY-MM-DD
  final String? patternId;
  final String name;
  final String code;
  final String color;
  final String start;
  final String end;
  final int startAt;
  final int endAt;
  final String source;
  final String note;

  Color get colorValue => hexColor(color);
  DateTime get day => DateTime.parse(date);
  String get dayText => DateFormat('EEE, d MMM').format(day);
  String get label => '$dayText • $name $start–$end';
}

class RosterEmployee {
  RosterEmployee.fromJson(Map<String, dynamic> m)
    : id = m['id'] as String,
      name = m['name'] as String? ?? '',
      position = m['position'] as String? ?? '',
      hasAccount = m['has_account'] as bool? ?? false;
  final String id;
  final String name;
  final String position;
  final bool hasAccount;
}

/// Jadwal satu outlet untuk satu bulan.
class RosterMonth {
  RosterMonth.fromJson(Map<String, dynamic> m)
    : outletId = m['outlet_id'] as String,
      outletName = m['outlet_name'] as String? ?? '',
      month = m['month'] as String,
      status = m['status'] as String? ?? 'empty',
      publishedAt = (m['published_at'] as num?)?.toInt(),
      canManage = m['can_manage'] as bool? ?? false,
      patterns = [
        for (final p in (m['patterns'] as List? ?? const []))
          ShiftPattern.fromJson(Map<String, dynamic>.from(p as Map)),
      ],
      employees = [
        for (final e in (m['employees'] as List? ?? const []))
          RosterEmployee.fromJson(Map<String, dynamic>.from(e as Map)),
      ],
      shifts = [
        for (final s in (m['shifts'] as List? ?? const []))
          RosterShift.fromJson(Map<String, dynamic>.from(s as Map)),
      ],
      warnings = [for (final w in (m['warnings'] as List? ?? const [])) '$w'],
      hours = {
        for (final d in (m['days'] as List? ?? const []))
          '${(d as Map)['date']}': RosterDayHours.fromJson(Map<String, dynamic>.from(d)),
      },
      leadMin = (m['lead_min'] as num?)?.toInt() ?? 0,
      tailMin = (m['tail_min'] as num?)?.toInt() ?? 0;

  final String outletId;
  final String outletName;
  final String month; // YYYY-MM
  final String status; // empty | draft | published
  final int? publishedAt;
  final bool canManage;
  final List<ShiftPattern> patterns;
  final List<RosterEmployee> employees;
  final List<RosterShift> shifts;
  final List<String> warnings;

  /// Jam buka-tutup outlet per tanggal (Jadwal buka-tutup). Kosong = belum diatur.
  final Map<String, RosterDayHours> hours;
  final int leadMin;
  final int tailMin;

  bool closedOn(DateTime d) => hours[ymd(d)]?.closed ?? false;

  /// Ringkasan jam operasional per hari dalam seminggu, mis. "Sen–Sab 08.00–22.00 • Min tutup".
  String get hoursSummary {
    final names = weekdayShortNames;
    final byDay = <int, String>{};
    for (final d in days) {
      final h = hours[ymd(d)];
      if (h == null || !h.configured) continue;
      byDay.putIfAbsent(d.weekday - 1, () => h.closed ? tr('tutup') : '${h.open}–${h.close}');
    }
    if (byDay.isEmpty) return '';
    final parts = <String>[];
    var w = 0;
    while (w < 7) {
      final v = byDay[w];
      var e = w;
      while (e + 1 < 7 && byDay[e + 1] == v) {
        e++;
      }
      if (v != null) parts.add('${e == w ? names[w] : '${names[w]}–${names[e]}'} $v');
      w = e + 1;
    }
    return parts.join(' • ');
  }

  bool get published => status == 'published';

  DateTime get first => DateTime.parse('$month-01');
  List<DateTime> get days {
    final f = first;
    final n = DateUtils.getDaysInMonth(f.year, f.month);
    return [for (var d = 1; d <= n; d++) DateTime(f.year, f.month, d)];
  }

  /// user id -> tanggal -> shift
  Map<String, Map<String, RosterShift>> get byUser {
    final out = <String, Map<String, RosterShift>>{};
    for (final s in shifts) {
      if (s.userId != null) (out[s.userId!] ??= {})[s.date] = s;
    }
    return out;
  }

  List<RosterShift> get openShifts => [for (final s in shifts) if (s.userId == null) s];
}

class RosterDayHours {
  RosterDayHours.fromJson(Map<String, dynamic> m)
    : configured = m['configured'] as bool? ?? false,
      closed = m['closed'] as bool? ?? false,
      open = m['open'] as String?,
      close = m['close'] as String?;
  final bool configured;
  final bool closed;
  final String? open;
  final String? close;
}

/// Jam buka-tutup outlet per hari (Senin..Minggu): dasar pola shift.
class RosterHours {
  RosterHours.fromJson(Map<String, dynamic> m)
    : outletName = m['outlet_name'] as String? ?? '',
      configured = m['configured'] as bool? ?? false,
      days = [
        for (final d in (m['days'] as List? ?? const []))
          RosterWeekday.fromJson(Map<String, dynamic>.from(d as Map)),
      ],
      leadMin = (m['lead_min'] as num?)?.toInt() ?? 0,
      tailMin = (m['tail_min'] as num?)?.toInt() ?? 0,
      canEdit = m['can_edit'] as bool? ?? false;

  final String outletName;
  final bool configured; // minimal satu hari buka diatur
  final List<RosterWeekday> days;
  final int leadMin;
  final int tailMin;
  final bool canEdit; // boleh membuka Jadwal buka-tutup

  List<RosterWeekday> get openDays => [for (final d in days) if (d.isOpen) d];

  /// Jam default shift baru: jam buka-tutup hari buka pertama.
  RosterWeekday? get firstOpen => openDays.firstOrNull;

  /// Hari buka yang jendela operasionalnya (buka − persiapan s.d. tutup + beres-beres) memuat shift.
  List<String> daysFitting(int start, int end) {
    final e = end <= start ? end + 1440 : end;
    return [
      for (final d in openDays)
        if (start >= d.openMin! - leadMin && e <= d.closeMinNext! + tailMin) d.name,
    ];
  }

  /// "Sen–Sab 08:00–22:00 • Min tutup"
  String get summary {
    final parts = <String>[];
    var i = 0;
    while (i < days.length) {
      final v = days[i].text;
      var j = i;
      while (j + 1 < days.length && days[j + 1].text == v) {
        j++;
      }
      if (v.isNotEmpty) parts.add('${i == j ? days[i].name : '${days[i].name}–${days[j].name}'} $v');
      i = j + 1;
    }
    return parts.join(' • ');
  }
}

class RosterWeekday {
  RosterWeekday.fromJson(Map<String, dynamic> m)
    : weekday = (m['weekday'] as num).toInt(),
      name = m['name'] as String? ?? '',
      configured = m['configured'] as bool? ?? false,
      closed = m['closed'] as bool? ?? false,
      open = m['open'] as String?,
      close = m['close'] as String?;
  final int weekday; // 0 = Senin
  final String name;
  final bool configured;
  final bool closed;
  final String? open;
  final String? close;

  bool get isOpen => configured && !closed && open != null && close != null;
  int? get openMin => isOpen ? _min(open!) : null;
  int? get closeMin => isOpen ? _min(close!) : null;

  /// tutup lewat tengah malam dihitung sebagai hari berikutnya
  int? get closeMinNext => isOpen ? (closeMin! <= openMin! ? closeMin! + 1440 : closeMin!) : null;
  String get text => !configured ? '' : (isOpen ? '$open–$close' : tr('tutup'));

  static int _min(String s) {
    final p = s.split(':');
    return (int.tryParse(p[0]) ?? 0) * 60 + (int.tryParse(p.length > 1 ? p[1] : '0') ?? 0);
  }
}

String ymd(DateTime d) => DateFormat('yyyy-MM-dd').format(d);
String ym(DateTime d) => DateFormat('yyyy-MM').format(d);
String monthTitle(DateTime d) => DateFormat('MMMM yyyy').format(d);

class RosterRequest {
  RosterRequest.fromJson(Map<String, dynamic> m)
    : id = m['id'] as String,
      kind = m['kind'] as String,
      status = m['status'] as String,
      requesterId = m['requester_id'] as String? ?? '',
      requesterName = m['requester_name'] as String? ?? '',
      userId = m['user_id'] as String? ?? '',
      userName = m['user_name'] as String? ?? '',
      peerId = m['peer_id'] as String?,
      peerName = m['peer_name'] as String?,
      shift = m['shift'] == null
          ? null
          : RosterShift.fromJson(Map<String, dynamic>.from(m['shift'] as Map)),
      peerShift = m['peer_shift'] == null
          ? null
          : RosterShift.fromJson(Map<String, dynamic>.from(m['peer_shift'] as Map)),
      reason = m['reason'] as String? ?? '',
      note = m['note'] as String? ?? '',
      createdAt = (m['created_at'] as num?)?.toInt() ?? 0,
      canRespond = m['can_respond'] as bool? ?? false,
      canCancel = m['can_cancel'] as bool? ?? false,
      leaveType = m['leave_type'] as String? ?? 'izin';

  final String id;
  final String kind; // swap | give | leave | claim
  final String status; // waiting_peer | pending | approved | rejected | declined | cancelled
  final String requesterId;
  final String requesterName;
  final String userId;
  final String userName;
  final String? peerId;
  final String? peerName;
  final RosterShift? shift;
  final RosterShift? peerShift;
  final String reason;
  final String note;
  final int createdAt;
  final bool canRespond;
  final bool canCancel;
  final String leaveType; // izin | sakit

  String get kindLabel => kind == 'leave' && leaveType == 'sakit' ? tr('Sakit') : kindLabels[kind] ?? kind;

  String get statusLabel => switch (status) {
    'waiting_peer' => peerName == null ? tr('Menunggu rekan') : tr('Menunggu {0}', [peerName]),
    'pending' => tr('Menunggu owner'),
    'approved' => tr('Disetujui'),
    'rejected' => tr('Ditolak owner'),
    'declined' => tr('Ditolak rekan'),
    'cancelled' => tr('Dibatalkan'),
    _ => status,
  };

  bool get open => status == 'waiting_peer' || status == 'pending';

  /// Kalimat ringkas: "Budi ⇄ Sari", dll.
  String get summary => switch (kind) {
    'swap' => '$userName ⇄ ${peerName ?? '-'}',
    'give' => '$userName → ${peerName ?? '-'}',
    'leave' => leaveType == 'sakit' ? tr('{0} sakit', [userName]) : tr('{0} izin / libur', [userName]),
    _ => tr('{0} ambil shift terbuka', [userName]),
  };
}

Map<String, String> get kindLabels => {
  'swap': tr('Tukar jadwal'),
  'give': tr('Oper shift'),
  'leave': tr('Izin / libur'),
  'claim': tr('Ambil shift'),
};

class RosterMe {
  RosterMe.fromJson(Map<String, dynamic> m)
    : enforcedToday = m['enforced_today'] as bool? ?? false,
      shifts = [
        for (final s in (m['shifts'] as List? ?? const []))
          RosterShift.fromJson(Map<String, dynamic>.from(s as Map)),
      ],
      openShifts = [
        for (final s in (m['open_shifts'] as List? ?? const []))
          RosterShift.fromJson(Map<String, dynamic>.from(s as Map)),
      ],
      requests = [
        for (final r in (m['requests'] as List? ?? const []))
          RosterRequest.fromJson(Map<String, dynamic>.from(r as Map)),
      ];

  final bool enforcedToday;
  final List<RosterShift> shifts;
  final List<RosterShift> openShifts;
  final List<RosterRequest> requests;
}
