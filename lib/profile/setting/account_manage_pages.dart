import 'package:flutter/material.dart';

import '../../account/account_store.dart';
import '../../design_system/app_colors.dart';
import '../../design_system/app_text_styles.dart';
import '../../friends/data/friend_store.dart';
import '../../legal/legal_header.dart';
import '../../login/login.dart';
import '../../record/data/running_record_store.dart';

// 시안 26. 회원탈퇴: 29-1 계정 관리 → 29-2 회원탈퇴 → 29-3 계정 삭제 안내 → 29-4 최종 삭제 확인 → 29-5 삭제 완료.

TextStyle _t(
  double size, {
  FontWeight weight = FontWeight.w400,
  Color? color,
}) => TextStyle(
  fontFamily: AppTextStyles.bodyFontFamily,
  fontSize: size,
  fontWeight: weight,
  color: color ?? AppColors.textPrimary,
);

/// 이름 첫 글자 동그라미(시안: divider 바탕, 굵은 흰 글자).
class _Initial extends StatelessWidget {
  const _Initial({required this.name, required this.size});
  final String name;
  final double size;
  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    alignment: Alignment.center,
    decoration: BoxDecoration(shape: BoxShape.circle, color: AppColors.divider),
    child: Text(
      name.isEmpty ? '?' : name.characters.first,
      style: _t(size * 0.36, weight: FontWeight.w700),
    ),
  );
}

/// 테두리만 있는 큰 버튼(높이 56).
class _OutlineButton extends StatelessWidget {
  const _OutlineButton({
    required this.label,
    required this.onPressed,
    this.icon,
  });
  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;
  @override
  Widget build(BuildContext context) => SizedBox(
    height: 56,
    width: double.infinity,
    child: OutlinedButton(
      onPressed: onPressed,
      style: OutlinedButton.styleFrom(
        shape: const StadiumBorder(),
        side: BorderSide(color: AppColors.borderDefault),
        foregroundColor: AppColors.textPrimary,
        textStyle: _t(16, weight: FontWeight.w700).copyWith(height: 1),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          if (icon != null) ...[Icon(icon, size: 18), const SizedBox(width: 8)],
          Text(label),
        ],
      ),
    ),
  );
}

/// '취소' 같은 아래쪽 글자 버튼(높이 44).
class _TextAction extends StatelessWidget {
  const _TextAction({required this.label, required this.onPressed});
  final String label;
  final VoidCallback onPressed;
  @override
  Widget build(BuildContext context) => Center(
    child: SizedBox(
      height: 44,
      child: TextButton(
        onPressed: onPressed,
        style: TextButton.styleFrom(
          foregroundColor: AppColors.textSecondary,
          textStyle: _t(14, weight: FontWeight.w600).copyWith(height: 1),
        ),
        child: Text(label),
      ),
    ),
  );
}

Widget _sectionLabel(String text) => Padding(
  padding: const EdgeInsets.only(bottom: 8),
  child: Text(
    text,
    style: _t(13, weight: FontWeight.w600, color: AppColors.textTertiary),
  ),
);

Widget _note(String text, {double size = 14}) => Text(
  text,
  style: _t(
    size,
    color: AppColors.textSecondary,
  ).copyWith(height: 1.55, letterSpacing: -0.01 * size),
);

/// 29-1 계정 관리: 내 계정, 로그아웃(이 기기에서만), 회원탈퇴로 가는 줄.
class AccountManagePage extends StatelessWidget {
  const AccountManagePage({super.key, this.store, required this.onLogout});

  final AccountStore? store;

  /// 로그아웃(확인 창을 띄우는 쪽에서 넘겨줌).
  final VoidCallback onLogout;

