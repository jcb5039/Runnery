import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:runnery_new/friends/data/crew_store.dart';
import 'package:runnery_new/friends/data/friend_store.dart';
import 'package:runnery_new/friends/data/together_store.dart';
import 'package:runnery_new/friends/notifications/friend_notifications_page.dart';
import 'package:runnery_new/profile/setting/profile_setting.dart';
import 'package:runnery_new/record/models/running_record.dart';

import 'support/fake_crew_backend.dart';
import 'support/fake_friend_backend.dart';

/// 17-19 알림(수정본): 크루 함께 달리기 열림·마침, 새 친구, 퀘스트, 오늘·이번 주 묶음, 모두 읽음.
void main() {
  const minji = PublicProfile(uid: 'u1', name: '김민지', id: 'minji_run');
  const haeun = PublicProfile(uid: 'u2', name: '박하은', id: 'haeun_run');
  const seojun = PublicProfile(uid: 'u3', name: '이서준', id: 'seojun_k');
  // 2026-10-24(토) 정오. 이번 주는 10-19(월)부터.
  final now = DateTime(2026, 10, 24, 12);

  tearDown(() => ProfileSettings.instance.noticesReadAt = null);

  testWidgets('여러 알림을 오늘·이번 주로 묶고, 모두 읽음을 누르면 빨간 점이 사라져요', (tester) async {
    late FriendStore friends;
    late CrewStore crew;
    late TogetherStore together;
    late String crewId;
    await tester.runAsync(() async {
      final server = FakeFriendBackend()
        ..profilesByUid[minji.uid] = minji
        ..profilesByUid[haeun.uid] = haeun
        ..profilesByUid[seojun.uid] = seojun
        ..friends[minji.uid] = {haeun.uid, seojun.uid}
        ..friends[haeun.uid] = {minji.uid}
        ..friends[seojun.uid] = {minji.uid};
      server.clock = () => now;
      // 이서준과는 화요일에 친구가 됐어요.
      server.friendSince['u1/u3'] = DateTime(2026, 10, 20, 9);
      final crews = FakeCrewBackend(server)..clock = () => now;
      crew = CrewStore(backend: crews, me: () => minji, clock: () => now);
      crews.actor = minji.uid;
      crewId = await crew.create('반포 저녁런', [haeun]);
      final b = CrewStore(backend: crews, me: () => haeun, clock: () => now)
        ..start();
      await Future<void>.delayed(Duration.zero);
      await b.accept(b.invites.single);
      crews.runs['$crewId/open'] = CrewRun(
        id: 'open',
        crewId: crewId,
        host: haeun.uid,
        title: '반포대교 한 바퀴 뛰어요',
        members: const ['u2'],
        createdAt: DateTime(2026, 10, 24, 10, 55),
      );
      crews.runs['$crewId/ended'] = CrewRun(
        id: 'ended',
        crewId: crewId,
        host: haeun.uid,
        title: '물빛광장',
        members: const ['u2', 'u1'],
        status: CrewRunStatus.ended,
        startedAt: DateTime(2026, 10, 22, 20),
        endedAt: DateTime(2026, 10, 22, 20, 35),
        team: const {
          'u2': CrewTeamEntry(distanceKm: 2.1, movingSeconds: 900),
          'u1': CrewTeamEntry(distanceKm: 2.01, movingSeconds: 900),
        },
      );
      crew.start();
      await Future<void>.delayed(Duration.zero);
      friends = FriendStore(backend: server, me: () => minji, clock: () => now);
      together = TogetherStore(
        backend: server,
        me: () => minji,
        records: () async => const [],
        clock: () => now,
      );
    });
    tester.view.physicalSize = const Size(390, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      MaterialApp(
        home: FriendNotificationsPage(
          friends: friends,
          together: together,
          crew: crew,
          // 오늘 아침 러닝 260 kcal → 퀘스트 단계 달성.
          records: () async => [
            RunningRecord(
              id: 'r1',
              startedAt: DateTime(2026, 10, 24, 7, 30),
              distanceKm: 4.2,
              movingSeconds: 1800,
              calories: 260,
              caloriesKcal: 260,
              route: const [],
            ),
          ],
        ),
      ),
    );
    for (var i = 0; i < 3; i++) {
      await tester.runAsync(() => Future<void>.delayed(Duration.zero));
      await tester.pump();
    }

    expect(find.text('오늘'), findsOneWidget);
    expect(find.text('이번 주'), findsOneWidget);
    expect(find.text('10월 19일 – 23일'), findsOneWidget);
    expect(find.text('크루 · 반포 저녁런'), findsNWidgets(2));
    expect(find.textContaining('함께 달리기를 열었어요'), findsOneWidget);
    expect(find.text('참여하러 가기'), findsOneWidget);
    expect(find.textContaining('2명이 함께 4.11 km를 달렸어요'), findsOneWidget);
    expect(find.textContaining('님과 친구가 됐어요'), findsOneWidget);
    expect(find.text('퀘스트'), findsOneWidget);
    expect(find.textContaining('달성! 오늘 러닝으로 260 kcal'), findsOneWidget);
    expect(find.textContaining('새 알림'), findsOneWidget);

    await tester.tap(find.text('모두 읽음'));
    await tester.pump();
    expect(find.text('모두 읽었어요'), findsOneWidget);
    expect(ProfileSettings.instance.noticesReadAt, now);
  });
}
