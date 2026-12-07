import 'package:flutter/material.dart';

import '../../design_system/app_colors.dart';
import '../../design_system/app_text_styles.dart';
import '../../legal/legal_header.dart';

/// 시안 28-1 회원가입 완료. 가입을 마치고 처음 홈에 들어올 때 한 번 보여 줍니다.
/// '시작하기'를 누르면 닫히고, 이어서 위치정보 사용 안내(25-1)가 나옵니다.
class SignUpDonePage extends StatelessWidget {
  const SignUpDonePage({super.key, required this.name});

  final String name;

  @override
  Widget build(BuildContext context) {
    TextStyle body(double size, {FontWeight weight = FontWeight.w400}) =>
        TextStyle(
          fontFamily: AppTextStyles.bodyFontFamily,
          fontSize: size,
          fontWeight: weight,
          color: AppColors.textPrimary,
        );
    return Scaffold(
      backgroundColor: AppColors.background,
      body: SafeArea(
        bottom: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SizedBox(height: 61),
            // 시작 화면과 같은 속도선 5개(왼쪽 끝에서 시작).
            for (final w in const [200.0, 230.0, 245.0, 220.0, 285.0]) ...[
              Align(
                alignment: Alignment.centerLeft,
                child: Container(
                  width: w,
                  height: 2,
                  color: AppColors.textPrimary,
                ),
              ),
              const SizedBox(height: 16),
            ],
            const SizedBox(height: 70),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 24),
                child: Semantics(
                  liveRegion: true,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Icon(
                            Icons.check_circle_outline,
                            size: 22,
                            color: AppColors.textPrimary,
                          ),
                          const SizedBox(width: 10),
                          Text(
                            'SIGN UP COMPLETE',
                            style: TextStyle(
                              fontFamily: AppTextStyles.numberFontFamily,
                              fontVariations: const [
                                FontVariation('wdth', 125),
                              ],
                              fontWeight: FontWeight.w600,
                              fontSize: 11,
                              height: 1,
                              letterSpacing: 1.54,
                              color: AppColors.textSecondary,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 18),
                      Text(
                        '가입을 마쳤어요',
                        style: body(
                          32,
                          weight: FontWeight.w700,
                        ).copyWith(height: 1.3, letterSpacing: -0.8),
                      ),
                      const SizedBox(height: 12),
                      Text(
                        '${name.isEmpty ? '' : '$name 님, '}점프에 오신 걸 환영해요.\n'
                        '이제 첫 러닝을 준비해 볼까요?',
                        style: body(16).copyWith(
                          height: 1.55,
                          letterSpacing: -0.16,
                          color: AppColors.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            Padding(
              padding: EdgeInsets.fromLTRB(
                24,
                16,
                24,
                legalBottomInset(context) + 6,
              ),
              child: Column(
                children: [
                  SizedBox(
                    height: 60,
                    width: double.infinity,
                    child: TextButton(
                      onPressed: () => Navigator.pop(context),
                      style: TextButton.styleFrom(
                        shape: const StadiumBorder(),
                        backgroundColor: AppColors.textPrimary,
                        foregroundColor: AppColors.background,
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Text(
                            '시작하기',
                            style: body(
                              16,
                              weight: FontWeight.w700,
                            ).copyWith(color: AppColors.background, height: 1),
                          ),
                          const SizedBox(width: 8),
                          const Icon(Icons.arrow_forward, size: 18),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Text(
                    '다음 화면에서 위치 사용을 먼저 안내해요',
                    textAlign: TextAlign.center,
                    style: body(12)
                        .copyWith(height: 1.4, color: AppColors.textTertiary),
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
