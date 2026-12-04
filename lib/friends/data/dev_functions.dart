import 'dart:convert';
import 'dart:io';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';

import 'friend_backend.dart' show FriendException;

/// 실험용 앱('러너리 테스트', tool/build_dev_ios.sh)에서만 쓰는 서버 함수 부르기.
///
/// 진짜 폰이 맥의 연습 서버(에뮬레이터)를 쓸 때, 아이폰의 Firebase 서버 함수 도구는
/// "Refusing to send Auth ... tokens over HTTP to non-loopback host"로 로그인 정보를
/// 다른 기기에 http로 보내지 않습니다. 그래서 이때만 앱이 직접 http로 서버 함수를 부릅니다
/// (보내는 모양 {"data": ...}, 받는 모양 {"result": ...} 또는 {"error": ...}는 Firebase 서버 함수의 약속).
///
/// [enabled]는 빌드할 때 정해지는 값이라 진짜 앱(USE_EMULATOR 없음)과 시뮬레이터(localhost)에서는
/// 항상 false이고, 그때는 지금처럼 Firebase 도구를 씁니다.
class DevFunctions {
  DevFunctions._();

  static const _host = String.fromEnvironment(
    'EMULATOR_HOST',
    defaultValue: 'localhost',
  );

  /// 실험용 빌드이고 연습 서버가 다른 기기(맥)에 있을 때만 true.
  static const enabled =
      bool.fromEnvironment('USE_EMULATOR') &&
      _host != 'localhost' &&
      _host != '127.0.0.1';

  /// 서버 함수 [name]을 [data]로 부르고 결과를 돌려줍니다. 서버가 거절하면 그 문구로 [FriendException].
  static Future<Map<String, dynamic>> call(
    String name,
    Map<String, Object?> data,
  ) async {
    final client = HttpClient();
    String raw = '';
    var step = '로그인 확인표';
    try {
      final token = await FirebaseAuth.instance.currentUser?.getIdToken();
      final project = Firebase.app().options.projectId;
      step = '보내기';
      final request = await client.postUrl(
        Uri.parse('http://$_host:5001/$project/asia-northeast3/$name'),
      );
      // 보낼 내용을 바이트로 미리 만들어 길이를 알려 줍니다(길이를 모르면 조각 나눠 보내기가 되어
      // 받는 쪽에 따라 못 읽을 수 있음).
      final bytes = utf8.encode(jsonEncode({'data': data}));
      request.headers.contentType = ContentType.json;
      request.contentLength = bytes.length;
      if (token != null) request.headers.set('Authorization', 'Bearer $token');
      request.add(bytes);
      final response = await request.close();
      raw = await response.transform(utf8.decoder).join();
      final body = jsonDecode(raw);
      if (body is Map && body['error'] is Map) {
        final message = (body['error'] as Map)['message'];
        throw FriendException(
          message is String && message.isNotEmpty ? message : '잠시 후 다시 시도해주세요',
        );
      }
      final result = body is Map ? body['result'] : null;
      return result is Map ? Map<String, dynamic>.from(result) : {};
    } on FriendException {
      rethrow;
    } catch (e) {
      // 실험용 앱에서는 원인을 찾을 수 있게 실제 오류를 화면(빨간 글씨)에 그대로 보여 줍니다.
      final answer = raw.isEmpty
          ? ''
          : ' · 답: ${raw.substring(0, raw.length.clamp(0, 80))}';
      throw FriendException('[연습 서버 · $step] ${e.runtimeType}: $e$answer');
    } finally {
      client.close();
    }
  }
}
