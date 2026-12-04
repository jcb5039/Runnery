import 'package:flutter/material.dart';

import '../../account/account_store.dart';
import '../../account/nickname.dart';
import '../../design_system/inline_notice.dart';
import '../auth_ui/auth_ui.dart';
import 'running_info.dart';

class AccountPage extends StatefulWidget {
  const AccountPage({
    super.key,
    this.name = '',
    this.email = '',
    this.store,
    this.social = false,
  });
  final String name, email;

  /// 소셜 로그인으로 가입하는 중이면 비밀번호를 받지 않습니다(로그인은 카카오로 합니다).
  final bool social;

  /// 기본값은 AccountStore.instance. 닉네임이 비어 있는지 서버에 물어볼 때 씁니다.
  final AccountStore? store;
  @override
  State<AccountPage> createState() => _AccountPageState();
}

class _AccountPageState extends State<AccountPage> {
  late final AccountStore _store = widget.store ?? AccountStore.instance;
  final form = GlobalKey<FormState>();
  final id = TextEditingController();
  final password = TextEditingController();
  final confirm = TextEditingController();

  /// 서버에 물어봤더니 이미 쓰고 있다고 한 닉네임(대소문자는 가리지 않음).
  String? _takenId;
  bool _checking = false;

  /// 닉네임을 확인하지 못한 이유. 다음 버튼 바로 아래에 빨간 글씨로 보여 줍니다.
  String? _error;
  @override
  void dispose() {
    id.dispose();
    password.dispose();
    confirm.dispose();
    super.dispose();
  }

  Future<void> next() async {
    if (_checking || !form.currentState!.validate()) return;
    final value = id.text.trim();
    setState(() {
      _checking = true;
      _error = null;
    });
    try {
      if (!await _store.isIdAvailable(value)) {
        _takenId = Nickname.key(value);
        form.currentState!.validate();
        return;
      }
    } on AuthException catch (e) {
      if (mounted) setState(() => _error = e.message);
      return;
    } catch (_) {
      if (mounted) setState(() => _error = '닉네임을 확인하지 못했어요. 다시 시도해주세요');
      return;
    } finally {
      if (mounted) setState(() => _checking = false);
    }
    if (!mounted) return;
    final result = await Navigator.push<RegistrationData>(
      context,
      MaterialPageRoute(
        builder: (_) => RunningInfoPage(
          name: widget.name,
          email: widget.email,
          id: id.text.trim(),
          password: widget.social ? '' : password.text,
        ),
      ),
    );
    if (mounted && result != null) Navigator.pop(context, result);
  }

  @override
  Widget build(BuildContext context) => AuthFrame(
    content: Form(
      key: form,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SignupHeading(
            step: 2,
            title: 'ACCOUNT',
            description: widget.social
                ? '친구와 크루에게 보일 닉네임을 정해주세요'
                : '친구와 크루에게 보일 닉네임과 로그인할 비밀번호를 정해주세요',
          ),
          const SizedBox(height: 40),
          AuthField(
            label: 'NICKNAME',
            controller: id,
            hint: '닉네임을 입력해주세요',
            success: '사용할 수 있는 형식이에요',
            validator: (v) {
              final value = v?.trim() ?? '';
              if (value.isEmpty) return '닉네임을 입력해주세요';
              if (!Nickname.isValid(value)) {
                return '한글, 영문, 숫자, _ 로 2~12자를 입력해주세요';
              }
              if (Nickname.key(value) == _takenId) return '이미 사용 중인 닉네임이에요';
              return null;
            },
          ),
          if (!widget.social) ...[
            const SizedBox(height: 24),
            AuthField(
              label: 'PASSWORD',
              controller: password,
              password: true,
              hint: '비밀번호를 입력해주세요',
              success: '영문·숫자 포함 8자 이상',
              validator: (v) =>
                  v != null &&
                      v.length >= 8 &&
                      RegExp('[a-zA-Z]').hasMatch(v) &&
                      RegExp('[0-9]').hasMatch(v)
                  ? null
                  : '영문·숫자 포함 8자 이상 입력해주세요',
            ),
            const SizedBox(height: 24),
            AuthField(
              label: 'CONFIRM PASSWORD',
              controller: confirm,
              password: true,
              hint: '비밀번호를 다시 입력해주세요',
              action: TextInputAction.done,
              validator: (v) => v != null && v.isNotEmpty && v == password.text
                  ? null
                  : '비밀번호가 일치하지 않아요',
              success: '비밀번호가 일치해요',
            ),
          ],
        ],
      ),
    ),
    actions: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AuthButton(
          label: _checking ? '확인 중…' : '다음',
          arrow: !_checking,
          onPressed: _checking ? null : next,
        ),
        InlineNotice(_error, textAlign: TextAlign.center),
      ],
    ),
  );
}
