import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jump/friends/data/friend_store.dart';
import 'package:jump/friends/friends_page.dart';

import 'support/fake_friend_backend.dart';

void main() {
  const minji = PublicProfile(uid: 'u1', name: '김민지', id: 'minji_run');
  const haeun = PublicProfile(uid: 'u2', name: '박하은', id: 'haeun_run');
  const seojun = PublicProfile(uid: 'u3', name: '이서준', id: 'seojun_k');

  late FakeFriendBackend server;
  late FriendStore store;

  setUp(() {
    server = FakeFriendBackend()
      ..profilesByUid[haeun.uid] = haeun
      ..profilesByUid[seojun.uid] = seojun
      ..requests.add((haeun.uid, minji.uid));
    store = FriendStore(backend: server, me: () => minji);
  });

  Future<void> open(WidgetTester tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(MaterialApp(home: FriendsPage(store: store)));
    await tester.pumpAndSettle();
  }

  testWidgets('received request shows a red dot and can be accepted', (
    tester,
  ) async {
    await open(tester);
    // 시안 17-4(수정): 친구 탭은 함께 달리기 | 크루 두 칸이고 함께 달리기가 먼저 보여요.
    expect(find.text('함께 달리기'), findsOneWidget);
    expect(find.text('크루'), findsOneWidget);
    expect(find.text('친구들의 최근 러닝'), findsNothing);
    // 친구 추가 버튼에 빨간 점만 붙습니다.
    expect(find.text('확인하기'), findsNothing);
    expect(find.byKey(const ValueKey('friend-add-dot')), findsOneWidget);
    await tester.tap(find.byTooltip('친구 추가').first);
    await tester.pumpAndSettle();

    expect(find.text('받은 친구 요청'), findsOneWidget);
    expect(find.text('1개'), findsOneWidget);
    await tester.tap(find.bySemanticsLabel('박하은 님 요청 수락'));
    await tester.pumpAndSettle();
    expect(find.text('친구가 됐어요'), findsOneWidget);
    expect(find.text('모두 확인했어요'), findsOneWidget);
    expect(server.friends[minji.uid], {haeun.uid});

    await tester.tap(find.byTooltip('뒤로'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('friend-add-dot')), findsNothing);
  });

  testWidgets('친구 요청을 못 보내면 그 사람 줄 바로 아래에 빨간 글씨로 보여요', (tester) async {
    await open(tester);
    await tester.tap(find.byTooltip('친구 추가').first);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'seoj');
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();

    server.offline = true;
    await tester.tap(find.text('친구 요청'));
    await tester.pumpAndSettle();
    expect(find.text('인터넷 연결을 확인해주세요'), findsOneWidget);
    expect(find.byType(SnackBar), findsNothing);
    // 이유는 누른 줄(이서준) 바로 아래에 있어요.
    final row = tester.getBottomLeft(find.text('이서준'));
    final note = tester.getTopLeft(find.text('인터넷 연결을 확인해주세요'));
    expect(note.dy, greaterThan(row.dy));
    expect(note.dy - row.dy, lessThan(60));
    await tester.pump(const Duration(seconds: 6));
  });

  testWidgets('search sends and cancels a friend request', (tester) async {
    await open(tester);
    await tester.tap(find.byTooltip('친구 추가').first);
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField), 'seoj');
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
    expect(find.text('검색 결과'), findsOneWidget);
    expect(find.text('이서준'), findsOneWidget);

    await tester.tap(find.text('친구 요청'));
    await tester.pumpAndSettle();
    expect(server.requests, contains((minji.uid, seojun.uid)));
    expect(find.text('요청됨'), findsOneWidget);

    await tester.tap(find.text('요청됨'));
    await tester.pumpAndSettle();
    expect(server.requests, isNot(contains((minji.uid, seojun.uid))));
  });

  testWidgets('friend list deletes after confirmation', (tester) async {
    server.friends[minji.uid] = {seojun.uid};
    server.friends[seojun.uid] = {minji.uid};
    await open(tester);
    await tester.tap(find.byTooltip('내 친구 목록'));
    await tester.pumpAndSettle();
    expect(find.text('친구 1명'), findsOneWidget);

    await tester.tap(find.byTooltip('이서준 님 관리'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('친구 삭제'));
    await tester.pumpAndSettle();
    expect(find.text('이서준 님을 친구에서 삭제할까요?'), findsOneWidget);

    // 취소하면 그대로 둡니다.
    await tester.tap(find.text('취소'));
    await tester.pumpAndSettle();
    expect(server.friends[minji.uid], {seojun.uid});

    await tester.tap(find.byTooltip('이서준 님 관리'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('친구 삭제'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('삭제하기'));
    await tester.pumpAndSettle();
    expect(server.friends[minji.uid], isEmpty);
    expect(server.friends[seojun.uid], isEmpty);
    expect(find.text('친구 0명'), findsOneWidget);
  });

  testWidgets('내 친구: 이번 주 거리순, 이름 검색, 더보기에서 차단', (tester) async {
    // 2026-11-20(금) 기준 이번 주는 11-16(월)부터.
    final now = DateTime(2026, 11, 20, 12);
    store = FriendStore(backend: server, me: () => minji, clock: () => now);
    server.friends[minji.uid] = {haeun.uid, seojun.uid};
    server.friends[haeun.uid] = {minji.uid};
    server.friends[seojun.uid] = {minji.uid};
    FeedPost post(String owner, String id, DateTime at, double km) =>
        FeedPost(ownerUid: owner, recordId: id, startedAt: at, distanceKm: km);
    server
      ..postsByOwner[seojun.uid] = {
        'a': post(seojun.uid, 'a', DateTime(2026, 11, 17, 7), 5.0),
        'b': post(seojun.uid, 'b', DateTime(2026, 11, 19, 7), 9.11),
      }
      ..postsByOwner[haeun.uid] = {
        // 지난주 기록은 세지 않습니다.
        'c': post(haeun.uid, 'c', DateTime(2026, 11, 15, 7), 20.0),
        'd': post(haeun.uid, 'd', DateTime(2026, 11, 18, 7), 3.2),
      };
    await open(tester);
    await tester.tap(find.byTooltip('내 친구 목록'));
    await tester.pumpAndSettle();

    expect(find.text('이번 주 거리순'), findsOneWidget);
    expect(find.text('14.11'), findsOneWidget);
    expect(find.text('3.20'), findsOneWidget);
    expect(find.textContaining('월요일부터 세요'), findsNothing);
    expect(
      tester.getTopLeft(find.text('이서준')).dy,
      lessThan(tester.getTopLeft(find.text('박하은')).dy),
    );

    await tester.enterText(find.byType(TextField), '하은');
    await tester.pumpAndSettle();
    expect(find.text('이서준'), findsNothing);
    expect(find.text('박하은'), findsOneWidget);
    await tester.enterText(find.byType(TextField), '없는사람');
    await tester.pumpAndSettle();
    expect(find.text("'없는사람'에 맞는 친구가 없어요"), findsOneWidget);
    await tester.enterText(find.byType(TextField), '');
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('박하은 님 관리'));
    await tester.pumpAndSettle();
    expect(find.text('박하은'), findsNWidgets(2)); // 목록과 더보기 창
    await tester.tap(find.text('차단하기'));
    await tester.pumpAndSettle();
    expect(find.text('박하은 님을 차단할까요?'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, '차단하기'));
    await tester.pumpAndSettle();
    expect(find.text('친구 1명'), findsOneWidget);
    expect(find.text('차단한 사람 1명'), findsOneWidget);
  });
}
