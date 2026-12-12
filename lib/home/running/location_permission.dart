import 'dart:async';

import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';

import '../../design_system/app_colors.dart';
import '../../design_system/app_text_styles.dart';
import '../../legal/legal_header.dart';
import '../../profile/setting/profile_setting.dart';

/// 위치 권한 상태(러닝 기록에 필요한 것만 나눔).
enum LocationStatus {
  /// 쓸 수 있음.
  ready,

  /// 아직 묻지 않았음(안드로이드는 한 번 거부해 다시 물을 수 있는 상태 포함).
  notAsked,

  /// 거부해서 앱이 다시 물을 수 없음. 설정에서 켜야 함.
  denied,

  /// 아이폰 전체 위치 서비스가 꺼짐.
  serviceOff,
}

/// 위치 권한을 확인·요청하고 설정을 엽니다. 테스트에서는 [instance]를 가짜로 바꿉니다.
class LocationAccess {
  const LocationAccess();

  static LocationAccess instance = const LocationAccess();

  /// 묻지 않고 지금 상태만 봅니다.
  Future<LocationStatus> status() async {
    if (!await Geolocator.isLocationServiceEnabled()) {
      return LocationStatus.serviceOff;
    }
    return _map(await Geolocator.checkPermission());
  }

  /// 아이폰의 위치 권한 창을 띄웁니다. 시안 25-1에서 '계속'을 눌렀을 때만 부릅니다.
  Future<LocationStatus> request() async {
    if (!await Geolocator.isLocationServiceEnabled()) {
      return LocationStatus.serviceOff;
    }
    return _map(await Geolocator.requestPermission());
  }

  Future<void> openAppSettings() => Geolocator.openAppSettings();

  /// 아이폰은 위치 서비스 화면으로 바로 갈 수 없어 앱 설정이 열립니다(그래서 25-3에 순서를 적어 둠).
  Future<void> openLocationSettings() => Geolocator.openLocationSettings();

  static LocationStatus _map(LocationPermission p) => switch (p) {
    LocationPermission.whileInUse ||
    LocationPermission.always => LocationStatus.ready,
    LocationPermission.deniedForever => LocationStatus.denied,
    LocationPermission.denied ||
    LocationPermission.unableToDetermine => LocationStatus.notAsked,
  };
}

/// 러닝을 시작하기 전에 부릅니다. 쓸 수 있으면 true.
/// 아직 안 물었으면 위치정보 사용 안내(25-1), 거부했으면 권한 거부 안내(25-2),
/// 위치 서비스가 꺼졌으면 위치 서비스 꺼짐 안내(25-3)를 띄웁니다.
Future<bool> ensureRunningLocation(BuildContext context) async {
  final access = LocationAccess.instance;
  LocationStatus status;
  try {
    status = await access.status();
  } catch (_) {
    return false;
  }
  if (status == LocationStatus.ready) return true;
  if (!context.mounted) return false;
  final ok = await Navigator.of(context).push<bool>(
    MaterialPageRoute(
      fullscreenDialog: status == LocationStatus.notAsked,
      builder: (_) => status == LocationStatus.notAsked
          ? const LocationIntroPage()
          : LocationBlockedPage(
              serviceOff: status == LocationStatus.serviceOff,
            ),
    ),
  );
  return ok ?? false;
}

/// 가입·로그인 뒤 처음 홈에 들어올 때 한 번: 위치를 아직 묻지 않았으면 위치정보 사용 안내(25-1)를 보여 줍니다.
/// 한 번 보여 주면 다시 띄우지 않고, 그 뒤 러닝을 시작할 때 아직 안 물었으면 [ensureRunningLocation]이 다시 안내합니다.
Future<void> maybeShowLocationIntro(
  BuildContext context, {
  ProfileSettings? settings,
}) async {
  final s = settings ?? ProfileSettings.instance;
  await s.load();
  if (s.locationIntroShown || !context.mounted) return;
  LocationStatus status;
  try {
    status = await LocationAccess.instance.status();
  } catch (_) {
    return;
  }
  if (status != LocationStatus.notAsked || !context.mounted) return;
  s.update(() => s.locationIntroShown = true);
  await Navigator.of(context).push<bool>(
    MaterialPageRoute(
      fullscreenDialog: true,
      builder: (_) => const LocationIntroPage(),
    ),
  );
}

TextStyle _text(double size, {FontWeight weight = FontWeight.w400}) =>
    TextStyle(
      fontFamily: AppTextStyles.bodyFontFamily,
      fontSize: size,
      fontWeight: weight,
      color: AppColors.textPrimary,
    );

