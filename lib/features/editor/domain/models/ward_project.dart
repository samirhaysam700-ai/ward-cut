import 'dart:convert';
import 'dart:math' as math;

import '../../../captions/domain/caption_models.dart';
import '../../../captions/domain/caption_presets.dart';
import '../../../fonts/domain/arabic_font_item.dart';

enum CanvasAspectRatio {
  original,
  ratio9x16,
  ratio16x9,
  ratio1x1,
  ratio4x5,
  ratio3x4,
}

enum TrackType {
  video,
  overlay,
  audio,
}

enum AudioRole {
  original,
  music,
  voiceover,
  sfx,
}

enum SlowMotionMode {
  none,
  frameBlend,
  opticalFlow,
}

enum SpeedRampPreset {
  custom,
  montage,
  bullet,
  hero,
  flashIn,
  flashOut,
}

enum TransitionType {
  none,
  fade,
  dissolve,
  slideLeft,
  slideRight,
  slideUp,
  slideDown,
  push,
  zoomIn,
  zoomOut,
  spin,
  blur,
  glitch,
  wipe,
  flash,
  shake,
  cube,
  pageCurl,
  mirror,
  luma,
  whipPan,
}

enum TransitionDirection {
  left,
  right,
  up,
  down,
}

enum TransitionEasing {
  linear,
  easeIn,
  easeOut,
  easeInOut,
}

enum SyncStatus {
  local,
  dirty,
  synced,
}

enum ExportResolution {
  p480(480, '480p'),
  p720(720, '720p'),
  p1080(1080, '1080p'),
  uhd4k(2160, '4K');

  const ExportResolution(this.shortEdge, this.label);
  final int shortEdge;
  final String label;
}

enum ExportBitratePreset {
  low(0.6),
  medium(1.0),
  high(1.5),
  ultra(2.2);

  const ExportBitratePreset(this.multiplier);
  final double multiplier;
}

class SpeedRampPoint {
  const SpeedRampPoint({
    required this.position,
    required this.speed,
  });

  /// Normalized source position from 0.0 (start) to 1.0 (end).
  final double position;

  /// Speed multiplier at this point (0.1x to 10.0x).
  final double speed;

  SpeedRampPoint copyWith({double? position, double? speed}) {
    return SpeedRampPoint(
      position: (position ?? this.position).clamp(0.0, 1.0),
      speed: (speed ?? this.speed).clamp(0.1, 10.0),
    );
  }

  Map<String, dynamic> toJson() => {
        'position': position,
        'speed': speed,
      };

  factory SpeedRampPoint.fromJson(Map<String, dynamic> json) => SpeedRampPoint(
        position: ((json['position'] as num?) ?? 0.0).toDouble().clamp(0.0, 1.0),
        speed: ((json['speed'] as num?) ?? 1.0).toDouble().clamp(0.1, 10.0),
      );
}

class SpeedRampCurve {
  const SpeedRampCurve({
    this.preset = SpeedRampPreset.custom,
    required this.points,
  });

  final SpeedRampPreset preset;
  final List<SpeedRampPoint> points;

  static SpeedRampCurve forPreset(SpeedRampPreset preset) {
    return switch (preset) {
      SpeedRampPreset.montage => const SpeedRampCurve(
          preset: SpeedRampPreset.montage,
          points: [
            SpeedRampPoint(position: 0.0, speed: 3.5),
            SpeedRampPoint(position: 0.35, speed: 0.45),
            SpeedRampPoint(position: 0.65, speed: 0.45),
            SpeedRampPoint(position: 1.0, speed: 3.2),
          ],
        ),
      SpeedRampPreset.bullet => const SpeedRampCurve(
          preset: SpeedRampPreset.bullet,
          points: [
            SpeedRampPoint(position: 0.0, speed: 4.5),
            SpeedRampPoint(position: 0.3, speed: 0.25),
            SpeedRampPoint(position: 0.7, speed: 0.25),
            SpeedRampPoint(position: 1.0, speed: 4.0),
          ],
        ),
      SpeedRampPreset.hero => const SpeedRampCurve(
          preset: SpeedRampPreset.hero,
          points: [
            SpeedRampPoint(position: 0.0, speed: 2.5),
            SpeedRampPoint(position: 0.25, speed: 0.35),
            SpeedRampPoint(position: 0.6, speed: 0.35),
            SpeedRampPoint(position: 0.85, speed: 5.0),
            SpeedRampPoint(position: 1.0, speed: 2.0),
          ],
        ),
      SpeedRampPreset.flashIn => const SpeedRampCurve(
          preset: SpeedRampPreset.flashIn,
          points: [
            SpeedRampPoint(position: 0.0, speed: 5.5),
            SpeedRampPoint(position: 0.25, speed: 1.2),
            SpeedRampPoint(position: 1.0, speed: 1.0),
          ],
        ),
      SpeedRampPreset.flashOut => const SpeedRampCurve(
          preset: SpeedRampPreset.flashOut,
          points: [
            SpeedRampPoint(position: 0.0, speed: 1.0),
            SpeedRampPoint(position: 0.75, speed: 1.2),
            SpeedRampPoint(position: 1.0, speed: 5.5),
          ],
        ),
      SpeedRampPreset.custom => const SpeedRampCurve(
          preset: SpeedRampPreset.custom,
          points: [
            SpeedRampPoint(position: 0.0, speed: 1.0),
            SpeedRampPoint(position: 0.5, speed: 1.0),
            SpeedRampPoint(position: 1.0, speed: 1.0),
          ],
        ),
    };
  }

