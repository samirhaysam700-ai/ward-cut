import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/ward_theme.dart';
import '../../../l10n/app_localizations.dart';
import 'settings_controller.dart';

class SettingsScreen extends ConsumerStatefulWidget {
  const SettingsScreen({super.key});

  @override
  ConsumerState<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends ConsumerState<SettingsScreen> {
  final _repoController = TextEditingController();
  final _tokenController = TextEditingController();
  bool _syncedControllers = false;
  bool _obscureToken = true;

  @override
  void dispose() {
    _repoController.dispose();
    _tokenController.dispose();
    super.dispose();
  }

  Future<void> _saveRepoConfig() async {
    final l10n = AppLocalizations.of(context);
    await ref.read(updateControllerProvider.notifier).updateConfig(
          repo: _repoController.text.trim(),
          token: _tokenController.text.trim(),
        );
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(l10n.settingsSaved)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final state = ref.watch(updateControllerProvider);
    final controller = ref.read(updateControllerProvider.notifier);

    if (state.initialized && !_syncedControllers) {
      _syncedControllers = true;
      _repoController.text = state.config.repo;
      _tokenController.text = state.config.token;
    }

    final release = state.latestRelease;

    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.settingsTitle),
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          // Updates Card
          Card(
            margin: EdgeInsets.zero,
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Container(
                        width: 40,
                        height: 40,
                        decoration: BoxDecoration(
                          color: WardTheme.accentSoft,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: const Icon(
                          Icons.system_update_rounded,
                          color: WardTheme.accent,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              l10n.updatesSectionTitle,
                              style: Theme.of(context)
                                  .textTheme
                                  .titleMedium
                                  ?.copyWith(fontWeight: FontWeight.w700),
                            ),
                            Text(
                              '${l10n.currentVersionLabel}: ${state.versionInfo.display}',
                              style: const TextStyle(
                                color: WardTheme.textSecondary,
                                fontSize: 12,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    activeThumbColor: WardTheme.accent,
                    title: Text(
                      l10n.autoCheckUpdatesLabel,
                      style: const TextStyle(fontSize: 14),
                    ),
                    value: state.config.autoCheck,
                    onChanged: (val) => controller.updateConfig(autoCheck: val),
                  ),
                  const Divider(color: WardTheme.border, height: 20),

                  // Status Banner / Release Info
                  if (state.status == UpdateStatus.checking)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      child: Row(
                        children: [
                          const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: WardTheme.accent,
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(child: Text(l10n.checkingForUpdates)),
                        ],
                      ),
                    )
                  else if (state.status == UpdateStatus.upToDate)
                    _StatusBox(
                      icon: Icons.check_circle_rounded,
                      color: WardTheme.success,
                      text: l10n.appUpToDate,
                    )
                  else if (state.status == UpdateStatus.notFound)
                    _StatusBox(
                      icon: Icons.info_outline_rounded,
                      color: WardTheme.warning,
                      text: l10n.noReleaseFound,
                    )
                  else if (state.status == UpdateStatus.error)
                    _StatusBox(
                      icon: Icons.error_outline_rounded,
                      color: Colors.redAccent,
                      text:
                          '${l10n.updateCheckFailed}${state.errorMessage != null ? '\n${state.errorMessage}' : ''}',
                    )
                  else if (state.hasUpdate && release != null) ...[
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: WardTheme.surfaceElevated,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                          color: WardTheme.accent.withValues(alpha: 0.6),
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Row(
                            children: [
                              const Icon(
                                Icons.new_releases_rounded,
                                color: WardTheme.accent,
                                size: 20,
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  '${l10n.updateAvailableTitle} (${release.tagName})',
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w700,
                                    color: WardTheme.textPrimary,
                                  ),
                                ),
                              ),
                              Text(
                                release.formattedSizeMb,
                                style: const TextStyle(
                                  fontSize: 12,
                                  color: WardTheme.textSecondary,
                                ),
                              ),
                            ],
                          ),
                          if (release.notes.isNotEmpty) ...[
                            const SizedBox(height: 8),
                            Text(
                              release.notes,
                              style: const TextStyle(
                                fontSize: 12,
                                color: WardTheme.textSecondary,
                              ),
                            ),
                          ],
                          if (state.status == UpdateStatus.downloading) ...[
                            const SizedBox(height: 12),
                            LinearProgressIndicator(
                              value: state.downloadProgress > 0
                                  ? state.downloadProgress
                                  : null,
                              color: WardTheme.accent,
                              backgroundColor: WardTheme.border,
                              borderRadius: BorderRadius.circular(6),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              '${l10n.downloadingUpdate} ${(state.downloadProgress * 100).round()}% '
                              '(${(state.downloadedBytes / (1024 * 1024)).toStringAsFixed(1)} MB)',
                              style: const TextStyle(
                                fontSize: 12,
                                color: WardTheme.textSecondary,
                              ),
                            ),
                          ],
                          if (state.status == UpdateStatus.needPermission) ...[
                            const SizedBox(height: 10),
                            Text(
                              l10n.installPermissionNeeded,
                              style: const TextStyle(
                                fontSize: 12,
                                color: WardTheme.warning,
                              ),
                            ),
                          ],
                          const SizedBox(height: 12),
                          ElevatedButton.icon(
                            onPressed: state.status == UpdateStatus.downloading
                                ? null
                                : controller.downloadAndInstall,
                            icon: const Icon(Icons.download_rounded),
                            label: Text(l10n.downloadAndInstall),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),
                  ],

                  const SizedBox(height: 6),
                  OutlinedButton.icon(
                    onPressed: state.status == UpdateStatus.checking ||
                            state.status == UpdateStatus.downloading
                        ? null
                        : () => controller.checkForUpdates(),
                    icon: const Icon(Icons.refresh_rounded),
                    label: Text(l10n.checkForUpdatesNow),
                  ),
                ],
              ),
            ),
          ),

          const SizedBox(height: 16),

          // GitHub Repository Config Card
          Card(
            margin: EdgeInsets.zero,
            child: ExpansionTile(
              shape: const Border(),
              leading: const Icon(Icons.code_rounded, color: WardTheme.accent),
              title: Text(
                l10n.githubRepoSettings,
                style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14),
              ),
              childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
              children: [
                TextField(
                  controller: _repoController,
                  textDirection: TextDirection.ltr,
                  decoration: InputDecoration(
                    labelText: l10n.githubRepoLabel,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _tokenController,
                  obscureText: _obscureToken,
                  textDirection: TextDirection.ltr,
                  decoration: InputDecoration(
                    labelText: l10n.githubTokenLabel,
                    hintText: l10n.githubTokenHint,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                    suffixIcon: IconButton(
                      icon: Icon(
                        _obscureToken
                            ? Icons.visibility_rounded
                            : Icons.visibility_off_rounded,
                      ),
                      onPressed: () =>
                          setState(() => _obscureToken = !_obscureToken),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton(
                    onPressed: _saveRepoConfig,
                    child: Text(l10n.save),
                  ),
                ),
              ],
            ),
          ),

          const SizedBox(height: 16),

          // About Card
          Card(
            margin: EdgeInsets.zero,
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    l10n.aboutSectionTitle,
                    style: Theme.of(context)
                        .textTheme
                        .titleSmall
                        ?.copyWith(fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    l10n.aboutSigningNote,
                    style: const TextStyle(
                      color: WardTheme.textSecondary,
                      fontSize: 13,
                    ),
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

class _StatusBox extends StatelessWidget {
  const _StatusBox({
    required this.icon,
    required this.color,
    required this.text,
  });

  final IconData icon;
  final Color color;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color.withValues(alpha: 0.4)),
      ),
      child: Row(
        children: [
          Icon(icon, color: color, size: 20),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              text,
              style: TextStyle(color: color, fontSize: 12),
            ),
          ),
        ],
      ),
    );
  }
}
