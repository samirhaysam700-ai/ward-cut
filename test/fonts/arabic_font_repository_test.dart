import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ward_cut/features/editor/domain/models/ward_project.dart';
import 'package:ward_cut/features/editor/domain/timeline_operations.dart';
import 'package:ward_cut/features/fonts/data/arabic_font_repository.dart';
import 'package:ward_cut/features/fonts/domain/arabic_font_item.dart';
import 'package:ward_cut/features/rendering/domain/ffmpeg_filter_graph_builder.dart';

void main() {
  group('ArabicFontRepository catalog parsing', () {
    test('filters only arabic subset fonts and classifies calligraphy styles', () {
      const samplePayload = ")]}'\n"
          '{"familyMetadataList":['
          '{"family":"Roboto","category":"Sans Serif","subsets":["latin"],"fonts":{"400":{}}},'
          '{"family":"Cairo","category":"Sans Serif","subsets":["arabic","latin"],"fonts":{"300":{},"400":{},"700":{},"900":{}}},'
          '{"family":"Reem Kufi","category":"Sans Serif","subsets":["arabic","latin"],"fonts":{"400":{},"700":{}}},'
          '{"family":"Aref Ruqaa","category":"Serif","subsets":["arabic","latin"],"fonts":{"400":{},"700":{}}},'
          '{"family":"Amiri","category":"Serif","subsets":["arabic","latin"],"fonts":{"400":{},"700":{}}},'
          '{"family":"Lalezar","category":"Display","subsets":["arabic","latin"],"fonts":{"400":{}}}'
          ']}';

      final items = ArabicFontRepository.parseGoogleMetadataJson(samplePayload);
      expect(items.length, 5);
      expect(items.any((i) => i.family == 'Roboto'), isFalse);

      final cairo = items.firstWhere((i) => i.family == 'Cairo');
      expect(cairo.isBundled, isTrue);
      expect(cairo.weights, [300, 400, 700, 900]);
      expect(cairo.category, ArabicFontCategory.modern);

      final kufi = items.firstWhere((i) => i.family == 'Reem Kufi');
      expect(kufi.category, ArabicFontCategory.kufi);

      final ruqaa = items.firstWhere((i) => i.family == 'Aref Ruqaa');
      expect(ruqaa.category, ArabicFontCategory.ruqaa);

      final amiri = items.firstWhere((i) => i.family == 'Amiri');
      expect(amiri.category, ArabicFontCategory.thuluthDiwani);

      final lalezar = items.firstWhere((i) => i.family == 'Lalezar');
      expect(lalezar.category, ArabicFontCategory.displayBold);
    });

    test('FontSpec stores family and weight cleanly and distinguishes bundled vs dynamic weights', () {
      const bundledCairo = FontSpec(family: 'Cairo', weightValue: 400);
      expect(bundledCairo.isBundledDefaultWeight, isTrue);
      expect(bundledCairo.effectiveFlutterFamily, 'Cairo');

      const boldCairo = FontSpec(family: 'Cairo', weightValue: 700);
      expect(boldCairo.isBundledDefaultWeight, isFalse);
      expect(boldCairo.effectiveFlutterFamily, 'Cairo_w700');

      const custom = FontSpec(
        family: 'MyFont',
        weightValue: 400,
        isCustom: true,
        customFileName: 'MyFont.ttf',
      );
      expect(custom.effectiveFlutterFamily, 'ward_custom_MyFont.ttf');

      final decoded = FontSpec.fromJson(boldCairo.toJson());
      expect(decoded, boldCairo);
    });
  });

  group('TextOverlayItem & FFmpeg PNG overlay integration', () {
    test('persists TextOverlayItem fonts inside project and composes FFmpeg overlay', () {
      var project = WardProject.empty(id: 'p-txt', name: 'نصوص عربية');
      project = TimelineOperations.addVideoClip(
        project,
        const ClipItem(
          id: 'v1',
          sourcePath: '/tmp/v1.mp4',
          sourceDurationMs: 6000,
          trimStartMs: 0,
          trimEndMs: 6000,
          timelineStartMs: 0,
        ),
      );
      project = TimelineOperations.addTextOverlay(
        project,
        const TextOverlayItem(
          id: 't1',
          text: 'مَرحباً بِكَ في Ward Cut 2026',
          startMs: 500,
          endMs: 3500,
          font: FontSpec(family: 'Amiri', weightValue: 700),
        ),
      );

      final roundTrip = WardProject.fromJsonString(project.toJsonString());
      expect(roundTrip.textOverlays.length, 1);
      expect(roundTrip.usedFonts.first.family, 'Amiri');
      expect(roundTrip.usedFonts.first.weightValue, 700);

      const builder = FfmpegFilterGraphBuilder();
      final build = builder.buildExportCommand(
        project: roundTrip,
        settings: const ExportSettings(),
        outputPath: '/tmp/text_out.mp4',
        overlayLayers: const [
          RenderedOverlayLayer(
            imagePath: '/tmp/text_overlay_t1.png',
            startMs: 500,
            endMs: 3500,
          ),
        ],
      );

      expect(build.arguments, contains('/tmp/text_overlay_t1.png'));
      expect(
        build.filterComplex,
        contains("overlay=0:0:enable='between(t,0.500,3.500)'"),
      );
    });

    testWidgets('TextPainter lays out mixed Arabic with diacritics, kashida, English, and numerals', (tester) async {
      final painter = TextPainter(
        text: const TextSpan(
          text: 'مَرحباً بِكُم في Ward Cut — تَصميمٌ عَربيٌّ مُمَيَّز 2026 / ٢٠٢٦',
          style: TextStyle(fontSize: 28, height: 1.3),
        ),
        textDirection: TextDirection.rtl,
        textAlign: TextAlign.center,
      )..layout(maxWidth: 320);

      expect(painter.width, greaterThan(0));
      expect(painter.height, greaterThan(0));
      expect(painter.computeLineMetrics().isNotEmpty, isTrue);
    });
  });
}
