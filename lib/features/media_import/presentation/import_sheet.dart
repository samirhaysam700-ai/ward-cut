import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../../../core/theme/ward_theme.dart';
import '../../../l10n/app_localizations.dart';

class ImportMediaSheet extends StatelessWidget {
  const ImportMediaSheet({super.key});

  static Future<String?> show(BuildContext context) {
    return showModalBottomSheet<String>(
      context: context,
      builder: (_) => const ImportMediaSheet(),
    );
  }

  Future<void> _pickFromGallery(BuildContext context) async {
    final picker = ImagePicker();
    final xfile = await picker.pickVideo(source: ImageSource.gallery);
    if (context.mounted) {
      Navigator.of(context).pop(xfile?.path);
    }
  }

  Future<void> _pickFromFiles(BuildContext context) async {
    final result = await FilePicker.platform.pickFiles(
      type: FileType.video,
      allowMultiple: false,
    );
    final path = result?.files.single.path;
    if (context.mounted) {
      Navigator.of(context).pop(path);
    }
  }

  Future<void> _recordCamera(BuildContext context) async {
    final picker = ImagePicker();
    final xfile = await picker.pickVideo(source: ImageSource.camera);
    if (context.mounted) {
      Navigator.of(context).pop(xfile?.path);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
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
              l10n.importVideo,
              style: Theme.of(context)
                  .textTheme
                  .titleMedium
                  ?.copyWith(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 16),
            _ImportOptionTile(
              icon: Icons.photo_library_rounded,
              title: l10n.importFromGallery,
              onTap: () => _pickFromGallery(context),
            ),
            const SizedBox(height: 10),
            _ImportOptionTile(
              icon: Icons.folder_open_rounded,
              title: l10n.importFromFiles,
              onTap: () => _pickFromFiles(context),
            ),
            const SizedBox(height: 10),
            _ImportOptionTile(
              icon: Icons.videocam_rounded,
              title: l10n.recordWithCamera,
              onTap: () => _recordCamera(context),
            ),
          ],
        ),
      ),
    );
  }
}

class _ImportOptionTile extends StatelessWidget {
  const _ImportOptionTile({
    required this.icon,
    required this.title,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: WardTheme.surfaceElevated,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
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
                child: Icon(icon, color: WardTheme.accent),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Text(
                  title,
                  style: Theme.of(context)
                      .textTheme
                      .titleSmall
                      ?.copyWith(fontWeight: FontWeight.w600),
                ),
              ),
              const Icon(
                Icons.chevron_left_rounded,
                color: WardTheme.textSecondary,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
