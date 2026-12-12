import '../../editor/domain/models/ward_project.dart';
import '../../editor/domain/timeline_operations.dart';

class RenderedOverlayLayer {
  const RenderedOverlayLayer({
    required this.imagePath,
    required this.startMs,
    required this.endMs,
  });

  final String imagePath;
  final int startMs;
  final int endMs;
}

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

  /// Maps all 20 supported [TransitionType]s + direction to exact FFmpeg `xfade` names.
  static String resolveXfadeName(TransitionSpec spec) {
    return switch (spec.type) {
      TransitionType.none => 'fade',
      TransitionType.fade => 'fade',
      TransitionType.dissolve => 'dissolve',
      TransitionType.slideLeft => 'slideleft',
      TransitionType.slideRight => 'slideright',
      TransitionType.slideUp => 'slideup',
      TransitionType.slideDown => 'slidedown',
      TransitionType.push => switch (spec.direction) {
          TransitionDirection.left => 'smoothleft',
          TransitionDirection.right => 'smoothright',
          TransitionDirection.up => 'smoothup',
          TransitionDirection.down => 'smoothdown',
        },
      TransitionType.zoomIn => 'zoomin',
      TransitionType.zoomOut => 'circleopen',
      TransitionType.spin => 'radial',
      TransitionType.blur => 'hblur',
      TransitionType.glitch => 'pixelize',
      TransitionType.wipe => switch (spec.direction) {
          TransitionDirection.left => 'wipeleft',
          TransitionDirection.right => 'wiperight',
          TransitionDirection.up => 'wipeup',
          TransitionDirection.down => 'wipedown',
        },
      TransitionType.flash => 'fadewhite',
      TransitionType.shake => 'squeezev',
      TransitionType.cube => 'horzopen',
      TransitionType.pageCurl => 'diagtl',
      TransitionType.mirror => 'vertopen',
      TransitionType.luma => 'fadeblack',
      TransitionType.whipPan => switch (spec.direction) {
          TransitionDirection.left || TransitionDirection.right => 'horzclose',
          TransitionDirection.up || TransitionDirection.down => 'vertclose',
        },
    };
  }

  static String? _buildSlowMotionFilter(ClipItem clip, int targetFps) {
    if (!clip.hasSlowMotionSegment) return null;
    return switch (clip.slowMotionMode) {
      SlowMotionMode.none => null,
      SlowMotionMode.frameBlend => 'fps=$targetFps,tblend=all_mode=average',
      SlowMotionMode.opticalFlow =>
        'minterpolate=fps=$targetFps:mi_mode=mci:mc_mode=aobmc:me_mode=bidir:vsbmc=1',
    };
  }

  static String? _buildVolumeFilter(ClipItem clip) {
    if (clip.volumePoints.isNotEmpty) {
      final sorted = [...clip.volumePoints]
        ..sort((a, b) => a.timeMs.compareTo(b.timeMs));
      if (sorted.length == 1) {
        return 'volume=${sorted.first.volume.toStringAsFixed(3)}';
      }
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
    List<(int startMs, int endMs)> voiceIntervals, {
    bool includeConstantSpeed = true,
  }) {
    final chain = <String>[];

    if (clip.isReversed) {
      chain.add('areverse');
    }

    if (includeConstantSpeed && (clip.speed - 1.0).abs() > 0.005) {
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

  /// Appends piecewise Speed Ramp sub-segments for clip [i] producing [vLabel] & [aLabel].
  static void _appendSpeedRampClipFilters({
    required int inputIndex,
    required ClipItem clip,
    required int targetW,
    required int targetH,
    required int targetFps,
    required List<(int, int)> voiceIntervals,
    required List<String> filterParts,
    required String vLabel,
    required String aLabel,
  }) {
    const segments = 8;
    final curve = clip.speedRamp!;
    final trimLen = clip.trimmedSourceMs;
    final hasActiveAudio = clip.hasAudio && !clip.isMuted && !clip.isFreezeFrame;

    final vSplits = List.generate(segments, (s) => 'v${inputIndex}_sp$s');
    filterParts.add('[$inputIndex:v]split=$segments${vSplits.map((l) => '[$l]').join()}');

    List<String> aSplits = const [];
    if (hasActiveAudio) {
      aSplits = List.generate(segments, (s) => 'a${inputIndex}_sp$s');
      filterParts.add('[$inputIndex:a]asplit=$segments${aSplits.map((l) => '[$l]').join()}');
    }

    final segConcat = StringBuffer();
    for (var s = 0; s < segments; s++) {
      final u0 = s / segments;
      final u1 = (s + 1) / segments;
      final uMid = (u0 + u1) * 0.5;
      final segSpeed = curve.evaluateSpeedAt(uMid).clamp(0.1, 10.0);

      final segStartMs = clip.trimStartMs + (trimLen * u0).round();
      final segEndMs = clip.trimStartMs + (trimLen * u1).round();
      final segV = 'v${inputIndex}_r$s';
      final segA = 'a${inputIndex}_r$s';

      filterParts.add(
        '[${vSplits[s]}]trim=start=${_sec(segStartMs)}:end=${_sec(segEndMs)},'
        'setpts=(PTS-STARTPTS)/${segSpeed.toStringAsFixed(4)}[$segV]',
      );

      if (hasActiveAudio) {
        final speedAudioFilter = clip.preservePitch
            ? buildAtempoChain(segSpeed)
            : 'asetrate=${(48000 * segSpeed).round().clamp(4800, 480000)},aresample=48000';
        filterParts.add(
          '[${aSplits[s]}]atrim=start=${_sec(segStartMs)}:end=${_sec(segEndMs)},'
          'asetpts=PTS-STARTPTS,$speedAudioFilter,'
          'aformat=sample_rates=48000:channel_layouts=stereo[$segA]',
        );
        segConcat.write('[$segV][$segA]');
      } else {
        segConcat.write('[$segV]');
      }
    }

    final slowMo = _buildSlowMotionFilter(clip, targetFps);
    final postV = <String>[
      if (clip.isReversed) 'reverse',
      'scale=$targetW:$targetH:force_original_aspect_ratio=decrease',
      'pad=$targetW:$targetH:(ow-iw)/2:(oh-ih)/2:color=black',
      'setsar=1',
      if (slowMo != null) slowMo,
      'fps=$targetFps',
      'format=yuv420p',
    ];

    if (hasActiveAudio) {
      filterParts.add(
        '${segConcat.toString()}concat=n=$segments:v=1:a=1[v${inputIndex}_rc][a${inputIndex}_rc]',
      );
      filterParts.add('[v${inputIndex}_rc]${postV.join(',')}[$vLabel]');
      final postA = [
        ..._buildAudioModifiers(
          clip,
          voiceIntervals,
          includeConstantSpeed: false,
        ),
        'aformat=sample_rates=48000:channel_layouts=stereo',
      ];
      filterParts.add('[a${inputIndex}_rc]${postA.join(',')}[$aLabel]');
    } else {
      filterParts.add(
        '${segConcat.toString()}concat=n=$segments:v=1:a=0[v${inputIndex}_rc]',
      );
      filterParts.add('[v${inputIndex}_rc]${postV.join(',')}[$vLabel]');
      filterParts.add(
        'anullsrc=channel_layout=stereo:sample_rate=48000:d=${_sec(clip.effectiveDurationMs)}[$aLabel]',
      );
    }
  }

  /// Converts a [WardProject] and [ExportSettings] into deterministic FFmpeg
  /// CLI arguments. The UI layer never constructs FFmpeg strings directly.
  FfmpegBuildResult buildExportCommand({
    required WardProject project,
    required ExportSettings settings,
    required String outputPath,
    List<RenderedOverlayLayer> overlayLayers = const [],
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

    final overlayInputStartIndex = audioInputStartIndex + audioClips.length;
    for (final layer in overlayLayers) {
      args.addAll(['-i', layer.imagePath]);
    }

    final filterParts = <String>[];
    final hasAnyTransition = videoClips.any(
      (c) => c.transitionOut != null && c.transitionOut!.isActive,
    );

    for (var i = 0; i < videoClips.length; i++) {
      final clip = videoClips[i];
      final vLabel = 'v$i';
      final aLabel = 'a$i';

      if (clip.hasSpeedRamp && !clip.isFreezeFrame) {
        _appendSpeedRampClipFilters(
          inputIndex: i,
          clip: clip,
          targetW: targetW,
          targetH: targetH,
          targetFps: settings.fps,
          voiceIntervals: voiceIntervals,
          filterParts: filterParts,
          vLabel: vLabel,
          aLabel: aLabel,
        );
        continue;
      }

      final startSec = _sec(clip.trimStartMs);
      final endSec = _sec(clip.trimEndMs);
      final durSec = _sec(clip.effectiveDurationMs);

      if (clip.isFreezeFrame) {
        filterParts.add(
          '[$i:v]scale=$targetW:$targetH:force_original_aspect_ratio=decrease,'
          'pad=$targetW:$targetH:(ow-iw)/2:(oh-ih)/2:color=black,'
          'setsar=1,fps=${settings.fps},format=yuv420p,setpts=PTS-STARTPTS[$vLabel]',
        );
      } else {
        final slowMo = _buildSlowMotionFilter(clip, settings.fps);
        final vChain = <String>[
          'trim=start=$startSec:end=$endSec',
          'setpts=(PTS-STARTPTS)/${clip.speed.toStringAsFixed(4)}',
          if (clip.isReversed) 'reverse',
          'scale=$targetW:$targetH:force_original_aspect_ratio=decrease',
          'pad=$targetW:$targetH:(ow-iw)/2:(oh-ih)/2:color=black',
          'setsar=1',
          if (slowMo != null) slowMo,
          'fps=${settings.fps}',
          if (hasAnyTransition) 'format=yuv420p',
        ];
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
    }

    String finalVideoLabel;
    String baseAudioLabel;

    if (videoClips.length == 1) {
      finalVideoLabel = 'v0';
      baseAudioLabel = 'a0';
    } else if (!hasAnyTransition) {
      final concatInputs = StringBuffer();
      for (var i = 0; i < videoClips.length; i++) {
        concatInputs.write('[v$i][a$i]');
      }
      filterParts.add(
        '${concatInputs.toString()}concat=n=${videoClips.length}:v=1:a=1[vcat][acat]',
      );
      finalVideoLabel = 'vcat';
      baseAudioLabel = 'acat';
    } else {
      // Pairwise xfade + acrossfade chaining with exact cumulative offset math
      var curV = 'v0';
      var curA = 'a0';
      var accumDurMs = videoClips.first.effectiveDurationMs;

      for (var i = 0; i < videoClips.length - 1; i++) {
        final left = videoClips[i];
        final right = videoClips[i + 1];
        final nextV = 'v${i + 1}';
        final nextA = 'a${i + 1}';
        final outV = i == videoClips.length - 2 ? 'vcat' : 'vx$i';
        final outA = i == videoClips.length - 2 ? 'acat' : 'ax$i';

        final spec = left.transitionOut;
        if (spec != null && spec.isActive) {
          final maxDur = TimelineOperations.maxAllowedTransitionMs(left, right);
          final durMs = spec.durationMs.clamp(
            TimelineOperations.minTransitionDurationMs,
            maxDur < TimelineOperations.minTransitionDurationMs
                ? TimelineOperations.minTransitionDurationMs
                : maxDur,
          );
          final offsetMs = (accumDurMs - durMs).clamp(0, accumDurMs);
          final xfadeName = resolveXfadeName(spec);

          filterParts.add(
            '[$curV][$nextV]xfade=transition=$xfadeName:'
            'duration=${_sec(durMs)}:offset=${_sec(offsetMs)}[$outV]',
          );
          filterParts.add(
            '[$curA][$nextA]acrossfade=d=${_sec(durMs)}:c1=tri:c2=tri[$outA]',
          );
          accumDurMs = accumDurMs + right.effectiveDurationMs - durMs;
        } else {
          filterParts.add(
            '[$curV][$curA][$nextV][$nextA]concat=n=2:v=1:a=1[$outV][$outA]',
          );
          accumDurMs += right.effectiveDurationMs;
        }
        curV = outV;
        curA = outA;
      }
      finalVideoLabel = curV;
      baseAudioLabel = curA;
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
      final needsLimiter = videoClips.any(
        (c) =>
            !c.isMuted &&
            (c.volume > 1.0 || c.volumePoints.any((p) => p.volume > 1.0)),
      );
      if (needsLimiter) {
        filterParts.add(
          '[$baseAudioLabel]alimiter=limit=0.95:attack=5:release=50[alim]',
        );
        finalAudioLabel = 'alim';
      }
    }

    // Composite Flutter-rasterized Arabic text / caption PNG layers
    for (var k = 0; k < overlayLayers.length; k++) {
      final layer = overlayLayers[k];
      final ovInputIdx = overlayInputStartIndex + k;
      final nextLabel = 'vov$k';
      filterParts.add(
        '[$finalVideoLabel][$ovInputIdx:v]overlay=0:0:'
        "enable='between(t,${_sec(layer.startMs)},${_sec(layer.endMs)})'[$nextLabel]",
      );
      finalVideoLabel = nextLabel;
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
