import '../../fonts/domain/arabic_font_item.dart';

enum CaptionLanguageMode {
  auto,
  arabic,
  english,
}

enum CaptionNumeralStyle {
  western,
  arabicIndic,
}

enum CaptionLineLayout {
  oneWord,
  twoWords,
  twoLines,
}

enum CaptionAnimation {
  fade,
  pop,
  bounce,
  slide,
  typewriter,
  wave,
}

enum CaptionStyleCategory {
  karaoke,
  reelsWord,
  cleanBar,
  coloredBg,
  neon,
  threeD,
  strokeShadow,
  handDrawn,
  emojiAuto,
  emphasisScale,
}

enum CaptionHighlightMode {
  none,
  color,
  backgroundPill,
  scale,
  underline,
  wordOnly,
}

class CaptionWord {
  const CaptionWord({
    required this.id,
    required this.text,
    required this.startMs,
    required this.endMs,
    this.isEmphasized = false,
    this.emoji,
  });

  final String id;
  final String text;
  final int startMs;
  final int endMs;
  final bool isEmphasized;
  final String? emoji;

  CaptionWord copyWith({
    String? id,
    String? text,
    int? startMs,
    int? endMs,
    bool? isEmphasized,
    String? emoji,
    bool clearEmoji = false,
  }) {
    return CaptionWord(
      id: id ?? this.id,
      text: text ?? this.text,
      startMs: startMs ?? this.startMs,
      endMs: endMs ?? this.endMs,
      isEmphasized: isEmphasized ?? this.isEmphasized,
      emoji: clearEmoji ? null : (emoji ?? this.emoji),
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'text': text,
        'startMs': startMs,
        'endMs': endMs,
        'isEmphasized': isEmphasized,
        'emoji': emoji,
      };

  factory CaptionWord.fromJson(Map<String, dynamic> json) => CaptionWord(
        id: (json['id'] as String?) ?? '',
        text: (json['text'] as String?) ?? '',
        startMs: (json['startMs'] as int?) ?? 0,
        endMs: (json['endMs'] as int?) ?? 500,
        isEmphasized: (json['isEmphasized'] as bool?) ?? false,
        emoji: json['emoji'] as String?,
      );
}

class CaptionSegment {
  const CaptionSegment({
    required this.id,
    required this.startMs,
    required this.endMs,
    required this.words,
    this.language = 'ar',
  });

  final String id;
  final int startMs;
  final int endMs;
  final List<CaptionWord> words;
  final String language;

  int get durationMs => (endMs - startMs).clamp(150, 600000);
  String get fullText => words.map((w) => w.text).join(' ').trim();

  int activeWordIndexAt(int timelineMs) {
    if (words.isEmpty) return -1;
    for (var i = 0; i < words.length; i++) {
      if (timelineMs >= words[i].startMs && timelineMs <= words[i].endMs) {
        return i;
      }
    }
    if (timelineMs < words.first.startMs) return 0;
    return words.length - 1;
  }

  CaptionSegment copyWith({
    String? id,
    int? startMs,
    int? endMs,
    List<CaptionWord>? words,
    String? language,
  }) {
    return CaptionSegment(
      id: id ?? this.id,
      startMs: startMs ?? this.startMs,
      endMs: endMs ?? this.endMs,
      words: words ?? this.words,
      language: language ?? this.language,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'startMs': startMs,
        'endMs': endMs,
        'words': words.map((w) => w.toJson()).toList(),
        'language': language,
      };

  factory CaptionSegment.fromJson(Map<String, dynamic> json) => CaptionSegment(
        id: (json['id'] as String?) ?? '',
        startMs: (json['startMs'] as int?) ?? 0,
        endMs: (json['endMs'] as int?) ?? 1000,
        words: ((json['words'] as List?) ?? const [])
            .map((w) => CaptionWord.fromJson(Map<String, dynamic>.from(w as Map)))
            .toList(),
        language: (json['language'] as String?) ?? 'ar',
      );
}

class CaptionStylePreset {
  const CaptionStylePreset({
    required this.id,
    required this.nameAr,
    required this.category,
    this.font = const FontSpec(family: 'Cairo', weightValue: 400),
    this.fontSize = 34.0,
    this.textColor = 0xFFFFFFFF,
    this.gradientEndColor,
    this.activeWordColor = 0xFFFFD60A,
    this.activeWordBgColor = 0x00000000,
    this.strokeColor = 0xFF000000,
    this.strokeWidth = 2.5,
    this.shadowColor = 0xAA000000,
    this.shadowBlur = 6.0,
    this.shadowOffsetY = 3.0,
    this.backgroundColor = 0x00000000,
    this.borderRadius = 10.0,
    this.wordSpacing = 6.0,
    this.lineHeight = 1.35,
    this.posX = 0.5,
    this.posY = 0.80,
    this.opacity = 1.0,
    this.animation = CaptionAnimation.pop,
    this.highlightMode = CaptionHighlightMode.color,
    this.autoEmoji = false,
    this.emphasizeImportantWords = false,
    this.is3D = false,
    this.isNeon = false,
    this.isUserTemplate = false,
  });

