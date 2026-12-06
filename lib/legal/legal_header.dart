import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../design_system/app_colors.dart';
import '../design_system/app_text_styles.dart';

/// 약관·동의 화면의 위쪽 줄(시안 25-4~25-6): 높이 52, 왼쪽 뒤로(또는 닫기) 44, 가운데 제목.
class LegalHeader extends StatelessWidget {
  const LegalHeader({super.key, this.title = '', this.close = false});

  final String title;

  /// true 면 뒤로(<) 대신 닫기(×). 시안 25-5 상세는 닫기입니다.
  final bool close;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: 52,
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: Row(
        children: [
          SizedBox(
            width: 44,
            height: 44,
            child: IconButton(
              padding: EdgeInsets.zero,
              tooltip: close ? '닫기' : '뒤로',
              icon: Icon(
                close ? Icons.close : Icons.arrow_back_ios_new,
                size: close ? 22 : 18,
                color: AppColors.textPrimary,
              ),
              onPressed: () => Navigator.maybePop(context),
            ),
          ),
          Expanded(
            child: Semantics(
              header: true,
              child: Text(
                title,
                textAlign: TextAlign.center,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontFamily: AppTextStyles.bodyFontFamily,
                  fontWeight: FontWeight.w600,
                  fontSize: 16,
                  height: 1,
                  letterSpacing: -0.24,
                  color: AppColors.textPrimary,
                ),
              ),
            ),
          ),
          const SizedBox(width: 44),
        ],
      ),
    ),
  );
}

/// 화면 아래 주요 버튼(시안): 높이 56, 둥근 끝, 700 16. 누를 수 없으면 divider 바탕·borderControl 글자.
class LegalPrimaryButton extends StatelessWidget {
  const LegalPrimaryButton({super.key, required this.label, this.onPressed});
  final String label;
  final VoidCallback? onPressed;
  @override
  Widget build(BuildContext context) => SizedBox(
    height: 56,
    width: double.infinity,
    child: TextButton(
      onPressed: onPressed,
      style: TextButton.styleFrom(
        shape: const StadiumBorder(),
        backgroundColor: AppColors.textPrimary,
        foregroundColor: AppColors.background,
        disabledBackgroundColor: AppColors.divider,
        disabledForegroundColor: AppColors.borderControl,
        textStyle: TextStyle(
          fontFamily: AppTextStyles.bodyFontFamily,
          fontWeight: FontWeight.w700,
          fontSize: 16,
          height: 1,
          letterSpacing: -0.19,
        ),
      ),
      child: Text(label),
    ),
  );
}

/// 아래 버튼 칸의 바닥 여백. 시안은 34(아이폰 홈 표시줄 높이)이고, 홈 표시줄이 없는 기기는 16.
double legalBottomInset(BuildContext context) =>
    math.max(MediaQuery.paddingOf(context).bottom, 16);
