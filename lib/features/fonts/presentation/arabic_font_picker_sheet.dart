import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/ward_theme.dart';
import '../../../l10n/app_localizations.dart';
import '../domain/arabic_font_item.dart';
import 'font_picker_controller.dart';

class ArabicFontPickerSheet extends ConsumerStatefulWidget {
  const ArabicFontPickerSheet({
    super.key,
    required this.projectId,
    required this.initialFont,
  });

  final String projectId;
  final FontSpec initialFont;

  static Future<FontSpec?> show(
    BuildContext context, {
    required String projectId,
    required FontSpec initialFont,
  }) {
    return showModalBottomSheet<FontSpec>(
      context: context,
      isScrollControlled: true,
      builder: (_) => ArabicFontPickerSheet(
        projectId: projectId,
        initialFont: initialFont,
      ),
    );
  }

  @override
  ConsumerState<ArabicFontPickerSheet> createState() =>
      _ArabicFontPickerSheetState();
}

class _ArabicFontPickerSheetState extends ConsumerState<ArabicFontPickerSheet> {
  late FontSpec _selectedSpec;
  final TextEditingController _searchController = TextEditingController();

  @override
  void initState() {
    super.initState();
    _selectedSpec = widget.initialFont;
    Future.microtask(() {
      ref.read(fontPickerControllerProvider.notifier).loadCatalog(
            projectId: widget.projectId,
            refreshRemote: true,
          );
    });
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _selectFontWeight(ArabicFontItem item, int weight) async {
    final l10n = AppLocalizations.of(context);
    final ok = await ref
        .read(fontPickerControllerProvider.notifier)
        .ensureAndDownloadWeight(item: item, weight: weight);
    if (!mounted) return;
    if (ok) {
      setState(() => _selectedSpec = item.toSpec(weight: weight));
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(l10n.fontDownloadFailed)),
      );
    }
  }

  Future<void> _importCustomFont() async {
    final l10n = AppLocalizations.of(context);
    final file = await FilePicker.pickFile(
      type: FileType.custom,
      allowedExtensions: ['ttf', 'otf'],
    );
    final path = file?.path;
    if (path == null || path.isEmpty || !mounted) return;
    final imported = await ref
        .read(fontPickerControllerProvider.notifier)
        .importCustomFont(path);
    if (!mounted) return;
    if (imported != null) {
      setState(() => _selectedSpec = imported.toSpec());
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(l10n.customFontImported)),
      );
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(l10n.importFailed)),
      );
    }
  }

  String _categoryLabel(AppLocalizations l10n, ArabicFontCategory cat) {
    return switch (cat) {
      ArabicFontCategory.all => l10n.fontCatAll,
      ArabicFontCategory.kufi => l10n.fontCatKufi,
      ArabicFontCategory.naskh => l10n.fontCatNaskh,
      ArabicFontCategory.ruqaa => l10n.fontCatRuqaa,
      ArabicFontCategory.thuluthDiwani => l10n.fontCatThuluthDiwani,
      ArabicFontCategory.modern => l10n.fontCatModern,
      ArabicFontCategory.displayBold => l10n.fontCatDisplayBold,
      ArabicFontCategory.handwriting => l10n.fontCatHandwriting,
      ArabicFontCategory.custom => l10n.fontCatCustom,
    };
  }

  String _weightLabel(int weight) {
    return switch (weight) {
      100 => 'رفيع جداً 100',
      200 => 'خفيف جداً 200',
      300 => 'خفيف 300',
      400 => 'عادي 400',
      500 => 'متوسط 500',
      600 => 'شبه عريض 600',
      700 => 'عريض 700',
      800 => 'عريض جداً 800',
      900 => 'أسود 900',
      _ => '$weight',
    };
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final state = ref.watch(fontPickerControllerProvider);
    final controller = ref.read(fontPickerControllerProvider.notifier);

    final selectedItem = state.items.cast<ArabicFontItem?>().firstWhere(
          (i) => i?.family == _selectedSpec.family,
          orElse: () => null,
        );

    final pinnedFavorites = state.favoriteItems;
    final pinnedRecents = state.recentItems;
    final filtered = state.filteredItems;

    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.of(context).size.height * 0.88,
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: WardTheme.border,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Text(
                    l10n.arabicFontsTitle,
                    style: Theme.of(context)
                        .textTheme
                        .titleMedium
                        ?.copyWith(fontWeight: FontWeight.w700),
                  ),
                  const Spacer(),
                  TextButton.icon(
                    onPressed: _importCustomFont,
                    icon: const Icon(Icons.upload_file_rounded, size: 18),
                    label: Text(l10n.importCustomFontLabel),
                  ),
                ],
              ),
              // Live Arabic Shaping & Bidi Preview Banner
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                decoration: BoxDecoration(
                  color: WardTheme.background,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: WardTheme.accent.withValues(alpha: 0.45)),
                ),
                child: Column(
                  children: [
                    Text(
                      'مَرحباً بِكَ في Ward Cut — تَصميمٌ عَربيّ 2026',
                      textAlign: TextAlign.center,
                      textDirection: TextDirection.rtl,
                      style: TextStyle(
                        fontFamily: _selectedSpec.effectiveFlutterFamily,
                        fontWeight: _selectedSpec.fontWeight,
                        fontSize: 19,
                        color: WardTheme.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '${_selectedSpec.family} • ${_weightLabel(_selectedSpec.weightValue)}',
                      style: const TextStyle(
                        fontSize: 11,
                        color: WardTheme.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 10),
              // Weight selector for currently selected font
              if (selectedItem != null && selectedItem.weights.length > 1) ...[
                SizedBox(
                  height: 36,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    itemCount: selectedItem.weights.length,
                    separatorBuilder: (_, __) => const SizedBox(width: 6),
                    itemBuilder: (_, idx) {
                      final w = selectedItem.weights[idx];
                      final isSel = _selectedSpec.weightValue == w;
                      final dlKey = '${selectedItem.family}_$w';
                      final isDl = state.downloadingProgress.containsKey(dlKey);
                      return ChoiceChip(
                        label: Text(isDl ? '...' : _weightLabel(w)),
                        selected: isSel,
                        selectedColor: WardTheme.accent,
                        backgroundColor: WardTheme.surfaceElevated,
                        labelStyle: TextStyle(
                          fontSize: 11,
                          color: isSel ? Colors.white : WardTheme.textPrimary,
                        ),
                        onSelected: (_) => _selectFontWeight(selectedItem, w),
                      );
                    },
                  ),
                ),
                const SizedBox(height: 8),
              ],
              // Search field
              TextField(
                controller: _searchController,
                onChanged: controller.setSearchQuery,
                decoration: InputDecoration(
                  hintText: l10n.searchFontsHint,
                  prefixIcon: const Icon(Icons.search_rounded, size: 20),
                  isDense: true,
                  filled: true,
                  fillColor: WardTheme.surfaceElevated,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: BorderSide.none,
                  ),
                ),
              ),
              const SizedBox(height: 8),
              // Category filter chips
              SizedBox(
                height: 36,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  itemCount: ArabicFontCategory.values.length,
                  separatorBuilder: (_, __) => const SizedBox(width: 6),
                  itemBuilder: (_, i) {
                    final cat = ArabicFontCategory.values[i];
                    final sel = state.selectedCategory == cat;
                    return ChoiceChip(
                      label: Text(_categoryLabel(l10n, cat)),
                      selected: sel,
                      selectedColor: WardTheme.accent,
                      backgroundColor: WardTheme.surfaceElevated,
                      labelStyle: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        color: sel ? Colors.white : WardTheme.textPrimary,
                      ),
                      onSelected: (_) => controller.setCategory(cat),
                    );
                  },
                ),
              ),
              const SizedBox(height: 8),
              // Font List (Favorites & Recents at top when unfiltered)
              Expanded(
                child: state.isLoading && state.items.isEmpty
                    ? const Center(
                        child: CircularProgressIndicator(color: WardTheme.accent),
                      )
                    : ListView(
                        children: [
                          if (state.searchQuery.isEmpty &&
                              state.selectedCategory == ArabicFontCategory.all) ...[
                            if (pinnedFavorites.isNotEmpty) ...[
                              _SectionHeader(l10n.favoriteFontsSection),
                              ...pinnedFavorites.map((item) => _buildTile(
                                    item: item,
                                    state: state,
                                    controller: controller,
                                  )),
                            ],
                            if (pinnedRecents.isNotEmpty) ...[
                              _SectionHeader(l10n.recentFontsSection),
                              ...pinnedRecents.map((item) => _buildTile(
                                    item: item,
                                    state: state,
                                    controller: controller,
                                  )),
                            ],
                            _SectionHeader(
                              '${l10n.allFontsSection} (${filtered.length})',
                            ),
                          ],
                          ...filtered.map((item) => _buildTile(
                                item: item,
                                state: state,
                                controller: controller,
                              )),
                        ],
                      ),
              ),
              const SizedBox(height: 10),
              ElevatedButton(
                onPressed: () => Navigator.of(context).pop(_selectedSpec),
                child: Text(l10n.applyLabel),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildTile({
    required ArabicFontItem item,
    required FontPickerState state,
    required FontPickerController controller,
  }) {
    final l10n = AppLocalizations.of(context);
    final defWeight = item.defaultWeight;
    final isSelected = _selectedSpec.family == item.family;
    final isOffline = item.isWeightAvailableOffline(defWeight);
    final dlKey = '${item.family}_$defWeight';
    final progress = state.downloadingProgress[dlKey];
    final isDownloading = progress != null;
    final specForPreview = item.toSpec(weight: defWeight);

    return Container(
      margin: const EdgeInsets.only(bottom: 6),
      decoration: BoxDecoration(
        color: isSelected ? WardTheme.accentSoft : WardTheme.surfaceElevated,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: isSelected ? WardTheme.accent : WardTheme.border,
          width: isSelected ? 1.8 : 1,
        ),
      ),
      child: ListTile(
        dense: true,
        onTap: () => _selectFontWeight(item, defWeight),
        title: Text(
          item.family,
          style: TextStyle(
            fontFamily: isOffline ? specForPreview.effectiveFlutterFamily : null,
            fontSize: 15,
            fontWeight: FontWeight.w700,
          ),
        ),
        subtitle: Text(
          isOffline ? 'أبجد هوز — ${item.family}' : l10n.tapToDownloadFont,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontFamily: isOffline ? specForPreview.effectiveFlutterFamily : null,
            fontSize: 12,
            color: WardTheme.textSecondary,
          ),
        ),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (isDownloading)
              SizedBox(
                width: 22,
                height: 22,
                child: CircularProgressIndicator(
                  value: progress > 0.05 ? progress : null,
                  strokeWidth: 2.2,
                  color: WardTheme.accent,
                ),
              )
            else if (isOffline)
              const Icon(
                Icons.offline_pin_rounded,
                color: WardTheme.success,
                size: 20,
              )
            else
              IconButton(
                visualDensity: VisualDensity.compact,
                icon: const Icon(
                  Icons.download_for_offline_outlined,
                  color: WardTheme.textSecondary,
                  size: 20,
                ),
                onPressed: () => _selectFontWeight(item, defWeight),
              ),
            IconButton(
              visualDensity: VisualDensity.compact,
              icon: Icon(
                item.isFavorite
                    ? Icons.star_rounded
                    : Icons.star_border_rounded,
                color:
                    item.isFavorite ? WardTheme.warning : WardTheme.textSecondary,
                size: 20,
              ),
              onPressed: () => controller.toggleFavorite(item.family),
            ),
          ],
        ),
      ),
    );
  }
}

class _SectionHeader extends StatelessWidget {
  const _SectionHeader(this.title);

  final String title;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 6, bottom: 6, right: 4),
      child: Text(
        title,
        style: const TextStyle(
          fontSize: 11.5,
          fontWeight: FontWeight.w700,
          color: WardTheme.textSecondary,
        ),
      ),
    );
  }
}
