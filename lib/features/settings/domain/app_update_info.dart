class InstalledAppVersion {
  const InstalledAppVersion({
    required this.versionName,
    required this.versionCode,
  });

  final String versionName;
  final int versionCode;

  String get displayLabel => '$versionName ($versionCode)';
}

class AppUpdateInfo {
  const AppUpdateInfo({
    required this.versionName,
    required this.versionCode,
    required this.releaseNotes,
    required this.downloadUrl,
    required this.fileName,
    required this.fileSizeBytes,
  });

  final String versionName;
  final int versionCode;
  final String releaseNotes;
  final String downloadUrl;
  final String fileName;
  final int fileSizeBytes;

  String get displayLabel => '$versionName ($versionCode)';

  String get formattedSizeMb =>
      '${(fileSizeBytes / (1024 * 1024)).toStringAsFixed(1)} MB';
}

enum ApkInstallResult {
  launched,
  needPermission,
}

class UpdateCancelledException implements Exception {
  const UpdateCancelledException();
}

class UpdateCheckException implements Exception {
  const UpdateCheckException();
}

class UpdateDownloadException implements Exception {
  const UpdateDownloadException();
}

class UpdateVersionPolicy {
  /// Compares versions strictly by integer [versionCode], never by text.
  static bool isNewerVersion({
    required int installedVersionCode,
    required int availableVersionCode,
  }) {
    return availableVersionCode > installedVersionCode;
  }
}
