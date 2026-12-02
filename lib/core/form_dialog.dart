import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:rms_yow/core/format.dart';
import 'package:rms_yow/core/ui/motion.dart';
import 'package:rms_yow/core/l10n/l10n.dart';

/// Dialog isian generik. Return nilai tiap kolom (sudah di-trim), atau null.
Future<List<String>?> formDialog(
  BuildContext context,
  String title,
  List<String> labels, {
  List<String>? initial,
  Set<int> numeric = const {},
  String? okLabel,
  String? hint,
  Set<int> obscure = const {},
  Set<int> money = const {},
  Map<int, String> helpers = const {},
  Map<int, String> suffixes = const {},
  Set<int> phone = const {},
  Set<int> digits = const {},
}) {
  final cs = [
    for (var i = 0; i < labels.length; i++)
      TextEditingController(text: initial?[i] ?? ''),
  ];
  return showAppDialog<List<String>>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(title),
      content: ConstrainedBox(
        // tablet: dialog tidak melebar sepanjang layar
        constraints: const BoxConstraints(maxWidth: 440),
        child: SizedBox(
        width: double.maxFinite, // isi selebar dialog (tanpa ini dialog menyempit di tablet)
        child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (hint != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Text(hint, style: Theme.of(ctx).textTheme.bodySmall),
              ),
            for (var i = 0; i < labels.length; i++)
              Padding(
                // jarak antar isian: label melayang tidak menempel ke kotak di atasnya
                padding: EdgeInsets.only(top: i == 0 ? 4 : 14),
                child: TextField(
                controller: cs[i],
                autofocus: i == 0,
                textInputAction: i == labels.length - 1 ? TextInputAction.done : TextInputAction.next,
                keyboardType: digits.contains(i)
                    ? TextInputType.number
                    : phone.contains(i)
                    ? TextInputType.phone
                    : money.contains(i)
                    ? TextInputType.number
                    : numeric.contains(i)
                    ? const TextInputType.numberWithOptions(decimal: true)
                    : null,
                // nominal Rupiah: titik ribuan otomatis; baca dengan parseRupiah
                inputFormatters: money.contains(i)
                    ? const [ThousandsInputFormatter()]
                    : digits.contains(i)
                    ? [FilteringTextInputFormatter.digitsOnly]
                    : null,
                decoration: InputDecoration(
                  labelText: labels[i],
                  prefixText: money.contains(i) ? tr('Rp ') : null,
                  suffixText: suffixes[i],
                  helperText: helpers[i],
                ),
                obscureText: obscure.contains(i),
              ),
              ),
          ],
        ),
        ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx),
          child: Text(tr('Batal')),
        ),
        FilledButton(
          onPressed: () =>
              Navigator.pop(ctx, [for (final c in cs) c.text.trim()]),
          child: Text(okLabel ?? tr('Simpan')),
        ),
      ],
    ),
  );
}
