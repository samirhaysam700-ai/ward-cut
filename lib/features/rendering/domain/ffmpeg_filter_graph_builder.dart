import '../../editor/domain/models/ward_project.dart';
import '../../editor/domain/timeline_operations.dart';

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

  /// Chains FFmpeg `atempo` stages so any speed from 0.1x to 10.0x preserves pitch.
  static String buildAtempoChain(double speed) {
    var remaining = speed.clamp(0.1, 10.0);
    final stages = <String>[];
    while (remaining > 2.0) {
      stages.add('atempo=2.0');
      remaining /= 2.0;
    }
    while (remaining < 0.5) {
      stages.add('atempo=0.5');
      remaining /= 0.5;
    }
    if ((remaining - 1.0).abs() > 0.001 || stages.isEmpty) {
      stages.add('atempo=${remaining.toStringAsFixed(4)}');
    }
    return stages.join(',');
  }

  static String? _buildVolumeFilter(ClipItem clip) {
    if (clip.volumePoints.isNotEmpty) {
      final sorted = [...clip.volumePoints]
        ..sort((a, b) => a.timeMs.compareTo(b.timeMs));
      if (sorted.length == 1) {
        return 'volume=${sorted.first.volume.toStringAsFixed(3)}';
      }
      // Piecewise-linear FFmpeg volume expression evaluated per frame.
      var expr = sorted.last.volume.toStringAsFixed(3);
      for (var i = sorted.length - 2; i >= 0; i--) {
        final a = sorted[i];
        final b = sorted[i + 1];
        final t0 = _sec(a.timeMs);
        final t1 = _sec(b.timeMs);
        final v0 = a.volume.toStringAsFixed(3);
        final dv = (b.volume - a.volume).toStringAsFixed(3);
        final dt = ((b.timeMs - a.timeMs) / 1000.0)
            .clamp(0.001, 36000.0)
            .toStringAsFixed(3);
        expr = "if(lt(t,$t1),$v0+$dv*(t-$t0)/$dt,$expr)";
      }
      final firstT = _sec(sorted.first.timeMs);
      final firstV = sorted.first.volume.toStringAsFixed(3);
      expr = "if(lt(t,$firstT),$firstV,$expr)";
      return "volume='$expr':eval=frame";
    }
    if ((clip.volume - 1.0).abs() > 0.005) {
      return 'volume=${clip.volume.toStringAsFixed(3)}';
    }
    return null;
  }

  static String? _buildDuckingFilter(
    ClipItem clip,
    List<(int startMs, int endMs)> voiceIntervals,
  ) {
    if (!clip.duckingEnabled || voiceIntervals.isEmpty) return null;
    final conditions = <String>[];
    for (final (vStart, vEnd) in voiceIntervals) {
      final relStart = (vStart - clip.timelineStartMs)
          .clamp(0, clip.effectiveDurationMs);
      final relEnd = (vEnd - clip.timelineStartMs)
          .clamp(0, clip.effectiveDurationMs);
      if (relEnd > relStart) {
        conditions.add('between(t,${_sec(relStart)},${_sec(relEnd)})');
      }
    }
    if (conditions.isEmpty) return null;
    final duck = TimelineOperations.duckingGainFactor.toStringAsFixed(2);
    return "volume='if(${conditions.join('+')},$duck,1.0)':eval=frame";
  }

  static List<String> _buildAudioModifiers(
    ClipItem clip,
    List<(int startMs, int endMs)> voiceIntervals,
  ) {
    final chain = <String>[];

    if (clip.isReversed) {
      chain.add('areverse');
    }

    if ((clip.speed - 1.0).abs() > 0.005) {
      if (clip.preservePitch) {
        chain.add(buildAtempoChain(clip.speed));
      } else {
        final scaledRate = (48000 * clip.speed).round().clamp(4800, 480000);
        chain.add('asetrate=$scaledRate,aresample=48000');
      }
    }

    final volFilter = _buildVolumeFilter(clip);
    if (volFilter != null) {
      chain.add(volFilter);
    }

    final duckFilter = _buildDuckingFilter(clip, voiceIntervals);
    if (duckFilter != null) {
      chain.add(duckFilter);
    }

    if (clip.fadeInMs > 0) {
      chain.add('afade=t=in:st=0:d=${_sec(clip.fadeInMs)}');
    }
    if (clip.fadeOutMs > 0) {
      final outStartMs = (clip.effectiveDurationMs - clip.fadeOutMs)
          .clamp(0, clip.effectiveDurationMs);
      chain.add(
        'afade=t=out:st=${_sec(outStartMs)}:d=${_sec(clip.fadeOutMs)}',
      );
    }

    return chain;
  }

  /// Converts a [WardProject] and [ExportSettings] into deterministic FFmpeg
  /// CLI arguments. The UI layer never constructs FFmpeg strings directly.
  FfmpegBuildResult buildExportCommand({
    required WardProject project,
    required ExportSettings settings,
    required String outputPath,
    String watermarkFontPath = '/system/fonts/Roboto-Regular.ttf',
  }) {
    final videoClips = project.primaryClips;
    if (videoClips.isEmpty) {
      throw StateError('Cannot export a project with no video clips.');
    }

    final audioClips = project.allAudioClips
        .where((c) => !c.isMuted && c.hasAudio)
        .toList();
    final voiceIntervals = TimelineOperations.voiceDuckingIntervals(project);

    final (targetW, targetH) = resolveTargetDimensions(
      project: project,
      resolution: settings.resolution,
    );

    final args = <String>['-y'];
    for (final clip in videoClips) {
      if (clip.isFreezeFrame) {
        args.addAll([
          '-loop',
          '1',
          '-t',
          _sec(clip.effectiveDurationMs),
          '-i',
          clip.sourcePath,
        ]);
      } else {
        args.addAll(['-i', clip.sourcePath]);
      }
    }

    final audioInputStartIndex = videoClips.length;
    for (final audioClip in audioClips) {
      args.addAll(['-i', audioClip.sourcePath]);
    }

    final filterParts = <String>[];
    final concatInputs = StringBuffer();

    for (var i = 0; i < videoClips.length; i++) {
      final clip = videoClips[i];
      final startSec = _sec(clip.trimStartMs);
      final endSec = _sec(clip.trimEndMs);
      final durSec = _sec(clip.effectiveDurationMs);

      final vLabel = 'v$i';
      final aLabel = 'a$i';

      if (clip.isFreezeFrame) {
        filterParts.add(
          '[$i:v]scale=$targetW:$targetH:force_original_aspect_ratio=decrease,'
          'pad=$targetW:$targetH:(ow-iw)/2:(oh-ih)/2:color=black,'
          'setsar=1,fps=${settings.fps},setpts=PTS-STARTPTS[$vLabel]',
        );
      } else {
        final vChain = <String>[
          'trim=start=$startSec:end=$endSec',
          'setpts=(PTS-STARTPTS)/${clip.speed.toStringAsFixed(4)}',
        ];
        if (clip.isReversed) {
          vChain.add('reverse');
        }
        vChain.addAll([
          'scale=$targetW:$targetH:force_original_aspect_ratio=decrease',
          'pad=$targetW:$targetH:(ow-iw)/2:(oh-ih)/2:color=black',
          'setsar=1',
          'fps=${settings.fps}',
        ]);
        filterParts.add('[$i:v]${vChain.join(',')}[$vLabel]');
      }

      if (clip.hasAudio && !clip.isMuted && !clip.isFreezeFrame) {
        final aChain = <String>[
          'atrim=start=$startSec:end=$endSec',
          'asetpts=PTS-STARTPTS',
          ..._buildAudioModifiers(clip, voiceIntervals),
          'aformat=sample_rates=48000:channel_layouts=stereo',
        ];
        filterParts.add('[$i:a]${aChain.join(',')}[$aLabel]');
      } else {
        filterParts.add(
          'anullsrc=channel_layout=stereo:sample_rate=48000:d=$durSec[$aLabel]',
        );
      }

      concatInputs.write('[$vLabel][$aLabel]');
    }

    String finalVideoLabel;
    String baseAudioLabel;

    if (videoClips.length == 1) {
      finalVideoLabel = 'v0';
      baseAudioLabel = 'a0';
    } else {
      filterParts.add(
        '${concatInputs.toString()}concat=n=${videoClips.length}:v=1:a=1[vcat][acat]',
      );
      finalVideoLabel = 'vcat';
      baseAudioLabel = 'acat';
    }

    // Mix additional audio tracks (detached audio, voiceovers, music, SFX)
    String finalAudioLabel = baseAudioLabel;
    if (audioClips.isNotEmpty) {
      final mixLabels = <String>['[$baseAudioLabel]'];
      for (var j = 0; j < audioClips.length; j++) {
        final audioClip = audioClips[j];
        final inputIdx = audioInputStartIndex + j;
        final label = 'au$j';
        final aChain = <String>[
          'atrim=start=${_sec(audioClip.trimStartMs)}:end=${_sec(audioClip.trimEndMs)}',
          'asetpts=PTS-STARTPTS',
          ..._buildAudioModifiers(audioClip, voiceIntervals),
          'aformat=sample_rates=48000:channel_layouts=stereo',
        ];
        if (audioClip.timelineStartMs > 0) {
          aChain.add(
            'adelay=${audioClip.timelineStartMs}|${audioClip.timelineStartMs}',
          );
        }
        filterParts.add('[$inputIdx:a]${aChain.join(',')}[$label]');
        mixLabels.add('[$label]');
      }
      filterParts.add(
        '${mixLabels.join()}amix=inputs=${mixLabels.length}:duration=first:dropout_transition=0:normalize=0,'
        'alimiter=limit=0.95:attack=5:release=50[amixout]',
      );
      finalAudioLabel = 'amixout';
    } else {
      // Soft peak limiter prevents digital clipping when single clip volume > 100%
      final needsLimiter = videoClips.any(
        (c) => !c.isMuted && (c.volume > 1.0 || c.volumePoints.any((p) => p.volume > 1.0)),
      );
      if (needsLimiter) {
        filterParts.add(
          '[$baseAudioLabel]alimiter=limit=0.95:attack=5:release=50[alim]',
        );
        finalAudioLabel = 'alim';
      }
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
