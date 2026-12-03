import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:runnery_new/friends/data/friend_models.dart' show LiveRun;
import 'package:runnery_new/friends/data/rtdb_live.dart';

/// 3단계 검사: 크루 함께 달리기의 실시간 위치를 Realtime Database(RTDB)에 보낼 모양으로 바꾸고,
/// 받은 값을 다시 [LiveRun]으로 되돌리는 부분(서버에 닿지 않습니다).
///
/// 계획서: docs/realtime-location-plan.md. 3단계 전에는 rtdb_live.dart가 없어서 실패합니다.
/// 칸 이름(km, sec, paused, lat, lng, at)과 점 글자('위도,경도')는 계획서 5장의 관례적인 선택입니다.
void main() {
  // Firebase 계정 번호(uid)는 28글자입니다.
  const uid = 'abcdefghijklmnopqrstuvwxyz12';

  // 서버 시각 자리. 앱에서는 서버가 채우는 값(ServerValue.timestamp)을 넣고, 여기서는 숫자로 대신합니다.
  const at = 1764740000000;

  List<(double, double)> line(int n) => [
    for (var i = 0; i < n; i++) (37.5 + i * 0.0001, 127.0 + i * 0.0001),
  ];

  int bytes(Object? v) => utf8.encode(jsonEncode(v)).length;

  group('보내는 양 (이 작업의 핵심, 계획서 2장 조건)', () {
    test('5초마다 보내는 상태 하나가 100바이트 이하예요', () {
      final run = LiveRun(
        uid: uid,
        distanceKm: 42.195678,
        movingSeconds: 99999,
        position: (37.5678912, 126.9781234),
        route: line(5000),
      );
      final state = RtdbLive.state(run, at: at);
      expect(bytes(state), lessThanOrEqualTo(100));
    });

    test('새 점 하나가 30바이트 이하예요 (1만 번째 점도)', () {
      final route = [...line(9999), (-37.5678912, -126.9781234)];
      final points = RtdbLive.newPoints(route, 9999);
      expect(points.keys, ['9999']);
      // '"번호":"위도,경도"' 한 쌍의 크기(바깥 중괄호 2바이트는 뺍니다).
      expect(bytes({'9999': points['9999']}) - 2, lessThanOrEqualTo(30));
    });

    test('상태에는 지나간 길을 넣지 않아요', () {
      final state = RtdbLive.state(
        LiveRun(uid: uid, position: (37.5, 127.0), route: line(300)),
        at: at,
      );
      expect(
        state.keys.toSet().difference({
          'km',
          'sec',
          'paused',
          'lat',
          'lng',
          'at',
        }),
        isEmpty,
      );
    });

    test('한 번 보낼 때 상태 1개와 새로 생긴 점만 담아요', () {
      final run = LiveRun(uid: uid, distanceKm: 1, route: line(13));
      final u = RtdbLive.updates(run, sentPoints: 10, at: at);
      expect(u.keys.toSet(), {
        'state/$uid',
        'route/$uid/10',
        'route/$uid/11',
        'route/$uid/12',
      });
    });

    test('새 점이 없으면 상태만 보내요', () {
      final run = LiveRun(uid: uid, route: line(5));
      final u = RtdbLive.updates(run, sentPoints: 5, at: at);
      expect(u.keys, ['state/$uid']);
    });
  });

  group('상태 모양', () {
    test('거리는 소수 둘째 자리, 위치는 다섯째 자리(약 1m)까지 보내요', () {
      final state = RtdbLive.state(
        const LiveRun(
          uid: uid,
          distanceKm: 3.14159,
          movingSeconds: 1234,
          paused: true,
          position: (37.123456789, 127.987654321),
        ),
        at: at,
      );
      expect(state['km'], 3.14);
      expect(state['sec'], 1234);
      expect(state['paused'], true);
      expect(state['lat'], 37.12346);
      expect(state['lng'], 127.98765);
      expect(state['at'], at);
    });

    test('GPS를 아직 못 잡았으면 위치 칸을 빼요', () {
      final state = RtdbLive.state(const LiveRun(uid: uid), at: at);
      expect(state.containsKey('lat'), isFalse);
      expect(state.containsKey('lng'), isFalse);
      expect(state['km'], 0);
      expect(state['sec'], 0);
      expect(state['paused'], false);
    });
  });

  group('새 점 고르기', () {
    test('지난번에 보낸 점 뒤의 새 점만 골라요', () {
      final points = RtdbLive.newPoints(line(5), 2);
      expect(points.keys, ['2', '3', '4']);
      expect(points['2'], '37.5002,127.0002');
    });

    test('지난번 수가 이상해도(음수, 길보다 큼) 죽지 않아요', () {
      expect(RtdbLive.newPoints(line(3), -5).keys, ['0', '1', '2']);
      expect(RtdbLive.newPoints(line(3), 10), isEmpty);
      expect(RtdbLive.newPoints(const [], 0), isEmpty);
    });
  });

  group('주소', () {
    test('모집마다 crewLive/{모집} 아래에 둬요', () {
      expect(RtdbLive.runPath('r1'), 'crewLive/r1');
      expect(RtdbLive.statePath('r1', uid), 'crewLive/r1/state/$uid');
      expect(RtdbLive.routePath('r1', uid), 'crewLive/r1/route/$uid');
    });
  });

  group('받은 값 되돌리기', () {
    test('RTDB가 목록 모양으로 준 길(빈칸 섞임)을 순서대로 되돌려요', () {
      // 번호가 0부터 이어지면 RTDB는 표 대신 목록을 주고, 빠진 번호는 null로 채웁니다.
      final route = RtdbLive.routeFrom(<Object?>[
        '37.5,127.0',
        null,
        '37.5002,127.0002',
      ]);
      expect(route, [(37.5, 127.0), (37.5002, 127.0002)]);
    });

    test('표 모양으로 준 길도 번호 순서대로 되돌려요', () {
      final route = RtdbLive.routeFrom(<Object?, Object?>{
        '10': '37.501,127.001',
        '2': '37.5002,127.0002',
        '9': '37.5009,127.0009',
      });
      expect(route, [
        (37.5002, 127.0002),
        (37.5009, 127.0009),
        (37.501, 127.001),
      ]);
    });

    test('이상한 값은 건너뛰어요', () {
      expect(
        RtdbLive.routeFrom(<Object?, Object?>{
          '0': '37.5,127.0',
          'x': '37.6,127.1',
          '1': 'abc',
          '2': 12,
          '3': '37.7',
          '4': null,
        }),
        [(37.5, 127.0)],
      );
      expect(RtdbLive.routeFrom(null), isEmpty);
      expect(RtdbLive.routeFrom('이상한 값'), isEmpty);
    });

    test('상태와 길로 한 사람의 실시간 상태를 만들어요', () {
      final run = RtdbLive.fromState(
        uid,
        <Object?, Object?>{
          'km': 2.5,
          'sec': 900,
          'paused': true,
          'lat': 37.5,
          'lng': 127.0,
          'at': at,
        },
        <Object?>['37.5,127.0', '37.5001,127.0001'],
      );
      expect(run.uid, uid);
      expect(run.distanceKm, 2.5);
      expect(run.movingSeconds, 900);
      expect(run.paused, isTrue);
      expect(run.position, (37.5, 127.0));
      expect(run.route, hasLength(2));
      expect(run.updatedAt, DateTime.fromMillisecondsSinceEpoch(at));
    });

    test('칸이 빠졌거나 모양이 이상해도 기본값으로 만들어요', () {
      final run = RtdbLive.fromState(uid, <Object?, Object?>{'km': '많이'}, null);
      expect(run.distanceKm, 0);
      expect(run.movingSeconds, 0);
      expect(run.paused, isFalse);
      expect(run.position, isNull);
      expect(run.route, isEmpty);
      expect(run.updatedAt, isNull);
      expect(RtdbLive.fromState(uid, null, null).uid, uid);
    });

    test('모집 전체(state, route)에서 함께 달리는 사람 모두를 만들어요', () {
      final runs = RtdbLive.runsFrom(
        <Object?, Object?>{
          'a': <Object?, Object?>{
            'km': 1,
            'sec': 60,
            'paused': false,
            'at': at,
          },
          'b': <Object?, Object?>{
            'km': 2,
            'sec': 120,
            'paused': false,
            'at': at,
          },
        },
        <Object?, Object?>{
          'a': <Object?>['37.5,127.0'],
        },
      );
      expect({for (final r in runs) r.uid: r.distanceKm}, {'a': 1.0, 'b': 2.0});
      expect(runs.firstWhere((r) => r.uid == 'a').route, hasLength(1));
      expect(runs.firstWhere((r) => r.uid == 'b').route, isEmpty);
      expect(RtdbLive.runsFrom(null, null), isEmpty);
    });
  });

  test('여러 번 나눠 보낸 점을 받아 이으면 원래 길과 같아요 (목록·표 모양 모두)', () {
    final route = line(95);
    final received = <String, String>{};
    // 5초마다 새 점이 1~7개씩 생기는 것처럼 나눠 보냅니다.
    var sent = 0;
    for (final end in [3, 10, 11, 40, 41, 60, 95]) {
      received.addAll(RtdbLive.newPoints(route.sublist(0, end), sent));
      sent = end;
    }
    final asList = <Object?>[
      for (var i = 0; i < route.length; i++) received['$i'],
    ];
    for (final value in <Object?>[
      asList,
      Map<Object?, Object?>.from(received),
    ]) {
      final joined = RtdbLive.routeFrom(value);
      expect(joined, hasLength(route.length));
      for (var i = 0; i < route.length; i++) {
        expect(joined[i].$1, closeTo(route[i].$1, 0.00001));
        expect(joined[i].$2, closeTo(route[i].$2, 0.00001));
      }
    }
  });
}
