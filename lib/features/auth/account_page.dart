import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:rms_yow/features/attendance/consent.dart';

import '../../core/api/api_client.dart';
import '../../core/api/api_exception.dart';
import '../../core/form_dialog.dart';
import '../../core/sync/sync_controller.dart';
import '../../core/theme/app_colors.dart';
import '../../core/ui/ui_kit.dart';
import 'auth_providers.dart';
import 'outlet_picker_page.dart';
import 'package:rms_yow/features/attendance/pin_dialogs.dart';
import 'package:rms_yow/features/update/update_service.dart';
import 'package:rms_yow/features/update/update_ui.dart';
import '../../core/theme/app_palettes.dart';
import '../client/client_pages.dart';
import '../client/theme_page.dart';
import '../help/help_page.dart';
import '../voice/voice_settings_page.dart';
import '../client/client_providers.dart';
import '../payroll/my_payslips_page.dart';
import 'package:rms_yow/core/ui/motion.dart';
import 'package:rms_yow/shell/app_bar.dart';
import 'package:rms_yow/core/l10n/l10n.dart';

String _initials(String name) {
  final p = name
      .trim()
      .split(RegExp(r'\s+'))
      .where((e) => e.isNotEmpty)
      .toList();
  if (p.isEmpty) return '?';
  return (p.first[0] + (p.length > 1 ? p.last[0] : '')).toUpperCase();
}

class AccountPage extends ConsumerWidget {
  const AccountPage({super.key});

  void _toast(BuildContext c, String m) {
    if (!c.mounted) return;
    ScaffoldMessenger.of(c).showSnackBar(SnackBar(content: Text(m)));
  }

  Future<void> _changePassword(BuildContext context, WidgetRef ref) async {
    final r = await formDialog(
      context,
      tr('Ganti password'),
      [tr('Password lama'), tr('Password baru (min. 8 karakter)')],
      obscure: {0, 1},
    );
    if (r == null) return;
    if (r[1].length < 8) {
      _toast(context, tr('Password baru minimal 8 karakter'));
      return;
    }
    try {
      await ref
          .read(apiClientProvider)
          .post(
            '/auth/change-password',
            data: {'old_password': r[0], 'new_password': r[1]},
          );
      await ref
          .read(sessionProvider.notifier)
          .expire(); // server mencabut semua sesi
      _toast(context, tr('Password diganti. Silakan login ulang.'));
    } catch (e) {
      _toast(context, '$e');
    }
  }

  /// Owner: ganti password akun restoran (email + password yang dipakai mengaktifkan perangkat).
  /// Bahasa tampilan per perangkat. Data (menu, nama role buatan owner, dll.) tidak diterjemahkan.
  Future<void> _pickLang(BuildContext context, WidgetRef ref) async {
    final l = await showChoiceSheet<AppLang>(
      context: context,
      title: tr('Bahasa / Language'),
      subtitle: trBoth(
        'Hanya untuk perangkat ini. Nama menu, bahan, dan data lain tetap seperti yang diketik.',
        'This device only. Menu names, ingredients and other data stay as typed.',
      ),
      choices: [
        for (final x in AppLang.values)
          SheetChoice(
            value: x,
            icon: x == currentLang ? Icons.check_circle_rounded : Icons.language_rounded,
            label: x.label,
            subtitle: x == AppLang.en ? tr('English') : tr('Indonesia'),
          ),
      ],
    );
    if (l != null) await ref.read(langProvider.notifier).set(l);
  }

