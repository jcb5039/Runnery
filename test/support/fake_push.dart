import 'dart:async';

import 'package:jump/notifications/push_service.dart';

/// 폰 알림 기능 가짜. [current]를 정해 두고, 허용 창을 몇 번 띄웠는지 셉니다.
class FakePushMessenger implements PushMessenger {
  FakePushMessenger(this.current, {this.afterRequest, this.device = 'token-1'});

  PushPermission current;

  /// 허용 창에서 사용자가 고른 결과. 없으면 [current] 그대로.
  final PushPermission? afterRequest;

  /// 이 폰의 알림 주소. 지우면 null.
  String? device;
  int requests = 0, deleted = 0;

  /// 꺼진 앱을 켠 알림.
  Map<String, dynamic>? launch;

  final tokens = StreamController<String>.broadcast();
  final taps = StreamController<Map<String, dynamic>>.broadcast();

  @override
  Future<PushPermission> status() async => current;

  @override
  Future<PushPermission> request() async {
    requests++;
    if (afterRequest != null) current = afterRequest!;
    return current;
  }

  @override
  Future<String?> token() async => device;

  @override
  Future<void> deleteToken() async {
    deleted++;
    device = null;
  }

  @override
  Stream<String> get tokenChanges => tokens.stream;

  @override
  Stream<Map<String, dynamic>> get opened => taps.stream;

  @override
  Future<Map<String, dynamic>?> initial() async => launch;
}

/// 서버의 알림 주소 칸 가짜(계정 → 주소들).
class FakePushTokens implements PushTokenBackend {
  final saved = <String, Set<String>>{};
  int writes = 0;

  @override
  Future<void> save(String uid, String token) async {
    writes++;
    (saved[uid] ??= {}).add(token);
  }

  @override
  Future<void> remove(String uid, String token) async {
    saved[uid]?.remove(token);
  }
}
