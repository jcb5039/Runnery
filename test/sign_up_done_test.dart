import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jump/account/account_store.dart';
import 'package:jump/login/auth_ui/auth_ui.dart';
import 'package:jump/login/sign_up/sign_up_done.dart';

import 'support/fake_account_backend.dart';

void main() {
  testWidgets('28-1: 이름으로 환영하고 시작하기를 누르면 닫혀요', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute(
                builder: (_) => const SignUpDonePage(name: '김민지'),
              ),
            ),
            child: const Text('열기'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('열기'));
    await tester.pumpAndSettle();
    expect(find.text('가입을 마쳤어요'), findsOneWidget);
    expect(find.textContaining('김민지 님, 점프에 오신 걸 환영해요.'), findsOneWidget);
    await tester.tap(find.text('시작하기'));
    await tester.pumpAndSettle();
    expect(find.byType(SignUpDonePage), findsNothing);
  });

  test('가입하면 방금 가입했다고 표시해요(가입 완료 화면을 한 번 보여 주려고)', () async {
    final dir = Directory.systemTemp.createTempSync('jump_signup_done_');
    addTearDown(() => dir.deleteSync(recursive: true));
    final store = AccountStore(
      directory: () async => dir,
      backend: FakeAccountBackend(),
    );
    await store.load();
    expect(store.justSignedUp, isFalse);
    await store.register(
      const RegistrationData(
        name: '김민지',
        email: 'minji@example.com',
        id: 'minji_run',
        password: 'runner123',
        age: 26,
        gender: '여성',
        weight: 55,
      ),
    );
    expect(store.justSignedUp, isTrue);
  });
}
