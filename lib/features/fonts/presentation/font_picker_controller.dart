import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/providers/app_providers.dart';
import '../domain/arabic_font_item.dart';

class FontPickerState {
  const FontPickerState({
    this.items = const [],
    this.isLoading = false,
    this.searchQuery = '',
    this.selectedCategory = ArabicFontCategory.all,
    this.downloadingProgress = const {},
    this.errorKey,
  });

  final List<ArabicFontItem> items;
  final bool isLoading;
  final String searchQuery;
  final ArabicFontCategory selectedCategory;
  final Map<String, double> downloadingProgress;
  final String? errorKey;

  List<ArabicFontItem> get favoriteItems =>
      items.where((i) => i.isFavorite).toList();

  List<ArabicFontItem> get recentItems {
    final list = items.where((i) => i.recentOrder != null).toList()
      ..sort((a, b) => (a.recentOrder ?? 999).compareTo(b.recentOrder ?? 999));
    return list;
  }

  List<ArabicFontItem> get filteredItems {
    final q = searchQuery.trim().toLowerCase();
    return items.where((item) {
      if (selectedCategory != ArabicFontCategory.all &&
          item.category != selectedCategory) {
        return false;
      }
      if (q.isNotEmpty && !item.family.toLowerCase().contains(q)) {
        return false;
      }
      return true;
    }).toList();
  }

  FontPickerState copyWith({
    List<ArabicFontItem>? items,
    bool? isLoading,
    String? searchQuery,
    ArabicFontCategory? selectedCategory,
    Map<String, double>? downloadingProgress,
    String? errorKey,
    bool clearError = false,
  }) {
    return FontPickerState(
      items: items ?? this.items,
      isLoading: isLoading ?? this.isLoading,
      searchQuery: searchQuery ?? this.searchQuery,
      selectedCategory: selectedCategory ?? this.selectedCategory,
      downloadingProgress: downloadingProgress ?? this.downloadingProgress,
      errorKey: clearError ? null : (errorKey ?? this.errorKey),
    );
  }
}

class FontPickerController extends Notifier<FontPickerState> {
  String? _projectId;

  @override
  FontPickerState build() => const FontPickerState();

  Future<void> loadCatalog({
    required String projectId,
    bool refreshRemote = false,
  }) async {
    _projectId = projectId;
    state = state.copyWith(isLoading: true, clearError: true);
    final repo = ref.read(fontRepositoryProvider);
    final items = await repo.loadCatalog(
      projectId: projectId,
      refreshRemote: refreshRemote,
    );
    if (!ref.mounted) return;
    state = state.copyWith(items: items, isLoading: false);

    // Pre-register already-cached offline weights silently (no network calls!)
    for (final item in items) {
      if (item.isCustom) {
        repo.ensureFontLoaded(spec: item.toSpec(), projectId: projectId);
      } else {
        for (final w in item.downloadedWeights) {
          repo.ensureFontLoaded(spec: item.toSpec(weight: w), projectId: projectId);
        }
      }
    }
  }

  void setSearchQuery(String query) {
    state = state.copyWith(searchQuery: query);
  }

  void setCategory(ArabicFontCategory category) {
    state = state.copyWith(selectedCategory: category);
  }

  Future<bool> ensureAndDownloadWeight({
    required ArabicFontItem item,
    required int weight,
  }) async {
    final key = '${item.family}_$weight';
    final repo = ref.read(fontRepositoryProvider);
    final spec = item.toSpec(weight: weight);

    state = state.copyWith(
      clearError: true,
      downloadingProgress: {...state.downloadingProgress, key: 0.05},
    );

    final ok = await repo.ensureFontLoaded(
      spec: spec,
      projectId: _projectId,
      onProgress: (p) {
        if (!ref.mounted) return;
        state = state.copyWith(
          downloadingProgress: {...state.downloadingProgress, key: p},
        );
      },
    );

    if (!ref.mounted) return false;
    final nextMap = {...state.downloadingProgress}..remove(key);

    if (ok) {
      await repo.markRecentlyUsed(item.family);
      final updatedItems = state.items.map((it) {
        if (it.family != item.family) return it;
        return it.copyWith(
          downloadedWeights: {...it.downloadedWeights, weight},
          recentOrder: 0,
        );
      }).toList();
      state = state.copyWith(
        items: updatedItems,
        downloadingProgress: nextMap,
      );
      return true;
    } else {
      state = state.copyWith(
        downloadingProgress: nextMap,
        errorKey: 'download_failed',
      );
      return false;
    }
  }

  Future<void> toggleFavorite(String family) async {
    await ref.read(fontRepositoryProvider).toggleFavorite(family);
    if (!ref.mounted) return;
    final updated = state.items.map((it) {
      if (it.family != family) return it;
      return it.copyWith(isFavorite: !it.isFavorite);
    }).toList();
    state = state.copyWith(items: updated);
  }

  Future<ArabicFontItem?> importCustomFont(String filePath) async {
    final pid = _projectId;
    if (pid == null) return null;
    final imported = await ref
        .read(fontRepositoryProvider)
        .importCustomFont(projectId: pid, sourceFilePath: filePath);
    if (!ref.mounted || imported == null) return null;
    await loadCatalog(projectId: pid);
    return imported;
  }
}

final fontPickerControllerProvider =
    NotifierProvider<FontPickerController, FontPickerState>(
  FontPickerController.new,
);
