import 'package:rms_yow/core/l10n/l10n.dart';

/// Satu aksi pada sebuah fitur, mis. fitur "menu" punya aksi create/read/...
class PermAction {
  const PermAction(this.key, this.label, this.permission, [this.help = '']);
  final String key;
  final String label;
  final String permission; // "menu.create"
  final String help; // petunjuk singkat kegunaan izin ini

  factory PermAction.fromJson(Map<String, dynamic> m) => PermAction(
    m['key'] as String,
    m['label'] as String,
    m['permission'] as String,
    m['help'] as String? ?? '',
  );
}

class PermFeature {
  const PermFeature(this.key, this.label, this.group, this.actions, [this.description = '']);
  final String key;
  final String label;
  final String group;
  final List<PermAction> actions;
  final String description; // penjelasan fitur

  factory PermFeature.fromJson(Map<String, dynamic> m) => PermFeature(
    m['key'] as String,
    m['label'] as String,
    m['group'] as String,
    [
      for (final a in m['actions'] as List<dynamic>)
        PermAction.fromJson(a as Map<String, dynamic>),
    ],
    m['description'] as String? ?? '',
  );
}

/// Master data role dari server.
class RoleInfo {
  const RoleInfo({
    required this.key,
    required this.name,
    required this.description,
    required this.isSystem,
    required this.isStaff,
    required this.locked,
    required this.permissions,
    required this.userCount,
  });
  final String key;
  final String name;
  final String description;
  final bool isSystem; // dibuat otomatis saat klien dibuat (boleh dihapus owner bila tidak dipakai)
  final bool isStaff; // boleh dikelola manager outlet
  final bool locked; // owner: tidak bisa diubah
  final Set<String> permissions;
  final int userCount;

  factory RoleInfo.fromJson(Map<String, dynamic> m) => RoleInfo(
    key: m['key'] as String,
    name: m['name'] as String? ?? '',
    description: m['description'] as String? ?? '',
    isSystem: m['is_system'] as bool? ?? false,
    isStaff: m['is_staff'] as bool? ?? false,
    locked: m['locked'] as bool? ?? false,
    permissions: {
      for (final p in (m['permissions'] as List<dynamic>? ?? const []))
        p as String,
    },
    userCount: (m['user_count'] as num?)?.toInt() ?? 0,
  );
}

/// Pilihan role di form pengguna.
class RoleOption {
  const RoleOption(this.key, this.name, this.assignable);
  final String key;
  final String name;
  final bool assignable; // boleh diberikan oleh pengguna yang sedang login

  factory RoleOption.fromJson(Map<String, dynamic> m) => RoleOption(
    m['key'] as String,
    m['name'] as String? ?? m['key'] as String,
    m['assignable'] as bool? ?? false,
  );
}

/// Nama tampilan sebuah role; cadangan: label peran bawaan, lalu key-nya.
String roleNameOf(String key, List<RoleOption> options) {
  for (final o in options) {
    if (o.key == key) return localRoleName(key, o.name);
  }
  return localRoleName(key, kBuiltInRoleLabels[key] ?? '');
}

const kBuiltInRoleLabels = {
  'owner': 'Owner',
  'manager': 'Manager',
  'head_chef': 'Head Chef',
  'cashier': 'Kasir',
  'waiter': 'Waiter',
  'kitchen': 'Kitchen',
  'warehouse': 'Gudang',
};

/// Template hak akses dari server (head chef, supervisor, kasir, dll.) untuk form Role baru.
class RoleTemplate {
  const RoleTemplate({
    required this.key,
    required this.name,
    required this.description,
    required this.isStaff,
    required this.permissions,
  });
  final String key;
  final String name;
  final String description;
  final bool isStaff;
  final Set<String> permissions;

  factory RoleTemplate.fromJson(Map<String, dynamic> m) => RoleTemplate(
    key: m['key'] as String,
    name: m['name'] as String? ?? '',
    description: m['description'] as String? ?? '',
    isStaff: m['is_staff'] as bool? ?? false,
    permissions: {
      for (final p in (m['permissions'] as List<dynamic>? ?? const [])) p as String,
    },
  );
}
