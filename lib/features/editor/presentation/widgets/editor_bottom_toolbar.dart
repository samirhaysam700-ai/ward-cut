import 'package:flutter/material.dart';

import '../../../../core/theme/ward_theme.dart';
import '../../../../core/utils/time_formatter.dart';
import '../../../../l10n/app_localizations.dart';
import '../../domain/models/ward_project.dart';
import '../../domain/timeline_operations.dart';
import '../editor_controller.dart';

class EditorBottomToolbar extends StatelessWidget {
  const EditorBottomToolbar({
    super.key,
    required this.state,
    required this.onAddClip,
    required this.onSplit,
    required this.onDuplicate,
    required this.onDelete,
    required this.onSelectTool,
    required this.onTrimChanged,
    required this.onCanvasChanged,
  });

  final EditorState state;
  final VoidCallback onAddClip;
  final VoidCallback onSplit;
  final VoidCallback onDuplicate;
  final VoidCallback onDelete;
  final ValueChanged<EditorTool> onSelectTool;
  final void Function(int newStartMs, int newEndMs) onTrimChanged;
  final ValueChanged<CanvasAspectRatio> onCanvasChanged;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(
        color: WardTheme.surface,
        border: Border(top: BorderSide(color: WardTheme.border)),
      ),
      child: SafeArea(
        top: false,
        child: AnimatedSwitcher(
          duration: const Duration(milliseconds: 180),
          child: switch (state.activeTool) {
            EditorTool.trim => _TrimSubToolbar(
                key: const ValueKey('trim_bar'),
                clip: state.selectedClip,
                onClose: () => onSelectTool(EditorTool.none),
                onTrimChanged: onTrimChanged,
              ),
            EditorTool.canvas => _CanvasSubToolbar(
                key: const ValueKey('canvas_bar'),
                currentRatio: state.project.canvasRatio,
                onClose: () => onSelectTool(EditorTool.none),
                onCanvasChanged: onCanvasChanged,
              ),
            EditorTool.none => _MainToolbar(
                key: const ValueKey('main_bar'),
                hasSelection: state.selectedClip != null,
                onAddClip: onAddClip,
                onOpenTrim: () => onSelectTool(EditorTool.trim),
                onSplit: onSplit,
                onOpenCanvas: () => onSelectTool(EditorTool.canvas),
                onDuplicate: onDuplicate,
                onDelete: onDelete,
              ),
          },
        ),
      ),
    );
  }
}

class _MainToolbar extends StatelessWidget {
  const _MainToolbar({
    super.key,
    required this.hasSelection,
    required this.onAddClip,
    required this.onOpenTrim,
    required this.onSplit,
    required this.onOpenCanvas,
    required this.onDuplicate,
    required this.onDelete,
  });

  final bool hasSelection;
  final VoidCallback onAddClip;
  final VoidCallback onOpenTrim;
  final VoidCallback onSplit;
  final VoidCallback onOpenCanvas;
  final VoidCallback onDuplicate;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return SizedBox(
      height: 74,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        children: [
          _ToolButton(
            icon: Icons.add_box_rounded,
            label: l10n.toolAddClip,
            isAccent: true,
            onTap: onAddClip,
          ),
          _ToolButton(
            icon: Icons.content_cut_rounded,
            label: l10n.toolTrim,
            enabled: hasSelection,
            onTap: onOpenTrim,
          ),
          _ToolButton(
            icon: Icons.vertical_split_rounded,
            label: l10n.toolSplit,
            enabled: hasSelection,
            onTap: onSplit,
          ),
          _ToolButton(
            icon: Icons.aspect_ratio_rounded,
            label: l10n.toolCanvas,
            onTap: onOpenCanvas,
          ),
          _ToolButton(
            icon: Icons.copy_rounded,
            label: l10n.toolDuplicate,
            enabled: hasSelection,
            onTap: onDuplicate,
          ),
          _ToolButton(
            icon: Icons.delete_outline_rounded,
            label: l10n.toolDelete,
            enabled: hasSelection,
            isDanger: true,
            onTap: onDelete,
          ),
        ],
      ),
    );
  }
}

