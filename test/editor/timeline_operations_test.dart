import 'package:flutter_test/flutter_test.dart';
import 'package:ward_cut/features/editor/domain/models/ward_project.dart';
import 'package:ward_cut/features/editor/domain/timeline_operations.dart';

void main() {
  ClipItem sampleClip(String id, int durationMs) {
    return ClipItem(
      id: id,
      sourcePath: '/tmp/$id.mp4',
      sourceDurationMs: durationMs,
      trimStartMs: 0,
      trimEndMs: durationMs,
      timelineStartMs: 0,
    );
  }

  group('TimelineOperations', () {
    test('magnetic append, trim, split, duplicate, and ripple delete', () {
      var project = WardProject.empty(id: 'p1', name: 'مشروع اختبار');
      project = TimelineOperations.addVideoClip(project, sampleClip('a', 10000));
      project = TimelineOperations.addVideoClip(project, sampleClip('b', 5000));

      expect(project.totalDurationMs, 15000);
      expect(project.primaryClips[1].timelineStartMs, 10000);

      // Trim clip 'a' to [2000..8000] (6000ms) -> clip 'b' reflows to 6000
      project = TimelineOperations.trimClip(
        project,
        clipId: 'a',
        newTrimStartMs: 2000,
        newTrimEndMs: 8000,
      );
      expect(project.primaryClips[0].effectiveDurationMs, 6000);
      expect(project.primaryClips[1].timelineStartMs, 6000);
      expect(project.totalDurationMs, 11000);

      // Split clip 'a' at timeline 3000ms -> source 5000ms
      final split = TimelineOperations.splitClipAt(
        project,
        clipId: 'a',
        playheadTimelineMs: 3000,
        newRightClipId: 'a2',
      );
      expect(split, isNotNull);
      project = split!;
      expect(project.primaryClips.length, 3);
      expect(project.primaryClips[0].trimStartMs, 2000);
      expect(project.primaryClips[0].trimEndMs, 5000);
      expect(project.primaryClips[1].id, 'a2');
      expect(project.primaryClips[1].trimStartMs, 5000);
      expect(project.primaryClips[1].trimEndMs, 8000);
      expect(project.totalDurationMs, 11000);

      // Split too close to edge returns null
      final invalidSplit = TimelineOperations.splitClipAt(
        project,
        clipId: 'a',
        playheadTimelineMs: 50,
        newRightClipId: 'bad',
      );
      expect(invalidSplit, isNull);

      // Duplicate 'a2'
      project = TimelineOperations.duplicateClip(
        project,
        clipId: 'a2',
        newClipId: 'a2_copy',
      );
      expect(project.primaryClips.length, 4);
      expect(project.totalDurationMs, 14000);

      // Ripple delete 'a2'
      project = TimelineOperations.deleteClip(project, 'a2');
      expect(project.primaryClips.length, 3);
      expect(project.totalDurationMs, 11000);
    });

    test('findClipAtPosition maps timeline offset to exact source offset', () {
      var project = WardProject.empty(id: 'p2', name: 'بحث');
      project = TimelineOperations.addVideoClip(
        project,
        sampleClip('c1', 10000).copyWith(trimStartMs: 2000, trimEndMs: 6000),
      );
      project = TimelineOperations.addVideoClip(
        project,
        sampleClip('c2', 10000).copyWith(trimStartMs: 1000, trimEndMs: 4000),
      );

      final atFirst = TimelineOperations.findClipAtPosition(project, 1500);
      expect(atFirst?.clip.id, 'c1');
      expect(atFirst?.sourcePositionMs, 3500);

      final atSecond = TimelineOperations.findClipAtPosition(project, 5000);
      expect(atSecond?.clip.id, 'c2');
      expect(atSecond?.sourcePositionMs, 2000);
    });

    test('project serializes and deserializes cleanly for autosave and sync', () {
      var project = WardProject.empty(id: 'p-json', name: 'ورد كت');
      project = TimelineOperations.addVideoClip(project, sampleClip('c1', 4500));
      project = TimelineOperations.updateCanvasRatio(
        project,
        CanvasAspectRatio.ratio16x9,
      );

      final encoded = project.toJsonString();
      final decoded = WardProject.fromJsonString(encoded);

      expect(decoded.id, project.id);
      expect(decoded.name, 'ورد كت');
      expect(decoded.canvasRatio, CanvasAspectRatio.ratio16x9);
      expect(decoded.primaryClips.length, 1);
      expect(decoded.totalDurationMs, 4500);
    });
  });
}
