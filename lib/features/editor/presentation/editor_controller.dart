import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../../../core/providers/app_providers.dart';
import '../../../core/undo/undo_redo_stack.dart';
import '../../media_import/data/media_probe_service.dart';
import '../domain/models/ward_project.dart';
import '../domain/timeline_operations.dart';

enum EditorTool {
  none,
  trim,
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
  final DateTime? lastSavedAt;

  ClipItem? get selectedClip {
    if (selectedClipId == null) return null;
    for (final clip in project.primaryClips) {
      if (clip.id == selectedClipId) return clip;
    }
    return null;
  }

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

    String? nextSelected = clearSelection ? null : (selectClipId ?? current.selectedClipId);
    if (nextSelected != null &&
        !updated.primaryClips.any((c) => c.id == nextSelected)) {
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

    final lookup = TimelineOperations.findClipAtPosition(
      current.project,
      current.playheadMs,
    );
    final targetClipId = lookup?.clip.id ?? current.selectedClipId;
    if (targetClipId == null) return false;

    final newRightId = _uuid.v4();
    final updated = TimelineOperations.splitClipAt(
      current.project,
      clipId: targetClipId,
      playheadTimelineMs: current.playheadMs,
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
      clearSelection: updated.primaryClips.isEmpty,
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

  Future<void> setCanvasRatio(CanvasAspectRatio ratio) async {
    final current = state;
    if (current == null) return;
    final updated = TimelineOperations.updateCanvasRatio(current.project, ratio);
    await _commitProjectEdit(updated);
  }

  Future<void> renameCurrentProject(String newName) async {
    final current = state;
    if (current == null || newName.trim().isEmpty) return;
    final updated = current.project.copyWith(
      name: newName.trim(),
      updatedAt: DateTime.now(),
      syncVersion: current.project.syncVersion + 1,
      syncStatus: SyncStatus.dirty,
    );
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
