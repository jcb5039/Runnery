import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:jump/home/running/running_result_page.dart';
import 'package:jump/home/running/running_start_page.dart';

void main() {
  late DateTime clock;
  late RunningSession session;

  Position fix({double accuracy = 5}) => Position(
    latitude: 37.5,
    longitude: 127,
    timestamp: clock,
    accuracy: accuracy,
    altitude: 0,
    altitudeAccuracy: 0,
    heading: 0,
    headingAccuracy: 0,
    speed: -1,
    speedAccuracy: 0,
  );

  void wait(int seconds) {
    clock = clock.add(Duration(seconds: seconds));
    session.checkGpsNotice();
  }

  setUp(() {
    clock = DateTime(2026, 12, 7, 8);
    session = RunningSession(weightKg: 60, now: () => clock);
    session.startWithoutGps();
  });

  test('26-3: 정확도가 나쁜 상태가 10초 이어지면 GPS 신호가 약해요', () {
    session.addPosition(fix(accuracy: 60));
    wait(9);
    session.addPosition(fix(accuracy: 60));
    session.checkGpsNotice();
    expect(session.gpsNotice, isNull);
    wait(1);
    expect(session.gpsNotice, GpsNotice.weak);
    // 신호가 좋아지면 저절로 사라져요.
    session.addPosition(fix());
    session.checkGpsNotice();
    expect(session.gpsNotice, isNull);
  });

  test('26-4: 위치가 15초 동안 안 들어오면 위치 신호가 끊겼어요', () {
    session.addPosition(fix());
    wait(14);
    expect(session.gpsNotice, isNull);
    wait(1);
    expect(session.gpsNotice, GpsNotice.lost);
    session.addPosition(fix());
    session.checkGpsNotice();
    expect(session.gpsNotice, isNull);
  });

  test('확인을 누르면 이번 러닝에서는 같은 안내를 다시 띄우지 않아요', () {
    session.addPosition(fix());
    wait(15);
    expect(session.gpsNotice, GpsNotice.lost);
    session.dismissGpsNotice();
    expect(session.gpsNotice, isNull);
    session.addPosition(fix());
    wait(20);
    expect(session.gpsNotice, isNull, reason: '끊김은 이미 확인함');
    // 다른 안내(약함)는 따로 떠요.
    session.addPosition(fix(accuracy: 60));
    wait(10);
    session.addPosition(fix(accuracy: 60));
    session.checkGpsNotice();
    expect(session.gpsNotice, GpsNotice.weak);
  });

  test('일시정지 중에는 띄우지 않아요', () {
    session.addPosition(fix());
    session.pause();
    wait(30);
    expect(session.gpsNotice, isNull);
  });

  testWidgets('안내 카드: 제목·설명과 확인', (tester) async {
    var dismissed = false;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: GpsNoticeCard(
            notice: GpsNotice.weak,
            onDismiss: () => dismissed = true,
          ),
        ),
      ),
    );
    expect(find.text('GPS 신호가 약해요'), findsOneWidget);
    expect(find.textContaining('하늘이 트인 곳'), findsOneWidget);
    await tester.tap(find.text('확인'));
    expect(dismissed, isTrue);
  });

  testWidgets('26-5: 지도 실패 안내와 다시 시도', (tester) async {
    var retried = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: MapFailView(onRetry: () => retried++)),
      ),
    );
    expect(find.text('지도를 불러오지 못했어요'), findsOneWidget);
    expect(find.textContaining('기록과 경로는 그대로예요'), findsOneWidget);
    await tester.tap(find.text('다시 시도'));
    expect(retried, 1);
  });
}
