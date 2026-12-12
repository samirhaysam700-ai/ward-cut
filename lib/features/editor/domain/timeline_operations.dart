import 'dart:math' as math;

import '../../captions/domain/arabic_text_processor.dart';
import '../../captions/domain/caption_models.dart';
import 'models/ward_project.dart';

class ActiveClipLookup {
  const ActiveClipLookup({
    required this.clip,
    required this.clipIndex,
    required this.sourcePositionMs,
  });

  final ClipItem clip;
  final int clipIndex;
  final int sourcePositionMs;
}

class ActiveTransitionLookup {
  const ActiveTransitionLookup({
    required this.leftClip,
    required this.rightClip,
    required this.spec,
    required this.progress,
    required this.easedProgress,
  });

  final ClipItem leftClip;
  final ClipItem rightClip;
  final TransitionSpec spec;
  final double progress;
  final double easedProgress;
}

class AudioMixMeterSample {
  const AudioMixMeterSample({
    required this.level,
    required this.isClipping,
  });

  final double level;
  final bool isClipping;
}

class TimelineOperations {
  static const int minClipDurationMs = 200;
  static const int minTransitionDurationMs = 100;
  static const int maxTransitionCapMs = 3000;
  static const double duckingGainFactor = 0.25;

  /// Enforces the rule that a transition never exceeds half of the shorter
  /// neighboring clip (and stays within 0.1s..3.0s).
  static int maxAllowedTransitionMs(ClipItem leftClip, ClipItem rightClip) {
    final shorter = math.min(
      leftClip.effectiveDurationMs,
      rightClip.effectiveDurationMs,
    );
    return math.min(maxTransitionCapMs, shorter ~/ 2);
  }

  static List<ClipItem> _reflowMagnetic(List<ClipItem> clips) {
    var cursor = 0;
    final result = <ClipItem>[];
    for (var i = 0; i < clips.length; i++) {
      var clip = clips[i].copyWith(timelineStartMs: cursor);
      final hasNext = i < clips.length - 1;

      if (!hasNext) {
        if (clip.transitionOut != null) {
          clip = clip.copyWith(clearTransitionOut: true);
        }
        result.add(clip);
        cursor = clip.timelineEndMs;
      } else {
        final nextClip = clips[i + 1];
        var transition = clip.transitionOut;
        var overlapMs = 0;

        if (transition != null && transition.isActive) {
          final maxDur = maxAllowedTransitionMs(clip, nextClip);
          if (maxDur < minTransitionDurationMs) {
            clip = clip.copyWith(clearTransitionOut: true);
          } else {
            final clamped = transition.durationMs.clamp(
              minTransitionDurationMs,
              maxDur,
            );
            if (clamped != transition.durationMs) {
              transition = transition.copyWith(durationMs: clamped);
              clip = clip.copyWith(transitionOut: transition);
            }
            overlapMs = clamped;
          }
        }

        result.add(clip);
        cursor = (clip.timelineEndMs - overlapMs).clamp(0, 36000000);
      }
    }
    return result;
  }

  static WardProject _bumpProject(
    WardProject project,
    List<TimelineTrack> updatedTracks,
  ) {
    final primary = updatedTracks.firstWhere(
      (t) => t.type == TrackType.video && t.index == 0,
      orElse: () => project.primaryVideoTrack,
    );
    final thumb = primary.clips.isNotEmpty
        ? (project.thumbnailPath ?? primary.clips.first.thumbnailPath)
        : null;

    return project.copyWith(
      tracks: updatedTracks,
      thumbnailPath: thumb,
      clearThumbnailPath: primary.clips.isEmpty,
      updatedAt: DateTime.now(),
      syncVersion: project.syncVersion + 1,
      syncStatus: SyncStatus.dirty,
    );
  }

