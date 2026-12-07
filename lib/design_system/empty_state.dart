import 'package:flutter/material.dart';

import 'app_colors.dart';
import 'app_text_styles.dart';

/// 빈 화면 안내(시안 27-1~27-8): 그림, 제목(19, 700), 설명(14), 할 일 버튼.
/// 러닝을 시작하는 버튼은 주황, 친구 추가처럼 다른 버튼은 흰(라이트 모드는 검정) 버튼입니다.
class EmptyState extends StatelessWidget {
  const EmptyState({
    super.key,
    required this.icon,
    required this.title,
    required this.body,
    this.actionLabel,
    this.actionIcon,
    this.onAction,
    this.orange = false,
  });

  final IconData icon;
  final String title, body;
  final String? actionLabel;
  final IconData? actionIcon;
  final VoidCallback? onAction;

  /// 주황 버튼(러닝 시작).
  final bool orange;

  @override
  Widget build(BuildContext context) => Semantics(
    container: true,
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 64,
          height: 64,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            border: Border.all(color: AppColors.borderDefault),
          ),
          child: Icon(icon, size: 28, color: AppColors.textSecondary),
        ),
        const SizedBox(height: 22),
        Text(
          title,
          textAlign: TextAlign.center,
          style: TextStyle(
            fontFamily: AppTextStyles.bodyFontFamily,
            fontSize: 19,
            height: 1.4,
            letterSpacing: -0.38,
            fontWeight: FontWeight.w700,
            color: AppColors.textPrimary,
          ),
        ),
        const SizedBox(height: 8),
        Text(
          body,
          textAlign: TextAlign.center,
          style: TextStyle(
            fontFamily: AppTextStyles.bodyFontFamily,
            fontSize: 14,
            height: 1.55,
            letterSpacing: -0.14,
            color: AppColors.textSecondary,
          ),
        ),
        if (actionLabel != null && onAction != null) ...[
          const SizedBox(height: 24),
          SizedBox(
            width: double.infinity,
            height: 56,
            child: TextButton(
              onPressed: onAction,
              style: TextButton.styleFrom(
                shape: const StadiumBorder(),
                backgroundColor: orange
                    ? AppColors.primary
                    : AppColors.textPrimary,
                foregroundColor: orange
                    ? const Color(0xFF0B0B0B)
                    : AppColors.background,
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  if (actionIcon != null) ...[
                    Icon(actionIcon, size: 18),
                    const SizedBox(width: 8),
                  ],
                  Text(
                    actionLabel!,
                    style: TextStyle(
                      fontFamily: AppTextStyles.bodyFontFamily,
                      fontSize: orange ? 17 : 16,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ],
    ),
  );
}
