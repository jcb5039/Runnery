import 'package:flutter/material.dart';

import '../design_system/app_colors.dart';
import '../design_system/app_text_styles.dart';
import '../home/running/location_permission.dart' show PermissionIntro;
import 'push_service.dart';

/// 알림 사용 안내: 폰의 알림 허용 창을 띄우기 전에 무엇을 알려 주는지 먼저 보여 줍니다.
/// 위치정보 사용 안내(시안 25-1)와 같은 배치입니다. '계속'을 누르면 폰의 허용 창이 뜨고, 답하면 닫힙니다.
class PushIntroPage extends StatefulWidget {
  const PushIntroPage({super.key, required this.service});

  final PushService service;

  @override
  State<PushIntroPage> createState() => _PushIntroPageState();
}

class _PushIntroPageState extends State<PushIntroPage> {
  bool _asking = false;

  Future<void> _continue() async {
    setState(() => _asking = true);
    await widget.service.request();
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) => PermissionIntro(
    art: _NoticeArtPainter(),
    artLabel: '폰에 뜬 크루 채팅 알림과 함께 달리기 요청 알림',
    title: '친구와 크루의 소식을\n알림으로 받아 보세요',
    body: '앱을 꺼 두어도 함께 달리자는 요청과 크루 소식을 놓치지 않아요.',
    items: const [
      (Icons.directions_run, '함께 달리기 요청', '친구가 함께 달리자고 하면 바로 알려요'),
      (
        Icons.groups_outlined,
        '크루 모집 · 공지 · 초대',
        '크루에서 함께 달리기 모집이 열리거나 공지가 바뀔 때, 크루에 초대받을 때 알려요',
      ),
      (
        Icons.chat_bubble_outline,
        '크루 채팅',
        '새 글이 올라오면 알려요. 크루마다 채팅방에서 알림을 끌 수 있어요',
      ),
    ],
    footnote: '다음 화면에서 iPhone이 알림 허용을 물어봐요',
    onContinue: _asking ? null : _continue,
  );
}

/// 위쪽 그림: 폰에 뜬 알림 두 장(342×120 그림을 폭에 맞춰 그림).
class _NoticeArtPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final dark = AppColors.isDark;
    final k = size.width / 342;
    canvas.scale(k, k);
    canvas.drawRect(
      const Rect.fromLTWH(0, 0, 342, 120),
      Paint()..color = Color(dark ? 0xFF1D2331 : 0xFFEEF1F4),
    );
    final card = Color(dark ? 0xFF2C3345 : 0xFFFFFFFF);
    final strong = Color(dark ? 0xFFFFFFFF : 0xFF111111);
    final soft = Color(dark ? 0xFFB6BDCB : 0xFF5F6673);

    void text(String s, Offset at, double size, FontWeight weight, Color c) {
      (TextPainter(
        text: TextSpan(
          text: s,
          style: TextStyle(
            fontFamily: AppTextStyles.bodyFontFamily,
            fontSize: size,
            fontWeight: weight,
            height: 1.2,
            color: c,
          ),
        ),
        textDirection: TextDirection.ltr,
        maxLines: 1,
        ellipsis: '…',
      )..layout(maxWidth: 190)).paint(canvas, at);
    }

    void notice(double top, String title, String body, IconData icon) {
      final box = RRect.fromRectAndRadius(
        Rect.fromLTWH(36, top, 270, 50),
        const Radius.circular(16),
      );
      canvas.drawRRect(box, Paint()..color = card);
      // 앱 아이콘 자리: 검정 둥근 네모에 흰 아이콘.
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(48, top + 10, 30, 30),
          const Radius.circular(8),
        ),
        Paint()..color = const Color(0xFF111111),
      );
      (TextPainter(
        text: TextSpan(
          text: String.fromCharCode(icon.codePoint),
          style: TextStyle(
            fontFamily: icon.fontFamily,
            package: icon.fontPackage,
            fontSize: 18,
            color: Colors.white,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout()).paint(canvas, Offset(54, top + 16));
      text(title, Offset(90, top + 9), 12.5, FontWeight.w700, strong);
      text(body, Offset(90, top + 27), 12, FontWeight.w400, soft);
      text('지금', Offset(272, top + 9), 10.5, FontWeight.w400, soft);
    }

    notice(12, '새벽 러너', '민지: 내일 아침 6시에 한강 어때요?', Icons.chat_bubble_outline);
    // 두 번째 알림은 아래가 살짝 잘려 더 있는 것처럼 보입니다.
    notice(70, '함께 달리기 요청', '준호님이 함께 달리자고 해요', Icons.directions_run);
  }

  @override
  bool shouldRepaint(covariant _NoticeArtPainter oldDelegate) => false;
}
