import 'package:flutter/material.dart';

import '../../design_system/app_colors.dart';
import '../../design_system/app_radius.dart';
import '../../profile/setting/profile_setting.dart';

/// 팀장 필독 안내를 어디서 띄우는지.
enum CrewLeadNoticeKind {
  /// 크루 대기실(모집을 만든 팀장).
  lobby,

  /// 러닝 결과 화면('팀 끝내기'를 맡았고 아직 달리는 크루원이 있을 때).
  result,
}

/// 팀장에게 '팀 끝내기'를 눌러야 크루 기록이 저장된다고 알리는 하얀 종이 창(2026-12-08 시안 A안).
/// 맨 위 빨간 '필독!', 오른쪽 위 '다시 표시하지 않음', 아래 '확인했어요'.
class CrewLeadNotice {
  CrewLeadNotice._();

  /// main()에서 켭니다. 위젯 테스트에서는 꺼져 있어 기존 화면 테스트에 창이 끼어들지 않습니다.
  static bool enabled = false;

  /// '다시 표시하지 않음'을 고르지 않았으면 창을 띄웁니다. 대기실과 결과 화면은 따로 기억합니다.
  static Future<void> show(
    BuildContext context,
    CrewLeadNoticeKind kind, {
    ProfileSettings? settings,
  }) async {
    if (!enabled) return;
    final s = settings ?? ProfileSettings.instance;
    final hidden = kind == CrewLeadNoticeKind.lobby
        ? s.crewLobbyNoticeHidden
        : s.crewResultNoticeHidden;
    if (hidden) return;
    final hide = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      barrierColor: AppColors.light.scrim,
      builder: (context) => _CrewLeadNoticeDialog(kind: kind),
    );
    if (hide != true) return;
    s.update(() {
      if (kind == CrewLeadNoticeKind.lobby) {
        s.crewLobbyNoticeHidden = true;
      } else {
        s.crewResultNoticeHidden = true;
      }
    });
  }
}

class _CrewLeadNoticeDialog extends StatefulWidget {
  const _CrewLeadNoticeDialog({required this.kind});

  final CrewLeadNoticeKind kind;

  @override
  State<_CrewLeadNoticeDialog> createState() => _CrewLeadNoticeDialogState();
}

class _CrewLeadNoticeDialogState extends State<_CrewLeadNoticeDialog> {
  bool _hide = false;

