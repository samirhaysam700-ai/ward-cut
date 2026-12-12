import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/providers/app_providers.dart';
import '../../../core/theme/ward_theme.dart';
import '../../../l10n/app_localizations.dart';
import '../../editor/domain/models/ward_project.dart';
import '../data/export_service.dart';

class ExportProgressScreen extends ConsumerStatefulWidget {
  const ExportProgressScreen({
    super.key,
    required this.project,
    required this.settings,
  });

  final WardProject project;
  final ExportSettings settings;

  @override
  ConsumerState<ExportProgressScreen> createState() =>
      _ExportProgressScreenState();
}

class _ExportProgressScreenState extends ConsumerState<ExportProgressScreen> {
  ExportProgressState _progressState =
      const ExportProgressState(phase: ExportPhase.running, progress: 0.0);
  bool _savedToGallery = false;
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_started) {
      _started = true;
      _runExport();
    }
  }

  Future<void> _runExport() async {
    final l10n = AppLocalizations.of(context);
    final service = ref.read(exportServiceProvider);
    await service.exportProject(
      project: widget.project,
      settings: widget.settings,
      notificationTitle: l10n.exportNotificationTitle,
      notificationProgressText: l10n.exportNotificationProgress,
      onProgress: (nextState) {
        if (!mounted) return;
        setState(() => _progressState = nextState);
      },
    );
  }

  Future<void> _cancel() async {
    await ref.read(exportServiceProvider).cancelExport();
  }

  Future<void> _saveToGallery() async {
    final path = _progressState.outputPath;
    if (path == null) return;
    final l10n = AppLocalizations.of(context);
    try {
      await ref.read(exportServiceProvider).saveToGallery(path);
      if (!mounted) return;
      setState(() => _savedToGallery = true);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(l10n.savedToGallery)),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.toString())),
      );
    }
  }

  Future<void> _share() async {
    final path = _progressState.outputPath;
    if (path == null) return;
    await ref.read(exportServiceProvider).shareVideo(
          path,
          title: widget.project.name,
        );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final phase = _progressState.phase;

    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.exportButton),
        automaticallyImplyLeading: phase != ExportPhase.running,
      ),
      body: Padding(
        padding: const EdgeInsets.all(24),
        child: Center(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (phase == ExportPhase.running) ...[
                Center(
                  child: SizedBox(
                    width: 148,
                    height: 148,
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        CircularProgressIndicator(
                          value: _progressState.progress > 0
                              ? _progressState.progress
                              : null,
                          strokeWidth: 8,
                          color: WardTheme.accent,
                          backgroundColor: WardTheme.surfaceElevated,
                        ),
                        Center(
                          child: Text(
                            '${_progressState.percent}%',
                            style: Theme.of(context)
                                .textTheme
                                .headlineMedium
                                ?.copyWith(fontWeight: FontWeight.w800),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 28),
                Text(
                  l10n.exportingTitle,
                  textAlign: TextAlign.center,
                  style: Theme.of(context)
                      .textTheme
                      .titleLarge
                      ?.copyWith(fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 8),
                Text(
                  l10n.exportingSubtitle,
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: WardTheme.textSecondary),
                ),
                const SizedBox(height: 32),
                OutlinedButton.icon(
                  onPressed: _cancel,
                  icon: const Icon(Icons.close_rounded, color: Colors.redAccent),
                  label: Text(
                    l10n.cancelExport,
                    style: const TextStyle(color: Colors.redAccent),
                  ),
                ),
              ] else if (phase == ExportPhase.completed) ...[
                const Icon(
                  Icons.check_circle_rounded,
                  size: 84,
                  color: WardTheme.success,
                ),
                const SizedBox(height: 18),
                Text(
                  l10n.exportCompleted,
                  textAlign: TextAlign.center,
                  style: Theme.of(context)
                      .textTheme
                      .titleLarge
                      ?.copyWith(fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 28),
                ElevatedButton.icon(
                  onPressed: _savedToGallery ? null : _saveToGallery,
                  icon: Icon(
                    _savedToGallery
                        ? Icons.check_rounded
                        : Icons.save_alt_rounded,
                  ),
                  label: Text(
                    _savedToGallery ? l10n.savedToGallery : l10n.saveToGallery,
                  ),
                ),
                const SizedBox(height: 12),
                OutlinedButton.icon(
                  onPressed: _share,
                  icon: const Icon(Icons.share_rounded),
                  label: Text(l10n.shareVideo),
                ),
                const SizedBox(height: 12),
                TextButton(
                  onPressed: () => Navigator.of(context).pop(),
                  child: Text(l10n.backToEditor),
                ),
              ] else if (phase == ExportPhase.cancelled) ...[
                const Icon(
                  Icons.cancel_outlined,
                  size: 76,
                  color: WardTheme.warning,
                ),
                const SizedBox(height: 16),
                Text(
                  l10n.exportCancelled,
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                const SizedBox(height: 24),
                ElevatedButton(
                  onPressed: () => Navigator.of(context).pop(),
                  child: Text(l10n.backToEditor),
                ),
              ] else ...[
                const Icon(
                  Icons.error_outline_rounded,
                  size: 76,
                  color: Colors.redAccent,
                ),
                const SizedBox(height: 16),
                Text(
                  l10n.exportFailed,
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                if (_progressState.errorMessage != null) ...[
                  const SizedBox(height: 10),
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: WardTheme.surface,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Text(
                      _progressState.errorMessage!,
                      maxLines: 6,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 11,
                        color: WardTheme.textSecondary,
                      ),
                    ),
                  ),
                ],
                const SizedBox(height: 24),
                ElevatedButton(
                  onPressed: () => Navigator.of(context).pop(),
                  child: Text(l10n.backToEditor),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
