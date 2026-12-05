import 'package:flutter/foundation.dart';

import 'friend_models.dart' show TogetherResult;

/// 크루 하나. 멤버만 읽을 수 있고, 들어오는 방법은 멤버가 보낸 초대뿐입니다.
@immutable
class Crew {
  const Crew({
    required this.id,
    required this.name,
    required this.owner,
    required this.members,
    this.createdAt,
    this.notice,
    this.lastMessage,
    this.code,
    this.info = const CrewInfo(),
    this.runGroups = const [],
  });
  final String id, name;

  /// 지난번 큰 모집(20명 넘게)에서 정한 조 이름. 다음 큰 모집을 만들 때 미리 채웁니다. 서버 함수가 씁니다.
  final List<String> runGroups;

  /// 17-7-1 크루 만들기에서 정한 소개·활동·공개 설정. 예전 크루는 비어 있습니다.
  final CrewInfo info;

  /// 방장(크루장) uid. 멤버 내보내기·공지 쓰기를 할 수 있습니다.
  final String owner;

  /// 멤버 uid(방장 포함).
  final List<String> members;
  final DateTime? createdAt;
  final CrewNotice? notice;

  /// 목록에 보여 줄 마지막 메시지. 아직 없으면 null.
  final CrewLastMessage? lastMessage;

  /// 초대 코드(영어 대문자·숫자 6자리). 친구가 아니어도 이 코드로 들어올 수 있습니다. 예전 크루는 없을 수 있습니다.
  final String? code;

  /// 코드에 쓰는 글자(헷갈리는 0·O·1·I·L은 뺌). 서버 함수(functions/crew_code.js)와 같습니다.
  static const codeAlphabet = 'ABCDEFGHJKMNPQRSTUVWXYZ23456789';
  static const codeLength = 6;

  /// 입력한 코드를 대문자로 바꾸고 띄어쓰기를 지웁니다. 코드 모양이 아니면 null.
  static String? normalizeCode(String text) {
    final code = text.replaceAll(RegExp(r'\s'), '').toUpperCase();
    if (code.length != codeLength) return null;
    for (final c in code.split('')) {
      if (!codeAlphabet.contains(c)) return null;
    }
    return code;
  }

  /// 크루 최대 인원.
  static const maxMembers = 200;

  /// 크루 이름 최대 글자 수.
  static const maxName = 20;

  bool isOwner(String uid) => owner == uid;

  /// 목록 정렬 기준: 마지막 메시지 시각, 없으면 만든 시각.
  DateTime get activeAt =>
      lastMessage?.at ?? createdAt ?? DateTime.fromMillisecondsSinceEpoch(0);
}

/// 17-7-1 크루 정보: 소개, 주로 달리는 곳, 정기 모임(요일·시각), 공개 설정, 가입 승인.
/// 공개 크루 찾기·가입 신청은 아직 없어서 [isPublic]·[approval]은 저장만 합니다(2026-12-02 사용자 결정).
@immutable
class CrewInfo {
  const CrewInfo({
    this.intro = '',
    this.place = '',
    this.days = const {},
    this.minutes,
    this.isPublic = false,
    this.approval = true,
  });

  /// 소개(60자까지).
  final String intro;

  /// 주로 달리는 곳(20자까지).
  final String place;

  /// 정기 모임 요일. 0 일요일 ~ 6 토요일.
  final Set<int> days;

  /// 정기 모임 시각(자정부터 분). 없으면 null.
  final int? minutes;

  /// 공개 크루인지(누구나 찾아보고 가입 신청). 아니면 초대받은 사람만.
  final bool isPublic;

  /// 크루장이 승인해야 들어올 수 있는지(공개 크루일 때).
  final bool approval;

  static const maxIntro = 60;
  static const maxPlace = 20;
  static const dayNames = ['일', '월', '화', '수', '목', '금', '토'];

