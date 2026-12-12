import 'package:flutter/material.dart';

import '../../../../core/theme/ward_theme.dart';
import '../../../../l10n/app_localizations.dart';
import '../../../fonts/presentation/arabic_font_picker_sheet.dart';
import '../../domain/models/ward_project.dart';

class TextOverlayEditResult {
  const TextOverlayEditResult({
    required this.overlay,
    this.deleteRequested = false,
  });

  final TextOverlayItem overlay;
  final bool deleteRequested;
}

class TextOverlayEditorSheet extends StatefulWidget {
  const TextOverlayEditorSheet({
    super.key,
    required this.projectId,
    required this.initialOverlay,
    required this.isExisting,
  });

  final String projectId;
  final TextOverlayItem initialOverlay;
  final bool isExisting;

  static Future<TextOverlayEditResult?> show(
    BuildContext context, {
    required String projectId,
    required TextOverlayItem initialOverlay,
    required bool isExisting,
  }) {
    return showModalBottomSheet<TextOverlayEditResult>(
      context: context,
      isScrollControlled: true,
      builder: (_) => TextOverlayEditorSheet(
        projectId: projectId,
        initialOverlay: initialOverlay,
        isExisting: isExisting,
      ),
    );
  }

  @override
  State<TextOverlayEditorSheet> createState() => _TextOverlayEditorSheetState();
}

class _TextOverlayEditorSheetState extends State<TextOverlayEditorSheet> {
  late TextEditingController _textController;
  late TextOverlayItem _overlay;

  static const _textColors = <int>[
    0xFFFFFFFF,
    0xFFFFD60A,
    0xFFFF2E63,
    0xFF00F5D4,
    0xFF38BDF8,
    0xFF000000,
  ];

  @override
  void initState() {
    super.initState();
    _overlay = widget.initialOverlay;
    _textController = TextEditingController(text: _overlay.text);
  }

  @override
  void dispose() {
    _textController.dispose();
    super.dispose();
  }

  Future<void> _pickFont() async {
    final chosen = await ArabicFontPickerSheet.show(
      context,
      projectId: widget.projectId,
      initialFont: _overlay.font,
    );
    if (chosen != null && mounted) {
      setState(() => _overlay = _overlay.copyWith(font: chosen));
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;

    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(16, 14, 16, 16 + bottomInset),
        child: SingleChildScrollView(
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
              const SizedBox(height: 12),
              Row(
                children: [
                  Text(
                    l10n.toolText,
                    style: Theme.of(context)
                        .textTheme
                        .titleMedium
                        ?.copyWith(fontWeight: FontWeight.w700),
                  ),
                  const Spacer(),
                  if (widget.isExisting)
                    IconButton(
                      icon: const Icon(
                        Icons.delete_outline_rounded,
                        color: Colors.redAccent,
                      ),
                      onPressed: () => Navigator.of(context).pop(
                        TextOverlayEditResult(
                          overlay: _overlay,
                          deleteRequested: true,
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _textController,
                maxLines: 2,
                textDirection: TextDirection.rtl,
                style: TextStyle(
                  fontFamily: _overlay.font.effectiveFlutterFamily,
                  fontWeight: _overlay.font.fontWeight,
                  fontSize: 18,
                ),
                decoration: InputDecoration(
                  hintText: l10n.enterTextHint,
                  filled: true,
                  fillColor: WardTheme.surfaceElevated,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: BorderSide.none,
                  ),
                ),
                onChanged: (v) =>
                    setState(() => _overlay = _overlay.copyWith(text: v)),
              ),
              const SizedBox(height: 12),
              // Font Picker Row
              Material(
                color: WardTheme.surfaceElevated,
                borderRadius: BorderRadius.circular(12),
                child: ListTile(
                  onTap: _pickFont,
                  leading: const Icon(
                    Icons.font_download_rounded,
                    color: WardTheme.accent,
                  ),
                  title: Text(
                    _overlay.font.family,
                    style: TextStyle(
                      fontFamily: _overlay.font.effectiveFlutterFamily,
                      fontWeight: _overlay.font.fontWeight,
                    ),
                  ),
                  subtitle: Text(
                    '${l10n.chooseFontLabel} • ${_overlay.font.weightValue}',
                    style: const TextStyle(
                      fontSize: 11,
                      color: WardTheme.textSecondary,
                    ),
                  ),
                  trailing: const Icon(Icons.chevron_left_rounded),
                ),
              ),
              const SizedBox(height: 12),
              // Font Size Slider
              Row(
                children: [
                  Text(
                    '${l10n.fontSizeLabel}: ${_overlay.fontSize.round()}',
                    style: const TextStyle(
                      fontSize: 12,
                      color: WardTheme.textSecondary,
                    ),
                  ),
                  Expanded(
                    child: Directionality(
                      textDirection: TextDirection.ltr,
                      child: Slider(
                        value: _overlay.fontSize,
                        min: 18,
                        max: 72,
                        activeColor: WardTheme.accent,
                        onChanged: (v) => setState(
                          () => _overlay = _overlay.copyWith(fontSize: v),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              // Text Color Swatches
              Wrap(
                spacing: 10,
                children: _textColors.map((hex) {
                  final sel = _overlay.colorValue == hex;
                  return GestureDetector(
                    onTap: () => setState(
                      () => _overlay = _overlay.copyWith(colorValue: hex),
                    ),
                    child: Container(
                      width: 30,
                      height: 30,
                      decoration: BoxDecoration(
                        color: Color(hex),
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: sel ? WardTheme.accent : WardTheme.border,
                          width: sel ? 3 : 1.5,
                        ),
                      ),
                    ),
                  );
                }).toList(),
              ),
              const SizedBox(height: 16),
              ElevatedButton(
                onPressed: _textController.text.trim().isEmpty
                    ? null
                    : () => Navigator.of(context).pop(
                          TextOverlayEditResult(
                            overlay: _overlay.copyWith(
                              text: _textController.text.trim(),
                            ),
                          ),
                        ),
                child: Text(l10n.applyLabel),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
