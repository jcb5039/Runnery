import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:runnery_new/friends/crew/crew_team_result_page.dart';
import 'package:runnery_new/friends/data/crew_store.dart';
import 'package:runnery_new/friends/data/friend_store.dart';

import 'support/fake_crew_backend.dart';
import 'support/fake_friend_backend.dart';

/// 17-6·17-6-1 함께 달린 기록: 순위 계산과 화면.
void main() {
  const minji = PublicProfile(uid: 'u1', name: '김민지', id: 'minji_run');
  const haeun = PublicProfile(uid: 'u2', name: '박하은', id: 'haeun_run');
  const seojun = PublicProfile(uid: 'u3', name: '이서준', id: 'seojun_k');

  const done = {
    'u1': CrewTeamEntry(distanceKm: 5.08, movingSeconds: 1900, finished: true),
    'u2': CrewTeamEntry(distanceKm: 5.12, movingSeconds: 1966, finished: true),
    'u3': CrewTeamEntry(distanceKm: 5.31, movingSeconds: 1720, finished: true),
  };

  group('순위', () {
    test('종합은 세 순위를 더해 합이 작은 사람부터, 합이 같으면 같은 순위예요', () {
      // 페이스순 u3·u1·u2, 거리순 u3·u2·u1, 시간순 u2·u1·u3
      // → 합 u3: 1+1+3=5, u1: 2+3+2=7, u2: 3+2+1=6
      final rows = rankTeam(done, TeamSort.overall);
      expect([for (final r in rows) r.uid], ['u3', 'u2', 'u1']);
      expect([for (final r in rows) r.rank], [1, 2, 3]);
      expect(TeamSort.values.first, TeamSort.overall);
      expect(TeamSort.overall.label, '종합');

      const tie = {
        'a': CrewTeamEntry(distanceKm: 5, movingSeconds: 1800),
        'b': CrewTeamEntry(distanceKm: 4, movingSeconds: 1200),
        'z': CrewTeamEntry(distanceKm: 0, movingSeconds: 0),
      };
      // a: 페이스 2위·거리 1위·시간 1위 = 4, b: 1위·2위·2위 = 5. 거의 안 달린 z는 맨 뒤예요.
      final t = rankTeam(tie, TeamSort.overall);
      expect(t.last.uid, 'z');
    });

    test('페이스순은 빠른 사람부터, 거리순·시간순은 큰 값부터', () {
      List<String> order(TeamSort s) => [
        for (final r in rankTeam(done, s)) r.uid,
      ];
      expect(order(TeamSort.pace), ['u3', 'u1', 'u2']);
      expect(order(TeamSort.distance), ['u3', 'u2', 'u1']);
      expect(order(TeamSort.time), ['u2', 'u1', 'u3']);
    });

    test('같은 값이면 같은 순위, 다음 사람은 그만큼 건너뛰어요', () {
      const team = {
        'a': CrewTeamEntry(distanceKm: 4.8, movingSeconds: 1800),
        'b': CrewTeamEntry(distanceKm: 4.6, movingSeconds: 1800),
        'c': CrewTeamEntry(
          distanceKm: 5.3,
          movingSeconds: 1720,
          finished: true,
        ),
      };
      expect(
        [for (final r in rankTeam(team, TeamSort.time)) r.rank],
        [1, 1, 3],
      );
    });

    test('거의 안 달린 사람은 페이스가 없고 페이스순 맨 뒤예요', () {
      const team = {
        'a': CrewTeamEntry(distanceKm: 0, movingSeconds: 0),
        'b': CrewTeamEntry(distanceKm: 3, movingSeconds: 1200, finished: true),
      };
      expect(teamPace(team['a']!), isNull);
      expect(rankTeam(team, TeamSort.pace).map((r) => r.uid), ['b', 'a']);
    });

    test('시간 글자', () {
      expect(teamClock(1720), '28:40');
      expect(teamClock(3912), '1:05:12');
      expect(teamMinutes(const Duration(minutes: 35)), '35분');
      expect(teamMinutes(const Duration(minutes: 65)), '1시간 5분');
      expect(teamMinutes(const Duration(minutes: 120)), '2시간');
    });
  });

  group('화면', () {
    late FakeCrewBackend crews;
    late String crewId;
    final tick = DateTime(2026, 10, 24, 21);

    Future<void> setUpRun(
      Map<String, CrewTeamEntry> team, {
      List<String> groups = const [],
      Map<String, int> groupOf = const {},
    }) async {
      final server = FakeFriendBackend()
        ..profilesByUid[minji.uid] = minji
        ..profilesByUid[haeun.uid] = haeun
        ..profilesByUid[seojun.uid] = seojun
        ..friends[minji.uid] = {haeun.uid, seojun.uid}
        ..friends[haeun.uid] = {minji.uid}
        ..friends[seojun.uid] = {minji.uid};
      crews = FakeCrewBackend(server)..clock = () => tick;
      final store = CrewStore(
        backend: crews,
        me: () => minji,
        clock: () => tick,
      );
      crews.actor = minji.uid;
      crewId = await store.create('여의도 퇴근런', [haeun, seojun]);
      for (final p in [haeun, seojun]) {
        final s = CrewStore(backend: crews, me: () => p, clock: () => tick)
          ..start();
        await Future<void>.delayed(Duration.zero);
        await s.accept(s.invites.single);
      }
      crews.runs['$crewId/r1'] = CrewRun(
        id: 'r1',
        crewId: crewId,
        host: minji.uid,
        title: '물빛광장 5 km 같이 뛰어요',
        members: const ['u1', 'u3', 'u2'],
        colors: const {'u1': 0, 'u3': 2, 'u2': 8},
        status: CrewRunStatus.ended,
        startedAt: DateTime(2026, 10, 24, 20, 2),
        endedAt: DateTime(2026, 10, 24, 20, 37),
        team: team,
        groups: groups,
        groupOf: groupOf,
      );
      CrewStore.instance = store;
    }

    Future<void> open(WidgetTester tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: CrewTeamResultPage(
            crewId: 'c',
            runId: 'r1',
            crewName: '여의도 퇴근런',
          ),
        ),
      );
    }

    testWidgets('모두 끝낸 기록: 요약, 정렬, 크루 채팅방에 공유', (tester) async {
      await tester.runAsync(() => setUpRun(done));
      await tester.pumpWidget(
        MaterialApp(
          home: CrewTeamResultPage(
            crewId: crewId,
            runId: 'r1',
            crewName: '여의도 퇴근런',
          ),
        ),
      );
      await tester.runAsync(() => Future<void>.delayed(Duration.zero));
      await tester.pump();

      expect(find.text('여의도 퇴근런 · 함께 달리기'), findsOneWidget);
      expect(find.text('물빛광장 5 km 같이 뛰어요'), findsOneWidget);
      expect(find.text('3명 참여'), findsOneWidget);
      expect(find.textContaining('35분'), findsOneWidget);
      expect(find.text('오후 8:02 함께 출발 · 오후 8:37 팀 종료'), findsOneWidget);
      expect(find.text('팀 종료 시점까지의 기록이에요'), findsNothing);

      // 처음은 '종합': 이서준(합 5) → 박하은(6) → 김민지(7).
      // 이름은 지도 아래 칩에도 있어서, 목록(뒤쪽) 것을 봅니다.
      await tester.scrollUntilVisible(find.text('완료'), 200);
      Offset at(String text) => tester.getTopLeft(find.text(text).last);
      expect(at('이서준').dy, lessThan(at('박하은').dy));
      expect(at('박하은').dy, lessThan(at('김민지').dy));
      expect(find.textContaining('종합은 페이스·거리·시간 순위를 더해'), findsOneWidget);

      // 페이스순: 이서준(5'24") 1위, 김민지가 박하은보다 앞.
      await tester.tap(find.text('페이스순'));
      await tester.pump();
      expect(at('김민지').dy, lessThan(at('박하은').dy));
      expect(find.text("5'24\""), findsOneWidget);

      // 시간순: 박하은(32:46) 1위.
      await tester.tap(find.text('시간순'));
      await tester.pump();
      expect(at('박하은').dy, lessThan(at('이서준').dy));

      await tester.tap(find.text('크루 채팅방에 공유'));
      await tester.runAsync(() => Future<void>.delayed(Duration.zero));
      await tester.pump();
      expect(find.text('공유했어요'), findsOneWidget);
      expect(
        crews.messagesById[crewId]!.last.text,
        contains('물빛광장 5 km 같이 뛰어요'),
      );
      // 채팅방에는 시안 E 카드로 올라가요(2026-12-05).
      expect(crews.messagesById[crewId]!.last.kind, CrewMessageKind.share);
      expect(crews.messagesById[crewId]!.last.runId, isNotNull);
    });

    testWidgets('큰 모집: 조를 고르면 그 조의 순위만 보이고, 전체에서는 이름 옆에 조가 붙어요', (
      tester,
    ) async {
      await tester.runAsync(
        () => setUpRun(
          done,
          groups: const ['상위팀', '하위팀'],
          groupOf: const {'u1': 0, 'u3': 0, 'u2': 1},
        ),
      );
      await tester.pumpWidget(
        MaterialApp(
          home: CrewTeamResultPage(
            crewId: crewId,
            runId: 'r1',
            crewName: '여의도 퇴근런',
          ),
        ),
      );
      await tester.runAsync(() => Future<void>.delayed(Duration.zero));
      await tester.pump();

      expect(find.text('전체'), findsOneWidget);
      expect(find.text('3명 참여'), findsOneWidget);
      // '전체'는 사람이 많을 수 있어 경로 칩 대신 조를 고르고, 순위 줄에 조가 붙어요.
      expect(find.text('닉네임을 누르면 그 팀원의 경로만 진하게 보여요'), findsNothing);
      await tester.scrollUntilVisible(find.text('완료'), 200);
      expect(find.text('팀원별 기록'), findsOneWidget);
      // 박하은 줄 옆에 '하위팀'이 붙어요.
      double y(String text) => tester.getCenter(find.text(text).last).dy;
      expect((y('하위팀') - y('박하은')).abs(), lessThan(4));

      // 맨 위로 올라가 조 고르기에서 '상위팀'을 눌러요.
      await tester.drag(find.byType(ListView), const Offset(0, 3000));
      await tester.pumpAndSettle();
      await tester.tap(find.text('상위팀').first);
      await tester.pump();
      await tester.scrollUntilVisible(find.text('완료'), 200);
      expect(find.text('상위팀 기록'), findsOneWidget);
      // 상위팀(김민지·이서준)만 순위에 있고, 박하은(하위팀)은 없어요.
      expect(find.text('박하은'), findsNothing);
      expect(find.text('이서준'), findsWidgets);
      expect(find.text('닉네임을 누르면 그 팀원의 경로만 진하게 보여요'), findsOneWidget);
    });

    testWidgets('아직 달리던 사람이 있을 때 끝난 기록: 안내와 종료 시점 기록 표시', (tester) async {
      await tester.runAsync(
        () => setUpRun({
          ...done,
          'u1': const CrewTeamEntry(distanceKm: 4.81, movingSeconds: 1800),
          'u2': const CrewTeamEntry(distanceKm: 4.69, movingSeconds: 1800),
        }),
      );
      await tester.pumpWidget(
        MaterialApp(
          home: CrewTeamResultPage(crewId: crewId, runId: 'r1'),
        ),
      );
      await tester.runAsync(() => Future<void>.delayed(Duration.zero));
      await tester.pump();

      expect(find.text('크루 · 함께 달리기'), findsOneWidget);
      expect(find.text('팀 종료 시점까지의 기록이에요'), findsOneWidget);
      await tester.scrollUntilVisible(find.text('완료'), 200);
      expect(find.text('종료 시점 기록'), findsNWidgets(2));
      expect(find.textContaining('빈 점은 팀 종료 시점 위치'), findsOneWidget);
    });

    testWidgets('없는 기록이면 안내만', (tester) async {
      await tester.runAsync(() => setUpRun(done));
      await open(tester);
      await tester.runAsync(() => Future<void>.delayed(Duration.zero));
      await tester.pump();
      expect(find.text('기록을 찾을 수 없어요'), findsOneWidget);
    });

    testWidgets('이름을 누르면 경로가 없는 사람은 안내, 크게 보기는 열고 닫으면 고른 사람이 이어져요', (
      tester,
    ) async {
      await tester.runAsync(() async {
        await setUpRun(done);
        // 이서준만 경로가 남았고, 김민지·박하은은 짧게 달려 경로가 없어요.
        crews.routesByRun['$crewId/r1'] = {
          'u3': const CrewRunRoute(
            uid: 'u3',
            color: 2,
            points: [(37.52, 126.93), (37.53, 126.94)],
          ),
        };
      });
      await tester.pumpWidget(
        MaterialApp(
          home: CrewTeamResultPage(crewId: crewId, runId: 'r1'),
        ),
      );
      await tester.runAsync(() => Future<void>.delayed(Duration.zero));
      await tester.pump();

      // 지도 아래 칩(앞쪽)을 눌러요.
      await tester.tap(find.text('박하은').first);
      await tester.pump();
      expect(find.text('짧게 달려서 경로가 남지 않았어요'), findsOneWidget);
      await tester.pump(const Duration(seconds: 3));
      expect(find.text('짧게 달려서 경로가 남지 않았어요'), findsNothing);

      await tester.tap(find.byTooltip('지도 크게 보기'));
      await tester.pumpAndSettle();
      expect(find.byType(CrewRouteMapPage), findsOneWidget);
      await tester.tap(
        find.descendant(
          of: find.byType(CrewRouteMapPage),
          matching: find.text('이서준'),
        ),
      );
      await tester.pump();
      await tester.tap(find.byTooltip('닫기'));
      await tester.pumpAndSettle();
      expect(find.byType(CrewRouteMapPage), findsNothing);
      // 큰 지도에서 고른 이서준이 작은 지도 칩에서도 골라져 있어요.
      final chip = tester.widget<TeamRouteChip>(
        find.widgetWithText(TeamRouteChip, '이서준'),
      );
      expect(chip.selected, isTrue);
    });
  });
}
