import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../../../core/providers/app_providers.dart';
import '../../../core/undo/undo_redo_stack.dart';
import '../../audio/data/audio_tools_service.dart';
import '../../captions/domain/caption_models.dart';
import '../../media_import/data/media_probe_service.dart';
import '../domain/models/ward_project.dart';
import '../domain/timeline_operations.dart';

enum EditorTool {
  none,
  trim,
  speed,
  audio,
  canvas,
}

class EditorState {
  const EditorState({
    required this.project,
    this.selectedClipId,
    this.playheadMs = 0,
    this.isPlaying = false,
    this.pixelsPerSecond = 64.0,
    this.activeTool = EditorTool.none,
    this.canUndo = false,
    this.canRedo = false,
    this.isImporting = false,
    this.importStage,
    this.isProcessing = false,
    this.isRecordingVoiceover = false,
    this.recordingStartMs,
    this.lastSavedAt,
  });

  final WardProject project;
  final String? selectedClipId;
  final int playheadMs;
  final bool isPlaying;
  final double pixelsPerSecond;
  final EditorTool activeTool;
  final bool canUndo;
  final bool canRedo;
  final bool isImporting;
  final ImportStage? importStage;
  final bool isProcessing;
  final bool isRecordingVoiceover;
  final int? recordingStartMs;
  final DateTime? lastSavedAt;

  ClipItem? get selectedClip {
    if (selectedClipId == null) return null;
    return project.findClipById(selectedClipId!);
  }

  bool get isBusy => isImporting || isProcessing;

  EditorState copyWith({
    WardProject? project,
    String? selectedClipId,
    bool clearSelectedClip = false,
    int? playheadMs,
    bool? isPlaying,
    double? pixelsPerSecond,
    EditorTool? activeTool,
    bool? canUndo,
    bool? canRedo,
    bool? isImporting,
    ImportStage? importStage,
    bool clearImportStage = false,
    bool? isProcessing,
    bool? isRecordingVoiceover,
    int? recordingStartMs,
    bool clearRecordingStart = false,
    DateTime? lastSavedAt,
  }) {
    return EditorState(
      project: project ?? this.project,
      selectedClipId:
          clearSelectedClip ? null : (selectedClipId ?? this.selectedClipId),
      playheadMs: playheadMs ?? this.playheadMs,
      isPlaying: isPlaying ?? this.isPlaying,
      pixelsPerSecond: pixelsPerSecond ?? this.pixelsPerSecond,
      activeTool: activeTool ?? this.activeTool,
      canUndo: canUndo ?? this.canUndo,
      canRedo: canRedo ?? this.canRedo,
      isImporting: isImporting ?? this.isImporting,
      importStage:
          clearImportStage ? null : (importStage ?? this.importStage),
      isProcessing: isProcessing ?? this.isProcessing,
      isRecordingVoiceover: isRecordingVoiceover ?? this.isRecordingVoiceover,
      recordingStartMs: clearRecordingStart
          ? null
          : (recordingStartMs ?? this.recordingStartMs),
      lastSavedAt: lastSavedAt ?? this.lastSavedAt,
    );
  }
}

class EditorController extends Notifier<EditorState?> {
  static const _uuid = Uuid();
  UndoRedoStack<WardProject>? _history;

  @override
  EditorState? build() => null;

  Future<void> loadProject(String projectId) async {
    final repo = ref.read(projectRepositoryProvider);
    final project = await repo.getProjectById(projectId);
    if (!ref.mounted || project == null) return;

    _history = UndoRedoStack<WardProject>(project, maxHistory: 50);
    // Lazily pre-register fonts already used by text/caption overlays in this project
    if (project.usedFonts.isNotEmpty) {
      final fontRepo = ref.read(fontRepositoryProvider);
      for (final spec in project.usedFonts) {
        fontRepo.ensureFontLoaded(spec: spec, projectId: project.id);
      }
    }
    state = EditorState(
      project: project,
      selectedClipId:
          project.primaryClips.isNotEmpty ? project.primaryClips.first.id : null,
      playheadMs: 0,
      isPlaying: false,
      canUndo: false,
      canRedo: false,
      lastSavedAt: project.updatedAt,
    );
  }

