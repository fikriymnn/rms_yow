import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';
import 'package:uuid/uuid.dart';

import '../../core/theme/app_colors.dart';
import '../../core/ui/ui_kit.dart';
import '../auth/auth_providers.dart';
import 'attendance_models.dart';
import 'attendance_queue.dart';
import 'consent.dart';
import 'face_check_page.dart';
import 'location_service.dart';
import 'package:rms_yow/shell/app_bar.dart';
import 'package:rms_yow/core/l10n/l10n.dart';

const _maxAccuracyM = 80;
const _toleranceM = 10;

class ClockPage extends ConsumerStatefulWidget {
  const ClockPage({super.key});
  @override
  ConsumerState<ClockPage> createState() => _ClockPageState();
}

class _ClockPageState extends ConsumerState<ClockPage> {
  StreamSubscription<LocationFix>? _sub;
  Timer? _tick;
  LocationFix? _fix;
  LocationException? _locError;
  bool _busy = false;
  static DateFormat get _hm => DateFormat('HH:mm');
  static DateFormat get _day => DateFormat('EEE, d MMM');

  @override
  void initState() {
    super.initState();
    if (kIsWeb) return;
    _startLocation();
    _tick = Timer.periodic(const Duration(seconds: 30), (_) {
      if (mounted) setState(() {});
    });
    Future.microtask(() => ref.read(attendanceMeProvider.notifier).refresh());
  }

  @override
  void dispose() {
    _sub?.cancel();
    _tick?.cancel();
    super.dispose();
  }

  Future<void> _startLocation() async {
    try {
      await ensureLocationReady();
      await _sub?.cancel();
      _sub = watchLocation().listen((f) {
        if (mounted) setState(() => _fix = f);
      }, onError: (_) {});
      currentFix()
          .then((f) {
            if (mounted && _fix == null) setState(() => _fix = f);
          })
          .catchError((_) {});
      if (mounted) setState(() => _locError = null);
    } on LocationException catch (e) {
      if (mounted) setState(() => _locError = e);
    }
  }