  static WardProject _replacePrimaryClips(
    WardProject project,
    List<ClipItem> newClips,
  ) {
    final reflowed = _reflowMagnetic(newClips);
    final updatedTracks = project.tracks.map((track) {
      if (track.type == TrackType.video && track.index == 0) {
        return track.copyWith(clips: reflowed);
      }
      return track;
    }).toList();
    return _bumpProject(project, updatedTracks);
  }

  static WardProject _mapClipById(
    WardProject project,
    String clipId,
    ClipItem Function(ClipItem clip) transform,
  ) {
    final updatedTracks = project.tracks.map((track) {
      var changed = false;
      final nextClips = track.clips.map((clip) {
        if (clip.id != clipId) return clip;
        changed = true;
        return transform(clip);
      }).toList();
      if (!changed) return track;
      if (track.type == TrackType.video && track.index == 0) {
        return track.copyWith(clips: _reflowMagnetic(nextClips));
      }
      return track.copyWith(clips: nextClips);
    }).toList();
    return _bumpProject(project, updatedTracks);
  }

  static List<TimelineTrack> _ensureAudioTrack(
    List<TimelineTrack> tracks,
    int trackIndex,
  ) {
    final exists = tracks.any(
      (t) => t.type == TrackType.audio && t.index == trackIndex,
    );
    if (exists) return tracks;
    return [
      ...tracks,
      TimelineTrack(
        id: 'audio_$trackIndex',
        type: TrackType.audio,
        index: trackIndex,
      ),
    ];
  }

  static WardProject addVideoClip(WardProject project, ClipItem clip) {
    final updated = [...project.primaryClips, clip];
    return _replacePrimaryClips(project, updated);
  }

  static WardProject addAudioClip(
    WardProject project, {
    required ClipItem audioClip,
    int trackIndex = 0,
  }) {
    final ensured = _ensureAudioTrack(project.tracks, trackIndex);
    final updatedTracks = ensured.map((track) {
      if (track.type == TrackType.audio && track.index == trackIndex) {
        final next = [...track.clips, audioClip]
          ..sort((a, b) => a.timelineStartMs.compareTo(b.timelineStartMs));
        return track.copyWith(clips: next);
      }
      return track;
    }).toList();
    return _bumpProject(project, updatedTracks);
  }

  static WardProject moveAudioClip(
    WardProject project, {
    required String clipId,
    required int newTimelineStartMs,
  }) {
    final safeStart = newTimelineStartMs < 0 ? 0 : newTimelineStartMs;
    return _mapClipById(
      project,
      clipId,
      (clip) => clip.copyWith(timelineStartMs: safeStart),
    );
  }

  static WardProject trimClip(
    WardProject project, {
    required String clipId,
    required int newTrimStartMs,
    required int newTrimEndMs,
  }) {
    return _mapClipById(project, clipId, (clip) {
      if (clip.isFreezeFrame) {
        final clampedDur = (newTrimEndMs - newTrimStartMs).clamp(
          minClipDurationMs,
          30000,
        );
        return clip.copyWith(
          sourceDurationMs: clampedDur,
          trimStartMs: 0,
          trimEndMs: clampedDur,
        );
      }
      final clampedStart = newTrimStartMs.clamp(
        0,
        clip.sourceDurationMs - minClipDurationMs,
      );
      final clampedEnd = newTrimEndMs.clamp(
        clampedStart + minClipDurationMs,
        clip.sourceDurationMs,
      );
      final nextClip = clip.copyWith(
        trimStartMs: clampedStart,
        trimEndMs: clampedEnd,
      );
      final nextDur = nextClip.effectiveDurationMs;
      return nextClip.copyWith(
        fadeInMs: clip.fadeInMs.clamp(0, nextDur),
        fadeOutMs: clip.fadeOutMs.clamp(0, nextDur),
      );
    });
  }