  Future<void> _commitProjectEdit(
    WardProject updated, {
    String? selectClipId,
    bool clearSelection = false,
  }) async {
    final current = state;
    if (current == null) return;

    _history ??= UndoRedoStack<WardProject>(current.project, maxHistory: 50);
    _history!.push(updated);

    final clampedPlayhead = updated.totalDurationMs == 0
        ? 0
        : current.playheadMs.clamp(0, updated.totalDurationMs);

    String? nextSelected =
        clearSelection ? null : (selectClipId ?? current.selectedClipId);
    if (nextSelected != null && updated.findClipById(nextSelected) == null) {
      nextSelected =
          updated.primaryClips.isNotEmpty ? updated.primaryClips.first.id : null;
    }

    state = current.copyWith(
      project: updated,
      selectedClipId: nextSelected,
      clearSelectedClip: nextSelected == null,
      playheadMs: clampedPlayhead,
      canUndo: _history!.canUndo,
      canRedo: _history!.canRedo,
      lastSavedAt: DateTime.now(),
    );

    // Crash-safe instant autosave
    await ref.read(projectRepositoryProvider).saveProject(updated);
  }

  Future<void> importVideoFile(String filePath) async {
    final current = state;
    if (current == null) return;

    state = current.copyWith(
      isImporting: true,
      importStage: ImportStage.copying,
      isPlaying: false,
    );

    try {
      final probeService = ref.read(mediaProbeServiceProvider);
      final clip = await probeService.importVideoClip(
        projectId: current.project.id,
        originalFilePath: filePath,
        onStage: (stage) {
          if (!ref.mounted || state == null) return;
          state = state!.copyWith(importStage: stage);
        },
      );

      if (!ref.mounted || state == null) return;
      final updated = TimelineOperations.addVideoClip(state!.project, clip);
      state = state!.copyWith(isImporting: false, clearImportStage: true);
      await _commitProjectEdit(updated, selectClipId: clip.id);
    } catch (e) {
      if (ref.mounted && state != null) {
        state = state!.copyWith(isImporting: false, clearImportStage: true);
      }
      rethrow;
    }
  }

  Future<void> trimClip({
    required String clipId,
    required int newTrimStartMs,
    required int newTrimEndMs,
  }) async {
    final current = state;
    if (current == null) return;
    final updated = TimelineOperations.trimClip(
      current.project,
      clipId: clipId,
      newTrimStartMs: newTrimStartMs,
      newTrimEndMs: newTrimEndMs,
    );
    await _commitProjectEdit(updated, selectClipId: clipId);
  }

  Future<bool> splitAtPlayhead() async {
    final current = state;
    if (current == null) return false;

    String? targetClipId = current.selectedClipId;
    final selected = current.selectedClip;
    final playhead = current.playheadMs;

    if (selected == null ||
        playhead <= selected.timelineStartMs ||
        playhead >= selected.timelineEndMs) {
      final lookup =
          TimelineOperations.findClipAtPosition(current.project, playhead);
      targetClipId = lookup?.clip.id;
    }
    if (targetClipId == null) return false;

    final newRightId = _uuid.v4();
    final updated = TimelineOperations.splitClipAt(
      current.project,
      clipId: targetClipId,
      playheadTimelineMs: playhead,
      newRightClipId: newRightId,
    );
    if (updated == null) return false;

    await _commitProjectEdit(updated, selectClipId: newRightId);
    return true;
  }

  Future<void> deleteSelectedClip() async {
    final current = state;
    final clipId = current?.selectedClipId;
    if (current == null || clipId == null) return;
    final updated = TimelineOperations.deleteClip(current.project, clipId);
    await _commitProjectEdit(
      updated,
      clearSelection: updated.primaryClips.isEmpty && updated.allAudioClips.isEmpty,
    );
  }

  Future<void> duplicateSelectedClip() async {
    final current = state;
    final clipId = current?.selectedClipId;
    if (current == null || clipId == null) return;
    final newId = _uuid.v4();
    final updated = TimelineOperations.duplicateClip(
      current.project,
      clipId: clipId,
      newClipId: newId,
    );
    await _commitProjectEdit(updated, selectClipId: newId);
  }

  Future<void> reorderVideoClips(int oldIndex, int newIndex) async {
    final current = state;
    if (current == null || oldIndex == newIndex) return;
    final updated = TimelineOperations.reorderClips(
      current.project,
      oldIndex: oldIndex,
      newIndex: newIndex,
    );
    await _commitProjectEdit(updated);
  }

