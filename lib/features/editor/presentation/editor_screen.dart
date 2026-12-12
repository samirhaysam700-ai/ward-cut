import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/ward_theme.dart';
import '../../../core/utils/time_formatter.dart';
import '../../../l10n/app_localizations.dart';
import '../../media_import/data/media_probe_service.dart';
import '../../media_import/presentation/import_sheet.dart';
import '../../rendering/presentation/export_progress_screen.dart';
import '../../rendering/presentation/export_sheet.dart';
import 'editor_controller.dart';
import 'widgets/editor_bottom_toolbar.dart';
import 'widgets/timeline_view.dart';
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

  String _importStageLabel(AppLocalizations l10n, ImportStage? stage) {
    if (stage == ImportStage.proxy) {
      return l10n.generatingProxy;
    }
    return l10n.importingMedia;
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
              onPressed: state.isImporting ? null : _handleExport,
              child: Text(l10n.exportButton),
            ),
          ),
        ],
      ),
      body: Stack(
        children: [
          Column(
            children: [
              // 1. Real-time Preview Area
              Expanded(
                flex: 5,
                child: VideoPreviewPanel(
                  project: state.project,
                  playheadMs: state.playheadMs,
                  isPlaying: state.isPlaying,
                  onPlayheadChanged: controller.setPlayheadMs,
                  onPlaybackEnded: () => controller.setPlaying(false),
                  onTapImport: _handleImport,
                ),
              ),
              // 2. Transport & Timecode Bar
              Container(
                height: 46,
                padding: const EdgeInsets.symmetric(horizontal: 12),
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
                        fontSize: 12,
                        fontFeatures: [FontFeature.tabularFigures()],
                        color: WardTheme.textSecondary,
                      ),
                    ),
                    const Spacer(),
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
              // 3. Interactive Multi-Clip Timeline
              Expanded(
                flex: 3,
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
                ),
              ),
              // 4. Contextual Bottom Toolbar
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
              ),
            ],
          ),
          // Non-blocking progress overlay while importing/generating proxy
          if (state.isImporting)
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
                          _importStageLabel(l10n, state.importStage),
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
