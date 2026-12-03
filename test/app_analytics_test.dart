import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:runnery_new/analytics/app_analytics.dart';
import 'package:runnery_new/friends/friends_feature.dart';
import 'package:runnery_new/home/main_tabs.dart';
import 'package:runnery_new/profile/setting/profile_setting.dart';

import 'support/fake_analytics_sender.dart';

void main() {
  late FakeAnalyticsSender sender;
  late AppAnalytics original;

  setUp(() {
    original = AppAnalytics.instance;
    sender = FakeAnalyticsSender();
    AppAnalytics.instance = AppAnalytics(sender: sender);
  });
  tearDown(() => AppAnalytics.instance = original);

  testWidgets('탭을 바꿀 때마다 그 탭 이름을 보내요', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await AppAnalytics.instance.setEnabled(true);
    await tester.pumpWidget(const MaterialApp(home: MainTabs()));
    await tester.pump();

    await tester.tap(find.text('기록').last);
    await tester.pump();
    // 같은 탭을 다시 누르면 보내지 않아요.
    await tester.tap(find.text('기록').last);
    await tester.pump();
    await tester.tap(find.text('내 정보').last);
    await tester.pump();

    expect(sender.screens, ['home', 'records', 'profile']);
    if (FriendsFeature.available) {
      await tester.tap(find.text('친구').last);
      await tester.pump();
      expect(sender.screens.last, 'friends');
    }
  });

  test('수집이 꺼져 있으면 보내지 않고, 켜면 지금 화면부터 보내요', () async {
    await AppAnalytics.instance.screen('home');
    expect(sender.screens, isEmpty);

    await AppAnalytics.instance.setEnabled(true);
    expect(sender.enabled, isTrue);
    expect(sender.screens, ['home']);

    await AppAnalytics.instance.setEnabled(false);
    await AppAnalytics.instance.screen('records');
    expect(sender.enabled, isFalse);
    expect(sender.screens, ['home']);
  });

  test('설정 > 사용 통계 보내기: 처음은 켜짐, 끄면 저장되고 수집도 꺼져요', () async {
    final dir = await Directory.systemTemp.createTemp('runnery_analytics_');
    addTearDown(() => dir.delete(recursive: true));
    final settings = ProfileSettings(directory: () async => dir);
    await settings.load();
    expect(settings.analytics, isTrue);

    AppAnalytics.instance.attach(settings);
    expect(sender.enabled, isTrue);

    settings.update(() => settings.analytics = false);
    expect(sender.enabled, isFalse);

    final file = File('${dir.path}/settings.json');
    for (var i = 0; i < 50 && !file.existsSync(); i++) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    final reopened = ProfileSettings(directory: () async => dir);
    await reopened.load();
    expect(reopened.analytics, isFalse);
  });
}
