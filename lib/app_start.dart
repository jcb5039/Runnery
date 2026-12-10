import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'design_system/app_colors.dart';
import 'design_system/app_motion.dart';
import 'design_system/app_text_styles.dart';
import 'login/login.dart';

/// main.dart의 첫 화면입니다. 다음 화면 미지정 시 로그인 확인(AuthGate)으로 이동합니다.
/// 움직임은 시안 '01-2 앱 시작 · J 점프 애니메이션'의 시간표와 값을 그대로 따릅니다.
class AppStartPage extends StatefulWidget {
  const AppStartPage({
    super.key,
    this.nextPageBuilder,
    this.autoNavigate = true,
  });

  final WidgetBuilder? nextPageBuilder;

  /// 디자인 미리보기에서는 false로 설정합니다.
  final bool autoNavigate;

  @override
  State<AppStartPage> createState() => _AppStartPageState();
}

/// 시안 키프레임 한 구간: [from]ms~[to]ms 동안 [a]에서 [b]로 [curve]를 따라 움직입니다.
class _Seg {
  const _Seg(this.from, this.to, this.a, this.b, [this.curve = Curves.linear]);
  final double from, to, a, b;
  final Curve curve;
}

/// 구간 목록에서 [ms] 시점의 값. 첫 구간 전은 첫 값, 구간 사이와 끝 뒤는 앞 구간의 끝 값입니다.
double _track(List<_Seg> segs, double ms) {
  var v = segs.first.a;
  for (final s in segs) {
    if (ms < s.from) return v;
    if (ms <= s.to) {
      final t = s.curve.transform(
        ((ms - s.from) / (s.to - s.from)).clamp(0.0, 1.0),
      );
      return s.a + (s.b - s.a) * t;
    }
    v = s.b;
  }
  return v;
}

// 시안의 cubic-bezier 곡선.
const _inOut = Cubic(.65, 0, .35, 1);
const _outExpo = Cubic(.16, 1, .3, 1);
const _up = Cubic(.33, 1, .68, 1);
const _down = Cubic(.32, 0, .67, 0);
const _squash = Cubic(.45, 0, .55, 1);
const _back = Cubic(.34, 1.56, .64, 1);

// 시간표(ms). 시안 7초 반복의 백분율을 7000ms 기준으로 바꾼 값입니다.
const _line = [_Seg(200, 650, 0, 1, _inOut)];
const _jY = [
  _Seg(550, 950, 48, 0, _outExpo), // 아래에서 올라옴
  _Seg(1050, 1300, 0, -64, _up), // 첫 점프
  _Seg(1300, 1550, -64, 0, _down),
  _Seg(1840, 2130, 0, -88, _up), // 두 번째 점프(더 높이)
  _Seg(2130, 2420, -88, 0, _down),
];
// 착지·도약 때 찌그러졌다 펴지는 J 의 가로·세로 배율.
const _jSX = [
  _Seg(970, 1050, 1, 1.08, _squash),
  _Seg(1050, 1120, 1.08, .94, _squash),
  _Seg(1120, 1260, .94, 1, _squash),
  _Seg(1550, 1600, 1, 1.14, Curves.easeOut),
  _Seg(1600, 1700, 1.14, .96, _squash),
  _Seg(1700, 1760, .96, 1, _squash),
  _Seg(1760, 1840, 1, 1.08, _squash),
  _Seg(1840, 1910, 1.08, .94, _squash),
  _Seg(1910, 2050, .94, 1, _squash),
  _Seg(2420, 2470, 1, 1.14, Curves.easeOut),
  _Seg(2470, 2570, 1.14, .96, _squash),
  _Seg(2570, 2630, .96, 1, _squash),
];
const _jSY = [
  _Seg(970, 1050, 1, .88, _squash),
  _Seg(1050, 1120, .88, 1.08, _squash),
  _Seg(1120, 1260, 1.08, 1, _squash),
  _Seg(1550, 1600, 1, .8, Curves.easeOut),
  _Seg(1600, 1700, .8, 1.05, _squash),
  _Seg(1700, 1760, 1.05, 1, _squash),
  _Seg(1760, 1840, 1, .88, _squash),
  _Seg(1840, 1910, .88, 1.08, _squash),
  _Seg(1910, 2050, 1.08, 1, _squash),
  _Seg(2420, 2470, 1, .8, Curves.easeOut),
  _Seg(2470, 2570, .8, 1.05, _squash),
  _Seg(2570, 2630, 1.05, 1, _squash),
];
const _s1 = [_Seg(1550, 1830, -32, 0, _back)]; // 첫 착지에 '점'
const _s2 = [_Seg(2420, 2700, -32, 0, _back)]; // 두 번째 착지에 '프'
// J 가 왼쪽으로 밀리고 U·M·P 가 나타나 JUMP 가 됩니다. 값은 글자 44px 기준 이동 거리.
const _jX = [_Seg(2700, 3300, 71.73, 0, _outExpo)];
const _uX = [_Seg(2700, 3250, 30.68, 0, _outExpo)];
const _uO = [_Seg(2700, 3250, 0, 1, _outExpo)];
const _mX = [_Seg(2760, 3310, -18.52, 0, _outExpo)];
const _mO = [_Seg(2760, 3310, 0, 1, _outExpo)];
const _pX = [_Seg(2820, 3370, -66.78, 0, _outExpo)];
const _pO = [_Seg(2820, 3370, 0, 1, _outExpo)];
// 속도선 5개: 70ms 간격으로 왼쪽에서 뻗어 나옵니다.
const _speedStarts = [3400.0, 3470.0, 3540.0, 3610.0, 3680.0];

