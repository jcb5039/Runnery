import 'package:flutter/material.dart';

import '../../design_system/app_colors.dart';
import '../../design_system/app_text_styles.dart';
import '../../legal/legal_doc_page.dart';
import '../../legal/legal_docs.dart';
import '../../legal/legal_header.dart';
import '../../legal/privacy_consent_detail_page.dart';
import '../auth_ui/auth_ui.dart';

/// 가입 첫 화면: 약관 동의(시안 25-4 개인정보 수집 · 이용 동의).
/// 이메일 가입과 카카오·구글로 처음 들어온 사람 모두 이름 입력 전에 거칩니다.
/// 필수 4가지를 모두 체크해야 '동의하고 계속'이 눌리고, 누르면 [next] 화면(이름 입력)을 띄웁니다.
/// 가입을 마치면 그 결과를 그대로 돌려줍니다. 동의 기록은 프로필을 만들 때 서버에 함께 저장합니다.
class TermsConsentPage extends StatefulWidget {
  const TermsConsentPage({super.key, required this.next, this.onView});

  /// 동의한 뒤 띄울 화면.
  final WidgetBuilder next;

  /// 테스트용: 보기를 눌렀을 때. 기본은 문서 화면을 띄웁니다.
  final void Function(BuildContext context, ConsentItem item)? onView;

  @override
  State<TermsConsentPage> createState() => _TermsConsentPageState();
}

/// 동의 항목(모두 필수).
enum ConsentItem {
  terms('[필수] 서비스 이용약관', LegalDoc.terms),
  privacy('[필수] 개인정보 수집 · 이용', LegalDoc.privacy),
  location('[필수] 위치기반서비스 이용약관', LegalDoc.location),
  age14('[필수] 만 14세 이상이에요', null);

  const ConsentItem(this.label, this.doc);
  final String label;

  /// 보기로 여는 문서. 없으면 보기 버튼이 없습니다.
  final LegalDoc? doc;
}

class _TermsConsentPageState extends State<TermsConsentPage> {
  final _checked = <ConsentItem>{};

  bool get _all => _checked.length == ConsentItem.values.length;

  void _toggle(ConsentItem item) => setState(
    () => _checked.contains(item) ? _checked.remove(item) : _checked.add(item),
  );

  void _toggleAll() => setState(
    () => _all ? _checked.clear() : _checked.addAll(ConsentItem.values),
  );

  void _view(ConsentItem item) {
    if (widget.onView != null) return widget.onView!(context, item);
    // 개인정보는 동의 내용 요약(25-5), 나머지는 약관 전문.
    if (item == ConsentItem.privacy) {
      PrivacyConsentDetailPage.open(context);
    } else if (item.doc != null) {
      LegalDocPage.open(context, item.doc!);
    }
  }

  Future<void> _continue() async {
    final result = await Navigator.push<RegistrationData>(
      context,
      MaterialPageRoute(builder: widget.next),
    );
    if (mounted && result != null) Navigator.pop(context, result);
  }

