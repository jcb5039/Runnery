import 'package:flutter/material.dart';

import '../../design_system/app_colors.dart';
import '../../design_system/inline_notice.dart';
import '../data/friend_backend.dart' show FriendException;
import '../data/friend_models.dart';
import '../widgets/friend_widgets.dart';

/// 17-16 피드 카드의 '더보기'에서 고르는 일.
enum FeedMenuAction { report, block }

/// 시안의 아래에서 올라오는 창: 위 모서리 28, 위 테두리, 66% 어두운 뒷배경, 손잡이 36×4.
Future<T?> showFriendSheet<T>(BuildContext context, WidgetBuilder builder) =>
    showModalBottomSheet<T>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.sheet,
      barrierColor: const Color(0xA8000000),
      shape: RoundedRectangleBorder(
        side: BorderSide(color: AppColors.borderDefault),
        borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder: builder,
    );

/// [showFriendSheet] 창 안쪽 틀: 손잡이와 시안의 여백(좌우 24, 위 10, 아래 50 중 홈 표시줄 몫은 SafeArea).
class FriendSheetFrame extends StatelessWidget {
  const FriendSheetFrame({super.key, required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) => SafeArea(
    child: Padding(
      padding: const EdgeInsets.fromLTRB(24, 10, 24, 16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Center(
            child: Container(
              width: 36,
              height: 4,
              decoration: BoxDecoration(
                color: AppColors.borderDefault,
                borderRadius: BorderRadius.circular(999),
              ),
            ),
          ),
          ...children,
        ],
      ),
    ),
  );
}

/// 17-16 더보기: 신고하기 · 차단하기.
class FeedMenuSheet extends StatelessWidget {
  const FeedMenuSheet({super.key, required this.person});

  final PublicProfile person;

  @override
  Widget build(BuildContext context) => FriendSheetFrame(
    children: [
      const SizedBox(height: 22),
      Row(
        children: [
          FriendAvatar(initial: person.initial, photo: person.photo),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  person.name,
                  style: const TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w700,
                    height: 1,
                    letterSpacing: -0.255,
                  ),
                ),
                const SizedBox(height: 7),
                Text(
                  '친구',
                  style: TextStyle(
                    fontSize: 12,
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
      const SizedBox(height: 14),
      FriendMenuItem(
        icon: FriendIconKind.report,
        title: '신고하기',
        subtitle: '부적절한 기록이나 행동을 알려 주세요',
        onTap: () => Navigator.pop(context, FeedMenuAction.report),
      ),
      FriendMenuItem(
        icon: FriendIconKind.block,
        title: '차단하기',
        subtitle: '서로의 러닝 기록이 보이지 않게 해요',
        onTap: () => Navigator.pop(context, FeedMenuAction.block),
      ),
      const SizedBox(height: 14),
      FriendSheetButton(
        label: '닫기',
        height: 56,
        onPressed: () => Navigator.pop(context),
      ),
    ],
  );
}

/// 더보기 창의 한 줄(높이 68, 위 구분선, 아이콘 · 제목과 설명 · '>').
class FriendMenuItem extends StatelessWidget {
  const FriendMenuItem({
    super.key,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  final FriendIconKind icon;
  final String title, subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => InkWell(
    onTap: onTap,
    child: Container(
      constraints: const BoxConstraints(minHeight: 68),
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: AppColors.divider)),
      ),
      child: Row(
        children: [
          FriendIcon(icon),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                    height: 1,
                    letterSpacing: -0.19,
                  ),
                ),
                const SizedBox(height: 7),
                Text(
                  subtitle,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w500,
                    height: 1.3,
                    color: AppColors.textTertiary,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 14),
          FriendIcon(
            FriendIconKind.chevronRight,
            size: 18,
            color: AppColors.textTertiary,
            strokeWidth: 1.5,
          ),
        ],
      ),
    ),
  );
}

/// 17-18 차단 확인. 차단하기를 누르면 true를 돌려줍니다.
class BlockConfirmSheet extends StatelessWidget {
  const BlockConfirmSheet({super.key, required this.person});

  final PublicProfile person;

