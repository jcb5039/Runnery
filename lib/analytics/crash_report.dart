import 'dart:async';
import 'dart:io';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_crashlytics/firebase_crashlytics.dart';
import 'package:flutter/foundation.dart';

import '../profile/setting/profile_setting.dart';

/// 오류 보고: 앱이 꺼지거나 화면이 깨진 오류, 서버에 올리지 못한 실패를 모읍니다(Firebase Crashlytics).
///
/// - 누구인지와 잇지 않으려고 계정 번호(uid)·닉네임·위치는 붙이지 않습니다.
/// - 수집은 앱 설정 파일(Info.plist·AndroidManifest.xml)에서 처음부터 꺼 두고,
///   설정 > '사용 통계 보내기'를 읽은 뒤 켜져 있을 때만 켭니다. 스위치는 사용 통계와 함께 씁니다.
/// - 개발 중 실행(디버그)과 연습 서버로 돌릴 때는 보내지 않습니다.
/// - 인터넷이 없어서 난 실패는 정상이라 보내지 않습니다([isOffline]).
class CrashReport {
  CrashReport({CrashSender? sender})
    : _sender = sender ?? FirebaseCrashSender();

  /// 앱 전체가 씁니다. [attach]를 부르기 전(테스트 포함)에는 아무것도 보내지 않습니다.
  /// 테스트에서만 가짜로 바꿔 넣습니다.
  static CrashReport instance = CrashReport();

  final CrashSender _sender;

  /// 아직 한 번도 정하지 않았으면 null. 처음에는 꺼짐도 서버 도구에 알려야 해서 구분합니다.
  bool? _enabled;

  /// 설정 > '사용 통계 보내기'를 따라 수집을 켜고 끕니다. 앱을 켤 때 한 번 부릅니다.
  /// [allowed]가 false면(디버그·연습 서버) 설정과 상관없이 끕니다.
  void attach(ProfileSettings settings, {bool allowed = true}) {
    void apply() => setEnabled(allowed && settings.analytics);
    settings.addListener(apply);
    apply();
  }

  Future<void> setEnabled(bool enabled) async {
    if (enabled == _enabled) return;
    _enabled = enabled;
    await _sender.setEnabled(enabled);
  }

  /// 잡지 못한 오류(화면을 그리다 난 오류, 어디서도 받지 않은 오류)를 자동으로 보내도록 겁니다.
  /// 원래 하던 일(개발 중 콘솔에 찍기)은 그대로 둡니다.
  void install() {
    final previous = FlutterError.onError;
    FlutterError.onError = (details) {
      previous?.call(details);
      record(
        details.exception,
        details.stack,
        reason: details.context?.toDescription() ?? '화면 오류',
        fatal: true,
      );
    };
    final previousAsync = PlatformDispatcher.instance.onError;
    PlatformDispatcher.instance.onError = (error, stack) {
      record(error, stack, reason: '받지 않은 오류', fatal: true);
      return previousAsync?.call(error, stack) ?? true;
    };
  }

  /// 오류 하나를 보냅니다. 꺼져 있거나 인터넷이 없어서 난 실패면 보내지 않습니다.
  /// [reason]에는 무엇을 하다 났는지 짧게 적습니다(개인 정보는 넣지 않습니다).
  void record(
    Object error,
    StackTrace? stack, {
    required String reason,
    bool fatal = false,
  }) {
    if (_enabled != true) return;
    if (!fatal && isOffline(error)) return;
    unawaited(_sender.record(error, stack, reason: reason, fatal: fatal));
  }

  /// 인터넷이 없거나 느려서 난 실패인지. 이런 실패는 나중에 다시 하면 되므로 오류로 세지 않습니다.
  static bool isOffline(Object error) {
    if (error is TimeoutException || error is SocketException) return true;
    if (error is FirebaseException) {
      return const {
        'unavailable',
        'deadline-exceeded',
        'network-request-failed',
        'network-error',
        'disconnected',
      }.contains(error.code);
    }
    return false;
  }
}

/// 오류를 실제로 보내는 곳. 테스트에서는 가짜로 바꿉니다.
abstract class CrashSender {
  Future<void> setEnabled(bool enabled);
  Future<void> record(
    Object error,
    StackTrace? stack, {
    required String reason,
    required bool fatal,
  });
}

/// Firebase Crashlytics로 보냅니다. Firebase가 켜지지 않았거나 실패해도 앱은 그대로 둡니다.
class FirebaseCrashSender implements CrashSender {
  bool get _ready => Firebase.apps.isNotEmpty;

  @override
  Future<void> setEnabled(bool enabled) async {
    if (!_ready) return;
    try {
      await FirebaseCrashlytics.instance.setCrashlyticsCollectionEnabled(
        enabled,
      );
    } catch (e) {
      debugPrint('오류 보고 설정 실패: $e');
    }
  }

  @override
  Future<void> record(
    Object error,
    StackTrace? stack, {
    required String reason,
    required bool fatal,
  }) async {
    if (!_ready) return;
    try {
      await FirebaseCrashlytics.instance.recordError(
        error,
        stack,
        reason: reason,
        fatal: fatal,
      );
    } catch (e) {
      debugPrint('오류 보고 보내기 실패: $e');
    }
  }
}