  /// Cosine-smoothed speed evaluation at normalized source position [u] in [0, 1].
  double evaluateSpeedAt(double u) {
    if (points.isEmpty) return 1.0;
    final sorted = [...points]
      ..sort((a, b) => a.position.compareTo(b.position));
    final clamped = u.clamp(0.0, 1.0);
    if (clamped <= sorted.first.position) return sorted.first.speed;
    if (clamped >= sorted.last.position) return sorted.last.speed;

    for (var i = 0; i < sorted.length - 1; i++) {
      final a = sorted[i];
      final b = sorted[i + 1];
      if (clamped >= a.position && clamped <= b.position) {
        final span = b.position - a.position;
        if (span <= 0.0001) return b.speed;
        final rawT = ((clamped - a.position) / span).clamp(0.0, 1.0);
        // Smooth cosine easing between ramp control points
        final smoothT = (1.0 - math.cos(rawT * math.pi)) * 0.5;
        return (a.speed + (b.speed - a.speed) * smoothT).clamp(0.1, 10.0);
      }
    }
    return sorted.last.speed;
  }

  /// Computes exact resulting output duration by integrating dt / speed(u).
  int computeOutputDurationMs(int sourceDurationMs, {int steps = 64}) {
    if (sourceDurationMs <= 0) return 0;
    final du = 1.0 / steps;
    var integral = 0.0;
    for (var i = 0; i < steps; i++) {
      final uMid = (i + 0.5) * du;
      integral += du / evaluateSpeedAt(uMid);
    }
    return (sourceDurationMs * integral).round().clamp(100, 36000000);
  }

  /// Maps an output timeline offset inside the clip to its exact source offset.
  int mapOutputMsToSourceMs(
    int localOutputMs,
    int sourceDurationMs, {
    int steps = 64,
  }) {
    if (sourceDurationMs <= 0 || localOutputMs <= 0) return 0;
    final du = 1.0 / steps;
    var accumOutMs = 0.0;
    for (var i = 0; i < steps; i++) {
      final uMid = (i + 0.5) * du;
      final segOutMs = (sourceDurationMs * du) / evaluateSpeedAt(uMid);
      if (accumOutMs + segOutMs >= localOutputMs) {
        final frac = segOutMs > 0
            ? ((localOutputMs - accumOutMs) / segOutMs).clamp(0.0, 1.0)
            : 0.0;
        final u = (i + frac) * du;
        return (u * sourceDurationMs).round().clamp(0, sourceDurationMs);
      }
      accumOutMs += segOutMs;
    }
    return sourceDurationMs;
  }

  /// Evaluates instantaneous playback speed at [localOutputMs] for real-time preview.
  double speedAtOutputMs(int localOutputMs, int sourceDurationMs) {
    if (sourceDurationMs <= 0) return 1.0;
    final srcMs = mapOutputMsToSourceMs(localOutputMs, sourceDurationMs);
    return evaluateSpeedAt((srcMs / sourceDurationMs).clamp(0.0, 1.0));
  }

  SpeedRampCurve copyWith({
    SpeedRampPreset? preset,
    List<SpeedRampPoint>? points,
  }) {
    return SpeedRampCurve(
      preset: preset ?? this.preset,
      points: points ?? this.points,
    );
  }

  Map<String, dynamic> toJson() => {
        'preset': preset.name,
        'points': points.map((p) => p.toJson()).toList(),
      };

  factory SpeedRampCurve.fromJson(Map<String, dynamic> json) => SpeedRampCurve(
        preset: SpeedRampPreset.values.firstWhere(
          (p) => p.name == json['preset'],
          orElse: () => SpeedRampPreset.custom,
        ),
        points: ((json['points'] as List?) ?? const [])
            .map((p) => SpeedRampPoint.fromJson(
                  Map<String, dynamic>.from(p as Map),
                ))
            .toList(),
      );
}

class TransitionSpec {
  const TransitionSpec({
    this.type = TransitionType.none,
    this.durationMs = 500,
    this.direction = TransitionDirection.left,
    this.easing = TransitionEasing.easeInOut,
  });

  final TransitionType type;
  final int durationMs;
  final TransitionDirection direction;
  final TransitionEasing easing;

  bool get isActive => type != TransitionType.none && durationMs >= 100;

  double applyEasing(double t) {
    final x = t.clamp(0.0, 1.0);
    return switch (easing) {
      TransitionEasing.linear => x,
      TransitionEasing.easeIn => x * x,
      TransitionEasing.easeOut => 1.0 - (1.0 - x) * (1.0 - x),
      TransitionEasing.easeInOut =>
        x < 0.5 ? 2 * x * x : 1 - math.pow(-2 * x + 2, 2) / 2,
    };
  }

  TransitionSpec copyWith({
    TransitionType? type,
    int? durationMs,
    TransitionDirection? direction,
    TransitionEasing? easing,
  }) {
    return TransitionSpec(
      type: type ?? this.type,
      durationMs: (durationMs ?? this.durationMs).clamp(100, 3000),
      direction: direction ?? this.direction,
      easing: easing ?? this.easing,
    );
  }