  static WardProject? splitClipAt(
    WardProject project, {
    required String clipId,
    required int playheadTimelineMs,
    required String newRightClipId,
  }) {
    for (final track in project.tracks) {
      final index = track.clips.indexWhere((c) => c.id == clipId);
      if (index == -1) continue;

      final clips = [...track.clips];
      final clip = clips[index];
      final offsetInClipMs = playheadTimelineMs - clip.timelineStartMs;
      if (offsetInClipMs < minClipDurationMs ||
          (clip.effectiveDurationMs - offsetInClipMs) < minClipDurationMs) {
        return null;
      }

      late final ClipItem leftClip;
      late final ClipItem rightClip;

      if (clip.isFreezeFrame) {
        final rightDur = clip.effectiveDurationMs - offsetInClipMs;
        leftClip = clip.copyWith(
          sourceDurationMs: offsetInClipMs,
          trimStartMs: 0,
          trimEndMs: offsetInClipMs,
          clearTransitionOut: true,
        );
        rightClip = clip.copyWith(
          id: newRightClipId,
          sourceDurationMs: rightDur,
          trimStartMs: 0,
          trimEndMs: rightDur,
          timelineStartMs: playheadTimelineMs,
        );
      } else {
        final splitSourceMs = clip.mapOutputOffsetToSourceMs(offsetInClipMs);
        if (splitSourceMs - clip.trimStartMs < minClipDurationMs ||
            clip.trimEndMs - splitSourceMs < minClipDurationMs) {
          return null;
        }
        leftClip = clip.copyWith(
          trimEndMs: splitSourceMs,
          fadeOutMs: 0,
          clearSpeedRamp: true,
          clearTransitionOut: true,
        );
        rightClip = clip.copyWith(
          id: newRightClipId,
          trimStartMs: splitSourceMs,
          timelineStartMs: playheadTimelineMs,
          fadeInMs: 0,
          clearSpeedRamp: true,
        );
      }

      clips
        ..removeAt(index)
        ..insert(index, leftClip)
        ..insert(index + 1, rightClip);

      final updatedTracks = project.tracks.map((t) {
        if (t.id != track.id) return t;
        if (t.type == TrackType.video && t.index == 0) {
          return t.copyWith(clips: _reflowMagnetic(clips));
        }
        return t.copyWith(clips: clips);
      }).toList();
      return _bumpProject(project, updatedTracks);
    }
    return null;
  }

  static WardProject deleteClip(WardProject project, String clipId) {
    final updatedTracks = project.tracks.map((track) {
      if (!track.clips.any((c) => c.id == clipId)) return track;
      final remaining = track.clips.where((c) => c.id != clipId).toList();
      if (track.type == TrackType.video && track.index == 0) {
        return track.copyWith(clips: _reflowMagnetic(remaining));
      }
      return track.copyWith(clips: remaining);
    }).toList();
    return _bumpProject(project, updatedTracks);
  }

  static WardProject duplicateClip(
    WardProject project, {
    required String clipId,
    required String newClipId,
  }) {
    for (final track in project.tracks) {
      final index = track.clips.indexWhere((c) => c.id == clipId);
      if (index == -1) continue;
      final clips = [...track.clips];
      final orig = clips[index];
      final copy = orig.copyWith(
        id: newClipId,
        timelineStartMs: orig.timelineEndMs,
        clearTransitionOut: true,
      );
      clips.insert(index + 1, copy);
      final updatedTracks = project.tracks.map((t) {
        if (t.id != track.id) return t;
        if (t.type == TrackType.video && t.index == 0) {
          return t.copyWith(clips: _reflowMagnetic(clips));
        }
        return t.copyWith(clips: clips);
      }).toList();
      return _bumpProject(project, updatedTracks);
    }
    return project;
  }

  static WardProject reorderClips(
    WardProject project, {
    required int oldIndex,
    required int newIndex,
  }) {
    final clips = [...project.primaryClips];
    if (oldIndex < 0 || oldIndex >= clips.length) return project;
    var targetIndex = newIndex;
    if (targetIndex > oldIndex) targetIndex -= 1;
    targetIndex = targetIndex.clamp(0, clips.length - 1);
    final item = clips.removeAt(oldIndex);
    clips.insert(targetIndex, item);
    return _replacePrimaryClips(project, clips);
  }

