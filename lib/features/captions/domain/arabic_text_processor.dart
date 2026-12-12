import 'caption_models.dart';

class ArabicTextProcessor {
  const ArabicTextProcessor._();

  static const _westernDigits = '0123456789';
  static const _arabicIndicDigits = '٠١٢٣٤٥٦٧٨٩';

  static final RegExp _diacriticsRegex =
      RegExp(r'[\u064B-\u065F\u0670\u06D6-\u06ED]');

  static const Map<String, String> _keywordEmojis = {
    'فلوس': '💰',
    'مال': '💰',
    'أرباح': '💸',
    'دولار': '💵',
    'مجاني': '🎁',
    'مجانا': '🎁',
    'نار': '🔥',
    'قوي': '🔥',
    'جامد': '🔥',
    'رهيب': '🔥',
    'حب': '❤️',
    'بحب': '❤️',
    'قلب': '❤️',
    'فكرة': '💡',
    'سر': '🤫',
    'نصيحة': '💡',
    'فيديو': '🎬',
    'مونتاج': '🎬',
    'تصوير': '🎥',
    'كاميرا': '📷',
    'وقت': '⏱️',
    'سريع': '⚡',
    'بسرعة': '⚡',
    'فورا': '⚡',
    'صح': '✅',
    'ممتاز': '✅',
    'رائع': '✨',
    'نجاح': '🏆',
    'هدف': '🎯',
    'غلط': '❌',
    'خطأ': '❌',
    'تحذير': '⚠️',
    'مهم': '❗',
    'انتبه': '⚠️',
    'ضحك': '😂',
    'موسيقى': '🎵',
    'صوت': '🎙️',
    'موبايل': '📱',
    'تطبيق': '📱',
    'نجوم': '⭐',
    'money': '💰',
    'fire': '🔥',
    'video': '🎬',
    'fast': '⚡',
    'important': '❗',
    'tip': '💡',
    'love': '❤️',
  };

  static const Set<String> _emphasisStems = {
    'مهم',
    'جداً',
    'جدا',
    'سر',
    'فوراً',
    'أفضل',
    'أقوى',
    'أهم',
    'مستحيل',
    'مجاني',
    'مجاناً',
    'تحذير',
    'انتبه',
    'فعلاً',
    'لازم',
    'ضروري',
    'الآن',
    'حصري',
    'amazing',
    'secret',
    'free',
    'important',
    'never',
    'always',
  };

  /// Converts numerals between Western (123) and Arabic-Indic (١٢٣).
  static String convertNumerals(String input, CaptionNumeralStyle style) {
    final buf = StringBuffer();
    for (var i = 0; i < input.length; i++) {
      final ch = input[i];
      if (style == CaptionNumeralStyle.arabicIndic) {
        final idx = _westernDigits.indexOf(ch);
        buf.write(idx >= 0 ? _arabicIndicDigits[idx] : ch);
      } else {
        final idx = _arabicIndicDigits.indexOf(ch);
        buf.write(idx >= 0 ? _westernDigits[idx] : ch);
      }
    }
    return buf.toString();
  }

  static String stripDiacritics(String input) {
    return input.replaceAll(_diacriticsRegex, '');
  }

  /// Applies clean Arabic punctuation & common ASR error corrections ("تحسين الكابشن")
  /// while preserving kashida and valid diacritics.
  static String improveCaptionText(String raw) {
    var text = raw.trim().replaceAll(RegExp(r'\s+'), ' ');
    if (text.isEmpty) return text;

    const replacements = <String, String>{
      'ان شاء الله': 'إن شاء الله',
      'انشاء الله': 'إن شاء الله',
      'مشاء الله': 'ما شاء الله',
      'ماشاء الله': 'ما شاء الله',
      'اللة': 'الله',
      'واللة': 'والله',
      'يارب': 'يا رب',
      'عشان كده': 'عشان كدا',
      'علي ': 'على ',
      'الي ': 'إلى ',
      'حتي ': 'حتى ',
      'في ال ': 'في ال',
      ' ?': '؟',
      '?': '؟',
      ' ,': '،',
      ',': '،',
      ' .': '.',
      ' !': '!',
      ' ؟': '؟',
    };

    replacements.forEach((wrong, right) {
      text = text.replaceAll(wrong, right);
    });

    // Ensure proper space after Arabic punctuation
    text = text.replaceAllMapped(
      RegExp(r'([،؟!.])([^\s\d])'),
      (m) => '${m.group(1)} ${m.group(2)}',
    );

    // Add Arabic question mark for obvious Arabic question openers without end mark
    final hasTerminal = RegExp(r'[.؟!…]$').hasMatch(text);
    final startsQuestion = RegExp(
      r'^(هل|كيف|لماذا|متى|أين|ماذا|ليه|إزاي|ازاي|فين|امتى|إمتى|إيه)\s',
    ).hasMatch(text);
    if (!hasTerminal && startsQuestion) {
      text = '$text؟';
    }

    return text.trim();
  }

