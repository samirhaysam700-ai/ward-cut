import 'dart:convert';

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

class VolumeAutomationPoint {
  const VolumeAutomationPoint({
    required this.timeMs,
    required this.volume,
  });

  /// Offset from the start of the clip in milliseconds.
  final int timeMs;

  /// Volume multiplier from 0.0 (0%) to 2.0 (200%).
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
    this.preservePitch = true,
    this.isReversed = false,
    this.isFreezeFrame = false,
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

  /// Playback speed from 0.1x to 10.0x.
  final double speed;
  final bool preservePitch;
  final bool isReversed;
  final bool isFreezeFrame;

  /// Audio gain from 0.0 (0%) to 2.0 (200%).
  final double volume;
  final bool isMuted;
  final int fadeInMs;
  final int fadeOutMs;

  /// Normalized audio amplitude peaks (0.0..1.0) across the source clip.
  final List<double> waveformPeaks;

  /// Keyframed volume automation points relative to the clip start.
  final List<VolumeAutomationPoint> volumePoints;
  final AudioRole audioRole;
  final bool duckingEnabled;

  final List<EffectNode> effects;
  final List<Keyframe> keyframes;

  int get trimmedSourceMs => (trimEndMs - trimStartMs).clamp(0, sourceDurationMs);

  int get effectiveDurationMs {
    if (isFreezeFrame) {
      return trimmedSourceMs.clamp(200, 60000);
    }
    final safeSpeed = speed.clamp(0.1, 10.0);
    return (trimmedSourceMs / safeSpeed).round().clamp(100, 36000000);
  }

  int get timelineEndMs => timelineStartMs + effectiveDurationMs;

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

  /// Evaluates effective audio gain (0.0..2.0) at [localClipMs] accounting for
  /// mute, base volume, volume automation points, and fade-in / fade-out.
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

  /// Samples the normalized waveform amplitude (0.0..1.0) at [localClipMs].
  double waveformAmplitudeAtMs(int localClipMs) {
    if (waveformPeaks.isEmpty || sourceDurationMs <= 0) return 0.35;
    final sourcePos = isReversed
        ? (trimEndMs - (localClipMs * speed).round())
        : (trimStartMs + (localClipMs * speed).round());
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
    bool? preservePitch,
    bool? isReversed,
    bool? isFreezeFrame,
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
      preservePitch: preservePitch ?? this.preservePitch,
      isReversed: isReversed ?? this.isReversed,
      isFreezeFrame: isFreezeFrame ?? this.isFreezeFrame,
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
        'preservePitch': preservePitch,
        'isReversed': isReversed,
        'isFreezeFrame': isFreezeFrame,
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
        preservePitch: (json['preservePitch'] as bool?) ?? true,
        isReversed: (json['isReversed'] as bool?) ?? false,
        isFreezeFrame: (json['isFreezeFrame'] as bool?) ?? false,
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
  });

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
