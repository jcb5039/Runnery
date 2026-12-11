import 'dart:async';
import 'dart:io';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/material.dart';

import 'push_intro_page.dart';

/// 폰의 알림 허용 상태.
enum PushPermission {
  /// 허용함.
  allowed,

  /// 아직 묻지 않았음.
  notAsked,

  /// 거부해서 앱이 다시 물을 수 없음. 폰 설정에서 켜야 함.
  denied,
}

/// 사용자가 누른 알림. 서버 함수(functions/push.js)가 알림에 붙여 보낸 값입니다.
class PushTap {
  const PushTap({required this.type, this.crewId, this.togetherId});

  /// 값이 알림 모양이 아니면 null.
  static PushTap? from(Map<String, dynamic>? data) {
    final type = data?['type'];
    if (type is! String || type.isEmpty) return null;
    String? text(String key) {
      final v = data?[key];
      return v is String && v.isNotEmpty ? v : null;
    }

    return PushTap(
      type: type,
      crewId: text('crewId'),
      togetherId: text('togetherId'),
    );
  }

  /// together(함께 달리기 요청), crew(크루 채팅·모집·공지), crewInvite(크루 초대).
  final String type;
  final String? crewId;
  final String? togetherId;
}

/// 폰의 알림 기능(Firebase Cloud Messaging). 테스트에서는 가짜를 씁니다.
abstract class PushMessenger {
  /// 묻지 않고 지금 상태만 봅니다.
  Future<PushPermission> status();

  /// 폰의 알림 허용 창을 띄웁니다.
  Future<PushPermission> request();

  /// 이 폰의 알림 주소(토큰). 아직 받지 못했으면 null.
  Future<String?> token();

  /// 이 폰의 알림 주소를 없앱니다(로그아웃할 때).
  Future<void> deleteToken();

  /// 알림 주소가 바뀔 때마다 새 주소.
  Stream<String> get tokenChanges;

  /// 앱이 뒤에 있을 때 알림을 눌러 앱으로 돌아오면, 그 알림에 붙은 값.
  Stream<Map<String, dynamic>> get opened;

  /// 꺼진 앱을 알림을 눌러 켰으면 그 알림에 붙은 값. 아니면 null.
  Future<Map<String, dynamic>?> initial();
}

/// 서버에 내 폰의 알림 주소를 적어 두는 곳(`users/{uid}/private/push`). 테스트에서는 가짜를 씁니다.
abstract class PushTokenBackend {
  Future<void> save(String uid, String token);
  Future<void> remove(String uid, String token);
}

/// 푸시 알림: 허용을 묻고, 이 폰의 알림 주소를 서버에 적어 두고, 누른 알림을 화면에 알려 줍니다.
///
/// - 알림을 보내는 것은 서버 함수(functions/index.js의 push…)만 합니다.
/// - 허용은 크루에 처음 들어가거나 함께 달리기 요청을 처음 보낼 때 [maybeAsk]로 묻습니다(2026-12-11 결정).
///   폰의 허용 창 앞에 안내 화면([PushIntroPage])을 먼저 보여 줍니다.
/// - 앱을 켜 둔 동안에는 폰 알림을 띄우지 않고 앱 안의 배너·빨간 점으로 알립니다.
/// - 폰에는 아무것도 저장하지 않습니다.
class PushService {
  PushService({this._messenger, this._tokens, String? Function()? uid})
    : _uid = uid ?? (() => null);

  /// 앱 전체가 씁니다. `main.dart`가 진짜 연결을 넣기 전(위젯 테스트 포함)에는 아무 일도 하지 않습니다.
  static PushService instance = PushService();

  final PushMessenger? _messenger;
  final PushTokenBackend? _tokens;
  final String? Function() _uid;

  /// 사용자가 누른 알림. 화면([MainTabs])이 읽고 나면 null로 되돌립니다.
  final ValueNotifier<PushTap?> tap = ValueNotifier(null);

  bool _started = false;

  /// 이번에 앱을 켠 동안 안내 화면을 이미 보여 줬으면 true.
  bool _asked = false;

  /// 서버에 적어 둔 (계정, 주소).
  String? _savedUid, _savedToken;

  /// 로그인해 홈에 들어올 때마다 부릅니다. 알림을 허용한 폰이면 주소를 서버에 적습니다.
  Future<void> start() async {
    final m = _messenger;
    if (m == null) return;
    if (!_started) {
      _started = true;
      m.tokenChanges.listen((t) => unawaited(_save(t)), onError: (_) {});
      m.opened.listen(_opened, onError: (_) {});
      try {
        _opened(await m.initial());
      } catch (_) {
        // 알림으로 켠 것이 아닌 것으로 봅니다.
      }
    }
    await _sync();
  }

  void _opened(Map<String, dynamic>? data) {
    final t = PushTap.from(data);
    if (t != null) tap.value = t;
  }

  Future<void> _sync() async {
    final m = _messenger;
    if (m == null) return;
    try {
      if (await m.status() != PushPermission.allowed) return;
      final token = await m.token();
      if (token != null) await _save(token);
    } catch (_) {
      // 다음에 앱을 켤 때 다시 적습니다.
    }
  }

  Future<void> _save(String token) async {
    final uid = _uid();
    if (uid == null || _tokens == null) return;
    if (uid == _savedUid && token == _savedToken) return;
    try {
      await _tokens.save(uid, token);
      _savedUid = uid;
      _savedToken = token;
    } catch (_) {
      // 다음에 앱을 켤 때 다시 적습니다.
    }
  }

