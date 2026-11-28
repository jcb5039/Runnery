import 'package:cloud_firestore/cloud_firestore.dart';

import 'friend_models.dart' show LiveRun;

/// 함께 달리는 동안의 실시간 상태를 서버에 두는 방식(친구 약속과 크루 모집이 같이 씁니다).
///
/// 실시간 문서(`.../live/{uid}`)는 5초마다 바뀌고, 바뀔 때마다 함께 달리는 모두에게 통째로 갑니다.
/// 그래서 지나간 길 전체를 넣지 않고 마지막 조각 이후의 점([tail])만 넣습니다. 점이 [chunkSize]개
/// 모일 때마다 조각 문서(`.../live/{uid}/route/{번호}`) 하나로 따로 저장하고, 받는 폰은 새로 생긴
/// 조각만 한 번 받습니다. 화면에는 조각과 [tail]을 이어 지금처럼 전체 길을 그립니다.
///
/// 예전 앱은 길 전체를 실시간 문서의 `route`에 덧붙였습니다. 섞여 달려도 길이 보이도록 그것도 읽습니다.
abstract final class LiveRoute {
  /// 조각 하나에 담는 점 수. 점은 15m마다 하나라 약 600m입니다.
  static const chunkSize = 40;

  /// 점 하나를 '순서,위도,경도' 글자로 바꿉니다. 위도·경도는 소수 다섯째 자리(약 1m)까지.
  static String pointText(int index, (double, double) p) =>
      '$index,${_round5(p.$1)},${_round5(p.$2)}';

  static double _round5(double v) => (v * 100000).round() / 100000;

  /// 이번에 올릴 것: 새로 다 찬 조각들(번호, 점 글자), 실시간 문서에 넣을 [tail], 다 찬 조각 수.
  /// [sentPoints]는 지난번까지 올린 점 수입니다. 지난번에 실패했으면 같은 조각을 다시 올려도 됩니다.
  static LivePlan plan(List<(double, double)> route, int sentPoints) {
    final sealed = route.length ~/ chunkSize;
    final from = (sentPoints.clamp(0, route.length)) ~/ chunkSize;
    return LivePlan(
      chunks: [
        for (var k = from; k < sealed; k++)
          (
            k,
            [
              for (var i = k * chunkSize; i < (k + 1) * chunkSize; i++)
                pointText(i, route[i]),
            ],
          ),
      ],
      tail: [
        for (var i = sealed * chunkSize; i < route.length; i++)
          pointText(i, route[i]),
      ],
      chunkCount: sealed,
    );
  }

  /// '순서,위도,경도' 글자들을 순서대로 이어 길로 만듭니다. 같은 순서가 여러 번 있으면 하나만 씁니다.
  static List<(double, double)> assemble(Iterable<Object?> texts) {
    final points = <int, (double, double)>{};
    for (final t in texts) {
      if ('$t'.split(',') case [final i, final a, final b]) {
        if ((int.tryParse(i), double.tryParse(a), double.tryParse(b)) case (
          final i?,
          final a?,
          final b?,
        )) {
          points[i] = (a, b);
        }
      }
    }
    final order = points.keys.toList()..sort();
    return [for (final i in order) points[i]!];
  }

  /// 실시간 문서에 올릴 값(조각은 [write]가 함께 올립니다).
  static Map<String, Object> data(LiveRun run, LivePlan plan) {
    final position = run.position;
    return {
      'distanceKm': (run.distanceKm * 100).round() / 100,
      'movingSeconds': run.movingSeconds,
      'paused': run.paused,
      if (position != null) ...{
        'lat': _round5(position.$1),
        'lng': _round5(position.$2),
      },
      'tail': plan.tail,
      'chunks': plan.chunkCount,
      'updatedAt': FieldValue.serverTimestamp(),
    };
  }

  /// 내 실시간 상태를 올립니다. 새 조각과 실시간 문서를 한 번에 써서, 받는 폰이 아직 없는 조각을
  /// 찾는 일이 없게 합니다.
  static Future<void> write(
    DocumentReference<Map<String, dynamic>> doc,
    LiveRun run,
    int sentPoints,
  ) {
    final plan = LiveRoute.plan(run.route, sentPoints);
    final batch = doc.firestore.batch();
    for (final (k, points) in plan.chunks) {
      batch.set(doc.collection('route').doc('$k'), {'points': points});
    }
    batch.set(doc, data(run, plan), SetOptions(merge: true));
    return batch.commit();
  }

  /// 함께 달리는 사람들의 실시간 상태. 조각은 처음 보이는 것만 한 번 받아 기억해 두고,
  /// 받지 못한 조각은 다음 소식(5초 뒤)에 다시 받습니다.
  static Stream<List<LiveRun>> watch(
    CollectionReference<Map<String, dynamic>> live,
  ) {
    final chunks = <String, Map<int, List<Object?>>>{};
    return live.snapshots().asyncMap((snapshot) async {
      final runs = <LiveRun>[];
      for (final doc in snapshot.docs) {
        final d = doc.data();
        final count = (d['chunks'] as num?)?.toInt() ?? 0;
        final have = chunks.putIfAbsent(doc.id, () => {});
        for (var k = 0; k < count; k++) {
          if (have.containsKey(k)) continue;
          try {
            final chunk = await doc.reference
                .collection('route')
                .doc('$k')
                .get();
            final points = chunk.data()?['points'];
            if (points is List) have[k] = points;
          } catch (_) {
            // 다음 소식 때 다시 받습니다.
          }
        }
        runs.add(fromData(doc.id, d, [for (final c in have.values) ...c]));
      }
      return runs;
    });
  }

  /// 실시간 문서와 이미 받은 조각의 점으로 상태를 만듭니다.
  static LiveRun fromData(
    String uid,
    Map<String, dynamic> d,
    List<Object?> chunkPoints,
  ) {
    final lat = d['lat'], lng = d['lng'];
    return LiveRun(
      uid: uid,
      distanceKm: (d['distanceKm'] as num?)?.toDouble() ?? 0,
      movingSeconds: (d['movingSeconds'] as num?)?.toInt() ?? 0,
      paused: d['paused'] == true,
      position: lat is num && lng is num
          ? (lat.toDouble(), lng.toDouble())
          : null,
      route: assemble([
        ...?(d['route'] as List?),
        ...chunkPoints,
        ...?(d['tail'] as List?),
      ]),
      updatedAt: d['updatedAt'] is Timestamp
          ? (d['updatedAt'] as Timestamp).toDate()
          : null,
    );
  }

  /// 내 실시간 문서와 조각을 지웁니다.
  static Future<void> delete(
    DocumentReference<Map<String, dynamic>> doc,
  ) async {
    final route = await doc.collection('route').get();
    final batch = doc.firestore.batch();
    for (final chunk in route.docs) {
      batch.delete(chunk.reference);
    }
    batch.delete(doc);
    await batch.commit();
  }
}

/// [LiveRoute.plan]의 결과.
class LivePlan {
  const LivePlan({
    required this.chunks,
    required this.tail,
    required this.chunkCount,
  });

  /// 새로 다 찬 조각(번호, '순서,위도,경도' 글자들).
  final List<(int, List<String>)> chunks;

  /// 마지막 조각 이후의 점.
  final List<String> tail;

  /// 다 찬 조각 수.
  final int chunkCount;
}