  bool get isEmpty =>
      intro.isEmpty && place.isEmpty && days.isEmpty && minutes == null;

  /// '매주 화·목 오후 8시'. 요일이 없으면 시각만('오후 8시'), 둘 다 없으면 빈 글자.
  String get schedule {
    final parts = <String>[];
    if (days.isNotEmpty) {
      final sorted = days.toList()..sort();
      parts.add('매주 ${sorted.map((d) => dayNames[d]).join('·')}');
    }
    if (minutes case final m?) parts.add(clockWords(m));
    return parts.join(' ');
  }

  /// 자정부터 [m]분을 '오전 7:00'·'오후 8시' 처럼(정각이면 분을 뺌).
  static String clockWords(int m, {bool dropZero = true}) {
    final h = m ~/ 60 % 24, min = m % 60;
    final half = h < 12 ? '오전' : '오후';
    final h12 = h % 12 == 0 ? 12 : h % 12;
    if (dropZero && min == 0) return '$half $h12시';
    return '$half $h12:${min.toString().padLeft(2, '0')}';
  }

  Map<String, Object?> toJson() => {
    'intro': intro,
    'place': place,
    'days': (days.toList()..sort()),
    'minutes': ?minutes,
    'public': isPublic,
    'approval': approval,
  };

  static CrewInfo fromJson(Object? d) {
    if (d is! Map) return const CrewInfo();
    final m = d['minutes'];
    return CrewInfo(
      intro: d['intro'] is String ? d['intro'] as String : '',
      place: d['place'] is String ? d['place'] as String : '',
      days: {
        for (final v in d['days'] as List? ?? const [])
          if (v is int && v >= 0 && v <= 6) v,
      },
      minutes: m is int && m >= 0 && m < 24 * 60 ? m : null,
      isPublic: d['public'] == true,
      approval: d['approval'] != false,
    );
  }
}

/// 크루 공지(방장만 씁니다).
@immutable
class CrewNotice {
  const CrewNotice({required this.text, required this.by, required this.at});
  final String text, by;
  final DateTime at;

  static const maxText = 200;
}

/// 크루 목록에 보이는 마지막 메시지 요약.
@immutable
class CrewLastMessage {
  const CrewLastMessage({
    required this.uid,
    required this.text,
    required this.at,
  });
  final String uid, text;
  final DateTime at;

  /// 목록에 담는 글자 수.
  static const maxText = 100;
}

/// 채팅방 메시지 종류. 글자 말고는 들어옴·나감·내보냄 안내와 함께 달리기 모집 카드(run)입니다.
/// share: 끝난 모집을 '크루 채팅방에 공유'로 올린 카드(2026-12-05). 예전 앱은 모르는 종류라
/// 글(text)로 보여 줍니다.
enum CrewMessageKind { text, join, leave, kick, run, share }

/// 채팅방 메시지 하나.
@immutable
class CrewMessage {
  const CrewMessage({
    required this.id,
    required this.uid,
    required this.kind,
    required this.createdAt,
    this.text = '',
    this.target,
    this.runId,
  });
  final String id;

  /// 쓴 사람. 내보냄(kick)이면 내보낸 방장입니다.
  final String uid;
  final CrewMessageKind kind;
  final String text;

  /// 내보냄(kick)이면 내보낸 사람.
  final String? target;

  /// 모집 카드(run)·공유 카드(share)면 그 모집 번호. 모집 카드의 제목은 [text]에 있습니다.
  final String? runId;

  /// 서버 시각. 막 보낸 메시지는 서버가 시각을 정하기 전이라 null일 수 있습니다.
  final DateTime? createdAt;

  static const maxText = 1000;
}

/// 크루에서 나에 대한 정보: 들어온 시각, 마지막으로 읽은 시각, 알림 끄기.
@immutable
class CrewMember {
  const CrewMember({
    required this.uid,
    required this.joinedAt,
    this.lastReadAt,
    this.muted = false,
  });
  final String uid;
  final DateTime joinedAt;
  final DateTime? lastReadAt;
  final bool muted;
}

