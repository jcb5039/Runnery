import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jump/notifications/push_intro_page.dart';
import 'package:jump/notifications/push_service.dart';

import 'support/fake_push.dart';

void main() {
  late FakePushTokens server;
  String? uid;

  PushService serviceFor(FakePushMessenger phone) =>
      PushService(messenger: phone, tokens: server, uid: () => uid);

  setUp(() {
    server = FakePushTokens();
    uid = 'u1';
  });

  test('알림을 허용한 폰이면 홈에 들어올 때 알림 주소를 서버에 적어요', () async {
    final phone = FakePushMessenger(PushPermission.allowed);
    final push = serviceFor(phone);
    await push.start();
    expect(server.saved['u1'], {'token-1'});

    // 같은 계정·같은 주소면 다시 적지 않아요.
    await push.start();
    expect(server.writes, 1);

    // 주소가 바뀌면 새 주소도 적어요.
    phone.tokens.add('token-2');
    await Future<void>.delayed(Duration.zero);
    expect(server.saved['u1'], {'token-1', 'token-2'});
  });

  test('알림을 허용하지 않았으면 주소를 적지 않아요', () async {
    for (final status in [PushPermission.notAsked, PushPermission.denied]) {
      await serviceFor(FakePushMessenger(status)).start();
    }
    expect(server.saved, isEmpty);
  });

  test('연결하지 않은 알림(테스트 기본값)은 아무 일도 하지 않아요', () async {
    final push = PushService();
    await push.start();
    expect(await push.request(), PushPermission.denied);
    await push.forget('u1');
    expect(server.saved, isEmpty);
  });

  test('로그아웃하면 이 폰의 알림 주소를 서버에서 지우고 주소도 없애요', () async {
    final phone = FakePushMessenger(PushPermission.allowed);
    final push = serviceFor(phone);
    await push.start();
    await push.forget('u1');
    expect(server.saved['u1'], isEmpty);
    expect(phone.deleted, 1);

    // 다른 계정으로 들어오면 새 주소를 그 계정에 적어요.
    phone.device = 'token-9';
    uid = 'u2';
    await push.start();
    expect(server.saved['u2'], {'token-9'});
    expect(server.saved['u1'], isEmpty);
  });

  test('알림을 눌러 들어오면 어떤 알림인지 알려 줘요', () async {
    final phone = FakePushMessenger(PushPermission.allowed)
      ..launch = {'type': 'crew', 'crewId': 'c1'};
    final push = serviceFor(phone);
    await push.start();
    expect(push.tap.value?.type, 'crew');
    expect(push.tap.value?.crewId, 'c1');

    phone.taps.add({'type': 'together', 'togetherId': 't1'});
    await Future<void>.delayed(Duration.zero);
    expect(push.tap.value?.type, 'together');
    expect(push.tap.value?.togetherId, 't1');

    // 알림 모양이 아닌 값은 무시해요.
    push.tap.value = null;
    phone.taps.add({'hello': 'x'});
    await Future<void>.delayed(Duration.zero);
    expect(push.tap.value, isNull);
  });

  group('알림 사용 안내', () {
    Future<void> open(WidgetTester tester, PushService push) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () => push.maybeAsk(context),
                child: const Text('크루 들어가기'),
              ),
            ),
          ),
        ),
      );
    }

    testWidgets('아직 묻지 않았으면 안내를 먼저 보여 주고, 계속을 누르면 폰이 물어요', (tester) async {
      final phone = FakePushMessenger(
        PushPermission.notAsked,
        afterRequest: PushPermission.allowed,
      );
      final push = serviceFor(phone);
      await open(tester, push);

      await tester.tap(find.text('크루 들어가기'));
      await tester.pumpAndSettle();
      expect(find.byType(PushIntroPage), findsOneWidget);
      expect(find.text('친구와 크루의 소식을\n알림으로 받아 보세요'), findsOneWidget);
      expect(find.text('함께 달리기 요청'), findsOneWidget);
      expect(find.text('크루 채팅'), findsOneWidget);
      expect(find.text('다음 화면에서 iPhone이 알림 허용을 물어봐요'), findsOneWidget);
      // 안내만 보고는 묻지 않아요.
      expect(phone.requests, 0);

      await tester.tap(find.text('계속'));
      await tester.pumpAndSettle();
      expect(phone.requests, 1);
      expect(find.byType(PushIntroPage), findsNothing);
      // 허용했으니 주소를 서버에 적어요.
      expect(server.saved['u1'], {'token-1'});
      expect(tester.takeException(), isNull);
    });

    testWidgets('거부하면 닫히고, 다시 들어가도 또 묻지 않아요', (tester) async {
      final phone = FakePushMessenger(
        PushPermission.notAsked,
        afterRequest: PushPermission.denied,
      );
      final push = serviceFor(phone);
      await open(tester, push);

      await tester.tap(find.text('크루 들어가기'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('계속'));
      await tester.pumpAndSettle();
      expect(find.byType(PushIntroPage), findsNothing);
      expect(server.saved, isEmpty);

      await tester.tap(find.text('크루 들어가기'));
      await tester.pumpAndSettle();
      expect(find.byType(PushIntroPage), findsNothing);
      expect(phone.requests, 1);
    });

    testWidgets('이미 허용했거나 거부한 폰에는 안내를 띄우지 않아요', (tester) async {
      for (final status in [PushPermission.allowed, PushPermission.denied]) {
        final phone = FakePushMessenger(status);
        await open(tester, serviceFor(phone));
        await tester.tap(find.text('크루 들어가기'));
        await tester.pumpAndSettle();
        expect(find.byType(PushIntroPage), findsNothing);
        expect(phone.requests, 0);
      }
    });
  });
}