  @override
  Widget build(BuildContext context) => FriendSheetFrame(
    children: [
      const SizedBox(height: 26),
      Text(
        '${person.name} 님을 차단할까요?',
        style: const TextStyle(
          fontSize: 22,
          fontWeight: FontWeight.w700,
          height: 1.3,
          letterSpacing: -0.44,
        ),
      ),
      const SizedBox(height: 16),
      for (final (i, line) in const [
        '서로의 러닝 기록과 피드가 보이지 않아요',
        '함께 달리기와 크루 초대를 받지 않아요',
        '차단해도 상대에게 알림은 가지 않아요',
      ].indexed) ...[
        if (i > 0) const SizedBox(height: 8),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 5,
              height: 5,
              margin: const EdgeInsets.only(top: 9),
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: AppColors.textSecondary,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                line,
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w400,
                  height: 1.5,
                  letterSpacing: -0.15,
                  color: AppColors.textSecondary,
                ),
              ),
            ),
          ],
        ),
      ],
      const SizedBox(height: 14),
      Text(
        '차단은 내 친구 화면에서 언제든 풀 수 있어요.',
        style: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w500,
          height: 1.45,
          color: AppColors.textTertiary,
        ),
      ),
      const SizedBox(height: 22),
      FriendSheetButton(
        label: '차단하기',
        filled: true,
        height: 56,
        onPressed: () => Navigator.pop(context, true),
      ),
      const SizedBox(height: 10),
      FriendSheetButton(
        label: '취소',
        height: 56,
        onPressed: () => Navigator.pop(context, false),
      ),
    ],
  );
}

/// 17-17 신고하기: 사유 하나와 내용(300자까지). 신고하기를 누르면 [onSubmit]을 부르고,
/// 성공하면 같은 화면이 17-17-1 '신고가 접수됐어요'로 바뀝니다.
/// 닫으면 false, 접수 화면에서 '○○ 님 차단하기'를 누르면 true를 돌려줍니다(차단 확인 창을 이어서 엶).
class ReportPage extends StatefulWidget {
  const ReportPage({super.key, required this.person, required this.onSubmit});

  final PublicProfile person;
  final Future<void> Function(ReportReason reason, String detail) onSubmit;

  @override
  State<ReportPage> createState() => _ReportPageState();
}

class _ReportPageState extends State<ReportPage> {
  ReportReason? _reason;
  final _detail = TextEditingController();
  bool _sending = false;
  bool _done = false;

  /// 보내지 못한 이유. 신고하기 버튼 바로 위에 빨간 글씨로 보여 줍니다.
  String? _error;