  static WardProject setClipSpeed(
    WardProject project, {
    required String clipId,
    required double speed,
    bool? preservePitch,
  }) {
    final clamped = speed.clamp(0.1, 10.0);
    return _mapClipById(project, clipId, (clip) {
      if (clip.isFreezeFrame) return clip;
      final updated = clip.copyWith(
        speed: clamped,
        clearSpeedRamp: true,
        preservePitch: preservePitch ?? clip.preservePitch,
      );
      final maxFade = updated.effectiveDurationMs ~/ 2;
      return updated.copyWith(
        fadeInMs: updated.fadeInMs.clamp(0, maxFade),
        fadeOutMs: updated.fadeOutMs.clamp(0, maxFade),
      );
    });
  }

  static WardProject setClipSpeedRamp(
    WardProject project, {
    required String clipId,
    required SpeedRampCurve? curve,
  }) {
    return _mapClipById(project, clipId, (clip) {
      if (clip.isFreezeFrame) return clip;
      final updated = curve == null
          ? clip.copyWith(clearSpeedRamp: true)
          : clip.copyWith(speedRamp: curve);
      final maxFade = updated.effectiveDurationMs ~/ 2;
      return updated.copyWith(
        fadeInMs: updated.fadeInMs.clamp(0, maxFade),
        fadeOutMs: updated.fadeOutMs.clamp(0, maxFade),
      );
    });
  }

  static WardProject setClipSlowMotionMode(
    WardProject project, {
    required String clipId,
    required SlowMotionMode mode,
  }) {
    return _mapClipById(
      project,
      clipId,
      (clip) => clip.copyWith(slowMotionMode: mode),
    );
  }

  /// Sets a transition between [leftClipId] and its immediately following clip,
  /// automatically clamping duration to <= half of the shorter clip.
  static WardProject setTransitionAfterClip(
    WardProject project, {
    required String leftClipId,
    required TransitionSpec transition,
  }) {
    final clips = [...project.primaryClips];
    final index = clips.indexWhere((c) => c.id == leftClipId);
    if (index == -1 || index >= clips.length - 1) return project;

    if (transition.type == TransitionType.none) {
      clips[index] = clips[index].copyWith(clearTransitionOut: true);
    } else {
      final maxDur = maxAllowedTransitionMs(clips[index], clips[index + 1]);
      if (maxDur < minTransitionDurationMs) {
        clips[index] = clips[index].copyWith(clearTransitionOut: true);
      } else {
        final clamped = transition.copyWith(
          durationMs: transition.durationMs.clamp(
            minTransitionDurationMs,
            maxDur,
          ),
        );
        clips[index] = clips[index].copyWith(transitionOut: clamped);
      }
    }
    return _replacePrimaryClips(project, clips);
  }

  /// Applies [transition] to every junction between adjacent video clips,
  /// clamping each junction individually so no clip is over-consumed.
  static WardProject applyTransitionToAll(
    WardProject project,
    TransitionSpec transition,
  ) {
    final clips = [...project.primaryClips];
    if (clips.length < 2) return project;

    for (var i = 0; i < clips.length - 1; i++) {
      if (transition.type == TransitionType.none) {
        clips[i] = clips[i].copyWith(clearTransitionOut: true);
      } else {
        final maxDur = maxAllowedTransitionMs(clips[i], clips[i + 1]);
        if (maxDur >= minTransitionDurationMs) {
          clips[i] = clips[i].copyWith(
            transitionOut: transition.copyWith(
              durationMs: transition.durationMs.clamp(
                minTransitionDurationMs,
                maxDur,
              ),
            ),
          );
        } else {
          clips[i] = clips[i].copyWith(clearTransitionOut: true);
        }
      }
    }
    return _replacePrimaryClips(project, clips);
  }

