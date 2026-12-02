import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../core/api/api_client.dart';
import '../../core/api/api_exception.dart';
import '../../core/form_dialog.dart';
import '../../core/theme/app_colors.dart';
import '../../core/ui/ui_kit.dart';
import '../auth/auth_providers.dart';
import '../client/client_providers.dart';
import '../roles/role_models.dart';
import 'managed_user.dart';
import 'account_dialog.dart';
import 'package:rms_yow/core/ui/motion.dart';
import 'package:rms_yow/shell/app_bar.dart';
import 'package:rms_yow/core/l10n/l10n.dart';

class _Data {
  _Data(this.users, this.outlets);
  final List<ManagedUser> users;
  final List<OutletInfo> outlets;
}

String _initials(String name) {
  final p = name
      .trim()
      .split(RegExp(r'\s+'))
      .where((e) => e.isNotEmpty)
      .toList();
  if (p.isEmpty) return '?';
  return (p.first[0] + (p.length > 1 ? p.last[0] : '')).toUpperCase();
}

class UsersAdminPage extends ConsumerStatefulWidget {
  const UsersAdminPage({super.key});
  @override
  ConsumerState<UsersAdminPage> createState() => _UsersAdminPageState();
}

class _UsersAdminPageState extends ConsumerState<UsersAdminPage> {
  String? _filterOutlet; // hanya owner
  String _query = '';
  late Future<_Data> _future = _load();
  List<RoleOption> _roleOptions = const [];

  String _roleName(String key) => roleNameOf(key, _roleOptions);

  Future<_Data> _load() async {
    final api = ref.read(apiClientProvider);
    final session = ref.read(sessionProvider).value!;
    final users = [
      for (final m
          in await api.get(
                '/users',
                query: {
                  if (_filterOutlet != null) 'outlet_id': _filterOutlet,
                  'limit': 500,
                },
              )
              as List<dynamic>)
        ManagedUser.fromJson(m as Map<String, dynamic>),
    ];
    final outlets = session.user.isOwner
        ? [
            for (final m in await api.get('/outlets') as List<dynamic>)
              OutletInfo.fromJson(m as Map<String, dynamic>),
          ]
        : [if (session.outlet != null) session.outlet!];
    _roleOptions = [
      for (final m in await api.get('/users/role-options') as List<dynamic>)
        RoleOption.fromJson(m as Map<String, dynamic>),
    ];
    return _Data(users, outlets);
  }

  void _reload() {
    setState(() {
      _future = _load();
    });
  }