  Map<String, dynamic> toJson() => {
        'type': type.name,
        'durationMs': durationMs,
        'direction': direction.name,
        'easing': easing.name,
      };

  factory TransitionSpec.fromJson(Map<String, dynamic> json) => TransitionSpec(
        type: TransitionType.values.firstWhere(
          (t) => t.name == json['type'],
          orElse: () => TransitionType.none,
        ),
        durationMs: ((json['durationMs'] as int?) ?? 500).clamp(100, 3000),
        direction: TransitionDirection.values.firstWhere(
          (d) => d.name == json['direction'],
          orElse: () => TransitionDirection.left,
        ),
        easing: TransitionEasing.values.firstWhere(
          (e) => e.name == json['easing'],
          orElse: () => TransitionEasing.easeInOut,
        ),
      );
}

class VolumeAutomationPoint {
  const VolumeAutomationPoint({
    required this.timeMs,
    required this.volume,
  });

  final int timeMs;
  final double volume;

  VolumeAutomationPoint copyWith({int? timeMs, double? volume}) {
    return VolumeAutomationPoint(
      timeMs: timeMs ?? this.timeMs,
      volume: volume ?? this.volume,
    );
  }

  Map<String, dynamic> toJson() => {
        'timeMs': timeMs,
        'volume': volume,
      };

  factory VolumeAutomationPoint.fromJson(Map<String, dynamic> json) =>
      VolumeAutomationPoint(
        timeMs: json['timeMs'] as int,
        volume: ((json['volume'] as num?) ?? 1.0).toDouble().clamp(0.0, 2.0),
      );
}

class TextOverlayItem {
  const TextOverlayItem({
    required this.id,
    required this.text,
    required this.startMs,
    required this.endMs,
    this.font = const FontSpec(),
    this.fontSize = 36.0,
    this.colorValue = 0xFFFFFFFF,
    this.strokeColorValue = 0xFF000000,
    this.strokeWidth = 2.0,
    this.backgroundColorValue = 0x66000000,
    this.posX = 0.5,
    this.posY = 0.78,
    this.opacity = 1.0,
  });

  final String id;
  final String text;
  final int startMs;
  final int endMs;
  final FontSpec font;
  final double fontSize;
  final int colorValue;
  final int strokeColorValue;
  final double strokeWidth;
  final int backgroundColorValue;
  final double posX;
  final double posY;
  final double opacity;

  int get durationMs => (endMs - startMs).clamp(200, 3600000);

  TextOverlayItem copyWith({
    String? id,
    String? text,
    int? startMs,
    int? endMs,
    FontSpec? font,
    double? fontSize,
    int? colorValue,
    int? strokeColorValue,
    double? strokeWidth,
    int? backgroundColorValue,
    double? posX,
    double? posY,
    double? opacity,
  }) {
    return TextOverlayItem(
      id: id ?? this.id,
      text: text ?? this.text,
      startMs: startMs ?? this.startMs,
      endMs: endMs ?? this.endMs,
      font: font ?? this.font,
      fontSize: (fontSize ?? this.fontSize).clamp(14.0, 120.0),
      colorValue: colorValue ?? this.colorValue,
      strokeColorValue: strokeColorValue ?? this.strokeColorValue,
      strokeWidth: (strokeWidth ?? this.strokeWidth).clamp(0.0, 12.0),
      backgroundColorValue: backgroundColorValue ?? this.backgroundColorValue,
      posX: (posX ?? this.posX).clamp(0.05, 0.95),
      posY: (posY ?? this.posY).clamp(0.08, 0.92),
      opacity: (opacity ?? this.opacity).clamp(0.0, 1.0),
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'text': text,
        'startMs': startMs,
        'endMs': endMs,
        'font': font.toJson(),
        'fontSize': fontSize,
        'colorValue': colorValue,
        'strokeColorValue': strokeColorValue,
        'strokeWidth': strokeWidth,
        'backgroundColorValue': backgroundColorValue,
        'posX': posX,
        'posY': posY,
        'opacity': opacity,
      };

  factory TextOverlayItem.fromJson(Map<String, dynamic> json) =>
      TextOverlayItem(
        id: json['id'] as String,
        text: (json['text'] as String?) ?? '',
        startMs: (json['startMs'] as int?) ?? 0,
        endMs: (json['endMs'] as int?) ?? 3000,
        font: json['font'] is Map
            ? FontSpec.fromJson(Map<String, dynamic>.from(json['font'] as Map))
            : const FontSpec(),
        fontSize: ((json['fontSize'] as num?) ?? 36.0).toDouble(),
        colorValue: (json['colorValue'] as int?) ?? 0xFFFFFFFF,
        strokeColorValue: (json['strokeColorValue'] as int?) ?? 0xFF000000,
        strokeWidth: ((json['strokeWidth'] as num?) ?? 2.0).toDouble(),
        backgroundColorValue:
            (json['backgroundColorValue'] as int?) ?? 0x66000000,
        posX: ((json['posX'] as num?) ?? 0.5).toDouble(),
        posY: ((json['posY'] as num?) ?? 0.78).toDouble(),
        opacity: ((json['opacity'] as num?) ?? 1.0).toDouble(),
      );
}

class Keyframe {
  const Keyframe({
    required this.id,
    required this.timeMs,
    required this.property,
    required this.value,
    this.easing = 'linear',
  });