/// 아래쪽 '나중에' 글자 버튼(높이 44, 600 14).
class _LaterButton extends StatelessWidget {
  const _LaterButton({required this.label, required this.onPressed});
  final String label;
  final VoidCallback onPressed;
  @override
  Widget build(BuildContext context) => Center(
    child: SizedBox(
      height: 44,
      child: TextButton(
        onPressed: onPressed,
        style: TextButton.styleFrom(
          foregroundColor: AppColors.textSecondary,
          padding: const EdgeInsets.symmetric(horizontal: 8),
        ),
        child: Text(
          label,
          style: _text(
            14,
            weight: FontWeight.w600,
          ).copyWith(height: 1, letterSpacing: -0.14, color: null),
        ),
      ),
    ),
  );
}

/// 25-1 위치정보 사용 안내. '계속'을 누르면 아이폰 권한 창을 띄우고, 허용하면 true로 닫힙니다.
class LocationIntroPage extends StatefulWidget {
  const LocationIntroPage({super.key});

  @override
  State<LocationIntroPage> createState() => _LocationIntroPageState();
}

class _LocationIntroPageState extends State<LocationIntroPage> {
  bool _asking = false;

  Future<void> _continue() async {
    setState(() => _asking = true);
    LocationStatus status;
    try {
      status = await LocationAccess.instance.request();
    } catch (_) {
      status = LocationStatus.notAsked;
    }
    if (mounted) Navigator.pop(context, status == LocationStatus.ready);
  }

  @override
  Widget build(BuildContext context) => PermissionIntro(
    art: _RouteArtPainter(),
    artLabel: '지도 위에 달린 경로와 현재 위치',
    title: '러닝을 기록하려면\n위치가 필요해요',
    body: '러닝 거리와 이동 경로를 기록하기 위해 위치정보 접근이 필요해요.',
    items: const [
      (Icons.route_outlined, '거리 · 페이스 계산', '움직인 거리로 페이스와 칼로리를 계산해요'),
      (Icons.map_outlined, '지도에 달린 길 그리기', '러닝이 끝나면 달린 경로를 지도에 남겨요'),
      (
        Icons.lock_outline,
        '위치를 쓰는 때와 보관',
        '러닝 중에만 위치를 받고, 화면이 꺼져도 기록해요. 경로는 기록과 함께 보관하고 탈퇴하면 지워요',
      ),
    ],
    footnote: '다음 화면에서 iPhone이 위치 접근을 물어봐요',
    onContinue: _asking ? null : _continue,
  );
}

/// 권한을 묻기 전에 보여 주는 안내 화면의 배치(시안 25-1): 위쪽 그림, 제목, 설명, 항목 줄, '계속' 버튼.
/// 위치 안내([LocationIntroPage])와 알림 안내(`PushIntroPage`)가 함께 씁니다.
class PermissionIntro extends StatelessWidget {
  const PermissionIntro({
    super.key,
    required this.art,
    required this.artLabel,
    required this.title,
    required this.body,
    required this.items,
    required this.footnote,
    required this.onContinue,
  });

  /// 위쪽 그림(342×120 비율로 그림).
  final CustomPainter art;

  /// 화면 읽기 기능이 읽는 그림 설명.
  final String artLabel;
  final String title;
  final String body;

  /// (아이콘, 제목, 설명) 줄.
  final List<(IconData, String, String)> items;

  /// 버튼 아래 작은 안내 글.
  final String footnote;

