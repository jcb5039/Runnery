import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jump/friends/crew/crew_records_page.dart';
import 'package:jump/friends/data/crew_store.dart';
import 'package:jump/friends/data/friend_store.dart';

import 'support/fake_crew_backend.dart';
import 'support/fake_friend_backend.dart';

/// 17-11-1 크루 기록: 크루 / 나 숫자, 날짜별 목록, 주간·월간·연간과 기간 바꾸기.
void main() {
  const minji = PublicProfile(uid: 'u1', name: '김민지', id: 'minji_run');
  const haeun = PublicProfile(uid: 'u2', name: '박하은', id: 'haeun_run');
  const seojun = PublicProfile(uid: 'u3', name: '이서준', id: 'seojun_k');

  CrewRun run(
    String id,
    DateTime start,
    String host,
    Map<String, double> km, {
    String crewId = 'c',
  }) => CrewRun(
    id: id,
    crewId: crewId,
    host: host,
    title: '$id 같이 뛰어요',
    members: km.keys.toList(),
    status: CrewRunStatus.ended,
    startedAt: start,
    endedAt: start.add(const Duration(minutes: 35)),
    team: {
      for (final e in km.entries)
        e.key: CrewTeamEntry(
          distanceKm: e.value,
          movingSeconds: 1800,
          finished: true,
        ),
    },
  );

  group('숫자', () {
    test('크루 거리·시간은 연 사람 기록, 내 숫자는 내 기록만', () {
      final runs = [
        run('a', DateTime(2026, 10, 22, 20), 'u3', {'u3': 4.11, 'u1': 4.0}),
        run('b', DateTime(2026, 10, 15, 20), 'u2', {'u2': 5.1, 'u3': 5.0}),
      ];
      final s = CrewStats.of(runs, 'u1');
      expect(s.runs, 2);
      expect(s.crewKm, closeTo(9.21, 1e-9));
      expect(s.crewSeconds, 3600);
      expect(s.crewPace, (3600 / 9.21).round());
      expect(s.myKm, 4.0);
      expect(s.mySeconds, 1800);
      expect(s.myPace, 450);
      expect(s.joined, 1);
      expect(CrewStats.of(const [], 'u1').crewPace, isNull);
      expect(crewRunShownKm(runs[0], 'u1'), 4.0);
      expect(crewRunShownKm(runs[1], 'u1'), 5.1);
    });
  });

  group('화면', () {
    late FakeCrewBackend crews;
    late CrewStore store;
    late Crew crew;
    final today = DateTime(2026, 11, 20, 12);

    Future<void> setUp() async {
      final server = FakeFriendBackend()
        ..profilesByUid[minji.uid] = minji
        ..profilesByUid[haeun.uid] = haeun
        ..profilesByUid[seojun.uid] = seojun
        ..friends[minji.uid] = {haeun.uid, seojun.uid}
        ..friends[haeun.uid] = {minji.uid}
        ..friends[seojun.uid] = {minji.uid};
      crews = FakeCrewBackend(server)..clock = () => today;
      store = CrewStore(backend: crews, me: () => minji, clock: () => today);
      crews.actor = minji.uid;
      final id = await store.create('여의도 퇴근런', [haeun, seojun]);
      for (final p in [haeun, seojun]) {
        final s = CrewStore(backend: crews, me: () => p, clock: () => today)
          ..start();
        await Future<void>.delayed(Duration.zero);
        await s.accept(s.invites.single);
      }
      void add(CrewRun r) => crews.runs['$id/${r.id}'] = r;
      // 이번 달(11월) 둘: 하나는 나도 달림.
      add(
        run('n1', DateTime(2026, 11, 18, 20), 'u2', {
          'u2': 5.0,
          'u1': 4.5,
        }, crewId: id),
      );
      add(
        run('n2', DateTime(2026, 11, 3, 20), 'u3', {
          'u3': 6.2,
          'u2': 6.0,
        }, crewId: id),
      );
      // 10월 31일 밤에 출발해 11월에 끝난 것은 10월 기록입니다.
      add(
        run('o1', DateTime(2026, 10, 31, 23, 50), 'u3', {
          'u3': 3.0,
          'u1': 3.1,
        }, crewId: id),
      );
      crew = (await crews.watchCrew(id).first)!;
    }

    // 숫자 칸이 8개라 화면이 길어서, 아래 목록까지 그려지게 시험 화면을 길게 둡니다.
    void tall(WidgetTester tester) {
      tester.view.physicalSize = const Size(800, 2400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
    }

    Future<void> settle(WidgetTester tester) async {
      await tester.runAsync(() => Future<void>.delayed(Duration.zero));
      await tester.pump();
    }

    testWidgets('이번 달 숫자와 목록, 이전 달로 가기, 줄을 누르면 팀 기록', (tester) async {
      tall(tester);
      await tester.runAsync(setUp);
      await tester.pumpWidget(
        MaterialApp(
          home: CrewRecordsPage(crew: crew, store: store),
        ),
      );
      await settle(tester);

      expect(find.text('여의도 퇴근런'), findsOneWidget);
      expect(find.text('멤버 3명'), findsOneWidget);
      expect(find.text('2026년 11월'), findsOneWidget);
      expect(find.text('크루 누적 거리'), findsOneWidget);
      expect(find.text('11.20'), findsOneWidget); // 크루 누적 거리 5.0 + 6.2
      expect(find.text("5'21\""), findsOneWidget); // 크루 평균 페이스 3600초 / 11.2km
      expect(find.text('시간'), findsOneWidget); // 크루 총 달린 시간 1시간 0분
      expect(find.text('4.50'), findsWidgets); // 내가 달린 거리, 18일 줄
      expect(find.text("6'40\""), findsOneWidget); // 내 평균 페이스
      expect(find.text('30'), findsOneWidget); // 내 총 달린 시간 30분
      expect(find.text('2번'), findsOneWidget);
      expect(find.text('11월 18일 (수)'), findsOneWidget);
      expect(find.text('나도 달렸어요'), findsOneWidget);
      expect(find.text('참여 안 함'), findsOneWidget);
      expect(find.text('6.20'), findsWidgets); // 내가 안 달린 날은 연 사람 기록

      // 다음 달은 아직 없어 눌러도 그대로입니다.
      await tester.tap(find.byTooltip('다음 달'));
      await settle(tester);
      expect(find.text('2026년 11월'), findsOneWidget);

      await tester.tap(find.byTooltip('이전 달'));
      await settle(tester);
      expect(find.text('2026년 10월'), findsOneWidget);
      expect(find.text('10월 31일 (토)'), findsOneWidget);
      expect(find.text('3.10'), findsWidgets);

      await tester.tap(find.text('10월 31일 (토)'));
      await tester.pumpAndSettle();
      await settle(tester);
      expect(find.text('o1 같이 뛰어요'), findsOneWidget);
    });

    testWidgets('기록이 없는 달', (tester) async {
      tall(tester);
      await tester.runAsync(setUp);
      await tester.pumpWidget(
        MaterialApp(
          home: CrewRecordsPage(crew: crew, store: store),
        ),
      );
      await settle(tester);
      await tester.tap(find.byTooltip('이전 달'));
      await settle(tester);
      await tester.tap(find.byTooltip('이전 달'));
      await settle(tester);
      expect(find.text('2026년 9월'), findsOneWidget);
      expect(find.text('이 달에는 크루로 함께 달린 기록이 없어요'), findsOneWidget);
      expect(find.text('—'), findsNWidgets(2)); // 페이스 없음
    });

    testWidgets('주간은 월요일부터, 연간은 해마다', (tester) async {
      tall(tester);
      await tester.runAsync(setUp);
      await tester.pumpWidget(
        MaterialApp(
          home: CrewRecordsPage(crew: crew, store: store),
        ),
      );
      await settle(tester);

      await tester.tap(find.text('주간'));
      await settle(tester);
      expect(find.text('11월 16일 ~ 11월 22일'), findsOneWidget);
      expect(find.text('1번'), findsOneWidget);
      expect(find.text('11월 18일 (수)'), findsOneWidget);
      expect(find.text('11월 3일 (화)'), findsNothing);
      expect(find.text("6'00\""), findsOneWidget); // 크루 5.0km 30분

      await tester.tap(find.byTooltip('다음 주'));
      await settle(tester);
      expect(find.text('11월 16일 ~ 11월 22일'), findsOneWidget);

      await tester.tap(find.text('연간'));
      await settle(tester);
      expect(find.text('2026년'), findsOneWidget);
      expect(find.text('3번'), findsOneWidget);
      expect(find.text('14.20'), findsOneWidget); // 5.0 + 6.2 + 3.0
      expect(find.text('7.60'), findsOneWidget); // 4.5 + 3.1

      await tester.tap(find.byTooltip('이전 해'));
      await settle(tester);
      expect(find.text('2025년'), findsOneWidget);
      expect(find.text('이 해에는 크루로 함께 달린 기록이 없어요'), findsOneWidget);
    });
  });
}