  final String id;
  final int timeMs;
  final String property;
  final double value;
  final String easing;

  Map<String, dynamic> toJson() => {
        'id': id,
        'timeMs': timeMs,
        'property': property,
        'value': value,
        'easing': easing,
      };

  factory Keyframe.fromJson(Map<String, dynamic> json) => Keyframe(
        id: json['id'] as String,
        timeMs: json['timeMs'] as int,
        property: json['property'] as String,
        value: (json['value'] as num).toDouble(),
        easing: (json['easing'] as String?) ?? 'linear',
      );
}

class EffectNode {
  const EffectNode({
    required this.id,
    required this.type,
    this.parameters = const {},
    this.enabled = true,
  });

  final String id;
  final String type;
  final Map<String, dynamic> parameters;
  final bool enabled;

  Map<String, dynamic> toJson() => {
        'id': id,
        'type': type,
        'parameters': parameters,
        'enabled': enabled,
      };

  factory EffectNode.fromJson(Map<String, dynamic> json) => EffectNode(
        id: json['id'] as String,
        type: json['type'] as String,
        parameters: Map<String, dynamic>.from(
          (json['parameters'] as Map?) ?? const {},
        ),
        enabled: (json['enabled'] as bool?) ?? true,
      );
}

class ClipItem {
  const ClipItem({
    required this.id,
    required this.sourcePath,
    required this.sourceDurationMs,
    required this.trimStartMs,
    required this.trimEndMs,
    required this.timelineStartMs,
    this.proxyPath,
    this.reversedPreviewPath,
    this.thumbnailPath,
    this.filmstripPaths = const [],
    this.width = 1080,
    this.height = 1920,
    this.fps = 30.0,
    this.hasAudio = true,
    this.isAudioOnly = false,
    this.label,
    this.speed = 1.0,
    this.speedRamp,
    this.slowMotionMode = SlowMotionMode.none,
    this.preservePitch = true,
    this.isReversed = false,
    this.isFreezeFrame = false,
    this.transitionOut,
    this.volume = 1.0,
    this.isMuted = false,
    this.fadeInMs = 0,
    this.fadeOutMs = 0,
    this.waveformPeaks = const [],
    this.volumePoints = const [],
    this.audioRole = AudioRole.original,
    this.duckingEnabled = false,
    this.effects = const [],
    this.keyframes = const [],
  });

  final String id;
  final String sourcePath;
  final String? proxyPath;
  final String? reversedPreviewPath;
  final String? thumbnailPath;
  final List<String> filmstripPaths;
  final int sourceDurationMs;
  final int trimStartMs;
  final int trimEndMs;
  final int timelineStartMs;
  final int width;
  final int height;
  final double fps;
  final bool hasAudio;
  final bool isAudioOnly;
  final String? label;

  /// Constant playback speed (0.1x..10.0x) when [speedRamp] is null.
  final double speed;

  /// Optional variable speed curve inside the clip.
  final SpeedRampCurve? speedRamp;

  /// Frame interpolation quality for slow motion (< 1.0x).
  final SlowMotionMode slowMotionMode;

  final bool preservePitch;
  final bool isReversed;
  final bool isFreezeFrame;

  /// Transition between this clip and the following clip on the video track.
  final TransitionSpec? transitionOut;

  final double volume;
  final bool isMuted;
  final int fadeInMs;
  final int fadeOutMs;
  final List<double> waveformPeaks;
  final List<VolumeAutomationPoint> volumePoints;
  final AudioRole audioRole;
  final bool duckingEnabled;
  final List<EffectNode> effects;
  final List<Keyframe> keyframes;

  bool get hasSpeedRamp => speedRamp != null && speedRamp!.points.length >= 2;

  bool get hasSlowMotionSegment {
    if (hasSpeedRamp) {
      return speedRamp!.points.any((p) => p.speed < 0.98);
    }
    return speed < 0.98;
  }

  int get trimmedSourceMs => (trimEndMs - trimStartMs).clamp(0, sourceDurationMs);

  int get effectiveDurationMs {
    if (isFreezeFrame) {
      return trimmedSourceMs.clamp(200, 60000);
    }
    if (hasSpeedRamp) {
      return speedRamp!.computeOutputDurationMs(trimmedSourceMs);
    }
    final safeSpeed = speed.clamp(0.1, 10.0);
    return (trimmedSourceMs / safeSpeed).round().clamp(100, 36000000);
  }

  int get timelineEndMs => timelineStartMs + effectiveDurationMs;

  double instantaneousSpeedAtOutputMs(int localOutputMs) {
    if (hasSpeedRamp) {
      return speedRamp!.speedAtOutputMs(localOutputMs, trimmedSourceMs);
    }
    return speed.clamp(0.1, 10.0);
  }