  /// 알림 허용을 아직 묻지 않았으면 안내 화면을 보여 주고 폰의 허용 창을 띄웁니다.
  /// 이미 답했거나(허용·거부) 이번에 앱을 켠 동안 보여 줬으면 아무것도 하지 않습니다.
  Future<void> maybeAsk(BuildContext context) async {
    final m = _messenger;
    if (m == null || _asked) return;
    try {
      if (await m.status() != PushPermission.notAsked) return;
    } catch (_) {
      return;
    }
    if (!context.mounted) return;
    _asked = true;
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => PushIntroPage(service: this),
      ),
    );
  }

  /// 폰의 알림 허용 창을 띄우고, 허용하면 주소를 서버에 적습니다. 안내 화면의 '계속'이 부릅니다.
  Future<PushPermission> request() async {
    final m = _messenger;
    if (m == null) return PushPermission.denied;
    PushPermission result;
    try {
      result = await m.request();
    } catch (_) {
      return PushPermission.notAsked;
    }
    if (result == PushPermission.allowed) unawaited(_sync());
    return result;
  }

  /// 로그아웃하기 직전에 부릅니다. 이 폰으로 [uid]의 알림이 더 오지 않게 주소를 지웁니다.
  /// 인터넷이 없으면 지우지 못하고 넘어갑니다(로그아웃은 막지 않음).
  Future<void> forget(String uid) async {
    final m = _messenger;
    if (m == null) return;
    const wait = Duration(seconds: 3);
    try {
      final token = _savedToken ?? await m.token().timeout(wait);
      if (token != null) await _tokens?.remove(uid, token).timeout(wait);
    } catch (_) {
      // 아래에서 주소 자체를 없애면 서버가 다음에 보낼 때 지웁니다.
    }
    try {
      await m.deleteToken().timeout(wait);
    } catch (_) {
      // 지우지 못해도 로그아웃은 계속합니다.
    }
    _savedUid = null;
    _savedToken = null;
  }
}

/// 진짜 폰 알림 기능.
///
/// 알림 주소는 예전 방식(토큰)을 씁니다. 패키지 17부터 새 방식(register·설치 번호)을 권하지만 아직 써 보지
/// 못했고, 예전 방식은 앱과 서버(functions/index.js의 sendPush) 양쪽에서 그대로 됩니다. 옮길 때는 둘을 함께 바꿉니다.
// ignore_for_file: deprecated_member_use
class FirebasePushMessenger implements PushMessenger {
  FirebaseMessaging get _fm => FirebaseMessaging.instance;

  static PushPermission _map(AuthorizationStatus s) => switch (s) {
    AuthorizationStatus.authorized ||
    AuthorizationStatus.provisional => PushPermission.allowed,
    AuthorizationStatus.notDetermined => PushPermission.notAsked,
    _ => PushPermission.denied,
  };

  @override
  Future<PushPermission> status() async =>
      _map((await _fm.getNotificationSettings()).authorizationStatus);

  @override
  Future<PushPermission> request() async =>
      _map((await _fm.requestPermission()).authorizationStatus);

  @override
  Future<String?> token() async {
    if (Platform.isIOS) {
      // 아이폰은 허용 직후 애플 쪽 주소가 조금 늦게 옵니다. 없으면 잠깐 기다렸다 다시 봅니다.
      for (var i = 0; await _fm.getAPNSToken() == null; i++) {
        if (i == 3) return null;
        await Future<void>.delayed(const Duration(seconds: 1));
      }
    }
    return _fm.getToken();
  }

  @override
  Future<void> deleteToken() => _fm.deleteToken();

  @override
  Stream<String> get tokenChanges => _fm.onTokenRefresh;

  @override
  Stream<Map<String, dynamic>> get opened =>
      FirebaseMessaging.onMessageOpenedApp.map((m) => m.data);

  @override
  Future<Map<String, dynamic>?> initial() async =>
      (await _fm.getInitialMessage())?.data;
}

/// 진짜 서버(Firestore `users/{uid}/private/push`)에 알림 주소를 적습니다. 규칙은 firestore.rules에 있습니다.
class FirestorePushTokens implements PushTokenBackend {
  DocumentReference<Map<String, dynamic>> _doc(String uid) => FirebaseFirestore
      .instance
      .collection('users')
      .doc(uid)
      .collection('private')
      .doc('push');

  @override
  Future<void> save(String uid, String token) async {
    try {
      await _doc(uid).set({
        'tokens': FieldValue.arrayUnion([token]),
        'updatedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));
    } on FirebaseException catch (e) {
      if (e.code != 'permission-denied') rethrow;
      // 폰 10대를 넘었으면(규칙) 예전 주소를 버리고 이 폰만 남깁니다.
      await _doc(uid).set({
        'tokens': [token],
        'updatedAt': FieldValue.serverTimestamp(),
      });
    }
  }

  @override
  Future<void> remove(String uid, String token) async {
    try {
      await _doc(uid).update({
        'tokens': FieldValue.arrayRemove([token]),
        'updatedAt': FieldValue.serverTimestamp(),
      });
    } on FirebaseException catch (e) {
      // 적어 둔 적이 없으면 지울 것도 없습니다.
      if (e.code != 'not-found') rethrow;
    }
  }
}
