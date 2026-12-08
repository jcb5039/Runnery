import 'package:flutter/widgets.dart';

import 'app_motion.dart';

/// 탭을 바꿨을 때 새 내용이 스르륵 나타나게 합니다(2026-12-08 사용자 결정).
/// 처음 만들어질 때와, [shown]이 false에서 true로 바뀔 때마다 [AppMotion.tabFade] 동안 나타납니다.
/// 다 나타난 뒤에는 그리는 비용이 더 들지 않습니다.
class FadeIn extends StatefulWidget {
  const FadeIn({super.key, this.shown = true, required this.child});

  /// 지금 보이는 내용인지. 숨기는 일은 부르는 쪽(Offstage 등)이 합니다.
  final bool shown;
  final Widget child;

  @override
  State<FadeIn> createState() => _FadeInState();
}

class _FadeInState extends State<FadeIn> with SingleTickerProviderStateMixin {
  late final _controller = AnimationController(
    vsync: this,
    duration: AppMotion.tabFade,
  );
  late final _opacity = CurvedAnimation(
    parent: _controller,
    curve: Curves.easeOut,
  );

  @override
  void initState() {
    super.initState();
    if (widget.shown) _controller.forward();
  }

  @override
  void didUpdateWidget(FadeIn old) {
    super.didUpdateWidget(old);
    if (widget.shown && !old.shown) _controller.forward(from: 0);
  }

  @override
  void dispose() {
    _opacity.dispose();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      FadeTransition(opacity: _opacity, child: widget.child);
}
