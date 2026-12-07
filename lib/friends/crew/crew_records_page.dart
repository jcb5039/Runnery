import 'package:flutter/material.dart';

import '../../design_system/app_colors.dart';
import '../../design_system/app_component_metrics.dart';
import '../../design_system/app_radius.dart';
import '../../home/running/running_start_page.dart' show runningNumberStyle;
import '../../record/models/running_record.dart' show clockText, paceText;
import '../data/crew_store.dart';
import '../data/friend_backend.dart' show FriendException;
import '../widgets/friend_widgets.dart';
import 'crew_tab.dart' show CrewTile;
import 'crew_team_result_page.dart';

/// 고른 기간(주·달·해)의 크루 함께 달리기 숫자(크루 / 나).
@immutable
class CrewStats {
  const CrewStats({
    required this.runs,
    required this.crewKm,
    required this.crewSeconds,
    required this.joined,
    required this.myKm,
    required this.mySeconds,
  });

  /// 크루가 달린 횟수.
  final int runs;

  /// 크루 누적 거리·총 달린 시간: 함께 달리기마다 연 사람(팀장)의 기록을 더합니다.
  final double crewKm;
  final int crewSeconds;

  /// 내가 달린 횟수(참여한 함께 달리기 수).
  final int joined;

  /// 내가 달린 거리·총 달린 시간(팀 기록 기준).
  final double myKm;
  final int mySeconds;

  /// 평균 페이스(1km당 초). 거리가 없으면 null.
  static int? pace(double km, int seconds) =>
      km < .01 || seconds == 0 ? null : (seconds / km).round();

  int? get crewPace => pace(crewKm, crewSeconds);
  int? get myPace => pace(myKm, mySeconds);

  factory CrewStats.of(List<CrewRun> runs, String me) => CrewStats(
    runs: runs.length,
    crewKm: runs.fold(0, (s, r) => s + (r.team[r.host]?.distanceKm ?? 0)),
    crewSeconds: runs.fold(
      0,
      (s, r) => s + (r.team[r.host]?.movingSeconds ?? 0),
    ),
    joined: runs.where((r) => r.team.containsKey(me)).length,
    myKm: runs.fold(0, (s, r) => s + (r.team[me]?.distanceKm ?? 0)),
    mySeconds: runs.fold(0, (s, r) => s + (r.team[me]?.movingSeconds ?? 0)),
  );
}

/// 기록 화면의 기간 칸: 주간 · 월간 · 연간.
enum CrewPeriod {
  week('주간', '주'),
  month('월간', '달'),
  year('연간', '해');

  const CrewPeriod(this.label, this.unit);
  final String label;

  /// '이전 주', '이 달에는' 같은 말에 씁니다.
  final String unit;

  /// [at]이 든 기간의 첫날(주는 월요일부터).
  DateTime startOf(DateTime at) => switch (this) {
    week => DateTime(at.year, at.month, at.day - (at.weekday - 1)),
    month => DateTime(at.year, at.month),
    year => DateTime(at.year),
  };

  /// [start]에서 [n]칸 옮긴 기간의 첫날.
  DateTime move(DateTime start, int n) => switch (this) {
    week => DateTime(start.year, start.month, start.day + 7 * n),
    month => DateTime(start.year, start.month + n),
    year => DateTime(start.year + n),
  };

  /// 기간 넘기기 가운데 글자: '12월 7일 ~ 12월 13일', '2026년 12월', '2026년'.
  String title(DateTime start) {
    switch (this) {
      case week:
        final last = DateTime(start.year, start.month, start.day + 6);
        return '${start.month}월 ${start.day}일 ~ ${last.month}월 ${last.day}일';
      case month:
        return '${start.year}년 ${start.month}월';
      case year:
        return '${start.year}년';
    }
  }
}

/// 목록 한 줄에 보일 거리: 내가 달린 날은 내 기록, 아니면 연 사람의 기록.
double crewRunShownKm(CrewRun r, String me) =>
    (r.team[me] ?? r.team[r.host])?.distanceKm ?? 0;

const _weekdays = ['월', '화', '수', '목', '금', '토', '일'];