  static String? detectEmojiForWord(String rawWord) {
    final cleaned = stripDiacritics(rawWord)
        .toLowerCase()
        .replaceAll(RegExp(r'[^\p{L}\p{N}]', unicode: true), '');
    if (cleaned.isEmpty) return null;
    if (_keywordEmojis.containsKey(cleaned)) {
      return _keywordEmojis[cleaned];
    }
    if (cleaned.startsWith('ال') && cleaned.length > 3) {
      final noAl = cleaned.substring(2);
      if (_keywordEmojis.containsKey(noAl)) {
        return _keywordEmojis[noAl];
      }
    }
    return null;
  }

  static bool isImportantWord(String rawWord) {
    final cleaned = stripDiacritics(rawWord)
        .toLowerCase()
        .replaceAll(RegExp(r'[^\p{L}\p{N}%٪]', unicode: true), '');
    if (cleaned.isEmpty) return false;
    if (RegExp(r'[\d٠-٩]').hasMatch(cleaned)) return true;
    return _emphasisStems.contains(cleaned);
  }

  static String formatWordForDisplay(
    String text, {
    required CaptionNumeralStyle numeralStyle,
    required bool preserveDiacritics,
  }) {
    var out = preserveDiacritics ? text : stripDiacritics(text);
    out = convertNumerals(out, numeralStyle);
    return out;
  }

  /// Splits raw sentence text into evenly-timed [CaptionWord]s within [startMs..endMs].
  static List<CaptionWord> buildTimedWords({
    required String segmentId,
    required String text,
    required int startMs,
    required int endMs,
  }) {
    final tokens = text
        .trim()
        .split(RegExp(r'\s+'))
        .where((t) => t.isNotEmpty)
        .toList();
    if (tokens.isEmpty) return const [];

    final totalDur = (endMs - startMs).clamp(200, 600000);
    final totalChars = tokens.fold<int>(0, (sum, w) => sum + w.length.clamp(1, 20));
    var cursor = startMs;
    final words = <CaptionWord>[];

    for (var i = 0; i < tokens.length; i++) {
      final tok = tokens[i];
      final weight = tok.length.clamp(1, 20) / totalChars;
      final wEnd = i == tokens.length - 1
          ? endMs
          : (cursor + (totalDur * weight).round()).clamp(cursor + 40, endMs);
      words.add(
        CaptionWord(
          id: '${segmentId}_w$i',
          text: tok,
          startMs: cursor,
          endMs: wEnd,
          isEmphasized: isImportantWord(tok),
          emoji: detectEmojiForWord(tok),
        ),
      );
      cursor = wEnd;
    }
    return words;
  }

  /// Regroups caption words into 1-word, 2-word, or balanced 2-line segments
  /// without ever breaking Arabic diacritics or kashida mid-word.
  static List<CaptionSegment> regroupSegments(
    List<CaptionSegment> segments,
    CaptionLineLayout layout,
  ) {
    final allWords = segments.expand((s) => s.words).toList()
      ..sort((a, b) => a.startMs.compareTo(b.startMs));
    if (allWords.isEmpty) return const [];

    final maxPerSeg = switch (layout) {
      CaptionLineLayout.oneWord => 1,
      CaptionLineLayout.twoWords => 2,
      CaptionLineLayout.twoLines => 8,
    };

    final result = <CaptionSegment>[];
    var idx = 0;
    var segCounter = 0;
    while (idx < allWords.length) {
      final chunk = <CaptionWord>[];
      while (idx < allWords.length && chunk.length < maxPerSeg) {
        if (chunk.isNotEmpty &&
            allWords[idx].startMs - chunk.last.endMs > 700) {
          break;
        }
        chunk.add(allWords[idx]);
        idx++;
      }
      result.add(
        CaptionSegment(
          id: 'cap_${segCounter++}_${chunk.first.startMs}',
          startMs: chunk.first.startMs,
          endMs: chunk.last.endMs,
          words: chunk,
        ),
      );
    }
    return result;
  }

  static List<CaptionSegment> mergeAdjacentSegments(
    List<CaptionSegment> segments,
    int firstIndex,
  ) {
    if (firstIndex < 0 || firstIndex >= segments.length - 1) return segments;
    final list = [...segments];
    final a = list[firstIndex];
    final b = list[firstIndex + 1];
    final merged = CaptionSegment(
      id: a.id,
      startMs: a.startMs,
      endMs: b.endMs,
      words: [...a.words, ...b.words],
      language: a.language,
    );
    list
      ..removeAt(firstIndex + 1)
      ..[firstIndex] = merged;
    return list;
  }