  Future<void> moveAudioClip(String clipId, int newTimelineStartMs) async {
    final current = state;
    if (current == null) return;
    final updated = TimelineOperations.moveAudioClip(
      current.project,
      clipId: clipId,
      newTimelineStartMs: newTimelineStartMs,
    );
    await _commitProjectEdit(updated, selectClipId: clipId);
  }

  // --- Speed Tools ---

  Future<void> setSelectedSpeed(double speed, {bool? preservePitch}) async {
    final current = state;
    final clipId = current?.selectedClipId;
    if (current == null || clipId == null) return;
    final updated = TimelineOperations.setClipSpeed(
      current.project,
      clipId: clipId,
      speed: speed,
      preservePitch: preservePitch,
    );
    await _commitProjectEdit(updated, selectClipId: clipId);
  }

  Future<void> setSelectedSpeedRamp(
    SpeedRampCurve? curve, {
    SlowMotionMode? slowMotionMode,
  }) async {
    final current = state;
    final clipId = current?.selectedClipId;
    if (current == null || clipId == null) return;
    var updated = TimelineOperations.setClipSpeedRamp(
      current.project,
      clipId: clipId,
      curve: curve,
    );
    if (slowMotionMode != null) {
      updated = TimelineOperations.setClipSlowMotionMode(
        updated,
        clipId: clipId,
        mode: slowMotionMode,
      );
    }
    await _commitProjectEdit(updated, selectClipId: clipId);
  }

  Future<void> setSelectedSlowMotionMode(SlowMotionMode mode) async {
    final current = state;
    final clipId = current?.selectedClipId;
    if (current == null || clipId == null) return;
    final updated = TimelineOperations.setClipSlowMotionMode(
      current.project,
      clipId: clipId,
      mode: mode,
    );
    await _commitProjectEdit(updated, selectClipId: clipId);
  }

  Future<void> setTransitionAfterClip(
    String leftClipId,
    TransitionSpec spec,
  ) async {
    final current = state;
    if (current == null) return;
    final updated = TimelineOperations.setTransitionAfterClip(
      current.project,
      leftClipId: leftClipId,
      transition: spec,
    );
    await _commitProjectEdit(updated, selectClipId: leftClipId);
  }

  Future<void> applyTransitionToAll(TransitionSpec spec) async {
    final current = state;
    if (current == null) return;
    final updated = TimelineOperations.applyTransitionToAll(
      current.project,
      spec,
    );
    await _commitProjectEdit(updated);
  }

  Future<void> toggleSelectedReverse() async {
    final current = state;
    final clip = current?.selectedClip;
    if (current == null || clip == null || clip.isFreezeFrame) return;

    final nextReversed = !clip.isReversed;
    String? revPreviewPath = clip.reversedPreviewPath;

    if (nextReversed && !clip.isAudioOnly && revPreviewPath == null) {
      state = current.copyWith(isProcessing: true, isPlaying: false);
      try {
        revPreviewPath = await ref
            .read(mediaProbeServiceProvider)
            .generateReversedPreview(
              projectId: current.project.id,
              clip: clip,
            );
      } finally {
        if (ref.mounted && state != null) {
          state = state!.copyWith(isProcessing: false);
        }
      }
    }

    if (!ref.mounted || state == null) return;
    final updated = TimelineOperations.setClipReversed(
      state!.project,
      clipId: clip.id,
      isReversed: nextReversed,
      reversedPreviewPath: revPreviewPath,
    );
    await _commitProjectEdit(updated, selectClipId: clip.id);
  }

  Future<bool> insertFreezeFrameAtPlayhead({int durationMs = 2000}) async {
    final current = state;
    if (current == null) return false;
    final lookup = TimelineOperations.findClipAtPosition(
      current.project,
      current.playheadMs,
    );
    if (lookup == null || lookup.clip.isFreezeFrame) return false;

    state = current.copyWith(isProcessing: true, isPlaying: false);
    try {
      final imagePath = await ref
          .read(mediaProbeServiceProvider)
          .extractFreezeFrameImage(
            projectId: current.project.id,
            sourcePath: lookup.clip.sourcePath,
            sourcePositionMs: lookup.sourcePositionMs,
          );
      if (!ref.mounted || state == null) return false;
      state = state!.copyWith(isProcessing: false);
      if (imagePath == null) return false;

      final freezeId = _uuid.v4();
      final updated = TimelineOperations.insertFreezeFrame(
        state!.project,
        targetClipId: lookup.clip.id,
        playheadTimelineMs: state!.playheadMs,
        freezeImagePath: imagePath,
        durationMs: durationMs,
        newFreezeClipId: freezeId,
        newRightClipId: _uuid.v4(),
      );
      await _commitProjectEdit(updated, selectClipId: freezeId);
      return true;
    } catch (_) {
      if (ref.mounted && state != null) {
        state = state!.copyWith(isProcessing: false);
      }
      return false;
    }
  }