  static WardProject setClipReversed(
    WardProject project, {
    required String clipId,
    required bool isReversed,
    String? reversedPreviewPath,
  }) {
    return _mapClipById(
      project,
      clipId,
      (clip) => clip.copyWith(
        isReversed: isReversed,
        reversedPreviewPath: reversedPreviewPath,
        clearReversedPreviewPath: !isReversed && reversedPreviewPath == null,
      ),
    );
  }

  static WardProject insertFreezeFrame(
    WardProject project, {
    required String targetClipId,
    required int playheadTimelineMs,
    required String freezeImagePath,
    required int durationMs,
    required String newFreezeClipId,
    required String newRightClipId,
  }) {
    final clips = [...project.primaryClips];
    final index = clips.indexWhere((c) => c.id == targetClipId);
    if (index == -1) return project;

    final clip = clips[index];
    final safeDur = durationMs.clamp(300, 15000);
    final freezeClip = ClipItem(
      id: newFreezeClipId,
      sourcePath: freezeImagePath,
      thumbnailPath: freezeImagePath,
      filmstripPaths: [freezeImagePath],
      sourceDurationMs: safeDur,
      trimStartMs: 0,
      trimEndMs: safeDur,
      timelineStartMs: playheadTimelineMs,
      width: clip.width,
      height: clip.height,
      fps: clip.fps,
      hasAudio: false,
      isFreezeFrame: true,
    );

    final offsetInClip = playheadTimelineMs - clip.timelineStartMs;
    final canSplit = !clip.isFreezeFrame &&
        offsetInClip >= minClipDurationMs &&
        (clip.effectiveDurationMs - offsetInClip) >= minClipDurationMs;

    if (canSplit) {
      final splitSourceMs = clip.mapOutputOffsetToSourceMs(offsetInClip);
      final left = clip.copyWith(
        trimEndMs: splitSourceMs,
        clearSpeedRamp: true,
        clearTransitionOut: true,
      );
      final right = clip.copyWith(
        id: newRightClipId,
        trimStartMs: splitSourceMs,
        clearSpeedRamp: true,
      );
      clips
        ..removeAt(index)
        ..insert(index, left)
        ..insert(index + 1, freezeClip)
        ..insert(index + 2, right);
    } else {
      clips.insert(index + 1, freezeClip);
    }

    return _replacePrimaryClips(project, clips);
  }

  static WardProject setClipVolume(
    WardProject project, {
    required String clipId,
    required double volume,
  }) {
    final clamped = volume.clamp(0.0, 2.0);
    return _mapClipById(
      project,
      clipId,
      (clip) => clip.copyWith(
        volume: clamped,
        isMuted: clamped == 0.0 ? true : clip.isMuted,
      ),
    );
  }

  static WardProject setClipMuted(
    WardProject project, {
    required String clipId,
    required bool isMuted,
  }) {
    return _mapClipById(
      project,
      clipId,
      (clip) => clip.copyWith(isMuted: isMuted),
    );
  }

  static WardProject setClipFade(
    WardProject project, {
    required String clipId,
    int? fadeInMs,
    int? fadeOutMs,
  }) {
    return _mapClipById(project, clipId, (clip) {
      final maxHalf = (clip.effectiveDurationMs ~/ 2).clamp(0, 5000);
      final nextIn = (fadeInMs ?? clip.fadeInMs).clamp(0, maxHalf);
      final nextOut = (fadeOutMs ?? clip.fadeOutMs).clamp(0, maxHalf);
      return clip.copyWith(fadeInMs: nextIn, fadeOutMs: nextOut);
    });
  }

