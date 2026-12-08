// 사람마다 따로 적는 크루 모집(2026-12-08)의 사람별 문서를 모집 문서에 합치는 규칙 시험.
// 서버 functions/crew_member.js의 assembleRun과 같은 결과여야 합니다(functions/crew_member.test.js).
import 'package:flutter_test/flutter_test.dart';
import 'package:jump/friends/data/crew_backend.dart';

void main() {
  const doc = <String, dynamic>{
    'v': 2,
    'host': 'a',
    'title': '한강',
    'status': 'open',
    'members': <String>[],
  };

  test('대기실 명단은 들어온 순서(같으면 uid 순)로 합쳐요', () {
    final out = mergeRunParts(
      doc,
      members: [
        (id: 'c', data: {'at': 30, 'color': 2, 'group': 1}),
        (id: 'a', data: {'at': 10, 'color': 0, 'group': null}),
        (id: 'b', data: {'at': 30, 'color': 1, 'group': 0}),
      ],
    );
    expect(out['members'], ['a', 'b', 'c']);
    expect(out['colors'], {'a': 0, 'b': 1, 'c': 2});
    expect(out['groupOf'], {'b': 0, 'c': 1});
  });

  test('끝낸 기록은 모집 문서 것이 먼저이고, 없는 사람만 각자 적은 것으로 채워요', () {
    final out = mergeRunParts(
      {
        ...doc,
        'status': 'started',
        'results': {
          'a': {'distanceKm': 1},
        },
      },
      results: [
        (id: 'a', data: {'distanceKm': 9}),
        (id: 'b', data: {'distanceKm': 2}),
      ],
    );
    final results = out['results'] as Map;
    expect((results['a'] as Map)['distanceKm'], 1);
    expect((results['b'] as Map)['distanceKm'], 2);
  });

  test('합칠 것이 없으면 모집 문서 그대로예요', () {
    expect(mergeRunParts(doc), doc);
  });
}
