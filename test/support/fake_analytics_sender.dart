import 'package:runnery_new/analytics/app_analytics.dart';

/// 진짜 Firebase 대신 보낸 통계를 모아 둡니다.
class FakeAnalyticsSender implements AnalyticsSender {
  final screens = <String>[];
  bool? enabled;

  @override
  Future<void> setEnabled(bool enabled) async => this.enabled = enabled;

  @override
  Future<void> screen(String name) async => screens.add(name);
}
