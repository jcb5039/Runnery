part of 'running_start_page.dart';

/// 러닝 중 위 카드를 끌어서 옮깁니다. 위로는 상태 표시줄 아래, 아래로는 현재 위치 버튼 바로 위까지.
/// 옆으로 절반 넘게 밀고 놓으면 가장자리에 조금만 남기고 숨고, 남은 부분을 누르거나 끌면 다시 나옵니다.
/// 옮긴 자리는 이번 러닝 동안만 기억합니다.
class _MovableCard extends StatefulWidget {
  const _MovableCard({required this.focus, required this.child});

  /// 0이면 보이고, 1이면 집중 화면이라 숨깁니다.
  final double focus;
  final Widget child;

  @override
  State<_MovableCard> createState() => _MovableCardState();
}

class _MovableCardState extends State<_MovableCard> {
  final _key = GlobalKey();

  /// 카드 윗변 위치. null이면 맨 위 원래 자리.
  double? _top;

  /// 가운데에서 옆으로 옮긴 거리.
  double _dx = 0;

  /// 화면 밖으로 뺀 쪽: -1 왼쪽, 1 오른쪽, 0 안 뺌.
  int _side = 0;
  bool _dragging = false;
  double _height = 0;
  double _minTop = 0;
  double _maxTop = 0;

  void _measure() {
    if (!mounted) return;
    final h = _key.currentContext?.size?.height;
    if (h != null && h != _height) setState(() => _height = h);
  }

  /// 숨긴 쪽에 따라 가장자리에 [AppComponentMetrics.runningCardPeekWidth]만 남도록 옮길 거리.
  double _tuckedDx(double screenWidth, double width, int side) => side > 0
      ? screenWidth -
            AppComponentMetrics.runningCardPeekWidth -
            AppSpacing.mapCardHorizontal
      : AppComponentMetrics.runningCardPeekWidth -
            width -
            AppSpacing.mapCardHorizontal;

  void _onDragUpdate(DragUpdateDetails d) {
    setState(() {
      _dragging = true;
      _top = ((_top ?? _minTop) + d.delta.dy).clamp(_minTop, _maxTop);
      _dx += d.delta.dx;
    });
  }

  void _onDragEnd(DragEndDetails d, double width) {
    final screenWidth = MediaQuery.sizeOf(context).width;
    final v = d.velocity.pixelsPerSecond.dx;
    // 빠르게 튕기면 그 방향으로, 아니면 절반 넘게 밀었을 때만 숨깁니다.
    final side = v.abs() > 800 && _dx.sign == v.sign
        ? v.sign.toInt()
        : (_dx.abs() > width / 2 ? _dx.sign.toInt() : 0);
    setState(() {
      _dragging = false;
      _side = side;
      _dx = side == 0 ? 0 : _tuckedDx(screenWidth, width, side);
    });
  }