  // --- Audio Tools ---

  Future<void> setSelectedVolume(double volume) async {
    final current = state;
    final clipId = current?.selectedClipId;
    if (current == null || clipId == null) return;
    final updated = TimelineOperations.setClipVolume(
      current.project,
      clipId: clipId,
      volume: volume,
    );
    await _commitProjectEdit(updated, selectClipId: clipId);
  }

  Future<void> toggleSelectedMute() async {
    final current = state;
    final clip = current?.selectedClip;
    if (current == null || clip == null) return;
    final updated = TimelineOperations.setClipMuted(
      current.project,
      clipId: clip.id,
      isMuted: !clip.isMuted,
    );
    await _commitProjectEdit(updated, selectClipId: clip.id);
  }

  Future<void> setSelectedFade({int? fadeInMs, int? fadeOutMs}) async {
    final current = state;
    final clipId = current?.selectedClipId;
    if (current == null || clipId == null) return;
    final updated = TimelineOperations.setClipFade(
      current.project,
      clipId: clipId,
      fadeInMs: fadeInMs,
      fadeOutMs: fadeOutMs,
    );
    await _commitProjectEdit(updated, selectClipId: clipId);
  }

  Future<void> addVolumePointAtPlayhead(double volume) async {
    final current = state;
    final clip = current?.selectedClip;
    if (current == null || clip == null) return;
    final localMs = (current.playheadMs - clip.timelineStartMs)
        .clamp(0, clip.effectiveDurationMs);
    final updated = TimelineOperations.upsertVolumePoint(
      current.project,
      clipId: clip.id,
      point: VolumeAutomationPoint(timeMs: localMs, volume: volume),
    );
    await _commitProjectEdit(updated, selectClipId: clip.id);
  }

  Future<void> clearSelectedVolumePoints() async {
    final current = state;
    final clipId = current?.selectedClipId;
    if (current == null || clipId == null) return;
    final updated = TimelineOperations.clearVolumePoints(
      current.project,
      clipId: clipId,
    );
    await _commitProjectEdit(updated, selectClipId: clipId);
  }

  Future<void> toggleSelectedDucking() async {
    final current = state;
    final clip = current?.selectedClip;
    if (current == null || clip == null) return;
    final updated = TimelineOperations.setClipDucking(
      current.project,
      clipId: clip.id,
      enabled: !clip.duckingEnabled,
    );
    await _commitProjectEdit(updated, selectClipId: clip.id);
  }

  Future<bool> detachAudioFromSelectedClip(String label) async {
    final current = state;
    final clip = current?.selectedClip;
    if (current == null || clip == null || clip.isAudioOnly || !clip.hasAudio) {
      return false;
    }

    state = current.copyWith(isProcessing: true, isPlaying: false);
    try {
      final result = await ref
          .read(audioToolsServiceProvider)
          .detachAudioFromVideo(
            projectId: current.project.id,
            videoClip: clip,
          );
      if (!ref.mounted || state == null) return false;
      state = state!.copyWith(isProcessing: false);
      if (result == null) return false;

      final audioId = _uuid.v4();
      final updated = TimelineOperations.detachAudioFromClip(
        state!.project,
        videoClipId: clip.id,
        detachedAudioPath: result.audioPath,
        newAudioClipId: audioId,
        label: label,
        waveformPeaks: result.peaks,
      );
      await _commitProjectEdit(updated, selectClipId: audioId);
      return true;
    } catch (_) {
      if (ref.mounted && state != null) {
        state = state!.copyWith(isProcessing: false);
      }
      return false;
    }
  }