  @override
  Widget build(BuildContext context) {
    final pretendard = TextStyle(
      fontFamily: AppTextStyles.bodyFontFamily,
      color: AppColors.textPrimary,
    );
    return Scaffold(
      backgroundColor: AppColors.background,
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            const LegalHeader(),
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(24, 20, 24, 16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      'SIGN UP',
                      style: TextStyle(
                        fontFamily: AppTextStyles.numberFontFamily,
                        fontVariations: const [FontVariation('wdth', 125)],
                        fontWeight: FontWeight.w600,
                        fontSize: 11,
                        height: 1,
                        letterSpacing: 1.54,
                        color: AppColors.textSecondary,
                      ),
                    ),
                    const SizedBox(height: 14),
                    Semantics(
                      header: true,
                      child: Text(
                        'JUMP 이용에\n동의해주세요',
                        style: pretendard.copyWith(
                          fontWeight: FontWeight.w700,
                          fontSize: 28,
                          height: 1.3,
                          letterSpacing: -0.7,
                        ),
                      ),
                    ),
                    const SizedBox(height: 10),
                    Text(
                      '러닝을 기록하고 친구와 나누려면 아래 내용에 동의가 필요해요.',
                      style: pretendard.copyWith(
                        fontSize: 15,
                        height: 1.55,
                        letterSpacing: -0.15,
                        color: AppColors.textSecondary,
                      ),
                    ),
                    const SizedBox(height: 28),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 6,
                      ),
                      decoration: BoxDecoration(
                        border: Border.all(color: AppColors.borderDefault),
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: _CheckRow(
                        label: '모두 동의하기',
                        checked: _all,
                        bold: true,
                        onTap: _toggleAll,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      child: Column(
                        children: [
                          for (final item in ConsentItem.values)
                            _CheckRow(
                              label: item.label,
                              checked: _checked.contains(item),
                              onTap: () => _toggle(item),
                              onView: item.doc == null
                                  ? null
                                  : () => _view(item),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
            Padding(
              padding: EdgeInsets.fromLTRB(
                24,
                16,
                24,
                legalBottomInset(context),
              ),
              child: Column(
                children: [
                  LegalPrimaryButton(
                    label: '동의하고 계속',
                    onPressed: _all ? _continue : null,
                  ),
                  const SizedBox(height: 10),
                  Text(
                    '필수 항목에 모두 동의하면 다음으로 넘어가요',
                    textAlign: TextAlign.center,
                    style: pretendard.copyWith(
                      fontSize: 12,
                      height: 1.4,
                      color: AppColors.textTertiary,
                    ),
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

/// 체크 한 줄: 높이 52 이상, 네모 체크(24, 모서리 6), 글자, 오른쪽 '보기 >'.
class _CheckRow extends StatelessWidget {
  const _CheckRow({
    required this.label,
    required this.checked,
    required this.onTap,
    this.bold = false,
    this.onView,
  });
  final String label;
  final bool checked, bold;
  final VoidCallback onTap;
  final VoidCallback? onView;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Expanded(
        child: Semantics(
          checked: checked,
          label: label,
          excludeSemantics: true,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: onTap,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 52),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 10),
                child: Row(
                  children: [
                    _Box(checked: checked),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        label,
                        style: TextStyle(
                          fontFamily: AppTextStyles.bodyFontFamily,
                          fontWeight: bold ? FontWeight.w700 : FontWeight.w500,
                          fontSize: bold ? 17 : 15,
                          height: 1.35,
                          letterSpacing: bold ? -0.255 : -0.225,
                          color: AppColors.textPrimary,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
      if (onView != null)
        Semantics(
          button: true,
          label: '$label 보기',
          excludeSemantics: true,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: onView,
            child: SizedBox(
              height: 44,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const SizedBox(width: 8),
                  Text(
                    '보기',
                    style: TextStyle(
                      fontFamily: AppTextStyles.bodyFontFamily,
                      fontWeight: FontWeight.w500,
                      fontSize: 13,
                      color: AppColors.textSecondary,
                    ),
                  ),
                  Icon(
                    Icons.chevron_right,
                    size: 16,
                    color: AppColors.textTertiary,
                  ),
                ],
              ),
            ),
          ),
        ),
    ],
  );
}

class _Box extends StatelessWidget {
  const _Box({required this.checked});
  final bool checked;
  @override
  Widget build(BuildContext context) => Container(
    width: 24,
    height: 24,
    decoration: BoxDecoration(
      borderRadius: BorderRadius.circular(6),
      color: checked ? AppColors.textPrimary : null,
      border: checked
          ? null
          : Border.all(color: AppColors.borderControl, width: 1.5),
    ),
    child: checked
        ? CustomPaint(painter: _CheckPainter(AppColors.background))
        : null,
  );
}

/// 시안의 체크 표시(24 기준 M5 12.5 L9.5 17 L19 7.5, 굵기 2.4)를 16 크기로 그립니다.
class _CheckPainter extends CustomPainter {
  const _CheckPainter(this.color);
  final Color color;
  @override
  void paint(Canvas canvas, Size size) {
    const s = 16 / 24;
    final o = (size.width - 16) / 2;
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.4 * s;
    canvas.drawPath(
      Path()
        ..moveTo(o + 5 * s, o + 12.5 * s)
        ..lineTo(o + 9.5 * s, o + 17 * s)
        ..lineTo(o + 19 * s, o + 7.5 * s),
      paint,
    );
  }

  @override
  bool shouldRepaint(covariant _CheckPainter old) => old.color != color;
}
