import 'app_update_info.dart';

abstract interface class UpdateRepository {
  Future<InstalledAppVersion> getInstalledVersion();

  Future<AppUpdateInfo?> fetchLatestUpdate();

  Future<String> downloadUpdatePackage({
    required AppUpdateInfo update,
    required void Function(int receivedBytes, int totalBytes) onProgress,
  });

  void cancelDownload();

  Future<ApkInstallResult> installUpdatePackage(String apkFilePath);
}