  static List<CaptionSegment> splitSegmentAtWord(
    List<CaptionSegment> segments,
    String segmentId,
    int splitWordIndex,
  ) {
    final idx = segments.indexWhere((s) => s.id == segmentId);
    if (idx == -1) return segments;
    final seg = segments[idx];
    if (splitWordIndex <= 0 || splitWordIndex >= seg.words.length) {
      return segments;
    }

    final leftWords = seg.words.sublist(0, splitWordIndex);
    final rightWords = seg.words.sublist(splitWordIndex);

    final left = seg.copyWith(
      endMs: leftWords.last.endMs,
      words: leftWords,
    );
    final right = CaptionSegment(
      id: '${seg.id}_r',
      startMs: rightWords.first.startMs,
      endMs: rightWords.last.endMs,
      words: rightWords,
      language: seg.language,
    );

    final next = [...segments]
      ..removeAt(idx)
      ..insert(idx, left)
      ..insert(idx + 1, right);
    return next;
  }

  // === SRT & VTT IMPORT / EXPORT ===

  static String _fmtTimestamp(int ms, {required String msSep}) {
    final safe = ms < 0 ? 0 : ms;
    final h = (safe ~/ 3600000).toString().padLeft(2, '0');
    final m = ((safe % 3600000) ~/ 60000).toString().padLeft(2, '0');
    final s = ((safe % 60000) ~/ 1000).toString().padLeft(2, '0');
    final rem = (safe % 1000).toString().padLeft(3, '0');
    return '$h:$m:$s$msSep$rem';
  }

  static int? _parseTimestamp(String raw) {
    final m = RegExp(r'(\d{1,2}):(\d{2}):(\d{2})[,.](\d{1,3})')
        .firstMatch(raw.trim());
    if (m != null) {
      final h = int.parse(m.group(1)!);
      final min = int.parse(m.group(2)!);
      final sec = int.parse(m.group(3)!);
      final ms = int.parse(m.group(4)!.padRight(3, '0'));
      return ((h * 3600 + min * 60 + sec) * 1000) + ms;
    }
    final shortM = RegExp(r'(\d{2}):(\d{2})[,.](\d{1,3})').firstMatch(raw.trim());
    if (shortM != null) {
      final min = int.parse(shortM.group(1)!);
      final sec = int.parse(shortM.group(2)!);
      final ms = int.parse(shortM.group(3)!.padRight(3, '0'));
      return ((min * 60 + sec) * 1000) + ms;
    }
    return null;
  }

  static String exportToSrt(
    List<CaptionSegment> segments, {
    CaptionNumeralStyle numeralStyle = CaptionNumeralStyle.western,
    bool preserveDiacritics = true,
  }) {
    final buf = StringBuffer();
    for (var i = 0; i < segments.length; i++) {
      final seg = segments[i];
      final text = formatWordForDisplay(
        seg.fullText,
        numeralStyle: numeralStyle,
        preserveDiacritics: preserveDiacritics,
      );
      buf.writeln('${i + 1}');
      buf.writeln(
        '${_fmtTimestamp(seg.startMs, msSep: ',')} --> ${_fmtTimestamp(seg.endMs, msSep: ',')}',
      );
      buf.writeln(text);
      buf.writeln();
    }
    return buf.toString();
  }

  static String exportToVtt(
    List<CaptionSegment> segments, {
    CaptionNumeralStyle numeralStyle = CaptionNumeralStyle.western,
    bool preserveDiacritics = true,
  }) {
    final buf = StringBuffer('WEBVTT\n\n');
    for (final seg in segments) {
      final text = formatWordForDisplay(
        seg.fullText,
        numeralStyle: numeralStyle,
        preserveDiacritics: preserveDiacritics,
      );
      buf.writeln(
        '${_fmtTimestamp(seg.startMs, msSep: '.')} --> ${_fmtTimestamp(seg.endMs, msSep: '.')}',
      );
      buf.writeln(text);
      buf.writeln();
    }
    return buf.toString();
  }

  static List<CaptionSegment> parseSrtOrVtt(String rawContent) {
    final normalized = rawContent
        .replaceAll('\r\n', '\n')
        .replaceAll('\r', '\n')
        .replaceFirst(RegExp(r'^WEBVTT[^\n]*\n+'), '');
    final blocks = normalized.split(RegExp(r'\n{2,}'));
    final segments = <CaptionSegment>[];

    var counter = 0;
    for (final block in blocks) {
      final lines = block
          .split('\n')
          .map((l) => l.trim())
          .where((l) => l.isNotEmpty)
          .toList();
      if (lines.isEmpty) continue;

      final timeIdx = lines.indexWhere((l) => l.contains('-->'));
      if (timeIdx == -1) continue;

      final parts = lines[timeIdx].split('-->');
      if (parts.length < 2) continue;
      final startMs = _parseTimestamp(parts[0]);
      final endMs = _parseTimestamp(parts[1]);
      if (startMs == null || endMs == null || endMs <= startMs) continue;

      final text = lines.sublist(timeIdx + 1).join(' ').trim();
      if (text.isEmpty) continue;

      final segId = 'sub_${counter++}';
      segments.add(
        CaptionSegment(
          id: segId,
          startMs: startMs,
          endMs: endMs,
          words: buildTimedWords(
            segmentId: segId,
            text: text,
            startMs: startMs,
            endMs: endMs,
          ),
        ),
      );
    }
    return segments;
  }
}