  int mapOutputOffsetToSourceMs(int localOutputMs) {
    if (isFreezeFrame) return 0;
    final int relativeSourceMs;
    if (hasSpeedRamp) {
      relativeSourceMs =
          speedRamp!.mapOutputMsToSourceMs(localOutputMs, trimmedSourceMs);
    } else {
      relativeSourceMs =
          (localOutputMs * speed).round().clamp(0, trimmedSourceMs);
    }
    if (isReversed) {
      return (trimEndMs - relativeSourceMs).clamp(trimStartMs, trimEndMs);
    }
    return (trimStartMs + relativeSourceMs).clamp(trimStartMs, trimEndMs);
  }

  String get playbackPath {
    if (isReversed &&
        reversedPreviewPath != null &&
        reversedPreviewPath!.isNotEmpty) {
      return reversedPreviewPath!;
    }
    if (proxyPath != null && proxyPath!.isNotEmpty) {
      return proxyPath!;
    }
    return sourcePath;
  }

  bool get usesProxy => proxyPath != null && proxyPath!.isNotEmpty;

  double effectiveVolumeAtMs(int localClipMs) {
    if (isMuted || isFreezeFrame || !hasAudio) return 0.0;
    final dur = effectiveDurationMs;
    if (dur <= 0) return 0.0;
    final t = localClipMs.clamp(0, dur);

    var gain = volume.clamp(0.0, 2.0);
    if (volumePoints.isNotEmpty) {
      final sorted = [...volumePoints]
        ..sort((a, b) => a.timeMs.compareTo(b.timeMs));
      if (t <= sorted.first.timeMs) {
        gain = sorted.first.volume;
      } else if (t >= sorted.last.timeMs) {
        gain = sorted.last.volume;
      } else {
        for (var i = 0; i < sorted.length - 1; i++) {
          final a = sorted[i];
          final b = sorted[i + 1];
          if (t >= a.timeMs && t <= b.timeMs) {
            final span = (b.timeMs - a.timeMs);
            final frac = span > 0 ? (t - a.timeMs) / span : 0.0;
            gain = a.volume + (b.volume - a.volume) * frac;
            break;
          }
        }
      }
    }

    if (fadeInMs > 0 && t < fadeInMs) {
      gain *= (t / fadeInMs).clamp(0.0, 1.0);
    }
    if (fadeOutMs > 0 && t > dur - fadeOutMs) {
      gain *= ((dur - t) / fadeOutMs).clamp(0.0, 1.0);
    }

    return gain.clamp(0.0, 2.0);
  }

  double waveformAmplitudeAtMs(int localClipMs) {
    if (waveformPeaks.isEmpty || sourceDurationMs <= 0) return 0.35;
    final sourcePos = mapOutputOffsetToSourceMs(localClipMs);
    final frac = (sourcePos / sourceDurationMs).clamp(0.0, 0.9999);
    final idx = (frac * waveformPeaks.length).floor().clamp(
          0,
          waveformPeaks.length - 1,
        );
    return waveformPeaks[idx].clamp(0.0, 1.0);
  }

