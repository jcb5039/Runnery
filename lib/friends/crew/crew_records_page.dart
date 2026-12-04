import 'package:flutter/material.dart';

import '../../design_system/app_colors.dart';
import '../../home/running/running_start_page.dart' show runningNumberStyle;
import '../../record/models/running_record.dart' show clockText;
import '../data/crew_store.dart';
import '../data/friend_backend.dart' show FriendException;
import '../widgets/friend_widgets.dart';
import 'crew_tab.dart' show CrewTile;
import 'crew_team_result_page.dart';

/// 한 달의 크루 함께 달리기 숫자(시안 17-11-1).
@immutable
class CrewMonthStats {
  const CrewMonthStats({
    required this.runs,
    required this.crewKm,
    required this.myKm,
    required this.joined,
  });

  /// 크루 함께 달리기 횟수.
  final int runs;

  /// 크루가 달린 거리: 함께 달리기마다 연 사람(팀장)의 기록을 더합니다.
  final double crewKm;

  /// 내가 함께 뛴 거리(팀 기록 기준).
  final double myKm;

  /// 내가 참여한 횟수.
  final int joined;

  factory CrewMonthStats.of(List<CrewRun> runs, String me) => CrewMonthStats(
    runs: runs.length,
    crewKm: runs.fold(0, (s, r) => s + (r.team[r.host]?.distanceKm ?? 0)),
    myKm: runs.fold(0, (s, r) => s + (r.team[me]?.distanceKm ?? 0)),
    joined: runs.where((r) => r.team.containsKey(me)).length,
  );
}

/// 목록 한 줄에 보일 거리: 내가 달린 날은 내 기록, 아니면 연 사람의 기록.
double crewRunShownKm(CrewRun r, String me) =>
    (r.team[me] ?? r.team[r.host])?.distanceKm ?? 0;

const _weekdays = ['월', '화', '수', '목', '금', '토', '일'];

/// 17-11-1 크루 · 함께 달린 기록: 달마다 크루 함께 달리기 횟수·거리·내 참여와 날짜별 목록.
/// 채팅방 서랍의 '함께 달린 기록 · 전체 보기'에서 엽니다. 줄을 누르면 17-6 팀 기록을 엽니다.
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

  late DateTime _month = DateTime(_store.now.year, _store.now.month);

  /// 고른 달의 기록. 불러오는 중이면 null.
  List<CrewRun>? _runs;
  String? _error;

  /// 늦게 온 응답이 다른 달 화면을 덮지 않게 합니다.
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
      final runs = await _store.runsInMonth(widget.crew.id, _month);
      if (!mounted || request != _request) return;
      setState(() => _runs = runs);
      await _store.loadPeople({for (final r in runs) ...r.team.keys});
    } on FriendException catch (e) {
      if (mounted && request == _request) setState(() => _error = e.message);
    }
  }

  bool get _isThisMonth =>
      _month.year == _store.now.year && _month.month == _store.now.month;

  void _move(int months) {
    _month = DateTime(_month.year, _month.month + months);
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
          _monthBar(),
          const SizedBox(height: 16),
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
            _stats(CrewMonthStats.of(runs!, _me)),
            const SizedBox(height: 30),
            FriendSectionHeader(title: '함께 달린 날', meta: '${runs.length}번'),
            const SizedBox(height: 4),
            if (runs.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 24),
                child: Text(
                  '이 달에는 크루로 함께 달린 기록이 없어요',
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

  /// '<  2026년 10월  >'. 이번 달보다 뒤로는 가지 않습니다.
  Widget _monthBar() => Row(
    children: [
      Transform.translate(
        offset: const Offset(-4, 0),
        child: FriendIconButton(
          icon: FriendIconKind.back,
          tooltip: '이전 달',
          onPressed: () => _move(-1),
        ),
      ),
      Expanded(
        child: Text(
          '${_month.year}년 ${_month.month}월',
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
          opacity: _isThisMonth ? 0.3 : 1,
          child: FriendIconButton(
            icon: FriendIconKind.chevronRight,
            tooltip: '다음 달',
            onPressed: _isThisMonth ? null : () => _move(1),
          ),
        ),
      ),
    ],
  );

  /// 숫자 카드 2×2.
  Widget _stats(CrewMonthStats s) {
    Widget card(String label, String value, String unit) => Container(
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
            child: _number(value, unit, size: 28, unitSize: 13),
          ),
        ],
      ),
    );
    return Column(
      children: [
        Row(
          children: [
            Expanded(child: card('크루 함께 달리기', '${s.runs}', '번')),
            const SizedBox(width: 8),
            Expanded(
              child: card('크루가 달린 거리', s.crewKm.toStringAsFixed(2), 'km'),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: card('내가 함께 뛴 거리', s.myKm.toStringAsFixed(2), 'km'),
            ),
            const SizedBox(width: 8),
            Expanded(child: card('내 참여', '${s.joined}/${s.runs}', '번')),
          ],
        ),
      ],
    );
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