  final String id;
  final String nameAr;
  final CaptionStyleCategory category;
  final FontSpec font;
  final double fontSize;
  final int textColor;
  final int? gradientEndColor;
  final int activeWordColor;
  final int activeWordBgColor;
  final int strokeColor;
  final double strokeWidth;
  final int shadowColor;
  final double shadowBlur;
  final double shadowOffsetY;
  final int backgroundColor;
  final double borderRadius;
  final double wordSpacing;
  final double lineHeight;
  final double posX;
  final double posY;
  final double opacity;
  final CaptionAnimation animation;
  final CaptionHighlightMode highlightMode;
  final bool autoEmoji;
  final bool emphasizeImportantWords;
  final bool is3D;
  final bool isNeon;
  final bool isUserTemplate;

  CaptionStylePreset copyWith({
    String? id,
    String? nameAr,
    CaptionStyleCategory? category,
    FontSpec? font,
    double? fontSize,
    int? textColor,
    int? gradientEndColor,
    bool clearGradient = false,
    int? activeWordColor,
    int? activeWordBgColor,
    int? strokeColor,
    double? strokeWidth,
    int? shadowColor,
    double? shadowBlur,
    double? shadowOffsetY,
    int? backgroundColor,
    double? borderRadius,
    double? wordSpacing,
    double? lineHeight,
    double? posX,
    double? posY,
    double? opacity,
    CaptionAnimation? animation,
    CaptionHighlightMode? highlightMode,
    bool? autoEmoji,
    bool? emphasizeImportantWords,
    bool? is3D,
    bool? isNeon,
    bool? isUserTemplate,
  }) {
    return CaptionStylePreset(
      id: id ?? this.id,
      nameAr: nameAr ?? this.nameAr,
      category: category ?? this.category,
      font: font ?? this.font,
      fontSize: (fontSize ?? this.fontSize).clamp(16.0, 96.0),
      textColor: textColor ?? this.textColor,
      gradientEndColor:
          clearGradient ? null : (gradientEndColor ?? this.gradientEndColor),
      activeWordColor: activeWordColor ?? this.activeWordColor,
      activeWordBgColor: activeWordBgColor ?? this.activeWordBgColor,
      strokeColor: strokeColor ?? this.strokeColor,
      strokeWidth: (strokeWidth ?? this.strokeWidth).clamp(0.0, 12.0),
      shadowColor: shadowColor ?? this.shadowColor,
      shadowBlur: (shadowBlur ?? this.shadowBlur).clamp(0.0, 30.0),
      shadowOffsetY: (shadowOffsetY ?? this.shadowOffsetY).clamp(0.0, 14.0),
      backgroundColor: backgroundColor ?? this.backgroundColor,
      borderRadius: (borderRadius ?? this.borderRadius).clamp(0.0, 32.0),
      wordSpacing: (wordSpacing ?? this.wordSpacing).clamp(2.0, 24.0),
      lineHeight: (lineHeight ?? this.lineHeight).clamp(1.0, 2.2),
      posX: (posX ?? this.posX).clamp(0.1, 0.9),
      posY: (posY ?? this.posY).clamp(0.12, 0.92),
      opacity: (opacity ?? this.opacity).clamp(0.1, 1.0),
      animation: animation ?? this.animation,
      highlightMode: highlightMode ?? this.highlightMode,
      autoEmoji: autoEmoji ?? this.autoEmoji,
      emphasizeImportantWords:
          emphasizeImportantWords ?? this.emphasizeImportantWords,
      is3D: is3D ?? this.is3D,
      isNeon: isNeon ?? this.isNeon,
      isUserTemplate: isUserTemplate ?? this.isUserTemplate,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'nameAr': nameAr,
        'category': category.name,
        'font': font.toJson(),
        'fontSize': fontSize,
        'textColor': textColor,
        'gradientEndColor': gradientEndColor,
        'activeWordColor': activeWordColor,
        'activeWordBgColor': activeWordBgColor,
        'strokeColor': strokeColor,
        'strokeWidth': strokeWidth,
        'shadowColor': shadowColor,
        'shadowBlur': shadowBlur,
        'shadowOffsetY': shadowOffsetY,
        'backgroundColor': backgroundColor,
        'borderRadius': borderRadius,
        'wordSpacing': wordSpacing,
        'lineHeight': lineHeight,
        'posX': posX,
        'posY': posY,
        'opacity': opacity,
        'animation': animation.name,
        'highlightMode': highlightMode.name,
        'autoEmoji': autoEmoji,
        'emphasizeImportantWords': emphasizeImportantWords,
        'is3D': is3D,
        'isNeon': isNeon,
        'isUserTemplate': isUserTemplate,
      };

  factory CaptionStylePreset.fromJson(Map<String, dynamic> json) =>
      CaptionStylePreset(
        id: (json['id'] as String?) ?? 'karaoke_rose',
        nameAr: (json['nameAr'] as String?) ?? 'كاريوكي وردي',
        category: CaptionStyleCategory.values.firstWhere(
          (c) => c.name == json['category'],
          orElse: () => CaptionStyleCategory.karaoke,
        ),
        font: json['font'] is Map
            ? FontSpec.fromJson(Map<String, dynamic>.from(json['font'] as Map))
            : const FontSpec(family: 'Cairo', weightValue: 400),
        fontSize: ((json['fontSize'] as num?) ?? 34.0).toDouble(),
        textColor: (json['textColor'] as int?) ?? 0xFFFFFFFF,
        gradientEndColor: json['gradientEndColor'] as int?,
        activeWordColor: (json['activeWordColor'] as int?) ?? 0xFFFFD60A,
        activeWordBgColor: (json['activeWordBgColor'] as int?) ?? 0x00000000,
        strokeColor: (json['strokeColor'] as int?) ?? 0xFF000000,
        strokeWidth: ((json['strokeWidth'] as num?) ?? 2.5).toDouble(),
        shadowColor: (json['shadowColor'] as int?) ?? 0xAA000000,
        shadowBlur: ((json['shadowBlur'] as num?) ?? 6.0).toDouble(),
        shadowOffsetY: ((json['shadowOffsetY'] as num?) ?? 3.0).toDouble(),
        backgroundColor: (json['backgroundColor'] as int?) ?? 0x00000000,
        borderRadius: ((json['borderRadius'] as num?) ?? 10.0).toDouble(),
        wordSpacing: ((json['wordSpacing'] as num?) ?? 6.0).toDouble(),
        lineHeight: ((json['lineHeight'] as num?) ?? 1.35).toDouble(),
        posX: ((json['posX'] as num?) ?? 0.5).toDouble(),
        posY: ((json['posY'] as num?) ?? 0.80).toDouble(),
        opacity: ((json['opacity'] as num?) ?? 1.0).toDouble(),
        animation: CaptionAnimation.values.firstWhere(
          (a) => a.name == json['animation'],
          orElse: () => CaptionAnimation.pop,
        ),
        highlightMode: CaptionHighlightMode.values.firstWhere(
          (h) => h.name == json['highlightMode'],
          orElse: () => CaptionHighlightMode.color,
        ),
        autoEmoji: (json['autoEmoji'] as bool?) ?? false,
        emphasizeImportantWords:
            (json['emphasizeImportantWords'] as bool?) ?? false,
        is3D: (json['is3D'] as bool?) ?? false,
        isNeon: (json['isNeon'] as bool?) ?? false,
        isUserTemplate: (json['isUserTemplate'] as bool?) ?? false,
      );
}

class CaptionTrackSettings {
  const CaptionTrackSettings({
    required this.style,
    this.numeralStyle = CaptionNumeralStyle.western,
    this.preserveDiacritics = true,
    this.lineLayout = CaptionLineLayout.twoLines,
  });