  ClipItem copyWith({
    String? id,
    String? sourcePath,
    String? proxyPath,
    bool clearProxyPath = false,
    String? reversedPreviewPath,
    bool clearReversedPreviewPath = false,
    String? thumbnailPath,
    List<String>? filmstripPaths,
    int? sourceDurationMs,
    int? trimStartMs,
    int? trimEndMs,
    int? timelineStartMs,
    int? width,
    int? height,
    double? fps,
    bool? hasAudio,
    bool? isAudioOnly,
    String? label,
    double? speed,
    SpeedRampCurve? speedRamp,
    bool clearSpeedRamp = false,
    SlowMotionMode? slowMotionMode,
    bool? preservePitch,
    bool? isReversed,
    bool? isFreezeFrame,
    TransitionSpec? transitionOut,
    bool clearTransitionOut = false,
    double? volume,
    bool? isMuted,
    int? fadeInMs,
    int? fadeOutMs,
    List<double>? waveformPeaks,
    List<VolumeAutomationPoint>? volumePoints,
    AudioRole? audioRole,
    bool? duckingEnabled,
    List<EffectNode>? effects,
    List<Keyframe>? keyframes,
  }) {
    return ClipItem(
      id: id ?? this.id,
      sourcePath: sourcePath ?? this.sourcePath,
      proxyPath: clearProxyPath ? null : (proxyPath ?? this.proxyPath),
      reversedPreviewPath: clearReversedPreviewPath
          ? null
          : (reversedPreviewPath ?? this.reversedPreviewPath),
      thumbnailPath: thumbnailPath ?? this.thumbnailPath,
      filmstripPaths: filmstripPaths ?? this.filmstripPaths,
      sourceDurationMs: sourceDurationMs ?? this.sourceDurationMs,
      trimStartMs: trimStartMs ?? this.trimStartMs,
      trimEndMs: trimEndMs ?? this.trimEndMs,
      timelineStartMs: timelineStartMs ?? this.timelineStartMs,
      width: width ?? this.width,
      height: height ?? this.height,
      fps: fps ?? this.fps,
      hasAudio: hasAudio ?? this.hasAudio,
      isAudioOnly: isAudioOnly ?? this.isAudioOnly,
      label: label ?? this.label,
      speed: speed ?? this.speed,
      speedRamp: clearSpeedRamp ? null : (speedRamp ?? this.speedRamp),
      slowMotionMode: slowMotionMode ?? this.slowMotionMode,
      preservePitch: preservePitch ?? this.preservePitch,
      isReversed: isReversed ?? this.isReversed,
      isFreezeFrame: isFreezeFrame ?? this.isFreezeFrame,
      transitionOut:
          clearTransitionOut ? null : (transitionOut ?? this.transitionOut),
      volume: volume ?? this.volume,
      isMuted: isMuted ?? this.isMuted,
      fadeInMs: fadeInMs ?? this.fadeInMs,
      fadeOutMs: fadeOutMs ?? this.fadeOutMs,
      waveformPeaks: waveformPeaks ?? this.waveformPeaks,
      volumePoints: volumePoints ?? this.volumePoints,
      audioRole: audioRole ?? this.audioRole,
      duckingEnabled: duckingEnabled ?? this.duckingEnabled,
      effects: effects ?? this.effects,
      keyframes: keyframes ?? this.keyframes,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'sourcePath': sourcePath,
        'proxyPath': proxyPath,
        'reversedPreviewPath': reversedPreviewPath,
        'thumbnailPath': thumbnailPath,
        'filmstripPaths': filmstripPaths,
        'sourceDurationMs': sourceDurationMs,
        'trimStartMs': trimStartMs,
        'trimEndMs': trimEndMs,
        'timelineStartMs': timelineStartMs,
        'width': width,
        'height': height,
        'fps': fps,
        'hasAudio': hasAudio,
        'isAudioOnly': isAudioOnly,
        'label': label,
        'speed': speed,
        'speedRamp': speedRamp?.toJson(),
        'slowMotionMode': slowMotionMode.name,
        'preservePitch': preservePitch,
        'isReversed': isReversed,
        'isFreezeFrame': isFreezeFrame,
        'transitionOut': transitionOut?.toJson(),
        'volume': volume,
        'isMuted': isMuted,
        'fadeInMs': fadeInMs,
        'fadeOutMs': fadeOutMs,
        'waveformPeaks': waveformPeaks,
        'volumePoints': volumePoints.map((p) => p.toJson()).toList(),
        'audioRole': audioRole.name,
        'duckingEnabled': duckingEnabled,
        'effects': effects.map((e) => e.toJson()).toList(),
        'keyframes': keyframes.map((k) => k.toJson()).toList(),
      };

  factory ClipItem.fromJson(Map<String, dynamic> json) => ClipItem(
        id: json['id'] as String,
        sourcePath: json['sourcePath'] as String,
        proxyPath: json['proxyPath'] as String?,
        reversedPreviewPath: json['reversedPreviewPath'] as String?,
        thumbnailPath: json['thumbnailPath'] as String?,
        filmstripPaths: List<String>.from(
          (json['filmstripPaths'] as List?) ?? const [],
        ),
        sourceDurationMs: json['sourceDurationMs'] as int,
        trimStartMs: json['trimStartMs'] as int,
        trimEndMs: json['trimEndMs'] as int,
        timelineStartMs: json['timelineStartMs'] as int,
        width: (json['width'] as int?) ?? 1080,
        height: (json['height'] as int?) ?? 1920,
        fps: ((json['fps'] as num?) ?? 30.0).toDouble(),
        hasAudio: (json['hasAudio'] as bool?) ?? true,
        isAudioOnly: (json['isAudioOnly'] as bool?) ?? false,
        label: json['label'] as String?,
        speed: ((json['speed'] as num?) ?? 1.0).toDouble().clamp(0.1, 10.0),
        speedRamp: json['speedRamp'] is Map
            ? SpeedRampCurve.fromJson(
                Map<String, dynamic>.from(json['speedRamp'] as Map),
              )
            : null,
        slowMotionMode: SlowMotionMode.values.firstWhere(
          (m) => m.name == json['slowMotionMode'],
          orElse: () => SlowMotionMode.none,
        ),
        preservePitch: (json['preservePitch'] as bool?) ?? true,
        isReversed: (json['isReversed'] as bool?) ?? false,
        isFreezeFrame: (json['isFreezeFrame'] as bool?) ?? false,
        transitionOut: json['transitionOut'] is Map
            ? TransitionSpec.fromJson(
                Map<String, dynamic>.from(json['transitionOut'] as Map),
              )
            : null,
        volume: ((json['volume'] as num?) ?? 1.0).toDouble().clamp(0.0, 2.0),
        isMuted: (json['isMuted'] as bool?) ?? false,
        fadeInMs: (json['fadeInMs'] as int?) ?? 0,
        fadeOutMs: (json['fadeOutMs'] as int?) ?? 0,
        waveformPeaks: ((json['waveformPeaks'] as List?) ?? const [])
            .map((v) => (v as num).toDouble())
            .toList(),
        volumePoints: ((json['volumePoints'] as List?) ?? const [])
            .map((p) => VolumeAutomationPoint.fromJson(
                  Map<String, dynamic>.from(p as Map),
                ))
            .toList(),
        audioRole: AudioRole.values.firstWhere(
          (r) => r.name == json['audioRole'],
          orElse: () => AudioRole.original,
        ),
        duckingEnabled: (json['duckingEnabled'] as bool?) ?? false,
        effects: ((json['effects'] as List?) ?? const [])
            .map((e) => EffectNode.fromJson(Map<String, dynamic>.from(e as Map)))
            .toList(),
        keyframes: ((json['keyframes'] as List?) ?? const [])
            .map((k) => Keyframe.fromJson(Map<String, dynamic>.from(k as Map)))
            .toList(),
      );
}

class TimelineTrack {
  const TimelineTrack({
    required this.id,
    required this.type,
    required this.index,
    this.isMuted = false,
    this.isLocked = false,
    this.clips = const [],
  });

