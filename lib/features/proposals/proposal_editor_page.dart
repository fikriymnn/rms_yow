import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:uuid/uuid.dart';

import '../../core/form_dialog.dart';
import '../../core/format.dart';
import '../../core/theme/app_colors.dart';
import '../../core/ui/ui_extra.dart';
import '../../core/ui/ui_kit.dart';
import '../auth/auth_providers.dart';
import '../client/client_providers.dart';
import '../inventory/inventory_models.dart';
import '../inventory/inventory_providers.dart';
import '../menu/category_field.dart';
import '../menu/menu_item.dart';
import '../menu/menu_providers.dart';
import 'menu_proposal.dart';
import 'proposal_providers.dart';
import 'package:rms_yow/core/ui/motion.dart';
import 'package:rms_yow/shell/app_bar.dart';
import 'package:rms_yow/core/l10n/l10n.dart';

class ProposalEditorPage extends ConsumerStatefulWidget {
  const ProposalEditorPage({super.key, this.existing});
  final MenuProposal? existing;
  @override
  ConsumerState<ProposalEditorPage> createState() => _ProposalEditorPageState();
}

class _ProposalEditorPageState extends ConsumerState<ProposalEditorPage> {
  late String _kind = widget.existing?.kind ?? 'new';
  MenuItem? _target;
  late final _name = TextEditingController(text: widget.existing?.name);
  late final _cat = TextEditingController(text: widget.existing?.category);
  late final _desc = TextEditingController(text: widget.existing?.description);
  late final _price = TextEditingController(
    text: widget.existing == null ? '' : rupiahInput(widget.existing!.proposedPrice),
  );
  late bool _withRecipe =
      widget.existing == null || widget.existing!.recipe != null;
  late List<RecipeLine> _lines = [...?widget.existing?.recipe];
  // menu baru tanpa resep (mis. minuman kemasan): tidak memotong stok, tanpa food cost
  late bool _noRecipe = widget.existing?.noRecipe ?? false;

  bool get _recipesOn => ref.read(moduleEnabledProvider('recipes'));

  /// Usulan ini membawa resep?
  bool get _sendsRecipe =>
      _recipesOn && (_kind == 'new' ? !_noRecipe : _withRecipe);

  @override
  void dispose() {
    _name.dispose();
    _cat.dispose();
    _desc.dispose();
    _price.dispose();
    super.dispose();
  }