  void _toast(String m) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(m)));
  }

  ({double? distance, bool inArea}) _areaStatus() {
    final outlet = ref.read(sessionProvider).value?.outlet;
    final fix = _fix;
    if (fix == null || outlet?.lat == null || outlet?.lng == null) {
      return (distance: null, inArea: false);
    }
    final d = Geolocator.distanceBetween(
      fix.lat,
      fix.lng,
      outlet!.lat!,
      outlet.lng!,
    );
    return (distance: d, inArea: d <= outlet.radiusM + _toleranceM);
  }

  Future<void> _clock(String kind) async {
    setState(() => _busy = true);
    try {
      if (!await ensureConsent(context, ref)) return;
      final jpeg = await Navigator.push<Uint8List>(
        context,
        MaterialPageRoute(builder: (_) => const FaceCheckPage()),
      );
      if (jpeg == null) return;

      // periksa lagi lokasi terbaru setelah verifikasi wajah
      final fix = _fix;
      final area = _areaStatus();
      if (fix == null ||
          !area.inArea ||
          fix.accuracy > _maxAccuracyM ||
          fix.mocked) {
        _toast(tr('Lokasi tidak lagi memenuhi syarat. Coba lagi.'));
        return;
      }
      final queue = ref.read(attendanceQueueProvider);
      final eventId = const Uuid().v4();
      await queue.enqueue(
        QueueItem(
          eventId: eventId,
          kind: kind,
          clientTime: DateTime.now().millisecondsSinceEpoch,
          lat: fix.lat,
          lng: fix.lng,
          accuracy: fix.accuracy,
          mocked: fix.mocked,
          liveness: true,
          photoB64: base64Encode(jpeg),
        ),
      );
      final done = await queue.flushWithResults();
      final rec = done[eventId];
      final label = kind == 'in' ? tr('Absen masuk') : tr('Absen pulang');
      final note = rec == null
          ? null
          : punctualityText(rec, out: kind == 'out');
      _toast(
        rec != null
            ? (note == null ? tr('{0} tercatat', [label]) : '${tr('{0} tercatat', [label])} • $note')
            : tr('{0} disimpan. Akan dikirim otomatis saat online.', [label]),
      );
    } catch (e) {
      _toast(tr('Gagal: {0}', [e]));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _banner(
    IconData icon,
    String text,
    Color bg,
    Color fg, {
    Widget? trailing,
  }) => Container(
    margin: const EdgeInsets.only(top: 10),
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(
      color: bg,
      borderRadius: BorderRadius.circular(12),
    ),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 18, color: fg),
        const SizedBox(width: 10),
        Expanded(
          child: Text(text, style: GoogleFonts.plusJakartaSans(fontSize: 13, color: fg)),
        ),
        if (trailing != null) trailing,
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    if (kIsWeb) {
      return Scaffold(
        appBar: RmsAppBar(title: Text(tr('Absensi'))),
        body: EmptyState(
          icon: Icons.phone_android,
          title: tr('Absensi hanya tersedia di aplikasi Android'),
        ),
      );
    }
    final session = ref.watch(sessionProvider).value;
    final outlet = session?.outlet;
    final me = ref.watch(attendanceMeProvider).value;
    final queue = ref.watch(queueItemsProvider).value ?? <QueueItem>[];
    final now = DateTime.now();

    final pending = queue.where((q) => q.status == 'pending').toList();
    final rejected = queue.where((q) => q.status == 'rejected').toList();
    var isOpen = me?.open != null;
    for (final q in pending) {
      isOpen = q.kind == 'in';
    }
    final kind = isOpen ? 'out' : 'in';

    final area = _areaStatus();
    final fix = _fix;
    final hasOutletLoc = outlet?.lat != null && outlet?.lng != null;
    final accuracyOk = fix != null && fix.accuracy <= _maxAccuracyM;
    final mocked = fix?.mocked ?? false;
    final canClock =
        !_busy && hasOutletLoc && area.inArea && accuracyOk && !mocked;

    String locText;
    Tone locTone = Tone.info;
    if (outlet == null) {
      locText = tr('Akun ini tidak terikat outlet.');
      locTone = Tone.neutral;
    } else if (!hasOutletLoc) {
      locText =
          tr('Lokasi outlet belum diatur. Minta owner mengaturnya di Kelola outlet.');
      locTone = Tone.danger;
    } else if (_locError != null) {
      locText = _locError!.message;
      locTone = Tone.danger;
    } else if (fix == null) {
      locText = 'Mencari sinyal GPS...';
      locTone = Tone.neutral;
    } else if (mocked) {
      locText =
          tr('Lokasi palsu (mock location) terdeteksi. Matikan aplikasi lokasi palsu.');
      locTone = Tone.danger;
    } else if (!accuracyOk) {
      locText =
          tr('Akurasi GPS kurang (±{0} m). Pindah ke tempat terbuka.', [fix.accuracy.round()]);
      locTone = Tone.danger;
    } else if (area.inArea) {
      locText = tr('Dalam area outlet (±{0} m dari titik)', [area.distance!.round()]);
      locTone = Tone.success;
    } else {
      locText =
          tr('Di luar area outlet (±{0} m, batas {1} m)', [area.distance!.round(), outlet.radiusM]);
      locTone = Tone.danger;
    }
    final locColors = toneColors(locTone);

    String statusText;
    final open = me?.open;
    if (pending.isNotEmpty && pending.last.kind == 'in' && open == null) {
      statusText = tr('Sedang bekerja (absen masuk menunggu dikirim)');
    } else if (open != null && isOpen) {
      final mins = ((now.millisecondsSinceEpoch - open.clockInAt) / 60000)
          .round();
      statusText =
          tr('Sedang bekerja sejak {0} • {1}', [_hm.format(DateTime.fromMillisecondsSinceEpoch(open.clockInAt)), durationText(mins)]);
    } else {
      statusText = isOpen ? tr('Sedang bekerja') : tr('Belum absen masuk');
    }

    final staleRecords = (me?.recent ?? const <AttendanceRecord>[]).where(
      (r) => r.stale,
    );

    final hero = Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(20),
        gradient: LinearGradient(
          colors: [AppColors.ink, AppColors.inkSoft],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
      ),
      child: Column(
        children: [
          Text(
            _hm.format(now),
            style: GoogleFonts.plusJakartaSans(
              fontSize: 48,
              fontWeight: FontWeight.w800,
              color: Colors.white,
              height: 1.1,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            '${_day.format(now)} • ${outlet?.name ?? '-'}',
            style: GoogleFonts.plusJakartaSans(fontSize: 13.5, color: Colors.white70),
          ),
          const SizedBox(height: 14),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: .14),
              borderRadius: BorderRadius.circular(24),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 9,
                  height: 9,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: isOpen ? AppColors.sageOnInk : Colors.white38,
                  ),
                ),
                const SizedBox(width: 8),
                Flexible(
                  child: Text(
                    statusText,
                    textAlign: TextAlign.center,
                    style: GoogleFonts.plusJakartaSans(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: Colors.white,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );

    final locationCard = Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.border),
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: locColors.bg,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(
              locTone == Tone.success
                  ? Icons.check_circle_outline
                  : Icons.place_outlined,
              color: locColors.fg,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  locText,
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w600,
                    color: locColors.fg,
                  ),
                ),
                if (fix != null)
                  Text(
                    tr('Akurasi GPS ±{0} m', [fix.accuracy.round()]),
                    style: GoogleFonts.plusJakartaSans(
                      fontSize: 12,
                      color: AppColors.muted,
                    ),
                  ),
              ],
            ),
          ),
          if (_locError?.openSettings ?? false)
            TextButton(
              onPressed: Geolocator.openAppSettings,
              child: Text(tr('Pengaturan')),
            ),
        ],
      ),
    );

    final button = SizedBox(
      height: 60,
      child: FilledButton.icon(
        style: FilledButton.styleFrom(
          backgroundColor: isOpen ? AppColors.rose : AppColors.primary,
          textStyle: GoogleFonts.plusJakartaSans(
            fontSize: 17,
            fontWeight: FontWeight.w700,
          ),
        ),
        onPressed: canClock ? () => _clock(kind) : null,
        icon: _busy
            ? const SizedBox(
                width: 22,
                height: 22,
                child: CircularProgressIndicator(
                  strokeWidth: 2.5,
                  color: Colors.white,
                ),
              )
            : Icon(isOpen ? Icons.logout : Icons.login),
        label: Text(isOpen ? tr('Absen pulang') : tr('Absen masuk')),
      ),
    );

    final alerts = Column(
      children: [
        if (pending.isNotEmpty)
          _banner(
            Icons.schedule_send,
            tr('{0} absen menunggu dikirim ke server', [pending.length]),
            const Color(0xFFF7EBD6),
            const Color(0xFF8A5A12),
          ),
        for (final q in rejected)
          _banner(
            Icons.cancel_outlined,
            tr(q.kind == 'in' ? 'Absen masuk {0} ditolak: {1}' : 'Absen pulang {0} ditolak: {1}',
                [_hm.format(DateTime.fromMillisecondsSinceEpoch(q.clientTime)), q.error]),
            AppColors.roseSoft,
            AppColors.primary,
            trailing: IconButton(
              tooltip: tr('Tutup'),
              visualDensity: VisualDensity.compact,
              icon: const Icon(Icons.close, size: 18),
              onPressed: () =>
                  ref.read(attendanceQueueProvider).dismiss(q.eventId),
            ),
          ),
        for (final r in staleRecords)
          _banner(
            Icons.warning_amber,
            tr('Lupa absen pulang ({0}). Hubungi manager untuk mengoreksi jam pulang.', [_day.format(DateTime.fromMillisecondsSinceEpoch(r.clockInAt))]),
            AppColors.roseSoft,
            AppColors.primary,
          ),
      ],
    );

    final history = SectionCard(
      title: tr('14 hari terakhir'),
      child: (me == null || me.recent.isEmpty)
          ? EmptyState(icon: Icons.history, title: tr('Belum ada catatan'))
          : Column(
              children: [
                for (final r in me.recent)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 7),
                    child: Row(
                      children: [
                        Container(
                          width: 52,
                          padding: const EdgeInsets.symmetric(vertical: 6),
                          decoration: BoxDecoration(
                            color: AppColors.primarySoft,
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Column(
                            children: [
                              Text(
                                DateFormat('d').format(
                                  DateTime.fromMillisecondsSinceEpoch(
                                    r.clockInAt,
                                  ),
                                ),
                                style: GoogleFonts.plusJakartaSans(
                                  fontSize: 17,
                                  fontWeight: FontWeight.w800,
                                  color: AppColors.primary,
                                ),
                              ),
                              Text(
                                DateFormat('MMM').format(
                                  DateTime.fromMillisecondsSinceEpoch(
                                    r.clockInAt,
                                  ),
                                ),
                                style: GoogleFonts.plusJakartaSans(
                                  fontSize: 11,
                                  color: AppColors.muted,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                '${_hm.format(DateTime.fromMillisecondsSinceEpoch(r.clockInAt))} - '
                                '${r.clockOutAt == null ? '...' : _hm.format(DateTime.fromMillisecondsSinceEpoch(r.clockOutAt!))}'
                                '${r.minutes == null ? '' : '  •  ${durationText(r.minutes!)}'}',
                                style: GoogleFonts.plusJakartaSans(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Wrap(
                                spacing: 6,
                                runSpacing: 4,
                                children: [
                                  if (r.inStatus == 'late')
                                    StatusPill(
                                      tr('Terlambat {0}', [minText(r.lateMin)]),
                                      tone: Tone.warning,
                                    ),
                                  if (r.outStatus == 'early')
                                    StatusPill(
                                      tr('Pulang cepat {0}', [minText(r.earlyOutMin)]),
                                      tone: Tone.warning,
                                    ),
                                  if (r.outStatus == 'overtime')
                                    StatusPill(
                                      tr('Lembur {0}', [minText(r.overtimeMin)]),
                                      tone: Tone.info,
                                    ),
                                  if (r.edited)
                                    StatusPill(
                                      tr('Dikoreksi'),
                                      tone: Tone.info,
                                    ),
                                  if (r.inFlags.contains('late_sync'))
                                    StatusPill(
                                      tr('Dikirim terlambat'),
                                      tone: Tone.warning,
                                    ),
                                  if (r.reviewStatus == 'suspicious')
                                    StatusPill(
                                      tr('Ditandai manager'),
                                      tone: Tone.danger,
                                    ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
    );

    return Scaffold(
      appBar: RmsAppBar(
        title: Text(tr('Absensi')),
        pageActions: [
          PageAction(
            icon: Icons.my_location,
            label: tr('Segarkan lokasi'),
            shortLabel: tr('Lokasi'),
            onPressed: _startLocation,
          ),
        ],
      ),
      body: LayoutBuilder(
        builder: (context, c) {
          final wide = c.maxWidth >= 900;
          final left = Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              hero,
              const SizedBox(height: 12),
              locationCard,
              const SizedBox(height: 12),
              button,
              alerts,
            ],
          );
          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              if (wide)
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(child: left),
                    const SizedBox(width: 16),
                    Expanded(child: history),
                  ],
                )
              else ...[
                left,
                const SizedBox(height: 16),
                history,
              ],
            ],
          );
        },
      ),
    );
  }
}
