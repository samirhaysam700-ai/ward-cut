import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/http_update_repository.dart';
import '../domain/app_update_info.dart';
import '../domain/update_repository.dart';

enum UpdateCheckStatus {
  idle,
  checking,
  upToDate,
  available,
  downloading,
  needInstallPermission,
  checkFailed,
  downloadFailed,
}

class UpdateUiState {
  const UpdateUiState({
    this.installedVersion = const InstalledAppVersion(
      versionName: '1.0.0',
      versionCode: 1,
    ),
    this.status = UpdateCheckStatus.idle,
    this.availableUpdate,
    this.downloadProgress = 0.0,
    this.receivedBytes = 0,
    this.totalBytes = 0,
    this.downloadedApkPath,
  });

  final InstalledAppVersion installedVersion;
  final UpdateCheckStatus status;
  final AppUpdateInfo? availableUpdate;
  final double downloadProgress;
  final int receivedBytes;
  final int totalBytes;
  final String? downloadedApkPath;

  int get downloadPercent => (downloadProgress * 100).round().clamp(0, 100);

  UpdateUiState copyWith({
    InstalledAppVersion? installedVersion,
    UpdateCheckStatus? status,
    AppUpdateInfo? availableUpdate,
    bool clearAvailableUpdate = false,
    double? downloadProgress,
    int? receivedBytes,
    int? totalBytes,
    String? downloadedApkPath,
    bool clearDownloadedPath = false,
  }) {
    return UpdateUiState(
      installedVersion: installedVersion ?? this.installedVersion,
      status: status ?? this.status,
      availableUpdate: clearAvailableUpdate
          ? null
          : (availableUpdate ?? this.availableUpdate),
      downloadProgress: downloadProgress ?? this.downloadProgress,
      receivedBytes: receivedBytes ?? this.receivedBytes,
      totalBytes: totalBytes ?? this.totalBytes,
      downloadedApkPath: clearDownloadedPath
          ? null
          : (downloadedApkPath ?? this.downloadedApkPath),
    );
  }
}

final updateRepositoryProvider = Provider<UpdateRepository>((ref) {
  return HttpUpdateRepository();
});

class UpdateController extends Notifier<UpdateUiState> {
  @override
  UpdateUiState build() {
    Future.microtask(_loadInstalledVersion);
    return const UpdateUiState();
  }

  Future<void> _loadInstalledVersion() async {
    final repo = ref.read(updateRepositoryProvider);
    final installed = await repo.getInstalledVersion();
    if (!ref.mounted) return;
    state = state.copyWith(installedVersion: installed);
  }

  /// Checks for updates comparing strictly by integer versionCode.
  Future<UpdateCheckStatus> checkForUpdates() async {
    final repo = ref.read(updateRepositoryProvider);
    state = state.copyWith(
      status: UpdateCheckStatus.checking,
      clearDownloadedPath: true,
    );

    try {
      final installed = await repo.getInstalledVersion();
      final latest = await repo.fetchLatestUpdate();
      if (!ref.mounted) return UpdateCheckStatus.idle;

      if (latest != null &&
          UpdateVersionPolicy.isNewerVersion(
            installedVersionCode: installed.versionCode,
            availableVersionCode: latest.versionCode,
          )) {
        state = state.copyWith(
          installedVersion: installed,
          availableUpdate: latest,
          status: UpdateCheckStatus.available,
        );
        return UpdateCheckStatus.available;
      }

      state = state.copyWith(
        installedVersion: installed,
        clearAvailableUpdate: true,
        status: UpdateCheckStatus.upToDate,
      );
      return UpdateCheckStatus.upToDate;
    } catch (_) {
      if (!ref.mounted) return UpdateCheckStatus.checkFailed;
      state = state.copyWith(status: UpdateCheckStatus.checkFailed);
      return UpdateCheckStatus.checkFailed;
    }
  }

  Future<UpdateCheckStatus> downloadAndInstall() async {
    final update = state.availableUpdate;
    if (update == null) return UpdateCheckStatus.idle;

    final repo = ref.read(updateRepositoryProvider);

    state = state.copyWith(
      status: UpdateCheckStatus.downloading,
      downloadProgress: 0.0,
      receivedBytes: 0,
      totalBytes: update.fileSizeBytes,
    );

    try {
      final apkPath = await repo.downloadUpdatePackage(
        update: update,
        onProgress: (received, total) {
          if (!ref.mounted) return;
          final ratio = total > 0 ? (received / total).clamp(0.0, 1.0) : 0.0;
          state = state.copyWith(
            downloadProgress: ratio,
            receivedBytes: received,
            totalBytes: total,
          );
        },
      );

      if (!ref.mounted) return UpdateCheckStatus.idle;
      state = state.copyWith(
        downloadedApkPath: apkPath,
        downloadProgress: 1.0,
      );

      return await triggerInstall();
    } on UpdateCancelledException {
      if (!ref.mounted) return UpdateCheckStatus.idle;
      state = state.copyWith(
        status: UpdateCheckStatus.available,
        downloadProgress: 0.0,
        receivedBytes: 0,
      );
      return UpdateCheckStatus.idle;
    } catch (_) {
      if (!ref.mounted) return UpdateCheckStatus.downloadFailed;
      state = state.copyWith(
        status: UpdateCheckStatus.downloadFailed,
        downloadProgress: 0.0,
      );
      return UpdateCheckStatus.downloadFailed;
    }
  }

  Future<UpdateCheckStatus> triggerInstall() async {
    final apkPath = state.downloadedApkPath;
    if (apkPath == null) return UpdateCheckStatus.idle;

    final repo = ref.read(updateRepositoryProvider);
    try {
      final result = await repo.installUpdatePackage(apkPath);
      if (!ref.mounted) return UpdateCheckStatus.idle;

      if (result == ApkInstallResult.needPermission) {
        state = state.copyWith(status: UpdateCheckStatus.needInstallPermission);
        return UpdateCheckStatus.needInstallPermission;
      }

      state = state.copyWith(status: UpdateCheckStatus.idle);
      return UpdateCheckStatus.idle;
    } catch (_) {
      if (!ref.mounted) return UpdateCheckStatus.downloadFailed;
      state = state.copyWith(status: UpdateCheckStatus.downloadFailed);
      return UpdateCheckStatus.downloadFailed;
    }
  }

  void cancelDownload() {
    ref.read(updateRepositoryProvider).cancelDownload();
  }
}

final updateControllerProvider =
    NotifierProvider<UpdateController, UpdateUiState>(UpdateController.new);
