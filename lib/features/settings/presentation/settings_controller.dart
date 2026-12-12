import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/github_update_service.dart';
import '../domain/github_release.dart';

enum UpdateStatus {
  idle,
  checking,
  upToDate,
  available,
  downloading,
  readyToInstall,
  needPermission,
  notFound,
  error,
}

class UpdateState {
  const UpdateState({
    this.versionInfo = const AppVersionInfo(version: '1.0.0', buildNumber: 1),
    this.config = const UpdateSettingsConfig(),
    this.status = UpdateStatus.idle,
    this.latestRelease,
    this.downloadProgress = 0.0,
    this.downloadedBytes = 0,
    this.totalBytes = 0,
    this.downloadedApkPath,
    this.errorMessage,
    this.initialized = false,
  });

  final AppVersionInfo versionInfo;
  final UpdateSettingsConfig config;
  final UpdateStatus status;
  final GitHubRelease? latestRelease;
  final double downloadProgress;
  final int downloadedBytes;
  final int totalBytes;
  final String? downloadedApkPath;
  final String? errorMessage;
  final bool initialized;

  bool get hasUpdate =>
      status == UpdateStatus.available ||
      status == UpdateStatus.downloading ||
      status == UpdateStatus.readyToInstall ||
      status == UpdateStatus.needPermission;

  UpdateState copyWith({
    AppVersionInfo? versionInfo,
    UpdateSettingsConfig? config,
    UpdateStatus? status,
    GitHubRelease? latestRelease,
    double? downloadProgress,
    int? downloadedBytes,
    int? totalBytes,
    String? downloadedApkPath,
    String? errorMessage,
    bool clearError = false,
    bool? initialized,
  }) {
    return UpdateState(
      versionInfo: versionInfo ?? this.versionInfo,
      config: config ?? this.config,
      status: status ?? this.status,
      latestRelease: latestRelease ?? this.latestRelease,
      downloadProgress: downloadProgress ?? this.downloadProgress,
      downloadedBytes: downloadedBytes ?? this.downloadedBytes,
      totalBytes: totalBytes ?? this.totalBytes,
      downloadedApkPath: downloadedApkPath ?? this.downloadedApkPath,
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
      initialized: initialized ?? this.initialized,
    );
  }
}

final githubUpdateServiceProvider = Provider<GitHubUpdateService>((ref) {
  return GitHubUpdateService();
});

class UpdateController extends Notifier<UpdateState> {
  bool _startupChecked = false;

  @override
  UpdateState build() {
    Future.microtask(_init);
    return const UpdateState();
  }

  Future<void> _init() async {
    final service = ref.read(githubUpdateServiceProvider);
    final versionInfo = await service.getInstalledVersion();
    final config = await service.loadConfig();
    if (!ref.mounted) return;
    state = state.copyWith(
      versionInfo: versionInfo,
      config: config,
      initialized: true,
    );
    if (config.autoCheck && !_startupChecked) {
      _startupChecked = true;
      await checkForUpdates(silent: true);
    }
  }

  Future<void> updateConfig({
    String? repo,
    String? token,
    bool? autoCheck,
  }) async {
    final next = state.config.copyWith(
      repo: repo,
      token: token,
      autoCheck: autoCheck,
    );
    state = state.copyWith(config: next);
    await ref.read(githubUpdateServiceProvider).saveConfig(next);
  }

  Future<void> checkForUpdates({bool silent = false}) async {
    final service = ref.read(githubUpdateServiceProvider);
    if (!silent) {
      state = state.copyWith(status: UpdateStatus.checking, clearError: true);
    }
    try {
      final release = await service.fetchLatestRelease(
        repo: state.config.repo,
        token: state.config.token,
      );
      if (!ref.mounted) return;

      final isNewer = ReleaseVersionComparator.isNewer(
        currentVersion: state.versionInfo.version,
        currentBuild: state.versionInfo.buildNumber,
        releaseTag: release.tagName,
      );

      state = state.copyWith(
        latestRelease: release,
        status: isNewer ? UpdateStatus.available : UpdateStatus.upToDate,
        clearError: true,
      );
    } on GitHubReleaseNotFoundException {
      if (!ref.mounted) return;
      if (!silent) {
        state = state.copyWith(status: UpdateStatus.notFound, clearError: true);
      }
    } catch (e) {
      if (!ref.mounted) return;
      if (!silent) {
        state = state.copyWith(
          status: UpdateStatus.error,
          errorMessage: e.toString(),
        );
      }
    }
  }

  Future<void> downloadAndInstall() async {
    final release = state.latestRelease;
    if (release == null) return;
    final service = ref.read(githubUpdateServiceProvider);

    // If already downloaded, launch installer directly
    if (state.downloadedApkPath != null &&
        (state.status == UpdateStatus.readyToInstall ||
            state.status == UpdateStatus.needPermission)) {
      await _launchInstaller(state.downloadedApkPath!);
      return;
    }

    state = state.copyWith(
      status: UpdateStatus.downloading,
      downloadProgress: 0.0,
      downloadedBytes: 0,
      totalBytes: release.apkSizeBytes,
      clearError: true,
    );

    try {
      final path = await service.downloadReleaseApk(
        release: release,
        token: state.config.token,
        onProgress: (received, total) {
          if (!ref.mounted) return;
          final pct = total > 0 ? (received / total).clamp(0.0, 1.0) : 0.0;
          state = state.copyWith(
            downloadProgress: pct,
            downloadedBytes: received,
            totalBytes: total,
          );
        },
      );
      if (!ref.mounted) return;
      state = state.copyWith(
        downloadedApkPath: path,
        downloadProgress: 1.0,
        status: UpdateStatus.readyToInstall,
      );
      await _launchInstaller(path);
    } catch (e) {
      if (!ref.mounted) return;
      state = state.copyWith(
        status: UpdateStatus.error,
        errorMessage: e.toString(),
      );
    }
  }

  Future<void> _launchInstaller(String apkPath) async {
    final service = ref.read(githubUpdateServiceProvider);
    final res = await service.installDownloadedApk(apkPath);
    if (!ref.mounted) return;
    if (res == ApkInstallLaunchResult.needPermission) {
      state = state.copyWith(status: UpdateStatus.needPermission);
    } else {
      state = state.copyWith(status: UpdateStatus.readyToInstall);
    }
  }
}

final updateControllerProvider =
    NotifierProvider<UpdateController, UpdateState>(UpdateController.new);
