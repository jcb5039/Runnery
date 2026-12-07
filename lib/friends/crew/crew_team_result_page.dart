import 'dart:async';

import 'package:flutter/material.dart';
import 'package:maplibre_gl/maplibre_gl.dart' show LatLng;

import '../../design_system/app_colors.dart';
import '../../design_system/inline_notice.dart';
import '../../design_system/app_spacing.dart';
import '../../home/running/running_home_page.dart'
    show
        MapCircleButton,
        MapFriend,
        MapScaleBar,
        MapZoom,
        RouteWidth,
        JumpMap,
        JumpMapController;
import '../../home/running/running_start_page.dart' show runningNumberStyle;
import '../../record/list/detail/record_detail_page.dart' show RecordRouteMap;
import '../../record/models/running_record.dart' show clockText, paceText;
import '../data/crew_store.dart';
import '../data/friend_backend.dart' show FriendException;
import '../widgets/friend_widgets.dart';
import 'crew_run_pages.dart' show CrewPillTabs, crewRunColor;

/// 팀원별 기록을 늘어놓는 기준(시안 17-6).
enum TeamSort {
  /// 페이스순·거리순·시간순 순위를 더해 합이 작은 사람부터(가중치 없음, 2026-12-04 사용자 결정).
  /// 처음 고른 기준입니다.
  overall('종합'),

  /// 빠른 페이스부터.
  pace('페이스순'),

  /// 많이 달린 사람부터.
  distance('거리순'),

  /// 오래 달린 사람부터.
  time('시간순');

  const TeamSort(this.label);
  final String label;
}

/// 팀원 한 사람의 줄.
@immutable
class TeamRow {
  const TeamRow({required this.uid, required this.rank, required this.entry});
  final String uid;

  /// 같은 값이면 같은 순위입니다(시안 17-6-1: 시간순이 같으면 같은 순위).
  final int rank;
  final CrewTeamEntry entry;
}

/// 1 km 를 달리는 데 걸린 초. 거리가 거의 없으면 null.
int? teamPace(CrewTeamEntry e) =>
    e.distanceKm < 0.01 ? null : (e.movingSeconds / e.distanceKm).round();

/// 팀 기록을 [sort] 기준으로 줄 세웁니다. 페이스가 없는(거의 안 달린) 사람은 페이스순 맨 뒤입니다.
/// [TeamSort.overall]은 세 순위의 합이 작은 사람부터이고, 합이 같으면 같은 순위입니다.
/// 거의 안 달려 페이스가 없는 사람은 종합에서도 맨 뒤입니다.
List<TeamRow> rankTeam(Map<String, CrewTeamEntry> team, TeamSort sort) {
  if (sort == TeamSort.overall) {
    final sum = <String, int>{for (final m in team.keys) m: 0};
    for (final s in [TeamSort.pace, TeamSort.distance, TeamSort.time]) {
      for (final r in rankTeam(team, s)) {
        sum[r.uid] = sum[r.uid]! + r.rank;
      }
    }
    // 페이스가 없는 사람은 합에 큰 값을 더해 맨 뒤로 보냅니다.
    int key(String m) => sum[m]! + (teamPace(team[m]!) == null ? 1 << 20 : 0);
    final uids = team.keys.toList()..sort((a, b) => key(a).compareTo(key(b)));
    final rows = <TeamRow>[];
    for (final (i, m) in uids.indexed) {
      final same = i > 0 && key(uids[i - 1]) == key(m);
      rows.add(
        TeamRow(uid: m, rank: same ? rows.last.rank : i + 1, entry: team[m]!),
      );
    }
    return rows;
  }
  // 작을수록 앞입니다.
  num key(CrewTeamEntry e) => switch (sort) {
    TeamSort.overall => 0,
    TeamSort.pace => teamPace(e) ?? 1 << 30,
    TeamSort.distance => -e.distanceKm,
    TeamSort.time => -e.movingSeconds,
  };
  final entries = team.entries.toList()
    ..sort((a, b) => key(a.value).compareTo(key(b.value)));
  final rows = <TeamRow>[];
  for (final (i, e) in entries.indexed) {
    final same = i > 0 && key(entries[i - 1].value) == key(e.value);
    rows.add(
      TeamRow(uid: e.key, rank: same ? rows.last.rank : i + 1, entry: e.value),
    );
  }
  return rows;
}