/// 크루 초대. 받은 사람은 아직 멤버가 아니라 크루를 읽지 못해서, 초대에 크루 이름을 함께 담습니다.
@immutable
class CrewInvite {
  const CrewInvite({
    required this.crewId,
    required this.crewName,
    required this.from,
    required this.to,
    this.createdAt,
  });
  final String crewId, crewName, from, to;
  final DateTime? createdAt;

  String get id => '${crewId}_$to';
}

/// 함께 달리기 모집의 상태: 모으는 중 · 출발함 · 팀 기록 끝 · 닫힘(팀장이 나감).
enum CrewRunStatus { open, started, ended, closed }

/// 종료 투표: 출발하고 2시간이 지나도 팀이 끝나지 않으면 서버가 엽니다.
/// 참가자의 20%(최소 1명)가 '종료'를 누르면 끝나고, 30분 동안 '끝내지 않기'가 없어도 끝납니다.
@immutable
class CrewRunVote {
  const CrewRunVote({
    required this.askedAt,
    this.end = const {},
    this.keep = const {},
  });
  final DateTime askedAt;
  final Set<String> end, keep;

  bool answered(String uid) => end.contains(uid) || keep.contains(uid);
}

/// 팀 기록의 한 사람: 팀장이 팀을 끝낸 때(또는 모두 끝낸 때)의 거리·시간.
@immutable
class CrewTeamEntry {
  const CrewTeamEntry({
    required this.distanceKm,
    required this.movingSeconds,
    this.finished = false,
  });
  final double distanceKm;
  final int movingSeconds;

  /// 팀이 끝나기 전에 스스로 끝냈는지.
  final bool finished;
}

/// 팀 기록에 남은 한 사람의 지나간 길. 팀 달리기가 끝나면 서버가 실시간 상태에서 옮겨 저장합니다
/// (출발·도착 200m는 잘라 냄). 크루 멤버 누구나 '기록 보기'에서 봅니다.
@immutable
class CrewRunRoute {
  const CrewRunRoute({
    required this.uid,
    required this.color,
    this.points = const [],
  });
  final String uid;

  /// 대기실에서 고른 이름표 색 번호.
  final int color;

  /// 지나간 길(위도, 경도).
  final List<(double, double)> points;
}

/// 크루 함께 달리기 모집(대기실). 바꾸는 건 모두 서버 함수가 하고, 앱은 읽기만 합니다.
@immutable
class CrewRun {
  const CrewRun({
    required this.id,
    required this.crewId,
    required this.host,
    required this.title,
    required this.members,
    this.colors = const {},
    this.ready = const {},
    this.status = CrewRunStatus.open,
    this.createdAt,
    this.startedAt,
    this.endedAt,
    this.results = const {},
    this.team = const {},
    this.vote,
    this.lead,
    this.groups = const [],
    this.groupOf = const {},
  });
  final String id, crewId;

  /// 큰 모집(20명 넘게)의 조 이름. 비어 있으면 보통 모집(20명까지)입니다. 출발하면 아무도 없는 조는 빠집니다.
  final List<String> groups;

  /// 큰 모집에서 각자 들어간 조 번호([groups]의 번호). 아직 조를 안 고른 사람은 없습니다.
  final Map<String, int> groupOf;

  /// 모집을 연 사람(팀장). 이 모집에서만 팀장입니다.
  final String host;

  /// 팀장이 나가(앱이 꺼져) 팀 끝내기를 넘겨받은 사람. 없으면 팀장이 맡습니다. 서버가 정합니다.
  final String? lead;

  /// 지금 '팀 끝내기'를 할 수 있는 사람.
  String get teamLead => lead ?? host;
  final String title;

  /// 참여한 사람(팀장 포함, 들어온 순서).
  final List<String> members;