  static WardProject upsertVolumePoint(
    WardProject project, {
    required String clipId,
    required VolumeAutomationPoint point,
  }) {
    return _mapClipById(project, clipId, (clip) {
      final clampedTime = point.timeMs.clamp(0, clip.effectiveDurationMs);
      final clampedVol = point.volume.clamp(0.0, 2.0);
      final points = clip.volumePoints
          .where((p) => (p.timeMs - clampedTime).abs() > 80)
          .toList()
        ..add(VolumeAutomationPoint(timeMs: clampedTime, volume: clampedVol))
        ..sort((a, b) => a.timeMs.compareTo(b.timeMs));
      return clip.copyWith(volumePoints: points);
    });
  }

  static WardProject removeVolumePoint(
    WardProject project, {
    required String clipId,
    required int timeMs,
  }) {
    return _mapClipById(project, clipId, (clip) {
      final points =
          clip.volumePoints.where((p) => p.timeMs != timeMs).toList();
      return clip.copyWith(volumePoints: points);
    });
  }

  static WardProject clearVolumePoints(
    WardProject project, {
    required String clipId,
  }) {
    return _mapClipById(
      project,
      clipId,
      (clip) => clip.copyWith(volumePoints: const []),
    );
  }

  static WardProject setClipDucking(
    WardProject project, {
    required String clipId,
    required bool enabled,
  }) {
    return _mapClipById(
      project,
      clipId,
      (clip) => clip.copyWith(
        duckingEnabled: enabled,
        audioRole: enabled ? AudioRole.music : clip.audioRole,
      ),
    );
  }

  static WardProject detachAudioFromClip(
    WardProject project, {
    required String videoClipId,
    required String detachedAudioPath,
    required String newAudioClipId,
    required String label,
    List<double> waveformPeaks = const [],
  }) {
    final videoClip = project.findClipById(videoClipId);
    if (videoClip == null || videoClip.isAudioOnly || !videoClip.hasAudio) {
      return project;
    }

    final mutedProject = _mapClipById(
      project,
      videoClipId,
      (clip) => clip.copyWith(isMuted: true),
    );

    final audioClip = ClipItem(
      id: newAudioClipId,
      sourcePath: detachedAudioPath,
      sourceDurationMs: videoClip.sourceDurationMs,
      trimStartMs: videoClip.trimStartMs,
      trimEndMs: videoClip.trimEndMs,
      timelineStartMs: videoClip.timelineStartMs,
      hasAudio: true,
      isAudioOnly: true,
      label: label,
      speed: videoClip.speed,
      speedRamp: videoClip.speedRamp,
      preservePitch: videoClip.preservePitch,
      isReversed: videoClip.isReversed,
      volume: videoClip.volume,
      fadeInMs: videoClip.fadeInMs,
      fadeOutMs: videoClip.fadeOutMs,
      waveformPeaks: waveformPeaks.isNotEmpty
          ? waveformPeaks
          : videoClip.waveformPeaks,
      volumePoints: videoClip.volumePoints,
      audioRole: AudioRole.music,
    );

    return addAudioClip(mutedProject, audioClip: audioClip, trackIndex: 0);
  }

  static WardProject updateCanvasRatio(
    WardProject project,
    CanvasAspectRatio ratio,
  ) {
    return project.copyWith(
      canvasRatio: ratio,
      updatedAt: DateTime.now(),
      syncVersion: project.syncVersion + 1,
      syncStatus: SyncStatus.dirty,
    );
  }

  static WardProject addTextOverlay(
    WardProject project,
    TextOverlayItem overlay,
  ) {
    final next = [...project.textOverlays, overlay]
      ..sort((a, b) => a.startMs.compareTo(b.startMs));
    return project.copyWith(
      textOverlays: next,
      updatedAt: DateTime.now(),
      syncVersion: project.syncVersion + 1,
      syncStatus: SyncStatus.dirty,
    );
  }

  static WardProject updateTextOverlay(
    WardProject project,
    TextOverlayItem updatedOverlay,
  ) {
    final next = project.textOverlays
        .map((o) => o.id == updatedOverlay.id ? updatedOverlay : o)
        .toList()
      ..sort((a, b) => a.startMs.compareTo(b.startMs));
    return project.copyWith(
      textOverlays: next,
      updatedAt: DateTime.now(),
      syncVersion: project.syncVersion + 1,
      syncStatus: SyncStatus.dirty,
    );
  }