  @override
  Widget build(BuildContext context) {
    // 종이는 화면 모드와 상관없이 늘 하얀 바탕입니다.
    final paper = AppColors.light;
    final red = paper.error;
    final lobby = widget.kind == CrewLeadNoticeKind.lobby;
    final body = TextStyle(
      fontSize: 15,
      fontWeight: FontWeight.w500,
      height: 1.55,
      color: paper.textSecondary,
    );
    final strong = TextStyle(
      fontWeight: FontWeight.w700,
      color: paper.textPrimary,
    );
    return Dialog(
      backgroundColor: paper.background,
      surfaceTintColor: Colors.transparent,
      insetPadding: const EdgeInsets.symmetric(horizontal: 24),
      shape: const RoundedRectangleBorder(borderRadius: AppRadius.paperBorder),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(24, 14, 24, 22),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Align(
              alignment: Alignment.centerRight,
              child: Transform.translate(
                offset: const Offset(10, 0),
                child: _HideToggle(
                  value: _hide,
                  onChanged: () => setState(() => _hide = !_hide),
                ),
              ),
            ),
            Text(
              '필독!',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 40,
                fontWeight: FontWeight.w900,
                height: 1,
                letterSpacing: -1,
                color: red,
              ),
            ),
            Container(
              height: 2,
              margin: const EdgeInsets.only(top: 14, bottom: 18),
              color: red,
            ),
            Text(
              lobby
                  ? "러닝이 끝나면 꼭\n'팀 끝내기'를 눌러 주세요"
                  : "크루원이 모두 러닝을 끝내면\n'팀 끝내기'를 눌러 주세요",
              style: TextStyle(
                fontSize: 21,
                fontWeight: FontWeight.w800,
                height: 1.35,
                letterSpacing: -0.4,
                color: paper.textPrimary,
              ),
            ),
            const SizedBox(height: 12),
            Text.rich(
              TextSpan(
                style: body,
                children: lobby
                    ? [
                        // 2026-12-08 사용자 결정(B안): 실제 동작대로. 모두 끝내면 저절로 정리돼요.
                        const TextSpan(text: "팀장이 '팀 끝내기'를 눌러야 "),
                        TextSpan(text: '크루 기록이 바로 저장돼요.', style: strong),
                        const TextSpan(
                          text: ' 누르지 않으면 크루원이 모두 끝낼 때까지 기록이 정리되지 않아요.',
                        ),
                      ]
                    : [
                        const TextSpan(text: '팀장이 팀 끝내기를 눌러야 오늘 함께 달린 '),
                        TextSpan(text: '크루 기록이 저장돼요.', style: strong),
                        const TextSpan(
                          text: ' 아직 달리는 크루원이 있으면 모두 끝낸 뒤에 눌러 주세요.',
                        ),
                      ],
              ),
            ),
            if (lobby) ...[
              const SizedBox(height: 20),
              _Step(number: 1, text: '다 달리면 러닝 종료', palette: paper),
              const SizedBox(height: 12),
              _Step(number: 2, text: "결과 화면에서 '팀 끝내기' 누르기", palette: paper),
              const SizedBox(height: 12),
              _Step(
                number: 3,
                text: '크루 기록 저장 완료',
                palette: paper,
                filled: true,
              ),
            ],
            const SizedBox(height: 26),
            FilledButton(
              onPressed: () => Navigator.pop(context, _hide),
              style: FilledButton.styleFrom(
                minimumSize: const Size.fromHeight(54),
                backgroundColor: paper.textPrimary,
                foregroundColor: paper.onInverse,
                shape: const StadiumBorder(),
                textStyle: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                ),
              ),
              child: const Text('확인했어요'),
            ),
          ],
        ),
      ),
    );
  }
}

/// 오른쪽 위 '다시 표시하지 않음'. 고르면 동그라미가 주황 체크로 바뀝니다.
class _HideToggle extends StatelessWidget {
  const _HideToggle({required this.value, required this.onChanged});

  final bool value;
  final VoidCallback onChanged;

  @override
  Widget build(BuildContext context) {
    final paper = AppColors.light;
    return Semantics(
      button: true,
      checked: value,
      child: InkWell(
        onTap: onChanged,
        borderRadius: AppRadius.pillBorder,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 44),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 18,
                  height: 18,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: value ? AppColors.primary : paper.background,
                    border: value
                        ? null
                        : Border.all(color: paper.borderDefault, width: 1.5),
                  ),
                  child: value
                      ? const Icon(
                          Icons.check_rounded,
                          size: 13,
                          color: Color(0xFF0B0B0B),
                        )
                      : null,
                ),
                const SizedBox(width: 6),
                Text(
                  '다시 표시하지 않음',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: paper.textTertiary,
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

/// 대기실 안내의 순서 한 줄(번호 동그라미 + 글).
class _Step extends StatelessWidget {
  const _Step({
    required this.number,
    required this.text,
    required this.palette,
    this.filled = false,
  });

  final int number;
  final String text;
  final AppPalette palette;
  final bool filled;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Container(
        width: 26,
        height: 26,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: filled ? palette.textPrimary : null,
          border: filled
              ? null
              : Border.all(color: palette.borderDefault, width: 1.5),
        ),
        child: Text(
          '$number',
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w700,
            color: filled ? palette.onInverse : palette.textPrimary,
          ),
        ),
      ),
      const SizedBox(width: 12),
      Expanded(
        child: Text(
          text,
          style: TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w600,
            color: palette.textPrimary,
          ),
        ),
      ),
    ],
  );
}