  /// 이름표 색 번호(0~15).
  final Map<String, int> colors;

  /// 준비 완료한 사람. 2026-12-05 준비 완료를 없애 새 앱은 쓰지 않고, 예전 앱과 맞추려고 읽기만 합니다.
  final Set<String> ready;
  final CrewRunStatus status;
  final DateTime? createdAt, startedAt, endedAt;

  /// 각자 끝낸 기록.
  final Map<String, TogetherResult> results;

  /// 팀 기록(팀이 끝났을 때만). 크루방 안에서만 보여 줍니다.
  final Map<String, CrewTeamEntry> team;

  /// 열려 있는 종료 투표. 없으면 null.
  final CrewRunVote? vote;

  /// 모집 하나의 최대 인원(고정, 서버 functions/crew_run.js의 MAX_RUNNERS와 같음).
  /// 2026-12-03 10명 → 20명. 이름표 색(16가지)보다 많으면 17번째부터 색이 겹쳐요.
  static const maxRunners = 20;

  /// 제목 최대 글자 수.
  static const maxTitle = 20;

  /// 고를 수 있는 이름표 색 수.
  static const colorCount = 16;

  /// 큰 모집: 한 조의 최대 인원, 조 수(2~5개), 조 이름 최대 글자 수. 서버 functions/crew_run.js와 같습니다.
  static const groupMax = 20;
  static const minGroups = 2;
  static const maxGroups = 5;
  static const maxGroupName = 10;

  /// 서버에 알리는 앱 버전(서버 functions/crew_run.js의 BIG_RUN_CLIENT 이상이어야 큰 모집에 들어감).
  static const clientVersion = 2;

  /// 큰 모집을 처음 만들 때 채워 둘 조 이름(크루에 기억한 이름이 없을 때).
  static const defaultGroups = ['1조', '2조'];

  bool get isOpen => status == CrewRunStatus.open;

  /// 20명 넘는 모집(조가 있는 모집)인지.
  bool get isBig => groups.isNotEmpty;

  /// 최대 인원: 보통 20명, 큰 모집은 조 수 × 20명.
  int get capacity => isBig ? groups.length * groupMax : maxRunners;
  bool get isFull => members.length >= capacity;

  /// 팀장은 함께 달릴 사람이 있으면 언제든 시작합니다(2026-12-05 준비 완료 없앰).
  bool get canStart => isOpen && members.length >= 2;

  /// [uid]가 들어간 조 번호. 보통 모집이거나 아직 안 골랐으면 null.
  int? groupIndexOf(String uid) {
    final g = groupOf[uid];
    return g != null && g >= 0 && g < groups.length ? g : null;
  }

  /// [g]번 조에 들어간 사람(들어온 순서).
  List<String> membersOf(int g) => [
    for (final m in members)
      if (groupOf[m] == g) m,
  ];

  /// 나와 같은 조 사람(나 포함). 보통 모집이면 모두, 조가 없으면 나만.
  List<String> sameGroup(String uid) {
    if (!isBig) return members;
    final g = groupIndexOf(uid);
    return g == null ? [uid] : membersOf(g);
  }

  int colorOf(String uid) => colors[uid] ?? 0;

  bool get isStarted => status == CrewRunStatus.started;
  bool get isEnded => status == CrewRunStatus.ended;

  /// 아직 끝내지 않고 달리는 사람.
  List<String> get stillRunning => [
    for (final m in members)
      if (!results.containsKey(m)) m,
  ];

  /// 팀 기록의 합친 거리.
  double get teamKm => team.values.fold(0, (s, e) => s + e.distanceKm);
}

/// 러닝 화면·결과 화면이 이어진 크루 모집.
@immutable
class CrewRunLink {
  const CrewRunLink({
    required this.crewId,
    required this.runId,
    required this.crewName,
  });
  final String crewId, runId, crewName;
}
