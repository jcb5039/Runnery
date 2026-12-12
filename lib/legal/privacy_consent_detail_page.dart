import 'package:flutter/material.dart';

import '../design_system/app_colors.dart';
import '../design_system/app_text_styles.dart';
import 'legal_header.dart';

/// 개인정보 수집·이용 상세(시안 25-5). 가입 동의 화면에서 '[필수] 개인정보 수집 · 이용'의 보기를 누르면 나옵니다.
/// 내용은 docs/privacy-policy.md 의 1번(수집 항목)과 2번(보유 기간)에 맞춥니다. 처리방침을 고치면 같이 고칩니다.
class PrivacyConsentDetailPage extends StatelessWidget {
  const PrivacyConsentDetailPage({super.key});

  static Future<void> open(BuildContext context) => Navigator.push(
    context,
    MaterialPageRoute<void>(
      fullscreenDialog: true,
      builder: (_) => const PrivacyConsentDetailPage(),
    ),
  );

  static const groups = <(String, String, String, String)>[
    (
      '계정 정보',
      '이메일, 비밀번호(이메일 가입), 카카오 회원번호, Google 이메일 또는 Apple 이메일(간편 가입), 이름, 닉네임, 작게 줄인 프로필 사진',
      '회원 확인 · 로그인 · 다른 사람에게 보이는 닉네임과 사진',
      '회원 탈퇴 때까지',
    ),
    ('신체 정보', '나이, 성별, 체중', '칼로리 계산', '회원 탈퇴 때까지'),
    (
      '위치정보',
      '러닝 중 위치, 이동 경로, 출발 · 도착 동네 이름',
      '거리 · 경로 기록',
      '러닝 기록과 함께 회원 탈퇴 때까지',
    ),
    ('러닝 기록', '거리, 시간, 페이스, 칼로리, 메모', '기록 · 통계', '회원 탈퇴 때까지'),
    (
      '친구 정보',
      '친구 목록, 친구 요청, 친구에게 공유한 기록, 기록 공개 설정',
      '친구 달력 · 함께 달리기',
      '회원 탈퇴 때까지',
    ),
    (
      '크루 정보',
      '크루 이름과 멤버, 채팅 메시지, 함께 달리는 동안의 실시간 위치',
      '크루 채팅 · 함께 달리기',
      '회원 탈퇴 때까지. 실시간 위치는 달리기가 끝나고 약 1시간 뒤 지워요',
    ),
    (
      '앱 이용 기록',
      '본 화면과 머문 시간, 기기 종류, 앱 버전',
      '많이 쓰는 화면을 파악해 앱 개선',
      '14개월. 설정에서 끌 수 있어요',
    ),
    ('오류 기록', '오류 내용, 기기 종류, 앱 버전', '오류를 찾아 고치기', '90일. 설정에서 끌 수 있어요'),
    (
      '알림 정보',
      '알림을 받을 기기의 알림용 주소(알림을 허용한 경우)',
      '함께 달리기 요청 · 크루 소식 알림',
      '로그아웃하거나 회원 탈퇴할 때까지',
    ),
  ];

  @override
  Widget build(BuildContext context) {
    final body = TextStyle(
      fontFamily: AppTextStyles.bodyFontFamily,
      fontSize: 13,
      height: 1.5,
      color: AppColors.textPrimary,
    );
    final label = body.copyWith(
      fontWeight: FontWeight.w500,
      color: AppColors.textTertiary,
    );
    Widget line(String name, String value) => Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(width: 64, child: Text(name, style: label)),
          const SizedBox(width: 10),
          Expanded(child: Text(value, style: body)),
        ],
      ),
    );
    return Scaffold(
      backgroundColor: AppColors.background,
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            const LegalHeader(title: '개인정보 수집 · 이용', close: true),
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(24, 8, 24, 16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Text(
                        'JUMP가 모으는 정보와 쓰는 곳, 보관 기간이에요.',
                        style: body.copyWith(
                          fontSize: 14,
                          height: 1.55,
                          letterSpacing: -0.14,
                          color: AppColors.textSecondary,
                        ),
                      ),
                    ),
                    const SizedBox(height: 18),
                    DecoratedBox(
                      decoration: BoxDecoration(
                        border: Border(
                          bottom: BorderSide(color: AppColors.divider),
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          for (final (title, items, purpose, keep) in groups)
                            Container(
                              padding: const EdgeInsets.symmetric(vertical: 16),
                              decoration: BoxDecoration(
                                border: Border(
                                  top: BorderSide(color: AppColors.divider),
                                ),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  Text(
                                    title,
                                    style: body.copyWith(
                                      fontSize: 15,
                                      height: 1.3,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  line('항목', items),
                                  line('목적', purpose),
                                  line('보관', keep),
                                ],
                              ),
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 18),
                    Text(
                      '동의하지 않을 수 있어요. 다만 필수 항목에 동의하지 않으면 회원가입을 할 수 없어요.',
                      style: body.copyWith(
                        height: 1.55,
                        letterSpacing: -0.13,
                        color: AppColors.textTertiary,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            Padding(
              // 시안: 아래 34(홈 표시줄 높이 포함). 홈 표시줄이 없는 기기는 16.
              padding: EdgeInsets.fromLTRB(
                24,
                16,
                24,
                legalBottomInset(context),
              ),
              child: LegalPrimaryButton(
                label: '확인',
                onPressed: () => Navigator.maybePop(context),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
