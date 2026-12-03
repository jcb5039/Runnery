import 'package:firebase_analytics/firebase_analytics.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';

import '../profile/setting/profile_setting.dart';

/// 앱 사용 통계: 어떤 탭에 오래 머물고 어느 탭에 자주 들어가는지 봅니다.
///
/// - 누구인지와 잇지 않으려고 계정 번호(uid)나 이름은 보내지 않습니다.
/// - 광고용 식별자·광고 맞춤 신호는 앱 설정 파일(Info.plist·AndroidManifest.xml)에서 꺼 두었습니다.
/// - 수집도 앱 설정 파일에서 처음부터 꺼 두고, 설정 > '사용 통계 보내기'를 읽은 뒤 켜져 있을 때만 켭니다.
///   그래서 끈 사람은 앱을 켠 직후에도 보내지 않습니다.
/// - 머문 시간은 Firebase가 앱이 화면에 떠 있는 동안만 자동으로 셉니다.
class AppAnalytics {
  AppAnalytics({AnalyticsSender? sender})
    : _sender = sender ?? FirebaseAnalyticsSender();

  /// 앱 전체가 씁니다. [attach]를 부르기 전(테스트 포함)에는 아무것도 보내지 않습니다.
  /// 테스트에서만 가짜로 바꿔 넣습니다.
  static AppAnalytics instance = AppAnalytics();

  final AnalyticsSender _sender;
  bool _enabled = false;

  /// 지금 보고 있는 화면 이름. 수집을 다시 켜면 이 화면부터 셉니다.
  String? _current;

  /// 설정 > '사용 통계 보내기'를 따라 수집을 켜고 끕니다. 앱을 켤 때 한 번 부릅니다.
  void attach(ProfileSettings settings) {
    void apply() => setEnabled(settings.analytics);
    settings.addListener(apply);
    apply();
  }

  Future<void> setEnabled(bool enabled) async {
    if (enabled == _enabled) return;
    _enabled = enabled;
    await _sender.setEnabled(enabled);
    if (enabled && _current != null) await _sender.screen(_current!);
  }

  /// 화면(탭)을 바꿨다고 알립니다.
  Future<void> screen(String name) async {
    _current = name;
    if (_enabled) await _sender.screen(name);
  }
}

/// 통계를 실제로 보내는 곳. 테스트에서는 가짜로 바꿉니다.
abstract class AnalyticsSender {
  Future<void> setEnabled(bool enabled);
  Future<void> screen(String name);
}

/// Firebase Analytics로 보냅니다. Firebase가 켜지지 않았거나 실패해도 앱은 그대로 둡니다.
class FirebaseAnalyticsSender implements AnalyticsSender {
  bool get _ready => Firebase.apps.isNotEmpty;

  @override
  Future<void> setEnabled(bool enabled) async {
    if (!_ready) return;
    try {
      await FirebaseAnalytics.instance.setAnalyticsCollectionEnabled(enabled);
    } catch (e) {
      debugPrint('사용 통계 설정 실패: $e');
    }
  }

  @override
  Future<void> screen(String name) async {
    if (!_ready) return;
    try {
      await FirebaseAnalytics.instance.logScreenView(
        screenName: name,
        screenClass: name,
      );
    } catch (e) {
      debugPrint('사용 통계 보내기 실패: $e');
    }
  }
}