  static WardProject deleteTextOverlay(WardProject project, String overlayId) {
    final next =
        project.textOverlays.where((o) => o.id != overlayId).toList();
    return project.copyWith(
      textOverlays: next,
      updatedAt: DateTime.now(),
      syncVersion: project.syncVersion + 1,
      syncStatus: SyncStatus.dirty,
    );
  }

  static List<TextOverlayItem> activeTextOverlaysAt(
    WardProject project,
    int timelineMs,
  ) {
    return project.textOverlays
        .where((o) => timelineMs >= o.startMs && timelineMs <= o.endMs)
        .toList();
  }

  static WardProject setCaptions(
    WardProject project,
    List<CaptionSegment> captions,
  ) {
    final sorted = [...captions]..sort((a, b) => a.startMs.compareTo(b.startMs));
    return project.copyWith(
      captions: sorted,
      updatedAt: DateTime.now(),
      syncVersion: project.syncVersion + 1,
      syncStatus: SyncStatus.dirty,
    );
  }

  static WardProject updateCaptionSettings(
    WardProject project,
    CaptionTrackSettings settings,
  ) {
    return project.copyWith(
      captionSettings: settings,
      updatedAt: DateTime.now(),
      syncVersion: project.syncVersion + 1,
      syncStatus: SyncStatus.dirty,
    );
  }

  static WardProject updateCaptionWord(
    WardProject project, {
    required String segmentId,
    required String wordId,
    required String newText,
  }) {
    final next = project.captions.map((seg) {
      if (seg.id != segmentId) return seg;
      final words = seg.words.map((w) {
        if (w.id != wordId) return w;
        return w.copyWith(
          text: newText,
          isEmphasized: ArabicTextProcessor.isImportantWord(newText),
          emoji: ArabicTextProcessor.detectEmojiForWord(newText),
        );
      }).toList();
      return seg.copyWith(words: words);
    }).toList();
    return setCaptions(project, next);
  }

  static WardProject moveCaptionSegment(
    WardProject project, {
    required String segmentId,
    required int newStartMs,
  }) {
    final safeStart = newStartMs < 0 ? 0 : newStartMs;
    final next = project.captions.map((seg) {
      if (seg.id != segmentId) return seg;
      final delta = safeStart - seg.startMs;
      final shiftedWords = seg.words
          .map(
            (w) => w.copyWith(
              startMs: (w.startMs + delta).clamp(0, 36000000),
              endMs: (w.endMs + delta).clamp(50, 36000000),
            ),
          )
          .toList();
      return seg.copyWith(
        startMs: safeStart,
        endMs: (seg.endMs + delta).clamp(safeStart + 150, 36000000),
        words: shiftedWords,
      );
    }).toList();
    return setCaptions(project, next);
  }

  static WardProject deleteCaptionSegment(
    WardProject project,
    String segmentId,
  ) {
    final next = project.captions.where((s) => s.id != segmentId).toList();
    return setCaptions(project, next);
  }

  static CaptionSegment? activeCaptionAt(
    WardProject project,
    int timelineMs,
  ) {
    for (final seg in project.captions) {
      if (timelineMs >= seg.startMs && timelineMs <= seg.endMs) {
        return seg;
      }
    }
    return null;
  }

