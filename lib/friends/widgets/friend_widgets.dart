import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../../design_system/app_colors.dart';
import '../../design_system/app_component_metrics.dart';
import '../../design_system/app_radius.dart';
import '../data/friend_models.dart';
import 'friend_icons.dart';

export 'friend_icons.dart';

/// 얼굴 동그라미 바탕에 까는 작은 프로필 사진([PublicProfile.photo]). 사진이 없으면 null이라 첫 글자를 그대로 보여 줍니다.
/// [FriendAvatar]를 못 쓰는 곳(고른 색 테두리처럼 모양이 다른 동그라미)도 이것으로 사진을 깝니다.
DecorationImage? avatarPhoto(Uint8List? photo) => photo == null
    ? null
    : DecorationImage(
        image: MemoryImage(photo),
        fit: BoxFit.cover,
        // 깨진 사진이 와도 오류 없이 빈 동그라미로 둡니다.
        onError: (_, _) {},
      );

/// 프로필 사진(없으면 이름 첫 글자)을 담은 동그라미.
class FriendAvatar extends StatelessWidget {
  const FriendAvatar({
    super.key,
    required this.initial,
    this.photo,
    this.size = 40,
    this.borderColor,
    this.textColor,
  });

  final String initial;

  /// 작은 프로필 사진([PublicProfile.photo]). 없으면 [initial]을 보여 줍니다.
  final Uint8List? photo;
  final double size;

  /// 테두리 색. 없으면 기본 회색이고, 나를 표시할 때 주황을 씁니다.
  final Color? borderColor;

  /// 글자 색. 흰 바탕 위에 놓을 때 바꿉니다.
  final Color? textColor;

  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    alignment: Alignment.center,
    decoration: BoxDecoration(
      shape: BoxShape.circle,
      // 시안: 바탕색 원에 회색 테두리(겹쳐 놓아도 뒤가 비치지 않게).
      color: AppColors.background,
      border: Border.all(color: borderColor ?? AppColors.borderControl),
      image: avatarPhoto(photo),
    ),
    child: photo != null
        ? null
        : Text(
            initial,
            style: TextStyle(
              fontSize: size * 0.375,
              fontWeight: FontWeight.w700,
              color: textColor,
            ),
          ),
  );
}

/// 친구 한 사람의 줄: 아바타, 닉네임, (있으면) 아래 글자, 오른쪽 버튼.
class FriendRow extends StatelessWidget {
  const FriendRow({
    super.key,
    required this.person,
    this.trailing,
    this.divider = true,
    this.onTap,
    this.tapLabel,
    this.subtitle,
  });

  final PublicProfile person;
  final Widget? trailing;

  /// 닉네임 아래 글자(알 수도 있는 사람은 'OO 크루원'). 없으면 닉네임 한 줄만 보여 줍니다.
  final String? subtitle;

  /// 얼굴·닉네임 부분을 눌렀을 때(내 친구 목록에서는 친구 달력). 없으면 누를 수 없습니다.
  final VoidCallback? onTap;

  /// [onTap]이 있을 때 화면 읽기 프로그램이 읽어 주는 이름.
  final String? tapLabel;

  /// 위에 구분선을 그을지. 목록의 첫 줄은 긋지 않습니다.
  final bool divider;

  @override
  Widget build(BuildContext context) => Container(
    constraints: const BoxConstraints(minHeight: 64),
    padding: const EdgeInsets.symmetric(vertical: 12),
    decoration: BoxDecoration(
      border: Border(
        top: BorderSide(
          color: divider ? AppColors.divider : Colors.transparent,
        ),
      ),
    ),
    child: Row(
      children: [
        Expanded(child: _person()),
        if (trailing case final trailing?) ...[
          const SizedBox(width: 12),
          trailing,
        ],
      ],
    ),
  );

  Widget _person() {
    final content = Row(
      children: [
        FriendAvatar(initial: person.initial, photo: person.photo),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                person.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                ),
              ),
              if (subtitle case final subtitle?) ...[
                const SizedBox(height: 6),
                Text(
                  subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                    color: AppColors.textTertiary,
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    );
    final tap = onTap;
    if (tap == null) return content;
    return Semantics(
      button: true,
      label: tapLabel,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: tap,
        child: content,
      ),
    );
  }
}

