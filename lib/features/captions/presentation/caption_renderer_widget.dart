import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../domain/arabic_text_processor.dart';
import '../domain/caption_models.dart';

/// Shared HarfBuzz/Skia Arabic caption painter used identically in BOTH the
/// live video preview AND the PNG frame rasterizer during export.
/// Guarantees connected Arabic shaping, intact diacritics/kashida, proper
/// BiDi ordering for mixed Arabic/English/numbers, and RTL karaoke progress.
class CaptionCanvasPainter extends CustomPainter {
  const CaptionCanvasPainter({
    required this.segment,
    required this.settings,
    required this.timelineMs,
    required this.referenceWidth,
  });

  final CaptionSegment segment;
  final CaptionTrackSettings settings;
  final int timelineMs;
  final double referenceWidth;

  @override
  void paint(Canvas canvas, Size size) {
    final style = settings.style;
    if (segment.words.isEmpty) return;

    final scale = size.width / referenceWidth;
    final activeIdx = segment.activeWordIndexAt(timelineMs);

    // Entry/exit animation progress (first 180ms in, last 140ms out)
    final localMs = (timelineMs - segment.startMs).clamp(0, segment.durationMs);
    final entryT = (localMs / 180.0).clamp(0.0, 1.0);
    final exitRemain = (segment.endMs - timelineMs).clamp(0, 140);
    final exitT = (exitRemain / 140.0).clamp(0.0, 1.0);
    final envAlpha = (entryT * exitT * style.opacity).clamp(0.0, 1.0);

    var animScale = 1.0;
    var animOffsetY = 0.0;
    switch (style.animation) {
      case CaptionAnimation.fade:
        break;
      case CaptionAnimation.pop:
        animScale = 0.72 + 0.28 * Curves.easeOutBack.transform(entryT);
      case CaptionAnimation.bounce:
        animScale = 0.65 + 0.35 * Curves.bounceOut.transform(entryT);
      case CaptionAnimation.slide:
        animOffsetY = (1.0 - Curves.easeOutCubic.transform(entryT)) * 22.0 * scale;
      case CaptionAnimation.wave:
        animOffsetY = math.sin(localMs / 120.0) * 4.5 * scale;
      case CaptionAnimation.typewriter:
        break;
    }

    // Build displayed word list (wordOnly shows active word; typewriter reveals RTL up to activeIdx)
    final displayedWords = <({CaptionWord word, int originalIndex})>[];
    for (var i = 0; i < segment.words.length; i++) {
      if (style.highlightMode == CaptionHighlightMode.wordOnly) {
        if (i == activeIdx) {
          displayedWords.add((word: segment.words[i], originalIndex: i));
        }
      } else if (style.animation == CaptionAnimation.typewriter) {
        if (i <= activeIdx) {
          displayedWords.add((word: segment.words[i], originalIndex: i));
        }
      } else {
        displayedWords.add((word: segment.words[i], originalIndex: i));
      }
    }
    if (displayedWords.isEmpty) return;

    final baseFontSize = (style.fontSize * scale).clamp(12.0, 220.0);
    final maxWidth = size.width * 0.88;

    // Build contiguous RTL formatted text + track exact character ranges per word
    // so Flutter lays out ONE unbroken Arabic BiDi/HarfBuzz run!
    final wordRanges = <({int start, int end, int originalIndex, CaptionWord word})>[];
    final fullBuf = StringBuffer();
    final spans = <InlineSpan>[];
    final strokeSpans = <InlineSpan>[];

    final baseTextStyle = TextStyle(
      fontFamily: style.font.effectiveFlutterFamily,
      fontWeight: style.font.fontWeight,
      fontSize: baseFontSize,
      height: style.lineHeight,
      color: Color(style.textColor).withValues(alpha: envAlpha),
      shadows: style.shadowBlur > 0 || style.isNeon
          ? [
              Shadow(
                color: Color(style.shadowColor).withValues(alpha: envAlpha),
                blurRadius: style.shadowBlur * scale,
                offset: Offset(0, style.shadowOffsetY * scale),
              ),
              if (style.isNeon)
                Shadow(
                  color: Color(style.activeWordColor).withValues(alpha: envAlpha * 0.9),
                  blurRadius: (style.shadowBlur * 1.6) * scale,
                ),
            ]
          : null,
    );

    for (var i = 0; i < displayedWords.length; i++) {
      final entry = displayedWords[i];
      var formatted = ArabicTextProcessor.formatWordForDisplay(
        entry.word.text,
        numeralStyle: settings.numeralStyle,
        preserveDiacritics: settings.preserveDiacritics,
      );
      if (style.autoEmoji &&
          entry.word.emoji != null &&
          entry.word.emoji!.isNotEmpty &&
          entry.originalIndex == activeIdx) {
        formatted = '$formatted ${entry.word.emoji}';
      }

      if (i > 0) {
        fullBuf.write(' ');
        spans.add(const TextSpan(text: ' '));
        strokeSpans.add(const TextSpan(text: ' '));
      }

      final startOffset = fullBuf.length;
      fullBuf.write(formatted);
      final endOffset = fullBuf.length;
      wordRanges.add((
        start: startOffset,
        end: endOffset,
        originalIndex: entry.originalIndex,
        word: entry.word,
      ));

      final isActive = entry.originalIndex == activeIdx;
      final isEmphasized =
          style.emphasizeImportantWords && entry.word.isEmphasized;

      var wordFontSize = baseFontSize;
      if (isActive && style.highlightMode == CaptionHighlightMode.scale) {
        wordFontSize *= 1.18;
      } else if (isEmphasized) {
        wordFontSize *= 1.16;
      }

      var wordColor = Color(style.textColor).withValues(alpha: envAlpha);
      if (isActive && style.highlightMode != CaptionHighlightMode.none) {
        wordColor = Color(style.activeWordColor).withValues(alpha: envAlpha);
      } else if (isEmphasized) {
        wordColor = Color(style.activeWordColor).withValues(alpha: envAlpha);
      }

      TextStyle wordStyle = baseTextStyle.copyWith(
        fontSize: wordFontSize,
        color: wordColor,
      );

      if (style.gradientEndColor != null && !isActive) {
        wordStyle = wordStyle.copyWith(
          color: null,
          foreground: Paint()
            ..shader = LinearGradient(
              colors: [
                Color(style.textColor).withValues(alpha: envAlpha),
                Color(style.gradientEndColor!).withValues(alpha: envAlpha),
              ],
            ).createShader(Rect.fromLTWH(0, 0, maxWidth, baseFontSize * 2)),
        );
      }

      spans.add(TextSpan(text: formatted, style: wordStyle));

      if (style.strokeWidth > 0) {
        strokeSpans.add(
          TextSpan(
            text: formatted,
            style: baseTextStyle.copyWith(
              fontSize: wordFontSize,
              color: null,
              shadows: null,
              foreground: Paint()
                ..style = PaintingStyle.stroke
                ..strokeWidth = style.strokeWidth * scale
                ..strokeJoin = StrokeJoin.round
                ..color = Color(style.strokeColor).withValues(alpha: envAlpha),
            ),
          ),
        );
      }
    }

    final fillPainter = TextPainter(
      text: TextSpan(style: baseTextStyle, children: spans),
      textAlign: TextAlign.center,
      textDirection: TextDirection.rtl,
      maxLines: settings.lineLayout == CaptionLineLayout.twoLines ? 2 : 3,
    )..layout(maxWidth: maxWidth);

    final padX = 16.0 * scale;
    final padY = 8.0 * scale;
    final boxW = fillPainter.width + padX * 2;
    final boxH = fillPainter.height + padY * 2;

    final center = Offset(
      style.posX * size.width,
      style.posY * size.height + animOffsetY,
    );

    canvas.save();
    canvas.translate(center.dx, center.dy);
    canvas.scale(animScale, animScale);

    final boxRect = Rect.fromCenter(
      center: Offset.zero,
      width: boxW,
      height: boxH,
    );

    // 1. Optional container background bar/card
    final bgColor = Color(style.backgroundColor);
    if (bgColor.a > 0) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          boxRect,
          Radius.circular(style.borderRadius * scale),
        ),
        Paint()..color = bgColor.withValues(alpha: bgColor.a * envAlpha),
      );
    }

    final textOrigin = Offset(boxRect.left + padX, boxRect.top + padY);

    // 2. RTL Karaoke active word pill background / underline using exact BiDi text boxes!
    for (final range in wordRanges) {
      if (range.originalIndex != activeIdx) continue;
      if (style.highlightMode != CaptionHighlightMode.backgroundPill &&
          style.highlightMode != CaptionHighlightMode.underline) {
        continue;
      }
      final boxes = fillPainter.getBoxesForSelection(
        TextSelection(baseOffset: range.start, extentOffset: range.end),
      );
      for (final b in boxes) {
        final rect = Rect.fromLTRB(
          textOrigin.dx + b.left - 5 * scale,
          textOrigin.dy + b.top - 2 * scale,
          textOrigin.dx + b.right + 5 * scale,
          textOrigin.dy + b.bottom + 2 * scale,
        );
        if (style.highlightMode == CaptionHighlightMode.backgroundPill) {
          final pillColor = Color(
            style.activeWordBgColor != 0
                ? style.activeWordBgColor
                : style.activeWordColor,
          );
          canvas.drawRRect(
            RRect.fromRectAndRadius(rect, Radius.circular(8 * scale)),
            Paint()..color = pillColor.withValues(alpha: pillColor.a * envAlpha),
          );
        } else if (style.highlightMode == CaptionHighlightMode.underline) {
          final lineRect = Rect.fromLTWH(
            rect.left,
            rect.bottom - 3.5 * scale,
            rect.width,
            3.5 * scale,
          );
          canvas.drawRRect(
            RRect.fromRectAndRadius(lineRect, Radius.circular(2 * scale)),
            Paint()
              ..color = Color(style.activeWordColor).withValues(alpha: envAlpha),
          );
        }
      }
    }

    // 3. Optional 3D depth extrusion layers
    if (style.is3D) {
      final depthPainter = TextPainter(
        text: TextSpan(
          text: fullBuf.toString(),
          style: baseTextStyle.copyWith(
            color: Color(style.shadowColor).withValues(alpha: envAlpha * 0.9),
            shadows: null,
          ),
        ),
        textAlign: TextAlign.center,
        textDirection: TextDirection.rtl,
        maxLines: settings.lineLayout == CaptionLineLayout.twoLines ? 2 : 3,
      )..layout(maxWidth: maxWidth);

      for (var d = 4; d >= 1; d--) {
        depthPainter.paint(
          canvas,
          textOrigin + Offset(d * 1.1 * scale, d * 1.4 * scale),
        );
      }
    }

    // 4. Stroke outline pass
    if (style.strokeWidth > 0 && strokeSpans.isNotEmpty) {
      final strokePainter = TextPainter(
        text: TextSpan(style: baseTextStyle, children: strokeSpans),
        textAlign: TextAlign.center,
        textDirection: TextDirection.rtl,
        maxLines: settings.lineLayout == CaptionLineLayout.twoLines ? 2 : 3,
      )..layout(maxWidth: maxWidth);
      strokePainter.paint(canvas, textOrigin);
    }

    // 5. Crisp fill pass
    fillPainter.paint(canvas, textOrigin);
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant CaptionCanvasPainter oldDelegate) {
    return oldDelegate.segment != segment ||
        oldDelegate.settings != settings ||
        oldDelegate.timelineMs != timelineMs;
  }
}

class CaptionPreviewOverlay extends StatelessWidget {
  const CaptionPreviewOverlay({
    super.key,
    required this.segment,
    required this.settings,
    required this.timelineMs,
  });

  final CaptionSegment segment;
  final CaptionTrackSettings settings;
  final int timelineMs;

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: CustomPaint(
        size: Size.infinite,
        painter: CaptionCanvasPainter(
          segment: segment,
          settings: settings,
          timelineMs: timelineMs,
          referenceWidth: 360.0,
        ),
      ),
    );
  }
}
