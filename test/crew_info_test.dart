import 'package:flutter_test/flutter_test.dart';
import 'package:runnery_new/friends/data/crew_store.dart';

/// 17-7-1 크루 정보: 정기 모임 글자, 저장 모양.
void main() {
  test('정기 모임 글자', () {
    expect(
      const CrewInfo(days: {4, 2}, minutes: 20 * 60).schedule,
      '매주 화·목 오후 8시',
    );
    expect(
      const CrewInfo(days: {6}, minutes: 7 * 60 + 30).schedule,
      '매주 토 오전 7:30',
    );
    expect(const CrewInfo(minutes: 0).schedule, '오전 12시');
    expect(const CrewInfo().schedule, '');
    expect(CrewInfo.clockWords(7 * 60, dropZero: false), '오전 7:00');
  });

  test('저장했다 읽으면 그대로, 이상한 값은 버려요', () {
    const info = CrewInfo(
      intro: '가볍게 5 km',
      place: '반포',
      days: {0, 3},
      minutes: 1200,
      isPublic: true,
      approval: false,
    );
    final back = CrewInfo.fromJson(info.toJson());
    expect(back.intro, '가볍게 5 km');
    expect(back.place, '반포');
    expect(back.days, {0, 3});
    expect(back.minutes, 1200);
    expect(back.isPublic, isTrue);
    expect(back.approval, isFalse);

    final odd = CrewInfo.fromJson({
      'days': [9, 'x', 1],
      'minutes': 5000,
    });
    expect(odd.days, {1});
    expect(odd.minutes, isNull);
    expect(odd.approval, isTrue);
    expect(CrewInfo.fromJson(null).isEmpty, isTrue);
  });
}