/// 17-11-1 크루 기록: 주간·월간·연간으로 크루 숫자와 내 숫자, 날짜별 목록.
/// 채팅방 서랍의 '기록 보기'에서 엽니다. 줄을 누르면 17-6 팀 기록을 엽니다.
class CrewRecordsPage extends StatefulWidget {
  const CrewRecordsPage({super.key, required this.crew, this.store});

  final Crew crew;

  /// 테스트에서 바꿔 끼우는 저장소. 없으면 [CrewStore.instance].
  final CrewStore? store;

  @override
  State<CrewRecordsPage> createState() => _CrewRecordsPageState();
}

class _CrewRecordsPageState extends State<CrewRecordsPage> {
  CrewStore get _store => widget.store ?? CrewStore.instance;
  String get _me => _store.me?.uid ?? '';

  /// 처음에는 월간, 이번 달.
  CrewPeriod _period = CrewPeriod.month;
  late DateTime _start = _period.startOf(_store.now);

  /// 고른 기간의 기록. 불러오는 중이면 null.
  List<CrewRun>? _runs;
  String? _error;

  /// 늦게 온 응답이 다른 기간 화면을 덮지 않게 합니다.
  int _request = 0;

  @override
  void initState() {
    super.initState();
    _store.addListener(_changed);
    _load();
  }