  Future<void> _changeClientPassword(BuildContext context, WidgetRef ref) async {
    final r = await formDialog(
      context,
      tr('Password akun restoran'),
      [tr('Password lama akun restoran'), tr('Password baru (min. 8 karakter)'), tr('Ulangi password baru')],
      obscure: {0, 1, 2},
      okLabel: tr('Ganti'),
      hint: tr('Dipakai saat mengaktifkan perangkat baru. Perangkat yang sudah aktif tidak ikut keluar.'),
    );
    if (r == null) return;
    if (r[1].length < 8) {
      _toast(context, tr('Password baru minimal 8 karakter'));
      return;
    }
    if (r[1] != r[2]) {
      _toast(context, tr('Ulangi password baru tidak sama'));
      return;
    }
    try {
      await ref
          .read(apiClientProvider)
          .post('/client/password', data: {'old_password': r[0], 'new_password': r[1]});
      _toast(context, tr('Password akun restoran diganti'));
    } catch (e) {
      _toast(context, errorText(e));
    }
  }

  Future<void> _logout(BuildContext context, WidgetRef ref, int pending) async {
    if (pending > 0) {
      final ok = await showAppDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(tr('Ada data belum terkirim')),
          content: Text(
            tr('{0} data belum terkirim ke server. Data tidak hilang dan akan terkirim setelah Anda login lagi di outlet ini. Tetap keluar?', [pending]),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text(tr('Batal')),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(tr('Keluar')),
            ),
          ],
        ),
      );
      if (ok != true) return;
    }
    await ref.read(sessionProvider.notifier).logout();
  }

  Widget _heroChip(IconData? icon, String text) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
    decoration: BoxDecoration(
      color: Colors.white.withValues(alpha: .15),
      borderRadius: BorderRadius.circular(20),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (icon != null) ...[
          Icon(icon, size: 14, color: Colors.white),
          const SizedBox(width: 5),
        ],
        Flexible(
          child: Text(
            text,
            overflow: TextOverflow.ellipsis,
            style: GoogleFonts.plusJakartaSans(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: Colors.white,
            ),
          ),
        ),
      ],
    ),
  );

  Widget _infoRow(
    IconData icon,
    String label,
    String value, {
    Widget? trailing,
  }) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 6),
    child: Row(
      children: [
        Container(
          padding: const EdgeInsets.all(9),
          decoration: BoxDecoration(
            color: AppColors.primarySoft,
            borderRadius: BorderRadius.circular(10),
          ),
          child: Icon(icon, size: 18, color: AppColors.primary),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                label,
                style: GoogleFonts.plusJakartaSans(fontSize: 12, color: AppColors.muted),
              ),
              Text(
                value,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: GoogleFonts.plusJakartaSans(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
        if (trailing != null) trailing,
      ],
    ),
  );

  Widget _actionTile(
    IconData icon,
    String title,
    String? subtitle,
    VoidCallback onTap, {
    bool danger = false,
  }) {
    final t = toneColors(danger ? Tone.danger : Tone.info);
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(9),
              decoration: BoxDecoration(
                color: t.bg,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(icon, size: 18, color: t.fg),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: GoogleFonts.plusJakartaSans(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  if (subtitle != null)
                    Text(
                      subtitle,
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 12,
                        color: AppColors.muted,
                      ),
                    ),
                ],
              ),
            ),
            Icon(Icons.chevron_right, size: 20, color: AppColors.muted),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final session = ref.watch(sessionProvider).value;
    if (session == null) return const SizedBox.shrink();
    final outlet = ref.watch(activeOutletProvider);
    final sync = ref.watch(syncControllerProvider);
    final pending = ref.watch(pendingCountProvider).value ?? 0;
    final rejected = ref.read(syncControllerProvider.notifier).rejected;
    final u = session.user;
    final isOwner = u.isOwner;
    // modul dimatikan Super Admin -> menu terkait disembunyikan
    final attendanceOn = ref.watch(moduleEnabledProvider('attendance'));
    final payrollOn = ref.watch(moduleEnabledProvider('payroll'));
    final showPrivacy = !kIsWeb && !isOwner && attendanceOn;

    final (syncLabel, syncTone) = switch (sync) {
      SyncState.idle => (tr('Tersinkron'), Tone.success),
      SyncState.syncing => (tr('Menyinkronkan…'), Tone.info),
      SyncState.offline => ('Offline', Tone.warning),
      SyncState.error => (tr('Gagal sinkron'), Tone.danger),
    };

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
      child: Row(
        children: [
          CircleAvatar(
            radius: 30,
            backgroundColor: AppColors.primary,
            child: Text(
              _initials(u.name),
              style: GoogleFonts.plusJakartaSans(
                fontSize: 20,
                fontWeight: FontWeight.w800,
                color: Colors.white,
              ),
            ),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  u.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 20,
                    fontWeight: FontWeight.w800,
                    color: Colors.white,
                  ),
                ),
                Text(
                  '@${u.username}',
                  style: GoogleFonts.plusJakartaSans(fontSize: 13, color: Colors.white70),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    _heroChip(Icons.badge_outlined, u.roleLabel),
                    _heroChip(Icons.storefront_outlined, outlet?.name ?? '-'),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );

    final outletCard = SectionCard(
      title: tr('Outlet'),
      child: Column(
        children: [
          _infoRow(
            Icons.storefront_outlined,
            tr('Outlet aktif'),
            outlet?.name ?? '-',
            trailing: isOwner
                ? TextButton(
                    onPressed: () => Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => const OutletPickerPage(canPop: true),
                      ),
                    ),
                    child: Text(tr('Ganti')),
                  )
                : null,
          ),
        ],
      ),
    );

    final syncCard = SectionCard(
      title: tr('Sinkronisasi'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              StatusPill(syncLabel, tone: syncTone),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  pending == 0
                      ? tr('Semua data terkirim')
                      : tr('{0} data belum terkirim', [pending]),
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 13,
                    color: pending == 0
                        ? AppColors.muted
                        : const Color(0xFF8A5A12),
                    fontWeight: pending == 0
                        ? FontWeight.w400
                        : FontWeight.w600,
                  ),
                ),
              ),
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(minimumSize: const Size(0, 40)),
                onPressed: () =>
                    ref.read(syncControllerProvider.notifier).syncNow(),
                icon: const Icon(Icons.sync, size: 18),
                label: Text(tr('Sinkronkan')),
              ),
            ],
          ),
          if (rejected.isNotEmpty) ...[
            const SizedBox(height: 10),
            Container(
              decoration: BoxDecoration(
                color: AppColors.roseSoft,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Theme(
                data: Theme.of(
                  context,
                ).copyWith(dividerColor: Colors.transparent),
                child: ExpansionTile(
                  shape: const RoundedRectangleBorder(),
                  collapsedShape: const RoundedRectangleBorder(),
                  leading: Icon(Icons.block, color: AppColors.danger),
                  title: Text(
                    tr('{0} data ditolak server', [rejected.length]),
                    style: GoogleFonts.plusJakartaSans(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      color: AppColors.primary,
                    ),
                  ),
                  children: [
                    for (final r in rejected)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                        child: Align(
                          alignment: Alignment.centerLeft,
                          child: Text(
                            r,
                            style: GoogleFonts.plusJakartaSans(
                              fontSize: 12.5,
                              color: AppColors.primary,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ],
        ],
      ),
    );

    final client = ref.watch(clientProvider).value;
    final securityCard = SectionCard(
      title: tr('Keamanan & privasi'),
      child: Column(
        children: [
          if (client != null && isOwner)
            _actionTile(
              Icons.workspace_premium_outlined,
              tr('Langganan {0}', [client.info.name]),
              (client.info.subscription.inGrace ? tr('Masa tenggang, ') : '') +
                  tr('aktif {0}', [formatValidUntil(client.info.subscription)]),
              () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => const SubscriptionPage(blocked: false),
                ),
              ),
            ),
          _actionTile(
            Icons.translate_rounded,
            tr('Bahasa / Language'),
            '${currentLang.label} • ${trBoth('hanya di perangkat ini', 'this device only')}',
            () => _pickLang(context, ref),
          ),
          if (client != null && isOwner)
            _actionTile(
              Icons.palette_outlined,
              tr('Tema warna'),
              tr('Untuk semua outlet & perangkat: {0}', [AppPalette.byKey(client.info.theme).name]),
              () => Navigator.push(
                context,
                MaterialPageRoute<void>(builder: (_) => const ThemePage()),
              ),
            ),
          if (client != null && isOwner)
            _actionTile(
              Icons.key_outlined,
              tr('Password akun restoran'),
              tr('Email & password untuk mengaktifkan perangkat'),
              () => _changeClientPassword(context, ref),
            ),
          if (!isOwner && payrollOn)
            _actionTile(
              Icons.receipt_long_outlined,
              tr('Slip gaji'),
              tr('Rincian gaji yang sudah diterbitkan'),
              () => Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => const MyPayslipsPage()),
              ),
            ),
          _actionTile(
            Icons.record_voice_over_outlined,
            tr('Notifikasi suara'),
            tr('Umumkan pesanan baru / siap di perangkat ini'),
            () => Navigator.push(
              context,
              MaterialPageRoute<void>(builder: (_) => const VoiceSettingsPage()),
            ),
          ),
          _actionTile(
            Icons.lock_outline,
            tr('Ganti password akun saya'),
            tr('Anda akan diminta login ulang'),
            () => _changePassword(context, ref),
          ),
          if (u.can('attendance.clock'))
            _actionTile(
              Icons.pin_outlined,
              tr('PIN absensi'),
              tr('Dipakai saat absen di tablet bersama'),
              () async {
                final msg = await promptSetMyPin(context, ref);
                if (msg != null && context.mounted) {
                  ScaffoldMessenger.of(
                    context,
                  ).showSnackBar(SnackBar(content: Text(msg)));
                }
              },
            ),
          _actionTile(
            Icons.menu_book_outlined,
            tr('Panduan penggunaan'),
            tr('Cara memakai fitur & mengatur hak akses'),
            () => Navigator.push(
              context,
              MaterialPageRoute<void>(builder: (_) => const HelpPage()),
            ),
          ),
          _actionTile(
            Icons.system_update_outlined,
            tr('Cek pembaruan'),
            ref
                .watch(appVersionProvider)
                .maybeWhen(
                  data: (v) => tr('Versi {0} (build {1})', [v.name, v.build]),
                  orElse: () => tr('Periksa versi terbaru aplikasi'),
                ),
            () => checkForUpdateManually(context, ref),
          ),
          if (showPrivacy)
            _actionTile(
              Icons.privacy_tip_outlined,
              tr('Cabut persetujuan data absensi'),
              tr('Hapus foto wajah dan koordinat lokasi Anda'),
              () async {
                final n = await revokeConsent(context, ref);
                if (n != null && context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text(tr('Persetujuan dicabut. {0} foto dihapus.', [n])),
                    ),
                  );
                }
              },
            ),
        ],
      ),
    );

    final logout = OutlinedButton.icon(
      style: OutlinedButton.styleFrom(
        foregroundColor: AppColors.danger,
        side: const BorderSide(color: Color(0xFFE59AA6)),
        minimumSize: const Size(0, 50),
      ),
      onPressed: () => _logout(context, ref, pending),
      icon: const Icon(Icons.logout),
      label: Text(tr('Keluar')),
    );

    Widget stack(List<Widget> cards) => Column(
      children: [
        for (final c in cards)
          Padding(padding: const EdgeInsets.only(bottom: 12), child: c),
      ],
    );

    final left = [outletCard, syncCard];
    final right = [securityCard];

    return Scaffold(
      appBar: RmsAppBar(title: Text(tr('Akun'))),
      body: LayoutBuilder(
        builder: (context, c) {
          final wide = c.maxWidth >= 900;
          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              hero,
              const SizedBox(height: 12),
              if (wide)
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(child: stack(left)),
                    const SizedBox(width: 12),
                    Expanded(child: stack(right)),
                  ],
                )
              else
                stack([...left, ...right]),
              const SizedBox(height: 4),
              logout,
            ],
          );
        },
      ),
    );
  }
}