  final String id;
  final TrackType type;
  final int index;
  final bool isMuted;
  final bool isLocked;
  final List<ClipItem> clips;

  int get endMs {
    if (clips.isEmpty) return 0;
    return clips.map((c) => c.timelineEndMs).reduce((a, b) => a > b ? a : b);
  }

  TimelineTrack copyWith({
    String? id,
    TrackType? type,
    int? index,
    bool? isMuted,
    bool? isLocked,
    List<ClipItem>? clips,
  }) {
    return TimelineTrack(
      id: id ?? this.id,
      type: type ?? this.type,
      index: index ?? this.index,
      isMuted: isMuted ?? this.isMuted,
      isLocked: isLocked ?? this.isLocked,
      clips: clips ?? this.clips,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'type': type.name,
        'index': index,
        'isMuted': isMuted,
        'isLocked': isLocked,
        'clips': clips.map((c) => c.toJson()).toList(),
      };

  factory TimelineTrack.fromJson(Map<String, dynamic> json) => TimelineTrack(
        id: json['id'] as String,
        type: TrackType.values.firstWhere(
          (t) => t.name == json['type'],
          orElse: () => TrackType.video,
        ),
        index: (json['index'] as int?) ?? 0,
        isMuted: (json['isMuted'] as bool?) ?? false,
        isLocked: (json['isLocked'] as bool?) ?? false,
        clips: ((json['clips'] as List?) ?? const [])
            .map((c) => ClipItem.fromJson(Map<String, dynamic>.from(c as Map)))
            .toList(),
      );
}

class WardProject {
  const WardProject({
    required this.id,
    required this.name,
    required this.createdAt,
    required this.updatedAt,
    this.syncVersion = 1,
    this.syncStatus = SyncStatus.local,
    this.remoteId,
    this.canvasRatio = CanvasAspectRatio.original,
    this.thumbnailPath,
    required this.tracks,
    this.textOverlays = const [],
    this.captions = const [],
    CaptionTrackSettings? captionSettings,
  }) : captionSettings = captionSettings ??
            const CaptionTrackSettings(style: CaptionPresets.defaultStyle);

  final String id;
  final String name;
  final DateTime createdAt;
  final DateTime updatedAt;
  final int syncVersion;
  final SyncStatus syncStatus;
  final String? remoteId;
  final CanvasAspectRatio canvasRatio;
  final String? thumbnailPath;
  final List<TimelineTrack> tracks;
  final List<TextOverlayItem> textOverlays;
  final List<CaptionSegment> captions;
  final CaptionTrackSettings captionSettings;

  List<FontSpec> get usedFonts {
    final fonts = <FontSpec>{...textOverlays.map((o) => o.font)};
    if (captions.isNotEmpty) {
      fonts.add(captionSettings.style.font);
    }
    return fonts.toList();
  }

  factory WardProject.empty({
    required String id,
    required String name,
    DateTime? now,
  }) {
    final ts = now ?? DateTime.now();
    return WardProject(
      id: id,
      name: name,
      createdAt: ts,
      updatedAt: ts,
      tracks: const [
        TimelineTrack(
          id: 'video_main',
          type: TrackType.video,
          index: 0,
          clips: [],
        ),
        TimelineTrack(
          id: 'audio_0',
          type: TrackType.audio,
          index: 0,
          clips: [],
        ),
        TimelineTrack(
          id: 'audio_1',
          type: TrackType.audio,
          index: 1,
          clips: [],
        ),
      ],
    );
  }

  TimelineTrack get primaryVideoTrack {
    return tracks.firstWhere(
      (t) => t.type == TrackType.video && t.index == 0,
      orElse: () => const TimelineTrack(
        id: 'video_main',
        type: TrackType.video,
        index: 0,
      ),
    );
  }

  List<TimelineTrack> get audioTracks {
    final list = tracks.where((t) => t.type == TrackType.audio).toList()
      ..sort((a, b) => a.index.compareTo(b.index));
    return list;
  }

  List<ClipItem> get primaryClips => primaryVideoTrack.clips;

  List<ClipItem> get allAudioClips =>
      audioTracks.expand((t) => t.clips).toList();

  ClipItem? findClipById(String clipId) {
    for (final track in tracks) {
      for (final clip in track.clips) {
        if (clip.id == clipId) return clip;
      }
    }
    return null;
  }

  int get totalDurationMs {
    if (tracks.isEmpty) return 0;
    return tracks.map((t) => t.endMs).reduce((a, b) => a > b ? a : b);
  }

  int get clipCount => primaryClips.length;