  @override
  void dispose() {
    _store.removeListener(_changed);
    super.dispose();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  Future<void> _load() async {
    final request = ++_request;
    setState(() {
      _runs = null;
      _error = null;
    });
    try {
      final runs = await _store.runsBetween(
        widget.crew.id,
        _start,
        _period.move(_start, 1),
      );
      if (!mounted || request != _request) return;
      setState(() => _runs = runs);
      await _store.loadPeople({for (final r in runs) ...r.team.keys});
    } on FriendException catch (e) {
      if (mounted && request == _request) setState(() => _error = e.message);
    }
  }

  /// 지금 기간이면 다음으로 넘어가지 않습니다.
  bool get _isCurrent => _period.move(_start, 1).isAfter(_store.now);

  void _move(int n) {
    _start = _period.move(_start, n);
    _load();
  }

  void _pick(CrewPeriod period) {
    if (period == _period) return;
    _period = period;
    _start = period.startOf(_store.now);
    _load();
  }

  void _open(CrewRun run) => Navigator.push(
    context,
    MaterialPageRoute<void>(
      builder: (_) => CrewTeamResultPage(
        crewId: widget.crew.id,
        runId: run.id,
        crewName: widget.crew.name,
        store: widget.store,
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final runs = _runs;
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: friendAppBar(
        context,
        '${widget.crew.name} 크루 기록',
        // 크루 이름이 길면 한 줄에서 ...으로 줄입니다.
        titleWidget: Text(
          '${widget.crew.name} 크루 기록',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.w700,
            letterSpacing: -0.24,
            height: 1,
          ),
        ),
      ),
      body: ListView(
        padding: EdgeInsets.fromLTRB(
          24,
          12,
          24,
          40 + MediaQuery.paddingOf(context).bottom,
        ),
        children: [
          Row(
            children: [
              CrewTile(crew: widget.crew, store: _store),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      widget.crew.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
                        height: 1.2,
                        letterSpacing: -0.36,
                      ),
                    ),
                    const SizedBox(height: 7),
                    Text(
                      [
                        '멤버 ${widget.crew.members.length}명',
                        if (widget.crew.info.schedule case final s
                            when s.isNotEmpty)
                          s,
                      ].join(' · '),
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w500,
                        height: 1,
                        color: AppColors.textTertiary,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 24),
          _periodSegment(),
          const SizedBox(height: 8),
          _periodBar(),
          const SizedBox(height: 12),
          if (runs == null && _error == null)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 40),
              child: Center(
                child: SizedBox.square(
                  dimension: 22,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
              ),
            )
          else if (_error case final error?)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 24),
              child: Column(
                children: [
                  Text(
                    error,
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 13, color: AppColors.error),
                  ),
                  const SizedBox(height: 12),
                  FriendPillButton(label: '다시 불러오기', onPressed: _load),
                ],
              ),
            )
          else ...[
            ..._stats(CrewStats.of(runs!, _me)),
            const SizedBox(height: 30),
            FriendSectionHeader(title: '함께 달린 날', meta: '${runs.length}번'),
            const SizedBox(height: 4),
            if (runs.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 24),
                child: Text(
                  '이 ${_period.unit}에는 크루로 함께 달린 기록이 없어요',
                  style: TextStyle(fontSize: 13, color: AppColors.textTertiary),
                ),
              )
            else
              for (final (i, r) in runs.indexed) _row(r, first: i == 0),
          ],
        ],
      ),
    );
  }

  /// 주간 · 월간 · 연간. 러닝 홈의 모드 칸과 같은 모양(높이 44, 고른 칸은 검정)입니다.
  Widget _periodSegment() => Container(
    height: AppComponentMetrics.segmentHeights[1],
    padding: const EdgeInsets.all(3),
    decoration: BoxDecoration(
      borderRadius: AppRadius.pillBorder,
      border: Border.all(color: AppColors.borderDefault),
    ),
    child: Row(
      children: [
        for (final period in CrewPeriod.values)
          Expanded(
            child: Semantics(
              button: true,
              selected: period == _period,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => _pick(period),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 150),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: period == _period
                        ? AppColors.textPrimary
                        : Colors.transparent,
                    borderRadius: AppRadius.pillBorder,
                  ),
                  child: Text(
                    period.label,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: period == _period
                          ? FontWeight.w700
                          : FontWeight.w500,
                      color: period == _period
                          ? AppColors.onInverse
                          : AppColors.textSecondary,
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    ),
  );

  /// '<  2026년 12월  >'. 지금 기간보다 뒤로는 가지 않습니다.
  Widget _periodBar() => Row(
    children: [
      Transform.translate(
        offset: const Offset(-4, 0),
        child: FriendIconButton(
          icon: FriendIconKind.back,
          tooltip: '이전 ${_period.unit}',
          onPressed: () => _move(-1),
        ),
      ),
      Expanded(
        child: Text(
          _period.title(_start),
          textAlign: TextAlign.center,
          style: const TextStyle(
            fontSize: 17,
            fontWeight: FontWeight.w600,
            height: 1.35,
            letterSpacing: -0.26,
          ),
        ),
      ),
      Transform.translate(
        offset: const Offset(4, 0),
        child: Opacity(
          opacity: _isCurrent ? 0.3 : 1,
          child: FriendIconButton(
            icon: FriendIconKind.chevronRight,
            tooltip: '다음 ${_period.unit}',
            onPressed: _isCurrent ? null : () => _move(1),
          ),
        ),
      ),
    ],
  );

  /// 크루 숫자 2×2와 내 숫자 2×2.
  List<Widget> _stats(CrewStats s) {
    Widget card(String label, Widget value) => Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.card,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              height: 1,
              letterSpacing: -0.06,
              color: AppColors.textSecondary,
            ),
          ),
          const SizedBox(height: 12),
          // 숫자가 길어 칸을 넘치면 그만큼만 줄입니다.
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: value,
          ),
        ],
      ),
    );
    Widget number(String value, String unit) =>
        _number(value, unit, size: 28, unitSize: 13);
    Widget km(double v) => number(v.toStringAsFixed(2), 'km');
    Widget pace(int? p) => number(p == null ? '—' : paceText(p), '/km');
    // '14시간 20분', 1시간이 안 되면 '32분'.
    Widget time(int seconds) {
      final h = seconds ~/ 3600, m = seconds ~/ 60 % 60;
      if (h == 0) return number('$m', '분');
      return Row(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.baseline,
        textBaseline: TextBaseline.alphabetic,
        children: [
          number('$h', '시간'),
          const SizedBox(width: 6),
          number('$m', '분'),
        ],
      );
    }

    Widget grid(List<Widget> cells) => Column(
      children: [
        for (var i = 0; i < cells.length; i += 2) ...[
          if (i > 0) const SizedBox(height: 8),
          Row(
            children: [
              Expanded(child: cells[i]),
              const SizedBox(width: 8),
              Expanded(child: cells[i + 1]),
            ],
          ),
        ],
      ],
    );

    return [
      const FriendSectionHeader(title: '크루'),
      const SizedBox(height: 10),
      grid([
        card('크루 누적 거리', km(s.crewKm)),
        card('크루 평균 페이스', pace(s.crewPace)),
        card('크루 총 달린 시간', time(s.crewSeconds)),
        card('크루가 달린 횟수', number('${s.runs}', '번')),
      ]),
      const SizedBox(height: 24),
      const FriendSectionHeader(title: '나'),
      const SizedBox(height: 10),
      grid([
        card('내가 달린 횟수', number('${s.joined}', '번')),
        card('내가 달린 거리', km(s.myKm)),
        card('내 평균 페이스', pace(s.myPace)),
        card('내 총 달린 시간', time(s.mySeconds)),
      ]),
    ];
  }

  /// 숫자(Archivo 좁은 글꼴)와 단위.
  Widget _number(
    String value,
    String unit, {
    required double size,
    required double unitSize,
    Color? color,
  }) => Row(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.baseline,
    textBaseline: TextBaseline.alphabetic,
    children: [
      Text(
        value,
        style: runningNumberStyle(
          size,
          weight: FontWeight.w600,
        ).copyWith(height: 0.8, letterSpacing: -0.01 * size, color: color),
      ),
      const SizedBox(width: 3),
      Text(
        unit,
        style: TextStyle(
          fontSize: unitSize,
          fontWeight: FontWeight.w600,
          height: 1,
          color: AppColors.textSecondary,
        ),
      ),
    ],
  );

  /// 함께 달린 날 한 줄: 날짜, 시각 · 제목, 참여한 사람 얼굴과 인원 / 거리, 나도 달렸어요·참여 안 함.
  Widget _row(CrewRun r, {required bool first}) {
    final at = crewRunDay(r);
    final mine = r.team.containsKey(_me);
    final people = [
      for (final m in r.members)
        if (r.team.containsKey(m)) m,
    ];
    final faces = people.take(5).toList();
    return Semantics(
      button: true,
      label:
          '${at.month}월 ${at.day}일, ${people.length}명, '
          '${crewRunShownKm(r, _me).toStringAsFixed(2)} km${mine ? ', 나도 달림' : ''}',
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => _open(r),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 16),
          decoration: BoxDecoration(
            border: Border(
              top: BorderSide(
                color: first ? Colors.transparent : AppColors.divider,
              ),
            ),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${at.month}월 ${at.day}일 (${_weekdays[at.weekday - 1]})',
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        height: 1,
                        letterSpacing: -0.22,
                      ),
                    ),
                    const SizedBox(height: 8),
                    // 함께 달리기에는 장소가 없어 시안의 장소 자리에 제목을 씁니다.
                    Text(
                      '${clockText(at)} · ${r.title}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w500,
                        height: 1,
                        color: AppColors.textTertiary,
                      ),
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        SizedBox(
                          width: faces.isEmpty
                              ? 0
                              : 24 + (faces.length - 1) * 18,
                          height: 24,
                          child: Stack(
                            children: [
                              for (final (i, m) in faces.indexed)
                                Positioned(
                                  left: i * 18,
                                  child: FriendAvatar(
                                    initial: _store.person(m)?.initial ?? '·',
                                    photo: _store.person(m)?.photo,
                                    size: 24,
                                  ),
                                ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          '${people.length}명',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            height: 1,
                            color: AppColors.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  _number(
                    crewRunShownKm(r, _me).toStringAsFixed(2),
                    'km',
                    size: 22,
                    unitSize: 11,
                    color: mine ? null : AppColors.textSecondary,
                  ),
                  const SizedBox(height: 12),
                  if (mine)
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 6,
                          height: 6,
                          decoration: BoxDecoration(
                            color: AppColors.primary,
                            shape: BoxShape.circle,
                          ),
                        ),
                        const SizedBox(width: 5),
                        Text(
                          '나도 달렸어요',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            height: 1,
                            color: AppColors.primary,
                          ),
                        ),
                      ],
                    )
                  else
                    Text(
                      '참여 안 함',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w500,
                        height: 1,
                        color: AppColors.textTertiary,
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
