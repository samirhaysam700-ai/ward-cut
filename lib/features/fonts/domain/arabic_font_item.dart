import 'package:flutter/painting.dart';

enum ArabicFontCategory {
  all,
  kufi,
  naskh,
  ruqaa,
  thuluthDiwani,
  modern,
  displayBold,
  handwriting,
  custom,
}

/// Lightweight font reference stored inside [WardProject] (by family name and
/// weight, never by raw binary data) so projects reload reliably across devices.
class FontSpec {
  const FontSpec({
    this.family = 'Cairo',
    this.weightValue = 400,
    this.isCustom = false,
    this.customFileName,
  });

  final String family;
  final int weightValue;
  final bool isCustom;
  final String? customFileName;

  static const Set<String> bundledOfflineFamilies = {
    'Cairo',
    'Tajawal',
    'Almarai',
    'Amiri',
    'Noto Naskh Arabic',
    'Changa',
    'El Messiri',
    'Lalezar',
    'Reem Kufi',
    'Markazi Text',
    'Harmattan',
    'Rakkas',
  };

  bool get isBundledDefaultWeight =>
      !isCustom &&
      weightValue == 400 &&
      bundledOfflineFamilies.contains(family);

  /// The exact Flutter font family key used by [TextStyle] and [FontLoader].
  String get effectiveFlutterFamily {
    if (isCustom && customFileName != null && customFileName!.isNotEmpty) {
      return 'ward_custom_$customFileName';
    }
    if (isBundledDefaultWeight) {
      return family;
    }
    return '${family}_w$weightValue';
  }

  FontWeight get fontWeight {
    return switch (weightValue) {
      100 => FontWeight.w100,
      200 => FontWeight.w200,
      300 => FontWeight.w300,
      400 => FontWeight.w400,
      500 => FontWeight.w500,
      600 => FontWeight.w600,
      700 => FontWeight.w700,
      800 => FontWeight.w800,
      900 => FontWeight.w900,
      _ => FontWeight.w400,
    };
  }

  FontSpec copyWith({
    String? family,
    int? weightValue,
    bool? isCustom,
    String? customFileName,
  }) {
    return FontSpec(
      family: family ?? this.family,
      weightValue: weightValue ?? this.weightValue,
      isCustom: isCustom ?? this.isCustom,
      customFileName: customFileName ?? this.customFileName,
    );
  }

  Map<String, dynamic> toJson() => {
        'family': family,
        'weightValue': weightValue,
        'isCustom': isCustom,
        'customFileName': customFileName,
      };

  factory FontSpec.fromJson(Map<String, dynamic> json) => FontSpec(
        family: (json['family'] as String?) ?? 'Cairo',
        weightValue: ((json['weightValue'] as int?) ?? 400).clamp(100, 900),
        isCustom: (json['isCustom'] as bool?) ?? false,
        customFileName: json['customFileName'] as String?,
      );

  @override
  bool operator ==(Object other) {
    return other is FontSpec &&
        other.family == family &&
        other.weightValue == weightValue &&
        other.isCustom == isCustom &&
        other.customFileName == customFileName;
  }

  @override
  int get hashCode =>
      Object.hash(family, weightValue, isCustom, customFileName);
}

class ArabicFontItem {
  const ArabicFontItem({
    required this.family,
    required this.category,
    this.weights = const [400],
    this.license = 'SIL OFL 1.1',
    this.isBundled = false,
    this.isCustom = false,
    this.customFileName,
    this.downloadedWeights = const {},
    this.isFavorite = false,
    this.recentOrder,
  });

  final String family;
  final ArabicFontCategory category;
  final List<int> weights;
  final String license;
  final bool isBundled;
  final bool isCustom;
  final String? customFileName;
  final Set<int> downloadedWeights;
  final bool isFavorite;
  final int? recentOrder;

  int get defaultWeight => weights.contains(400) ? 400 : weights.first;

  bool isWeightAvailableOffline(int weight) {
    if (isCustom) return true;
    if (isBundled && weight == 400) return true;
    return downloadedWeights.contains(weight);
  }

  bool get isAnyWeightOffline =>
      isBundled || isCustom || downloadedWeights.isNotEmpty;

  FontSpec toSpec({int? weight}) {
    final chosenWeight = weight ?? defaultWeight;
    return FontSpec(
      family: family,
      weightValue: chosenWeight,
      isCustom: isCustom,
      customFileName: customFileName,
    );
  }

  ArabicFontItem copyWith({
    String? family,
    ArabicFontCategory? category,
    List<int>? weights,
    String? license,
    bool? isBundled,
    bool? isCustom,
    String? customFileName,
    Set<int>? downloadedWeights,
    bool? isFavorite,
    int? recentOrder,
  }) {
    return ArabicFontItem(
      family: family ?? this.family,
      category: category ?? this.category,
      weights: weights ?? this.weights,
      license: license ?? this.license,
      isBundled: isBundled ?? this.isBundled,
      isCustom: isCustom ?? this.isCustom,
      customFileName: customFileName ?? this.customFileName,
      downloadedWeights: downloadedWeights ?? this.downloadedWeights,
      isFavorite: isFavorite ?? this.isFavorite,
      recentOrder: recentOrder ?? this.recentOrder,
    );
  }

  static ArabicFontCategory parseCategory(String? raw) {
    return switch (raw) {
      'kufi' => ArabicFontCategory.kufi,
      'naskh' => ArabicFontCategory.naskh,
      'ruqaa' => ArabicFontCategory.ruqaa,
      'thuluth_diwani' || 'thuluthDiwani' => ArabicFontCategory.thuluthDiwani,
      'display_bold' || 'displayBold' => ArabicFontCategory.displayBold,
      'handwriting' => ArabicFontCategory.handwriting,
      'custom' => ArabicFontCategory.custom,
      _ => ArabicFontCategory.modern,
    };
  }
}

class FontUnavailableOfflineException implements Exception {
  const FontUnavailableOfflineException(this.missingFamilies);

  final List<String> missingFamilies;
}
