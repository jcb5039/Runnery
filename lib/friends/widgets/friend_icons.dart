import 'package:flutter/material.dart';

import '../../design_system/app_colors.dart';

/// 디자인 시안(16 친구 수정본)의 얇은 선 아이콘. 24×24 칸 기준 좌표를 그대로 옮겨, 시안과 같은 굵기로 그립니다.
enum FriendIconKind {
  /// 뒤로 '<'.
  back,

  /// 메뉴(가로줄 셋).
  menu,

  /// 보내기(위쪽 화살표).
  send,

  /// 함께 시작(채운 삼각형).
  play,

  /// 함께 달리기(사람 둘).
  people,

  /// 더 보기 '>'.
  chevronRight,

  /// 공지(확성기).
  notice,

  /// 더하기.
  plus,

  /// 나가기.
  leave,

  /// 알림 켜짐(종).
  bell,

  /// 알림 꺼짐(작대기 그어진 종).
  bellOff,

  /// 친구 탭 위쪽 알림(아래가 평평한 종).
  notifications,

  /// 친구 추가(사람 하나와 +).
  personAdd,

  /// 더보기(점 셋).
  more,

  /// 햇반(밥그릇).
  rice,

  /// 날짜(달력).
  calendar,

  /// 목표(깃발).
  flag,

  /// 체크.
  check,

  /// 신고(깃발).
  report,

  /// 차단(작대기 그은 원).
  block,

  /// 닫기(X).
  close,

  /// 시계(팀 기록이 끝난 때의 기록).
  clock,

  /// 찾기(돋보기).
  search,

  /// 친구 삭제(사람 하나와 -).
  personRemove,
}

class FriendIcon extends StatelessWidget {
  const FriendIcon(
    this.kind, {
    super.key,
    this.size = 22,
    this.color,
    this.strokeWidth,
  });

  final FriendIconKind kind;
  final double size;

  /// 선 색. 없으면 주요 글자색입니다.
  final Color? color;

  /// 선 굵기(24칸 기준). 없으면 시안의 굵기(1.5~1.8)를 씁니다.
  final double? strokeWidth;

  /// 시안에서 아이콘마다 쓴 선 굵기.
  double get _defaultStroke => switch (kind) {
    FriendIconKind.back ||
    FriendIconKind.menu ||
    FriendIconKind.notifications ||
    FriendIconKind.personAdd ||
    FriendIconKind.personRemove ||
    FriendIconKind.search ||
    FriendIconKind.more ||
    FriendIconKind.report ||
    FriendIconKind.block ||
    FriendIconKind.close => 1.5,
    FriendIconKind.plus => 1.8,
    FriendIconKind.check => 2.2,
    _ => 1.6,
  };

  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: size,
    child: CustomPaint(
      painter: _FriendIconPainter(
        kind,
        color ?? AppColors.textPrimary,
        strokeWidth ?? _defaultStroke,
      ),
    ),
  );
}

class _FriendIconPainter extends CustomPainter {
  _FriendIconPainter(this.kind, this.color, this.stroke);

