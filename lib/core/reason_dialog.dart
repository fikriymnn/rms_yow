import 'package:flutter/material.dart';
import 'package:rms_yow/core/ui/motion.dart';
import 'package:rms_yow/core/l10n/l10n.dart';

/// Dialog alasan wajib (min. 3 karakter). Return null jika dibatalkan.
Future<String?> askReason(BuildContext context, String title) {
  final c = TextEditingController();
  return showAppDialog<String>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setS) => AlertDialog(
        title: Text(title),
        content: TextField(
          controller: c,
          autofocus: true,
          decoration: InputDecoration(labelText: tr('Alasan (wajib)')),
          onChanged: (_) => setS(() {}),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(tr('Batal')),
          ),
          FilledButton(
            onPressed: c.text.trim().length < 3
                ? null
                : () => Navigator.pop(ctx, c.text.trim()),
            child: Text(tr('Konfirmasi')),
          ),
        ],
      ),
    ),
  );
}