class _ToolButton extends StatelessWidget {
  const _ToolButton({
    required this.icon,
    required this.label,
    required this.onTap,
    this.enabled = true,
    this.isAccent = false,
    this.isDanger = false,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool enabled;
  final bool isAccent;
  final bool isDanger;

  @override
  Widget build(BuildContext context) {
    final color = !enabled
        ? WardTheme.textSecondary.withValues(alpha: 0.35)
        : isAccent
            ? WardTheme.accent
            : isDanger
                ? Colors.redAccent
                : WardTheme.textPrimary;

    return InkWell(
      onTap: enabled ? onTap : null,
      borderRadius: BorderRadius.circular(12),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, color: color, size: 22),
            const SizedBox(height: 4),
            Text(
              label,
              style: TextStyle(
                color: color,
                fontSize: 11,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _TrimSubToolbar extends StatefulWidget {
  const _TrimSubToolbar({
    super.key,
    required this.clip,
    required this.onClose,
    required this.onTrimChanged,
  });

  final ClipItem? clip;
  final VoidCallback onClose;
  final void Function(int newStartMs, int newEndMs) onTrimChanged;

  @override
  State<_TrimSubToolbar> createState() => _TrimSubToolbarState();
}

class _TrimSubToolbarState extends State<_TrimSubToolbar> {
  double? _startMs;
  double? _endMs;

  @override
  void didUpdateWidget(covariant _TrimSubToolbar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.clip?.id != widget.clip?.id ||
        oldWidget.clip?.trimStartMs != widget.clip?.trimStartMs ||
        oldWidget.clip?.trimEndMs != widget.clip?.trimEndMs) {
      _startMs = null;
      _endMs = null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final clip = widget.clip;
    if (clip == null) {
      return SizedBox(
        height: 74,
        child: Center(child: Text(l10n.selectClipFirst)),
      );
    }

    final maxDur = clip.sourceDurationMs.toDouble();
    final curStart = (_startMs ?? clip.trimStartMs.toDouble()).clamp(0.0, maxDur);
    final curEnd = (_endMs ?? clip.trimEndMs.toDouble()).clamp(curStart, maxDur);

    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 8, 14, 10),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Text(
                '${l10n.trimStart}: ${formatPreciseTimecodeMs(curStart.round())}',
                style: const TextStyle(fontSize: 11, color: WardTheme.textSecondary),
              ),
              const Spacer(),
              Text(
                '${l10n.trimEnd}: ${formatPreciseTimecodeMs(curEnd.round())}',
                style: const TextStyle(fontSize: 11, color: WardTheme.textSecondary),
              ),
              const SizedBox(width: 10),
              IconButton(
                visualDensity: VisualDensity.compact,
                icon: const Icon(Icons.check_circle_rounded, color: WardTheme.accent),
                onPressed: widget.onClose,
              ),
            ],
          ),
          Directionality(
            textDirection: TextDirection.ltr,
            child: RangeSlider(
              values: RangeValues(curStart, curEnd),
              min: 0,
              max: maxDur > 0 ? maxDur : 1,
              activeColor: WardTheme.accent,
              inactiveColor: WardTheme.border,
              onChanged: (values) {
                if (values.end - values.start <
                    TimelineOperations.minClipDurationMs) {
                  return;
                }
                setState(() {
                  _startMs = values.start;
                  _endMs = values.end;
                });
              },
              onChangeEnd: (values) {
                widget.onTrimChanged(values.start.round(), values.end.round());
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _CanvasSubToolbar extends StatelessWidget {
  const _CanvasSubToolbar({
    super.key,
    required this.currentRatio,
    required this.onClose,
    required this.onCanvasChanged,
  });

  final CanvasAspectRatio currentRatio;
  final VoidCallback onClose;
  final ValueChanged<CanvasAspectRatio> onCanvasChanged;

  String _ratioLabel(AppLocalizations l10n, CanvasAspectRatio ratio) {
    return switch (ratio) {
      CanvasAspectRatio.original => l10n.ratioOriginal,
      CanvasAspectRatio.ratio9x16 => l10n.ratio9x16,
      CanvasAspectRatio.ratio16x9 => l10n.ratio16x9,
      CanvasAspectRatio.ratio1x1 => l10n.ratio1x1,
      CanvasAspectRatio.ratio4x5 => l10n.ratio4x5,
      CanvasAspectRatio.ratio3x4 => l10n.ratio3x4,
    };
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Text(
                l10n.canvasRatioTitle,
                style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
              ),
              const Spacer(),
              IconButton(
                visualDensity: VisualDensity.compact,
                icon: const Icon(Icons.check_circle_rounded, color: WardTheme.accent),
                onPressed: onClose,
              ),
            ],
          ),
          SizedBox(
            height: 42,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: CanvasAspectRatio.values.length,
              separatorBuilder: (_, __) => const SizedBox(width: 8),
              itemBuilder: (context, index) {
                final ratio = CanvasAspectRatio.values[index];
                final selected = ratio == currentRatio;
                return ChoiceChip(
                  label: Text(_ratioLabel(l10n, ratio)),
                  selected: selected,
                  selectedColor: WardTheme.accent,
                  backgroundColor: WardTheme.surfaceElevated,
                  labelStyle: TextStyle(
                    color: selected ? Colors.white : WardTheme.textPrimary,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                  onSelected: (_) => onCanvasChanged(ratio),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
