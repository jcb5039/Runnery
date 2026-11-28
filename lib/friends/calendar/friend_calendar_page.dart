import 'package:flutter/material.dart';

import '../../design_system/app_colors.dart';
import '../../home/running/running_start_page.dart' show runningNumberStyle;
import '../../record/list/detail/record_detail_page.dart'
    show MiniRunningRoute, RecordCoordinate, RecordRouteMap, clockText;
import '../../record/models/running_record.dart' show RunningRecord, paceText;
import '../data/friend_store.dart';
import '../widgets/friend_widgets.dart';

/// 17-13~15 친구 달력(시안): 친구가 한 달 동안 공유한 러닝을 기록 탭 달력처럼 보여 줍니다.
/// 공유하지 않은 기록은 서버에 없어 보이지 않습니다.
class FriendCalendarPage extends StatefulWidget {
  const FriendCalendarPage({
    super.key,
    required this.friend,
    this.store,
    this.month,
  });

  final PublicProfile friend;

  /// 테스트에서만 넣습니다. 없으면 앱 전체 저장소를 씁니다.
  final FriendStore? store;

  /// 처음 보여 줄 달. 없으면 이번 달.
  final DateTime? month;

  @override
  State<FriendCalendarPage> createState() => _FriendCalendarPageState();
}

class _FriendCalendarPageState extends State<FriendCalendarPage> {
  FriendStore get _store => widget.store ?? FriendStore.instance;