  final CaptionStylePreset style;
  final CaptionNumeralStyle numeralStyle;
  final bool preserveDiacritics;
  final CaptionLineLayout lineLayout;

  CaptionTrackSettings copyWith({
    CaptionStylePreset? style,
    CaptionNumeralStyle? numeralStyle,
    bool? preserveDiacritics,
    CaptionLineLayout? lineLayout,
  }) {
    return CaptionTrackSettings(
      style: style ?? this.style,
      numeralStyle: numeralStyle ?? this.numeralStyle,
      preserveDiacritics: preserveDiacritics ?? this.preserveDiacritics,
      lineLayout: lineLayout ?? this.lineLayout,
    );
  }

  Map<String, dynamic> toJson() => {
        'style': style.toJson(),
        'numeralStyle': numeralStyle.name,
        'preserveDiacritics': preserveDiacritics,
        'lineLayout': lineLayout.name,
      };

  factory CaptionTrackSettings.fromJson(Map<String, dynamic> json) =>
      CaptionTrackSettings(
        style: json['style'] is Map
            ? CaptionStylePreset.fromJson(
                Map<String, dynamic>.from(json['style'] as Map),
              )
            : const CaptionStylePreset(
                id: 'karaoke_rose',
                nameAr: 'كاريوكي وردي',
                category: CaptionStyleCategory.karaoke,
              ),
        numeralStyle: CaptionNumeralStyle.values.firstWhere(
          (n) => n.name == json['numeralStyle'],
          orElse: () => CaptionNumeralStyle.western,
        ),
        preserveDiacritics: (json['preserveDiacritics'] as bool?) ?? true,
        lineLayout: CaptionLineLayout.values.firstWhere(
          (l) => l.name == json['lineLayout'],
          orElse: () => CaptionLineLayout.twoLines,
        ),
      );
}