  @override
  void dispose() {
    _detail.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final reason = _reason;
    if (reason == null || _sending) return;
    setState(() {
      _sending = true;
      _error = null;
    });
    try {
      await widget.onSubmit(reason, _detail.text);
      if (!mounted) return;
      FocusScope.of(context).unfocus();
      setState(() => _done = true);
    } on Exception catch (e) {
      if (mounted) {
        setState(() {
          _sending = false;
          _error = e is FriendException ? e.message : '신고하지 못했어요. 다시 시도해주세요';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: AppColors.background,
    body: SafeArea(child: _done ? _reported() : _form()),
  );

  Widget _form() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      // 시안: 왼쪽 X, 가운데 제목.
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12),
        child: SizedBox(
          height: 52,
          child: Row(
            children: [
              FriendIconButton(
                icon: FriendIconKind.close,
                tooltip: '닫기',
                onPressed: () => Navigator.pop(context, false),
              ),
              const Expanded(
                child: Text(
                  '신고하기',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                    letterSpacing: -0.24,
                  ),
                ),
              ),
              const SizedBox(width: 44),
            ],
          ),
        ),
      ),
      Expanded(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(24, 16, 24, 24),
          children: [
            Row(
              children: [
                FriendAvatar(
                  initial: widget.person.initial,
                  photo: widget.person.photo,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${widget.person.name} 님을 신고해요',
                        style: const TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w700,
                          height: 1,
                          letterSpacing: -0.255,
                        ),
                      ),
                      const SizedBox(height: 7),
                      Text(
                        '신고한 사실은 상대에게 알려지지 않아요',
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
            const SizedBox(height: 32),
            const FriendSectionHeader(title: '신고 사유', meta: '하나를 골라 주세요'),
            const SizedBox(height: 6),
            for (final reason in ReportReason.values) _reasonRow(reason),
            const SizedBox(height: 30),
            const FriendSectionHeader(title: '신고 내용', meta: '300자까지'),
            const SizedBox(height: 14),
            SizedBox(
              height: 132,
              child: TextField(
                controller: _detail,
                maxLength: FriendReport.maxDetail,
                expands: true,
                maxLines: null,
                textAlignVertical: TextAlignVertical.top,
                style: const TextStyle(
                  fontSize: 15,
                  height: 1.5,
                  letterSpacing: -0.15,
                ),
                decoration: InputDecoration(
                  hintText: '어떤 일이 있었는지 적어 주세요. 날짜나 상황을 함께 적으면 더 빨리 확인할 수 있어요.',
                  hintMaxLines: 3,
                  hintStyle: TextStyle(color: AppColors.textTertiary),
                  // 글자 수는 섹션 제목의 '300자까지'로 알려서 칸 아래 숫자는 숨깁니다.
                  counterText: '',
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 14,
                  ),
                  border: _inputBorder(),
                  enabledBorder: _inputBorder(),
                  focusedBorder: _inputBorder(AppColors.textPrimary),
                ),
              ),
            ),
          ],
        ),
      ),
      // 아래에 붙은 신고하기 버튼(높이 60). 사유를 고르기 전에는 흐리게 막습니다.
      Padding(
        padding: const EdgeInsets.fromLTRB(24, 12, 24, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            InlineNotice(_error, textAlign: TextAlign.center),
            if (_error != null) const SizedBox(height: 8),
            FilledButton(
              onPressed: _reason == null || _sending ? null : _submit,
              style: FilledButton.styleFrom(
                minimumSize: const Size.fromHeight(60),
                backgroundColor: AppColors.textPrimary,
                foregroundColor: AppColors.background,
                disabledBackgroundColor: AppColors.divider,
                disabledForegroundColor: AppColors.textTertiary,
                shape: const StadiumBorder(),
                textStyle: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  letterSpacing: -0.19,
                ),
              ),
              child: Text(_sending ? '보내는 중…' : '신고하기'),
            ),
          ],
        ),
      ),
    ],
  );

  OutlineInputBorder _inputBorder([Color? color]) => OutlineInputBorder(
    borderRadius: BorderRadius.circular(16),
    borderSide: BorderSide(color: color ?? AppColors.borderControl),
  );

  /// 사유 한 줄(높이 52, 아래 구분선). 고른 줄은 굵은 흰 테두리 원, 아니면 얇은 원.
  Widget _reasonRow(ReportReason reason) {
    final on = _reason == reason;
    return Semantics(
      inMutuallyExclusiveGroup: true,
      checked: on,
      button: true,
      label: reason.label,
      excludeSemantics: true,
      child: InkWell(
        onTap: () => setState(() => _reason = reason),
        child: Container(
          constraints: const BoxConstraints(minHeight: 52),
          decoration: BoxDecoration(
            border: Border(bottom: BorderSide(color: AppColors.divider)),
          ),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  reason.label,
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w500,
                    height: 1.3,
                    letterSpacing: -0.15,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Container(
                width: 22,
                height: 22,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: on
                      ? Border.all(color: AppColors.textPrimary, width: 7)
                      : Border.all(color: AppColors.borderControl, width: 1.5),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// 17-17-1 신고 완료: 가운데 체크 원과 안내, 아래 확인 · 차단하기.
  Widget _reported() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Expanded(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(32, 0, 32, 100),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Container(
                width: 72,
                height: 72,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(color: AppColors.textPrimary, width: 1.5),
                ),
                child: const FriendIcon(
                  FriendIconKind.check,
                  size: 32,
                  strokeWidth: 1.8,
                ),
              ),
              const SizedBox(height: 24),
              const Text(
                '신고가 접수됐어요',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.w700,
                  height: 1.3,
                  letterSpacing: -0.44,
                ),
              ),
              const SizedBox(height: 10),
              Text(
                '보내 주신 내용을 확인할게요.\n신고한 사실은 상대에게 알려지지 않아요.',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w400,
                  height: 1.5,
                  letterSpacing: -0.15,
                  color: AppColors.textSecondary,
                ),
              ),
            ],
          ),
        ),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(24, 0, 24, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            FriendSheetButton(
              label: '확인',
              filled: true,
              height: 56,
              onPressed: () => Navigator.pop(context, false),
            ),
            const SizedBox(height: 10),
            FriendSheetButton(
              label: '${widget.person.name} 님 차단하기',
              height: 56,
              onPressed: () => Navigator.pop(context, true),
            ),
          ],
        ),
      ),
    ],
  );
}