/// 이름 옆 작은 표시('나', '달성'). [filled]면 흰 바탕, [muted]면 흐린 회색입니다.
class FriendChip extends StatelessWidget {
  const FriendChip({
    super.key,
    required this.label,
    this.filled = false,
    this.muted = false,
    this.icon,
  });

  final String label;
  final bool filled, muted;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final color = filled
        ? AppColors.background
        : muted
        ? AppColors.textTertiary
        : AppColors.textPrimary;
    return Container(
      height: 22,
      padding: const EdgeInsets.symmetric(horizontal: 8),
      decoration: BoxDecoration(
        color: filled ? AppColors.textPrimary : Colors.transparent,
        borderRadius: AppRadius.pillBorder,
        border: Border.all(
          color: filled
              ? AppColors.textPrimary
              : muted
              ? AppColors.divider
              : AppColors.borderDefault,
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon case final icon?) ...[
            Icon(icon, size: 12, color: color),
            const SizedBox(width: 4),
          ],
          Text(
            label,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              color: color,
            ),
          ),
        ],
      ),
    );
  }
}

/// 가는 진행 막대. [fraction]은 0~1이고 넘치면 1로 그립니다.
class FriendProgressBar extends StatelessWidget {
  const FriendProgressBar({
    super.key,
    required this.fraction,
    required this.color,
    this.height = 4,
  });

  final double fraction;
  final Color color;
  final double height;

  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: AppRadius.pillBorder,
    child: SizedBox(
      height: height,
      child: Stack(
        fit: StackFit.expand,
        children: [
          ColoredBox(color: AppColors.divider),
          FractionallySizedBox(
            alignment: Alignment.centerLeft,
            widthFactor: fraction.clamp(0.0, 1.0),
            child: ColoredBox(color: color),
          ),
        ],
      ),
    ),
  );
}

/// 섹션 제목 줄: 제목, 가로선, 오른쪽 작은 설명.
class FriendSectionHeader extends StatelessWidget {
  const FriendSectionHeader({super.key, required this.title, this.meta});

  final String title;
  final String? meta;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Text(
        title,
        style: const TextStyle(
          fontSize: 15,
          fontWeight: FontWeight.w700,
          letterSpacing: -0.225,
        ),
      ),
      const SizedBox(width: 12),
      Expanded(
        child: Divider(height: 1, thickness: 1, color: AppColors.borderDefault),
      ),
      if (meta case final meta?) ...[
        const SizedBox(width: 12),
        Text(
          meta,
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w500,
            color: AppColors.textTertiary,
          ),
        ),
      ],
    ],
  );
}

/// 줄 오른쪽의 작은 둥근 버튼. [filled]면 흰 바탕, 아니면 테두리만 있습니다.
class FriendPillButton extends StatelessWidget {
  const FriendPillButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.filled = true,
    this.semanticLabel,
    this.fillColor,
    this.textColor,
  });

  final String label;
  final VoidCallback? onPressed;
  final bool filled;
  final String? semanticLabel;

  /// [filled] 버튼의 바탕·글자 색. 없으면 기본(검정·흰, 다크는 반대)입니다.
  final Color? fillColor, textColor;

  @override
  Widget build(BuildContext context) {
    final style = filled
        ? FilledButton.styleFrom(
            backgroundColor: fillColor ?? AppColors.textPrimary,
            foregroundColor: textColor ?? AppColors.background,
            disabledBackgroundColor: AppColors.borderDefault,
          )
        : OutlinedButton.styleFrom(
            foregroundColor: AppColors.textPrimary,
            side: BorderSide(color: AppColors.borderDefault),
          );
    final sized = style.copyWith(
      minimumSize: const WidgetStatePropertyAll(Size(0, 36)),
      fixedSize: const WidgetStatePropertyAll(Size.fromHeight(36)),
      padding: const WidgetStatePropertyAll(
        EdgeInsets.symmetric(horizontal: 14),
      ),
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      shape: const WidgetStatePropertyAll(
        RoundedRectangleBorder(borderRadius: AppRadius.pillBorder),
      ),
      textStyle: const WidgetStatePropertyAll(
        TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
      ),
    );
    final text = Text(label);
    return Semantics(
      label: semanticLabel,
      excludeSemantics: semanticLabel != null,
      button: true,
      child: filled
          ? FilledButton(onPressed: onPressed, style: sized, child: text)
          : OutlinedButton(onPressed: onPressed, style: sized, child: text),
    );
  }
}

