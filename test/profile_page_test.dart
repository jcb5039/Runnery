import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jump/design_system/app_theme.dart';
import 'package:jump/home/home_page.dart';
import 'package:jump/profile/profile_mail_page.dart';
import 'package:jump/profile/setting/profile_setting.dart';

void main() {
  testWidgets('홈에서 프로필과 설정으로 이동하고 설정 상태를 유지한다', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark,
        home: const HomePageV2(records: []),
      ),
    );
    await tester.tap(find.text('내 정보'));
    await tester.pumpAndSettle();
    expect(find.byType(ProfileMailPage), findsOneWidget);
    await tester.tap(find.byTooltip('설정'));
    await tester.pumpAndSettle();
    expect(find.byType(ProfileSettingPage), findsOneWidget);
    await tester.tap(find.byType(Switch).first);
    await tester.pumpAndSettle();
    expect(tester.widget<Switch>(find.byType(Switch).first).value, false);
    await tester.tap(find.text('카운트다운'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('5초'));
    await tester.pumpAndSettle();
    expect(find.text('5초'), findsOneWidget);
    await tester.tap(find.byTooltip('뒤로'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('설정'));
    await tester.pumpAndSettle();
    expect(tester.widget<Switch>(find.byType(Switch).first).value, false);
    expect(find.text('5초'), findsOneWidget);
    expect(tester.takeException(), null);
  });

  testWidgets('작은 화면에서 프로필과 설정을 스크롤할 수 있다', (tester) async {
    tester.view.physicalSize = const Size(320, 568);
    tester.view.devicePixelRatio = 1;
    await tester.pumpWidget(
      MaterialApp(theme: AppTheme.dark, home: const ProfileMailPage()),
    );
    expect(tester.takeException(), null);
    await tester.tap(find.byTooltip('설정'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('로그아웃'), 250);
    expect(find.text('로그아웃'), findsOneWidget);
    expect(tester.takeException(), null);
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });

  // 소셜 계정(카카오·애플·구글)은 비밀번호가 없어 '비밀번호 변경' 줄을 숨깁니다.
  for (final show in [true, false]) {
    testWidgets(show ? '이메일 계정은 비밀번호 변경 줄이 보인다' : '소셜 계정은 비밀번호 변경 줄이 없다', (
      tester,
    ) async {
      final dir = Directory.systemTemp.createTempSync('jump_setting_');
      addTearDown(() => dir.deleteSync(recursive: true));
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.dark,
          home: ProfileSettingPage(
            settings: ProfileSettings(directory: () async => dir),
            showPassword: show,
          ),
        ),
      );
      await tester.pumpAndSettle();
      // 계정 칸 바로 다음 칸까지 내려가 계정 칸의 줄이 모두 그려지게 합니다.
      await tester.scrollUntilVisible(find.text('서비스 이용약관'), 250);
      expect(find.text('개인 정보 수정'), findsOneWidget);
      expect(find.text('비밀번호 변경'), show ? findsOneWidget : findsNothing);
      expect(tester.takeException(), null);
    });
  }
}
