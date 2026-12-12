import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/painting.dart';
import 'package:path/path.dart' as p;

import '../../editor/domain/models/ward_project.dart';

/// Rasterizes Arabic / mixed-script [TextOverlayItem]s with Flutter's
/// HarfBuzz-backed [TextPainter] and [Canvas] into crisp transparent PNGs
/// at the exact export resolution so Arabic shaping, diacritics, kashida,
/// and bidi order match the live preview 1-to-1.
class TextOverlayRasterizer {
  const TextOverlayRasterizer();

  Future<String?> renderOverlayToPng({
    required TextOverlayItem overlay,
    required int targetWidth,
    required int targetHeight,
    required String outputDirPath,
  }) async {
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(
      recorder,
      Rect.fromLTWH(0, 0, targetWidth.toDouble(), targetHeight.toDouble()),
    );

    final scaleFactor = targetWidth / 360.0;
    final scaledFontSize = (overlay.fontSize * scaleFactor).clamp(18.0, 260.0);
    final maxTextWidth = targetWidth * 0.88;

    final baseStyle = TextStyle(
      fontFamily: overlay.font.effectiveFlutterFamily,
      fontWeight: overlay.font.fontWeight,
      fontSize: scaledFontSize,
      height: 1.32,
      color: Color(overlay.colorValue).withValues(alpha: overlay.opacity),
    );

    final fillPainter = TextPainter(
      text: TextSpan(text: overlay.text, style: baseStyle),
      textAlign: TextAlign.center,
      textDirection: TextDirection.rtl,
    )..layout(maxWidth: maxTextWidth);

    final padX = 16.0 * scaleFactor;
    final padY = 8.0 * scaleFactor;
    final boxW = fillPainter.width + padX * 2;
    final boxH = fillPainter.height + padY * 2;

    final centerX = overlay.posX * targetWidth;
    final centerY = overlay.posY * targetHeight;
    final boxRect = Rect.fromCenter(
      center: Offset(centerX, centerY),
      width: boxW,
      height: boxH,
    );

    // Optional rounded background pill
    final bgColor = Color(overlay.backgroundColorValue);
    if (bgColor.a > 0) {
      final bgPaint = Paint()
        ..color = bgColor.withValues(alpha: bgColor.a * overlay.opacity);
      canvas.drawRRect(
        RRect.fromRectAndRadius(boxRect, Radius.circular(12 * scaleFactor)),
        bgPaint,
      );
    }

    final textOrigin = Offset(
      boxRect.left + padX,
      boxRect.top + padY,
    );

    // Optional crisp stroke outline behind fill
    if (overlay.strokeWidth > 0) {
      final strokePainter = TextPainter(
        text: TextSpan(
          text: overlay.text,
          style: baseStyle.copyWith(
            color: null,
            foreground: Paint()
              ..style = PaintingStyle.stroke
              ..strokeWidth = overlay.strokeWidth * scaleFactor
              ..strokeJoin = StrokeJoin.round
              ..color = Color(overlay.strokeColorValue)
                  .withValues(alpha: overlay.opacity),
          ),
        ),
        textAlign: TextAlign.center,
        textDirection: TextDirection.rtl,
      )..layout(maxWidth: maxTextWidth);
      strokePainter.paint(canvas, textOrigin);
    }

    fillPainter.paint(canvas, textOrigin);

    final picture = recorder.endRecording();
    final image = await picture.toImage(targetWidth, targetHeight);
    final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    if (byteData == null) return null;

    final outPath = p.join(outputDirPath, 'text_overlay_${overlay.id}.png');
    await File(outPath).writeAsBytes(
      byteData.buffer.asUint8List(
        byteData.offsetInBytes,
        byteData.lengthInBytes,
      ),
      flush: true,
    );
    return outPath;
  }
}
