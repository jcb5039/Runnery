import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:runnery_new/friends/data/friend_store.dart';
import 'package:runnery_new/friends/data/record_share.dart';
import 'package:runnery_new/friends/friends_page.dart';
import 'package:runnery_new/profile/setting/profile_setting.dart';
import 'package:runnery_new/friends/share/share_record_sheet.dart';
import 'package:runnery_new/record/models/running_record.dart';

import 'support/fake_friend_backend.dart';

void main() {
  const minji = PublicProfile(uid: 'u1', name: '김민지', id: 'minji_run');
  const haeun = PublicProfile(uid: 'u2', name: '박하은', id: 'haeun_run');

  RunningRecord run(String id, DateTime startedAt) => RunningRecord(
    id: id,
    startedAt: startedAt,
    distanceKm: 5.24,
    movingSeconds: 1935,
    calories: 315,
    caloriesKcal: 315,
    startPlace: '여의나루역',
    endPlace: '여의도공원',
    route: const [
      RecordCoordinate(37.527, 126.932),
      RecordCoordinate(37.529, 126.936),
    ],
  );

  late FakeFriendBackend server;
  setUp(() {
    server = FakeFriendBackend()
      ..friends[minji.uid] = {haeun.uid}
      ..friends[haeun.uid] = {minji.uid}
      ..profilesByUid[minji.uid] = minji
      ..profilesByUid[haeun.uid] = haeun;
  });

  void phone(WidgetTester tester) {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
  }

  testWidgets('friend feed shows shared runs without cheer buttons', (
    tester,
  ) async {
    phone(tester);
    await RecordShare(
      backend: server,
      me: () => haeun,
    ).share(run('r1', DateTime.now()));
    final store = FriendStore(backend: server, me: () => minji);
    await tester.pumpWidget(MaterialApp(home: FriendsPage(store: store)));
    await tester.pumpAndSettle();

    // 시안대로 '내 피드' 선택과 응원 버튼이 없고, 제목 줄만 있습니다.
    expect(find.text('친구들의 최근 러닝'), findsOneWidget);
    expect(find.text('최신순'), findsOneWidget);
    expect(find.text('내 피드'), findsNothing);
    expect(find.text('👏'), findsNothing);
    expect(find.text('박하은'), findsOneWidget);
    expect(find.textContaining('여의나루역'), findsOneWidget);
    expect(find.text('5.24'), findsOneWidget);
    expect(find.textContaining('315 kcal'), findsOneWidget);
  });

  testWidgets('my own shared runs are not in the friend feed', (tester) async {
    phone(tester);
    await RecordShare(
      backend: server,
      me: () => minji,
    ).share(run('r1', DateTime.now()));
    final store = FriendStore(backend: server, me: () => minji);
    await tester.pumpWidget(MaterialApp(home: FriendsPage(store: store)));
    await tester.pumpAndSettle();
    expect(find.text('5.24'), findsNothing);
  });

  testWidgets('share sheet hides unchecked items and posts the run', (
    tester,
  ) async {
    phone(tester);
    final share = RecordShare(backend: server, me: () => minji);
    final record = run('r1', DateTime.now());
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () =>
                  showShareRecordSheet(context, record, share: share),
              child: const Text('열기'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('열기'));
    await tester.pumpAndSettle();

    expect(find.text('친구에게 기록 공유'), findsOneWidget);
    expect(find.textContaining('여의나루역 → 여의도공원'), findsOneWidget);
    expect(find.textContaining('315 kcal'), findsOneWidget);
    // 항목을 고르는 칸 없이 전부 올라갑니다.
    expect(find.text('소모 칼로리'), findsNothing);

    await tester.tap(find.text('친구에게 공유'));
    await tester.pumpAndSettle();
    // 올리면 창이 닫히는 것으로 알 수 있어 따로 알림을 띄우지 않아요.
    expect(find.text('친구에게 기록 공유'), findsNothing);
    expect(find.byType(SnackBar), findsNothing);
    final post = server.postsByOwner[minji.uid]!['r1']!;
    expect(post.kcal, 315);
    expect(post.movingSeconds, 1935);
  });

  testWidgets(
    'settings has one share switch, on at first; off takes posts down',
    (tester) async {
      phone(tester);
      final share = RecordShare(backend: server, me: () => minji);
      await share.share(run('r1', DateTime(2026, 10, 29, 7)));
      await share.share(run('r0', DateTime(2026, 9, 1, 7)));
      final dir = Directory.systemTemp.createTempSync('settings');
      addTearDown(() => dir.deleteSync(recursive: true));
      final settings = ProfileSettings(directory: () async => dir);
      await tester.pumpWidget(
        MaterialApp(
          home: ProfileSettingPage(settings: settings, recordShare: share),
        ),
      );
      await tester.pumpAndSettle();

      // 따로 들어가는 '기록 공개 설정' 화면 없이 러닝 섹션에 바로 있어요.
      expect(find.text('기록 공개 설정'), findsNothing);
      expect(find.text('친구에게 기록 공유'), findsOneWidget);
      expect(find.text('러닝이 끝나면 지도까지 친구에게 보여요'), findsOneWidget);

      // 끄면 한 번 더 묻고, 취소하면 그대로예요.
      await tester.tap(find.text('친구에게 기록 공유'));
      await tester.pumpAndSettle();
      expect(find.text('기록 공유를 끌까요?'), findsOneWidget);
      await tester.tap(find.text('취소'));
      await tester.pumpAndSettle();
      expect(server.postsByOwner[minji.uid], hasLength(2));

      await tester.tap(find.text('친구에게 기록 공유'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('끄기'));
      await tester.pumpAndSettle();
      expect(server.postsByOwner[minji.uid], isEmpty);
      expect(server.shareSettings[minji.uid]!.autoShare, isFalse);
      expect(find.text('친구에게 기록을 보여 주지 않아요'), findsOneWidget);

      await tester.tap(find.text('친구에게 기록 공유'));
      await tester.pumpAndSettle();
      expect(server.shareSettings[minji.uid]!.autoShare, isTrue);
    },
  );
}
