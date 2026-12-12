import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/painting.dart';
import 'package:path/path.dart' as p;

import '../../captions/domain/caption_models.dart';
import '../../captions/presentation/caption_renderer_widget.dart';
import '../domain/ffmpeg_filter_graph_builder.dart';

/// Rasterizes timed Arabic [CaptionSegment]s (including RTL karaoke per-word
/// highlight states!) into transparent PNG layers using the exact same
/// [CaptionCanvasPainter] used by live preview.
class CaptionFrameRasterizer {
  const CaptionFrameRasterizer();

  Future<Uint8List?> renderCaptionToPngBytes({
    required CaptionSegment segment,
    required CaptionTrackSettings settings,
    required int timelineMs,
    required int targetWidth,
    required int targetHeight,
  }) async {
    final recorder = ui.PictureRecorder();
    final size = Size(targetWidth.toDouble(), targetHeight.toDouble());
    final canvas = Canvas(recorder, Offset.zero & size);

    final painter = CaptionCanvasPainter(
      segment: segment,
      settings: settings,
      timelineMs: timelineMs,
      referenceWidth: 360.0,
    );
    painter.paint(canvas, size);

    final picture = recorder.endRecording();
    final image = await picture.toImage(targetWidth, targetHeight);
    final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    if (byteData == null) return null;
    return byteData.buffer.asUint8List(
      byteData.offsetInBytes,
      byteData.lengthInBytes,
    );
  }

  Future<List<RenderedOverlayLayer>> rasterizeAllCaptions({
    required List<CaptionSegment> segments,
    required CaptionTrackSettings settings,
    required int targetWidth,
    required int targetHeight,
    required String outputDirPath,
  }) async {
    final layers = <RenderedOverlayLayer>[];
    final style = settings.style;
    final perWordRendering =
        style.highlightMode != CaptionHighlightMode.none ||
            style.animation == CaptionAnimation.typewriter;

    for (var s = 0; s < segments.length; s++) {
      final seg = segments[s];
      if (seg.words.isEmpty) continue;

      if (!perWordRendering) {
        final midMs = (seg.startMs + seg.endMs) ~/ 2;
        final bytes = await renderCaptionToPngBytes(
          segment: seg,
          settings: settings,
          timelineMs: midMs,
          targetWidth: targetWidth,
          targetHeight: targetHeight,
        );
        if (bytes != null) {
          final path = p.join(outputDirPath, 'cap_${s}_full.png');
          await File(path).writeAsBytes(bytes, flush: true);
          layers.add(
            RenderedOverlayLayer(
              imagePath: path,
              startMs: seg.startMs,
              endMs: seg.endMs,
            ),
          );
        }
      } else {
        for (var w = 0; w < seg.words.length; w++) {
          final word = seg.words[w];
          final wStart = w == 0 ? seg.startMs : word.startMs;
          final wEnd = w == seg.words.length - 1 ? seg.endMs : word.endMs;
          if (wEnd <= wStart) continue;

          // Sample inside the word's settled window (past 180ms entry fade)
          final sampleMs = (wStart + 200).clamp(wStart, wEnd);
          final bytes = await renderCaptionToPngBytes(
            segment: seg,
            settings: settings,
            timelineMs: sampleMs,
            targetWidth: targetWidth,
            targetHeight: targetHeight,
          );
          if (bytes != null) {
            final path = p.join(outputDirPath, 'cap_${s}_w$w.png');
            await File(path).writeAsBytes(bytes, flush: true);
            layers.add(
              RenderedOverlayLayer(
                imagePath: path,
                startMs: wStart,
                endMs: wEnd,
              ),
            );
          }
        }
      }
    }

    return layers;
  }
}