  void _toast(String m) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));
  }

  void _pickTarget(MenuItem m) {
    setState(() {
      _target = m;
      _name.text = m.name;
      _cat.text = m.category;
      _desc.text = m.description;
      _price.text = rupiahInput(m.price);
      if (_withRecipe && _lines.isEmpty) {
        _lines = [...?ref.read(recipesProvider).value?[m.id]?.lines];
      }
    });
  }

  Future<void> _addLine(List<Ingredient> ings) async {
    final avail = ings
        .where((i) => !_lines.any((l) => l.ingredientId == i.id))
        .toList();
    if (avail.isEmpty) {
      _toast(tr('Tidak ada bahan lain. Tambahkan di Stok → Bahan.'));
      return;
    }
    final ing = await showAppDialog<Ingredient>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: Text(tr('Pilih bahan')),
        children: [
          for (final i in avail)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(ctx, i),
              child: Text('${i.name} (${i.unit})'),
            ),
        ],
      ),
    );
    if (ing == null || !mounted) return;
    final r = await formDialog(
      context,
      ing.name,
      [tr('Takaran per porsi')],
      numeric: {0},
      suffixes: {0: ing.unit},
    );
    final q = r == null ? null : parseNum(r[0]);
    if (q == null || q <= 0) return;
    setState(() => _lines.add(RecipeLine(ingredientId: ing.id, qty: q)));
  }

  Future<void> _editLine(int i, Map<String, Ingredient> ings) async {
    final l = _lines[i];
    final r = await formDialog(
      context,
      ings[l.ingredientId]?.name ?? tr('Takaran'),
      [tr('Takaran per porsi')],
      initial: [qtyPlain(l.qty)],
      numeric: {0},
    );
    final q = r == null ? null : parseNum(r[0]);
    if (q == null || q <= 0) return;
    setState(
      () => _lines[i] = RecipeLine(ingredientId: l.ingredientId, qty: q),
    );
  }

  Future<void> _submit(MenuItem? target) async {
    final user = ref.read(appUserProvider).value;
    if (user == null) return;
    final price = parseRupiah(_price.text);
    if (_kind == 'change' && target == null) {
      _toast(tr('Pilih menu yang ingin diubah'));
      return;
    }
    if (_name.text.trim().isEmpty) {
      _toast(tr('Nama menu wajib diisi'));
      return;
    }
    if (price <= 0) {
      _toast(tr('Harga usulan harus diisi'));
      return;
    }
    final withRecipe = _sendsRecipe;
    if (_kind == 'new' && withRecipe && _lines.isEmpty) {
      _toast(
        tr('Isi resep untuk menghitung food cost, atau nyalakan "Menu ini tanpa resep"'),
      );
      return;
    }
    final existing = widget.existing;
    await ref
        .read(proposalRepositoryProvider)
        .save(
          MenuProposal(
            id: existing?.id ?? const Uuid().v4(),
            kind: _kind,
            targetId: _kind == 'change' ? target!.id : null,
            name: _name.text.trim(),
            category: normalizeCategory(_cat.text, ref.read(menuCategoriesProvider)),
            description: _desc.text.trim(),
            proposedPrice: price,
            recipe: withRecipe ? List.of(_lines) : null,
            noRecipe: _kind == 'new' && _recipesOn ? _noRecipe : null,
            submittedBy: user.uid,
            submittedByName: user.name,
            createdAt:
                existing?.createdAt ?? DateTime.now().millisecondsSinceEpoch,
          ),
        );
    _toast(tr('Usulan dikirim ke owner'));
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final master = [...?ref.watch(menuMasterProvider).value]
      ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    final ings = ref.watch(ingredientsProvider).value ?? <Ingredient>[];
    final ingMap = {for (final i in ings) i.id: i};
    final avg = ref.watch(avgCostProvider);
    final target =
        _target ??
        (widget.existing?.targetId == null
            ? null
            : master
                  .where((m) => m.id == widget.existing!.targetId)
                  .firstOrNull);
    final recipesOn = ref.watch(moduleEnabledProvider('recipes'));
    final showRecipe = _sendsRecipe;
    final cost = foodCostOf(_lines, avg);
    final price = parseRupiah(_price.text);
    final missingPrice = _lines.any((l) => avg[l.ingredientId] == null);
    final pct = price > 0 && _lines.isNotEmpty ? marginPct(price, cost) : null;
    final marginTone = toneColors(
      pct == null
          ? Tone.neutral
          : (pct >= 60
                ? Tone.success
                : (pct >= 30 ? Tone.warning : Tone.danger)),
    );
    final wide = MediaQuery.sizeOf(context).width >= 900;

    final kindCard = SectionCard(
      title: tr('Jenis usulan'),
      child: SegmentedButton<String>(
        showSelectedIcon: false,
        segments: [
          ButtonSegment(value: 'new', label: Text(tr('Menu baru'))),
          ButtonSegment(value: 'change', label: Text(tr('Ubah menu/harga'))),
        ],
        selected: {_kind},
        onSelectionChanged: widget.existing != null
            ? null
            : (v) => setState(() => _kind = v.first),
      ),
    );

    final infoCard = SectionCard(
      title: tr('Informasi menu'),
      child: Column(
        children: [
          if (_kind == 'change') ...[
            DropdownButtonFormField<String>(
              initialValue: target?.id,
              isExpanded: true,
              decoration: InputDecoration(labelText: tr('Menu yang diubah')),
              items: [
                for (final m in master)
                  DropdownMenuItem(
                    value: m.id,
                    child: Text('${m.name} • ${rupiah.format(m.price)}'),
                  ),
              ],
              onChanged: widget.existing != null
                  ? null
                  : (id) {
                      final m = master.where((x) => x.id == id).firstOrNull;
                      if (m != null) _pickTarget(m);
                    },
            ),
            const SizedBox(height: 12),
          ],
          TextField(
            controller: _name,
            decoration: InputDecoration(labelText: tr('Nama menu')),
          ),
          const SizedBox(height: 12),
          CategoryField(
            controller: _cat,
            categories: ref.watch(menuCategoriesProvider),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _desc,
            maxLines: 2,
            decoration: InputDecoration(labelText: tr('Deskripsi')),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _price,
            keyboardType: TextInputType.number,
            inputFormatters: const [ThousandsInputFormatter()],
            decoration: InputDecoration(
              labelText: tr('Harga usulan (Rp)'),
              prefixText: tr('Rp '),
              helperText: tr('Harga final ditetapkan owner saat menyetujui'),
            ),
            onChanged: (_) => setState(() {}),
          ),
        ],
      ),
    );

    final recipeCard = SectionCard(
      title: tr('Resep per porsi'),
      trailing: showRecipe
          ? TextButton.icon(
              onPressed: () => _addLine(ings),
              icon: const Icon(Icons.add, size: 18),
              label: Text(tr('Tambah bahan')),
            )
          : null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (_kind == 'new')
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(tr('Menu ini tanpa resep')),
              subtitle: Text(
                tr('Mis. minuman kemasan: penjualan tidak memotong stok bahan.'),
              ),
              value: _noRecipe,
              onChanged: (v) => setState(() => _noRecipe = v),
            ),
          if (_kind == 'change')
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(tr('Ikut ubah resep')),
              value: _withRecipe,
              onChanged: (v) => setState(() {
                _withRecipe = v;
                if (v && _lines.isEmpty && target != null) {
                  _lines = [
                    ...?ref.read(recipesProvider).value?[target.id]?.lines,
                  ];
                }
              }),
            ),
          if (showRecipe) ...[
            if (_lines.isEmpty)
              EmptyState(
                icon: Icons.menu_book_outlined,
                title: tr('Belum ada bahan'),
                message: tr('Ketuk "Tambah bahan"'),
              ),
            for (var i = 0; i < _lines.length; i++)
              Container(
                margin: const EdgeInsets.only(bottom: 8),
                decoration: BoxDecoration(
                  color: AppColors.bg,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: AppColors.border),
                ),
                child: InkWell(
                  borderRadius: BorderRadius.circular(12),
                  onTap: () => _editLine(i, ingMap),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(12, 8, 4, 8),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                ingMap[_lines[i].ingredientId]?.name ??
                                    tr('(bahan dihapus)'),
                                style: GoogleFonts.plusJakartaSans(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              if (avg[_lines[i].ingredientId] == null)
                                Text(
                                  tr('belum ada harga beli'),
                                  style: GoogleFonts.plusJakartaSans(
                                    fontSize: 12,
                                    color: AppColors.danger,
                                  ),
                                ),
                            ],
                          ),
                        ),
                        Text(
                          '${qtyText(_lines[i].qty)} ${ingMap[_lines[i].ingredientId]?.unit ?? ''}',
                          style: GoogleFonts.plusJakartaSans(
                            fontSize: 13,
                            color: AppColors.muted,
                          ),
                        ),
                        IconButton(
                          tooltip: tr('Hapus'),
                          icon: const Icon(Icons.close, size: 20),
                          onPressed: () => setState(() => _lines.removeAt(i)),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
          ],
        ],
      ),
    );

    final form = ListView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
      children: [
        kindCard,
        const SizedBox(height: 12),
        infoCard,
        if (recipesOn) ...[const SizedBox(height: 12), recipeCard],
      ],
    );

    final warning = missingPrice
        ? Container(
            margin: const EdgeInsets.only(top: 10),
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: AppColors.roseSoft,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Text(
              tr('Sebagian bahan belum punya harga beli, food cost bisa lebih rendah dari sebenarnya.'),
              style: GoogleFonts.plusJakartaSans(
                fontSize: 12,
                color: AppColors.primary,
              ),
            ),
          )
        : const SizedBox.shrink();

    final summaryCard = Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (showRecipe)
            Container(
              padding: const EdgeInsets.symmetric(vertical: 14),
              decoration: BoxDecoration(
                color: marginTone.bg,
                borderRadius: BorderRadius.circular(14),
              ),
              child: Column(
                children: [
                  Text(
                    tr('Margin pada harga usulan'),
                    style: GoogleFonts.plusJakartaSans(
                      fontSize: 12.5,
                      color: AppColors.muted,
                    ),
                  ),
                  Text(
                    pct == null ? '-' : '$pct%',
                    style: GoogleFonts.plusJakartaSans(
                      fontSize: 30,
                      fontWeight: FontWeight.w800,
                      color: marginTone.fg,
                    ),
                  ),
                ],
              ),
            ),
          if (showRecipe) ...[
            const SizedBox(height: 10),
            KvRow(tr('Food cost per porsi'), rupiah.format(cost.round())),
          ],
          KvRow(tr('Harga usulan'), price > 0 ? rupiah.format(price) : '-'),
          warning,
          const SizedBox(height: 14),
          FilledButton(
            onPressed: () => _submit(target),
            child: Text(tr('Kirim ke owner')),
          ),
        ],
      ),
    );

    final bottomBar = Container(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
      decoration: BoxDecoration(
        color: AppColors.surface,
        border: Border(top: BorderSide(color: AppColors.border)),
      ),
      child: SafeArea(
        top: false,
        child: Row(
          children: [
            if (showRecipe)
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      tr('Food cost {0}', [rupiah.format(cost.round())]),
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 13,
                        color: AppColors.muted,
                      ),
                    ),
                    Text(
                      pct == null ? tr('Margin -') : tr('Margin {0}%', [pct]),
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                        color: marginTone.fg,
                      ),
                    ),
                  ],
                ),
              )
            else
              const Spacer(),
            FilledButton(
              style: FilledButton.styleFrom(minimumSize: const Size(160, 48)),
              onPressed: () => _submit(target),
              child: Text(tr('Kirim ke owner')),
            ),
          ],
        ),
      ),
    );

    return Scaffold(
      appBar: RmsAppBar(
        title: Text(widget.existing == null ? tr('Usulan baru') : tr('Edit usulan')),
      ),
      body: wide
          ? Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: form),
                SizedBox(
                  width: 380,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(0, 16, 16, 16),
                    child: summaryCard,
                  ),
                ),
              ],
            )
          : form,
      bottomNavigationBar: wide ? null : bottomBar,
    );
  }
}
