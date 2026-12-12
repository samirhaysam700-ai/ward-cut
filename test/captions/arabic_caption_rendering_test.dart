import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/painting.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ward_cut/features/captions/domain/arabic_text_processor.dart';
import 'package:ward_cut/features/captions/domain/caption_models.dart';
import 'package:ward_cut/features/captions/domain/caption_presets.dart';
import 'package:ward_cut/features/captions/presentation/caption_renderer_widget.dart';
import 'package:ward_cut/features/fonts/domain/arabic_font_item.dart';
import 'package:ward_cut/features/rendering/data/caption_frame_rasterizer.dart';

void main() {
  group('CaptionPresets & ArabicTextProcessor', () {
    test('provides at least 40 distinct styles using the 12 bundled Arabic fonts', () {
      final presets = CaptionPresets.builtIn40;
      expect(presets.length, greaterThanOrEqualTo(40));

      final ids = presets.map((p) => p.id).toSet();
      expect(ids.length, presets.length);

      expect(FontSpec.bundledOfflineFamilies.length, greaterThanOrEqualTo(12));
      for (final p in presets) {
        expect(
          FontSpec.bundledOfflineFamilies.contains(p.font.family),
          isTrue,
          reason: '${p.id} references non-bundled font ${p.font.family}',
        );
      }
    });

    test('converts numerals between 123 and ١٢٣ and preserves/strips diacritics', () {
      const sample = 'السَّلامُ 2026';
      expect(
        ArabicTextProcessor.convertNumerals(
          sample,
          CaptionNumeralStyle.arabicIndic,
        ),
        'السَّلامُ ٢٠٢٦',
      );
      expect(
        ArabicTextProcessor.convertNumerals(
          'عام ٢٠٢٦',
          CaptionNumeralStyle.western,
        ),
        'عام 2026',
      );
      expect(ArabicTextProcessor.stripDiacritics(sample), 'السلام 2026');
    });

    test('improves Arabic captions, detects emojis, merges, splits, and round-trips SRT/VTT', () {
      expect(
        ArabicTextProcessor.improveCaptionText('ان شاء الله ازاي نكسب فلوس'),
        'إن شاء الله ازاي نكسب فلوس',
      );
      expect(
        ArabicTextProcessor.improveCaptionText('هل الفيديو جاهز'),
        'هل الفيديو جاهز؟',
      );
      expect(ArabicTextProcessor.detectEmojiForWord('فلوس'), '💰');
      expect(ArabicTextProcessor.detectEmojiForWord('الفيديو'), '🎬');

      final seg = CaptionSegment(
        id: 's1',
        startMs: 1000,
        endMs: 4000,
        words: ArabicTextProcessor.buildTimedWords(
          segmentId: 's1',
          text: 'مرحبا بكم في Ward Cut 2026',
          startMs: 1000,
          endMs: 4000,
        ),
      );

      final split = ArabicTextProcessor.splitSegmentAtWord([seg], 's1', 3);
      expect(split.length, 2);
      final merged = ArabicTextProcessor.mergeAdjacentSegments(split, 0);
      expect(merged.length, 1);
      expect(merged.first.fullText, seg.fullText);

      final srt = ArabicTextProcessor.exportToSrt([seg]);
      final parsedSrt = ArabicTextProcessor.parseSrtOrVtt(srt);
      expect(parsedSrt.length, 1);
      expect(parsedSrt.first.startMs, 1000);
      expect(parsedSrt.first.endMs, 4000);
      expect(parsedSrt.first.fullText, seg.fullText);

      final vtt = ArabicTextProcessor.exportToVtt([seg]);
      expect(vtt.startsWith('WEBVTT'), isTrue);
      final parsedVtt = ArabicTextProcessor.parseSrtOrVtt(vtt);
      expect(parsedVtt.length, 1);
      expect(parsedVtt.first.fullText, seg.fullText);
    });
  });

  group('Exported Arabic Caption Image Reference & RTL Karaoke Tests', () {
    test(
      'renders hard Arabic text (diacritics, kashida, mixed EN/numbers) deterministically and highlights karaoke RTL',
      () async {
        TestWidgetsFlutterBinding.ensureInitialized();

        // Load real bundled Cairo & Tajawal TTFs into Flutter's test font engine
        for (final entry in const {
          'Cairo': 'assets/fonts/Cairo-Regular.ttf',
          'Tajawal': 'assets/fonts/Tajawal-Regular.ttf',
        }.entries) {
          final fontBytes = File(entry.value).readAsBytesSync();
          final loader = FontLoader(entry.key);
          loader.addFont(Future.value(ByteData.sublistView(fontBytes)));
          await loader.load();
        }

        const rasterizer = CaptionFrameRasterizer();
        const hardSegment = CaptionSegment(
          id: 'hard_ar',
          startMs: 0,
          endMs: 4000,
          words: [
            CaptionWord(
              id: 'w0',
              text: 'السَّلامُ',
              startMs: 0,
              endMs: 1000,
            ),
            CaptionWord(
              id: 'w1',
              text: 'عَلَـيـكُم',
              startMs: 1000,
              endMs: 2000,
            ),
            CaptionWord(
              id: 'w2',
              text: 'Ward',
              startMs: 2000,
              endMs: 3000,
            ),
            CaptionWord(
              id: 'w3',
              text: '٢٠٢٦',
              startMs: 3000,
              endMs: 4000,
            ),
          ],
        );

        final settings = CaptionTrackSettings(
          style: CaptionPresets.builtIn40
              .firstWhere((p) => p.id == 'karaoke_pill_pink')
              .copyWith(fontSize: 26, posY: 0.5),
          numeralStyle: CaptionNumeralStyle.arabicIndic,
          preserveDiacritics: true,
        );

        // Render active word 0 (rightmost Arabic word) and reference copy
        final word0Png = await rasterizer.renderCaptionToPngBytes(
          segment: hardSegment,
          settings: settings,
          timelineMs: 400,
          targetWidth: 720,
          targetHeight: 360,
        );
        final referencePng = await rasterizer.renderCaptionToPngBytes(
          segment: hardSegment,
          settings: settings,
          timelineMs: 400,
          targetWidth: 720,
          targetHeight: 360,
        );

        // Render active word 3 (leftmost numeral) to verify RTL karaoke movement
        final word3Png = await rasterizer.renderCaptionToPngBytes(
          segment: hardSegment,
          settings: settings,
          timelineMs: 3400,
          targetWidth: 720,
          targetHeight: 360,
        );

        expect(word0Png, isNotNull);
        expect(referencePng, isNotNull);
        expect(word3Png, isNotNull);

        // 1. Exact deterministic match against reference exported image
        expect(word0Png!, equals(referencePng!));
        // Valid PNG magic header
        expect(word0Png.sublist(0, 4), [0x89, 0x50, 0x4E, 0x47]);

        // 2. Render raw RGBA pixels directly via CaptionCanvasPainter & verify
        // non-blank rendering + RTL karaoke active word movement (right -> left)
        Future<({int opaqueCount, double pinkCentroidX})> inspectFrame(
          int timelineMs,
        ) async {
          const width = 720;
          const height = 360;
          final recorder = ui.PictureRecorder();
          final size = Size(width.toDouble(), height.toDouble());
          final canvas = Canvas(recorder, Offset.zero & size);
          CaptionCanvasPainter(
            segment: hardSegment,
            settings: settings,
            timelineMs: timelineMs,
            referenceWidth: 360.0,
          ).paint(canvas, size);
          final picture = recorder.endRecording();
          final img = await picture.toImage(width, height);
          final raw = await img.toByteData(format: ui.ImageByteFormat.rawRgba);
          final bytes = raw!.buffer.asUint8List();

          var opaque = 0;
          var pinkSumX = 0.0;
          var pinkCount = 0;

          for (var y = 0; y < height; y++) {
            for (var x = 0; x < width; x++) {
              final i = (y * width + x) * 4;
              final r = bytes[i];
              final g = bytes[i + 1];
              final b = bytes[i + 2];
              final a = bytes[i + 3];
              if (a > 20) opaque++;
              // Detect #FF2E63 active karaoke pill pixels
              if (a > 150 && r > 210 && g < 80 && b > 60 && b < 140) {
                pinkSumX += x;
                pinkCount++;
              }
            }
          }
          img.dispose();
          return (
            opaqueCount: opaque,
            pinkCentroidX: pinkCount > 0 ? pinkSumX / pinkCount : -1.0,
          );
        }

        final stats0 = await inspectFrame(400);
        final stats3 = await inspectFrame(3400);

        expect(stats0.opaqueCount, greaterThan(1500));
        expect(stats3.opaqueCount, greaterThan(1500));
        expect(stats0.pinkCentroidX, greaterThan(0));
        expect(stats3.pinkCentroidX, greaterThan(0));

        // In RTL Arabic, word 0 ("السَّلامُ") MUST be positioned to the RIGHT
        // (higher X coordinate) than the last token ("٢٠٢٦")!
        expect(
          stats0.pinkCentroidX,
          greaterThan(stats3.pinkCentroidX),
          reason:
              'RTL karaoke pill must start on the right (word 0 X=${stats0.pinkCentroidX}) '
              'and move left (word 3 X=${stats3.pinkCentroidX})',
        );
      },
    );
  });
}