  void _bringBack() => setState(() {
    _side = 0;
    _dx = 0;
  });

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final pad = MediaQuery.paddingOf(context);
    final width = size.width - AppSpacing.mapCardHorizontal * 2;
    // 아래 버튼 줄(종료·일시정지)과 그 위 현재 위치 버튼의 윗변.
    final buttonTop =
        size.height -
        pad.bottom -
        AppSpacing.space2 -
        AppComponentMetrics.runningControlButtonSize -
        AppSpacing.space4 -
        AppComponentMetrics.mapButtonSize;
    _minTop = pad.top + AppSpacing.space2;
    _maxTop = math.max(_minTop, buttonTop - AppSpacing.space2 - _height);
    final top = (_top ?? _minTop).clamp(_minTop, _maxTop);
    // 화면 폭이 바뀌어도 숨긴 카드는 가장자리에 붙어 있게 합니다.
    final dx = _side == 0 || _dragging
        ? _dx
        : _tuckedDx(size.width, width, _side);
    WidgetsBinding.instance.addPostFrameCallback((_) => _measure());
    final tucked = _side != 0 && !_dragging;
    return AnimatedPositioned(
      duration: _dragging ? Duration.zero : AppMotion.pauseTransition,
      curve: AppMotion.pushSlideCurve,
      top: top,
      left: AppSpacing.mapCardHorizontal + dx,
      width: width,
      child: IgnorePointer(
        ignoring: widget.focus > 0,
        child: Opacity(
          opacity: 1 - widget.focus,
          child: GestureDetector(
            onPanStart: (_) => setState(() {
              _dragging = true;
              _dx = dx;
            }),
            onPanUpdate: _onDragUpdate,
            onPanEnd: (d) => _onDragEnd(d, width),
            onTap: tucked ? _bringBack : null,
            child: Stack(
              children: [
                // 숨긴 동안에는 카드 안 버튼이 눌리지 않고, 누르면 다시 나옵니다.
                AbsorbPointer(
                  key: _key,
                  absorbing: tucked,
                  child: widget.child,
                ),
                if (tucked)
                  Positioned(
                    top: 0,
                    bottom: 0,
                    left: _side > 0 ? AppSpacing.space2 : null,
                    right: _side < 0 ? AppSpacing.space2 : null,
                    child: Center(
                      child: Container(
                        width: 4,
                        height: 32,
                        decoration: BoxDecoration(
                          color: AppColors.textTertiary,
                          borderRadius: AppRadius.pillBorder,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// 06 실시간 러닝 카드: 거리·시간·페이스·칼로리와 칼로리 퀘스트를 한 카드에 둡니다.
class _RunningCard extends StatelessWidget {
  const _RunningCard({
    required this.session,
    required this.options,
    required this.questKcal,
    required this.onOpenQuest,
  });

  final RunningSession session;
  final RunningStartOptions options;

  /// 칼로리 퀘스트에 쓰는 오늘(또는 이번 주) 누적 칼로리.
  final double questKcal;
  final VoidCallback onOpenQuest;

  @override
  Widget build(BuildContext context) {
    final paused = session.status == RunningStatus.paused;
    final status = TextStyle(
      fontSize: 12,
      fontWeight: FontWeight.w700,
      color: AppColors.textPrimary,
    );
    return Container(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.space4,
        AppSpacing.space3,
        AppSpacing.space2,
        AppSpacing.space3,
      ),
      decoration: BoxDecoration(
        color: AppColors.background.withValues(alpha: 0.96),
        borderRadius: AppRadius.sheetBorder,
        border: Border.all(color: AppColors.divider),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (paused || session.autoPaused) ...[
            Padding(
              padding: const EdgeInsets.only(right: AppSpacing.space2),
              child: Row(
                children: [
                  Icon(Icons.pause, size: 14, color: AppColors.textPrimary),
                  const SizedBox(width: AppSpacing.space1),
                  Text(paused ? '일시정지됨' : '자동 일시정지', style: status),
                  const Spacer(),
                  if (paused) ...[
                    Text('쉬는 시간  ', style: _labelStyle),
                    Text(
                      RunningFormat.timer(session.pauseElapsed),
                      style: runningNumberStyle(13),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: AppSpacing.space3),
          ],
          Padding(
            padding: const EdgeInsets.only(right: AppSpacing.space2),
            child: StatRow(
              cells: [
                StatCell(
                  label: '거리',
                  value: RunningFormat.km(session.distanceMeters),
                  unit: 'km',
                ),
                StatCell(
                  label: '시간',
                  value: RunningFormat.clock(session.elapsed),
                ),
                StatCell(
                  label: '페이스',
                  value: RunningFormat.livePace(session.paceSecondsPerKm),
                  unit: '/km',
                ),
                StatCell(
                  label: '칼로리',
                  value: RunningFormat.kcal(session.calories),
                  unit: 'kcal',
                ),
              ],
            ),
          ),
          if (options.calorieQuest) ...[
            const SizedBox(height: AppSpacing.space3),
            const Divider(height: 1, endIndent: AppSpacing.space2),
            const SizedBox(height: AppSpacing.space2),
            Padding(
              padding: const EdgeInsets.only(right: AppSpacing.space2),
              child: CalorieQuestRow(
                kcal: questKcal,
                onTap: onOpenQuest,
                period: options.calorieQuestPeriod,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// 집중 화면: 달리기 속도일 때 거리·시간·페이스·칼로리를 크게, 그 아래 칼로리 퀘스트.
class _FocusStats extends StatelessWidget {
  const _FocusStats({
    required this.session,
    required this.options,
    required this.questKcal,
    required this.onOpenQuest,
  });

  final RunningSession session;
  final RunningStartOptions options;
  final double questKcal;
  final VoidCallback onOpenQuest;

  @override
  Widget build(BuildContext context) {
    // 지도가 선명하게 보여도 라벨·단위가 묻히지 않게 바탕색으로 옅은 그림자를 둡니다.
    final shadows = [
      Shadow(
        color: AppColors.background.withValues(alpha: 0.8),
        blurRadius: 16,
      ),
    ];
    // 라벨·단위는 지도가 선명하게 보여도 읽히도록 크고 진하게, 바탕색 테두리를 둘러 그립니다([_HaloText]).
    const label = TextStyle(fontSize: 18, fontWeight: FontWeight.w900);
    const unit = TextStyle(fontSize: 19, fontWeight: FontWeight.w700);
    // 숫자는 안을 비운 굵은 외곽선(다크 흰색, 라이트 검정)이라, 숫자 뒤의 지도·친구 경로가 비쳐 보입니다.
    // 그림자를 넣으면 글자 안이 바탕색으로 채워져 경로가 가려지므로 숫자에는 넣지 않습니다.
    // 글자색(color)과 외곽선(foreground)은 함께 쓸 수 없어 스타일을 직접 만듭니다.
    final number = TextStyle(
      fontFamily: AppTextStyles.numberFontFamily,
      fontVariations: const [AppTextStyles.numberWidth],
      fontFeatures: const [FontFeature.tabularFigures()],
      fontSize: 84,
      fontWeight: FontWeight.w800,
      height: 1,
      foreground: Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3.6
        ..strokeJoin = StrokeJoin.round
        // 외곽선 색(사용자 결정): 다크 모드는 흰색, 라이트 모드는 검정.
        ..color = AppColors.pick(Colors.white, Colors.black),
    );
    Widget row(String name, String value, [String? unitText]) => Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.space1),
      // 라벨은 큰 숫자 높이의 가운데에, 숫자 쪽(오른쪽)으로 붙여 둡니다. 단위는 숫자 밑줄에 맞춥니다.
      child: Row(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          SizedBox(
            width: AppSpacing.space10,
            child: Padding(
              padding: const EdgeInsets.only(right: AppSpacing.space3),
              child: Align(
                alignment: Alignment.centerRight,
                child: _HaloText(name, style: label),
              ),
            ),
          ),
          Row(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Text(value, style: number),
              if (unitText != null) ...[
                const SizedBox(width: AppSpacing.space1),
                _HaloText(unitText, style: unit),
              ],
            ],
          ),
        ],
      ),
    );
    return SafeArea(
      child: Padding(
        // 아래 정지·일시정지 버튼 자리를 비웁니다.
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.screenHorizontal,
          AppSpacing.space4,
          AppSpacing.screenHorizontal,
          AppComponentMetrics.runningControlButtonSize * 2,
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Flexible(
              // 숫자 위를 밀어도 지도가 움직이도록 숫자는 손가락 입력을 받지 않습니다.
              child: IgnorePointer(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  // 숫자가 바뀌어도 묶음이 좌우로 흔들리지 않게 왼쪽에 붙입니다.
                  alignment: Alignment.centerLeft,
                  child: Padding(
                    padding: const EdgeInsets.only(left: AppSpacing.space8),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        row(
                          '거리',
                          RunningFormat.km(session.distanceMeters),
                          'km',
                        ),
                        row('시간', RunningFormat.clock(session.elapsed)),
                        row(
                          '페이스',
                          RunningFormat.livePace(session.paceSecondsPerKm),
                          '/km',
                        ),
                        row('시속', switch (session.recentSpeedKmh) {
                          final kmh? => RunningFormat.speed(kmh),
                          null => '-.-',
                        }, 'km/h'),
                        row(
                          '칼로리',
                          RunningFormat.kcal(session.calories),
                          'kcal',
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            if (options.calorieQuest) ...[
              const SizedBox(height: AppSpacing.space6),
              // 숫자와 같은 옅은 그림자를 퀘스트 글자에도 넣어 지도 글씨에 묻히지 않게 합니다.
              DefaultTextStyle.merge(
                style: TextStyle(shadows: shadows),
                child: CalorieQuestRow(
                  kcal: questKcal,
                  onTap: onOpenQuest,
                  period: options.calorieQuestPeriod,
                  emphasized: true,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// 집중 화면 라벨·단위: 진한 글자 뒤에 바탕색 테두리를 둘러, 선명한 지도 위에서도 읽히게 합니다.
class _HaloText extends StatelessWidget {
  const _HaloText(this.text, {required this.style});
  final String text;
  final TextStyle style;

  @override
  Widget build(BuildContext context) => Stack(
    children: [
      Text(
        text,
        style: style.copyWith(
          foreground: Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 4
            ..strokeJoin = StrokeJoin.round
            ..color = AppColors.background,
        ),
      ),
      Text(text, style: style.copyWith(color: AppColors.textPrimary)),
    ],
  );
}

/// 러닝 중 아래 둥근 버튼: 종료(흰색)·일시정지(검정)·다시 시작(주황).
class _ControlButton extends StatelessWidget {
  const _ControlButton({
    required this.tooltip,
    required this.color,
    required this.onPressed,
    required this.child,
  });

  final String tooltip;
  final Color color;
  final VoidCallback onPressed;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: Material(
        color: color,
        shape: CircleBorder(side: BorderSide(color: AppColors.mapButtonBorder)),
        clipBehavior: Clip.antiAlias,
        elevation: 2,
        child: InkWell(
          onTap: onPressed,
          child: SizedBox.square(
            dimension: AppComponentMetrics.runningControlButtonSize,
            child: Center(child: child),
          ),
        ),
      ),
    );
  }
}

/// 종료 확인 창의 작은 지도. 기록 목록과 같은 지도 사진을 만들고, 만드는 동안이나
/// 만들 수 없으면(인터넷 없음, 위젯 테스트) 경로 선만 그립니다.
class _SessionMapThumbnail extends StatefulWidget {
  const _SessionMapThumbnail({required this.session});

  final RunningSession session;

  @override
  State<_SessionMapThumbnail> createState() => _SessionMapThumbnailState();
}

class _SessionMapThumbnailState extends State<_SessionMapThumbnail> {
  Future<File?>? _photo;

  @override
  void initState() {
    super.initState();
    final session = widget.session;
    final segments = [
      for (final s in session.segments)
        [for (final p in s) (p.latLng.latitude, p.latLng.longitude)],
    ];
    final count = segments.fold(0, (n, s) => n + s.length);
    final started =
        (session.startedAt ?? DateTime.now()).millisecondsSinceEpoch;
    _photo = RecordRouteMap.basemapEnabled
        ? RouteThumbnails.instance.forSession('${started}_$count', segments)
        : null;
  }

  @override
  Widget build(BuildContext context) {
    final line = CustomPaint(
      painter: RouteThumbnailPainter(widget.session.segments),
    );
    return FutureBuilder<File?>(
      future: _photo,
      builder: (context, snapshot) {
        final file = snapshot.data;
        if (file == null) return line;
        return Image.file(file, fit: BoxFit.cover, gaplessPlayback: true);
      },
    );
  }
}

/// 08 종료 확인 바텀 시트.
class _EndConfirmSheet extends StatelessWidget {
  const _EndConfirmSheet({required this.session});

  final RunningSession session;

  @override
  Widget build(BuildContext context) {
    final startedAt = session.startedAt ?? DateTime.now();
    final today = DateUtils.isSameDay(startedAt, DateTime.now());
    return Container(
      decoration: BoxDecoration(
        color: AppColors.sheet,
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(AppRadius.sheet),
        ),
      ),
      padding: EdgeInsets.fromLTRB(
        AppSpacing.screenHorizontal,
        AppSpacing.space3,
        AppSpacing.screenHorizontal,
        AppSpacing.space3 + MediaQuery.paddingOf(context).bottom,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Center(child: SheetHandle()),
          const SizedBox(height: AppSpacing.space5),
          Text(
            '러닝을 종료할까요?',
            style: TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.w700,
              color: AppColors.textPrimary,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            '지금까지 달린 경로와 기록이 저장돼요.',
            style: TextStyle(fontSize: 13, color: AppColors.textSecondary),
          ),
          const SizedBox(height: AppSpacing.space5),
          Container(
            padding: const EdgeInsets.all(AppSpacing.space3),
            decoration: BoxDecoration(
              color: AppColors.pick(AppColors.background, AppColors.card),
              borderRadius: AppRadius.thumbnailBorder,
              border: Border.all(color: AppColors.divider),
            ),
            child: Row(
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: SizedBox.square(
                    dimension: 64,
                    child: _SessionMapThumbnail(session: session),
                  ),
                ),
                const SizedBox(width: AppSpacing.space4),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      UnitValue(
                        value: RunningFormat.km(session.distanceMeters),
                        unit: 'km',
                        size: 28,
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '${RunningFormat.koreanDuration(session.elapsed)} · '
                        '${RunningFormat.kcal(session.calories)} kcal · '
                        '${today ? '오늘 ' : ''}${RunningFormat.time(startedAt)}',
                        style: TextStyle(
                          fontSize: 12,
                          color: AppColors.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.space5),
          WhiteButton(
            label: '종료하고 저장',
            onPressed: () => Navigator.pop(context, _EndAction.save),
          ),
          const SizedBox(height: AppSpacing.space3),
          OutlineButton(
            label: '계속 달리기',
            onPressed: () => Navigator.pop(context, _EndAction.keepRunning),
          ),
          const SizedBox(height: AppSpacing.space2),
          TextButton(
            onPressed: () => Navigator.pop(context, _EndAction.discard),
            style: TextButton.styleFrom(
              foregroundColor: AppColors.textTertiary,
              minimumSize: const Size.fromHeight(
                AppComponentMetrics.minimumTouchTarget,
              ),
            ),
            child: Text(
              '저장하지 않고 종료',
              style: TextStyle(
                fontSize: 13,
                decoration: TextDecoration.underline,
                decorationColor: AppColors.textTertiary,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ═════════════════════════════════════════════════════
// 러닝·결과 화면 공통 조각
// ═════════════════════════════════════════════════════

TextStyle get _labelStyle =>
    TextStyle(fontSize: 12, color: AppColors.textSecondary);

/// 러닝 숫자: Archivo 폭 75, 자릿수 고정.
TextStyle runningNumberStyle(
  double size, {
  FontWeight weight = FontWeight.w700,
  Color? color,
}) => TextStyle(
  fontFamily: AppTextStyles.numberFontFamily,
  fontVariations: const [AppTextStyles.numberWidth],
  fontFeatures: const [FontFeature.tabularFigures()],
  fontSize: size,
  fontWeight: weight,
  height: 1,
  color: color ?? AppColors.textPrimary,
);

/// 실시간 큰 숫자: 작은 화면 56, 기준 64, Pro Max 72, Android 60.
double runningHeroSize(BuildContext context) {
  final size = MediaQuery.sizeOf(context);
  if (size.height < AppComponentMetrics.compactHeightThreshold) {
    return AppTextStyles.compactRunningNumberSize;
  }
  if (defaultTargetPlatform == TargetPlatform.android) {
    return AppTextStyles.androidRunningNumberSize;
  }
  if (size.width >= AppComponentMetrics.largeFrame.width) {
    return AppTextStyles.largeRunningNumberSize;
  }
  return AppTextStyles.baseRunningNumberSize;
}

/// 애니메이션 없이 바로 전환하는 푸시. duration은 받지만 사용하지 않습니다.
Route<T> runningPushRoute<T>(Widget page, Duration duration) =>
    PageRouteBuilder<T>(
      transitionDuration: Duration.zero,
      reverseTransitionDuration: Duration.zero,
      pageBuilder: (_, _, _) => page,
      transitionsBuilder: (_, animation, _, child) => SlideTransition(
        position: Tween(begin: const Offset(1, 0), end: Offset.zero).animate(
          CurvedAnimation(parent: animation, curve: AppMotion.pushSlideCurve),
        ),
        child: child,
      ),
    );
