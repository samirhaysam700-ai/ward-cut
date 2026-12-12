import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/storage/project_file_store.dart';
import '../domain/arabic_font_item.dart';
import '../domain/font_repository.dart';

class ArabicFontRepository implements FontRepository {
  ArabicFontRepository({required ProjectFileStore fileStore})
      : _fileStore = fileStore;

  final ProjectFileStore _fileStore;

  static const _kFavoritesKey = 'ward_cut_favorite_fonts';
  static const _kRecentKey = 'ward_cut_recent_fonts';
  static const _kRemoteCatalogCacheKey = 'ward_cut_remote_arabic_fonts_v1';
  static const _kGoogleMetadataUrl = 'https://fonts.google.com/metadata/fonts';

  final Set<String> _registeredKeys = {};

  Future<Directory> _fontsCacheDir() async {
    final docs = await getApplicationDocumentsDirectory();
    final dir = Directory(p.join(docs.path, 'ward_cut_fonts'));
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  Future<Directory> _projectFontsDir(String projectId) async {
    final base = await _fileStore.projectDir(projectId);
    final dir = Directory(p.join(base.path, 'fonts'));
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  static String _safeFamilySlug(String family) {
    return family.replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '_');
  }

  Future<File> _cachedFontFile(String family, int weight) async {
    final root = await _fontsCacheDir();
    final famDir = Directory(p.join(root.path, _safeFamilySlug(family)));
    if (!await famDir.exists()) {
      await famDir.create(recursive: true);
    }
    return File(p.join(famDir.path, 'w$weight.ttf'));
  }

  /// Parses official Google Fonts metadata JSON and filters for the `arabic` subset.
  static List<ArabicFontItem> parseGoogleMetadataJson(String rawBody) {
    var cleaned = rawBody.trim();
    if (cleaned.startsWith(")]}'")) {
      final nl = cleaned.indexOf('\n');
      if (nl != -1) cleaned = cleaned.substring(nl + 1);
    }
    final decoded = jsonDecode(cleaned);
    if (decoded is! Map<String, dynamic>) return const [];
    final list = (decoded['familyMetadataList'] as List?) ?? const [];

    final items = <ArabicFontItem>[];
    for (final raw in list) {
      if (raw is! Map) continue;
      final map = Map<String, dynamic>.from(raw);
      final subsets = List<String>.from((map['subsets'] as List?) ?? const []);
      if (!subsets.contains('arabic')) continue;

      final family = (map['family'] as String?)?.trim() ?? '';
      if (family.isEmpty) continue;

      final fontsMap = (map['fonts'] as Map?) ?? const {};
      final weights = fontsMap.keys
          .map((k) => int.tryParse(k.toString()))
          .whereType<int>()
          .where((w) => w >= 100 && w <= 900)
          .toSet()
          .toList()
        ..sort();

      items.add(
        ArabicFontItem(
          family: family,
          category: _classifyFamily(family, (map['category'] as String?) ?? ''),
          weights: weights.isEmpty ? const [400] : weights,
          license: 'SIL OFL 1.1',
          isBundled: FontSpec.bundledOfflineFamilies.contains(family),
        ),
      );
    }
    items.sort((a, b) => a.family.compareTo(b.family));
    return items;
  }

  static ArabicFontCategory _classifyFamily(String family, String googleCat) {
    final f = family.toLowerCase();
    if (f.contains('kufi') ||
        f.contains('kufam') ||
        f.contains('qahiri') ||
        f.contains('reem')) {
      return ArabicFontCategory.kufi;
    }
    if (f.contains('ruqaa') || f.contains('aref') || f.contains('rakkas')) {
      return ArabicFontCategory.ruqaa;
    }
    if (f.contains('nastaliq') ||
        f.contains('thuluth') ||
        f.contains('diwani') ||
        f.contains('amiri') ||
        f.contains('scheherazade') ||
        f.contains('katibeh') ||
        f.contains('mirza') ||
        f.contains('gulzar') ||
        f.contains('alkalami')) {
      return ArabicFontCategory.thuluthDiwani;
    }
    if (f.contains('naskh') ||
        f.contains('lateef') ||
        f.contains('harmattan') ||
        f.contains('markazi') ||
        f.contains('mada')) {
      return ArabicFontCategory.naskh;
    }
    if (f.contains('lalezar') ||
        f.contains('jomhuria') ||
        f.contains('blaka') ||
        f.contains('changa') ||
        f.contains('el messiri') ||
        f.contains('baloo') ||
        f.contains('fustat')) {
      return ArabicFontCategory.displayBold;
    }
    if (googleCat == 'Handwriting' ||
        f.contains('marhey') ||
        f.contains('lemonada') ||
        f.contains('vibes')) {
      return ArabicFontCategory.handwriting;
    }
    if (googleCat == 'Serif') return ArabicFontCategory.naskh;
    if (googleCat == 'Display') return ArabicFontCategory.displayBold;
    return ArabicFontCategory.modern;
  }

  @override
  Future<List<ArabicFontItem>> loadCatalog({
    String? projectId,
    bool refreshRemote = false,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    final favorites = (prefs.getStringList(_kFavoritesKey) ?? const []).toSet();
    final recents = prefs.getStringList(_kRecentKey) ?? const [];

    // 1. Load bundled verified snapshot first (always available offline)
    final bundledJson =
        await rootBundle.loadString('assets/fonts/arabic_fonts_catalog.json');
    final decoded = jsonDecode(bundledJson) as Map<String, dynamic>;
    final byFamily = <String, ArabicFontItem>{};

    for (final raw in (decoded['fonts'] as List? ?? const [])) {
      if (raw is! Map) continue;
      final map = Map<String, dynamic>.from(raw);
      final fam = (map['family'] as String?) ?? '';
      if (fam.isEmpty) continue;
      final weights = ((map['weights'] as List?) ?? const [400])
          .map((w) => (w as num).toInt())
          .toList()
        ..sort();
      byFamily[fam] = ArabicFontItem(
        family: fam,
        category: ArabicFontItem.parseCategory(map['category'] as String?),
        weights: weights.isEmpty ? const [400] : weights,
        license: (map['license'] as String?) ?? 'SIL OFL 1.1',
        isBundled: (map['bundled'] as bool?) ??
            FontSpec.bundledOfflineFamilies.contains(fam),
      );
    }

    // 2. Merge cached or freshly fetched live Google Fonts Arabic subset
    String? remotePayload = prefs.getString(_kRemoteCatalogCacheKey);
    if (refreshRemote) {
      try {
        final resp = await http
            .get(Uri.parse(_kGoogleMetadataUrl))
            .timeout(const Duration(seconds: 12));
        if (resp.statusCode == 200 && resp.body.isNotEmpty) {
          remotePayload = resp.body;
          await prefs.setString(_kRemoteCatalogCacheKey, remotePayload);
        }
      } catch (_) {
        // Offline or network issue: gracefully keep bundled/cached catalog
      }
    }

    if (remotePayload != null && remotePayload.isNotEmpty) {
      try {
        for (final item in parseGoogleMetadataJson(remotePayload)) {
          byFamily[item.family] = item;
        }
      } catch (_) {}
    }

    // 3. Scan locally downloaded weights on disk
    final cacheRoot = await _fontsCacheDir();
    final result = <ArabicFontItem>[];
    for (final item in byFamily.values) {
      final downloaded = <int>{};
      final famDir = Directory(
        p.join(cacheRoot.path, _safeFamilySlug(item.family)),
      );
      if (await famDir.exists()) {
        await for (final entity in famDir.list()) {
          if (entity is File) {
            final base = p.basenameWithoutExtension(entity.path);
            if (base.startsWith('w')) {
              final w = int.tryParse(base.substring(1));
              if (w != null && await entity.length() > 1024) {
                downloaded.add(w);
              }
            }
          }
        }
      }
      final recentIdx = recents.indexOf(item.family);
      result.add(
        item.copyWith(
          downloadedWeights: downloaded,
          isFavorite: favorites.contains(item.family),
          recentOrder: recentIdx >= 0 ? recentIdx : null,
        ),
      );
    }

    // 4. Scan user-imported custom fonts (.ttf / .otf) for this project
    if (projectId != null) {
      final customDir = await _projectFontsDir(projectId);
      if (await customDir.exists()) {
        await for (final entity in customDir.list()) {
          if (entity is File) {
            final ext = p.extension(entity.path).toLowerCase();
            if (ext == '.ttf' || ext == '.otf') {
              final fileName = p.basename(entity.path);
              final label = p.basenameWithoutExtension(entity.path);
              final recentIdx = recents.indexOf(label);
              result.add(
                ArabicFontItem(
                  family: label,
                  category: ArabicFontCategory.custom,
                  weights: const [400],
                  license: 'User Font',
                  isCustom: true,
                  customFileName: fileName,
                  downloadedWeights: const {400},
                  isFavorite: favorites.contains(label),
                  recentOrder: recentIdx >= 0 ? recentIdx : null,
                ),
              );
            }
          }
        }
      }
    }

    result.sort((a, b) {
      if (a.isBundled != b.isBundled) return a.isBundled ? -1 : 1;
      return a.family.compareTo(b.family);
    });
    return result;
  }

  @override
  Future<bool> ensureFontLoaded({
    required FontSpec spec,
    String? projectId,
    void Function(double progress)? onProgress,
  }) async {
    if (spec.isBundledDefaultWeight) {
      return true;
    }

    final regKey = spec.effectiveFlutterFamily;
    if (_registeredKeys.contains(regKey)) {
      return true;
    }

    // Custom project font (.ttf / .otf)
    if (spec.isCustom &&
        projectId != null &&
        spec.customFileName != null &&
        spec.customFileName!.isNotEmpty) {
      final dir = await _projectFontsDir(projectId);
      final file = File(p.join(dir.path, spec.customFileName!));
      if (!await file.exists()) return false;
      final bytes = await file.readAsBytes();
      await _registerBytes(regKey, bytes);
      return true;
    }

    // Check disk cache first (works 100% offline after first download)
    final cachedFile = await _cachedFontFile(spec.family, spec.weightValue);
    if (await cachedFile.exists() && await cachedFile.length() > 1024) {
      final bytes = await cachedFile.readAsBytes();
      await _registerBytes(regKey, bytes);
      return true;
    }

    // Download on demand from Google Fonts CSS2 API (TTF format)
    try {
      onProgress?.call(0.05);
      final ttfUrl = await _resolveGoogleTtfUrl(spec.family, spec.weightValue);
      if (ttfUrl == null) return false;

      final client = http.Client();
      try {
        final req = http.Request('GET', Uri.parse(ttfUrl));
        final resp = await client.send(req).timeout(const Duration(seconds: 25));
        if (resp.statusCode != 200) return false;

        final total = resp.contentLength ?? 0;
        final chunks = <int>[];
        await for (final chunk in resp.stream) {
          chunks.addAll(chunk);
          if (total > 0) {
            onProgress?.call((chunks.length / total).clamp(0.05, 0.95));
          }
        }
        final bytes = Uint8List.fromList(chunks);
        if (bytes.length < 1024) return false;

        await cachedFile.writeAsBytes(bytes, flush: true);
        await _registerBytes(regKey, bytes);
        onProgress?.call(1.0);
        return true;
      } finally {
        client.close();
      }
    } catch (_) {
      return false;
    }
  }

  Future<String?> _resolveGoogleTtfUrl(String family, int weight) async {
    final encoded = Uri.encodeQueryComponent(family);
    final cssUri = Uri.parse(
      'https://fonts.googleapis.com/css2?family=$encoded:wght@$weight&display=swap',
    );
    // Classic mobile UA prompts Google Fonts to return direct .ttf URLs.
    final resp = await http.get(
      cssUri,
      headers: const {
        'User-Agent':
            'Mozilla/5.0 (Linux; U; Android 4.4; en-us) AppleWebKit/534.30',
      },
    ).timeout(const Duration(seconds: 15));
    if (resp.statusCode != 200) return null;

    final matches =
        RegExp(r'url\((https://[^)]+\.(?:ttf|otf))\)').allMatches(resp.body);
    if (matches.isEmpty) return null;
    // Last block in Google Fonts CSS2 corresponds to Arabic/default full script.
    return matches.last.group(1);
  }

  Future<void> _registerBytes(String flutterFamilyKey, Uint8List bytes) async {
    final loader = FontLoader(flutterFamilyKey);
    loader.addFont(Future.value(ByteData.sublistView(bytes)));
    await loader.load();
    _registeredKeys.add(flutterFamilyKey);
  }

  @override
  Future<ArabicFontItem?> importCustomFont({
    required String projectId,
    required String sourceFilePath,
  }) async {
    final src = File(sourceFilePath);
    if (!await src.exists()) return null;
    final ext = p.extension(sourceFilePath).toLowerCase();
    if (ext != '.ttf' && ext != '.otf') return null;

    final targetDir = await _projectFontsDir(projectId);
    final rawName = p.basename(sourceFilePath);
    final safeFileName = rawName.replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_');
    final destFile = File(p.join(targetDir.path, safeFileName));
    final bytes = await src.readAsBytes();
    await destFile.writeAsBytes(bytes, flush: true);

    final label = p.basenameWithoutExtension(safeFileName);
    final spec = FontSpec(
      family: label,
      weightValue: 400,
      isCustom: true,
      customFileName: safeFileName,
    );
    await _registerBytes(spec.effectiveFlutterFamily, bytes);
    await markRecentlyUsed(label);

    return ArabicFontItem(
      family: label,
      category: ArabicFontCategory.custom,
      weights: const [400],
      license: 'User Font',
      isCustom: true,
      customFileName: safeFileName,
      downloadedWeights: const {400},
    );
  }

  @override
  Future<void> toggleFavorite(String family) async {
    final prefs = await SharedPreferences.getInstance();
    final list = <String>[...(prefs.getStringList(_kFavoritesKey) ?? const <String>[])];
    if (list.contains(family)) {
      list.remove(family);
    } else {
      list.add(family);
    }
    await prefs.setStringList(_kFavoritesKey, list);
  }

  @override
  Future<void> markRecentlyUsed(String family) async {
    final prefs = await SharedPreferences.getInstance();
    final list = <String>[...(prefs.getStringList(_kRecentKey) ?? const <String>[])]
      ..remove(family)
      ..insert(0, family);
    if (list.length > 10) {
      list.removeRange(10, list.length);
    }
    await prefs.setStringList(_kRecentKey, list);
  }

  @override
  Future<List<FontSpec>> findMissingOfflineFonts(
    List<FontSpec> specs, {
    required String projectId,
  }) async {
    final missing = <FontSpec>[];
    final seen = <FontSpec>{};
    for (final spec in specs) {
      if (!seen.add(spec)) continue;
      if (spec.isBundledDefaultWeight) continue;

      if (spec.isCustom && spec.customFileName != null) {
        final dir = await _projectFontsDir(projectId);
        final file = File(p.join(dir.path, spec.customFileName!));
        if (!await file.exists()) {
          missing.add(spec);
        }
        continue;
      }

      final file = await _cachedFontFile(spec.family, spec.weightValue);
      if (!await file.exists() || await file.length() <= 1024) {
        missing.add(spec);
      }
    }
    return missing;
  }

  @override
  Future<void> ensureProjectFontsReady(
    List<FontSpec> specs, {
    required String projectId,
  }) async {
    final failed = <String>[];
    final unique = specs.toSet();
    for (final spec in unique) {
      final ok = await ensureFontLoaded(spec: spec, projectId: projectId);
      if (!ok) {
        failed.add('${spec.family} (${spec.weightValue})');
      }
    }
    if (failed.isNotEmpty) {
      throw FontUnavailableOfflineException(failed);
    }
  }
}
