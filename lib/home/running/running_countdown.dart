part of 'running_home_page.dart';

// ── 카운트다운 ────────────────────────────────────────

/// 05-1 카운트다운. 3·2·1 후 자동 시작, 화면을 누르면 바로 시작합니다.
/// 함께 달리기 대기실도 같은 화면을 씁니다(누르면 한 사람만 먼저 출발하므로 [skippable]을 끕니다).
class RunningCountdownView extends StatefulWidget {
  const RunningCountdownView({
    super.key,
    required this.seconds,
    required this.onFinished,
    this.voiceGuide,
    this.position,
    this.title = '곧 러닝을 시작해요',
    this.subtitle = '화면을 누르면 바로 시작돼요',
    this.skippable = true,
  });

  /// 위쪽 음성 안내 칩. null이면 음성·GPS 칩을 함께 숨깁니다.
  final bool? voiceGuide;

  /// 설정의 카운트다운 초(3·5·10).
  final int seconds;
  final Position? position;
  final VoidCallback onFinished;
  final String title, subtitle;

  /// 화면을 눌러 바로 시작할 수 있는지.
  final bool skippable;

  @override
  State<RunningCountdownView> createState() => _CountdownViewState();
}

class _CountdownViewState extends State<RunningCountdownView>
    with SingleTickerProviderStateMixin {
  late final _seconds = widget.seconds;

  late final AnimationController _controller =
      AnimationController(
          vsync: this,
          duration: Duration(seconds: _seconds),
        )
        ..addListener(_onTick)
        ..addStatusListener((status) {
          if (status == AnimationStatus.completed) _finish();
        })
        ..forward();

  late int _number = _seconds;
  bool _finished = false;

  int _numberAt(double t) =>
      (_seconds - (t * _seconds).floor()).clamp(1, _seconds);

  void _onTick() {
    final number = _numberAt(_controller.value);
    if (number != _number) {
      _number = number;
      HapticFeedback.lightImpact();
    }
  }

  void _finish() {
    if (_finished) return;
    _finished = true;
    _controller.stop();
    HapticFeedback.mediumImpact();
    widget.onFinished();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ringSize = math.min(MediaQuery.sizeOf(context).width * 0.66, 280.0);

    final voiceGuide = widget.voiceGuide;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: widget.skippable ? _finish : null,
      child: ColoredBox(
        color: AppColors.background.withValues(alpha: 0.55),
        child: SafeArea(
          child: Stack(
            children: [
              if (voiceGuide != null)
                Positioned(
                  top: AppSpacing.topControlSafeAreaGapMax,
                  left: AppSpacing.space4,
                  right: AppSpacing.space4,
                  child: Row(
                    children: [
                      StatusChip(
                        label: voiceGuide ? '음성 안내 켜짐' : '음성 안내 꺼짐',
                        icon: voiceGuide
                            ? Icons.volume_up_outlined
                            : Icons.volume_off_outlined,
                      ),
                      const Spacer(),
                      GpsStatusChip(
                        locationState: RunningLocationState.ready,
                        position: widget.position,
                        compact: true,
                      ),
                    ],
                  ),
                ),
              Align(
                alignment: const Alignment(0, -0.12),
                child: AnimatedBuilder(
                  animation: _controller,
                  builder: (context, _) {
                    final elapsed = _controller.value * _seconds;
                    // 매 초 링이 12시 방향부터 시계방향으로 한 바퀴 찹니다.
                    final progress = _controller.isCompleted
                        ? 1.0
                        : elapsed % 1;
                    final number = _numberAt(_controller.value);
                    return SizedBox.square(
                      dimension: ringSize,
                      child: CustomPaint(
                        painter: _CountdownRingPainter(progress),
                        child: Center(
                          child: AnimatedSwitcher(
                            duration: AppMotion.countdownTransition,
                            transitionBuilder: (child, animation) =>
                                FadeTransition(
                                  opacity: animation,
                                  child: ScaleTransition(
                                    scale: Tween(
                                      begin: 1.2,
                                      end: 1.0,
                                    ).animate(animation),
                                    child: child,
                                  ),
                                ),
                            child: Text(
                              '$number',
                              key: ValueKey(number),
                              style: TextStyle(
                                fontFamily: AppTextStyles.numberFontFamily,
                                fontVariations: const [
                                  AppTextStyles.numberWidth,
                                ],
                                fontSize: ringSize * 0.6,
                                fontWeight: FontWeight.w800,
                                height: 1,
                                color: AppColors.textPrimary,
                              ),
                            ),
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
              Align(
                alignment: const Alignment(0, 0.5),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      widget.title,
                      style: TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.w700,
                        color: AppColors.textPrimary,
                      ),
                    ),
                    const SizedBox(height: AppSpacing.space2),
                    Text(
                      widget.subtitle,
                      style: TextStyle(
                        fontSize: 13,
                        color: AppColors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CountdownRingPainter extends CustomPainter {
  _CountdownRingPainter(this.progress);

  final double progress;

  @override
  void paint(Canvas canvas, Size size) {
    const strokeWidth = 4.0;
    final circle = (Offset.zero & size).deflate(strokeWidth / 2);

    canvas.drawOval(
      circle,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1
        ..color = AppColors.textPrimary.withValues(alpha: 0.15),
    );
    if (progress <= 0) return;
    canvas.drawArc(
      circle,
      -math.pi / 2,
      2 * math.pi * progress,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = strokeWidth
        ..strokeCap = StrokeCap.round
        ..color = AppColors.primary,
    );
  }

  @override
  bool shouldRepaint(_CountdownRingPainter old) => old.progress != progress;
}
