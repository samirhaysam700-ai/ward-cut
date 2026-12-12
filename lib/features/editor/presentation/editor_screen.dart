import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../../../core/theme/ward_theme.dart';
import '../../../core/utils/time_formatter.dart';
import '../../../l10n/app_localizations.dart';
import '../../audio/data/audio_tools_service.dart';
import '../../captions/presentation/captions_sheet.dart';
import '../../media_import/data/media_probe_service.dart';
import '../../media_import/presentation/import_sheet.dart';
import '../../rendering/presentation/export_progress_screen.dart';
import '../../rendering/presentation/export_sheet.dart';
import '../domain/models/ward_project.dart';
import 'editor_controller.dart';
import 'widgets/editor_bottom_toolbar.dart';
import 'widgets/speed_ramp_editor.dart';
import 'widgets/text_overlay_editor_sheet.dart';
import 'widgets/timeline_view.dart';
import 'widgets/transition_picker_sheet.dart';
import 'widgets/video_preview_panel.dart';

class EditorScreen extends ConsumerStatefulWidget {
  const EditorScreen({super.key, required this.projectId});

  final String projectId;

  @override
  ConsumerState<EditorScreen> createState() => _EditorScreenState();
}

class _EditorScreenState extends ConsumerState<EditorScreen> {
  @override
  void initState() {
    super.initState();
    Future.microtask(() {
      ref.read(editorControllerProvider.notifier).loadProject(widget.projectId);
    });
  }