  Future<void> importMusicAtPlayhead(String filePath) async {
    final current = state;
    if (current == null) return;
    state = current.copyWith(isProcessing: true, isPlaying: false);
    try {
      final clip = await ref.read(audioToolsServiceProvider).importAudioClip(
            projectId: current.project.id,
            sourcePath: filePath,
            timelineStartMs: current.playheadMs,
            role: AudioRole.music,
          );
      if (!ref.mounted || state == null) return;
      state = state!.copyWith(isProcessing: false);
      final updated = TimelineOperations.addAudioClip(
        state!.project,
        audioClip: clip,
        trackIndex: 0,
      );
      await _commitProjectEdit(updated, selectClipId: clip.id);
    } catch (_) {
      if (ref.mounted && state != null) {
        state = state!.copyWith(isProcessing: false);
      }
      rethrow;
    }
  }

  Future<void> addBuiltInSfxAtPlayhead(BuiltInSoundEffect sfx) async {
    final current = state;
    if (current == null) return;
    state = current.copyWith(isProcessing: true, isPlaying: false);
    try {
      final clip = await ref.read(audioToolsServiceProvider).createBuiltInSfxClip(
            projectId: current.project.id,
            sfx: sfx,
            timelineStartMs: current.playheadMs,
          );
      if (!ref.mounted || state == null) return;
      state = state!.copyWith(isProcessing: false);
      final updated = TimelineOperations.addAudioClip(
        state!.project,
        audioClip: clip,
        trackIndex: 1,
      );
      await _commitProjectEdit(updated, selectClipId: clip.id);
    } catch (_) {
      if (ref.mounted && state != null) {
        state = state!.copyWith(isProcessing: false);
      }
      rethrow;
    }
  }

  Future<bool> startVoiceoverRecording() async {
    final current = state;
    if (current == null || current.isRecordingVoiceover) return false;
    final startedPath = await ref
        .read(audioToolsServiceProvider)
        .startVoiceoverRecording(projectId: current.project.id);
    if (!ref.mounted || state == null || startedPath == null) return false;
    state = state!.copyWith(
      isRecordingVoiceover: true,
      recordingStartMs: state!.playheadMs,
      isPlaying: state!.project.primaryClips.isNotEmpty,
    );
    return true;
  }

  Future<void> stopVoiceoverRecording(String label) async {
    final current = state;
    if (current == null || !current.isRecordingVoiceover) return;
    final startMs = current.recordingStartMs ?? current.playheadMs;
    state = current.copyWith(
      isRecordingVoiceover: false,
      clearRecordingStart: true,
      isPlaying: false,
      isProcessing: true,
    );
    try {
      final clip = await ref
          .read(audioToolsServiceProvider)
          .stopVoiceoverRecording(
            projectId: current.project.id,
            timelineStartMs: startMs,
            label: label,
          );
      if (!ref.mounted || state == null) return;
      state = state!.copyWith(isProcessing: false);
      if (clip == null) return;

      final updated = TimelineOperations.addAudioClip(
        state!.project,
        audioClip: clip,
        trackIndex: 1,
      );
      await _commitProjectEdit(updated, selectClipId: clip.id);
    } catch (_) {
      if (ref.mounted && state != null) {
        state = state!.copyWith(isProcessing: false);
      }
    }
  }

  Future<void> setCanvasRatio(CanvasAspectRatio ratio) async {
    final current = state;
    if (current == null) return;
    final updated = TimelineOperations.updateCanvasRatio(current.project, ratio);
    await _commitProjectEdit(updated);
  }

  Future<void> addTextOverlay(TextOverlayItem overlay) async {
    final current = state;
    if (current == null) return;
    final updated = TimelineOperations.addTextOverlay(current.project, overlay);
    await _commitProjectEdit(updated);
  }

  Future<void> updateTextOverlay(TextOverlayItem overlay) async {
    final current = state;
    if (current == null) return;
    final updated =
        TimelineOperations.updateTextOverlay(current.project, overlay);
    await _commitProjectEdit(updated);
  }

  Future<void> deleteTextOverlay(String overlayId) async {
    final current = state;
    if (current == null) return;
    final updated =
        TimelineOperations.deleteTextOverlay(current.project, overlayId);
    await _commitProjectEdit(updated);
  }

  Future<void> setCaptions(List<CaptionSegment> captions) async {
    final current = state;
    if (current == null) return;
    final updated = TimelineOperations.setCaptions(current.project, captions);
    await _commitProjectEdit(updated);
  }