  /// '계속'을 눌렀을 때. null이면 버튼이 눌리지 않습니다.
  final VoidCallback? onContinue;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(24, 16, 24, 16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Semantics(
                      image: true,
                      label: artLabel,
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(24),
                        child: AspectRatio(
                          aspectRatio: 342 / 120,
                          child: CustomPaint(painter: art),
                        ),
                      ),
                    ),
                    const SizedBox(height: 24),
                    Semantics(
                      header: true,
                      child: Text(
                        title,
                        style: _text(
                          26,
                          weight: FontWeight.w700,
                        ).copyWith(height: 1.3, letterSpacing: -0.65),
                      ),
                    ),
                    const SizedBox(height: 12),
                    Text(
                      body,
                      style: _text(16)
                          .copyWith(height: 1.55, letterSpacing: -0.16),
                    ),
                    const SizedBox(height: 18),
                    for (final (icon, title, sub) in items)
                      Container(
                        padding: const EdgeInsets.symmetric(vertical: 14),
                        decoration: BoxDecoration(
                          border: Border(
                            top: BorderSide(color: AppColors.divider),
                          ),
                        ),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Container(
                              width: 36,
                              height: 36,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                border: Border.all(
                                  color: AppColors.borderDefault,
                                ),
                              ),
                              child: Icon(
                                icon,
                                size: 18,
                                color: AppColors.textPrimary,
                              ),
                            ),
                            const SizedBox(width: 14),
                            Expanded(
                              child: Padding(
                                padding: const EdgeInsets.only(top: 2),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      title,
                                      style: _text(15, weight: FontWeight.w700)
                                          .copyWith(
                                            height: 1.35,
                                            letterSpacing: -0.225,
                                          ),
                                    ),
                                    const SizedBox(height: 5),
                                    Text(
                                      sub,
                                      style: _text(13).copyWith(
                                        height: 1.5,
                                        color: AppColors.textSecondary,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
            ),
            Padding(
              padding: EdgeInsets.fromLTRB(
                24,
                16,
                24,
                legalBottomInset(context) - 4,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  LegalPrimaryButton(label: '계속', onPressed: onContinue),
                  const SizedBox(height: 8),
                  Text(
                    footnote,
                    textAlign: TextAlign.center,
                    style: _text(12)
                        .copyWith(height: 1.4, color: AppColors.textTertiary),
                  ),
                  // '나중에 할게요'는 뺐습니다(사용자 결정, 2026-12-08). 허용·거부는 다음 아이폰 창에서 골라요.
                  const SizedBox(height: 16),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 25-1 위쪽 그림: 지도 위 주황 경로와 현재 위치(시안 342×120 그림을 폭에 맞춰 그림).
class _RouteArtPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final dark = AppColors.isDark;
    final k = size.width / 342;
    canvas.scale(k, k);
    canvas.drawRect(
      const Rect.fromLTWH(0, 0, 342, 120),
      Paint()..color = Color(dark ? 0xFF1D2331 : 0xFFEEF1F4),
    );
    canvas.drawRect(
      const Rect.fromLTWH(0, 0, 104, 44),
      Paint()..color = Color(dark ? 0xFF1C4A31 : 0xFFD4EBDA),
    );
    canvas.drawPath(
      Path()
        ..moveTo(238, 92)
        ..cubicTo(272, 80, 310, 86, 342, 78)
        ..lineTo(342, 120)
        ..lineTo(238, 120)
        ..close(),
      Paint()..color = Color(dark ? 0xFF153A5C : 0xFFC4DDF3),
    );
    final road = Paint()
      ..color = Color(dark ? 0xFF2C3345 : 0xFFDADFE6)
      ..strokeWidth = 10;
    canvas
      ..drawLine(const Offset(0, 62), const Offset(342, 62), road)
      ..drawLine(const Offset(146, 0), const Offset(146, 120), road)
      ..drawLine(const Offset(0, 102), const Offset(238, 102), road)
      ..drawLine(const Offset(264, 0), const Offset(264, 70), road);
    canvas.drawPath(
      Path()
        ..moveTo(40, 100)
        ..cubicTo(64, 90, 90, 68, 126, 62)
        ..cubicTo(162, 56, 180, 56, 204, 42)
        ..cubicTo(228, 28, 252, 26, 292, 28),
      Paint()
        ..color = AppColors.primary
        ..style = PaintingStyle.stroke
        ..strokeWidth = 4
        ..strokeCap = StrokeCap.round,
    );
    canvas
      ..drawCircle(const Offset(40, 100), 5, Paint()..color = Colors.white)
      ..drawCircle(
        const Offset(292, 28),
        20,
        Paint()..color = AppColors.primarySoft,
      )
      ..drawCircle(const Offset(292, 28), 8, Paint()..color = AppColors.primary)
      ..drawCircle(
        const Offset(292, 28),
        8,
        Paint()
          ..color = Colors.white
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3,
      );
  }

  @override
  bool shouldRepaint(covariant _RouteArtPainter oldDelegate) => false;
}

/// 25-2 위치 권한 거부 안내 / 25-3 위치 서비스 꺼짐 안내.
/// '설정 열기'로 설정에 다녀와 위치를 쓸 수 있게 되면 저절로 true로 닫힙니다.
class LocationBlockedPage extends StatefulWidget {
  const LocationBlockedPage({super.key, required this.serviceOff});

  final bool serviceOff;

  @override
  State<LocationBlockedPage> createState() => _LocationBlockedPageState();
}

class _LocationBlockedPageState extends State<LocationBlockedPage>
    with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) unawaited(_recheck());
  }

  Future<void> _recheck() async {
    try {
      final status = await LocationAccess.instance.status();
      if (mounted && status == LocationStatus.ready) {
        Navigator.pop(context, true);
      }
    } catch (_) {
      // 확인하지 못하면 화면을 그대로 둡니다.
    }
  }

