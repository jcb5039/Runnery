import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:runnery_new/account/account_store.dart';
import 'package:runnery_new/legal/legal_doc_page.dart';
import 'package:runnery_new/legal/legal_docs.dart';
import 'package:runnery_new/legal/privacy_consent_detail_page.dart';
import 'package:runnery_new/login/auth_ui/auth_ui.dart';
import 'package:runnery_new/login/sign_up/terms_consent.dart';

import 'support/fake_account_backend.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('약관 문서 읽기', () {
    for (final doc in LegalDoc.values) {
      test('${doc.title}: 앱에 들어 있고 목차가 나온다', () async {
        final text = LegalText.parse(await rootBundle.loadString(doc.asset));
        expect(text.sections, isNotEmpty);
        expect(text.effectiveDate, isNotNull);
        // 초안 안내(>)와 문서 제목(#)은 화면에 나오지 않아요.
        final all = [
          ...text.intro,
          for (final s in text.sections) ...[
            s.title,
            for (final b in s.blocks)
              switch (b) {
                LegalParagraph(:final text) => text,
                LegalSubheading(:final text) => text,
                LegalListItem(:final text) => text,
                LegalTable(:final rows) => rows.expand((r) => r).join(' '),
              },
          ],
        ].join('\n');
        expect(all, isNot(contains('초안입니다')));
        expect(all, isNot(contains('[확인 필요')));
        expect(all, isNot(contains('**')));
      });
    }

    test('번호 붙은 제목은 번호를 떼고, 표는 행으로 읽는다', () {
      final t = LegalText.parse('''
# 제목
> 초안
시행일: [확인 필요: 출시일]

첫 문단입니다.

## 1. 수집하는 정보
| 구분 | 항목 |
|---|---|
| 계정 | 이메일 |
- 하나
1. 둘
''');
      expect(t.effectiveDate, '출시일 미정');
      expect(t.intro, ['첫 문단입니다.']);
      expect(t.sections.single.title, '수집하는 정보');
      final blocks = t.sections.single.blocks;
      expect((blocks[0] as LegalTable).rows, [
        ['계정', '이메일'],
      ]);
      expect((blocks[1] as LegalListItem).marker, '•');
      expect((blocks[2] as LegalListItem).marker, '1.');
    });
  });

  group('약관 동의 화면(25-4)', () {
    setUp(() {
      final view =
          TestWidgetsFlutterBinding.instance.platformDispatcher.views.first;
      view.physicalSize = const Size(390, 844);
      view.devicePixelRatio = 1;
    });
    tearDown(() {
      final view =
          TestWidgetsFlutterBinding.instance.platformDispatcher.views.first;
      view.resetPhysicalSize();
      view.resetDevicePixelRatio();
    });
    Widget app() => MaterialApp(
      home: Builder(
        builder: (context) => Scaffold(
          body: TextButton(
            onPressed: () => Navigator.push<RegistrationData>(
              context,
              MaterialPageRoute(
                builder: (_) => TermsConsentPage(
                  next: (_) => const Scaffold(body: Text('이름 입력')),
                ),
              ),
            ),
            child: const Text('가입'),
          ),
        ),
      ),
    );

    TextButton button(WidgetTester tester) => tester.widget<TextButton>(
      find.ancestor(
        of: find.text('동의하고 계속'),
        matching: find.byType(TextButton),
      ),
    );

    testWidgets('필수 4개를 모두 체크해야 계속할 수 있다', (tester) async {
      await tester.pumpWidget(app());
      await tester.tap(find.text('가입'));
      await tester.pumpAndSettle();
      expect(button(tester).onPressed, isNull);
      for (final item in ConsentItem.values.take(3)) {
        await tester.tap(find.text(item.label));
      }
      await tester.pump();
      expect(button(tester).onPressed, isNull, reason: '만 14세가 아직 안 됨');
      await tester.tap(find.text('[필수] 만 14세 이상이에요'));
      await tester.pump();
      expect(button(tester).onPressed, isNotNull);
      // 하나를 풀면 모두 동의도 풀려요.
      await tester.tap(find.text('[필수] 서비스 이용약관'));
      await tester.pump();
      expect(button(tester).onPressed, isNull);
      await tester.tap(find.text('모두 동의하기'));
      await tester.pump();
      expect(button(tester).onPressed, isNotNull);
      await tester.tap(find.text('동의하고 계속'));
      await tester.pumpAndSettle();
      expect(find.text('이름 입력'), findsOneWidget);
    });

    testWidgets('모두 동의하기를 다시 누르면 모두 풀린다', (tester) async {
      await tester.pumpWidget(app());
      await tester.tap(find.text('가입'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('모두 동의하기'));
      await tester.pump();
      await tester.tap(find.text('모두 동의하기'));
      await tester.pump();
      expect(button(tester).onPressed, isNull);
    });

    testWidgets('보기: 개인정보는 상세(25-5), 약관은 문서 화면', (tester) async {
      await tester.pumpWidget(app());
      await tester.tap(find.text('가입'));
      await tester.pumpAndSettle();
      expect(find.text('보기'), findsNWidgets(3), reason: '만 14세에는 보기가 없어요');
      await tester.tap(find.bySemanticsLabel('[필수] 개인정보 수집 · 이용 보기'));
      await tester.pumpAndSettle();
      expect(find.byType(PrivacyConsentDetailPage), findsOneWidget);
      await tester.tap(find.text('확인'));
      await tester.pumpAndSettle();
      await tester.tap(find.bySemanticsLabel('[필수] 위치기반서비스 이용약관 보기'));
      await tester.pumpAndSettle();
      expect(find.byType(LegalDocPage), findsOneWidget);
      // 문서 파일 읽기는 실제 비동기 I/O라서 잠깐 기다립니다.
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 200)),
      );
      await tester.pumpAndSettle();
      expect(find.text('문서를 불러오지 못했어요'), findsNothing);
      expect(find.text('위치기반서비스 이용약관'), findsWidgets);
      expect(find.textContaining('위치정보관리책임자'), findsWidgets);
      expect(tester.takeException(), isNull);
    });
  });

  test('가입하면 약관 동의 기록(문서 버전 3개, 만 14세)이 남는다', () async {
    final dir = Directory.systemTemp.createTempSync('jump_consent_test_');
    addTearDown(() => dir.deleteSync(recursive: true));
    final backend = FakeAccountBackend();
    final store = AccountStore(directory: () async => dir, backend: backend);
    await store.load();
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
    final record = backend.consents.values.single;
    expect(record['terms'], LegalDoc.terms.version);
    expect(record['privacy'], LegalDoc.privacy.version);
    expect(record['location'], LegalDoc.location.version);
    expect(record['age14'], true);
  });
}
