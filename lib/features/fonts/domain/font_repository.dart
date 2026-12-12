import 'arabic_font_item.dart';

abstract interface class FontRepository {
  Future<List<ArabicFontItem>> loadCatalog({
    String? projectId,
    bool refreshRemote = false,
  });

  Future<bool> ensureFontLoaded({
    required FontSpec spec,
    String? projectId,
    void Function(double progress)? onProgress,
  });

  Future<ArabicFontItem?> importCustomFont({
    required String projectId,
    required String sourceFilePath,
  });

  Future<void> toggleFavorite(String family);

  Future<void> markRecentlyUsed(String family);

  Future<List<FontSpec>> findMissingOfflineFonts(
    List<FontSpec> specs, {
    required String projectId,
  });

  /// Guarantees every font in [specs] is downloaded and registered in Flutter's
  /// FontLoader before rendering TextPainter/Canvas export layers.
  /// Throws [FontUnavailableOfflineException] if any font cannot be loaded.
  Future<void> ensureProjectFontsReady(
    List<FontSpec> specs, {
    required String projectId,
  });
}