  @override
  Widget build(BuildContext context) {
    final s = store ?? AccountStore.instance;
    final a = s.current;
    final name = a?.name ?? '';
    final sub = [
      if (a != null && a.id.isNotEmpty) '@${a.id}',
      if (a != null && a.email.isNotEmpty) a.email,
    ].join(' · ');
    return Scaffold(
      backgroundColor: AppColors.background,
      body: SafeArea(
        child: Column(
          children: [
            const LegalHeader(title: '계정 관리'),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(24, 12, 24, 24),
                children: [
                  Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      border: Border.all(color: AppColors.divider),
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Row(
                      children: [
                        _Initial(name: name, size: 56),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                name,
                                style: _t(17, weight: FontWeight.w700),
                              ),
                              if (sub.isNotEmpty) ...[
                                const SizedBox(height: 6),
                                Text(
                                  sub,
                                  style: _t(13, color: AppColors.textSecondary),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 30),
                  _sectionLabel('로그아웃'),
                  _note('계정은 그대로 두고 이 기기에서만 나가요. 다시 로그인하면 이어서 쓸 수 있어요.'),
                  const SizedBox(height: 14),
                  _OutlineButton(
                    label: '로그아웃',
                    icon: Icons.logout,
                    onPressed: onLogout,
                  ),
                  const SizedBox(height: 36),
                  Divider(color: AppColors.divider, height: 1),
                  const SizedBox(height: 26),
                  _sectionLabel('회원탈퇴'),
                  _note('계정을 삭제해요. 삭제한 뒤에는 되돌릴 수 없으니 다음 화면에서 내용을 확인해 주세요.'),
                  const SizedBox(height: 4),
                  Semantics(
                    button: true,
                    label: '회원탈퇴 화면 열기',
                    excludeSemantics: true,
                    child: InkWell(
                      onTap: () => Navigator.push<void>(
                        context,
                        MaterialPageRoute(
                          builder: (_) => AccountDeletePage(store: s),
                        ),
                      ),
                      child: SizedBox(
                        height: 56,
                        child: Row(
                          children: [
                            Icon(
                              Icons.delete_outline,
                              size: 20,
                              color: AppColors.textSecondary,
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                '회원탈퇴',
                                style: _t(
                                  16,
                                  weight: FontWeight.w600,
                                  color: AppColors.textSecondary,
                                ),
                              ),
                            ),
                            Icon(
                              Icons.chevron_right,
                              size: 18,
                              color: AppColors.textTertiary,
                            ),
                          ],
                        ),
                      ),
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

/// 탈퇴하면 사라질 내 기록 요약(총 러닝 수, 총 거리, 친구 수).
typedef AccountStats = ({int runs, double km, int friends});

Future<AccountStats> _defaultStats() async {
  final records = await RunningRecordStore.instance.load();
  return (
    runs: records.length,
    km: records.fold<double>(0, (sum, r) => sum + r.distanceKm),
    friends: FriendStore.instance.friends.length,
  );
}

/// 29-2 회원탈퇴: 탈퇴하면 사라질 내 기록을 보여 주고 다음(안내)으로.
class AccountDeletePage extends StatefulWidget {
  const AccountDeletePage({super.key, this.store, this.stats});

  final AccountStore? store;

  /// 테스트용. 기본은 이 폰의 러닝 기록과 친구 목록.
  final Future<AccountStats> Function()? stats;

  @override
  State<AccountDeletePage> createState() => _AccountDeletePageState();
}

class _AccountDeletePageState extends State<AccountDeletePage> {
  late final AccountStore _store = widget.store ?? AccountStore.instance;
  AccountStats? _stats;

  @override
  void initState() {
    super.initState();
    (widget.stats ?? _defaultStats)().then(
      (s) => mounted ? setState(() => _stats = s) : null,
      onError: (Object _) {},
    );
  }

  Widget _stat(String label, String value, String unit) => Expanded(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: _t(
            12,
            weight: FontWeight.w600,
            color: AppColors.textSecondary,
          ),
        ),
        const SizedBox(height: 10),
        Row(
          crossAxisAlignment: CrossAxisAlignment.baseline,
          textBaseline: TextBaseline.alphabetic,
          children: [
            Flexible(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(
                  value,
                  style: TextStyle(
                    fontFamily: AppTextStyles.numberFontFamily,
                    fontVariations: const [FontVariation('wdth', 75)],
                    fontWeight: FontWeight.w600,
                    fontSize: 34,
                    height: 1,
                    fontFeatures: const [FontFeature.tabularFigures()],
                    color: AppColors.textPrimary,
                  ),
                ),
              ),
            ),
            const SizedBox(width: 3),
            Text(
              unit,
              style: _t(
                12,
                weight: FontWeight.w600,
                color: AppColors.textSecondary,
              ),
            ),
          ],
        ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final a = _store.current;
    final s = _stats;
    return Scaffold(
      backgroundColor: AppColors.background,
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            const LegalHeader(title: '회원탈퇴'),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(24, 12, 24, 16),
                children: [
                  Semantics(
                    header: true,
                    child: Text(
                      '탈퇴하기 전에\n확인해 주세요',
                      style: _t(
                        26,
                        weight: FontWeight.w700,
                      ).copyWith(height: 1.3, letterSpacing: -0.65),
                    ),
                  ),
                  const SizedBox(height: 12),
                  _note('탈퇴하면 이 계정과 기록이 어떻게 되는지 다음 화면에서 알려드려요.', size: 15),
                  const SizedBox(height: 24),
                  Container(
                    padding: const EdgeInsets.all(18),
                    decoration: BoxDecoration(
                      color: AppColors.surface,
                      border: Border.all(color: AppColors.divider),
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            _Initial(name: a?.name ?? '', size: 36),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                a == null || a.id.isEmpty
                                    ? '내 계정의 기록'
                                    : '@${a.id} 계정의 기록',
                                style: _t(15, weight: FontWeight.w700),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 16),
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            _stat('총 러닝', s == null ? '–' : '${s.runs}', '회'),
                            const SizedBox(width: 8),
                            _stat(
                              '총 거리',
                              s == null ? '–' : s.km.toStringAsFixed(1),
                              'km',
                            ),
                            const SizedBox(width: 8),
                            _stat('친구', s == null ? '–' : '${s.friends}', '명'),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    '탈퇴하면 이 기록은 모두 지워지고 되돌릴 수 없어요.',
                    style: _t(
                      12,
                      color: AppColors.textTertiary,
                    ).copyWith(height: 1.4),
                  ),
                ],
              ),
            ),
            Padding(
              padding: EdgeInsets.fromLTRB(
                24,
                16,
                24,
                legalBottomInset(context) - 4,
              ),
              child: Column(
                children: [
                  LegalPrimaryButton(
                    label: '다음',
                    onPressed: () => Navigator.push<void>(
                      context,
                      MaterialPageRoute(
                        builder: (_) => AccountDeleteInfoPage(store: _store),
                      ),
                    ),
                  ),
                  const SizedBox(height: 6),
                  _TextAction(
                    label: '취소',
                    onPressed: () => Navigator.maybePop(context),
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

/// 29-3 계정 삭제 안내. 무엇이 지워지고 무엇이 남는지 알려 주고, 확인 체크 뒤 최종 확인(29-4)을 띄웁니다.
/// 내용은 서버 함수(functions/delete_account.js)와 개인정보 처리방침에 맞춥니다.
class AccountDeleteInfoPage extends StatefulWidget {
  const AccountDeleteInfoPage({super.key, this.store});

  final AccountStore? store;

  static const items = <(IconData, String, String)>[
    (
      Icons.delete_outline,
      '삭제되는 정보',
      '로그인 계정, 프로필과 프로필 사진, 러닝 기록과 경로, 친구 · 응원 · 공개 설정, 함께 달리기 약속',
    ),
    (
      Icons.inventory_2_outlined,
      '남는 정보',
      '크루 채팅에 쓴 메시지와 크루 팀 기록의 거리 · 시간은 다른 멤버를 위해 남아요. 신고 기록은 처리가 끝난 뒤 1년 동안 보관해요.',
    ),
    (
      Icons.visibility_off_outlined,
      '친구에게 보이는 것',
      '친구 목록 · 피드 · 랭킹에서 내 이름이 보이지 않아요. 내가 만든 크루는 가장 오래된 멤버에게 넘어가요.',
    ),
    (
      Icons.history_toggle_off,
      '되돌릴 수 없어요',
      '삭제한 계정은 다시 살릴 수 없어요. 같은 계정으로 다시 가입해도 기록은 돌아오지 않아요.',
    ),
  ];

  @override
  State<AccountDeleteInfoPage> createState() => _AccountDeleteInfoPageState();
}

class _AccountDeleteInfoPageState extends State<AccountDeleteInfoPage> {
  late final AccountStore _store = widget.store ?? AccountStore.instance;
  bool _checked = false;

  Future<void> _confirm() async {
    final deleted = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      barrierColor: Colors.black.withValues(alpha: 0.66),
      builder: (_) => AccountDeleteSheet(store: _store),
    );
    if (deleted != true || !mounted) return;
    Navigator.of(context).pushAndRemoveUntil<void>(
      MaterialPageRoute(builder: (_) => AccountDeletedPage(store: _store)),
      (_) => false,
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: AppColors.background,
    body: SafeArea(
      bottom: false,
      child: Column(
        children: [
          const LegalHeader(title: '계정 삭제 안내'),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(24, 8, 24, 16),
              children: [
                _note('계정을 삭제하기 전에 아래 내용을 확인해 주세요.'),
                const SizedBox(height: 18),
                for (final (icon, title, body) in AccountDeleteInfoPage.items)
                  Container(
                    padding: const EdgeInsets.symmetric(vertical: 16),
                    decoration: BoxDecoration(
                      border: Border(top: BorderSide(color: AppColors.divider)),
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Container(
                          width: 36,
                          height: 36,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            border: Border.all(color: AppColors.borderDefault),
                          ),
                          child: Icon(
                            icon,
                            size: 18,
                            color: AppColors.textPrimary,
                          ),
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Padding(
                            padding: const EdgeInsets.only(top: 2),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  title,
                                  style: _t(15, weight: FontWeight.w700),
                                ),
                                const SizedBox(height: 8),
                                Text(
                                  body,
                                  style: _t(
                                    13,
                                    color: AppColors.textSecondary,
                                  ).copyWith(height: 1.5),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                DecoratedBox(
                  decoration: BoxDecoration(
                    border: Border(top: BorderSide(color: AppColors.divider)),
                  ),
                  child: Semantics(
                    checked: _checked,
                    label: '안내를 모두 확인했어요',
                    excludeSemantics: true,
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () => setState(() => _checked = !_checked),
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(minHeight: 52),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 10),
                          child: Row(
                            children: [
                              _CheckBox(checked: _checked),
                              const SizedBox(width: 12),
                              Text(
                                '안내를 모두 확인했어요',
                                style: _t(15, weight: FontWeight.w500),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: EdgeInsets.fromLTRB(24, 16, 24, legalBottomInset(context)),
            child: LegalPrimaryButton(
              label: '계정 삭제하기',
              onPressed: _checked ? _confirm : null,
            ),
          ),
        ],
      ),
    ),
  );
}

class _CheckBox extends StatelessWidget {
  const _CheckBox({required this.checked});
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
        ? Icon(Icons.check, size: 16, color: AppColors.background)
        : null,
  );
}

/// 29-4 최종 삭제 확인(아래에서 올라오는 창). 본인 확인 뒤 지우고, 지웠으면 true로 닫힙니다.
/// 서버가 최근 로그인을 요구해서 이메일 계정은 비밀번호를, 소셜 계정은 그 로그인을 한 번 더 받습니다.
class AccountDeleteSheet extends StatefulWidget {
  const AccountDeleteSheet({super.key, required this.store});

  final AccountStore store;

  @override
  State<AccountDeleteSheet> createState() => _AccountDeleteSheetState();
}

class _AccountDeleteSheetState extends State<AccountDeleteSheet> {
  late final LoginMethod _method =
      widget.store.loginMethod ?? LoginMethod.email;
  final _password = TextEditingController();
  bool _deleting = false;
  String? _error;

  @override
  void dispose() {
    _password.dispose();
    super.dispose();
  }

  String get _socialName => switch (_method) {
    LoginMethod.kakao => '카카오',
    LoginMethod.google => '구글',
    LoginMethod.apple => 'Apple',
    LoginMethod.email => '',
  };

  Future<void> _delete() async {
    if (_deleting) return;
    if (_method == LoginMethod.email && _password.text.isEmpty) {
      setState(() => _error = '비밀번호를 입력해주세요');
      return;
    }
    setState(() {
      _deleting = true;
      _error = null;
    });
    try {
      final deleted = await widget.store.deleteAccount(
        password: _method == LoginMethod.email ? _password.text : null,
      );
      if (mounted && deleted) Navigator.pop(context, true);
    } on AuthException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (_) {
      if (mounted) setState(() => _error = '삭제하지 못했어요. 다시 시도해주세요');
    } finally {
      if (mounted) setState(() => _deleting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final id = widget.store.current?.id ?? '';
    return PopScope(
      canPop: !_deleting,
      child: Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: Container(
          decoration: BoxDecoration(
            color: AppColors.card,
            border: Border(top: BorderSide(color: AppColors.borderDefault)),
            borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
          ),
          padding: EdgeInsets.fromLTRB(24, 10, 24, legalBottomInset(context)),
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
              const SizedBox(height: 26),
              Semantics(
                header: true,
                child: Text(
                  '계정을 삭제할까요?',
                  style: _t(
                    22,
                    weight: FontWeight.w700,
                  ).copyWith(letterSpacing: -0.44),
                ),
              ),
              const SizedBox(height: 10),
              _note(
                id.isEmpty ? '계정이 삭제되고 되돌릴 수 없어요.' : '@$id 계정이 삭제되고 되돌릴 수 없어요.',
                size: 15,
              ),
              const SizedBox(height: 14),
              if (_method == LoginMethod.email)
                TextField(
                  controller: _password,
                  obscureText: true,
                  enabled: !_deleting,
                  autofocus: false,
                  style: _t(16),
                  decoration: InputDecoration(
                    hintText: '본인 확인을 위해 비밀번호를 입력해주세요',
                    hintStyle: _t(14, color: AppColors.textTertiary),
                    enabledBorder: UnderlineInputBorder(
                      borderSide: BorderSide(color: AppColors.borderControl),
                    ),
                    focusedBorder: UnderlineInputBorder(
                      borderSide: BorderSide(
                        color: AppColors.textPrimary,
                        width: 2,
                      ),
                    ),
                  ),
                  onSubmitted: (_) => _delete(),
                )
              else
                Text(
                  '본인 확인을 위해 계정 삭제를 누르면 $_socialName 로그인 화면이 한 번 더 열려요. '
                  '가입한 $_socialName 계정으로 로그인해주세요.',
                  style: _t(
                    12,
                    color: AppColors.textTertiary,
                  ).copyWith(height: 1.4),
                ),
              if (_error case final error?) ...[
                const SizedBox(height: 12),
                Text(
                  error,
                  style: _t(13, weight: FontWeight.w700).copyWith(height: 1.4),
                ),
              ],
              const SizedBox(height: 24),
              LegalPrimaryButton(
                label: _deleting ? '삭제하는 중…' : '계정 삭제',
                onPressed: _deleting ? null : _delete,
              ),
              const SizedBox(height: 10),
              _OutlineButton(
                label: '취소',
                onPressed: _deleting ? null : () => Navigator.pop(context),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 29-5 계정 삭제 완료. 뒤로 갈 곳이 없고, '처음 화면으로'를 누르면 로그인 화면으로 갑니다.
class AccountDeletedPage extends StatelessWidget {
  const AccountDeletedPage({super.key, this.store});

  final AccountStore? store;

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: false,
    child: Scaffold(
      backgroundColor: AppColors.background,
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            const Spacer(flex: 3),
            Container(
              width: 72,
              height: 72,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(color: AppColors.borderDefault),
              ),
              child: Icon(Icons.check, size: 30, color: AppColors.textPrimary),
            ),
            const SizedBox(height: 24),
            Semantics(
              header: true,
              child: Text(
                '계정이 삭제됐어요',
                style: _t(
                  24,
                  weight: FontWeight.w700,
                ).copyWith(letterSpacing: -0.6),
              ),
            ),
            const SizedBox(height: 10),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24),
              child: Text(
                '그동안 점프와 함께 달려 주셔서 고마워요.',
                textAlign: TextAlign.center,
                style: _t(15, color: AppColors.textSecondary),
              ),
            ),
            const Spacer(flex: 4),
            Padding(
              padding: EdgeInsets.fromLTRB(
                24,
                16,
                24,
                legalBottomInset(context),
              ),
              child: LegalPrimaryButton(
                label: '처음 화면으로',
                onPressed: () => Navigator.of(context).pushAndRemoveUntil<void>(
                  MaterialPageRoute(builder: (_) => LoginPageV2(store: store)),
                  (_) => false,
                ),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}