  final FriendIconKind kind;
  final Color color;
  final double stroke;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 24, size.height / 24);
    final line = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke;
    final fill = Paint()..color = color;
    final p = Path();
    switch (kind) {
      case FriendIconKind.back:
        p
          ..moveTo(15, 5)
          ..lineTo(8, 12)
          ..lineTo(15, 19);
      case FriendIconKind.menu:
        for (final y in [7.0, 12.0, 17.0]) {
          p
            ..moveTo(4, y)
            ..lineTo(20, y);
        }
      case FriendIconKind.send:
        p
          ..moveTo(12, 19)
          ..lineTo(12, 5)
          ..moveTo(6, 11)
          ..lineTo(12, 5)
          ..lineTo(18, 11);
      case FriendIconKind.play:
        canvas.drawPath(
          Path()
            ..moveTo(8, 5.5)
            ..lineTo(8, 18.5)
            ..lineTo(18.5, 12)
            ..close(),
          fill,
        );
        return;
      case FriendIconKind.people:
        p
          ..addOval(Rect.fromCircle(center: const Offset(9, 8.5), radius: 3.25))
          ..moveTo(3, 19.5)
          ..cubicTo(3.7, 16.4, 6, 14.6, 9, 14.6)
          ..cubicTo(12, 14.6, 14.3, 16.4, 15, 19.5)
          ..moveTo(15.5, 5.6)
          ..arcToPoint(
            const Offset(15.5, 11.4),
            radius: const Radius.circular(3),
          )
          ..moveTo(17.5, 14.9)
          ..cubicTo(19.3, 15.4, 20.5, 16.8, 21, 19.5);
      case FriendIconKind.chevronRight:
        p
          ..moveTo(9.5, 6)
          ..lineTo(15.5, 12)
          ..lineTo(9.5, 18);
      case FriendIconKind.notice:
        p
          ..moveTo(4, 10)
          ..lineTo(4, 14)
          ..lineTo(7, 14)
          ..lineTo(13, 18)
          ..lineTo(13, 6)
          ..lineTo(7, 10)
          ..close()
          ..moveTo(16.5, 9)
          ..arcToPoint(
            const Offset(16.5, 15),
            radius: const Radius.circular(4),
          );
      case FriendIconKind.plus:
        p
          ..moveTo(12, 7)
          ..lineTo(12, 17)
          ..moveTo(7, 12)
          ..lineTo(17, 12);
      case FriendIconKind.leave:
        p
          ..moveTo(14, 4)
          ..lineTo(18, 4)
          ..arcToPoint(const Offset(20, 6), radius: const Radius.circular(2))
          ..lineTo(20, 18)
          ..arcToPoint(const Offset(18, 20), radius: const Radius.circular(2))
          ..lineTo(14, 20)
          ..moveTo(10, 16)
          ..lineTo(6, 12)
          ..lineTo(10, 8)
          ..moveTo(6, 12)
          ..lineTo(16, 12);
      case FriendIconKind.bell || FriendIconKind.bellOff:
        p
          ..moveTo(6, 16)
          ..lineTo(6, 11)
          ..arcToPoint(const Offset(18, 11), radius: const Radius.circular(6))
          ..lineTo(18, 16)
          ..lineTo(19.5, 18)
          ..lineTo(4.5, 18)
          ..close()
          ..moveTo(10, 20.5)
          ..arcToPoint(
            const Offset(14, 20.5),
            radius: const Radius.circular(2),
            clockwise: false,
          );
        if (kind == FriendIconKind.bellOff) {
          p
            ..moveTo(4, 4)
            ..lineTo(20, 20);
        }
      case FriendIconKind.notifications:
        p
          ..moveTo(6.5, 16.5)
          ..lineTo(6.5, 11)
          ..arcToPoint(
            const Offset(17.5, 11),
            radius: const Radius.circular(5.5),
          )
          ..lineTo(17.5, 16.5)
          ..lineTo(19, 18.5)
          ..lineTo(5, 18.5)
          ..close()
          ..moveTo(10, 20.5)
          ..lineTo(14, 20.5);
      case FriendIconKind.more:
        for (final x in [5.5, 12.0, 18.5]) {
          canvas.drawCircle(Offset(x, 12), 1.3, fill);
        }
        return;
      case FriendIconKind.rice:
        p
          ..moveTo(5, 12.5)
          ..cubicTo(5.6, 9, 8.4, 6.75, 12, 6.75)
          ..cubicTo(15.6, 6.75, 18.4, 9, 19, 12.5)
          ..moveTo(3, 12.5)
          ..lineTo(21, 12.5)
          ..moveTo(4, 12.5)
          ..cubicTo(4.3, 16.8, 7.7, 19.75, 12, 19.75)
          ..cubicTo(16.3, 19.75, 19.7, 16.8, 20, 12.5)
          ..moveTo(9, 22)
          ..lineTo(15, 22);
      case FriendIconKind.calendar:
        p
          ..addRRect(
            RRect.fromRectAndRadius(
              const Rect.fromLTWH(4, 5.5, 16, 14.5),
              const Radius.circular(2),
            ),
          )
          ..moveTo(4, 10)
          ..lineTo(20, 10)
          ..moveTo(8.5, 3.5)
          ..lineTo(8.5, 7.5)
          ..moveTo(15.5, 3.5)
          ..lineTo(15.5, 7.5);
      case FriendIconKind.flag:
        p
          ..moveTo(6, 21)
          ..lineTo(6, 4)
          ..moveTo(6, 4.5)
          ..lineTo(17, 4.5)
          ..lineTo(15, 8)
          ..lineTo(17, 11.5)
          ..lineTo(6, 11.5);
      case FriendIconKind.check:
        p
          ..moveTo(5, 12.5)
          ..lineTo(9.5, 17)
          ..lineTo(19, 7.5);
      case FriendIconKind.report:
        p
          ..moveTo(5.5, 20.5)
          ..lineTo(5.5, 4)
          ..moveTo(5.5, 4.5)
          ..lineTo(17.5, 4.5)
          ..lineTo(15.1, 8.75)
          ..lineTo(17.5, 13)
          ..lineTo(5.5, 13);
      case FriendIconKind.block:
        p
          ..addOval(Rect.fromCircle(center: const Offset(12, 12), radius: 8.25))
          ..moveTo(6.2, 6.2)
          ..lineTo(17.8, 17.8);
      case FriendIconKind.search:
        p
          ..addOval(
            Rect.fromCircle(center: const Offset(10.5, 10.5), radius: 6),
          )
          ..moveTo(15, 15)
          ..lineTo(20, 20);
      case FriendIconKind.personRemove:
        p
          ..addOval(Rect.fromCircle(center: const Offset(10, 8.5), radius: 3.5))
          ..moveTo(3.5, 19.5)
          ..cubicTo(4.3, 16.2, 6.8, 14.25, 10, 14.25)
          ..cubicTo(13.2, 14.25, 15.7, 16.2, 16.5, 19.5)
          ..moveTo(16, 10)
          ..lineTo(21, 10);
      case FriendIconKind.clock:
        p
          ..addOval(Rect.fromCircle(center: const Offset(12, 12), radius: 8.25))
          ..moveTo(12, 7.5)
          ..lineTo(12, 12)
          ..lineTo(15, 14);
      case FriendIconKind.close:
        p
          ..moveTo(6, 6)
          ..lineTo(18, 18)
          ..moveTo(18, 6)
          ..lineTo(6, 18);
      case FriendIconKind.personAdd:
        p
          ..addOval(Rect.fromCircle(center: const Offset(10, 8.5), radius: 3.5))
          ..moveTo(3.5, 19.5)
          ..cubicTo(4.3, 16.2, 6.8, 14.25, 10, 14.25)
          ..cubicTo(13.2, 14.25, 15.7, 16.2, 16.5, 19.5)
          ..moveTo(18.5, 7.5)
          ..lineTo(18.5, 12.5)
          ..moveTo(16, 10)
          ..lineTo(21, 10);
    }
    canvas.drawPath(p, line);
  }

  @override
  bool shouldRepaint(_FriendIconPainter old) =>
      old.kind != kind || old.color != color || old.stroke != stroke;
}

/// 시안의 둥근 아이콘 버튼(44×44, 투명 바탕).
class FriendIconButton extends StatelessWidget {
  const FriendIconButton({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.onPressed,
    this.size = 22,
    this.color,
  });

  final FriendIconKind icon;
  final String tooltip;
  final VoidCallback? onPressed;
  final double size;

  /// 선 색. 없으면 주요 글자색입니다.
  final Color? color;

  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: tooltip,
    onPressed: onPressed,
    constraints: const BoxConstraints.tightFor(width: 44, height: 44),
    padding: EdgeInsets.zero,
    icon: FriendIcon(icon, size: size, color: color),
  );
}