class _AppStartPageState extends State<AppStartPage>
    with TickerProviderStateMixin {
  late final AnimationController _intro;
  late final AnimationController _exit;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _intro = AnimationController(vsync: this, duration: AppMotion.splashIntro);
    _exit = AnimationController(
      vsync: this,
      duration: AppMotion.splashTransition,
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      // 움직임 줄이기를 켠 사람에게는 완성된 모습만 보여 줍니다(시안의 prefers-reduced-motion).
      if (MediaQuery.disableAnimationsOf(context)) {
        _intro.value = 1;
      } else {
        _intro.forward();
      }
    });
    if (widget.autoNavigate) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _timer = Timer(AppMotion.splashDelay, _openNextPage);
      });
    }
  }

  Future<void> _openNextPage() async {
    if (!mounted) return;
    if (!MediaQuery.disableAnimationsOf(context)) {
      try {
        await _exit.forward().orCancel;
      } on TickerCanceled {
        return;
      }
    }
    if (!mounted) return;
    Navigator.of(context).pushReplacement<void, void>(
      PageRouteBuilder<void>(
        pageBuilder: (context, animation, secondaryAnimation) =>
            widget.nextPageBuilder?.call(context) ?? const AuthGate(),
        transitionDuration: Duration.zero,
        reverseTransitionDuration: Duration.zero,
      ),
    );
  }

  @override
  void dispose() {
    _timer?.cancel();
    _intro.dispose();
    _exit.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnnotatedRegion<SystemUiOverlayStyle>(
    value:
        (AppColors.isDark
                ? SystemUiOverlayStyle.light
                : SystemUiOverlayStyle.dark)
            .copyWith(
              statusBarColor: Colors.transparent,
              systemNavigationBarColor: AppColors.background,
              systemNavigationBarDividerColor: AppColors.background,
            ),
    child: Scaffold(
      backgroundColor: AppColors.background,
      body: Semantics(
        label: 'JUMP 점프',
        excludeSemantics: true,
        child: AnimatedBuilder(
          animation: _exit,
          builder: (context, child) {
            final t = AppMotion.splashExitCurve.transform(_exit.value);
            return Opacity(
              opacity: 1 - t,
              child: Transform.scale(
                scale: 1 + (AppMotion.splashScale - 1) * t,
                child: child,
              ),
            );
          },
          child: LayoutBuilder(
            builder: (context, constraints) => AnimatedBuilder(
              animation: _intro,
              builder: (context, _) => _content(constraints),
            ),
          ),
        ),
      ),
    ),
  );

  Widget _content(BoxConstraints constraints) {
    final width = constraints.maxWidth;
    final height = constraints.maxHeight;
    // 시안은 390×844. 세로 위치는 화면 높이 비율로, 크기는 작은 쪽 비율로 맞춥니다.
    final k = math.min(width / 390, height / 844);
    double y(double v) => height * v / 844;
    final ms = _intro.value * AppMotion.splashIntro.inMilliseconds;
    double v(List<_Seg> segs) => _track(segs, ms);

    final fontSize = 44 * k;
    final letter = AppTextStyles.wordmark.copyWith(
      // 시안 01-2: 워드마크는 다크·라이트 모두 주황 #FF7A00(라이트도 진한 주황이 아님).
      color: AppColors.primary,
      fontSize: fontSize,
      height: 1,
      letterSpacing: fontSize * AppTextStyles.wordmarkLetterSpacingRatio,
    );
    Widget glyph(String c, {bool visible = true}) => Opacity(
      opacity: visible ? 1 : 0,
      child: Text(c, style: letter),
    );
    // J 가 U 위에 겹쳐 보이도록 두 줄을 겹칩니다: 아래 줄은 U·M·P, 위 줄은 J.
    // 두 줄의 글자 자리는 같아서 위치가 맞습니다.
    Widget word({required bool jLayer}) => Row(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Transform.translate(
          offset: Offset(v(_jX) * k, 0),
          child: Transform.translate(
            offset: Offset(0, v(_jY) * k),
            child: Transform(
              alignment: const Alignment(0, .66), // 시안 transform-origin 50% 83%
              transform: Matrix4.diagonal3Values(v(_jSX), v(_jSY), 1),
              child: glyph('J', visible: jLayer),
            ),
          ),
        ),
        for (final (c, x, o) in [
          ('U', _uX, _uO),
          ('M', _mX, _mO),
          ('P', _pX, _pO),
        ])
          Transform.translate(
            offset: Offset(v(x) * k, 0),
            child: Opacity(
              opacity: jLayer ? 0 : v(o).clamp(0.0, 1.0),
              child: glyph(c),
            ),
          ),
      ],
    );

    final subStyle = TextStyle(
      fontFamily: AppTextStyles.bodyFontFamily,
      fontSize: 13 * k,
      fontWeight: FontWeight.w600,
      height: 1,
      letterSpacing: 13 * k * .4,
      color: AppColors.textSecondary,
    );

    return Stack(
      children: [
        // 속도선 5개(위 236, 간격 18, 두께 2).
        Positioned(
          left: 0,
          top: y(236),
          child: CustomPaint(
            size: Size(285 * k, 74 * k),
            painter: _SpeedLinesPainter(
              scale: k,
              progress: [
                for (final s in _speedStarts)
                  _track([_Seg(s, s + 450, 0, 1, _outExpo)], ms),
              ],
            ),
          ),
        ),
        // 로고 칸(위 280, 높이 172): 선 아래는 잘라서 J 가 선 뒤에서 솟아오르게 합니다.
        Positioned(
          left: 0,
          right: 0,
          top: y(280),
          height: y(452) - y(280),
          child: ClipRect(
            child: Align(
              alignment: Alignment.bottomCenter,
              child: Padding(
                padding: EdgeInsets.only(bottom: 6 * k),
                child: Stack(
                  children: [word(jLayer: false), word(jLayer: true)],
                ),
              ),
            ),
          ),
        ),
        // 가로선: 왼쪽에서 오른쪽으로 그어집니다.
        Positioned(
          left: 0,
          top: y(452),
          width: width * v(_line),
          height: 1,
          child: ColoredBox(color: AppColors.textPrimary),
        ),
        // '점프': 위에서 떨어지고 선 위쪽은 잘립니다.
        Positioned(
          left: 0,
          right: 0,
          top: y(453),
          height: 40 * k,
          child: ClipRect(
            child: Padding(
              padding: EdgeInsets.only(top: 17 * k, left: 13 * k * .4),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Transform.translate(
                    offset: Offset(0, v(_s1) * k),
                    child: Text('점', style: subStyle),
                  ),
                  Transform.translate(
                    offset: Offset(0, v(_s2) * k),
                    child: Text('프', style: subStyle),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _SpeedLinesPainter extends CustomPainter {
  const _SpeedLinesPainter({required this.scale, required this.progress});
  final double scale;

  /// 선마다 0(없음)~1(다 그려짐).
  final List<double> progress;

  static const _lengths = [200.0, 230.0, 245.0, 220.0, 285.0];

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = AppColors.textPrimary;
    for (var i = 0; i < _lengths.length; i++) {
      final t = progress[i];
      if (t <= 0) continue;
      canvas.drawRect(
        Rect.fromLTWH(0, i * 18 * scale, _lengths[i] * scale * t, 2 * scale),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _SpeedLinesPainter oldDelegate) =>
      oldDelegate.scale != scale || !listEquals(oldDelegate.progress, progress);
}
