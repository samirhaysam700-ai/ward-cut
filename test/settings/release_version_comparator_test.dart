import 'package:flutter_test/flutter_test.dart';
import 'package:ward_cut/features/settings/domain/github_release.dart';

void main() {
  group('ReleaseVersionComparator', () {
    test('detects newer build number on same semver', () {
      expect(
        ReleaseVersionComparator.isNewer(
          currentVersion: '1.0.0',
          currentBuild: 3,
          releaseTag: 'v1.0.0+4',
        ),
        isTrue,
      );
      expect(
        ReleaseVersionComparator.isNewer(
          currentVersion: '1.0.0',
          currentBuild: 4,
          releaseTag: 'v1.0.0+4',
        ),
        isFalse,
      );
      expect(
        ReleaseVersionComparator.isNewer(
          currentVersion: '1.0.0',
          currentBuild: 5,
          releaseTag: 'v1.0.0+4',
        ),
        isFalse,
      );
    });

    test('detects newer minor or major semver', () {
      expect(
        ReleaseVersionComparator.isNewer(
          currentVersion: '1.0.0',
          currentBuild: 20,
          releaseTag: 'v1.1.0+1',
        ),
        isTrue,
      );
      expect(
        ReleaseVersionComparator.isNewer(
          currentVersion: '1.2.0',
          currentBuild: 5,
          releaseTag: 'v2.0.0',
        ),
        isTrue,
      );
      expect(
        ReleaseVersionComparator.isNewer(
          currentVersion: '2.0.0',
          currentBuild: 1,
          releaseTag: 'v1.9.9+99',
        ),
        isFalse,
      );
    });

    test('parses GitHub release JSON and extracts APK asset', () {
      final release = GitHubRelease.fromGitHubJson({
        'tag_name': 'v1.0.0+5',
        'name': 'Ward Cut v1.0.0+5',
        'body': 'تحديث المرحلة الأولى',
        'published_at': '2026-12-12T08:00:00Z',
        'assets': [
          {
            'name': 'ward-cut-v1.0.0+5.apk',
            'size': 42000000,
            'browser_download_url': 'https://example.com/ward-cut.apk',
            'url': 'https://api.github.com/repos/a/b/releases/assets/1',
          },
        ],
      });

      expect(release, isNotNull);
      expect(release!.tagName, 'v1.0.0+5');
      expect(release.apkAssetName, 'ward-cut-v1.0.0+5.apk');
      expect(release.apkSizeBytes, 42000000);
    });
  });
}