  Future<void> _handleImport() async {
    final path = await ImportMediaSheet.show(context);
    if (path == null || path.isEmpty || !mounted) return;
    try {
      await ref.read(editorControllerProvider.notifier).importVideoFile(path);
    } catch (_) {
      if (!mounted) return;
      final l10n = AppLocalizations.of(context);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(l10n.importFailed)),
      );
    }
  }

  Future<void> _handleSplit() async {
    final l10n = AppLocalizations.of(context);
    final ok = await ref.read(editorControllerProvider.notifier).splitAtPlayhead();
    if (!ok && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(l10n.cannotSplitHere)),
      );
    }
  }

  Future<void> _handleFreezeFrame() async {
    final l10n = AppLocalizations.of(context);
    final durationMs = await showDialog<int>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(l10n.freezeDurationTitle),
        content: Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [1000, 2000, 3000, 5000].map((ms) {
            return ChoiceChip(
              label: Text('${ms ~/ 1000} ${l10n.secondsShort}'),
              selected: ms == 2000,
              onSelected: (_) => Navigator.of(ctx).pop(ms),
            );
          }).toList(),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: Text(l10n.cancel),
          ),
        ],
      ),
    );
    if (durationMs == null || !mounted) return;

    final ok = await ref
        .read(editorControllerProvider.notifier)
        .insertFreezeFrameAtPlayhead(durationMs: durationMs);
    if (!ok && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(l10n.operationFailed)),
      );
    }
  }

  Future<void> _handleOpenSpeedRamp() async {
    final clip = ref.read(editorControllerProvider)?.selectedClip;
    if (clip == null || clip.isFreezeFrame) return;
    ref.read(editorControllerProvider.notifier).setPlaying(false);

    final result = await SpeedRampEditorSheet.show(context, clip: clip);
    if (result == null || !mounted) return;
    await ref.read(editorControllerProvider.notifier).setSelectedSpeedRamp(
          result.curve,
          slowMotionMode: result.slowMotionMode,
        );
  }

  Future<void> _handleOpenTransitionJunction(
    ClipItem leftClip,
    ClipItem rightClip,
  ) async {
    ref.read(editorControllerProvider.notifier).setPlaying(false);
    final result = await TransitionPickerSheet.show(
      context,
      leftClip: leftClip,
      rightClip: rightClip,
    );
    if (result == null || !mounted) return;
    final ctrl = ref.read(editorControllerProvider.notifier);
    if (result.applyToAll) {
      await ctrl.applyTransitionToAll(result.spec);
    } else {
      await ctrl.setTransitionAfterClip(leftClip.id, result.spec);
    }
  }

  Future<void> _handleOpenTransitionFromToolbar() async {
    final state = ref.read(editorControllerProvider);
    if (state == null) return;
    final clips = state.project.primaryClips;
    if (clips.length < 2) return;
    var leftIndex = clips.indexWhere((c) => c.id == state.selectedClipId);
    if (leftIndex < 0 || leftIndex >= clips.length - 1) {
      leftIndex = 0;
    }
    await _handleOpenTransitionJunction(clips[leftIndex], clips[leftIndex + 1]);
  }

  Future<void> _handleAddOrEditTextOverlay([TextOverlayItem? existing]) async {
    final state = ref.read(editorControllerProvider);
    if (state == null) return;
    ref.read(editorControllerProvider.notifier).setPlaying(false);

    final totalMs =
        state.project.totalDurationMs > 0 ? state.project.totalDurationMs : 5000;
    final initial = existing ??
        TextOverlayItem(
          id: const Uuid().v4(),
          text: '',
          startMs: state.playheadMs,
          endMs: (state.playheadMs + 3000).clamp(state.playheadMs + 500, totalMs),
        );

    final res = await TextOverlayEditorSheet.show(
      context,
      projectId: state.project.id,
      initialOverlay: initial,
      isExisting: existing != null,
    );
    if (res == null || !mounted) return;
    final ctrl = ref.read(editorControllerProvider.notifier);
    if (res.deleteRequested) {
      await ctrl.deleteTextOverlay(res.overlay.id);
    } else if (existing != null) {
      await ctrl.updateTextOverlay(res.overlay);
    } else {
      await ctrl.addTextOverlay(res.overlay);
    }
  }

  Future<void> _handleDetachAudio() async {
    final l10n = AppLocalizations.of(context);
    final ok = await ref
        .read(editorControllerProvider.notifier)
        .detachAudioFromSelectedClip(l10n.detachedAudioClipName);
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(ok ? l10n.audioDetachedSuccess : l10n.operationFailed),
        ),
      );
    }
  }

  Future<void> _handleImportMusic() async {
    final file = await FilePicker.pickFile(type: FileType.audio);
    final path = file?.path;
    if (path == null || path.isEmpty || !mounted) return;
    try {
      await ref
          .read(editorControllerProvider.notifier)
          .importMusicAtPlayhead(path);
    } catch (_) {
      if (!mounted) return;
      final l10n = AppLocalizations.of(context);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(l10n.importFailed)),
      );
    }
  }

  Future<void> _handleToggleVoiceover() async {
    final l10n = AppLocalizations.of(context);
    final state = ref.read(editorControllerProvider);
    if (state == null) return;
    final ctrl = ref.read(editorControllerProvider.notifier);

    if (state.isRecordingVoiceover) {
      await ctrl.stopVoiceoverRecording(l10n.voiceoverClipName);
    } else {
      final started = await ctrl.startVoiceoverRecording();
      if (!started && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(l10n.microphonePermissionNeeded)),
        );
      }
    }
  }

  Future<void> _handleOpenSfxSheet() async {
    final l10n = AppLocalizations.of(context);
    final selectedSfx = await showModalBottomSheet<BuiltInSoundEffect>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                l10n.soundEffectsLabel,
                style: Theme.of(ctx)
                    .textTheme
                    .titleMedium
                    ?.copyWith(fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 12),
              Flexible(
                child: GridView.builder(
                  shrinkWrap: true,
                  gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 2,
                    mainAxisSpacing: 8,
                    crossAxisSpacing: 8,
                    childAspectRatio: 3.0,
                  ),
                  itemCount: AudioToolsService.builtInSoundEffects.length,
                  itemBuilder: (ctx, i) {
                    final sfx = AudioToolsService.builtInSoundEffects[i];
                    return Material(
                      color: WardTheme.surfaceElevated,
                      borderRadius: BorderRadius.circular(12),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(12),
                        onTap: () => Navigator.of(ctx).pop(sfx),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 12),
                          child: Row(
                            children: [
                              const Icon(
                                Icons.music_note_rounded,
                                color: WardTheme.accent,
                                size: 18,
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  sfx.nameAr,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
    if (selectedSfx == null || !mounted) return;
    await ref
        .read(editorControllerProvider.notifier)
        .addBuiltInSfxAtPlayhead(selectedSfx);
  }

  Future<void> _handleExport() async {
    final state = ref.read(editorControllerProvider);
    if (state == null || state.project.primaryClips.isEmpty) {
      final l10n = AppLocalizations.of(context);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(l10n.noClipsInTimeline)),
      );
      return;
    }

    ref.read(editorControllerProvider.notifier).setPlaying(false);
    final settings = await ExportSettingsSheet.show(context);
    if (settings == null || !mounted) return;

    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => ExportProgressScreen(
          project: state.project,
          settings: settings,
        ),
      ),
    );
  }

  String _busyOverlayLabel(AppLocalizations l10n, EditorState state) {
    if (state.isImporting) {
      if (state.importStage == ImportStage.proxy) {
        return l10n.generatingProxy;
      }
      return l10n.importingMedia;
    }
    return l10n.processingMedia;
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final state = ref.watch(editorControllerProvider);
    final controller = ref.read(editorControllerProvider.notifier);

    if (state == null || state.project.id != widget.projectId) {
      return const Scaffold(
        body: Center(
          child: CircularProgressIndicator(color: WardTheme.accent),
        ),
      );
    }

    return Scaffold(
      appBar: AppBar(
        titleSpacing: 0,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              state.project.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
            ),
            if (state.lastSavedAt != null)
              Text(
                l10n.autoSaved,
                style: const TextStyle(
                  fontSize: 10,
                  color: WardTheme.textSecondary,
                ),
              ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: l10n.undo,
            onPressed: state.canUndo ? controller.undo : null,
            icon: const Icon(Icons.undo_rounded, size: 22),
          ),
          IconButton(
            tooltip: l10n.redo,
            onPressed: state.canRedo ? controller.redo : null,
            icon: const Icon(Icons.redo_rounded, size: 22),
          ),
          Padding(
            padding: const EdgeInsetsDirectional.only(end: 10, start: 4),
            child: ElevatedButton(
              style: ElevatedButton.styleFrom(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                minimumSize: const Size(0, 36),
              ),
              onPressed: state.isBusy ? null : _handleExport,
              child: Text(l10n.exportButton),
            ),
          ),
        ],
      ),
      body: Stack(
        children: [
          Column(
            children: [
              // 1. Real-time Preview Area + Live Audio Meter
              Expanded(
                flex: 5,
                child: VideoPreviewPanel(
                  project: state.project,
                  playheadMs: state.playheadMs,
                  isPlaying: state.isPlaying,
                  onPlayheadChanged: controller.setPlayheadMs,
                  onPlaybackEnded: () => controller.setPlaying(false),
                  onTapImport: _handleImport,
                  onTapTextOverlay: _handleAddOrEditTextOverlay,
                  onMoveTextOverlay: (overlay, posX, posY) {
                    controller.updateTextOverlay(
                      overlay.copyWith(posX: posX, posY: posY),
                    );
                  },
                ),
              ),
              // 2. Transport, Frame-Stepping & Timecode Bar
              Container(
                height: 46,
                padding: const EdgeInsets.symmetric(horizontal: 10),
                decoration: const BoxDecoration(
                  color: WardTheme.background,
                  border: Border.symmetric(
                    horizontal: BorderSide(color: WardTheme.border),
                  ),
                ),
                child: Row(
                  children: [
                    Text(
                      '${formatPreciseTimecodeMs(state.playheadMs)} / ${formatPreciseTimecodeMs(state.project.totalDurationMs)}',
                      style: const TextStyle(
                        fontSize: 11.5,
                        fontFeatures: [FontFeature.tabularFigures()],
                        color: WardTheme.textSecondary,
                      ),
                    ),
                    const Spacer(),
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      onPressed: state.project.primaryClips.isEmpty
                          ? null
                          : () => controller.stepFrame(-1),
                      icon: const Icon(
                        Icons.skip_previous_rounded,
                        size: 20,
                        color: WardTheme.textSecondary,
                      ),
                    ),
                    IconButton(
                      onPressed: state.project.primaryClips.isEmpty
                          ? null
                          : () => controller.setPlaying(!state.isPlaying),
                      icon: Icon(
                        state.isPlaying
                            ? Icons.pause_circle_filled_rounded
                            : Icons.play_circle_filled_rounded,
                        color: WardTheme.accent,
                        size: 32,
                      ),
                    ),
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      onPressed: state.project.primaryClips.isEmpty
                          ? null
                          : () => controller.stepFrame(1),
                      icon: const Icon(
                        Icons.skip_next_rounded,
                        size: 20,
                        color: WardTheme.textSecondary,
                      ),
                    ),
                    const Spacer(),
                    IconButton(
                      tooltip: l10n.toolZoomOut,
                      visualDensity: VisualDensity.compact,
                      onPressed: () => controller
                          .setPixelsPerSecond(state.pixelsPerSecond * 0.75),
                      icon: const Icon(
                        Icons.zoom_out_rounded,
                        size: 20,
                        color: WardTheme.textSecondary,
                      ),
                    ),
                    IconButton(
                      tooltip: l10n.toolZoomIn,
                      visualDensity: VisualDensity.compact,
                      onPressed: () => controller
                          .setPixelsPerSecond(state.pixelsPerSecond * 1.3),
                      icon: const Icon(
                        Icons.zoom_in_rounded,
                        size: 20,
                        color: WardTheme.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              // 3. Interactive Multi-Track Timeline (Video + Audio Tracks)
              Expanded(
                flex: 4,
                child: TimelineView(
                  project: state.project,
                  selectedClipId: state.selectedClipId,
                  playheadMs: state.playheadMs,
                  pixelsPerSecond: state.pixelsPerSecond,
                  isPlaying: state.isPlaying,
                  onScrubToMs: (ms) {
                    if (state.isPlaying) controller.setPlaying(false);
                    controller.setPlayheadMs(ms);
                  },
                  onSelectClip: controller.selectClip,
                  onZoomChanged: controller.setPixelsPerSecond,
                  onTrimClip: (clipId, newStart, newEnd) {
                    controller.trimClip(
                      clipId: clipId,
                      newTrimStartMs: newStart,
                      newTrimEndMs: newEnd,
                    );
                  },
                  onReorderVideoClips: controller.reorderVideoClips,
                  onMoveAudioClip: controller.moveAudioClip,
                  onTapTransitionJunction: _handleOpenTransitionJunction,
                  onMoveCaptionSegment: controller.moveCaptionSegment,
                ),
              ),
              // 4. Contextual Bottom Toolbar (Trim / Speed / Audio / Canvas)
              EditorBottomToolbar(
                state: state,
                onAddClip: _handleImport,
                onSplit: _handleSplit,
                onDuplicate: controller.duplicateSelectedClip,
                onDelete: controller.deleteSelectedClip,
                onSelectTool: controller.setActiveTool,
                onTrimChanged: (newStart, newEnd) {
                  final id = state.selectedClipId;
                  if (id != null) {
                    controller.trimClip(
                      clipId: id,
                      newTrimStartMs: newStart,
                      newTrimEndMs: newEnd,
                    );
                  }
                },
                onCanvasChanged: controller.setCanvasRatio,
                onSpeedChanged: (speed, preservePitch) {
                  controller.setSelectedSpeed(
                    speed,
                    preservePitch: preservePitch,
                  );
                },
                onOpenSpeedRamp: _handleOpenSpeedRamp,
                onToggleReverse: controller.toggleSelectedReverse,
                onFreezeFrame: _handleFreezeFrame,
                onOpenTransition: _handleOpenTransitionFromToolbar,
                onAddText: () => _handleAddOrEditTextOverlay(),
                onOpenCaptions: () {
                  controller.setPlaying(false);
                  CaptionsSheet.show(context);
                },
                onVolumeChanged: controller.setSelectedVolume,
                onToggleMute: controller.toggleSelectedMute,
                onFadeChanged: (fadeIn, fadeOut) {
                  controller.setSelectedFade(
                    fadeInMs: fadeIn,
                    fadeOutMs: fadeOut,
                  );
                },
                onAddVolumePoint: () {
                  final clip = state.selectedClip;
                  if (clip != null) {
                    controller.addVolumePointAtPlayhead(clip.volume);
                  }
                },
                onClearVolumePoints: controller.clearSelectedVolumePoints,
                onToggleDucking: controller.toggleSelectedDucking,
                onDetachAudio: _handleDetachAudio,
                onImportMusic: _handleImportMusic,
                onToggleVoiceover: _handleToggleVoiceover,
                onOpenSfxSheet: _handleOpenSfxSheet,
              ),
            ],
          ),
          if (state.isBusy)
            Positioned.fill(
              child: Container(
                color: Colors.black.withValues(alpha: 0.7),
                child: Center(
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 24,
                      vertical: 20,
                    ),
                    decoration: BoxDecoration(
                      color: WardTheme.surface,
                      borderRadius: BorderRadius.circular(18),
                      border: Border.all(color: WardTheme.border),
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const CircularProgressIndicator(color: WardTheme.accent),
                        const SizedBox(height: 16),
                        Text(
                          _busyOverlayLabel(l10n, state),
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