  static ActiveClipLookup? findClipAtPosition(
    WardProject project,
    int timelineMs,
  ) {
    final clips = project.primaryClips;
    if (clips.isEmpty) return null;
    final clamped = timelineMs.clamp(0, project.totalDurationMs);

    // During transition overlap, prefer incoming clip once past midpoint.
    for (var i = 0; i < clips.length; i++) {
      final clip = clips[i];
      final isLast = i == clips.length - 1;
      final nextClip = !isLast ? clips[i + 1] : null;
      final transition = clip.transitionOut;

      var effectiveEnd = clip.timelineEndMs;
      if (nextClip != null && transition != null && transition.isActive) {
        effectiveEnd = nextClip.timelineStartMs + (transition.durationMs ~/ 2);
      }

      if (clamped >= clip.timelineStartMs &&
          (clamped < effectiveEnd || (isLast && clamped <= clip.timelineEndMs))) {
        final offset = clamped - clip.timelineStartMs;
        final sourcePos = clip.mapOutputOffsetToSourceMs(offset);
        return ActiveClipLookup(
          clip: clip,
          clipIndex: i,
          sourcePositionMs: sourcePos,
        );
      }
    }

    final last = clips.last;
    return ActiveClipLookup(
      clip: last,
      clipIndex: clips.length - 1,
      sourcePositionMs: last.mapOutputOffsetToSourceMs(
        (clamped - last.timelineStartMs).clamp(0, last.effectiveDurationMs),
      ),
    );
  }

  /// Detects if [timelineMs] falls inside an active transition overlap zone.
  static ActiveTransitionLookup? findActiveTransitionAt(
    WardProject project,
    int timelineMs,
  ) {
    final clips = project.primaryClips;
    for (var i = 0; i < clips.length - 1; i++) {
      final left = clips[i];
      final right = clips[i + 1];
      final spec = left.transitionOut;
      if (spec == null || !spec.isActive) continue;

      final startMs = right.timelineStartMs;
      final endMs = startMs + spec.durationMs;
      if (timelineMs >= startMs && timelineMs <= endMs) {
        final rawT = ((timelineMs - startMs) / spec.durationMs).clamp(0.0, 1.0);
        return ActiveTransitionLookup(
          leftClip: left,
          rightClip: right,
          spec: spec,
          progress: rawT,
          easedProgress: spec.applyEasing(rawT),
        );
      }
    }
    return null;
  }

  static List<(int startMs, int endMs)> voiceDuckingIntervals(
    WardProject project,
  ) {
    final intervals = <(int, int)>[];
    for (final clip in project.allAudioClips) {
      if (!clip.isMuted && clip.audioRole == AudioRole.voiceover) {
        intervals.add((clip.timelineStartMs, clip.timelineEndMs));
      }
    }
    return intervals;
  }

  static bool isDuckedAt(
    WardProject project,
    ClipItem clip,
    int timelineMs,
  ) {
    if (!clip.duckingEnabled) return false;
    for (final (start, end) in voiceDuckingIntervals(project)) {
      if (timelineMs >= start && timelineMs <= end) return true;
    }
    return false;
  }

  static AudioMixMeterSample computeMixMeterAt(
    WardProject project,
    int timelineMs,
  ) {
    var totalSignal = 0.0;

    final activeVideo = findClipAtPosition(project, timelineMs);
    if (activeVideo != null) {
      final clip = activeVideo.clip;
      final localMs = timelineMs - clip.timelineStartMs;
      var gain = clip.effectiveVolumeAtMs(localMs);
      if (isDuckedAt(project, clip, timelineMs)) {
        gain *= duckingGainFactor;
      }
      totalSignal += clip.waveformAmplitudeAtMs(localMs) * gain;
    }

    for (final clip in project.allAudioClips) {
      if (timelineMs >= clip.timelineStartMs && timelineMs < clip.timelineEndMs) {
        final localMs = timelineMs - clip.timelineStartMs;
        var gain = clip.effectiveVolumeAtMs(localMs);
        if (isDuckedAt(project, clip, timelineMs)) {
          gain *= duckingGainFactor;
        }
        totalSignal += clip.waveformAmplitudeAtMs(localMs) * gain;
      }
    }

    return AudioMixMeterSample(
      level: totalSignal.clamp(0.0, 1.0),
      isClipping: totalSignal > 0.96,
    );
  }
}
