import 'dart:async';
import 'dart:io';

import 'package:firebase_core/firebase_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jump/analytics/crash_report.dart';
import 'package:jump/profile/setting/profile_setting.dart';

import 'support/fake_crash_sender.dart';

void main() {
  late FakeCrashSender sender;
  late CrashReport report;

  setUp(() {
    sender = FakeCrashSender();
    report = CrashReport(sender: sender);
  });

  test('켜기 전에는 보내지 않고, 켜면 보내요', () async {
    report.record(StateError('a'), null, reason: '시험');
    expect(sender.reports, isEmpty);

    await report.setEnabled(true);
    report.record(StateError('b'), null, reason: '시험');
    expect(sender.enabled, isTrue);
    expect(sender.reports.single.reason, '시험');
    expect(sender.reports.single.fatal, isFalse);

    await report.setEnabled(false);
    report.record(StateError('c'), null, reason: '시험');
    expect(sender.enabled, isFalse);
    expect(sender.reports, hasLength(1));
  });

  test('인터넷이 없어서 난 실패는 보내지 않아요', () async {
    await report.setEnabled(true);
    report.record(TimeoutException('느림'), null, reason: '기록 올리기 실패');
    report.record(const SocketException('끊김'), null, reason: '기록 올리기 실패');
    report.record(
      FirebaseException(plugin: 'cloud_firestore', code: 'unavailable'),
      null,
      reason: '기록 올리기 실패',
    );
    expect(sender.reports, isEmpty);

    // 서버가 막은 실패는 보내요.
    report.record(
      FirebaseException(plugin: 'cloud_firestore', code: 'permission-denied'),
      null,
      reason: '기록 올리기 실패',
    );
    expect(sender.reports, hasLength(1));
  });

  test("설정 '사용 통계 보내기'를 따라 켜지고 꺼져요", () async {
    final settings = ProfileSettings.instance;
    final before = settings.analytics;
    addTearDown(() => settings.analytics = before);

    settings.analytics = true;
    report.attach(settings);
    expect(sender.enabled, isTrue);

    settings.analytics = false;
    settings.notifyListeners();
    expect(sender.enabled, isFalse);
  });

  test('개발 중 실행처럼 허락되지 않으면 설정이 켜져 있어도 꺼 둬요', () {
    final settings = ProfileSettings.instance;
    final before = settings.analytics;
    addTearDown(() => settings.analytics = before);

    settings.analytics = true;
    report.attach(settings, allowed: false);
    expect(sender.enabled, isFalse);
    report.record(StateError('a'), null, reason: '시험');
    expect(sender.reports, isEmpty);
  });
}
