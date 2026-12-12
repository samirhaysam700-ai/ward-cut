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
    required this.onSpeedChanged,
    required this.onOpenSpeedRamp,
    required this.onToggleReverse,
    required this.onFreezeFrame,
    required this.onOpenTransition,
    required this.onAddText,
    required this.onOpenCaptions,
    required this.onVolumeChanged,
    required this.onToggleMute,
    required this.onFadeChanged,
    required this.onAddVolumePoint,
    required this.onClearVolumePoints,
    required this.onToggleDucking,
    required this.onDetachAudio,
    required this.onImportMusic,
    required this.onToggleVoiceover,
    required this.onOpenSfxSheet,
  });

  final EditorState state;
  final VoidCallback onAddClip;
  final VoidCallback onSplit;
  final VoidCallback onDuplicate;
  final VoidCallback onDelete;
  final ValueChanged<EditorTool> onSelectTool;
  final void Function(int newStartMs, int newEndMs) onTrimChanged;
  final ValueChanged<CanvasAspectRatio> onCanvasChanged;
  final void Function(double speed, bool preservePitch) onSpeedChanged;
  final VoidCallback onOpenSpeedRamp;
  final VoidCallback onToggleReverse;
  final VoidCallback onFreezeFrame;
  final VoidCallback onOpenTransition;
  final VoidCallback onAddText;
  final VoidCallback onOpenCaptions;
  final ValueChanged<double> onVolumeChanged;
  final VoidCallback onToggleMute;
  final void Function(int? fadeInMs, int? fadeOutMs) onFadeChanged;
  final VoidCallback onAddVolumePoint;
  final VoidCallback onClearVolumePoints;
  final VoidCallback onToggleDucking;
  final VoidCallback onDetachAudio;
  final VoidCallback onImportMusic;
  final VoidCallback onToggleVoiceover;
  final VoidCallback onOpenSfxSheet;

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
            EditorTool.speed => _SpeedSubToolbar(
                key: const ValueKey('speed_bar'),
                clip: state.selectedClip,
                onClose: () => onSelectTool(EditorTool.none),
                onSpeedChanged: onSpeedChanged,
                onOpenSpeedRamp: onOpenSpeedRamp,
                onToggleReverse: onToggleReverse,
                onFreezeFrame: onFreezeFrame,
              ),
            EditorTool.audio => _AudioSubToolbar(
                key: const ValueKey('audio_bar'),
                clip: state.selectedClip,
                isRecordingVoiceover: state.isRecordingVoiceover,
                onClose: () => onSelectTool(EditorTool.none),
                onVolumeChanged: onVolumeChanged,
                onToggleMute: onToggleMute,
                onFadeChanged: onFadeChanged,
                onAddVolumePoint: onAddVolumePoint,
                onClearVolumePoints: onClearVolumePoints,
                onToggleDucking: onToggleDucking,
                onDetachAudio: onDetachAudio,
                onImportMusic: onImportMusic,
                onToggleVoiceover: onToggleVoiceover,
                onOpenSfxSheet: onOpenSfxSheet,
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
                hasTransitionJunction: state.project.primaryClips.length >= 2,
                onAddClip: onAddClip,
                onOpenTrim: () => onSelectTool(EditorTool.trim),
                onSplit: onSplit,
                onOpenSpeed: () => onSelectTool(EditorTool.speed),
                onOpenAudio: () => onSelectTool(EditorTool.audio),
                onOpenTransition: onOpenTransition,
                onAddText: onAddText,
                onOpenCaptions: onOpenCaptions,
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
    required this.hasTransitionJunction,
    required this.onAddClip,
    required this.onOpenTrim,
    required this.onSplit,
    required this.onOpenSpeed,
    required this.onOpenAudio,
    required this.onOpenTransition,
    required this.onAddText,
    required this.onOpenCaptions,
    required this.onOpenCanvas,
    required this.onDuplicate,
    required this.onDelete,
  });

  final bool hasSelection;
  final bool hasTransitionJunction;
  final VoidCallback onAddClip;
  final VoidCallback onOpenTrim;
  final VoidCallback onSplit;
  final VoidCallback onOpenSpeed;
  final VoidCallback onOpenAudio;
  final VoidCallback onOpenTransition;
  final VoidCallback onAddText;
  final VoidCallback onOpenCaptions;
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
            icon: Icons.speed_rounded,
            label: l10n.toolSpeed,
            enabled: hasSelection,
            onTap: onOpenSpeed,
          ),
          _ToolButton(
            icon: Icons.graphic_eq_rounded,
            label: l10n.toolAudio,
            onTap: onOpenAudio,
          ),
          _ToolButton(
            icon: Icons.auto_awesome_motion_rounded,
            label: l10n.toolTransition,
            enabled: hasTransitionJunction,
            onTap: onOpenTransition,
          ),
          _ToolButton(
            icon: Icons.text_fields_rounded,
            label: l10n.toolText,
            onTap: onAddText,
          ),
          _ToolButton(
            icon: Icons.closed_caption_rounded,
            label: l10n.toolCaptions,
            isAccent: true,
            onTap: onOpenCaptions,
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
        padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 4),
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

