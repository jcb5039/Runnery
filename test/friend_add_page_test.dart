import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:runnery_new/friends/add/friend_add_page.dart';
import 'package:runnery_new/friends/data/crew_store.dart';
import 'package:runnery_new/friends/data/friend_store.dart';

import 'support/fake_crew_backend.dart';
import 'support/fake_friend_backend.dart';

/// 18 친구 추가(수정본): 내 친구 바로가기, 알 수도 있는 사람(같은 크루원), 아이디 복사.
void main() {
  const minji = PublicProfile(uid: 'u1', name: '김민지', id: 'minji_run');
  const haeun = PublicProfile(uid: 'u2', name: '박하은', id: 'haeun_run');
  const seojun = PublicProfile(uid: 'u3', name: '이서준', id: 'seojun_k');

  testWidgets('같은 크루인데 친구가 아닌 사람에게 친구 요청, 내 친구 바로가기, 아이디 복사', (tester) async {
    late FakeFriendBackend server;
    late FriendStore friends;
    late CrewStore crew;
    await tester.runAsync(() async {
      server = FakeFriendBackend()
        ..profilesByUid[minji.uid] = minji
        ..profilesByUid[haeun.uid] = haeun
        ..profilesByUid[seojun.uid] = seojun
        ..friends[minji.uid] = {haeun.uid, seojun.uid}
        ..friends[haeun.uid] = {minji.uid}
        ..friends[seojun.uid] = {minji.uid};
      final crews = FakeCrewBackend(server);
      crew = CrewStore(backend: crews, me: () => minji);
      crews.actor = minji.uid;
      await crew.create('여의도 퇴근런', [haeun, seojun]);
      for (final p in [haeun, seojun]) {
        final s = CrewStore(backend: crews, me: () => p)..start();
        await Future<void>.delayed(Duration.zero);
        await s.accept(s.invites.single);
      }
      // 이서준과는 크루만 같고 친구는 끊겼습니다.
      server.friends[minji.uid] = {haeun.uid};
      server.friends[seojun.uid] = {};
      crew.start();
      await Future<void>.delayed(Duration.zero);
      friends = FriendStore(backend: server, me: () => minji);
      await friends.refresh();
    });

    await tester.pumpWidget(
      MaterialApp(
        home: FriendAddPage(store: friends, crew: crew),
      ),
    );
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    await tester.pumpAndSettle();

    expect(find.text('알 수도 있는 사람'), findsOneWidget);
    expect(find.text('@seojun_k · 여의도 퇴근런 크루원'), findsOneWidget);
    // 이미 친구인 박하은은 나오지 않아요.
    expect(find.textContaining('@haeun_run ·'), findsNothing);

    await tester.tap(find.text('친구 요청'));
    await tester.pumpAndSettle();
    expect(server.requests, contains((minji.uid, seojun.uid)));
    expect(find.text('요청됨'), findsOneWidget);

    await tester.ensureVisible(find.text('아이디 복사'));
    await tester.pumpAndSettle();
    expect(find.text('내 아이디 @minji_run 를 알려 주세요'), findsOneWidget);
    // 복사한 글자를 받아 둡니다(테스트에는 진짜 클립보드가 없어서).
    String? copied;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          copied = (call.arguments as Map)['text'] as String?;
        }
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
    await tester.tap(find.text('아이디 복사'));
    await tester.pumpAndSettle();
    expect(find.text('복사했어요'), findsOneWidget);
    expect(copied, contains('@minji_run'));

    await tester.ensureVisible(find.text('내 친구'));
    await tester.pumpAndSettle();
    expect(find.text('1명'), findsOneWidget);
    await tester.tap(find.text('내 친구'));
    await tester.pumpAndSettle();
    expect(find.text('이번 주 거리순'), findsOneWidget);
  });
}
