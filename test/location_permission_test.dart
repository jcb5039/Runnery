import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jump/home/running/location_permission.dart';
import 'package:jump/profile/setting/profile_setting.dart';

import 'support/fake_location_access.dart';

void main() {
  late FakeLocationAccess access;
  bool? result;

  setUp(() => result = null);
  tearDown(() => LocationAccess.instance = const LocationAccess());

  Future<void> open(
    WidgetTester tester,
    LocationStatus status, {
    LocationStatus? afterRequest,
  }) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    access = FakeLocationAccess(status, afterRequest: afterRequest);
    LocationAccess.instance = access;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () async =>
                  result = await ensureRunningLocation(context),
              child: const Text('러닝 시작'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('러닝 시작'));
    await tester.pumpAndSettle();
  }

  testWidgets('쓸 수 있으면 아무 화면 없이 바로 true', (tester) async {
    await open(tester, LocationStatus.ready);
    expect(find.byType(LocationIntroPage), findsNothing);
    expect(result, isTrue);
  });

  testWidgets('25-1: 아직 안 물었으면 안내 → 계속 → 아이폰 권한 창', (tester) async {
    await open(
      tester,
      LocationStatus.notAsked,
      afterRequest: LocationStatus.ready,
    );
    expect(find.text('러닝을 기록하려면\n위치가 필요해요'), findsOneWidget);
    expect(access.requests, 0, reason: '안내를 보기 전에는 묻지 않아요');
    await tester.tap(find.text('계속'));
    await tester.pumpAndSettle();
    expect(access.requests, 1);
    expect(result, isTrue);
  });

  testWidgets('25-1: 권한 창에서 거부하면 false', (tester) async {
    await open(
      tester,
      LocationStatus.notAsked,
      afterRequest: LocationStatus.denied,
    );
    await tester.tap(find.text('계속'));
    await tester.pumpAndSettle();
    expect(result, isFalse);
  });

  testWidgets('25-1: 나중에 할게요는 묻지 않고 닫아요', (tester) async {
    await open(tester, LocationStatus.notAsked);
    await tester.tap(find.text('나중에 할게요'));
    await tester.pumpAndSettle();
    expect(access.requests, 0);
    expect(result, isFalse);
  });

  testWidgets('25-2: 거부했으면 설정 열기 → 허용하고 돌아오면 저절로 닫혀요', (tester) async {
    await open(tester, LocationStatus.denied);
    expect(find.text('위치 권한이 꺼져 있어요'), findsOneWidget);
    await tester.tap(find.text('설정 열기'));
    await tester.pump();
    expect(access.appSettingsOpened, 1);
    // 설정에서 허용하고 앱으로 돌아옴.
    access.current = LocationStatus.ready;
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(find.text('위치 권한이 꺼져 있어요'), findsNothing);
    expect(result, isTrue);
  });

  testWidgets('25-3: 위치 서비스가 꺼졌으면 위치 서비스 안내', (tester) async {
    await open(tester, LocationStatus.serviceOff);
    expect(find.text('위치 서비스가 꺼져 있어요'), findsOneWidget);
    await tester.tap(find.text('설정 열기'));
    await tester.pump();
    expect(access.locationSettingsOpened, 1);
    await tester.tap(find.text('나중에'));
    await tester.pumpAndSettle();
    expect(result, isFalse);
  });

  testWidgets('처음 홈에 들어올 때 25-1을 한 번만 보여 줘요', (tester) async {
    final dir = Directory.systemTemp.createTempSync('jump_location_intro_');
    addTearDown(() => dir.deleteSync(recursive: true));
    final settings = ProfileSettings(directory: () async => dir);
    await tester.runAsync(settings.load);
    LocationAccess.instance = FakeLocationAccess(LocationStatus.notAsked);
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () =>
                  maybeShowLocationIntro(context, settings: settings),
              child: const Text('홈'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('홈'));
    // 설정 파일 읽기는 실제 비동기 I/O라 잠깐 기다립니다.
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 100)),
    );
    await tester.pumpAndSettle();
    expect(find.byType(LocationIntroPage), findsOneWidget);
    await tester.tap(find.text('나중에 할게요'));
    await tester.pumpAndSettle();
    expect(settings.locationIntroShown, isTrue);
    await tester.tap(find.text('홈'));
    await tester.pumpAndSettle();
    expect(find.byType(LocationIntroPage), findsNothing);
  });
}