  late DateTime _month;
  DateTime? _selected;
  List<FeedPost> _posts = const [];
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    final start = widget.month ?? _store.now;
    _month = DateTime(start.year, start.month);
    _load();
  }

  Future<void> _load() async {
    final month = _month;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final posts = await _store.monthPosts(widget.friend.uid, month);
      if (!mounted || month != _month) return;
      setState(() {
        _posts = posts;
        _loading = false;
        // 처음에는 그 달에 가장 최근에 달린 날을 고릅니다.
        _selected = posts.isEmpty ? null : _day(posts.first.startedAt);
      });
    } on FriendException catch (e) {
      if (!mounted || month != _month) return;
      setState(() {
        _posts = const [];
        _loading = false;
        _error = e.message;
      });
    }
  }

  void _move(int months) {
    setState(() {
      _month = DateTime(_month.year, _month.month + months);
      _selected = null;
    });
    _load();
  }

  static DateTime _day(DateTime t) => DateTime(t.year, t.month, t.day);

  List<FeedPost> _on(DateTime day) => [
    for (final p in _posts)
      if (DateUtils.isSameDay(p.startedAt, day)) p,
  ];

  bool get _isThisMonth {
    final now = _store.now;
    return _month.year == now.year && _month.month == now.month;
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: AppColors.background,
    body: SafeArea(
      bottom: false,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _header(),
          Expanded(
            child: RefreshIndicator(
              onRefresh: _load,
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.fromLTRB(24, 22, 24, 40),
                children: [
                  _monthBar(),
                  _weekdays(),
                  const SizedBox(height: 10),
                  _grid(),
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      const SizedBox(
                        width: 18,
                        height: 12,
                        child: CustomPaint(painter: _LegendRoutePainter()),
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          '달린 날엔 그날의 경로가 그려져요',
                          style: _text(12, color: AppColors.textTertiary),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 22),
                  ..._details(),
                ],
              ),
            ),
          ),
        ],
      ),
    ),
  );

  /// 위쪽 줄: 뒤로, 친구 얼굴, 이름, 이번 달 요약.
  Widget _header() {
    final km = _posts.fold<double>(0, (sum, p) => sum + p.distanceKm);
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 4, 24, 0),
      child: SizedBox(
        height: 44,
        child: Row(
          children: [
            FriendIconButton(
              icon: FriendIconKind.back,
              tooltip: '뒤로',
              onPressed: () => Navigator.maybePop(context),
            ),
            const SizedBox(width: 2),
            FriendAvatar(initial: widget.friend.initial),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    widget.friend.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: _text(
                      17,
                      weight: FontWeight.w700,
                      height: 1.2,
                      spacing: -0.255,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    _loading
                        ? '불러오는 중…'
                        : '${_month.month}월에 ${_posts.length}번 달렸어요 · '
                              '${km.toStringAsFixed(2)} km',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: _text(12, color: AppColors.textTertiary),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// 이전 달 · 'YYYY년 M월' · 다음 달. 이번 달이면 다음 달 버튼을 흐리게 막습니다.
  Widget _monthBar() => Row(
    children: [
      Transform.translate(
        offset: const Offset(-4, 0),
        child: FriendIconButton(
          icon: FriendIconKind.back,
          tooltip: '이전 달',
          size: 18,
          onPressed: () => _move(-1),
        ),
      ),
      Expanded(
        child: Text(
          '${_month.year}년 ${_month.month}월',
          textAlign: TextAlign.center,
          style: _text(17, weight: FontWeight.w600, height: 1.35),
        ),
      ),
      Transform.translate(
        offset: const Offset(4, 0),
        child: FriendIconButton(
          icon: FriendIconKind.chevronRight,
          tooltip: '다음 달',
          size: 18,
          color: _isThisMonth ? AppColors.textTertiary : null,
          onPressed: _isThisMonth ? null : () => _move(1),
        ),
      ),
    ],
  );

  Widget _weekdays() => Container(
    margin: const EdgeInsets.only(top: 16),
    padding: const EdgeInsets.only(top: 16),
    decoration: BoxDecoration(
      border: Border(top: BorderSide(color: AppColors.borderDefault)),
    ),
    child: Row(
      children: [
        for (final day in ['일', '월', '화', '수', '목', '금', '토'])
          Expanded(
            child: Text(
              day,
              textAlign: TextAlign.center,
              style: _text(12, color: AppColors.textTertiary, height: 1),
            ),
          ),
      ],
    ),
  );

  Widget _grid() {
    final first = DateTime(_month.year, _month.month);
    final offset = first.weekday % 7;
    final count = DateUtils.getDaysInMonth(_month.year, _month.month);
    final cells = ((offset + count) / 7).ceil() * 7;
    final today = _day(_store.now);
    return GridView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      padding: EdgeInsets.zero,
      itemCount: cells,
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 7,
        mainAxisExtent: 62,
        mainAxisSpacing: 4,
      ),
      itemBuilder: (context, index) {
        final number = index - offset + 1;
        if (number < 1 || number > count) return const SizedBox.shrink();
        final day = DateTime(_month.year, _month.month, number);
        final entries = _on(day);
        final active = _selected != null && DateUtils.isSameDay(_selected, day);
        // 시안: 달린 날은 흰 숫자, 안 달린 지난 날은 흐린 숫자, 오지 않은 날은 더 흐린 숫자.
        final color = entries.isNotEmpty
            ? AppColors.textPrimary
            : day.isAfter(today)
            ? AppColors.borderDefault
            : AppColors.textTertiary;
        return Semantics(
          label: '${_month.month}월 $number일, 러닝 ${entries.length}건',
          selected: active,
          button: true,
          child: InkWell(
            borderRadius: BorderRadius.circular(14),
            onTap: () => setState(() => _selected = day),
            child: Container(
              padding: const EdgeInsets.only(top: 10),
              decoration: BoxDecoration(
                color: active ? AppColors.card : Colors.transparent,
                border: active
                    ? Border.all(color: AppColors.textPrimary)
                    : null,
                borderRadius: BorderRadius.circular(14),
              ),
              child: Column(
                children: [
                  Text(
                    '$number',
                    style: runningNumberStyle(
                      16,
                      weight: FontWeight.w600,
                      color: color,
                    ).copyWith(height: 1),
                  ),
                  const SizedBox(height: 9),
                  // 그날 여러 번 달렸다면 가장 긴 거리의 경로 모양만 그립니다.
                  SizedBox(
                    width: 30,
                    height: 20,
                    child: entries.isEmpty
                        ? null
                        : MiniRunningRoute(
                            coordinates: _shapeCoordinates(
                              entries.reduce(
                                (a, b) => b.distanceKm > a.distanceKm ? b : a,
                              ),
                            ),
                          ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  /// 0~1로 줄인 경로 모양을 작은 경로 그림이 받는 좌표로 바꿉니다(아래로 갈수록 y가 커짐).
  static List<RecordCoordinate> _shapeCoordinates(FeedPost post) => [
    for (final (x, y) in post.shape) RecordCoordinate(-y, x),
  ];

  List<Widget> _details() {
    if (_loading) {
      return const [
        Padding(
          padding: EdgeInsets.symmetric(vertical: 44),
          child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
        ),
      ];
    }
    final selected = _selected;
    final runs = selected == null ? const <FeedPost>[] : _on(selected);
    if (runs.isEmpty) {
      return [
        _section(
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 24),
            child: Text(
              _error ??
                  (_posts.isEmpty
                      ? '이번 달에 공유한 러닝이 없어요'
                      : '선택한 날짜에는 러닝 기록이 없어요'),
              textAlign: TextAlign.center,
              style: _text(14, color: AppColors.textTertiary),
            ),
          ),
        ),
      ];
    }
    return [for (final p in runs) _section(_card(p))];
  }

  /// 시안의 아래 칸: 위 구분선, 위 20 여백.
  Widget _section(Widget child) => Container(
    padding: const EdgeInsets.only(top: 20, bottom: 22),
    decoration: BoxDecoration(
      border: Border(top: BorderSide(color: AppColors.divider)),
    ),
    child: child,
  );

  Widget _card(FeedPost p) {
    const weekdays = ['월', '화', '수', '목', '금', '토', '일'];
    final t = p.startedAt;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.baseline,
          textBaseline: TextBaseline.alphabetic,
          children: [
            Text(
              '${t.month}월 ${t.day}일 ${weekdays[t.weekday - 1]}요일',
              style: _text(
                17,
                weight: FontWeight.w700,
                height: 1.35,
                spacing: -0.255,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                [clockText(t), ?p.placeLabel].join(' · '),
                textAlign: TextAlign.end,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: _text(13, color: AppColors.textSecondary),
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),
        _map(p),
        const SizedBox(height: 16),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _metric('거리', p.distanceKm.toStringAsFixed(2), 'km', first: true),
            _metric('운동 시간', switch (p.movingSeconds) {
              final s? => '${s ~/ 60}:${(s % 60).toString().padLeft(2, '0')}',
              null => '–',
            }, null),
            _metric('페이스', switch (p.paceSeconds) {
              final s? => paceText(s),
              null => '–',
            }, null),
            _metric(
              '칼로리',
              p.kcal?.toString() ?? '–',
              p.kcal == null ? null : 'kcal',
            ),
          ],
        ),
      ],
    );
  }

  /// 시안의 큰 지도(높이 176, 모서리 20). 경로 지도를 공개한 기록은 실제 지도 위에,
  /// 아니면 경로 모양만 그립니다.
  Widget _map(FeedPost p) {
    final coordinates = p.route.isNotEmpty
        ? [for (final (lat, lng) in p.route) RecordCoordinate(lat, lng)]
        : _shapeCoordinates(p);
    final record = RunningRecord(
      id: '${p.ownerUid}_${p.recordId}',
      startedAt: p.startedAt,
      distanceKm: p.distanceKm,
      movingSeconds: p.movingSeconds ?? 0,
      calories: p.kcal ?? 0,
      route: coordinates,
    );
    // 기록마다 지도를 새로 만듭니다. 같은 지도를 다시 쓰면 다른 날을 골라도 화면 위치가
    // 이전 날 경로에 머물러, 새 경로가 화면 밖에 그려질 수 있습니다.
    return Container(
      key: ValueKey('map:${record.id}'),
      height: 176,
      foregroundDecoration: BoxDecoration(
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: AppColors.divider),
      ),
      decoration: BoxDecoration(
        color: AppColors.mapLand,
        borderRadius: BorderRadius.circular(20),
      ),
      child: coordinates.length < 2
          ? Center(
              child: Text(
                '경로 없음',
                style: _text(12, color: AppColors.textTertiary),
              ),
            )
          : RecordRouteMap(
              record: record,
              borderRadius: 20,
              basemap: p.route.isNotEmpty,
            ),
    );
  }

  Widget _metric(
    String label,
    String value,
    String? unit, {
    bool first = false,
  }) => Expanded(
    child: Container(
      padding: EdgeInsets.only(left: first ? 0 : 12),
      decoration: BoxDecoration(
        border: first
            ? null
            : Border(left: BorderSide(color: AppColors.divider)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: _text(
              12,
              weight: FontWeight.w600,
              color: AppColors.textSecondary,
              height: 1,
            ),
          ),
          const SizedBox(height: 10),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: [
                Text(
                  value,
                  style: runningNumberStyle(22, weight: FontWeight.w600),
                ),
                if (unit != null) ...[
                  const SizedBox(width: 2),
                  Text(
                    unit,
                    style: _text(
                      11,
                      weight: FontWeight.w600,
                      color: AppColors.textSecondary,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    ),
  );

  static TextStyle _text(
    double size, {
    FontWeight weight = FontWeight.w500,
    Color? color,
    double? height,
    double? spacing,
  }) => TextStyle(
    fontSize: size,
    fontWeight: weight,
    color: color ?? AppColors.textPrimary,
    height: height,
    letterSpacing: spacing ?? -size * 0.01,
  );
}

/// 안내 줄 앞의 작은 주황 경로 그림(시안 18×12).
class _LegendRoutePainter extends CustomPainter {
  const _LegendRoutePainter();

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 18, size.height / 12);
    const points = [
      Offset(16, 6.7),
      Offset(5.2, 8.6),
      Offset(2.6, 7.8),
      Offset(2, 5.8),
      Offset(2.6, 5),
      Offset(13.1, 3.4),
      Offset(13.8, 3.7),
      Offset(14, 5.1),
    ];
    final path = Path()..moveTo(points.first.dx, points.first.dy);
    for (final p in points.skip(1)) {
      path.lineTo(p.dx, p.dy);
    }
    canvas.drawPath(
      path,
      Paint()
        ..color = AppColors.primary
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
  }

  @override
  bool shouldRepaint(_LegendRoutePainter oldDelegate) => false;
}
