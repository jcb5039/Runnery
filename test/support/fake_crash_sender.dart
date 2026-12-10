import 'package:jump/analytics/crash_report.dart';

/// 진짜 Firebase 대신 보낸 오류를 모아 둡니다.
class FakeCrashSender implements CrashSender {
  final reports = <({Object error, String reason, bool fatal})>[];
  bool? enabled;

  @override
  Future<void> setEnabled(bool enabled) async => this.enabled = enabled;

  @override
  Future<void> record(
    Object error,
    StackTrace? stack, {
    required String reason,
    required bool fatal,
  }) async => reports.add((error: error, reason: reason, fatal: fatal));
}