class _SpeedSubToolbar extends StatefulWidget {
  const _SpeedSubToolbar({
    super.key,
    required this.clip,
    required this.onClose,
    required this.onSpeedChanged,
    required this.onOpenSpeedRamp,
    required this.onToggleReverse,
    required this.onFreezeFrame,
  });

  final ClipItem? clip;
  final VoidCallback onClose;
  final void Function(double speed, bool preservePitch) onSpeedChanged;
  final VoidCallback onOpenSpeedRamp;
  final VoidCallback onToggleReverse;
  final VoidCallback onFreezeFrame;

  @override
  State<_SpeedSubToolbar> createState() => _SpeedSubToolbarState();
}

class _SpeedSubToolbarState extends State<_SpeedSubToolbar> {
  double? _localSpeed;

  @override
  void didUpdateWidget(covariant _SpeedSubToolbar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.clip?.id != widget.clip?.id ||
        oldWidget.clip?.speed != widget.clip?.speed) {
      _localSpeed = null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final clip = widget.clip;
    if (clip == null) {
      return SizedBox(
        height: 74,
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Text(l10n.selectClipFirst),
            IconButton(
              icon: const Icon(Icons.close_rounded),
              onPressed: widget.onClose,
            ),
          ],
        ),
      );
    }

    final currentSpeed = (_localSpeed ?? clip.speed).clamp(0.1, 10.0);
    final presets = [0.5, 1.0, 2.0, 4.0];

    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Text(
                '${l10n.toolSpeed}: ${currentSpeed.toStringAsFixed(1)}x',
                style: const TextStyle(
                  fontWeight: FontWeight.w700,
                  fontSize: 13,
                  color: WardTheme.accent,
                ),
              ),
              const SizedBox(width: 10),
              Text(
                '(${formatPreciseTimecodeMs(clip.effectiveDurationMs)})',
                style: const TextStyle(
                  fontSize: 11,
                  color: WardTheme.textSecondary,
                ),
              ),
              const Spacer(),
              IconButton(
                visualDensity: VisualDensity.compact,
                icon: const Icon(
                  Icons.check_circle_rounded,
                  color: WardTheme.accent,
                ),
                onPressed: widget.onClose,
              ),
            ],
          ),
          if (!clip.isFreezeFrame)
            Directionality(
              textDirection: TextDirection.ltr,
              child: Slider(
                value: currentSpeed,
                min: 0.1,
                max: 10.0,
                divisions: 99,
                activeColor: WardTheme.accent,
                inactiveColor: WardTheme.border,
                onChanged: (v) => setState(() => _localSpeed = v),
                onChangeEnd: (v) =>
                    widget.onSpeedChanged(v, clip.preservePitch),
              ),
            ),
          SizedBox(
            height: 38,
            child: ListView(
              scrollDirection: Axis.horizontal,
              children: [
                if (!clip.isFreezeFrame)
                  Padding(
                    padding: const EdgeInsetsDirectional.only(end: 6),
                    child: ActionChip(
                      avatar: const Icon(
                        Icons.show_chart_rounded,
                        size: 15,
                        color: WardTheme.accent,
                      ),
                      label: Text(l10n.speedRampTitle),
                      backgroundColor: clip.hasSpeedRamp
                          ? WardTheme.accentSoft
                          : WardTheme.surfaceElevated,
                      labelStyle: const TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                      ),
                      onPressed: widget.onOpenSpeedRamp,
                    ),
                  ),
                if (!clip.isFreezeFrame)
                  for (final p in presets)
                    Padding(
                      padding: const EdgeInsetsDirectional.only(end: 6),
                      child: ChoiceChip(
                        label: Text('${p == p.roundToDouble() ? p.toInt() : p}x'),
                        selected: (currentSpeed - p).abs() < 0.05,
                        selectedColor: WardTheme.accent,
                        backgroundColor: WardTheme.surfaceElevated,
                        labelStyle: const TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                        ),
                        onSelected: (_) =>
                            widget.onSpeedChanged(p, clip.preservePitch),
                      ),
                    ),
                if (!clip.isFreezeFrame)
                  Padding(
                    padding: const EdgeInsetsDirectional.only(end: 6),
                    child: FilterChip(
                      label: Text(l10n.preservePitchLabel),
                      selected: clip.preservePitch,
                      selectedColor: WardTheme.accentSoft,
                      backgroundColor: WardTheme.surfaceElevated,
                      labelStyle: const TextStyle(fontSize: 11),
                      onSelected: (val) =>
                          widget.onSpeedChanged(currentSpeed, val),
                    ),
                  ),
                if (!clip.isFreezeFrame)
                  Padding(
                    padding: const EdgeInsetsDirectional.only(end: 6),
                    child: FilterChip(
                      avatar: const Icon(Icons.replay_rounded, size: 15),
                      label: Text(l10n.reverseClipLabel),
                      selected: clip.isReversed,
                      selectedColor: WardTheme.accentSoft,
                      backgroundColor: WardTheme.surfaceElevated,
                      labelStyle: const TextStyle(fontSize: 11),
                      onSelected: (_) => widget.onToggleReverse(),
                    ),
                  ),
                if (!clip.isAudioOnly && !clip.isFreezeFrame)
                  ActionChip(
                    avatar: const Icon(Icons.ac_unit_rounded, size: 15),
                    label: Text(l10n.freezeFrameLabel),
                    backgroundColor: WardTheme.surfaceElevated,
                    labelStyle: const TextStyle(fontSize: 11),
                    onPressed: widget.onFreezeFrame,
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _AudioSubToolbar extends StatefulWidget {
  const _AudioSubToolbar({
    super.key,
    required this.clip,
    required this.isRecordingVoiceover,
    required this.onClose,
    required this.onVolumeChanged,
    required this.onToggleMute,
    required this.onFadeChanged,
    required this.onAddVolumePoint,
    required this.onClearVolumePoints,
    required this.onToggleDucking,
    required this.onDetachAudio,
    required this.onImportMusic,
    required this.onToggleVoiceover,
    required this.onOpenSfxSheet,
  });

  final ClipItem? clip;
  final bool isRecordingVoiceover;
  final VoidCallback onClose;
  final ValueChanged<double> onVolumeChanged;
  final VoidCallback onToggleMute;
  final void Function(int? fadeInMs, int? fadeOutMs) onFadeChanged;
  final VoidCallback onAddVolumePoint;
  final VoidCallback onClearVolumePoints;
  final VoidCallback onToggleDucking;
  final VoidCallback onDetachAudio;
  final VoidCallback onImportMusic;
  final VoidCallback onToggleVoiceover;
  final VoidCallback onOpenSfxSheet;

  @override
  State<_AudioSubToolbar> createState() => _AudioSubToolbarState();
}

class _AudioSubToolbarState extends State<_AudioSubToolbar> {
  double? _localVol;
  double? _localFadeIn;
  double? _localFadeOut;
  bool _showFades = false;

  @override
  void didUpdateWidget(covariant _AudioSubToolbar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.clip?.id != widget.clip?.id ||
        oldWidget.clip?.volume != widget.clip?.volume) {
      _localVol = null;
      _localFadeIn = null;
      _localFadeOut = null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final clip = widget.clip;
    final vol = (_localVol ?? (clip?.isMuted == true ? 0.0 : (clip?.volume ?? 1.0)))
        .clamp(0.0, 2.0);
    final volPct = (vol * 100).round();

    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Text(
                clip != null
                    ? '${l10n.volumeLabel}: $volPct%'
                    : l10n.toolAudio,
                style: const TextStyle(
                  fontWeight: FontWeight.w700,
                  fontSize: 13,
                  color: WardTheme.accent,
                ),
              ),
              const Spacer(),
              if (clip != null)
                IconButton(
                  tooltip: l10n.muteLabel,
                  visualDensity: VisualDensity.compact,
                  onPressed: widget.onToggleMute,
                  icon: Icon(
                    clip.isMuted
                        ? Icons.volume_off_rounded
                        : Icons.volume_up_rounded,
                    color:
                        clip.isMuted ? Colors.redAccent : WardTheme.textPrimary,
                    size: 20,
                  ),
                ),
              IconButton(
                visualDensity: VisualDensity.compact,
                icon: const Icon(
                  Icons.check_circle_rounded,
                  color: WardTheme.accent,
                ),
                onPressed: widget.onClose,
              ),
            ],
          ),
          if (clip != null && !_showFades)
            Directionality(
              textDirection: TextDirection.ltr,
              child: Slider(
                value: vol,
                min: 0.0,
                max: 2.0,
                divisions: 40,
                activeColor: vol > 1.0 ? WardTheme.warning : WardTheme.accent,
                inactiveColor: WardTheme.border,
                onChanged: (v) => setState(() => _localVol = v),
                onChangeEnd: widget.onVolumeChanged,
              ),
            ),
          if (clip != null && _showFades)
            Row(
              children: [
                Expanded(
                  child: Column(
                    children: [
                      Text(
                        '${l10n.fadeInLabel}: ${((_localFadeIn ?? clip.fadeInMs.toDouble()) / 1000).toStringAsFixed(1)}s',
                        style: const TextStyle(
                          fontSize: 10,
                          color: WardTheme.textSecondary,
                        ),
                      ),
                      Directionality(
                        textDirection: TextDirection.ltr,
                        child: Slider(
                          value: (_localFadeIn ?? clip.fadeInMs.toDouble())
                              .clamp(0.0, 3000.0),
                          min: 0,
                          max: 3000,
                          activeColor: WardTheme.accent,
                          onChanged: (v) => setState(() => _localFadeIn = v),
                          onChangeEnd: (v) =>
                              widget.onFadeChanged(v.round(), null),
                        ),
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: Column(
                    children: [
                      Text(
                        '${l10n.fadeOutLabel}: ${((_localFadeOut ?? clip.fadeOutMs.toDouble()) / 1000).toStringAsFixed(1)}s',
                        style: const TextStyle(
                          fontSize: 10,
                          color: WardTheme.textSecondary,
                        ),
                      ),
                      Directionality(
                        textDirection: TextDirection.ltr,
                        child: Slider(
                          value: (_localFadeOut ?? clip.fadeOutMs.toDouble())
                              .clamp(0.0, 3000.0),
                          min: 0,
                          max: 3000,
                          activeColor: WardTheme.accent,
                          onChanged: (v) => setState(() => _localFadeOut = v),
                          onChangeEnd: (v) =>
                              widget.onFadeChanged(null, v.round()),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          SizedBox(
            height: 38,
            child: ListView(
              scrollDirection: Axis.horizontal,
              children: [
                Padding(
                  padding: const EdgeInsetsDirectional.only(end: 6),
                  child: ActionChip(
                    avatar: Icon(
                      widget.isRecordingVoiceover
                          ? Icons.stop_circle_rounded
                          : Icons.mic_rounded,
                      size: 16,
                      color: widget.isRecordingVoiceover
                          ? Colors.redAccent
                          : WardTheme.accent,
                    ),
                    label: Text(
                      widget.isRecordingVoiceover
                          ? l10n.stopVoiceoverLabel
                          : l10n.recordVoiceoverLabel,
                    ),
                    backgroundColor: widget.isRecordingVoiceover
                        ? Colors.redAccent.withValues(alpha: 0.22)
                        : WardTheme.surfaceElevated,
                    labelStyle: const TextStyle(fontSize: 11),
                    onPressed: widget.onToggleVoiceover,
                  ),
                ),
                Padding(
                  padding: const EdgeInsetsDirectional.only(end: 6),
                  child: ActionChip(
                    avatar: const Icon(Icons.auto_awesome_rounded, size: 15),
                    label: Text(l10n.soundEffectsLabel),
                    backgroundColor: WardTheme.surfaceElevated,
                    labelStyle: const TextStyle(fontSize: 11),
                    onPressed: widget.onOpenSfxSheet,
                  ),
                ),
                Padding(
                  padding: const EdgeInsetsDirectional.only(end: 6),
                  child: ActionChip(
                    avatar: const Icon(Icons.library_music_rounded, size: 15),
                    label: Text(l10n.importMusicLabel),
                    backgroundColor: WardTheme.surfaceElevated,
                    labelStyle: const TextStyle(fontSize: 11),
                    onPressed: widget.onImportMusic,
                  ),
                ),
                if (clip != null) ...[
                  Padding(
                    padding: const EdgeInsetsDirectional.only(end: 6),
                    child: FilterChip(
                      label: Text(l10n.fadeToggleLabel),
                      selected: _showFades,
                      selectedColor: WardTheme.accentSoft,
                      backgroundColor: WardTheme.surfaceElevated,
                      labelStyle: const TextStyle(fontSize: 11),
                      onSelected: (v) => setState(() => _showFades = v),
                    ),
                  ),
                  if (!clip.isAudioOnly && clip.hasAudio)
                    Padding(
                      padding: const EdgeInsetsDirectional.only(end: 6),
                      child: ActionChip(
                        avatar: const Icon(Icons.call_split_rounded, size: 15),
                        label: Text(l10n.detachAudioLabel),
                        backgroundColor: WardTheme.surfaceElevated,
                        labelStyle: const TextStyle(fontSize: 11),
                        onPressed: widget.onDetachAudio,
                      ),
                    ),
                  Padding(
                    padding: const EdgeInsetsDirectional.only(end: 6),
                    child: ActionChip(
                      avatar: const Icon(Icons.timeline_rounded, size: 15),
                      label: Text(
                        '${l10n.addVolumePointLabel}${clip.volumePoints.isNotEmpty ? ' (${clip.volumePoints.length})' : ''}',
                      ),
                      backgroundColor: WardTheme.surfaceElevated,
                      labelStyle: const TextStyle(fontSize: 11),
                      onPressed: widget.onAddVolumePoint,
                    ),
                  ),
                  if (clip.volumePoints.isNotEmpty)
                    Padding(
                      padding: const EdgeInsetsDirectional.only(end: 6),
                      child: ActionChip(
                        label: Text(l10n.clearPointsLabel),
                        backgroundColor: WardTheme.surfaceElevated,
                        labelStyle: const TextStyle(
                          fontSize: 11,
                          color: Colors.redAccent,
                        ),
                        onPressed: widget.onClearVolumePoints,
                      ),
                    ),
                  FilterChip(
                    label: Text(l10n.duckingLabel),
                    selected: clip.duckingEnabled,
                    selectedColor: WardTheme.accentSoft,
                    backgroundColor: WardTheme.surfaceElevated,
                    labelStyle: const TextStyle(fontSize: 11),
                    onSelected: (_) => widget.onToggleDucking(),
                  ),
                ],
              ],
            ),
          ),
        ],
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
    final curStart =
        (_startMs ?? clip.trimStartMs.toDouble()).clamp(0.0, maxDur);
    final curEnd =
        (_endMs ?? clip.trimEndMs.toDouble()).clamp(curStart, maxDur);

    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 8, 14, 10),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Text(
                '${l10n.trimStart}: ${formatPreciseTimecodeMs(curStart.round())}',
                style: const TextStyle(
                  fontSize: 11,
                  color: WardTheme.textSecondary,
                ),
              ),
              const Spacer(),
              Text(
                '${l10n.trimEnd}: ${formatPreciseTimecodeMs(curEnd.round())}',
                style: const TextStyle(
                  fontSize: 11,
                  color: WardTheme.textSecondary,
                ),
              ),
              const SizedBox(width: 10),
              IconButton(
                visualDensity: VisualDensity.compact,
                icon: const Icon(
                  Icons.check_circle_rounded,
                  color: WardTheme.accent,
                ),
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
                icon: const Icon(
                  Icons.check_circle_rounded,
                  color: WardTheme.accent,
                ),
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
