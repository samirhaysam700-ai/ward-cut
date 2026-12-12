import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/ward_theme.dart';
import '../../../l10n/app_localizations.dart';
import '../domain/app_update_info.dart';
import 'settings_controller.dart';

class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  Future<void> _onCheckUpdatesPressed(
    BuildContext context,
    WidgetRef ref,
  ) async {
    final l10n = AppLocalizations.of(context);
    final controller = ref.read(updateControllerProvider.notifier);
    final result = await controller.checkForUpdates();
    if (!context.mounted) return;

    switch (result) {
      case UpdateCheckStatus.upToDate:
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(l10n.appUpToDate)),
        );
      case UpdateCheckStatus.available:
        final update = ref.read(updateControllerProvider).availableUpdate;
        if (update != null) {
          await _showUpdateAvailableDialog(context, ref, update);
        }
      case UpdateCheckStatus.checkFailed:
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(l10n.updateCheckError)),
        );
      default:
        break;
    }
  }

  Future<void> _showUpdateAvailableDialog(
    BuildContext context,
    WidgetRef ref,
    AppUpdateInfo update,
  ) async {
    final l10n = AppLocalizations.of(context);
    final shouldUpdate = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Row(
          children: [
            const Icon(Icons.system_update_rounded, color: WardTheme.accent),
            const SizedBox(width: 10),
            Expanded(child: Text(l10n.updateAvailableTitle)),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                color: WardTheme.surfaceElevated,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    '${l10n.newVersionLabel}: ${update.displayLabel}',
                    style: const TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 13,
                    ),
                  ),
                  if (update.fileSizeBytes > 0) ...[
                    const SizedBox(width: 8),
                    Text(
                      '• ${update.formattedSizeMb}',
                      style: const TextStyle(
                        color: WardTheme.textSecondary,
                        fontSize: 12,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 14),
            Text(
              l10n.updateNotesLabel,
              style: const TextStyle(
                fontWeight: FontWeight.w700,
                fontSize: 13,
                color: WardTheme.textSecondary,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              update.releaseNotes.isNotEmpty
                  ? update.releaseNotes
                  : l10n.defaultUpdateNotes,
              style: const TextStyle(fontSize: 13, height: 1.5),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(l10n.updateLater),
          ),
          ElevatedButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(l10n.updateNow),
          ),
        ],
      ),
    );

    if (shouldUpdate == true && context.mounted) {
      await _showDownloadAndInstallDialog(context, ref);
    }
  }

  Future<void> _showDownloadAndInstallDialog(
    BuildContext context,
    WidgetRef ref,
  ) async {
    final l10n = AppLocalizations.of(context);
    final controller = ref.read(updateControllerProvider.notifier);

    // Kick off download while displaying live progress dialog
    final downloadFuture = controller.downloadAndInstall();

    var dialogOpen = true;
    final dialogFuture = showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => const _UpdateDownloadDialog(),
    ).whenComplete(() => dialogOpen = false);

    final result = await downloadFuture;
    if (dialogOpen && context.mounted) {
      Navigator.of(context, rootNavigator: true).pop();
    }
    await dialogFuture;

    if (!context.mounted) return;

    if (result == UpdateCheckStatus.needInstallPermission) {
      await _showInstallPermissionDialog(context, ref);
    } else if (result == UpdateCheckStatus.downloadFailed) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(l10n.updateDownloadError)),
      );
    }
  }

  Future<void> _showInstallPermissionDialog(
    BuildContext context,
    WidgetRef ref,
  ) async {
    final l10n = AppLocalizations.of(context);
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(l10n.installPermissionTitle),
        content: Text(
          l10n.installPermissionMessage,
          style: const TextStyle(height: 1.5),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: Text(l10n.cancel),
          ),
          ElevatedButton(
            onPressed: () async {
              Navigator.of(ctx).pop();
              final status = await ref
                  .read(updateControllerProvider.notifier)
                  .triggerInstall();
              if (status == UpdateCheckStatus.needInstallPermission &&
                  context.mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(content: Text(l10n.installPermissionMessage)),
                );
              }
            },
            child: Text(l10n.installUpdateNow),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final state = ref.watch(updateControllerProvider);
    final isBusy = state.status == UpdateCheckStatus.checking ||
        state.status == UpdateCheckStatus.downloading;

    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.settingsTitle),
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Card(
            margin: EdgeInsets.zero,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
              child: Row(
                children: [
                  Container(
                    width: 42,
                    height: 42,
                    decoration: BoxDecoration(
                      color: WardTheme.accentSoft,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: const Icon(
                      Icons.info_outline_rounded,
                      color: WardTheme.accent,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          l10n.appVersionLabel,
                          style: Theme.of(context)
                              .textTheme
                              .titleSmall
                              ?.copyWith(fontWeight: FontWeight.w700),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          state.installedVersion.displayLabel,
                          style: const TextStyle(
                            color: WardTheme.textSecondary,
                            fontSize: 13,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  ElevatedButton(
                    style: ElevatedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 10,
                      ),
                    ),
                    onPressed: isBusy
                        ? null
                        : () => _onCheckUpdatesPressed(context, ref),
                    child: state.status == UpdateCheckStatus.checking
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.white,
                            ),
                          )
                        : Text(l10n.checkForUpdates),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _UpdateDownloadDialog extends ConsumerWidget {
  const _UpdateDownloadDialog();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final state = ref.watch(updateControllerProvider);

    final receivedMb =
        (state.receivedBytes / (1024 * 1024)).toStringAsFixed(1);
    final totalMb = state.totalBytes > 0
        ? (state.totalBytes / (1024 * 1024)).toStringAsFixed(1)
        : null;

    return PopScope(
      canPop: false,
      child: AlertDialog(
        title: Text(l10n.downloadingUpdate),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: LinearProgressIndicator(
                minHeight: 8,
                value: state.downloadProgress > 0
                    ? state.downloadProgress
                    : null,
                color: WardTheme.accent,
                backgroundColor: WardTheme.surfaceElevated,
              ),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Text(
                  '${state.downloadPercent}%',
                  style: const TextStyle(
                    fontWeight: FontWeight.w700,
                    color: WardTheme.accent,
                  ),
                ),
                const Spacer(),
                Text(
                  totalMb != null ? '$receivedMb / $totalMb MB' : '$receivedMb MB',
                  style: const TextStyle(
                    color: WardTheme.textSecondary,
                    fontSize: 12,
                  ),
                ),
              ],
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () {
              ref.read(updateControllerProvider.notifier).cancelDownload();
            },
            child: Text(
              l10n.cancel,
              style: const TextStyle(color: Colors.redAccent),
            ),
          ),
        ],
      ),
    );
  }
}
