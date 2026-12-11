import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jump/friends/crew/crew_lead_notice.dart';
import 'package:jump/friends/crew/crew_room_page.dart';
import 'package:jump/friends/crew/crew_run_pages.dart';
import 'package:jump/friends/data/crew_store.dart';
import 'package:jump/friends/data/friend_models.dart' show LiveRun;
import 'package:jump/friends/data/friend_store.dart';
import 'package:jump/friends/data/together_live.dart';
import 'package:jump/profile/setting/profile_setting.dart';

import 'support/fake_crew_backend.dart';
import 'support/fake_friend_backend.dart';

/// 크루 3-2: 모집 열기·참여·대기실(색, 나가기, 팀장이 나가면 닫힘), 20명 넘는 큰 모집(조).
void main() {
  const minji = PublicProfile(uid: 'u1', name: '김민지', id: 'minji_run');
  const haeun = PublicProfile(uid: 'u2', name: '박하은', id: 'haeun_run');
  const seojun = PublicProfile(uid: 'u3', name: '이서준', id: 'seojun_k');

  late FakeFriendBackend server;
  late FakeCrewBackend crews;
  late String crewId;
  var tick = DateTime(2026, 10, 24, 19);
  DateTime now() => tick = tick.add(const Duration(minutes: 1));

  CrewStore storeFor(PublicProfile me) =>
      CrewStore(backend: crews, me: () => me, clock: () => tick);

  /// 가짜 서버 함수는 누가 불렀는지 알아야 해서, 부르기 전에 정합니다.
  Future<T> as<T>(PublicProfile who, Future<T> Function() task) {
    crews.actor = who.uid;
    return task();
  }

  Future<void> settle() => Future<void>.delayed(Duration.zero);

  Future<void> setUpCrew() async {
    server = FakeFriendBackend()
      ..profilesByUid[minji.uid] = minji
      ..profilesByUid[haeun.uid] = haeun
      ..profilesByUid[seojun.uid] = seojun
      ..friends[minji.uid] = {haeun.uid, seojun.uid}
      ..friends[haeun.uid] = {minji.uid}
      ..friends[seojun.uid] = {minji.uid};
    crews = FakeCrewBackend(server)..clock = now;
    final a = storeFor(minji);
    crewId = await a.create('반포 저녁런', [haeun, seojun]);
    for (final p in [haeun, seojun]) {
      final s = storeFor(p)..start();
      await settle();
      await s.accept(s.invites.single);
    }
  }

  group('저장소', () {
    setUp(setUpCrew);

    test('모집을 열면 채팅방에 카드가 올라가고, 한 사람은 하나만 열어요', () async {
      final a = storeFor(minji);
      final id = await as(minji, () => a.openRun(crewId, '반포대교 한 바퀴'));
      final card = crews.messagesById[crewId]!.last;
      expect(card.kind, CrewMessageKind.run);
      expect(card.runId, id);
      expect(card.text, '반포대교 한 바퀴');
      expect(
        () => as(minji, () => a.openRun(crewId, '또 열기')),
        throwsA(isA<FriendException>()),
      );
      expect(
        () => as(minji, () => a.openRun(crewId, '가' * 21)),
        throwsA(isA<FriendException>()),
      );
    });

    test('참여하면 다른 색을 받고, 다른 모집에는 동시에 못 들어가요', () async {
      final a = storeFor(minji), b = storeFor(haeun), c = storeFor(seojun);
      final first = await as(minji, () => a.openRun(crewId, '첫 모집'));
      final second = await as(seojun, () => c.openRun(crewId, '두 번째 모집'));
      final run1 = crews.runs['$crewId/$first']!;
      await as(haeun, () => b.joinRun(run1));
      final joined = crews.runs['$crewId/$first']!;
      expect(joined.members, [minji.uid, haeun.uid]);
      expect(joined.colorOf(haeun.uid), isNot(joined.colorOf(minji.uid)));
      expect(
        () => as(haeun, () => b.joinRun(crews.runs['$crewId/$second']!)),
        throwsA(isA<FriendException>()),
      );
    });

    test('차단한 사람이 연 모집에는 참여할 수 없어요', () async {
      final a = storeFor(minji), b = storeFor(haeun);
      final id = await as(minji, () => a.openRun(crewId, '모집'));
      server.blocks[haeun.uid] = {minji.uid};
      expect(
        () => as(haeun, () => b.joinRun(crews.runs['$crewId/$id']!)),
        throwsA(isA<FriendException>()),
      );
    });

    test('들어오면 바로 시작할 수 있고, 팀원은 언제든 나가며, 팀장이 나가면 모집이 닫혀 모두 풀려나요', () async {
      final a = storeFor(minji), b = storeFor(haeun), c = storeFor(seojun);
      final id = await as(minji, () => a.openRun(crewId, '모집'));
      String key() => '$crewId/$id';
      await as(haeun, () => b.joinRun(crews.runs[key()]!));
      await as(seojun, () => c.joinRun(crews.runs[key()]!));
      // 준비 완료 없이 바로 시작할 수 있어요(2026-12-05).
      expect(crews.runs[key()]!.canStart, isTrue);
      await as(seojun, () => c.leaveRun(crews.runs[key()]!));
      expect(crews.runs[key()]!.members, [minji.uid, haeun.uid]);
      await as(minji, () => a.leaveRun(crews.runs[key()]!));
      // 닫힌 모집은 서버에서 지워져요.
      expect(crews.runs[key()], isNull);
      expect(crews.runnerLocks, isEmpty);
      // 닫히면 둘 다 새 모집을 열 수 있어요.
      await as(haeun, () => b.openRun(crewId, '새 모집'));
    });

    testWidgets('팀원은 고른 색으로 보이고, 먼저 끝내도 지나간 길이 끝난 자리까지 남아요', (tester) async {
      final a = storeFor(minji), b = storeFor(haeun);
      late String key, runId;
      await tester.runAsync(() async {
        runId = await as(minji, () => a.openRun(crewId, '반포대교'));
        key = '$crewId/$runId';
        await as(haeun, () => b.joinRun(crews.runs[key]!));
        await as(haeun, () => b.setRunColor(crews.runs[key]!, 6));
        await as(minji, () => a.startRun(crews.runs[key]!));
      });
      final runner = TogetherLive.channel(b.liveChannel(crewId, runId))
        ..start();
      final watcher = TogetherLive.channel(a.liveChannel(crewId, runId))
        ..start();
      runner.update(
        meters: 800,
        moving: const Duration(minutes: 4),
        paused: false,
        position: (37.5, 127.0),
        routePoint: (37.5, 127.0),
      );
      await tester.pump(TogetherLive.interval);
      runner.update(
        meters: 1000,
        moving: const Duration(minutes: 5),
        paused: false,
        position: (37.5003, 127.0),
        routePoint: (37.5003, 127.0),
      );
      // 끝내면 마지막 자리까지 한 번 더 올리고, 지우지 않아요. 직전에 올린 지 2초가 안 됐으면 2초를 채운 뒤
      // 올려서(RTDB 규칙이 2초 안에 다시 보낸 상태를 받지 않음) 실제 시간으로 기다립니다.
      await tester.runAsync(runner.close);
      await tester.runAsync(
        () => as(
          haeun,
          () => b.finishRun(
            crewId,
            runId,
            recordId: 'r1',
            distanceKm: 1,
            movingSeconds: 300,
            kcal: 60,
          ),
        ),
      );
      await tester.pump();
      final live = crews.liveByRun[key]![haeun.uid]!;
      expect(live.route, [(37.5, 127.0), (37.5003, 127.0)]);
      final friend = watcher.friends.single;
      expect(friend.state, LiveFriendState.finished);
      expect(friend.color, 6);
      expect(friend.run!.route, hasLength(2));
      watcher.dispose();
    });

    test('팀이 끝나면 각자의 길이 출발·도착 200m를 잘라 팀 기록에 남고, 고른 색도 함께 남아요', () async {
      final a = storeFor(minji), b = storeFor(haeun);
      final runId = await as(minji, () => a.openRun(crewId, '반포대교'));
      final key = '$crewId/$runId';
      await as(haeun, () => b.joinRun(crews.runs[key]!));
      await as(haeun, () => b.setRunColor(crews.runs[key]!, 6));
      await as(minji, () => a.startRun(crews.runs[key]!));
      expect(await a.runRoutes(crewId, runId), isEmpty);

      // 박하은이 북쪽으로 1km(50m마다 점) 달리는 중이에요.
      final route = [
        for (var i = 0; i <= 20; i++) (37.5 + 50 / 111000 * i, 127.0),
      ];
      await crews.setRunLive(
        crewId,
        runId,
        LiveRun(uid: haeun.uid, distanceKm: 1, route: route),
      );
      await as(minji, () => a.endTeam(crewId, runId));

      final routes = await a.runRoutes(crewId, runId);
      final hers = routes[haeun.uid]!;
      expect(hers.color, 6);
      expect(hers.points.first, isNot(route.first));
      expect(hers.points.last, isNot(route.last));
      expect(hers.points, hasLength(13));
    });

    test('큰 모집: 조 이름을 크루에 기억하고, 조를 고르고 옮기며, 색은 같은 조 안에서만 막아요', () async {
      final a = storeFor(minji), b = storeFor(haeun), c = storeFor(seojun);
      final id = await as(
        minji,
        () => a.openRun(crewId, '한강 큰 모집', groups: [' 상위팀 ', '하위팀']),
      );
      String key() => '$crewId/$id';
      expect(crews.runs[key()]!.isBig, isTrue);
      expect(crews.runs[key()]!.groups, ['상위팀', '하위팀']);
      expect(crews.runs[key()]!.capacity, 40);
      // 다음 큰 모집에 미리 채우려고 크루에 기억해 둬요.
      expect(crews.crewById[crewId]!.runGroups, ['상위팀', '하위팀']);

      await as(haeun, () => b.joinRun(crews.runs[key()]!));
      await as(seojun, () => c.joinRun(crews.runs[key()]!));
      expect(crews.runs[key()]!.groupIndexOf(haeun.uid), isNull);
      await as(minji, () => a.setRunGroup(crews.runs[key()]!, 0));
      await as(haeun, () => b.setRunGroup(crews.runs[key()]!, 1));
      await as(haeun, () => b.setRunGroup(crews.runs[key()]!, 0));
      expect(crews.runs[key()]!.membersOf(0), [minji.uid, haeun.uid]);
      // 같은 조(김민지)의 색은 못 골라요.
      expect(
        () => as(
          haeun,
          () => b.setRunColor(
            crews.runs[key()]!,
            crews.runs[key()]!.colorOf(minji.uid),
          ),
        ),
        throwsA(isA<FriendException>()),
      );

      // 조를 안 고른 이서준은 출발할 때 사람이 적은 하위팀으로 들어가요.
      await as(minji, () => a.startRun(crews.runs[key()]!));
      final run = crews.runs[key()]!;
      expect(run.groupIndexOf(seojun.uid), 1);
      expect(run.sameGroup(minji.uid), [minji.uid, haeun.uid]);
    });

    test('조 이름은 2~5개, 10자까지, 겹치면 안 돼요', () async {
      final a = storeFor(minji);
      for (final groups in [
        ['하나'],
        ['1', '2', '3', '4', '5', '6'],
        ['상위팀', ' '],
        ['가' * 11, '나'],
        ['같은', '같은'],
      ]) {
        expect(
          () => as(minji, () => a.openRun(crewId, '모집', groups: groups)),
          throwsA(isA<FriendException>()),
        );
      }
    });

    test('큰 모집에서 달리는 동안에는 내 조 사람만 함께 달리는 사람으로 보고, 위치도 내 조만 받아요', () async {
      final a = storeFor(minji), b = storeFor(haeun), c = storeFor(seojun);
      final id = await as(
        minji,
        () => a.openRun(crewId, '한강', groups: ['상위팀', '하위팀']),
      );
      String key() => '$crewId/$id';
      await as(haeun, () => b.joinRun(crews.runs[key()]!));
      await as(seojun, () => c.joinRun(crews.runs[key()]!));
      await as(minji, () => a.setRunGroup(crews.runs[key()]!, 0));
      await as(haeun, () => b.setRunGroup(crews.runs[key()]!, 0));
      await as(seojun, () => c.setRunGroup(crews.runs[key()]!, 1));
      await as(minji, () => a.startRun(crews.runs[key()]!));

      final channel = a.liveChannel(crewId, id);
      final members = channel.watchMembers().listen((_) {});
      final live = channel.watchLive().listen((_) {});
      await settle();
      await settle();
      expect([for (final (uid, _) in channel.others()) uid], [haeun.uid]);
      expect(crews.watchedLiveOnly, {minji.uid, haeun.uid});
      // 가짜 서버의 지켜보기는 그만두기를 기다리면 끝나지 않아서 기다리지 않습니다.
      unawaited(members.cancel());
      unawaited(live.cancel());
    });

    test('채팅방 카드 작은 지도는 길의 점을 60개까지만 고르고, 처음·끝 점은 남겨요', () {
      final route = [for (var i = 0; i < 3000; i++) (37.5 + i / 1e5, 127.0)];
      final thin = thinRoutePoints(route);
      expect(thin, hasLength(60));
      expect(thin.first, route.first);
      expect(thin.last, route.last);
      final short = route.take(10).toList();
      expect(thinRoutePoints(short), same(short));
    });
  });

  group('화면', () {
    late FriendStore friends;
    late CrewStore store;

    setUp(() => CrewLobbyPage.defaultCheckLocation = () async => true);

    Future<void> open(WidgetTester tester, Widget page) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(MaterialApp(home: page));
      await tester.pumpAndSettle();
    }

    testWidgets('함께 시작 → 제목 → 대기실(팀장)', (tester) async {
      await tester.runAsync(setUpCrew);
      friends = FriendStore(backend: server, me: () => minji);
      store = storeFor(minji);
      crews.actor = minji.uid;
      await open(
        tester,
        CrewRoomPage(id: crewId, friends: friends, store: store),
      );

      await tester.tap(find.byTooltip('함께 시작'));
      await tester.pumpAndSettle();
      expect(find.text('최대 20명까지 함께 달릴 수 있어요'), findsOneWidget);
      expect(find.text('제목을 입력해주세요'), findsOneWidget);
      // 제목 창은 채팅방 위로 올라와요(뒤의 채팅 입력 칸 말고 창의 입력 칸).
      await tester.enterText(find.byType(TextField).last, '물빛광장 5 km 같이 뛰어요');
      await tester.pump();
      await tester.tap(find.widgetWithText(FilledButton, '만들기'));
      await tester.pumpAndSettle();

      // 만들면 바로 대기실이고, 색 고르기 창 없이 대기실의 색 동그라미를 누르면 바로 바뀌어요.
      expect(find.byType(CrewLobbyPage), findsOneWidget);
      expect(find.text('내 색상'), findsOneWidget);
      await tester.tap(find.bySemanticsLabel('모래'));
      await tester.pumpAndSettle();
      expect(crews.runs.values.single.colorOf(minji.uid), 4);
      expect(find.bySemanticsLabel('모래, 고름'), findsOneWidget);

      expect(find.text('물빛광장 5 km 같이 뛰어요'), findsOneWidget);
      expect(find.text('내가 열었어요'), findsOneWidget);
      expect(find.text('1/20'), findsOneWidget);
      expect(find.text('명 참여'), findsOneWidget);
      // 내 이름표에는 시안처럼 '나 · 팀장'이 붙어요.
      expect(find.text('나 · 팀장'), findsOneWidget);
      // 혼자면 시작할 수 없어요.
      expect(
        tester
            .widget<FilledButton>(find.widgetWithText(FilledButton, '러닝 시작'))
            .onPressed,
        isNull,
      );

      // 팀장이 나가려고 하면 확인을 받아요.
      await tester.tap(find.byTooltip('대기실 나가기'));
      await tester.pumpAndSettle();
      expect(find.text('대기실을 나갈까요?'), findsOneWidget);
      await tester.tap(find.widgetWithText(FilledButton, '나가기'));
      await tester.pumpAndSettle();
      // 닫힌 모집은 서버에서 지워지고, 채팅방의 카드도 사라져요.
      expect(crews.runs, isEmpty);
      expect(find.text('물빛광장 5 km 같이 뛰어요'), findsNothing);
      expect(find.text('모집이 닫혔어요'), findsNothing);
    });

    testWidgets('대기실에 있는 동안 서버에 여기 있다고 걸어 두고, 나가면 거둬요', (tester) async {
      late String runId;
      await tester.runAsync(() async {
        await setUpCrew();
        crews.actor = minji.uid;
        runId = await storeFor(minji).openRun(crewId, '반포대교 한 바퀴 뛰어요');
      });
      friends = FriendStore(backend: server, me: () => haeun);
      store = storeFor(haeun);
      crews.actor = haeun.uid;
      await open(
        tester,
        CrewRoomPage(id: crewId, friends: friends, store: store),
      );
      await tester.tap(find.widgetWithText(FilledButton, '참여'));
      await tester.pumpAndSettle();
      expect(crews.lobbies, {'$runId/${haeun.uid}'});

      await tester.tap(find.byTooltip('대기실 나가기'));
      await tester.pumpAndSettle();
      expect(crews.lobbies, isEmpty);
    });

    testWidgets('팀장에게만 대기실에서 필독 안내를 띄우고, 다시 표시하지 않음을 고르면 다음엔 안 띄워요', (
      tester,
    ) async {
      CrewLeadNotice.enabled = true;
      final settings = ProfileSettings.instance;
      addTearDown(() {
        CrewLeadNotice.enabled = false;
        settings.crewLobbyNoticeHidden = false;
      });
      await tester.runAsync(setUpCrew);
      friends = FriendStore(backend: server, me: () => minji);
      store = storeFor(minji);
      crews.actor = minji.uid;
      await open(
        tester,
        CrewRoomPage(id: crewId, friends: friends, store: store),
      );
      await tester.tap(find.byTooltip('함께 시작'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).last, '물빛광장 5 km');
      await tester.pump();
      await tester.tap(find.widgetWithText(FilledButton, '만들기'));
      await tester.pumpAndSettle();

      expect(find.byType(CrewLobbyPage), findsOneWidget);
      expect(find.text('필독!'), findsOneWidget);
      expect(find.textContaining('크루 기록이 바로 저장돼요'), findsOneWidget);
      expect(find.textContaining('모두 끝낼 때까지 기록이 정리되지 않아요'), findsOneWidget);
      await tester.tap(find.text('다시 표시하지 않음'));
      await tester.pump();
      await tester.tap(find.widgetWithText(FilledButton, '확인했어요'));
      await tester.pumpAndSettle();
      expect(find.text('필독!'), findsNothing);
      expect(settings.crewLobbyNoticeHidden, isTrue);
      // 결과 화면 안내는 따로 기억해요.
      expect(settings.crewResultNoticeHidden, isFalse);
    });

    testWidgets('팀원은 대기실에서 필독 안내를 보지 않아요', (tester) async {
      CrewLeadNotice.enabled = true;
      addTearDown(() => CrewLeadNotice.enabled = false);
      await tester.runAsync(() async {
        await setUpCrew();
        crews.actor = minji.uid;
        await storeFor(minji).openRun(crewId, '반포대교 한 바퀴 뛰어요');
      });
      friends = FriendStore(backend: server, me: () => haeun);
      store = storeFor(haeun);
      crews.actor = haeun.uid;
      await open(
        tester,
        CrewRoomPage(id: crewId, friends: friends, store: store),
      );
      await tester.tap(find.widgetWithText(FilledButton, '참여'));
      await tester.pumpAndSettle();
      expect(find.byType(CrewLobbyPage), findsOneWidget);
      expect(find.text('필독!'), findsNothing);
    });

    testWidgets('위치 권한이 없으면 대기실에 안내가 보여요', (tester) async {
      CrewLobbyPage.defaultCheckLocation = () async => false;
      await tester.runAsync(() async {
        await setUpCrew();
        crews.actor = minji.uid;
        await storeFor(minji).openRun(crewId, '반포대교 한 바퀴 뛰어요');
      });
      friends = FriendStore(backend: server, me: () => haeun);
      store = storeFor(haeun);
      crews.actor = haeun.uid;
      await open(
        tester,
        CrewRoomPage(id: crewId, friends: friends, store: store),
      );
      await tester.tap(find.widgetWithText(FilledButton, '참여'));
      await tester.pumpAndSettle();
      expect(find.byType(CrewLobbyPage), findsOneWidget);
      expect(find.textContaining('위치 권한을 켜야'), findsOneWidget);
    });

    testWidgets('카드에서 참여하면 바로 대기실이고, 색을 바로 고르며, 언제든 나갈 수 있어요', (tester) async {
      late String runId;
      await tester.runAsync(() async {
        await setUpCrew();
        crews.actor = minji.uid;
        runId = await storeFor(minji).openRun(crewId, '반포대교 한 바퀴 뛰어요');
      });
      friends = FriendStore(backend: server, me: () => haeun);
      store = storeFor(haeun);
      crews.actor = haeun.uid;
      await open(
        tester,
        CrewRoomPage(id: crewId, friends: friends, store: store),
      );

      expect(find.text('반포대교 한 바퀴 뛰어요'), findsOneWidget);
      expect(find.text('1/20명 참여'), findsOneWidget);
      await tester.tap(find.widgetWithText(FilledButton, '참여'));
      await tester.pumpAndSettle();

      expect(find.text('김민지 님이 열었어요'), findsOneWidget);
      expect(find.text('2/20'), findsOneWidget);
      // 준비 완료·색 고르기 창이 없어요.
      expect(find.text('준비 완료'), findsNothing);
      expect(find.text('팀장이 시작하면 함께 출발해요'), findsOneWidget);
      // 팀장이 고른 색은 고를 수 없어요.
      expect(find.bySemanticsLabel('주황 · 김민지 님이 골랐어요'), findsOneWidget);
      await tester.tap(find.bySemanticsLabel('갈색'));
      await tester.pumpAndSettle();
      expect(crews.runs['$crewId/$runId']!.colorOf(haeun.uid), 5);

      await tester.tap(find.byTooltip('대기실 나가기'));
      await tester.pumpAndSettle();
      expect(find.byType(CrewLobbyPage), findsNothing);
      expect(crews.runs['$crewId/$runId']!.members, [minji.uid]);
    });

    testWidgets('출발하면 카드에 러닝 진행 중이 보이고, 팀이 끝나면 끝난 카드(참여 안 함)를 눌러 기록을 봐요', (
      tester,
    ) async {
      late String key;
      await tester.runAsync(() async {
        await setUpCrew();
        final a = storeFor(minji), b = storeFor(haeun);
        final runId = await as(minji, () => a.openRun(crewId, '반포대교 한 바퀴'));
        key = '$crewId/$runId';
        await as(haeun, () => b.joinRun(crews.runs[key]!));
        await as(minji, () => a.startRun(crews.runs[key]!));
      });
      // 달리기에 참여하지 않은 사람이 채팅방에서 봐요.
      friends = FriendStore(backend: server, me: () => seojun);
      store = storeFor(seojun);
      await open(
        tester,
        CrewRoomPage(id: crewId, friends: friends, store: store),
      );
      expect(find.text('러닝 진행 중'), findsOneWidget);
      expect(find.text('2명이 함께 달리고 있어요'), findsOneWidget);
      expect(find.widgetWithText(FilledButton, '참여'), findsNothing);
      expect(find.widgetWithText(FilledButton, '대기실로 가기'), findsNothing);

      await tester.runAsync(
        () => as(
          minji,
          () => storeFor(minji).endTeam(crewId, key.split('/').last),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('러닝 진행 중'), findsNothing);
      expect(find.widgetWithText(FilledButton, '대기실로 가기'), findsNothing);
      // 2026-12-05 시안 E: 달리지 않은 사람에게는 '참여 안 함'과 합친 거리가 보여요.
      expect(find.byType(CrewRunDoneCard), findsOneWidget);
      expect(find.textContaining('참여 안 함'), findsOneWidget);
      expect(find.text('2/20명 참여'), findsNothing);
      expect(find.textContaining('km 합계'), findsOneWidget);
      await tester.tap(find.byType(CrewRunDoneCard));
      await tester.pumpAndSettle();
      // 17-6 함께 달린 기록 화면이 열려요.
      expect(find.text('함께 달린 기록'), findsOneWidget);
      expect(find.text('팀원별 기록'), findsOneWidget);
    });

    testWidgets('달린 사람에게는 끝난 카드에 참여함·내 거리·경로 그림이 보이고, 공유하면 같은 카드가 하나 더 올라가요', (
      tester,
    ) async {
      late String runId;
      await tester.runAsync(() async {
        await setUpCrew();
        runId = await as(
          minji,
          () => storeFor(minji).openRun(crewId, '반포대교 한 바퀴'),
        );
        final key = '$crewId/$runId';
        crews.runs[key] = CrewRun(
          id: runId,
          crewId: crewId,
          host: minji.uid,
          title: '반포대교 한 바퀴',
          members: [minji.uid, haeun.uid],
          colors: {minji.uid: 0, haeun.uid: 12},
          status: CrewRunStatus.ended,
          startedAt: DateTime(2026, 12, 4, 19, 30),
          endedAt: DateTime(2026, 12, 4, 20, 2),
          team: {
            minji.uid: const CrewTeamEntry(
              distanceKm: 5.24,
              movingSeconds: 1880,
            ),
            haeun.uid: const CrewTeamEntry(
              distanceKm: 4.88,
              movingSeconds: 1865,
            ),
          },
        );
        crews.routesByRun[key] = {
          minji.uid: CrewRunRoute(
            uid: minji.uid,
            color: 0,
            points: const [(37.51, 126.99), (37.512, 126.995), (37.515, 127.0)],
          ),
        };
      });
      friends = FriendStore(backend: server, me: () => minji);
      store = storeFor(minji);
      await open(
        tester,
        CrewRoomPage(id: crewId, friends: friends, store: store),
      );
      await tester.runAsync(() => Future<void>.delayed(Duration.zero));
      await tester.pumpAndSettle();
      expect(find.textContaining('참여함 · '), findsOneWidget);
      expect(find.textContaining('12월 4일 (금) 오후 7:30'), findsOneWidget);
      expect(find.textContaining('5.24 km 나'), findsOneWidget);
      expect(find.textContaining('31:20'), findsOneWidget);
      // 숫자 줄이 길면 다음 줄로 넘어가고, 인원이 잘리지 않아요.
      expect(find.text('2명'), findsOneWidget);
      expect(tester.takeException(), isNull);
      expect(
        find.descendant(
          of: find.byType(CrewRunRouteThumb),
          matching: find.byType(CustomPaint),
        ),
        findsWidgets,
      );

      await tester.runAsync(
        () => as(
          minji,
          () => store.shareRun(crewId, runId, "'반포대교 한 바퀴' 함께 달린 기록"),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(CrewRunDoneCard), findsNWidgets(2));
      final shared = crews.messagesById[crewId]!.last;
      expect(shared.kind, CrewMessageKind.share);
      expect(shared.runId, runId);
    });

    // 2026-12-11: 팀이 끝나면 서버가 맨 아래에 결과 카드를 새로 올려요(doneCard). 그러면 위쪽 원래 모집
    // 카드는 '끝난 러닝이에요' 한 줄로 줄고, 결과 카드는 맨 아래 하나만 보여요. 한 줄을 눌러도 기록을 봐요.
    testWidgets('팀이 끝나 결과 카드가 맨 아래에 올라오면 원래 모집 카드는 한 줄로 줄어요', (tester) async {
      late String runId;
      await tester.runAsync(() async {
        await setUpCrew();
        runId = await as(
          minji,
          () => storeFor(minji).openRun(crewId, '반포대교 한 바퀴'),
        );
        crews.runs['$crewId/$runId'] = CrewRun(
          id: runId,
          crewId: crewId,
          host: minji.uid,
          title: '반포대교 한 바퀴',
          members: [minji.uid, haeun.uid],
          status: CrewRunStatus.ended,
          startedAt: DateTime(2026, 12, 4, 19, 30),
          endedAt: DateTime(2026, 12, 4, 20, 2),
          doneCard: true,
        );
        // 서버가 올리는 결과 카드와 같은 모양(모집을 연 사람의 공유 카드).
        await as(
          minji,
          () => storeFor(minji).shareRun(crewId, runId, '러닝이 끝났어요: 반포대교 한 바퀴'),
        );
      });
      friends = FriendStore(backend: server, me: () => seojun);
      store = storeFor(seojun);
      await open(
        tester,
        CrewRoomPage(id: crewId, friends: friends, store: store),
      );
      await tester.runAsync(() => Future<void>.delayed(Duration.zero));
      await tester.pumpAndSettle();
      expect(find.text('끝난 러닝이에요 · 반포대교 한 바퀴'), findsOneWidget);
      expect(find.byType(CrewRunDoneCard), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.tap(find.text('끝난 러닝이에요 · 반포대교 한 바퀴'));
      await tester.pumpAndSettle();
      expect(find.text('함께 달린 기록'), findsOneWidget);
    });

    // BUG-01(QA.md): 얼굴이 3개 이상이면 카드의 간격 폭이 음수가 되어 화면이 깨졌어요. 최대 20명(2026-12-03).
    for (final n in [3, 5, 10, 16, 20]) {
      for (final status in CrewRunStatus.values) {
        testWidgets('$n명 · ${status.name} 카드가 깨지지 않아요', (tester) async {
          late String key;
          await tester.runAsync(() async {
            await setUpCrew();
            final runId = await as(
              minji,
              () => storeFor(minji).openRun(crewId, '반포대교 한 바퀴'),
            );
            key = '$crewId/$runId';
            // 참여자 수와 상태만 바꾼 모집(카드가 그리는 데 필요한 값만).
            crews.runs[key] = CrewRun(
              id: runId,
              crewId: crewId,
              host: minji.uid,
              title: '반포대교 한 바퀴',
              members: [minji.uid, for (var i = 2; i <= n; i++) 'm$i'],
              status: status,
            );
          });
          friends = FriendStore(backend: server, me: () => seojun);
          store = storeFor(seojun);
          await open(
            tester,
            CrewRoomPage(id: crewId, friends: friends, store: store),
          );
          expect(tester.takeException(), isNull);
          // 끝난 모집은 인원 줄 없이 시안 E 카드로 보여요(2026-12-05).
          expect(
            find.text('$n/20명 참여'),
            status == CrewRunStatus.ended ? findsNothing : findsOneWidget,
          );
        });
      }
    }

    testWidgets('20명 이상: 조 이름을 정해 만들고, 대기실에서 조가 접혀 있다가 들어가면 펼쳐져요', (
      tester,
    ) async {
      await tester.runAsync(setUpCrew);
      friends = FriendStore(backend: server, me: () => minji);
      store = storeFor(minji)..start();
      crews.actor = minji.uid;
      await open(
        tester,
        CrewRoomPage(id: crewId, friends: friends, store: store),
      );

      await tester.tap(find.byTooltip('함께 시작'));
      await tester.pumpAndSettle();
      // 창 제목은 'OO 크루 러닝'이에요.
      expect(find.text('반포 저녁런 크루 러닝'), findsOneWidget);
      expect(find.text('20명 이하'), findsOneWidget);
      await tester.tap(find.text('20명 이상'));
      await tester.pumpAndSettle();
      // 조 이름 줄 오른쪽에 흐린 안내가 있고, 이름을 고치는 동안에는 숨어요.
      expect(find.text('터치하여 이름 변경'), findsNWidgets(2));
      // 처음 만드는 크루는 '1조, 2조'가 채워져 있어요.
      expect(find.text('2개 조'), findsOneWidget);
      expect(find.text('최대 40명 · 한 조에 20명까지 함께 달려요'), findsOneWidget);
      await tester.tap(find.text('조 추가'));
      await tester.pumpAndSettle();
      expect(find.text('최대 60명 · 한 조에 20명까지 함께 달려요'), findsOneWidget);
      await tester.enterText(find.widgetWithText(TextField, '1조'), '상위팀');
      await tester.enterText(
        find.widgetWithText(TextField, '제목을 입력해주세요'),
        '토요일 한강',
      );
      await tester.pump();
      await tester.tap(find.widgetWithText(FilledButton, '만들기'));
      await tester.pumpAndSettle();

      final run = crews.runs.values.single;
      expect(run.groups, ['상위팀', '2조', '3조']);
      expect(find.text('내가 열었어요 · 3개 조'), findsOneWidget);
      expect(find.text('1/60'), findsOneWidget);
      // 조는 모두 접혀 있고, 아직 조를 안 골라서 색 고르기도 없어요.
      expect(find.text('들어가기'), findsNWidgets(3));
      expect(find.text('내 색상'), findsNothing);

      await tester.tap(find.text('들어가기').first);
      await tester.pumpAndSettle();
      expect(crews.runs.values.single.groupIndexOf(minji.uid), 0);
      expect(find.text('내 조'), findsOneWidget);
      expect(find.text('내 색상'), findsOneWidget);
      expect(find.text('옮기기'), findsNWidgets(2));
      // 다른 조는 이름 줄을 눌러 펼쳐 볼 수 있어요.
      await tester.tap(find.text('2조'));
      await tester.pumpAndSettle();
      expect(find.text('아직 아무도 없어요'), findsOneWidget);
    });

    testWidgets('20명 이상: 지난번 조 이름이 채워져 있고, 팀원은 조를 고르기 전엔 고르라고 안내해요', (
      tester,
    ) async {
      await tester.runAsync(() async {
        await setUpCrew();
        await as(
          minji,
          () => storeFor(minji).openRun(crewId, '한강', groups: ['빠른조', '느린조']),
        );
      });
      friends = FriendStore(backend: server, me: () => haeun);
      store = storeFor(haeun);
      crews.actor = haeun.uid;
      await open(
        tester,
        CrewRoomPage(id: crewId, friends: friends, store: store),
      );
      expect(find.text('1/40명 참여'), findsOneWidget);
      expect(find.text('빠른조 · 느린조'), findsOneWidget);
      expect(find.text('참여하면 대기실에서 들어갈 조를 골라요.'), findsOneWidget);
      await tester.tap(find.widgetWithText(FilledButton, '참여'));
      await tester.pumpAndSettle();
      expect(find.text('들어갈 조를 골라주세요'), findsOneWidget);
      await tester.tap(find.text('들어가기').last);
      await tester.pumpAndSettle();
      expect(find.text('팀장이 시작하면 함께 출발해요'), findsOneWidget);
      expect(crews.runs.values.single.groupIndexOf(haeun.uid), 1);
      // 크루에 기억해 둔 이름은 다음에 만들 때 채워져요.
      expect(crews.crewById[crewId]!.runGroups, ['빠른조', '느린조']);
    });

    testWidgets('팀장이 나가면 팀원에게 모집이 닫혔다고 알려 줘요', (tester) async {
      late String runId;
      await tester.runAsync(() async {
        await setUpCrew();
        crews.actor = minji.uid;
        runId = await storeFor(minji).openRun(crewId, '모집');
        crews.actor = haeun.uid;
        await storeFor(haeun).joinRun(crews.runs['$crewId/$runId']!);
      });
      friends = FriendStore(backend: server, me: () => haeun);
      store = storeFor(haeun);
      await open(
        tester,
        CrewLobbyPage(
          crewId: crewId,
          runId: runId,
          friends: friends,
          store: store,
        ),
      );
      expect(find.byType(CrewLobbyPage), findsOneWidget);

      await tester.runAsync(() async {
        crews.actor = minji.uid;
        await storeFor(minji).leaveRun(crews.runs['$crewId/$runId']!);
        await settle();
      });
      await tester.pumpAndSettle();
      expect(find.text('모집이 닫혔어요'), findsOneWidget);
    });
  });
}