/// 팀 기록이 끝나기 전에 아직 달리던 사람이 있었는지(팀장이 끝냈거나 종료 투표로 끝남, 시안 17-6-1).
bool teamEndedEarly(CrewRun run) => run.team.values.any((e) => !e.finished);

/// '28:40', 한 시간이 넘으면 '1:05:12'.
String teamClock(int seconds) {
  final h = seconds ~/ 3600, m = seconds ~/ 60 % 60, s = seconds % 60;
  String two(int v) => v.toString().padLeft(2, '0');
  return h > 0 ? '$h:${two(m)}:${two(s)}' : '$m:${two(s)}';
}

/// '35분', '1시간 5분'.
String teamMinutes(Duration d) {
  final m = d.inMinutes;
  if (m < 60) return '$m분';
  return m % 60 == 0 ? '${m ~/ 60}시간' : '${m ~/ 60}시간 ${m % 60}분';
}

const _weekdays = ['월', '화', '수', '목', '금', '토', '일'];

String _day(DateTime d) =>
    '${d.month}월 ${d.day}일 (${_weekdays[d.weekday - 1]})';

/// 17-6·17-6-1 함께 달린 기록: 크루 함께 달리기가 끝난 뒤 팀원별 경로와 기록.
/// 채팅방 모집 카드의 '기록 보기'와 서랍의 '함께 달린 기록'에서 엽니다. 크루 멤버만 봅니다.
class CrewTeamResultPage extends StatefulWidget {
  const CrewTeamResultPage({
    super.key,
    required this.crewId,
    required this.runId,
    this.crewName,
    this.store,
  });

  final String crewId, runId;

  /// 테스트에서 바꿔 끼우는 저장소. 없으면 [CrewStore.instance].
  final CrewStore? store;

  /// 위쪽 '여의도 퇴근런 · 함께 달리기'에 쓰는 크루 이름. 없으면 '크루'.
  final String? crewName;

  @override
  State<CrewTeamResultPage> createState() => _CrewTeamResultPageState();
}

class _CrewTeamResultPageState extends State<CrewTeamResultPage> {
  CrewStore get _store => widget.store ?? CrewStore.instance;
  String get _me => _store.me?.uid ?? '';

  StreamSubscription<CrewRun?>? _sub;
  CrewRun? _run;
  bool _loaded = false;
  Map<String, CrewRunRoute> _routes = const {};

  /// 길을 다 불러왔는지(실패해도 true). 불러왔는데 길이 없으면 지도에 안내를 씁니다.
  bool _routesLoaded = false;

  /// 지도에서 진하게 볼 사람. null이면 전체.
  String? _focus;

  /// 큰 모집에서 고른 조 번호. null이면 전체(2026-12-05).
  int? _group;
  TeamSort _sort = TeamSort.overall;
  bool _sharing = false, _shared = false;
  final _notices = Notices();
  final _map = JumpMapController();

  /// 경로가 없는 사람을 눌렀을 때 지도 위에 잠깐 보여 주는 안내.
  bool _noRoute = false;
  Timer? _noRouteTimer;

  @override
  void initState() {
    super.initState();
    _store.addListener(_changed);
    _sub = _store.watchRun(widget.crewId, widget.runId).listen((run) {
      if (!mounted) return;
      setState(() {
        _run = run;
        _loaded = true;
      });
      if (run != null) unawaited(_store.loadPeople(run.members));
    }, onError: (Object _) => mounted ? setState(() => _loaded = true) : null);
    unawaited(_loadRoutes());
  }

  Future<void> _loadRoutes() async {
    try {
      final routes = await _store.runRoutes(widget.crewId, widget.runId);
      if (mounted) setState(() => _routes = routes);
    } on FriendException {
      // 길을 못 불러와도 기록은 보여 줍니다(지도만 비어 있음).
    } finally {
      if (mounted) setState(() => _routesLoaded = true);
    }
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _store.removeListener(_changed);
    unawaited(_sub?.cancel());
    _notices.dispose();
    _map.dispose();
    _noRouteTimer?.cancel();
    super.dispose();
  }