/// 바텀 시트 아래쪽의 큰 버튼. [filled]면 흰 바탕, 아니면 테두리만 있습니다.
class FriendSheetButton extends StatelessWidget {
  const FriendSheetButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.filled = false,
    this.height = AppComponentMetrics.whiteButtonMediumHeight,
    this.fontSize = 16,
  });

  final String label;
  final VoidCallback? onPressed;
  final bool filled;
  final double height;

  /// 글자 크기. 받은 요청 카드의 작은 버튼은 시안대로 15입니다.
  final double fontSize;

  @override
  Widget build(BuildContext context) {
    final size = Size.fromHeight(height);
    const shape = RoundedRectangleBorder(borderRadius: AppRadius.pillBorder);
    final textStyle = TextStyle(
      fontSize: fontSize,
      fontWeight: FontWeight.w700,
    );
    return filled
        ? FilledButton(
            onPressed: onPressed,
            style: FilledButton.styleFrom(
              minimumSize: size,
              backgroundColor: AppColors.textPrimary,
              foregroundColor: AppColors.background,
              shape: shape,
              textStyle: textStyle,
            ),
            child: Text(label),
          )
        : OutlinedButton(
            onPressed: onPressed,
            style: OutlinedButton.styleFrom(
              minimumSize: size,
              foregroundColor: AppColors.textPrimary,
              side: BorderSide(color: AppColors.borderDefault),
              shape: shape,
              textStyle: textStyle,
            ),
            child: Text(label),
          );
  }
}

/// 친구 고르기 칩: 고르면 주황 바탕에 검정 글자·체크(2026-12-05 사용자 결정). 함께 달리기 약속과 크루 초대가 같이 씁니다.
class FriendChoice extends StatelessWidget {
  const FriendChoice({
    super.key,
    required this.person,
    required this.selected,
    required this.onTap,
  });

  final PublicProfile person;
  final bool selected;
  final VoidCallback onTap;

  /// 주황 위 글자·기호는 두 모드 모두 검정(디자인 가이드).
  static const _onPrimary = Color(0xFF0B0B0B);

  @override
  Widget build(BuildContext context) => Semantics(
    selected: selected,
    button: true,
    child: Material(
      color: selected ? AppColors.primary : Colors.transparent,
      shape: StadiumBorder(
        side: BorderSide(
          color: selected ? AppColors.primary : AppColors.borderDefault,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Container(
          height: 40,
          padding: EdgeInsets.fromLTRB(5, 0, selected ? 12 : 14, 0),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              FriendAvatar(
                initial: person.initial,
                photo: person.photo,
                size: 28,
                borderColor: selected ? _onPrimary : null,
                textColor: selected ? _onPrimary : null,
              ),
              const SizedBox(width: 8),
              Text(
                person.name,
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                  color: selected ? _onPrimary : AppColors.textSecondary,
                ),
              ),
              if (selected) ...[
                const SizedBox(width: 4),
                const Icon(Icons.check, size: 16, color: _onPrimary),
              ],
            ],
          ),
        ),
      ),
    ),
  );
}

/// 친구 화면들의 위쪽 막대: 뒤로 가기, 가운데 제목, 오른쪽 버튼.
AppBar friendAppBar(
  BuildContext context,
  String title, {
  List<Widget>? actions,
  Widget? titleWidget,
  String backTooltip = '뒤로',
}) => AppBar(
  // 시안: 높이 53, 아래 구분선, 얇은 '<' 아이콘(44×44), 제목 16 굵게.
  toolbarHeight: 53,
  backgroundColor: AppColors.background,
  surfaceTintColor: Colors.transparent,
  scrolledUnderElevation: 0,
  shape: Border(bottom: BorderSide(color: AppColors.divider)),
  leadingWidth: 56,
  leading: Padding(
    padding: const EdgeInsets.only(left: 12),
    child: FriendIconButton(
      icon: FriendIconKind.back,
      tooltip: backTooltip,
      onPressed: () => Navigator.pop(context),
    ),
  ),
  title:
      titleWidget ??
      Text(
        title,
        style: const TextStyle(
          fontSize: 16,
          fontWeight: FontWeight.w700,
          letterSpacing: -0.24,
          height: 1,
        ),
      ),
  centerTitle: true,
  actions: [...?actions, const SizedBox(width: 12)],
);
