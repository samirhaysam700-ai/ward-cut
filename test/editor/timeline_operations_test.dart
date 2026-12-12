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

    test('speed reflows following clips, detach audio mutes video, and meter detects clipping', () {
      var project = WardProject.empty(id: 'p-speed', name: 'سرعة وصوت');
      project = TimelineOperations.addVideoClip(
        project,
        sampleClip('c1', 8000).copyWith(waveformPeaks: const [0.8, 0.9, 0.85]),
      );
      project = TimelineOperations.addVideoClip(project, sampleClip('c2', 4000));

      // Speed 2x halves c1 to 4000ms and pulls c2 back to 4000ms magnetically
      project = TimelineOperations.setClipSpeed(
        project,
        clipId: 'c1',
        speed: 2.0,
        preservePitch: true,
      );
      expect(project.primaryClips[0].effectiveDurationMs, 4000);
      expect(project.primaryClips[1].timelineStartMs, 4000);
      expect(project.totalDurationMs, 8000);

      // Boost volume to 200% -> mix meter reports clipping warning
      project = TimelineOperations.setClipVolume(
        project,
        clipId: 'c1',
        volume: 2.0,
      );
      final hotSample = TimelineOperations.computeMixMeterAt(project, 1000);
      expect(hotSample.isClipping, isTrue);

      // Detach audio mutes video clip and places clip on audio_0 at same timelineStartMs
      project = TimelineOperations.detachAudioFromClip(
        project,
        videoClipId: 'c1',
        detachedAudioPath: '/tmp/c1_detached.m4a',
        newAudioClipId: 'aud1',
        label: 'صوت مفصول',
      );
      expect(project.primaryClips[0].isMuted, isTrue);
      expect(project.allAudioClips.length, 1);
      expect(project.allAudioClips.first.id, 'aud1');
      expect(project.allAudioClips.first.timelineStartMs, 0);
    });

    test('enforces transition max <= half of shorter clip and recalculates on trim', () {
      var project = WardProject.empty(id: 'p-trans', name: 'انتقالات');
      project = TimelineOperations.addVideoClip(project, sampleClip('c1', 2000));
      project = TimelineOperations.addVideoClip(project, sampleClip('c2', 6000));

      // User requests 2.5s transition, but shorter clip is 2.0s -> auto-clamped to 1.0s!
      project = TimelineOperations.setTransitionAfterClip(
        project,
        leftClipId: 'c1',
        transition: const TransitionSpec(
          type: TransitionType.zoomIn,
          durationMs: 2500,
        ),
      );
      expect(project.primaryClips[0].transitionOut?.durationMs, 1000);
      expect(project.primaryClips[1].timelineStartMs, 1000);
      expect(project.totalDurationMs, 7000);

      // Active transition lookup at midpoint (1500ms) -> progress 0.5
      final active = TimelineOperations.findActiveTransitionAt(project, 1500);
      expect(active, isNotNull);
      expect(active!.spec.type, TransitionType.zoomIn);
      expect(active.progress, closeTo(0.5, 0.01));

      // Trimming c1 shorter to 800ms auto-clamps transition down to 400ms
      project = TimelineOperations.trimClip(
        project,
        clipId: 'c1',
        newTrimStartMs: 0,
        newTrimEndMs: 800,
      );
      expect(project.primaryClips[0].transitionOut?.durationMs, 400);
    });

    test('SpeedRampCurve computes realistic duration and serializes cleanly', () {
      var project = WardProject.empty(id: 'p-ramp', name: 'منحنى سرعة');
      project = TimelineOperations.addVideoClip(project, sampleClip('c1', 6000));

      final flashIn = SpeedRampCurve.forPreset(SpeedRampPreset.flashIn);
      project = TimelineOperations.setClipSpeedRamp(
        project,
        clipId: 'c1',
        curve: flashIn,
      );
      // Flash In starts very fast (5.5x) so resulting duration must be shorter than 6000ms
      expect(project.primaryClips[0].effectiveDurationMs, lessThan(6000));
      expect(project.primaryClips[0].effectiveDurationMs, greaterThan(1500));

      final roundTrip = WardProject.fromJsonString(project.toJsonString());
      expect(roundTrip.primaryClips[0].hasSpeedRamp, isTrue);
      expect(roundTrip.primaryClips[0].speedRamp!.preset, SpeedRampPreset.flashIn);
    });
  });
}