  double get previewAspectRatio {
    switch (canvasRatio) {
      case CanvasAspectRatio.ratio9x16:
        return 9 / 16;
      case CanvasAspectRatio.ratio16x9:
        return 16 / 9;
      case CanvasAspectRatio.ratio1x1:
        return 1.0;
      case CanvasAspectRatio.ratio4x5:
        return 4 / 5;
      case CanvasAspectRatio.ratio3x4:
        return 3 / 4;
      case CanvasAspectRatio.original:
        if (primaryClips.isNotEmpty && primaryClips.first.height > 0) {
          return primaryClips.first.width / primaryClips.first.height;
        }
        return 9 / 16;
    }
  }

  WardProject copyWith({
    String? id,
    String? name,
    DateTime? createdAt,
    DateTime? updatedAt,
    int? syncVersion,
    SyncStatus? syncStatus,
    String? remoteId,
    CanvasAspectRatio? canvasRatio,
    String? thumbnailPath,
    bool clearThumbnailPath = false,
    List<TimelineTrack>? tracks,
    List<TextOverlayItem>? textOverlays,
    List<CaptionSegment>? captions,
    CaptionTrackSettings? captionSettings,
  }) {
    return WardProject(
      id: id ?? this.id,
      name: name ?? this.name,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      syncVersion: syncVersion ?? this.syncVersion,
      syncStatus: syncStatus ?? this.syncStatus,
      remoteId: remoteId ?? this.remoteId,
      canvasRatio: canvasRatio ?? this.canvasRatio,
      thumbnailPath:
          clearThumbnailPath ? null : (thumbnailPath ?? this.thumbnailPath),
      tracks: tracks ?? this.tracks,
      textOverlays: textOverlays ?? this.textOverlays,
      captions: captions ?? this.captions,
      captionSettings: captionSettings ?? this.captionSettings,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'createdAt': createdAt.toIso8601String(),
        'updatedAt': updatedAt.toIso8601String(),
        'syncVersion': syncVersion,
        'syncStatus': syncStatus.name,
        'remoteId': remoteId,
        'canvasRatio': canvasRatio.name,
        'thumbnailPath': thumbnailPath,
        'tracks': tracks.map((t) => t.toJson()).toList(),
        'textOverlays': textOverlays.map((o) => o.toJson()).toList(),
        'captions': captions.map((c) => c.toJson()).toList(),
        'captionSettings': captionSettings.toJson(),
      };

  String toJsonString() => jsonEncode(toJson());

  factory WardProject.fromJson(Map<String, dynamic> json) => WardProject(
        id: json['id'] as String,
        name: json['name'] as String,
        createdAt: DateTime.parse(json['createdAt'] as String),
        updatedAt: DateTime.parse(json['updatedAt'] as String),
        syncVersion: (json['syncVersion'] as int?) ?? 1,
        syncStatus: SyncStatus.values.firstWhere(
          (s) => s.name == json['syncStatus'],
          orElse: () => SyncStatus.local,
        ),
        remoteId: json['remoteId'] as String?,
        canvasRatio: CanvasAspectRatio.values.firstWhere(
          (r) => r.name == json['canvasRatio'],
          orElse: () => CanvasAspectRatio.original,
        ),
        thumbnailPath: json['thumbnailPath'] as String?,
        tracks: ((json['tracks'] as List?) ?? const [])
            .map(
              (t) => TimelineTrack.fromJson(Map<String, dynamic>.from(t as Map)),
            )
            .toList(),
        textOverlays: ((json['textOverlays'] as List?) ?? const [])
            .map(
              (o) =>
                  TextOverlayItem.fromJson(Map<String, dynamic>.from(o as Map)),
            )
            .toList(),
        captions: ((json['captions'] as List?) ?? const [])
            .map(
              (c) =>
                  CaptionSegment.fromJson(Map<String, dynamic>.from(c as Map)),
            )
            .toList(),
        captionSettings: json['captionSettings'] is Map
            ? CaptionTrackSettings.fromJson(
                Map<String, dynamic>.from(json['captionSettings'] as Map),
              )
            : null,
      );

  factory WardProject.fromJsonString(String raw) =>
      WardProject.fromJson(jsonDecode(raw) as Map<String, dynamic>);
}

class ExportSettings {
  const ExportSettings({
    this.resolution = ExportResolution.p1080,
    this.fps = 30,
    this.bitratePreset = ExportBitratePreset.high,
    this.includeWatermark = false,
  });

  final ExportResolution resolution;
  final int fps;
  final ExportBitratePreset bitratePreset;
  final bool includeWatermark;

  int get videoBitrateKbps {
    final base = switch (resolution) {
      ExportResolution.p480 => 2500,
      ExportResolution.p720 => 5000,
      ExportResolution.p1080 => 8500,
      ExportResolution.uhd4k => 24000,
    };
    final fpsBoost = fps >= 60 ? 1.35 : 1.0;
    return (base * bitratePreset.multiplier * fpsBoost).round();
  }

  ExportSettings copyWith({
    ExportResolution? resolution,
    int? fps,
    ExportBitratePreset? bitratePreset,
    bool? includeWatermark,
  }) {
    return ExportSettings(
      resolution: resolution ?? this.resolution,
      fps: fps ?? this.fps,
      bitratePreset: bitratePreset ?? this.bitratePreset,
      includeWatermark: includeWatermark ?? this.includeWatermark,
    );
  }
}
