class GitHubRelease {
  const GitHubRelease({
    required this.tagName,
    required this.title,
    required this.notes,
    required this.apkAssetName,
    required this.apkBrowserDownloadUrl,
    required this.apkApiAssetUrl,
    required this.apkSizeBytes,
    this.publishedAt,
  });

  final String tagName;
  final String title;
  final String notes;
  final String apkAssetName;
  final String apkBrowserDownloadUrl;
  final String apkApiAssetUrl;
  final int apkSizeBytes;
  final DateTime? publishedAt;

  String get formattedSizeMb =>
      '${(apkSizeBytes / (1024 * 1024)).toStringAsFixed(1)} MB';

  static GitHubRelease? fromGitHubJson(Map<String, dynamic> json) {
    final tagName = (json['tag_name'] as String?)?.trim() ?? '';
    if (tagName.isEmpty) return null;

    final assets = (json['assets'] as List?) ?? const [];
    Map<String, dynamic>? apkAsset;
    for (final raw in assets) {
      if (raw is Map) {
        final map = Map<String, dynamic>.from(raw);
        final name = (map['name'] as String?) ?? '';
        if (name.toLowerCase().endsWith('.apk')) {
          apkAsset = map;
          break;
        }
      }
    }
    if (apkAsset == null) return null;

    final browserUrl = (apkAsset['browser_download_url'] as String?) ?? '';
    final apiUrl = (apkAsset['url'] as String?) ?? '';
    if (browserUrl.isEmpty && apiUrl.isEmpty) return null;

    return GitHubRelease(
      tagName: tagName,
      title: ((json['name'] as String?)?.trim().isNotEmpty ?? false)
          ? (json['name'] as String).trim()
          : tagName,
      notes: (json['body'] as String?)?.trim() ?? '',
      apkAssetName: (apkAsset['name'] as String?) ?? 'ward-cut-update.apk',
      apkBrowserDownloadUrl: browserUrl,
      apkApiAssetUrl: apiUrl,
      apkSizeBytes: (apkAsset['size'] as int?) ?? 0,
      publishedAt: json['published_at'] != null
          ? DateTime.tryParse(json['published_at'] as String)
          : null,
    );
  }
}

class ParsedVersion {
  const ParsedVersion({
    required this.major,
    required this.minor,
    required this.patch,
    required this.build,
  });

  final int major;
  final int minor;
  final int patch;
  final int build;
}

class ReleaseVersionComparator {
  static ParsedVersion? parse(String raw, {int fallbackBuild = 0}) {
    final cleaned = raw.trim().replaceFirst(RegExp(r'^[vV]'), '');
    if (cleaned.isEmpty) return null;

    final plusParts = cleaned.split('+');
    final semverPart = plusParts.first.split('-').first;
    final buildPart = plusParts.length > 1
        ? (int.tryParse(plusParts[1].replaceAll(RegExp(r'[^0-9]'), '')) ??
            fallbackBuild)
        : fallbackBuild;

    final nums = semverPart.split('.');
    if (nums.isEmpty) return null;
    final major = int.tryParse(nums[0]);
    if (major == null) return null;
    final minor = nums.length > 1 ? (int.tryParse(nums[1]) ?? 0) : 0;
    final patch = nums.length > 2 ? (int.tryParse(nums[2]) ?? 0) : 0;

    return ParsedVersion(
      major: major,
      minor: minor,
      patch: patch,
      build: buildPart,
    );
  }

  static bool isNewer({
    required String currentVersion,
    required int currentBuild,
    required String releaseTag,
  }) {
    final current = parse(currentVersion, fallbackBuild: currentBuild);
    final remote = parse(releaseTag, fallbackBuild: 0);
    if (current == null || remote == null) return false;

    if (remote.major != current.major) return remote.major > current.major;
    if (remote.minor != current.minor) return remote.minor > current.minor;
    if (remote.patch != current.patch) return remote.patch > current.patch;
    return remote.build > current.build;
  }
}
