import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:runnery_new/account/account_store.dart';
import 'package:runnery_new/main.dart';
import 'package:runnery_new/app_start.dart';
import 'package:runnery_new/design_system/app_motion.dart';
import 'package:runnery_new/login/login.dart';
import 'package:runnery_new/login/sign_up/basic_info.dart';
import 'package:runnery_new/login/sign_up/account.dart';
import 'package:runnery_new/login/sign_up/running_info.dart';
import 'package:runnery_new/login/sign_up/sign_up_choice.dart';
import 'package:runnery_new/login/sign_up/terms_consent.dart';

import 'support/fake_account_backend.dart';

void main() {
  testWidgets('Startup opens login and replaces the splash route', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    // 계정 파일 읽기는 실제 비동기 I/O라서 runAsync에서 먼저 끝냅니다.
    final dir = Directory.systemTemp.createTempSync('runnery_start_test_');
    addTearDown(() => dir.deleteSync(recursive: true));
    // 카카오 로그인 창을 닫은 것처럼(아무 일도 일어나지 않음) 둡니다.
    AccountStore.instance = AccountStore(
      directory: () async => dir,
      backend: FakeAccountBackend()..kakaoId = null,
    );
    await tester.runAsync(AccountStore.instance.load);
    await tester.pumpWidget(const MyApp());
    expect(find.byType(AppStartPage), findsOneWidget);
    await tester.pump(AppMotion.splashDelay);
    await tester.pumpAndSettle();
    expect(find.byType(LoginPageV2), findsOneWidget);
    expect(find.byType(AppStartPage), findsNothing);
    expect(tester.takeException(), isNull);
    await tester.tap(find.text('회원가입'));
    await tester.pumpAndSettle();
    expect(find.byType(SignUpChoicePage), findsOneWidget);
    await tester.tap(find.text('카카오로 시작하기'));
    await tester.pump();
    // 로그인 창을 닫으면 회원가입 화면에 그대로 있어요.
    expect(find.byType(SignUpChoicePage), findsOneWidget);
    expect(find.byType(BasicInfoPage), findsNothing);
    await tester.tap(find.text('이메일로 가입하기'));
    await tester.pumpAndSettle();
    // 가입 첫 화면은 약관 동의(시안 25-4). 모두 동의해야 이름 입력으로 넘어가요.
    expect(find.byType(TermsConsentPage), findsOneWidget);
    await tester.tap(find.text('동의하고 계속'));
    await tester.pumpAndSettle();
    expect(find.byType(BasicInfoPage), findsNothing);
    await tester.tap(find.text('모두 동의하기'));
    await tester.pump();
    await tester.tap(find.text('동의하고 계속'));
    await tester.pumpAndSettle();
    expect(find.byType(BasicInfoPage), findsOneWidget);
    await tester.enterText(find.byType(TextFormField).at(0), '김민지');
    await tester.enterText(
      find.byType(TextFormField).at(1),
      'minji@example.com',
    );
    await tester.tap(find.text('다음'));
    await tester.pumpAndSettle();
    expect(find.byType(AccountPage), findsOneWidget);
    await tester.enterText(find.byType(TextFormField).at(0), 'minji_run');
    await tester.enterText(find.byType(TextFormField).at(1), 'runner123');
    await tester.enterText(find.byType(TextFormField).at(2), 'runner123');
    await tester.tap(find.text('다음'));
    await tester.pumpAndSettle();
    expect(find.byType(RunningInfoPage), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Disposing splash cancels delayed navigation', (tester) async {
    await tester.pumpWidget(const MyApp());
    await tester.pumpWidget(const SizedBox());
    await tester.pump(AppMotion.splashDelay);
    expect(tester.takeException(), isNull);
  });
}