  @override
  Widget build(BuildContext context) {
    final off = widget.serviceOff;
    final steps = off
        ? const [
            'iPhone **설정**을 열어요',
            '**개인정보 보호 및 보안 › 위치 서비스**로 가요',
            '**위치 서비스**를 켜고 JUMP로 돌아와요',
          ]
        : const [
            '아래 **설정 열기**를 눌러요',
            '**위치**를 눌러요',
            '**앱을 사용하는 동안**을 고르고 JUMP로 돌아와요',
          ];
    return Scaffold(
      backgroundColor: AppColors.background,
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            const LegalHeader(),
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(24, 16, 24, 16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      width: 64,
                      height: 64,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        border: Border.all(color: AppColors.borderDefault),
                      ),
                      child: off
                          ? const CustomPaint(
                              size: Size(28, 28),
                              painter: _NoSignalPainter(),
                            )
                          : Icon(
                              Icons.location_off_outlined,
                              size: 28,
                              color: AppColors.textPrimary,
                            ),
                    ),
                    const SizedBox(height: 22),
                    Semantics(
                      header: true,
                      child: Text(
                        off ? '위치 서비스가 꺼져 있어요' : '위치 권한이 꺼져 있어요',
                        style: _text(
                          26,
                          weight: FontWeight.w700,
                        ).copyWith(height: 1.3, letterSpacing: -0.65),
                      ),
                    ),
                    const SizedBox(height: 10),
                    Text(
                      off ? 'iPhone 전체의 위치 서비스가 꺼져 있으면 JUMP도 위치를 받을 수 없어요.' : '위치 접근을 허용하지 않으면 러닝 거리와 경로를 기록할 수 없어요. 지금까지의 기록은 그대로 있어요.',
                      style: _text(15).copyWith(
                        height: 1.55,
                        letterSpacing: -0.15,
                        color: AppColors.textSecondary,
                      ),
                    ),
                    const SizedBox(height: 24),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 18,
                      ),
                      decoration: BoxDecoration(
                        color: AppColors.surface,
                        border: Border.all(color: AppColors.divider),
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '해결 방법',
                            style: _text(13, weight: FontWeight.w700).copyWith(
                              height: 1,
                              color: AppColors.textSecondary,
                            ),
                          ),
                          for (var i = 0; i < steps.length; i++) ...[
                            SizedBox(height: i == 0 ? 14 : 12),
                            _Step(number: i + 1, text: steps[i]),
                          ],
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
            Padding(
              padding: EdgeInsets.fromLTRB(
                24,
                16,
                24,
                legalBottomInset(context) - 4,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  LegalPrimaryButton(
                    label: '설정 열기',
                    onPressed: () => off
                        ? LocationAccess.instance.openLocationSettings()
                        : LocationAccess.instance.openAppSettings(),
                  ),
                  const SizedBox(height: 6),
                  _LaterButton(
                    label: '나중에',
                    onPressed: () => Navigator.pop(context, false),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 해결 방법 한 줄: 번호 원(22) + 글. **굵게** 부분은 굵게 보여 줍니다.
class _Step extends StatelessWidget {
  const _Step({required this.number, required this.text});
  final int number;
  final String text;
  @override
  Widget build(BuildContext context) {
    final base = _text(14).copyWith(height: 1.5, letterSpacing: -0.14);
    final parts = text.split('**');
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 22,
          height: 22,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            border: Border.all(color: AppColors.borderDefault),
          ),
          child: Text(
            '$number',
            style: TextStyle(
              fontFamily: AppTextStyles.numberFontFamily,
              fontVariations: const [FontVariation('wdth', 75)],
              fontWeight: FontWeight.w600,
              fontSize: 13,
              height: 1,
              color: AppColors.textPrimary,
            ),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Padding(
            padding: const EdgeInsets.only(top: 3),
            child: Text.rich(
              TextSpan(
                children: [
                  for (var i = 0; i < parts.length; i++)
                    TextSpan(
                      text: parts[i],
                      style: i.isOdd
                          ? base.copyWith(fontWeight: FontWeight.w700)
                          : base,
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

/// 25-3 아이콘: 신호 막대 4개 중 뒤 2개는 점선(시안 24 기준 경로를 28 크기로).
class _NoSignalPainter extends CustomPainter {
  const _NoSignalPainter();
  @override
  void paint(Canvas canvas, Size size) {
    final k = size.width / 24;
    final paint = Paint()
      ..color = AppColors.textPrimary
      ..strokeWidth = 1.5 * k
      ..style = PaintingStyle.stroke;
    void bar(double x, double top, {bool dashed = false}) {
      if (!dashed) {
        canvas.drawLine(Offset(x * k, 18.5 * k), Offset(x * k, top * k), paint);
        return;
      }
      for (var y = 18.5; y > top; y -= 4) {
        final end = (y - 1.5) < top ? top : y - 1.5;
        canvas.drawLine(Offset(x * k, y * k), Offset(x * k, end * k), paint);
      }
    }

    bar(5, 16.5);
    bar(9.3, 13.5);
    bar(13.6, 10.5, dashed: true);
    bar(17.9, 7.5, dashed: true);
  }

  @override
  bool shouldRepaint(covariant _NoSignalPainter oldDelegate) => false;
}