  Future<void> updateCaptionSettings(CaptionTrackSettings settings) async {
    final current = state;
    if (current == null) return;
    final updated =
        TimelineOperations.updateCaptionSettings(current.project, settings);
    await _commitProjectEdit(updated);
  }

  Future<void> updateCaptionWord({
    required String segmentId,
    required String wordId,
    required String newText,
  }) async {
    final current = state;
    if (current == null) return;
    final updated = TimelineOperations.updateCaptionWord(
      current.project,
      segmentId: segmentId,
      wordId: wordId,
      newText: newText,
    );
    await _commitProjectEdit(updated);
  }

  Future<void> moveCaptionSegment(String segmentId, int newStartMs) async {
    final current = state;
    if (current == null) return;
    final updated = TimelineOperations.moveCaptionSegment(
      current.project,
      segmentId: segmentId,
      newStartMs: newStartMs,
    );
    await _commitProjectEdit(updated);
  }

  Future<void> deleteCaptionSegment(String segmentId) async {
    final current = state;
    if (current == null) return;
    final updated =
        TimelineOperations.deleteCaptionSegment(current.project, segmentId);
    await _commitProjectEdit(updated);
  }

  Future<void> undo() async {
    final current = state;
    final history = _history;
    if (current == null || history == null || !history.canUndo) return;
    final prev = history.undo();
    if (prev == null) return;
    final clampedPlayhead = prev.totalDurationMs == 0
        ? 0
        : current.playheadMs.clamp(0, prev.totalDurationMs);
    state = current.copyWith(
      project: prev,
      playheadMs: clampedPlayhead,
      isPlaying: false,
      canUndo: history.canUndo,
      canRedo: history.canRedo,
      lastSavedAt: DateTime.now(),
    );
    await ref.read(projectRepositoryProvider).saveProject(prev);
  }

  Future<void> redo() async {
    final current = state;
    final history = _history;
    if (current == null || history == null || !history.canRedo) return;
    final next = history.redo();
    if (next == null) return;
    final clampedPlayhead = next.totalDurationMs == 0
        ? 0
        : current.playheadMs.clamp(0, next.totalDurationMs);
    state = current.copyWith(
      project: next,
      playheadMs: clampedPlayhead,
      isPlaying: false,
      canUndo: history.canUndo,
      canRedo: history.canRedo,
      lastSavedAt: DateTime.now(),
    );
    await ref.read(projectRepositoryProvider).saveProject(next);
  }

  void setPlayheadMs(int ms) {
    final current = state;
    if (current == null) return;
    final maxMs = current.project.totalDurationMs;
    final clamped = maxMs <= 0 ? 0 : ms.clamp(0, maxMs);
    if (clamped == current.playheadMs) return;
    state = current.copyWith(playheadMs: clamped);
  }

  void stepFrame(int deltaFrames) {
    final current = state;
    if (current == null) return;
    final active = TimelineOperations.findClipAtPosition(
      current.project,
      current.playheadMs,
    );
    final fps = active?.clip.fps ?? 30.0;
    final frameMs = (1000.0 / fps.clamp(15.0, 120.0)).round();
    setPlaying(false);
    setPlayheadMs(current.playheadMs + deltaFrames * frameMs);
  }

  void setPlaying(bool playing) {
    final current = state;
    if (current == null) return;
    if (current.project.primaryClips.isEmpty && playing) return;
    var nextPlayhead = current.playheadMs;
    if (playing && nextPlayhead >= current.project.totalDurationMs) {
      nextPlayhead = 0;
    }
    state = current.copyWith(isPlaying: playing, playheadMs: nextPlayhead);
  }

  void selectClip(String? clipId) {
    final current = state;
    if (current == null) return;
    state = current.copyWith(
      selectedClipId: clipId,
      clearSelectedClip: clipId == null,
    );
  }

  void setActiveTool(EditorTool tool) {
    final current = state;
    if (current == null) return;
    state = current.copyWith(activeTool: tool);
  }

  void setPixelsPerSecond(double pxPerSec) {
    final current = state;
    if (current == null) return;
    state = current.copyWith(pixelsPerSecond: pxPerSec.clamp(20.0, 240.0));
  }
}

final editorControllerProvider =
    NotifierProvider<EditorController, EditorState?>(EditorController.new);