  void _toast(String m) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));
  }

  Future<void> _run(Future<void> Function() job, {String? ok}) async {
    try {
      await job();
      if (ok != null) _toast(ok);
      _reload();
    } catch (e) {
      _toast(errorText(e));
    }
  }

  Future<Map<String, dynamic>?> _userForm(
    ManagedUser? u,
    List<OutletInfo> outlets,
  ) {
    final me = ref.read(sessionProvider).value!.user;
    // akun baru lewat form ini hanya akun perangkat Absen bersama (bukan karyawan)
    final roles = _roleOptions
        .where((o) => o.assignable && (u != null || o.key == 'kiosk'))
        .toList();
    if (roles.isEmpty) {
      _toast(tr('Anda tidak punya role yang boleh diberikan.'));
      return Future.value(null);
    }
    final isOwner = me.isOwner;
    final username = TextEditingController();
    final password = TextEditingController();
    final name = TextEditingController(text: u?.name);
    var role = (u != null && roles.any((o) => o.key == u.roleKey))
        ? u.roleKey
        : roles.first.key;
    String? outletId =
        u?.outletId ?? (outlets.length == 1 ? outlets.first.id : null);

    return showAppDialog<Map<String, dynamic>>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) {
          final valid =
              (u != null || name.text.trim().isNotEmpty) &&
              (u != null ||
                  (username.text.trim().length >= 3 &&
                      password.text.length >= 8)) &&
              (u != null || !isOwner || outletId != null);
          return AlertDialog(
            title: Text(u == null ? tr('Akun perangkat Absen bersama') : tr('Ubah role {0}', [u.name])),
            content: SizedBox(
              width: 420,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (u != null) ...[
                      Text(
                        tr('Nama, jabatan, outlet, dan PIN diubah di Data Master → Karyawan.'),
                        style: GoogleFonts.plusJakartaSans(
                          fontSize: 13,
                          height: 1.4,
                          color: AppColors.muted,
                        ),
                      ),
                      const SizedBox(height: 12),
                    ],
                    if (u == null) ...[
                      Text(
                        tr('Akun untuk HP/tablet yang dipakai bersama untuk absen. Akun untuk karyawan dibuat dari data karyawan.'),
                        style: GoogleFonts.plusJakartaSans(
                          fontSize: 13,
                          height: 1.4,
                          color: AppColors.muted,
                        ),
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        controller: name,
                        decoration: InputDecoration(
                          labelText: tr('Nama perangkat (mis. Tablet kasir)'),
                        ),
                        onChanged: (_) => setS(() {}),
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        controller: username,
                        autofocus: true,
                        autocorrect: false,
                        decoration: InputDecoration(
                          labelText: tr('Username (huruf, angka, . _ -)'),
                        ),
                        onChanged: (_) => setS(() {}),
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        controller: password,
                        obscureText: true,
                        decoration: InputDecoration(
                          labelText: tr('Password awal (min. 8)'),
                        ),
                        onChanged: (_) => setS(() {}),
                      ),
                      const SizedBox(height: 12),
                    ],
                    DropdownButtonFormField<String>(
                      isExpanded: true, // pilihan bernama panjang tidak overflow
                      initialValue: role,
                      decoration: InputDecoration(labelText: tr('Role')),
                      items: [
                        for (final r in roles)
                          DropdownMenuItem(value: r.key, child: Text(r.name)),
                      ],
                      onChanged: (v) => setS(() => role = v ?? role),
                    ),
                    if (isOwner && u == null) ...[
                      const SizedBox(height: 12),
                      DropdownButtonFormField<String>(
                        initialValue: outletId,
                        isExpanded: true,
                        hint: Text(tr('Pilih outlet')),
                        decoration: InputDecoration(labelText: tr('Outlet')),
                        items: [
                          for (final o in outlets)
                            DropdownMenuItem(value: o.id, child: Text(o.name)),
                        ],
                        onChanged: (v) => setS(() => outletId = v),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: Text(tr('Batal')),
              ),
              FilledButton(
                onPressed: valid
                    ? () => Navigator.pop(ctx, {
                        'username': username.text.trim(),
                        'password': password.text,
                        'name': name.text.trim(),
                        'role': role,
                        'outlet_id': outletId,
                      })
                    : null,
                child: Text(tr('Simpan')),
              ),
            ],
          );
        },
      ),
    );
  }

  Future<void> _create(List<OutletInfo> outlets) async {
    final hasKiosk = ref.read(moduleEnabledProvider('attendance')) &&
        _roleOptions.any((o) => o.assignable && o.key == 'kiosk');
    var kind = 'employee';
    if (hasKiosk) {
      final k = await showModalBottomSheet<String>(
        context: context,
        // daftar aksi bisa lebih tinggi dari 9/16 layar HP: boleh tinggi + digulir
        isScrollControlled: true,
        useSafeArea: true,
        builder: (ctx) => SafeArea(
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                ListTile(
                  leading: const Icon(Icons.badge_outlined),
                  title: Text(tr('Akun untuk karyawan')),
                  subtitle: Text(tr('Pilih dari data karyawan')),
                  onTap: () => Navigator.pop(ctx, 'employee'),
                ),
                ListTile(
                  leading: const Icon(Icons.tablet_android_outlined),
                  title: Text(tr('Akun perangkat Absen bersama')),
                  subtitle: Text(tr('HP/tablet bersama untuk absen dengan PIN')),
                  onTap: () => Navigator.pop(ctx, 'kiosk'),
                ),
              ],
            ),
          ),
        ),
      );
      if (k == null || !mounted) return;
      kind = k;
    }
    if (kind == 'employee') {
      if (await showCreateAccountDialog(context, ref)) {
        _toast(tr('Akun login dibuat'));
        _reload();
      }
      return;
    }
    final r = await _userForm(null, outlets);
    if (r == null) return;
    final isOwner = ref.read(sessionProvider).value!.user.isOwner;
    await _run(() async {
      await ref
          .read(apiClientProvider)
          .post(
            '/users',
            data: {
              'username': r['username'],
              'password': r['password'],
              'name': r['name'],
              'role': r['role'],
              if (isOwner) 'outlet_id': r['outlet_id'],
            },
          );
    }, ok: tr('Akun perangkat dibuat'));
  }

  Future<void> _edit(ManagedUser u, List<OutletInfo> outlets) async {
    final r = await _userForm(u, outlets);
    if (r == null) return;
    await _run(() async {
      await ref
          .read(apiClientProvider)
          .request(
            'PATCH',
            '/users/${u.id}',
            data: {'role': r['role']},
          );
    }, ok: tr('Role diubah'));
  }

  Future<void> _resetPassword(ManagedUser u) async {
    final r = await formDialog(
      context,
      tr('Reset password {0}', [u.name]),
      [tr('Password baru (min. 8 karakter)')],
      obscure: {0},
      okLabel: tr('Reset'),
    );
    if (r == null) return;
    if (r[0].length < 8) {
      _toast(tr('Password minimal 8 karakter'));
      return;
    }
    await _run(() async {
      await ref
          .read(apiClientProvider)
          .post('/users/${u.id}/reset-password', data: {'new_password': r[0]});
    }, ok: tr('Password direset. {0} harus login ulang.', [u.name]));
  }

  Future<void> _actions(ManagedUser u, List<OutletInfo> outlets) async {
    final a = await showModalBottomSheet<String>(
      context: context,
      // daftar aksi bisa lebih tinggi dari 9/16 layar HP: boleh tinggi + digulir
      isScrollControlled: true,
      useSafeArea: true,
      builder: (ctx) => SafeArea(
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                title: Text(
                  u.name,
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                subtitle: Text('${u.username} • ${_roleName(u.roleKey)}'),
              ),
              const Divider(height: 1),
              ListTile(
                leading: const Icon(Icons.edit_outlined),
                title: Text(tr('Ubah role')),
                onTap: () => Navigator.pop(ctx, 'edit'),
              ),
              ListTile(
                leading: const Icon(Icons.lock_reset),
                title: Text(tr('Reset password')),
                onTap: () => Navigator.pop(ctx, 'reset'),
              ),
              ListTile(
                leading: Icon(
                  u.active ? Icons.block : Icons.check_circle_outline,
                  color: u.active ? AppColors.danger : AppColors.success,
                ),
                title: Text(u.active ? tr('Nonaktifkan') : tr('Aktifkan')),
                onTap: () => Navigator.pop(ctx, 'toggle'),
              ),
            ],
          ),
        ),
      ),
    );
    if (a == null || !mounted) return;
    switch (a) {
      case 'edit':
        await _edit(u, outlets);
      case 'reset':
        await _resetPassword(u);
      case 'toggle':
    await _run(() async {
          await ref
              .read(apiClientProvider)
              .post('/users/${u.id}/${u.active ? 'deactivate' : 'activate'}');
        }, ok: u.active ? tr('Akun dinonaktifkan') : tr('Akun diaktifkan'));
    }
  }

  Widget _card(
    ManagedUser u,
    String outletName,
    bool canEdit,
    VoidCallback onTap,
  ) {
    final senior =
        u.roleKey == 'owner' ||
        u.roleKey == 'manager' ||
        u.roleKey == 'head_chef';
    return Material(
      color: u.active ? AppColors.surface : AppColors.divider,
      borderRadius: BorderRadius.circular(14),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: canEdit ? onTap : null,
        child: Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: AppColors.border),
          ),
          child: Row(
            children: [
              CircleAvatar(
                radius: 22,
                backgroundColor: u.active
                    ? AppColors.primary
                    : const Color(0xFFD6CEC2),
                child: Text(
                  _initials(u.name),
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 14,
                    fontWeight: FontWeight.w800,
                    color: Colors.white,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      u.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w700,
                        color: u.active ? AppColors.ink : AppColors.muted,
                      ),
                    ),
                    Text(
                      '@${u.username} • $outletName',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 12,
                        color: AppColors.muted,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      children: [
                        StatusPill(
                          _roleName(u.roleKey),
                          tone: senior ? Tone.info : Tone.neutral,
                        ),
                        if (!u.active)
                          StatusPill(tr('Nonaktif'), tone: Tone.danger),
                      ],
                    ),
                  ],
                ),
              ),
              if (canEdit)
                Icon(Icons.more_vert, size: 20, color: AppColors.muted),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final me = ref.watch(sessionProvider).value?.user;
    if (me == null) return const SizedBox.shrink();

    return Scaffold(
      appBar: RmsAppBar(title: Text(tr('Akun login'))),
      body: FutureBuilder<_Data>(
        future: _future,
        builder: (context, snap) {
          if (snap.connectionState != ConnectionState.done) {
            return const Center(child: AppLoader());
          }
          if (snap.hasError) {
            return Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(errorText(snap.error!)),
                  const SizedBox(height: 12),
                  FilledButton(
                    onPressed: _reload,
                    child: Text(tr('Coba lagi')),
                  ),
                ],
              ),
            );
          }
          final d = snap.data!;
          String outletName(String? id) =>
              d.outlets.where((o) => o.id == id).firstOrNull?.name ??
              (id == null ? tr('Semua outlet') : '-');
          final shown = d.users
              .where(
                (u) =>
                    _query.isEmpty ||
                    u.name.toLowerCase().contains(_query) ||
                    u.username.toLowerCase().contains(_query),
              )
              .toList();
          final inactive = d.users.where((u) => !u.active).length;

          return Scaffold(
            backgroundColor: Colors.transparent,
            floatingActionButton: FloatingActionButton.extended(
              onPressed: d.outlets.isEmpty ? null : () => _create(d.outlets),
              icon: const Icon(Icons.person_add_alt),
              label: Text(tr('Buat akun login')),
            ),
            body: ListView(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 96),
              children: [
                Row(
                  children: [
                    StatusPill(tr('{0} akun', [d.users.length]), tone: Tone.info),
                    const SizedBox(width: 8),
                    if (inactive > 0) StatusPill(tr('{0} nonaktif', [inactive])),
                  ],
                ),
                const SizedBox(height: 12),
                TextField(
                  onChanged: (v) =>
                      setState(() => _query = v.trim().toLowerCase()),
                  decoration: InputDecoration(
                    hintText: tr('Cari nama atau username'),
                    isDense: true,
                    prefixIcon: Icon(Icons.search),
                  ),
                ),
                if (me.isOwner) ...[
                  const SizedBox(height: 12),
                  DropdownButtonFormField<String?>(
                    initialValue: _filterOutlet,
                    isExpanded: true,
                    decoration: InputDecoration(
                      labelText: tr('Filter outlet'),
                    ),
                    items: [
                      DropdownMenuItem<String?>(
                        value: null,
                        child: Text(tr('Semua outlet')),
                      ),
                      for (final o in d.outlets)
                        DropdownMenuItem<String?>(
                          value: o.id,
                          child: Text(o.name),
                        ),
                    ],
                    onChanged: (v) {
                      _filterOutlet = v;
                      _reload();
                    },
                  ),
                ],
                const SizedBox(height: 12),
                if (shown.isEmpty)
                  EmptyState(
                    icon: Icons.people_outline,
                    title: tr('Belum ada akun'),
                  )
                else
                  AdaptiveGrid(
                    minTileWidth: 380,
                    maxColumns: 3,
                    children: [
                      for (final u in shown)
                        _card(
                          u,
                          outletName(u.outletId),
                          canManageUser(me, u, _roleOptions),
                          () => _actions(u, d.outlets),
                        ),
                    ],
                  ),
              ],
            ),
          );
        },
      ),
    );
  }
}
