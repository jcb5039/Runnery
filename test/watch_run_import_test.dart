import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jump/home/running/running_start_page.dart';
import 'package:jump/home/running/watch_run_import.dart';
import 'package:jump/record/data/running_record_store.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('runnery/watch_runs_test');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  // 2026-11-26 07:00:00 UTC 시작, 1분 달리고 30초 쉬었다가 1분 더.
  const start = 1795676400.0;
  List<double> point(double lat, double t, double moving, double meters) => [
    lat,
    127.0,
    start + t,
    moving,
    meters,
    5,
  ];

  final run = <Object?, Object?>{
    'startedAt': start,
    'endedAt': start + 150,
    'moving': 120.0,
    'distance': 600.0,
    'segments': [
      [...point(37.5, 0, 0, 0), ...point(37.5027, 60, 60, 300)],
      [...point(37.5027, 90, 60, 300), ...point(37.5054, 150, 120, 600)],
    ],
    'pauses': point(37.5027, 60, 60, 300),
    'diagnostics': {'source': 'watch', 'received': 150},
  };

  test('워치 기록을 폰의 끝난 러닝 모양으로 바꿔요', () {
    final record = WatchRunImport.recordFromWatch(run, weightKg: 70);
    expect(
      record.startedAt,
      DateTime.fromMillisecondsSinceEpoch((start * 1000).round()),
    );
    expect(record.totalDuration, const Duration(seconds: 150));
    expect(record.movingDuration, const Duration(seconds: 120));
    expect(record.pausedDuration, const Duration(seconds: 30));
    expect(record.distanceMeters, 600);
    expect(record.segments.map((s) => s.length), [2, 2]);
    expect(record.segments[1][1].moving, const Duration(seconds: 120));
    expect(record.segments[1][1].latLng.latitude, 37.5054);
    expect(record.pausePoints.single.meters, 300);
    expect(record.diagnostics?['source'], 'watch');
    // 칼로리는 폰 공식 그대로: 분속 300m(달리기) → 0.2 × 600m × 70kg ÷ 1000 × 5 = 42kcal.
    expect(record.calories, closeTo(42, 0.001));
  });

  group('가져오기', () {
    late Directory directory;
    late RunningRecordStore store;
    late List<Map<Object?, Object?>> pending;
    late List<String> done;

    setUp(() async {
      directory = await Directory.systemTemp.createTemp('runnery_watch_run_');
      store = RunningRecordStore(directory: () async => directory);
      done = [];
      messenger.setMockMethodCallHandler(channel, (call) async {
        switch (call.method) {
          case 'pending':
            return pending;
          case 'done':
            done.add(call.arguments as String);
            pending.removeWhere((p) => p['key'] == call.arguments);
        }
        return null;
      });
    });

    tearDown(() async {
      messenger.setMockMethodCallHandler(channel, null);
      store.dispose();
      await directory.delete(recursive: true);
    });

    WatchRunImport importer() =>
        WatchRunImport(channel: channel, store: store, supported: true);

    test('쌓인 기록을 저장하고, 같은 기록을 다시 받아도 하나만 남아요', () async {
      pending = [
        {'key': 'a.json', 'run': run},
        {'key': 'b.json', 'run': run},
      ];
      await importer().importPending();
      final records = await store.load();
      expect(records, hasLength(1));
      expect(records.single.distanceKm, 0.6);
      expect(records.single.movingSeconds, 120);
      expect(records.single.pauseSeconds, 30);
      expect(records.single.route, hasLength(4));
      expect(done, ['a.json', 'b.json']);
      expect(pending, isEmpty);
    });

    test('읽을 수 없는 기록은 버리고 다음 기록을 저장해요', () async {
      pending = [
        {
          'key': 'broken.json',
          'run': {'startedAt': 'x'},
        },
        {'key': 'ok.json', 'run': run},
      ];
      await importer().importPending();
      expect(await store.load(), hasLength(1));
      expect(done, ['broken.json', 'ok.json']);
    });
  });

  test('워치 기록 기준값은 폰과 같아요', () {
    // ios/JumpWatch/WatchModel.swift의 WatchRecorder 값과 맞춰 둡니다.
    expect(RunningConfig.maxAccuracyMeters, 25);
    expect(RunningConfig.minSegmentMeters, 3);
    expect(RunningConfig.maxSegmentMeters, 10);
    expect(RunningConfig.maxSpeedMetersPerSecond, 12);
    expect(RunningConfig.maxConsecutiveOutliers, 3);
  });
}