  /// 이름(또는 '전체')을 누르면 그 사람 경로만 진하게 하고, 지도를 그 경로에 맞춰 옮깁니다.
  /// 경로가 남지 않은 사람이면 지도는 그대로 두고 안내를 잠깐 보여 줍니다.
  void _select(String? uid, List<String> members) {
    final points = teamRoutePoints(_routes, uid == null ? members : [uid]);
    _noRouteTimer?.cancel();
    setState(() {
      _focus = uid;
      _noRoute = uid != null && points.isEmpty;
    });
    if (_noRoute) {
      _noRouteTimer = Timer(const Duration(seconds: 2), () {
        if (mounted) setState(() => _noRoute = false);
      });
      return;
    }
    unawaited(_map.fitTo(points));
  }

  /// 큰 모집의 조 고르기. 진하게 보던 사람은 풀고, 지도는 그 조(또는 전체)에 맞춥니다.
  void _pickGroup(int? group) {
    if (group == _group) return;
    _noRouteTimer?.cancel();
    setState(() {
      _group = group;
      _focus = null;
      _noRoute = false;
    });
  }

  Future<void> _openBigMap(CrewRun run, List<String> members) async {
    final focus = await Navigator.of(context).push<String?>(
      PageRouteBuilder<String?>(
        transitionDuration: const Duration(milliseconds: 200),
        reverseTransitionDuration: const Duration(milliseconds: 150),
        pageBuilder: (_, _, _) => CrewRouteMapPage(
          run: run,
          members: members,
          routes: _routes,
          store: _store,
          focus: _focus,
        ),
        transitionsBuilder: (_, animation, _, child) =>
            FadeTransition(opacity: animation, child: child),
      ),
    );
    // 큰 지도에서 고른 사람을 작은 지도에도 이어서 보여 줍니다.
    if (mounted && focus != _focus) _select(focus, members);
  }

