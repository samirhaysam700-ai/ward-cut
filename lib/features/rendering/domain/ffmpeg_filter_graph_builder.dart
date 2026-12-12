import '../../editor/domain/models/ward_project.dart';

class FfmpegBuildResult {
  const FfmpegBuildResult({
    required this.arguments,
    required this.filterComplex,
    required this.expectedDurationMs,
    required this.targetWidth,
    required this.targetHeight,
  });

  final List<String> arguments;
  final String filterComplex;
  final int expectedDurationMs;
  final int targetWidth;
  final int targetHeight;
}

class FfmpegFilterGraphBuilder {
  const FfmpegFilterGraphBuilder();

  static int _makeEven(int value) {
    final safe = value < 2 ? 2 : value;
    return (safe ~/ 2) * 2;
  }

  static (int width, int height) resolveTargetDimensions({
    required WardProject project,
    required ExportResolution resolution,
  }) {
    final shortEdge = resolution.shortEdge;
    final ratio = project.previewAspectRatio;
    if (ratio >= 1.0) {
      final height = _makeEven(shortEdge);
      final width = _makeEven((shortEdge * ratio).round());
      return (width, height);
    } else {
      final width = _makeEven(shortEdge);
      final height = _makeEven((shortEdge / ratio).round());
      return (width, height);
    }
  }

  static String _sec(int ms) => (ms / 1000.0).toStringAsFixed(3);

  /// Converts a [WardProject] and [ExportSettings] into deterministic FFmpeg
  /// CLI arguments. The UI layer never constructs FFmpeg strings directly.
  FfmpegBuildResult buildExportCommand({
    required WardProject project,
    required ExportSettings settings,
    required String outputPath,
    String watermarkFontPath = '/system/fonts/Roboto-Regular.ttf',
  }) {
    final clips = project.primaryClips;
    if (clips.isEmpty) {
      throw StateError('Cannot export a project with no video clips.');
    }

    final (targetW, targetH) = resolveTargetDimensions(
      project: project,
      resolution: settings.resolution,
    );

    final args = <String>['-y'];
    for (final clip in clips) {
      args.addAll(['-i', clip.sourcePath]);
    }

    final filterParts = <String>[];
    final concatInputs = StringBuffer();

    for (var i = 0; i < clips.length; i++) {
      final clip = clips[i];
      final startSec = _sec(clip.trimStartMs);
      final endSec = _sec(clip.trimEndMs);
      final durSec = _sec(clip.effectiveDurationMs);

      final vLabel = 'v$i';
      final aLabel = 'a$i';

      filterParts.add(
        '[$i:v]trim=start=$startSec:end=$endSec,'
        'setpts=PTS-STARTPTS,'
        'scale=$targetW:$targetH:force_original_aspect_ratio=decrease,'
        'pad=$targetW:$targetH:(ow-iw)/2:(oh-ih)/2:color=black,'
        'setsar=1,fps=${settings.fps}[$vLabel]',
      );

      if (clip.hasAudio) {
        filterParts.add(
          '[$i:a]atrim=start=$startSec:end=$endSec,'
          'asetpts=PTS-STARTPTS,'
          'aformat=sample_rates=48000:channel_layouts=stereo[$aLabel]',
        );
      } else {
        filterParts.add(
          'anullsrc=channel_layout=stereo:sample_rate=48000:d=$durSec[$aLabel]',
        );
      }

      concatInputs.write('[$vLabel][$aLabel]');
    }

    String finalVideoLabel;
    String finalAudioLabel;

    if (clips.length == 1) {
      finalVideoLabel = 'v0';
      finalAudioLabel = 'a0';
    } else {
      filterParts.add(
        '${concatInputs.toString()}concat=n=${clips.length}:v=1:a=1[vcat][acat]',
      );
      finalVideoLabel = 'vcat';
      finalAudioLabel = 'acat';
    }

    if (settings.includeWatermark) {
      final fontSize = (targetW * 0.032).round().clamp(18, 64);
      filterParts.add(
        '[$finalVideoLabel]drawtext='
        "fontfile=$watermarkFontPath:text='Ward Cut':"
        'fontcolor=white@0.72:fontsize=$fontSize:'
        'x=w-tw-24:y=h-th-24:box=1:boxcolor=black@0.35:boxborderw=8[vout]',
      );
      finalVideoLabel = 'vout';
    }

    final filterComplex = filterParts.join(';');

    args.addAll([
      '-filter_complex',
      filterComplex,
      '-map',
      '[$finalVideoLabel]',
      '-map',
      '[$finalAudioLabel]',
      '-c:v',
      'libx264',
      '-preset',
      'veryfast',
      '-pix_fmt',
      'yuv420p',
      '-b:v',
      '${settings.videoBitrateKbps}k',
      '-r',
      '${settings.fps}',
      '-c:a',
      'aac',
      '-b:a',
      '192k',
      '-ar',
      '48000',
      '-ac',
      '2',
      '-movflags',
      '+faststart',
      outputPath,
    ]);

    return FfmpegBuildResult(
      arguments: args,
      filterComplex: filterComplex,
      expectedDurationMs: project.totalDurationMs,
      targetWidth: targetW,
      targetHeight: targetH,
    );
  }
}
