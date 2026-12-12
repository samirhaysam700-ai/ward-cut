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

class TimelineOperations {
  static const int minClipDurationMs = 200;

  static List<ClipItem> _reflowMagnetic(List<ClipItem> clips) {
    var cursor = 0;
    final result = <ClipItem>[];
    for (final clip in clips) {
      final updated = clip.copyWith(timelineStartMs: cursor);
      result.add(updated);
      cursor = updated.timelineEndMs;
    }
    return result;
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

    final thumb = reflowed.isNotEmpty
        ? (project.thumbnailPath ?? reflowed.first.thumbnailPath)
        : null;

    return project.copyWith(
      tracks: updatedTracks,
      thumbnailPath: thumb,
      clearThumbnailPath: reflowed.isEmpty,
      updatedAt: DateTime.now(),
      syncVersion: project.syncVersion + 1,
      syncStatus: SyncStatus.dirty,
    );
  }

  static WardProject addVideoClip(WardProject project, ClipItem clip) {
    final updated = [...project.primaryClips, clip];
    return _replacePrimaryClips(project, updated);
  }

  static WardProject trimClip(
    WardProject project, {
    required String clipId,
    required int newTrimStartMs,
    required int newTrimEndMs,
  }) {
    final clips = project.primaryClips.map((clip) {
      if (clip.id != clipId) return clip;
      final clampedStart = newTrimStartMs.clamp(
        0,
        clip.sourceDurationMs - minClipDurationMs,
      );
      final clampedEnd = newTrimEndMs.clamp(
        clampedStart + minClipDurationMs,
        clip.sourceDurationMs,
      );
      return clip.copyWith(
        trimStartMs: clampedStart,
        trimEndMs: clampedEnd,
      );
    }).toList();
    return _replacePrimaryClips(project, clips);
  }

  /// Splits the clip containing [playheadTimelineMs] (or [clipId] if specified)
  /// into two independent clips. Returns null if the split point is too close
  /// to either edge (< [minClipDurationMs]).
  static WardProject? splitClipAt(
    WardProject project, {
    required String clipId,
    required int playheadTimelineMs,
    required String newRightClipId,
  }) {
    final clips = [...project.primaryClips];
    final index = clips.indexWhere((c) => c.id == clipId);
    if (index == -1) return null;

    final clip = clips[index];
    final offsetInClipMs = playheadTimelineMs - clip.timelineStartMs;
    if (offsetInClipMs < minClipDurationMs ||
        (clip.effectiveDurationMs - offsetInClipMs) < minClipDurationMs) {
      return null;
    }

    final splitSourceMs =
        clip.trimStartMs + (offsetInClipMs * clip.speed).round();
    if (splitSourceMs - clip.trimStartMs < minClipDurationMs ||
        clip.trimEndMs - splitSourceMs < minClipDurationMs) {
      return null;
    }

    final leftClip = clip.copyWith(trimEndMs: splitSourceMs);
    final rightClip = clip.copyWith(
      id: newRightClipId,
      trimStartMs: splitSourceMs,
    );

    clips
      ..removeAt(index)
      ..insert(index, leftClip)
      ..insert(index + 1, rightClip);

    return _replacePrimaryClips(project, clips);
  }

  static WardProject deleteClip(WardProject project, String clipId) {
    final clips = project.primaryClips.where((c) => c.id != clipId).toList();
    return _replacePrimaryClips(project, clips);
  }

  static WardProject duplicateClip(
    WardProject project, {
    required String clipId,
    required String newClipId,
  }) {
    final clips = [...project.primaryClips];
    final index = clips.indexWhere((c) => c.id == clipId);
    if (index == -1) return project;
    final copy = clips[index].copyWith(id: newClipId);
    clips.insert(index + 1, copy);
    return _replacePrimaryClips(project, clips);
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

  static ActiveClipLookup? findClipAtPosition(
    WardProject project,
    int timelineMs,
  ) {
    final clips = project.primaryClips;
    if (clips.isEmpty) return null;
    final clamped = timelineMs.clamp(0, project.totalDurationMs);
    for (var i = 0; i < clips.length; i++) {
      final clip = clips[i];
      final isLast = i == clips.length - 1;
      if (clamped >= clip.timelineStartMs &&
          (clamped < clip.timelineEndMs ||
              (isLast && clamped <= clip.timelineEndMs))) {
        final offset = clamped - clip.timelineStartMs;
        final sourcePos = (clip.trimStartMs + (offset * clip.speed).round())
            .clamp(clip.trimStartMs, clip.trimEndMs);
        return ActiveClipLookup(
          clip: clip,
          clipIndex: i,
          sourcePositionMs: sourcePos,
        );
      }
    }
    return null;
  }
}
