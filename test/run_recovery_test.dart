import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:jump/home/running/run_draft.dart';
import 'package:jump/home/running/run_recovery.dart';
import 'package:jump/home/running/running_start_page.dart' as gps;
import 'package:maplibre_gl/maplibre_gl.dart' show LatLng;

/// 파일 대신 메모리에 두는 임시 기록(위젯 테스트는 실제 파일 읽기·쓰기가 멈춰 있어서).
class _MemoryDraft extends RunDraft {
  _MemoryDraft(this.value);

  RunDraftRecord? value;

  @override
  Future<RunDraftRecord?> load() async => value;

  @override
  Future<void> clear() async => value = null;
}

void main() {
  late Directory dir;
  var clock = DateTime(2026, 12, 11, 15, 10);

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('jump_run_draft_');
    clock = DateTime(2026, 12, 11, 15, 10);
  });
  tearDown(() => dir.delete(recursive: true));

  RunDraft draftStore() =>
      RunDraft(directory: () async => dir, now: () => clock);

  Position at(double north) => Position(
    latitude: 37.5 + north / 111000,
    longitude: 127,
    timestamp: clock,
    accuracy: 5,
    altitude: 0,
    altitudeAccuracy: 0,
    heading: 0,
    headingAccuracy: 0,
    speed: 2,
    speedAccuracy: 0,
  );

  gps.RunningSession running() {
    final session = gps.RunningSession(weightKg: 65, now: () => clock)
      ..startWithoutGps()
      ..addPosition(at(0));
    clock = clock.add(const Duration(seconds: 5));
    session.addPosition(at(10));
    return session;
  }

  test('임시 기록을 쓰고 다시 읽으면 같은 러닝이고 크루 이름도 남아요', () {
    final t0 = DateTime(2026, 12, 11, 15, 10);
    gps.TrackPoint p(double lat, int s, double m) => gps.TrackPoint(
      latLng: LatLng(lat, 127),
      time: t0.add(Duration(seconds: s)),
      moving: Duration(seconds: s),
      meters: m,
      accuracy: 4,
    );
    final record = gps.RunningRecord(
      startedAt: t0,
      endedAt: t0.add(const Duration(minutes: 3)),
      distanceMeters: 420.5,
      movingDuration: const Duration(minutes: 2, seconds: 30),
      weightKg: 70,
      segments: [
        [p(37.5, 0, 0), p(37.501, 60, 111)],
        [p(37.502, 120, 222)],
      ],
      pausePoints: [p(37.501, 60, 111)],
      diagnostics: const {'positions': 3},
    );
    final back = RunDraft.decode(
      jsonDecode(RunDraft.encode(record, crewName: '새벽 크루'))
          as Map<String, Object?>,
    );
    expect(back.crewName, '새벽 크루');
    final r = back.record;
    expect(r.startedAt, t0);
    expect(r.endedAt, t0.add(const Duration(minutes: 3)));
    expect(r.distanceMeters, 420.5);
    expect(r.movingDuration, const Duration(minutes: 2, seconds: 30));
    expect(r.weightKg, 70);
    expect(r.segments.map((s) => s.length), [2, 1]);
    expect(r.segments.first.last.latLng.latitude, 37.501);
    expect(r.segments.first.last.meters, 111);
    expect(r.pausePoints, hasLength(1));
    expect(r.diagnostics?['recovered'], true);
    expect(r.diagnostics?['positions'], 3);
  });

  test('달리는 동안 10초에 한 번만 쓰고, 일시정지하면 바로 써요', () async {
    final drafts = draftStore();
    final session = running();
    drafts.update(session);
    final first = (await drafts.load())!.record.distanceMeters;
    expect(first, greaterThan(5));

    // 5초 뒤 더 달렸지만 아직 10초가 안 됐어요.
    clock = clock.add(const Duration(seconds: 5));
    session.addPosition(at(20));
    drafts.update(session);
    expect((await drafts.load())!.record.distanceMeters, first);

    // 10초가 지나면 새로 써요.
    clock = clock.add(const Duration(seconds: 6));
    session.addPosition(at(30));
    drafts.update(session);
    final later = (await drafts.load())!.record.distanceMeters;
    expect(later, greaterThan(first));

    // 일시정지는 상태가 바뀌어서 10초가 안 지나도 바로 써요.
    clock = clock.add(const Duration(seconds: 3));
    session.addPosition(at(36));
    session.pause();
    drafts.update(session);
    expect((await drafts.load())!.record.distanceMeters, greaterThan(later));
    session.dispose();
  });

  test('시작 전·끝난 뒤에는 쓰지 않아요', () async {
    final drafts = draftStore();
    final idle = gps.RunningSession(weightKg: 65, now: () => clock);
    drafts.update(idle, force: true);
    expect(await drafts.load(), isNull);

    final session = running()..finish();
    drafts.update(session, force: true);
    expect(await drafts.load(), isNull);
    idle.dispose();
    session.dispose();
  });

  test('저장하거나 버리면 지워져요', () async {
    final drafts = draftStore();
    final session = running();
    drafts.update(session);
    expect(await drafts.load(), isNotNull);
    await drafts.clear();
    expect(await drafts.load(), isNull);
    expect(File('${dir.path}/${RunDraft.fileName}').existsSync(), isFalse);
    session.dispose();
  });

  test('읽을 수 없는 파일은 앱을 멈추지 않고 지워요', () async {
    final file = File('${dir.path}/${RunDraft.fileName}')
      ..writeAsStringSync('{"startedAt": 1, "segme');
    expect(await draftStore().load(), isNull);
    expect(file.existsSync(), isFalse);
  });

  group('끝나지 않은 러닝 창', () {
    RunDraftRecord short() {
      final t0 = DateTime(2026, 12, 11, 15, 10);
      return RunDraftRecord(
        gps.RunningRecord(
          startedAt: t0,
          endedAt: t0.add(const Duration(seconds: 40)),
          distanceMeters: 30,
          movingDuration: const Duration(seconds: 35),
          weightKg: 65,
          segments: const [],
          pausePoints: const [],
        ),
      );
    }

    Future<void> open(WidgetTester tester, _MemoryDraft drafts) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () => maybeRecoverRun(context, draft: drafts),
              child: const Text('열기'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('열기'));
      await tester.pumpAndSettle();
    }

    testWidgets('짧은 러닝도 물어보고, 나중에를 누르면 그대로 둬요', (tester) async {
      final drafts = _MemoryDraft(short());
      await open(tester, drafts);
      expect(find.text('끝나지 않은 러닝이 있어요'), findsOneWidget);
      expect(find.textContaining('12월 11일 금요일 오후 3:10'), findsOneWidget);
      expect(find.textContaining('0.03km · 0분 35초'), findsOneWidget);

      await tester.tap(find.text('나중에'));
      await tester.pumpAndSettle();
      expect(find.text('끝나지 않은 러닝이 있어요'), findsNothing);
      expect(drafts.value, isNotNull);
    });

    testWidgets('삭제는 한 번 더 묻고, 취소하면 처음 창으로 돌아가요', (tester) async {
      final drafts = _MemoryDraft(short());
      await open(tester, drafts);

      await tester.tap(find.text('삭제'));
      await tester.pumpAndSettle();
      expect(find.text('이 러닝을 삭제할까요?'), findsOneWidget);
      await tester.tap(find.text('취소'));
      await tester.pumpAndSettle();
      expect(find.text('끝나지 않은 러닝이 있어요'), findsOneWidget);
      expect(drafts.value, isNotNull);

      await tester.tap(find.text('삭제'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('삭제').last);
      await tester.pumpAndSettle();
      expect(find.text('이 러닝을 삭제할까요?'), findsNothing);
      expect(drafts.value, isNull);
    });

    testWidgets('남은 기록이 없으면 아무것도 띄우지 않아요', (tester) async {
      await open(tester, _MemoryDraft(null));
      expect(find.text('끝나지 않은 러닝이 있어요'), findsNothing);
    });
  });
}
