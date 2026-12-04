import 'dart:async';

import 'package:flutter/material.dart';

import '../../design_system/app_colors.dart';
import '../../design_system/inline_notice.dart';
import '../../home/running/running_home_page.dart' show runningLocationActive;
import '../../record/models/running_record.dart' show clockText;
import '../data/friend_store.dart';
import '../data/together_store.dart';
import '../widgets/friend_widgets.dart';
import 'together_lobby_page.dart';

/// 앱을 켜 둔 동안 친구가 보낸 함께 달리기 약속이 오면 창을 띄웁니다(꺼진 폰을 깨우는 알림은 없음).
/// 날짜를 정한 약속은 수락하고 그 자리에 머물고, '지금 바로 같이 뛰기'는 참여하면 대기실로 갑니다.
/// 앱을 새로 열면 아직 답하지 않은 약속을 다시 알려 주고, 달리는 중에는 띄우지 않습니다.
class TogetherInviteListener extends StatefulWidget {
  const TogetherInviteListener({super.key, required this.child, this.store});

  final Widget child;

  /// 테스트에서만 넣습니다. 없으면 앱 전체 저장소를 씁니다.
  final TogetherStore? store;

  @override
  State<TogetherInviteListener> createState() => _TogetherInviteListenerState();
}

class _TogetherInviteListenerState extends State<TogetherInviteListener> {
  TogetherStore get _store => widget.store ?? TogetherStore.instance;

  StreamSubscription<List<Together>>? _sub;
  List<Together> _invites = const [];

  /// 이미 창을 띄운 초대. '나중에'를 누른 초대는 앱을 켜 둔 동안 다시 띄우지 않고 함께 달리기 탭에서 답합니다.
  final _shown = <String>{};
  bool _open = false;

  @override
  void initState() {
    super.initState();
    _sub = _store.invites().listen((invites) {
      _invites = invites;
      _showNext();
    }, onError: (Object _) {});
    runningLocationActive.addListener(_showNext);
  }

  @override
  void dispose() {
    _sub?.cancel();
    runningLocationActive.removeListener(_showNext);
    super.dispose();
  }

  Future<void> _showNext() async {
    if (_open || !mounted || runningLocationActive.value) return;
    // 달리는 동안 쌓인 초대는 그사이 답했거나 오래됐을 수 있어 다시 확인합니다.
    final t = _invites
        .where(
          (t) =>
              !_shown.contains(t.id) &&
              _store.isFreshInvite(_store.byId(t.id) ?? t),
        )
        .firstOrNull;
    if (t == null) return;
    _shown.add(t.id);
    _open = true;
    final joined = await _ask(t);
    _open = false;
    if (!mounted) return;
    // 날짜를 정한 약속은 수락하면 창이 닫히는 것으로 끝나고, '지금 같이 뛰기'는 대기실로 갑니다.
    if (joined == true && t.isQuick) await _openLobby(t);
    unawaited(_showNext());
  }

  Future<bool?> _ask(Together t) {
    final hostPerson = _store.person(t.host);
    final host = hostPerson?.name ?? '친구';
    final others = [
      for (final m in t.members)
        if (m != t.host && m != _store.me?.uid) _store.person(m)?.name ?? '친구',
    ];
    return showModalBottomSheet<bool>(
      context: context,
      backgroundColor: AppColors.sheet,
      showDragHandle: true,
      builder: (context) => _InviteSheet(
        avatar: FriendAvatar(
          initial: hostPerson?.initial ?? '친',
          photo: hostPerson?.photo,
          size: 48,
        ),
        title: t.isQuick ? '$host 님이 지금 같이 뛰자고 해요' : '$host 님이 함께 달리자고 해요',
        body: [
          if (!t.isQuick)
            '${t.startsAt.month}월 ${t.startsAt.day}일 '
                '(${weekdayLetter(t.startsAt)}) ${clockText(t.startsAt)} · ${t.goalLabel}.',
          if (others.isNotEmpty) '${others.join(', ')} 님도 함께해요.',
          if (t.isQuick) '목표 없이 자유롭게 달려요. 참여하면 대기실로 가요.',
        ].join(' '),
        action: t.isQuick ? '참여하기' : '수락하기',
        onAccept: () => _store.answer(t, TogetherStatus.accepted),
      ),
    );
  }

  Future<void> _openLobby(Together t) => Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => TogetherLobbyPage(id: t.id, store: widget.store),
    ),
  );

  @override
  Widget build(BuildContext context) => widget.child;
}

/// 받은 약속 창. 수락(참여)을 누르면 창을 연 채로 서버에 답하고, 되면 닫힙니다.
/// 안 되면 창 안의 버튼 바로 위에 빨간 글씨로 이유를 보여 줍니다.
class _InviteSheet extends StatefulWidget {
  const _InviteSheet({
    required this.avatar,
    required this.title,
    required this.body,
    required this.action,
    required this.onAccept,
  });

  /// 보낸 사람 얼굴(사진이 없으면 첫 글자).
  final Widget avatar;
  final String title, body, action;
  final Future<void> Function() onAccept;

  @override
  State<_InviteSheet> createState() => _InviteSheetState();
}

class _InviteSheetState extends State<_InviteSheet> {
  bool _busy = false;
  String? _error;

  Future<void> _accept() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.onAccept();
      if (mounted) Navigator.pop(context, true);
    } on FriendException catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = e.message;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => SafeArea(
    child: Padding(
      padding: const EdgeInsets.fromLTRB(24, 6, 24, 24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Align(alignment: Alignment.centerLeft, child: widget.avatar),
          const SizedBox(height: 14),
          Text(
            widget.title,
            style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 10),
          Text(
            widget.body,
            style: TextStyle(
              fontSize: 15,
              height: 1.5,
              color: AppColors.textSecondary,
            ),
          ),
          const SizedBox(height: 26),
          InlineNotice(_error, padding: const EdgeInsets.only(bottom: 10)),
          FriendSheetButton(
            label: _busy ? '보내는 중이에요' : widget.action,
            filled: true,
            onPressed: _busy ? null : _accept,
          ),
          const SizedBox(height: 10),
          FriendSheetButton(
            label: '나중에',
            onPressed: _busy ? null : () => Navigator.pop(context, false),
          ),
        ],
      ),
    ),
  );
}
