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

    test('chains atempo filters across 0.1x to 10x and supports pitch shift', () {
      expect(
        FfmpegFilterGraphBuilder.buildAtempoChain(4.0),
        'atempo=2.0,atempo=2.0000',
      );
      expect(
        FfmpegFilterGraphBuilder.buildAtempoChain(0.25),
        'atempo=0.5,atempo=0.5000',
      );

      final fastProject = makeProject([
        makeClip(id: 'c1', path: '/tmp/fast.mp4', trimEndMs: 8000)
            .copyWith(speed: 4.0, preservePitch: true),
      ]);
      final fastRes = builder.buildExportCommand(
        project: fastProject,
        settings: const ExportSettings(),
        outputPath: '/tmp/fast_out.mp4',
      );
      expect(fastRes.expectedDurationMs, 2000);
      expect(fastRes.filterComplex, contains('setpts=(PTS-STARTPTS)/4.0000'));
      expect(fastRes.filterComplex, contains('atempo=2.0,atempo=2.0000'));

      final pitchProject = makeProject([
        makeClip(id: 'c2', path: '/tmp/p.mp4', trimEndMs: 4000)
            .copyWith(speed: 2.0, preservePitch: false),
      ]);
      final pitchRes = builder.buildExportCommand(
        project: pitchProject,
        settings: const ExportSettings(),
        outputPath: '/tmp/pitch_out.mp4',
      );
      expect(pitchRes.filterComplex, contains('asetrate=96000,aresample=48000'));
    });

    test('supports reverse, freeze frame, volume 200% with limiter, fades, automation, and ducking', () {
      var project = makeProject([
        makeClip(id: 'v1', path: '/tmp/v1.mp4', trimEndMs: 6000).copyWith(
          isReversed: true,
          volume: 1.8,
          fadeInMs: 500,
          fadeOutMs: 700,
          volumePoints: const [
            VolumeAutomationPoint(timeMs: 0, volume: 0.5),
            VolumeAutomationPoint(timeMs: 3000, volume: 1.8),
          ],
        ),
      ]);

      project = TimelineOperations.insertFreezeFrame(
        project,
        targetClipId: 'v1',
        playheadTimelineMs: 6000,
        freezeImagePath: '/tmp/freeze.png',
        durationMs: 2000,
        newFreezeClipId: 'frz1',
        newRightClipId: 'unused',
      );

      project = TimelineOperations.addAudioClip(
        project,
        trackIndex: 0,
        audioClip: const ClipItem(
          id: 'mus1',
          sourcePath: '/tmp/music.mp3',
          sourceDurationMs: 8000,
          trimStartMs: 0,
          trimEndMs: 8000,
          timelineStartMs: 0,
          isAudioOnly: true,
          audioRole: AudioRole.music,
          duckingEnabled: true,
        ),
      );
      project = TimelineOperations.addAudioClip(
        project,
        trackIndex: 1,
        audioClip: const ClipItem(
          id: 'vo1',
          sourcePath: '/tmp/voice.m4a',
          sourceDurationMs: 3000,
          trimStartMs: 0,
          trimEndMs: 3000,
          timelineStartMs: 1000,
          isAudioOnly: true,
          audioRole: AudioRole.voiceover,
        ),
      );

      final result = builder.buildExportCommand(
        project: project,
        settings: const ExportSettings(),
        outputPath: '/tmp/mix_out.mp4',
      );

      expect(result.arguments, contains('-loop'));
      expect(result.arguments, contains('/tmp/freeze.png'));
      expect(result.filterComplex, contains('reverse'));
      expect(result.filterComplex, contains('areverse'));
      expect(result.filterComplex, contains('afade=t=in:st=0:d=0.500'));
      expect(result.filterComplex, contains('afade=t=out:'));
      expect(result.filterComplex, contains('eval=frame'));
      expect(result.filterComplex, contains('between(t,1.000,4.000)'));
      expect(result.filterComplex, contains('adelay=1000|1000'));
      expect(result.filterComplex, contains('amix=inputs=3'));
      expect(result.filterComplex, contains('alimiter=limit=0.95'));
    });

    test('renders Speed Ramp piecewise graph and both Slow Motion interpolation modes', () {
      final rampClip = makeClip(id: 'r1', path: '/tmp/ramp.mp4', trimEndMs: 8000)
          .copyWith(
            speedRamp: SpeedRampCurve.forPreset(SpeedRampPreset.montage),
            slowMotionMode: SlowMotionMode.frameBlend,
          );
      final resBlend = builder.buildExportCommand(
        project: makeProject([rampClip]),
        settings: const ExportSettings(fps: 60),
        outputPath: '/tmp/ramp_blend.mp4',
      );
      expect(resBlend.filterComplex, contains('split=8'));
      expect(resBlend.filterComplex, contains('tblend=all_mode=average'));

      final opticalClip = makeClip(id: 'o1', path: '/tmp/slow.mp4', trimEndMs: 4000)
          .copyWith(speed: 0.5, slowMotionMode: SlowMotionMode.opticalFlow);
      final resOptical = builder.buildExportCommand(
        project: makeProject([opticalClip]),
        settings: const ExportSettings(fps: 60),
        outputPath: '/tmp/optical.mp4',
      );
      expect(resOptical.filterComplex, contains('minterpolate=fps=60:mi_mode=mci'));
    });

    test('maps all 20 transitions and builds exact xfade + acrossfade graph', () {
      final activeTypes = TransitionType.values
          .where((t) => t != TransitionType.none)
          .toList();
      expect(activeTypes.length, greaterThanOrEqualTo(20));

      for (final t in activeTypes) {
        final name = FfmpegFilterGraphBuilder.resolveXfadeName(
          TransitionSpec(type: t, durationMs: 500),
        );
        expect(name, isNotEmpty);
      }

      var project = makeProject([
        makeClip(id: 'c1', path: '/tmp/c1.mp4', trimEndMs: 4000),
        makeClip(id: 'c2', path: '/tmp/c2.mp4', trimEndMs: 5000),
        makeClip(id: 'c3', path: '/tmp/c3.mp4', trimEndMs: 4000),
      ]);
      project = TimelineOperations.setTransitionAfterClip(
        project,
        leftClipId: 'c1',
        transition: const TransitionSpec(
          type: TransitionType.slideLeft,
          durationMs: 1000,
        ),
      );
      project = TimelineOperations.setTransitionAfterClip(
        project,
        leftClipId: 'c2',
        transition: const TransitionSpec(
          type: TransitionType.flash,
          durationMs: 500,
        ),
      );

      final result = builder.buildExportCommand(
        project: project,
        settings: const ExportSettings(),
        outputPath: '/tmp/trans_out.mp4',
      );

      // Total duration: 4000 + 5000 - 1000 + 4000 - 500 = 11500ms
      expect(result.expectedDurationMs, 11500);
      expect(
        result.filterComplex,
        contains('xfade=transition=slideleft:duration=1.000:offset=3.000'),
      );
      expect(
        result.filterComplex,
        contains('xfade=transition=fadewhite:duration=0.500:offset=7.500'),
      );
      expect(result.filterComplex, contains('acrossfade=d=1.000'));
      expect(result.filterComplex, contains('acrossfade=d=0.500'));
    });
  });
}
