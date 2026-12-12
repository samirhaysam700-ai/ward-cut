import 'package:flutter_test/flutter_test.dart';
import 'package:ward_cut/features/editor/domain/models/ward_project.dart';
import 'package:ward_cut/features/editor/domain/timeline_operations.dart';
import 'package:ward_cut/features/rendering/domain/ffmpeg_filter_graph_builder.dart';

void main() {
  const builder = FfmpegFilterGraphBuilder();

  WardProject makeProject(List<ClipItem> clips, {CanvasAspectRatio ratio = CanvasAspectRatio.ratio9x16}) {
    var project = WardProject.empty(id: 'proj-1', name: 'تجربة')
        .copyWith(canvasRatio: ratio);
    for (final clip in clips) {
      project = TimelineOperations.addVideoClip(project, clip);
    }
    return project;
  }

  ClipItem makeClip({
    required String id,
    required String path,
    int sourceDurationMs = 10000,
    int trimStartMs = 0,
    int trimEndMs = 10000,
    bool hasAudio = true,
    int width = 1080,
    int height = 1920,
  }) {
    return ClipItem(
      id: id,
      sourcePath: path,
      sourceDurationMs: sourceDurationMs,
      trimStartMs: trimStartMs,
      trimEndMs: trimEndMs,
      timelineStartMs: 0,
      hasAudio: hasAudio,
      width: width,
      height: height,
    );
  }

  group('FfmpegFilterGraphBuilder', () {
    test('builds single trimmed clip command without forced watermark', () {
      final project = makeProject([
        makeClip(
          id: 'c1',
          path: '/tmp/video1.mp4',
          trimStartMs: 1500,
          trimEndMs: 6500,
        ),
      ]);

      final result = builder.buildExportCommand(
        project: project,
        settings: const ExportSettings(
          resolution: ExportResolution.p1080,
          fps: 30,
          bitratePreset: ExportBitratePreset.high,
          includeWatermark: false,
        ),
        outputPath: '/tmp/out.mp4',
      );

      expect(result.targetWidth, 1080);
      expect(result.targetHeight, 1920);
      expect(result.expectedDurationMs, 5000);
      expect(result.filterComplex, contains('trim=start=1.500:end=6.500'));
      expect(result.filterComplex, contains('atrim=start=1.500:end=6.500'));
      expect(result.filterComplex, isNot(contains('concat=')));
      expect(result.filterComplex, isNot(contains('drawtext=')));
      expect(result.arguments, contains('-i'));
      expect(result.arguments, contains('/tmp/video1.mp4'));
      expect(result.arguments.last, '/tmp/out.mp4');
    });

    test('builds multi-clip concat graph and synthesizes audio for silent clip', () {
      final project = makeProject([
        makeClip(
          id: 'c1',
          path: '/tmp/clip1.mp4',
          trimStartMs: 0,
          trimEndMs: 4000,
          hasAudio: true,
        ),
        makeClip(
          id: 'c2',
          path: '/tmp/clip2.mp4',
          trimStartMs: 2000,
          trimEndMs: 7000,
          hasAudio: false,
        ),
      ]);

      final result = builder.buildExportCommand(
        project: project,
        settings: const ExportSettings(
          resolution: ExportResolution.p720,
          fps: 60,
        ),
        outputPath: '/tmp/concat.mp4',
      );

      expect(result.expectedDurationMs, 9000);
      expect(result.filterComplex, contains('anullsrc='));
      expect(result.filterComplex, contains('concat=n=2:v=1:a=1[vcat][acat]'));
      expect(result.arguments, contains('[vcat]'));
      expect(result.arguments, contains('[acat]'));
      expect(result.arguments, contains('60'));
    });

    test('includes Ward Cut watermark only when requested', () {
      final project = makeProject([
        makeClip(id: 'c1', path: '/tmp/v.mp4', trimEndMs: 3000),
      ]);

      final result = builder.buildExportCommand(
        project: project,
        settings: const ExportSettings(includeWatermark: true),
        outputPath: '/tmp/wm.mp4',
      );

      expect(result.filterComplex, contains("text='Ward Cut'"));
      expect(result.arguments, contains('[vout]'));
    });

    test('resolves even dimensions across all resolutions and aspect ratios', () {
      for (final ratio in CanvasAspectRatio.values) {
        final project = makeProject(
          [makeClip(id: 'c1', path: '/tmp/v.mp4', width: 1081, height: 1921)],
          ratio: ratio,
        );
        for (final res in ExportResolution.values) {
          final (w, h) = FfmpegFilterGraphBuilder.resolveTargetDimensions(
            project: project,
            resolution: res,
          );
          expect(w % 2, 0, reason: 'Width $w must be even for $ratio @ $res');
          expect(h % 2, 0, reason: 'Height $h must be even for $ratio @ $res');
          expect(w, greaterThanOrEqualTo(480));
          expect(h, greaterThanOrEqualTo(480));
        }
      }
    });

    test('throws StateError when exporting an empty project', () {
      final empty = WardProject.empty(id: 'empty', name: 'فارغ');
      expect(
        () => builder.buildExportCommand(
          project: empty,
          settings: const ExportSettings(),
          outputPath: '/tmp/out.mp4',
        ),
        throwsStateError,
      );
    });
  });
}