  Future<void> _share(CrewRun run) async {
    setState(() => _sharing = true);
    _notices.clear('share');
    final minutes = switch ((run.startedAt, run.endedAt)) {
      (final a?, final b?) => ' ${teamMinutes(b.difference(a))} 동안',
      _ => '',
    };
    try {
      // 채팅방에는 시안 E 카드로 올라갑니다(2026-12-05). 글은 예전 앱과 크루 목록 미리보기용이에요.
      await _store.shareRun(
        widget.crewId,
        run.id,
        // 팀 거리 합계·평균 같은 팀 통계는 넣지 않습니다(함께한 시간만).
        "'${run.title}' 함께 달린 기록: ${run.team.length}명이$minutes 함께 달렸어요",
      );
      if (mounted) setState(() => _shared = true);
    } on FriendException catch (e) {
      _notices.show('share', e.message);
    } finally {
      if (mounted) setState(() => _sharing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final run = _run;
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: friendAppBar(context, '함께 달린 기록'),
      body: run != null && run.isEnded
          ? _body(run)
          : Center(
              child: _loaded
                  ? Text(
                      run == null ? '기록을 찾을 수 없어요' : '팀 기록이 아직 끝나지 않았어요',
                      style: TextStyle(
                        fontSize: 14,
                        color: AppColors.textSecondary,
                      ),
                    )
                  : const SizedBox.square(
                      dimension: 22,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
            ),
    );
  }

  Widget _body(CrewRun run) {
    final early = teamEndedEarly(run);
    final started = run.startedAt, ended = run.endedAt;
    final endClock = ended == null ? '' : clockText(ended);
    final everyone = [
      for (final m in run.members)
        if (run.team.containsKey(m)) m,
    ];
    // 큰 모집에서 조를 고르면 지도·경로 칩·순위를 그 조만 보여 줍니다.
    final group = run.isBig && _group != null && _group! < run.groups.length
        ? _group
        : null;
    final members = group == null
        ? everyone
        : [
            for (final m in everyone)
              if (run.groupOf[m] == group) m,
          ];
    // 큰 모집 '전체'는 사람이 많아 경로 칩 대신 조를 고르게 합니다.
    final legend = !run.isBig || group != null;
    final team = {for (final m in members) m: run.team[m]!};
    return ListView(
      padding: EdgeInsets.fromLTRB(
        24,
        20,
        24,
        40 + MediaQuery.paddingOf(context).bottom,
      ),
      children: [
        Text(
          '${widget.crewName ?? '크루'} · 함께 달리기',
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w600,
            height: 1,
            letterSpacing: -0.07,
            color: AppColors.textSecondary,
          ),
        ),
        const SizedBox(height: 10),
        Text(
          run.title,
          style: const TextStyle(
            fontSize: 24,
            fontWeight: FontWeight.w700,
            height: 1.3,
            letterSpacing: -0.48,
          ),
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            if (started != null) ...[
              Text(
                _day(started),
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w500,
                  height: 1,
                  color: AppColors.textSecondary,
                ),
              ),
              const SizedBox(width: 10),
              Container(width: 1, height: 12, color: AppColors.borderDefault),
              const SizedBox(width: 10),
            ],
            _faces(run, everyone),
            const SizedBox(width: 10),
            Text(
              '${everyone.length}명 참여',
              style: const TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                height: 1,
              ),
            ),
          ],
        ),
        const SizedBox(height: 22),
        _summary(run, early: early, endClock: endClock),
        if (early) ...[const SizedBox(height: 12), _earlyNotice(endClock)],
        if (run.isBig) ...[
          const SizedBox(height: 20),
          CrewPillTabs(
            labels: ['전체', ...run.groups],
            selected: group == null ? 0 : group + 1,
            onSelect: (i) => _pickGroup(i == 0 ? null : i - 1),
          ),
          const SizedBox(height: 12),
        ] else
          const SizedBox(height: 20),
        // 조를 바꾸면 지도를 새로 맞춥니다.
        KeyedSubtree(key: ValueKey(group), child: _mapBox(run, members)),
        if (legend) ...[
          const SizedBox(height: 12),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              _legend(null, '전체', members: members),
              for (final m in members)
                _legend(m, _store.nameOf(m), run: run, members: members),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            early
                ? '닉네임을 누르면 그 팀원의 경로와 끝난 자리가 보여요 · 빈 점은 팀 종료 시점 위치예요'
                : '닉네임을 누르면 그 팀원의 경로와 끝난 자리가 보여요',
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w500,
              height: 1.45,
              color: AppColors.textTertiary,
            ),
          ),
        ],
        const SizedBox(height: 30),
        Row(
          children: [
            Text(
              group == null ? '팀원별 기록' : '${run.groups[group]} 기록',
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w700,
                height: 1,
                letterSpacing: -0.22,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Container(height: 1, color: AppColors.borderDefault),
            ),
            const SizedBox(width: 12),
            Text(
              '팀 종료 시점 기준',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w500,
                height: 1,
                color: AppColors.textTertiary,
              ),
            ),
          ],
        ),
        const SizedBox(height: 14),
        _sortTabs(),
        const SizedBox(height: 8),
        for (final (i, row) in rankTeam(team, _sort).indexed)
          _row(
            run,
            row,
            first: i == 0,
            early: early,
            groupName: run.isBig && group == null
                ? run.groups.elementAtOrNull(run.groupOf[row.uid] ?? -1)
                : null,
          ),
        const SizedBox(height: 12),
        Text(
          '${_sort == TeamSort.overall ? '종합은 페이스·거리·시간 순위를 더해 합이 작은 순서예요. ' : ''}'
          '${early ? '지도와 팀원별 기록 모두 팀이 끝난 $endClock을 기준으로 보여 줘요. 같은 값이면 같은 순위예요.' : '마지막 팀원이 끝난 $endClock을 기준으로 팀 기록이 확정됐어요. 팀 종료 뒤에 더 달린 기록은 개인 기록에만 남아요.'}',
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w500,
            height: 1.45,
            color: AppColors.textTertiary,
          ),
        ),
        const SizedBox(height: 24),
        NoticeSlot(notices: _notices, id: 'share'),
        Row(
          children: [
            Expanded(
              child: FriendSheetButton(
                label: _shared ? '공유했어요' : '크루 채팅방에 공유',
                // '완료'와 같은 테두리 버튼(2026-12-05).
                height: 56,
                onPressed: _sharing || _shared ? null : () => _share(run),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: FriendSheetButton(
                label: '완료',
                height: 56,
                onPressed: () => Navigator.pop(context),
              ),
            ),
          ],
        ),
      ],
    );
  }

  /// 참여한 사람 얼굴(고른 색 테두리, 28, 조금씩 겹침).
  Widget _faces(CrewRun run, List<String> members) {
    final shown = members.take(5).toList();
    return SizedBox(
      width: shown.isEmpty ? 0 : 28 + (shown.length - 1) * 20,
      height: 28,
      child: Stack(
        children: [
          for (final (i, m) in shown.indexed)
            Positioned(
              left: i * 20,
              child: Container(
                width: 28,
                height: 28,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: AppColors.background,
                  border: Border.all(
                    color: crewRunColor(run.colorOf(m)),
                    width: 2,
                  ),
                  image: avatarPhoto(_store.person(m)?.photo),
                ),
                child: _store.person(m)?.photo != null
                    ? null
                    : Text(
                        _store.person(m)?.initial ?? '·',
                        style: const TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          height: 1,
                        ),
                      ),
              ),
            ),
        ],
      ),
    );
  }

  /// '총 35분 동안 함께 달렸어요' 카드.
  Widget _summary(
    CrewRun run, {
    required bool early,
    required String endClock,
  }) {
    final started = run.startedAt, ended = run.endedAt;
    final minutes = started == null || ended == null
        ? null
        : teamMinutes(ended.difference(started));
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
      decoration: BoxDecoration(
        color: AppColors.card,
        borderRadius: BorderRadius.circular(18),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text.rich(
            TextSpan(
              children: [
                const TextSpan(text: '총 '),
                TextSpan(
                  text: minutes ?? '–',
                  style: TextStyle(color: AppColors.primary),
                ),
                const TextSpan(text: ' 동안 함께 달렸어요'),
              ],
            ),
            style: const TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.w700,
              height: 1.3,
              letterSpacing: -0.4,
            ),
          ),
          const SizedBox(height: 9),
          Text(
            [
              if (started != null) '${clockText(started)} 함께 출발',
              if (ended != null) '$endClock 팀 종료',
            ].join(' · '),
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w500,
              height: 1.4,
              color: AppColors.textSecondary,
            ),
          ),
        ],
      ),
    );
  }

  /// 17-6-1: 아직 달리던 사람이 있을 때 팀이 끝났다는 안내.
  Widget _earlyNotice(String endClock) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
    decoration: BoxDecoration(
      border: Border.all(color: AppColors.borderDefault),
      borderRadius: BorderRadius.circular(16),
    ),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const FriendIcon(FriendIconKind.clock, size: 20),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                '팀 종료 시점까지의 기록이에요',
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                  height: 1.3,
                  letterSpacing: -0.22,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                '$endClock에 팀이 끝났어요. 그 뒤에 더 달린 기록은 각자의 개인 기록에만 남아요.',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w500,
                  height: 1.45,
                  color: AppColors.textSecondary,
                ),
              ),
            ],
          ),
        ),
      ],
    ),
  );

  /// 팀원 경로 지도(342×246, 모서리 20). 고른 사람 말고는 흐리게 그립니다.
  /// 손가락으로 움직이고 확대·축소할 수 있고, 오른쪽 위 버튼으로 크게 봅니다.
  Widget _mapBox(CrewRun run, List<String> members) {
    final (friends, points) = teamRouteLayer(
      run: run,
      members: members,
      routes: _routes,
      focus: _focus,
      nameOf: _store.nameOf,
    );
    return ClipRRect(
      borderRadius: BorderRadius.circular(20),
      child: SizedBox(
        height: 246,
        child: Stack(
          children: [
            Positioned.fill(
              child: !RecordRouteMap.basemapEnabled || points.isEmpty
                  ? ColoredBox(
                      color: AppColors.mapLand,
                      child: points.isEmpty && _routesLoaded
                          ? Center(
                              child: Text(
                                '경로가 남아 있지 않아요',
                                style: TextStyle(
                                  fontSize: 13,
                                  color: AppColors.textTertiary,
                                ),
                              ),
                            )
                          : null,
                    )
                  : JumpMap(
                      controller: _map,
                      initialCenter: points.first,
                      initialZoom: MapZoom.basic,
                      routeWidth: RouteWidth.team,
                      friends: friends,
                      fitPoints: points,
                      fitPadding: const EdgeInsets.all(28),
                      // 목록 안에 있어도 지도 위에서는 손가락으로 지도를 움직입니다.
                      claimGestures: true,
                    ),
            ),
            if (points.isNotEmpty)
              Positioned(
                top: 10,
                right: 10,
                child: MapCircleButton(
                  icon: Icons.open_in_full,
                  tooltip: '지도 크게 보기',
                  onPressed: () => _openBigMap(run, members),
                ),
              ),
            if (_noRoute)
              Positioned(
                left: 0,
                right: 0,
                bottom: 14,
                child: Center(child: noRouteBadge()),
              ),
          ],
        ),
      ),
    );
  }

  /// 경로 강조 칩: '전체' 또는 팀원(색 점, 나는 '나').
  Widget _legend(
    String? uid,
    String label, {
    CrewRun? run,
    List<String> members = const [],
  }) => TeamRouteChip(
    label: label,
    color: uid != null && run != null ? crewRunColor(run.colorOf(uid)) : null,
    selected: _focus == uid,
    mine: uid != null && uid == _me,
    onTap: () => _select(uid, members),
  );

  Widget _dot(Color color) => Container(
    width: 10,
    height: 10,
    decoration: BoxDecoration(color: color, shape: BoxShape.circle),
  );

  /// 페이스순 · 거리순 · 시간순(높이 40, 테두리 알약 안에 흰 알약).
  Widget _sortTabs() => Container(
    height: 40,
    padding: const EdgeInsets.all(3),
    decoration: BoxDecoration(
      border: Border.all(color: AppColors.borderDefault),
      borderRadius: BorderRadius.circular(999),
    ),
    child: Row(
      children: [
        for (final (i, s) in TeamSort.values.indexed) ...[
          if (i > 0) const SizedBox(width: 2),
          Expanded(
            child: Semantics(
              button: true,
              selected: s == _sort,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => setState(() => _sort = s),
                child: Container(
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: s == _sort
                        ? AppColors.textPrimary
                        : Colors.transparent,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    s.label,
                    style: TextStyle(
                      fontSize: 14,
                      height: 1,
                      letterSpacing: -0.14,
                      fontWeight: s == _sort
                          ? FontWeight.w700
                          : FontWeight.w500,
                      color: s == _sort
                          ? AppColors.background
                          : AppColors.textSecondary,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ],
    ),
  );

  /// 팀원 한 줄: 순위·색 점·이름(나)·페이스, 아래에 거리 · 시간(고른 기준은 흰 글씨).
  Widget _row(
    CrewRun run,
    TeamRow row, {
    required bool first,
    required bool early,
    String? groupName,
  }) {
    final e = row.entry;
    final pace = teamPace(e);
    TextStyle detail(bool strong) => TextStyle(
      fontSize: 13,
      fontWeight: strong ? FontWeight.w700 : FontWeight.w500,
      height: 1,
      color: strong ? AppColors.textPrimary : AppColors.textSecondary,
    );
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 14),
      decoration: BoxDecoration(
        border: Border(
          top: BorderSide(
            color: first ? Colors.transparent : AppColors.divider,
          ),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              SizedBox(
                width: 18,
                // 순위는 길쭉한 러닝 숫자 글꼴 대신 이름과 같은 글꼴로(2026-12-07 사용자 결정).
                child: Text(
                  '${row.rank}',
                  textAlign: TextAlign.center,
                  maxLines: 1,
                  softWrap: false,
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    height: 1,
                    letterSpacing: -0.2,
                  ),
                ),
              ),
              const SizedBox(width: 10),
              _dot(crewRunColor(run.colorOf(row.uid))),
              const SizedBox(width: 10),
              Expanded(
                child: Row(
                  children: [
                    Flexible(
                      child: Text(
                        _store.nameOf(row.uid),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                          height: 1,
                          letterSpacing: -0.22,
                        ),
                      ),
                    ),
                    if (row.uid == _me) ...[
                      const SizedBox(width: 8),
                      Container(
                        height: 20,
                        padding: const EdgeInsets.symmetric(horizontal: 7),
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          border: Border.all(color: AppColors.borderDefault),
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: const Text(
                          '나',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            height: 1,
                          ),
                        ),
                      ),
                    ],
                    // 큰 모집 '전체' 순위에서는 어느 조인지 붙입니다.
                    if (groupName != null) ...[
                      const SizedBox(width: 6),
                      Container(
                        height: 20,
                        padding: const EdgeInsets.symmetric(horizontal: 7),
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: AppColors.card,
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          groupName,
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            height: 1,
                            color: AppColors.textSecondary,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 10),
              Row(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.baseline,
                textBaseline: TextBaseline.alphabetic,
                children: [
                  Text(
                    pace == null ? '–' : paceText(pace),
                    style: runningNumberStyle(
                      22,
                      weight: FontWeight.w600,
                    ).copyWith(height: 0.8, letterSpacing: -0.22),
                  ),
                  const SizedBox(width: 3),
                  Text(
                    '/km',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      height: 1,
                      color: AppColors.textSecondary,
                    ),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 9),
          Padding(
            padding: const EdgeInsets.only(left: 48),
            child: Wrap(
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 8,
              runSpacing: 6,
              children: [
                Text(
                  '${e.distanceKm.toStringAsFixed(2)} km',
                  style: detail(_sort == TeamSort.distance),
                ),
                Text(
                  '·',
                  style: TextStyle(
                    fontSize: 13,
                    height: 1,
                    color: AppColors.borderDefault,
                  ),
                ),
                Text(
                  teamClock(e.movingSeconds),
                  style: detail(_sort == TeamSort.time),
                ),
                if (early && !e.finished)
                  Container(
                    height: 22,
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    decoration: BoxDecoration(
                      border: Border.all(color: AppColors.borderDefault),
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        FriendIcon(
                          FriendIconKind.clock,
                          size: 12,
                          strokeWidth: 2,
                          color: AppColors.textSecondary,
                        ),
                        const SizedBox(width: 4),
                        Text(
                          '종료 시점 기록',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            height: 1,
                            color: AppColors.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// 팀원들의 남은 경로 좌표를 모두 모읍니다(지도를 맞출 때 씁니다).
List<LatLng> teamRoutePoints(
  Map<String, CrewRunRoute> routes,
  Iterable<String> who,
) => [
  for (final m in who)
    for (final (a, b) in routes[m]?.points ?? const <(double, double)>[])
      LatLng(a, b),
];

/// 지도에 그릴 팀원 경로와, 모두 보이게 맞출 좌표. [focus]가 있으면 그 사람 말고는 흐리게 그립니다.
(List<MapFriend>, List<LatLng>) teamRouteLayer({
  required CrewRun run,
  required List<String> members,
  required Map<String, CrewRunRoute> routes,
  required String? focus,
  required String Function(String uid) nameOf,
}) {
  final friends = <MapFriend>[];
  final points = <LatLng>[];
  for (final m in members) {
    final route = teamRoutePoints(routes, [m]);
    if (route.isEmpty) continue;
    points.addAll(route);
    friends.add(
      MapFriend(
        route.last,
        nameOf(m),
        route: route,
        color: crewRunColor(routes[m]?.color ?? run.colorOf(m)),
        dim: focus != null && focus != m,
        hollow: !(run.team[m]?.finished ?? true),
        // 끝난 자리가 모이면 이름표가 겹치므로, 한 사람을 골랐을 때 그 사람 것만 붙입니다.
        showName: focus == m,
        // '전체'에서는 점 수십 개가 겹쳐 길을 가려서 길만 그리고, 한 사람을 고르면 그 사람의 끝난 자리만
        // 점으로 보여 줍니다(2026-12-07 사용자 결정).
        showDot: focus == m,
      ),
    );
  }
  // 고른 사람을 맨 위에 그립니다.
  friends.sort((a, b) => (a.dim ? 0 : 1).compareTo(b.dim ? 0 : 1));
  return (friends, points);
}

/// 경로가 없는 사람을 눌렀을 때 지도 위에 잠깐 띄우는 안내.
Widget noRouteBadge() => Container(
  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
  decoration: BoxDecoration(
    color: AppColors.sheet,
    borderRadius: BorderRadius.circular(999),
    border: Border.all(color: AppColors.borderDefault),
  ),
  child: const Text(
    '짧게 달려서 경로가 남지 않았어요',
    style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
  ),
);

/// 경로 강조 칩: '전체' 또는 팀원(색 점, 나는 '나'). 작은 지도와 크게 보기 화면이 함께 씁니다.
class TeamRouteChip extends StatelessWidget {
  const TeamRouteChip({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
    this.color,
    this.mine = false,
  });

  final String label;
  final bool selected, mine;
  final Color? color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    selected: selected,
    child: GestureDetector(
      onTap: onTap,
      child: Container(
        height: 32,
        padding: EdgeInsets.only(
          left: color == null ? 12 : 9,
          right: color == null ? 12 : 11,
        ),
        decoration: BoxDecoration(
          color: selected ? AppColors.card : AppColors.background,
          borderRadius: BorderRadius.circular(999),
          border: Border.all(
            color: selected ? AppColors.textPrimary : AppColors.borderDefault,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (color case final c?) ...[
              Container(
                width: 10,
                height: 10,
                decoration: BoxDecoration(color: c, shape: BoxShape.circle),
              ),
              const SizedBox(width: 6),
            ],
            Text(
              label,
              style: const TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                height: 1,
                letterSpacing: -0.13,
              ),
            ),
            if (mine) ...[
              const SizedBox(width: 6),
              Text(
                '나',
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  color: AppColors.textTertiary,
                ),
              ),
            ],
          ],
        ),
      ),
    ),
  );
}

/// 팀원 경로 지도 크게 보기. 손가락으로 움직이고 확대·축소하며, 아래 이름을 누르면 그 사람 경로로 옮겨 갑니다.
/// 닫으면 마지막으로 고른 사람을 돌려줍니다(작은 지도에도 이어서 보여 줌).
class CrewRouteMapPage extends StatefulWidget {
  const CrewRouteMapPage({
    super.key,
    required this.run,
    required this.members,
    required this.routes,
    required this.store,
    this.focus,
  });

  final CrewRun run;
  final List<String> members;
  final Map<String, CrewRunRoute> routes;
  final CrewStore store;
  final String? focus;

  @override
  State<CrewRouteMapPage> createState() => _CrewRouteMapPageState();
}

class _CrewRouteMapPageState extends State<CrewRouteMapPage> {
  final _map = JumpMapController();
  late String? _focus = widget.focus;
  bool _noRoute = false;
  Timer? _noRouteTimer;

  @override
  void dispose() {
    _map.dispose();
    _noRouteTimer?.cancel();
    super.dispose();
  }

  List<LatLng> _pointsFor(String? uid) =>
      teamRoutePoints(widget.routes, uid == null ? widget.members : [uid]);

  void _select(String? uid) {
    final points = _pointsFor(uid);
    _noRouteTimer?.cancel();
    setState(() {
      _focus = uid;
      _noRoute = uid != null && points.isEmpty;
    });
    if (_noRoute) {
      _noRouteTimer = Timer(const Duration(seconds: 2), () {
        if (mounted) setState(() => _noRoute = false);
      });
      return;
    }
    unawaited(_map.fitTo(points));
  }

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final run = widget.run;
    final me = widget.store.me?.uid;
    final (friends, all) = teamRouteLayer(
      run: run,
      members: widget.members,
      routes: widget.routes,
      focus: _focus,
      nameOf: widget.store.nameOf,
    );
    // 처음에는 고른 사람(없으면 모두)의 경로에 맞춥니다.
    final first = _pointsFor(_focus);
    final fit = first.isEmpty ? all : first;
    return PopScope<String?>(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) Navigator.of(context).pop(_focus);
      },
      child: Scaffold(
        backgroundColor: AppColors.mapLand,
        body: Stack(
          children: [
            Positioned.fill(
              child: !RecordRouteMap.basemapEnabled || all.isEmpty
                  ? const SizedBox.shrink()
                  : JumpMap(
                      controller: _map,
                      initialCenter: fit.first,
                      initialZoom: MapZoom.basic,
                      routeWidth: RouteWidth.team,
                      friends: friends,
                      fitPoints: fit,
                      fitPadding: EdgeInsets.fromLTRB(
                        40,
                        media.padding.top + 80,
                        40,
                        media.padding.bottom + 120,
                      ),
                    ),
            ),
            Positioned(
              top: 0,
              left: 0,
              child: SafeArea(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(
                    AppSpacing.space4,
                    AppSpacing.topControlSafeAreaGapMax,
                    0,
                    0,
                  ),
                  child: MapCircleButton(
                    icon: Icons.close,
                    tooltip: '닫기',
                    onPressed: () => Navigator.of(context).pop(_focus),
                  ),
                ),
              ),
            ),
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: SafeArea(
                top: false,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(
                    AppSpacing.space4,
                    0,
                    AppSpacing.space4,
                    AppSpacing.space4,
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (_noRoute) ...[
                        Center(child: noRouteBadge()),
                        const SizedBox(height: 10),
                      ],
                      Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: MapScaleBar(camera: _map),
                      ),
                      SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: Row(
                          children: [
                            TeamRouteChip(
                              label: '전체',
                              selected: _focus == null,
                              onTap: () => _select(null),
                            ),
                            for (final m in widget.members) ...[
                              const SizedBox(width: 6),
                              TeamRouteChip(
                                label: widget.store.nameOf(m),
                                color: crewRunColor(run.colorOf(m)),
                                selected: _focus == m,
                                mine: m == me,
                                onTap: () => _select(m),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
