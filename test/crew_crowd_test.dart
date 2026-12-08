// 사람이 몰릴 때(2026-12-06·07 더미 99명 실험, QA.md)를 위해 고친 것들의 시험.
// 앱이 다시 보내기, 끝내기를 성공할 때까지 보내기, 채팅방 카드의 팀 끝내기(B안), 튄 위치 거르기.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jump/friends/crew/crew_run_pages.dart';
import 'package:jump/friends/data/crew_store.dart';
import 'package:jump/friends/data/friend_models.dart' show LiveRun;
import 'package:jump/friends/data/friend_store.dart';
import 'package:jump/friends/data/route_spikes.dart';
import 'package:jump/friends/data/rtdb_live.dart';

import 'support/fake_crew_backend.dart';
import 'support/fake_friend_backend.dart';

void main() {
  const minji = PublicProfile(uid: 'u1', name: '김민지', id: 'minji');
  const haeun = PublicProfile(uid: 'u2', name: '박하은', id: 'haeun');

  late FakeFriendBackend server;
  late FakeCrewBackend crews;
  late String crewId;
  late Directory dir;
  var tick = DateTime(2026, 12, 7, 20);
  DateTime now() => tick = tick.add(const Duration(seconds: 30));
  final waits = <Duration>[];

  CrewStore storeFor(PublicProfile me) => CrewStore(
    backend: crews,
    me: () => me,
    clock: () => tick,
    directory: () async => dir,
    wait: (d) async => waits.add(d),
  );

  Future<T> as<T>(PublicProfile who, Future<T> Function() task) {
    crews.actor = who.uid;
    return task();
  }

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('crew_crowd');
    waits.clear();
    server = FakeFriendBackend()
      ..profilesByUid[minji.uid] = minji
      ..profilesByUid[haeun.uid] = haeun
      ..friends[minji.uid] = {haeun.uid}
      ..friends[haeun.uid] = {minji.uid};
    crews = FakeCrewBackend(server)..clock = now;
    crewId = await storeFor(minji).create('여의도 퇴근런', [haeun]);
    final s = storeFor(haeun)..start();
    await Future<void>.delayed(Duration.zero);
    await s.accept(s.invites.single);
  });

  tearDown(() async {
    if (await dir.exists()) await dir.delete(recursive: true);
  });

  Future<String> openRun() =>
      as(minji, () => storeFor(minji).openRun(crewId, '물빛광장 5 km'));
  CrewRun runOf(String id) => crews.runs['$crewId/$id']!;

  group('몰릴 때 다시 보내기', () {
    test('서버가 바쁘면 조금씩 기다렸다 다시 보내서 들어가요', () async {
      final id = await openRun();
      crews.busyTimes = 2;
      await as(haeun, () => storeFor(haeun).joinRun(runOf(id)));
      expect(runOf(id).members, contains(haeun.uid));
      expect(crews.runCalls['join'], 3);
      // 기다리는 시간은 점점 길어지고(1초·3초), 사람마다 조금씩 달라요(0.7~1.3배).
      expect(waits, hasLength(2));
      for (final (i, d) in waits.indexed) {
        final base = CrewStore.retryDelays[i];
        expect(d >= base * 0.7 && d <= base * 1.3, isTrue);
      }
    });

    test('계속 바쁘면 몇 번 보낸 뒤 "사람이 몰렸어요. 다시 눌러 주세요"를 보여 줘요', () async {
      final id = await openRun();
      crews.busyTimes = 100;
      await expectLater(
        as(haeun, () => storeFor(haeun).joinRun(runOf(id))),
        throwsA(
          isA<FriendException>().having(
            (e) => e.message,
            'message',
            '사람이 몰렸어요. 다시 눌러 주세요',
          ),
        ),
      );
      expect(crews.runCalls['join'], CrewStore.retryDelays.length + 1);
      expect(runOf(id).members, isNot(contains(haeun.uid)));
    });

    test('규칙에 맞지 않는 실패(자리 없음 등)는 다시 보내지 않아요', () async {
      final id = await openRun();
      await expectLater(
        as(haeun, () => storeFor(haeun).setRunColor(runOf(id), 3)),
        throwsA(isA<FriendException>()),
      );
      expect(crews.runCalls['color'], 1);
      expect(waits, isEmpty);
    });
  });

  group('끝내기', () {
    Future<String> startedRun() async {
      final id = await openRun();
      await as(haeun, () => storeFor(haeun).joinRun(runOf(id)));
      await as(minji, () => storeFor(minji).startRun(runOf(id)));
      return id;
    }

    Future<void> finish(CrewStore store, String id) => as(
      haeun,
      () => store.finishRun(
        crewId,
        id,
        recordId: 'r1',
        distanceKm: 5,
        movingSeconds: 1500,
        kcal: 300,
      ),
    );

    test('몰려서 실패해도 성공할 때까지 다시 보내고, 몇 번 안 되면 "아직 못 올렸어요"로 바뀌어요', () async {
      final id = await startedRun();
      final store = storeFor(haeun);
      crews.busyTimes = 5;
      crews.busyActions = {'finish'};
      final delayedSeen = <bool>[];
      store.addListener(() => delayedSeen.add(store.finishDelayed(id)));
      await finish(store, id);
      expect(runOf(id).results.containsKey(haeun.uid), isTrue);
      expect(crews.runCalls['finish'], 6);
      expect(delayedSeen, contains(true));
      expect(store.finishPending(id), isFalse);
      expect(store.finishDelayed(id), isFalse);
    });

    test('앱을 껐다 켜도 못 올린 끝내기를 이어서 보내고, 모집에서 빠지지(quit) 않아요', () async {
      final id = await startedRun();
      crews.busyTimes = CrewStore.finishMaxAttempts;
      crews.busyActions = {'finish'};
      final before = storeFor(haeun);
      await finish(before, id);
      expect(before.finishPending(id), isTrue);
      // 폰 파일에 적힐 때까지 기다립니다.
      final file = File('${dir.path}/crew_finish_pending.json');
      for (var i = 0; i < 50 && !await file.exists(); i++) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      expect(await file.exists(), isTrue);

      // 앱을 다시 켭니다(서버는 이제 바쁘지 않음).
      crews.busyTimes = 0;
      crews.actor = haeun.uid;
      final after = storeFor(haeun)..start();
      for (
        var i = 0;
        i < 50 && !runOf(id).results.containsKey(haeun.uid);
        i++
      ) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      final result = runOf(id).results[haeun.uid];
      expect(result, isNotNull);
      expect(result!.recordId, 'r1');
      expect(result.distanceKm, 5);
      expect(crews.runCalls['quit'], isNull);
      for (var i = 0; i < 50 && await file.exists(); i++) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      expect(await file.exists(), isFalse);
      expect(after.finishPending(id), isFalse);
    });
  });

  group('채팅방 카드의 팀 끝내기(B안)', () {
    Future<String> runningWithLead() async {
      final id = await openRun();
      await as(haeun, () => storeFor(haeun).joinRun(runOf(id)));
      await as(minji, () => storeFor(minji).startRun(runOf(id)));
      // 팀장(김민지)은 먼저 끝내고 박하은은 아직 달려요.
      await as(
        minji,
        () => storeFor(minji).finishRun(
          crewId,
          id,
          recordId: 'r0',
          distanceKm: 3,
          movingSeconds: 900,
          kcal: 180,
        ),
      );
      return id;
    }

    Widget card(PublicProfile me, String id, {ValueChanged<CrewRun>? onEnd}) =>
        MaterialApp(
          home: Scaffold(
            body: CrewRunCard(
              crewId: crewId,
              runId: id,
              title: '물빛광장 5 km',
              at: tick,
              store: storeFor(me),
              onJoin: (_) {},
              onOpen: (_) {},
              onEndTeam: onEnd ?? (_) {},
            ),
          ),
        );

    testWidgets('팀장에게만 달리는 인원 줄 옆에 팀 끝내기가 보여요', (tester) async {
      late String id;
      await tester.runAsync(() async => id = await runningWithLead());
      CrewRun? pressed;
      await tester.pumpWidget(card(minji, id, onEnd: (r) => pressed = r));
      await tester.pumpAndSettle();
      expect(find.text('러닝 진행 중'), findsOneWidget);
      expect(find.text('1명이 함께 달리고 있어요'), findsOneWidget);
      await tester.tap(find.text('팀 끝내기'));
      expect(pressed?.id, id);

      await tester.pumpWidget(card(haeun, id));
      await tester.pumpAndSettle();
      expect(find.text('1명이 함께 달리고 있어요'), findsOneWidget);
      expect(find.text('팀 끝내기'), findsNothing);
    });

    testWidgets('확인 창은 결과 화면과 같아요', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () => confirmEndTeam(context, 3),
              child: const Text('열기'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('열기'));
      await tester.pumpAndSettle();
      expect(find.text('팀을 끝낼까요?'), findsOneWidget);
      expect(find.textContaining('아직 달리는 3명은'), findsOneWidget);
    });
  });

  group('튄 위치 거르기', () {
    List<(double, double)> north(int n) => [
      for (var i = 0; i < n; i++) (37.5 + 15 / 111000 * i, 127.0),
    ];

    test('혼자 멀리 튀었다 돌아온 점은 길에서 빼고, 멀리 이동해 이어진 길은 그대로 둬요', () {
      final route = north(10);
      final jumped = [...route.take(5), (37.53, 127.03), ...route.skip(5)];
      expect(dropSpikes(jumped), route);
      final moved = [
        ...route.take(5),
        for (final p in route.skip(5)) (p.$1 + 0.03, p.$2),
      ];
      expect(dropSpikes(moved), moved);
    });

    test('받은 실시간 위치가 튀었으면 길의 마지막 점에 둬요', () {
      final route = north(5);
      final live = RtdbLive.fromState(
        'u2',
        {
          'km': 0.1,
          'sec': 30,
          'paused': false,
          'lat': 37.53,
          'lng': 127.03,
          'at': 1,
        },
        [for (final p in route) RtdbLive.pointText(p)],
      );
      expect(live.position, live.route.last);
      expect(live.route, hasLength(route.length));
      expect(live, isA<LiveRun>());
    });
  });
}
