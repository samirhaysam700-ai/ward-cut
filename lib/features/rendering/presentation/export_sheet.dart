import 'package:flutter/material.dart';

import '../../../core/theme/ward_theme.dart';
import '../../../l10n/app_localizations.dart';
import '../../editor/domain/models/ward_project.dart';

class ExportSettingsSheet extends StatefulWidget {
  const ExportSettingsSheet({super.key});

  static Future<ExportSettings?> show(BuildContext context) {
    return showModalBottomSheet<ExportSettings>(
      context: context,
      isScrollControlled: true,
      builder: (_) => const ExportSettingsSheet(),
    );
  }

  @override
  State<ExportSettingsSheet> createState() => _ExportSettingsSheetState();
}

class _ExportSettingsSheetState extends State<ExportSettingsSheet> {
  ExportSettings _settings = const ExportSettings();

  String _bitrateLabel(AppLocalizations l10n, ExportBitratePreset preset) {
    return switch (preset) {
      ExportBitratePreset.low => l10n.bitrateLow,
      ExportBitratePreset.medium => l10n.bitrateMedium,
      ExportBitratePreset.high => l10n.bitrateHigh,
      ExportBitratePreset.ultra => l10n.bitrateUltra,
    };
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final mbps = (_settings.videoBitrateKbps / 1000.0).toStringAsFixed(1);

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 14, 20, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: WardTheme.border,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            const SizedBox(height: 16),
            Text(
              l10n.exportSettingsTitle,
              style: Theme.of(context)
                  .textTheme
                  .titleMedium
                  ?.copyWith(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 16),
            Text(
              l10n.resolutionLabel,
              style: const TextStyle(
                color: WardTheme.textSecondary,
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              children: ExportResolution.values.map((res) {
                final selected = _settings.resolution == res;
                return ChoiceChip(
                  label: Text(res.label),
                  selected: selected,
                  selectedColor: WardTheme.accent,
                  backgroundColor: WardTheme.surfaceElevated,
                  labelStyle: TextStyle(
                    color: selected ? Colors.white : WardTheme.textPrimary,
                    fontWeight: FontWeight.w600,
                  ),
                  onSelected: (_) => setState(
                    () => _settings = _settings.copyWith(resolution: res),
                  ),
                );
              }).toList(),
            ),
            const SizedBox(height: 16),
            Text(
              l10n.fpsLabel,
              style: const TextStyle(
                color: WardTheme.textSecondary,
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              children: [24, 30, 60].map((fps) {
                final selected = _settings.fps == fps;
                return ChoiceChip(
                  label: Text('$fps fps'),
                  selected: selected,
                  selectedColor: WardTheme.accent,
                  backgroundColor: WardTheme.surfaceElevated,
                  labelStyle: TextStyle(
                    color: selected ? Colors.white : WardTheme.textPrimary,
                    fontWeight: FontWeight.w600,
                  ),
                  onSelected: (_) => setState(
                    () => _settings = _settings.copyWith(fps: fps),
                  ),
                );
              }).toList(),
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                Text(
                  l10n.bitrateLabel,
                  style: const TextStyle(
                    color: WardTheme.textSecondary,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const Spacer(),
                Text(
                  '$mbps Mbps',
                  style: const TextStyle(
                    color: WardTheme.accent,
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: ExportBitratePreset.values.map((preset) {
                final selected = _settings.bitratePreset == preset;
                return ChoiceChip(
                  label: Text(_bitrateLabel(l10n, preset)),
                  selected: selected,
                  selectedColor: WardTheme.accent,
                  backgroundColor: WardTheme.surfaceElevated,
                  labelStyle: TextStyle(
                    color: selected ? Colors.white : WardTheme.textPrimary,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                  onSelected: (_) => setState(
                    () => _settings = _settings.copyWith(bitratePreset: preset),
                  ),
                );
              }).toList(),
            ),
            const SizedBox(height: 12),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              activeThumbColor: WardTheme.accent,
              title: Text(
                l10n.watermarkOption,
                style: const TextStyle(fontSize: 13),
              ),
              value: _settings.includeWatermark,
              onChanged: (val) => setState(
                () => _settings = _settings.copyWith(includeWatermark: val),
              ),
            ),
            const SizedBox(height: 14),
            ElevatedButton.icon(
              onPressed: () => Navigator.of(context).pop(_settings),
              icon: const Icon(Icons.file_upload_outlined),
              label: Text(l10n.startExport),
            ),
          ],
        ),
      ),
    );
  }
}
