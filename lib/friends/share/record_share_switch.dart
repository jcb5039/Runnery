import 'dart:async';

import 'package:flutter/material.dart';

import '../../design_system/app_colors.dart';
import '../../design_system/inline_notice.dart';
import '../data/friend_store.dart';
import '../data/record_share.dart';
import '../feed/feed_menu.dart' show FriendSheetFrame, showFriendSheet;
import '../widgets/friend_widgets.dart';

/// 설정 > 러닝의 '친구에게 기록 공유' 스위치(처음은 켜짐).
/// 켜져 있으면 러닝이 끝날 때 지도까지 친구에게 올라가고, 끄면 확인 창을 거쳐 올린 기록을 모두 내립니다.
/// 줄 모양은 설정 화면이 [builder]로 그리고, 이 위젯은 값과 동작만 맡습니다.
class RecordShareSwitch extends StatefulWidget {
  const RecordShareSwitch({super.key, required this.builder, this.share});

  /// (설명 글, 지금 값, 바꿀 때 부를 함수 — 불러오는 중·저장 중이면 null).
  final Widget Function(
    String subtitle,
    bool value,
    ValueChanged<bool>? onChanged,
  )
  builder;

  /// 테스트에서만 넣습니다. 없으면 앱 전체 공유 담당을 씁니다.
  final RecordShare? share;

  @override
  State<RecordShareSwitch> createState() => _RecordShareSwitchState();
}

class _RecordShareSwitchState extends State<RecordShareSwitch> {
  RecordShare get _share => widget.share ?? RecordShare.instance;

  bool? _public;
  bool _saving = false;

  /// 불러오거나 바꾸지 못하면 스위치 줄 바로 아래에 빨간 글씨로 알립니다.
  final _notices = Notices();

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  @override
  void dispose() {
    _notices.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final settings = await _share.settings();
      if (mounted) setState(() => _public = settings.autoShare);
    } on FriendException catch (e) {
      if (mounted) _notices.show('share', e.message);
    }
  }

  Future<void> _toggle(bool value) async {
    final before = _public;
    if (before == null || _saving) return;
    // 끄면 올린 기록이 모두 내려가므로 한 번 더 묻습니다.
    if (!value && await _confirmPrivate() != true) return;
    if (!mounted) return;
    setState(() {
      _saving = true;
      _public = value;
    });
    try {
      await _share.setPublic(value);
    } on FriendException catch (e) {
      if (mounted) {
        setState(() => _public = before);
        _notices.show('share', e.message);
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<bool?> _confirmPrivate() => showFriendSheet<bool>(
    context,
    (context) => FriendSheetFrame(
      children: [
        const SizedBox(height: 26),
        const Text(
          '기록 공유를 끌까요?',
          style: TextStyle(
            fontSize: 22,
            fontWeight: FontWeight.w700,
            height: 1.3,
            letterSpacing: -0.44,
          ),
        ),
        const SizedBox(height: 12),
        Text(
          '친구 피드에 올린 내 기록이 모두 내려가요.\n다시 켜도 내린 기록은 돌아오지 않아요.',
          style: TextStyle(
            fontSize: 15,
            height: 1.5,
            letterSpacing: -0.15,
            color: AppColors.textSecondary,
          ),
        ),
        const SizedBox(height: 22),
        FriendSheetButton(
          label: '끄기',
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
    ),
  );

  @override
  Widget build(BuildContext context) {
    final public = _public;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        widget.builder(
          public == false ? '친구에게 기록을 보여 주지 않아요' : '러닝이 끝나면 지도까지 친구에게 보여요',
          public ?? true,
          public == null || _saving ? null : _toggle,
        ),
        NoticeSlot(notices: _notices, id: 'share'),
      ],
    );
  }
}
