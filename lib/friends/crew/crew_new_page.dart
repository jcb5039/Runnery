import 'dart:async';

import 'package:flutter/material.dart';

import '../../design_system/app_colors.dart';
import '../../design_system/inline_notice.dart';
import '../data/crew_store.dart';
import '../data/friend_store.dart';
import '../widgets/friend_widgets.dart';
import 'crew_room_page.dart';
import '../../notifications/push_service.dart';

/// 크루 만들기(한 화면): 크루 이름(20자)과 크루원 초대만 받고 바로 만듭니다(2026-12-05 사용자 결정).
/// 예전의 소개·활동(주로 달리는 곳·정기 모임)·공개 설정 칸은 뺐고, 기본값(비어 있음, 비공개, 가입 승인 켬)으로 만듭니다.
/// 대표 사진은 사진 서버가 없어 넣지 않고 이름 첫 글자로 보여 줍니다(2026-12-02 결정).
class CrewNewPage extends StatefulWidget {
  const CrewNewPage({super.key, required this.friends, this.store});

  final FriendStore friends;

  /// 테스트에서만 넣습니다. 없으면 앱 전체 저장소를 씁니다.
  final CrewStore? store;

  @override
  State<CrewNewPage> createState() => _CrewNewPageState();
}

class _CrewNewPageState extends State<CrewNewPage> {
  CrewStore get _store => widget.store ?? CrewStore.instance;

  final _name = TextEditingController();
  final _search = TextEditingController();
  final Set<String> _selected = {};
  bool _sending = false;

  /// 만들지 못한 이유. 만들기 버튼 바로 위에 빨간 글씨로 보여 줍니다.
  String? _error;

  @override
  void initState() {
    super.initState();
    unawaited(widget.friends.refresh());
    for (final c in [_name, _search]) {
      c.addListener(() => setState(() {}));
    }
  }

  @override
  void dispose() {
    _name.dispose();
    _search.dispose();
    super.dispose();
  }

  Future<void> _create() async {
    if (_sending) return;
    setState(() {
      _sending = true;
      _error = null;
    });
    try {
      final chosen = [
        for (final f in widget.friends.friends)
          if (_selected.contains(f.uid)) f,
      ];
      final id = await _store.create(_name.text.trim(), chosen);
      if (!mounted) return;
      // 크루를 만들었으니 알림 허용을 아직 묻지 않았으면 안내하고 묻습니다.
      await PushService.instance.maybeAsk(context);
      if (!mounted) return;
      // 만들기 화면을 닫고 채팅방을 엽니다.
      await Navigator.of(context).pushReplacement(
        MaterialPageRoute<void>(
          builder: (_) => CrewRoomPage(
            id: id,
            friends: widget.friends,
            store: widget.store,
          ),
        ),
      );
    } on FriendException catch (e) {
      if (mounted) {
        setState(() {
          _sending = false;
          _error = e.message;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final n = _selected.length;
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: friendAppBar(context, '크루 만들기'),
      body: Column(
        children: [
          Expanded(
            child: ListenableBuilder(
              listenable: widget.friends,
              builder: (context, _) {
                final q = _search.text.trim().toLowerCase();
                final list = [
                  for (final f in widget.friends.friends)
                    if (q.isEmpty ||
                        f.name.toLowerCase().contains(q) ||
                        f.id.toLowerCase().contains(q))
                      f,
                ];
                return ListView(
                  padding: const EdgeInsets.fromLTRB(24, 16, 24, 24),
                  children: [
                    _label('크루 이름'),
                    const SizedBox(height: 10),
                    _nameField(),
                    const SizedBox(height: 36),
                    const Text(
                      '크루원 초대하기',
                      style: TextStyle(
                        fontSize: 22,
                        fontWeight: FontWeight.w700,
                        height: 1.3,
                        letterSpacing: -0.44,
                      ),
                    ),
                    const SizedBox(height: 18),
                    _searchField(),
                    const SizedBox(height: 26),
                    FriendSectionHeader(
                      title: '내 친구',
                      meta: n > 0 ? '$n명 골랐어요' : '골라주세요',
                    ),
                    const SizedBox(height: 6),
                    if (widget.friends.friends.isEmpty)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 20),
                        child: Text(
                          widget.friends.loading ? '불러오는 중이에요' : '아직 친구가 없어요',
                          style: TextStyle(color: AppColors.textSecondary),
                        ),
                      )
                    else
                      for (final (i, f) in list.indexed)
                        _pick(f, first: i == 0),
                  ],
                );
              },
            ),
          ),
          _BottomButton(
            label: _sending
                ? '만드는 중…'
                : n > 0
                ? '$n명 초대하고 크루 만들기'
                : '초대 없이 크루 만들기',
            note: '크루를 만든 뒤 초대 코드로도 참여할 수 있어요',
            error: _error,
            onPressed: _sending || _name.text.trim().isEmpty ? null : _create,
          ),
        ],
      ),
    );
  }

  Widget _label(String text) => Text(
    text,
    style: TextStyle(
      fontSize: 13,
      fontWeight: FontWeight.w600,
      height: 1,
      letterSpacing: -0.13,
      color: AppColors.textSecondary,
    ),
  );

  /// 크루 이름: 아래 선만 있는 칸, 오른쪽에 글자 수.
  Widget _nameField() {
    final c = _name;
    const max = Crew.maxName;
    return Container(
      height: 46,
      decoration: BoxDecoration(
        border: Border(
          bottom: BorderSide(
            color: c.text.isEmpty
                ? AppColors.borderControl
                : AppColors.textPrimary,
            width: c.text.isEmpty ? 1 : 2,
          ),
        ),
      ),
      child: Row(
        children: [
          Expanded(
            child: TextField(
              controller: c,
              maxLength: max,
              textInputAction: TextInputAction.done,
              style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w500),
              decoration: const InputDecoration(
                isCollapsed: true,
                border: InputBorder.none,
                counterText: '',
              ),
            ),
          ),
          const SizedBox(width: 10),
          Text(
            '${c.text.characters.length}/$max',
            style: TextStyle(fontSize: 12, color: AppColors.textTertiary),
          ),
        ],
      ),
    );
  }

  /// 친구 닉네임 검색칸(아래 선, 돋보기).
  Widget _searchField() => Container(
    height: 46,
    decoration: BoxDecoration(
      border: Border(bottom: BorderSide(color: AppColors.borderControl)),
    ),
    child: Row(
      children: [
        FriendIcon(
          FriendIconKind.search,
          size: 20,
          color: AppColors.textSecondary,
        ),
        const SizedBox(width: 10),
        Expanded(
          child: TextField(
            controller: _search,
            style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w500),
            decoration: InputDecoration(
              isCollapsed: true,
              border: InputBorder.none,
              hintText: '친구 닉네임 검색',
              hintStyle: TextStyle(color: AppColors.textTertiary),
            ),
          ),
        ),
      ],
    ),
  );

  /// 친구 한 줄: 얼굴, 닉네임, 오른쪽 동그라미(고르면 주황 바탕에 검정 ✓, 2026-12-05 사용자 결정).
  Widget _pick(PublicProfile f, {required bool first}) {
    final on = _selected.contains(f.uid);
    return Semantics(
      button: true,
      selected: on,
      label: '${f.name} 초대',
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () =>
            setState(() => _selected.remove(f.uid) || _selected.add(f.uid)),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 12),
          decoration: BoxDecoration(
            border: Border(
              top: BorderSide(
                color: first ? Colors.transparent : AppColors.divider,
              ),
            ),
          ),
          child: Row(
            children: [
              FriendAvatar(initial: f.initial, photo: f.photo),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      f.name,
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        height: 1,
                        letterSpacing: -0.22,
                      ),
                    ),
                  ],
                ),
              ),
              Container(
                width: 24,
                height: 24,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: on ? AppColors.primary : Colors.transparent,
                  border: on
                      ? null
                      : Border.all(color: AppColors.borderControl, width: 1.5),
                ),
                child: on
                    ? const FriendIcon(
                        FriendIconKind.check,
                        size: 14,
                        // 주황 위 글자·기호는 두 모드 모두 검정(디자인 가이드).
                        color: Color(0xFF0B0B0B),
                      )
                    : null,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 화면 아래 고정 버튼(높이 60). 실패 이유는 버튼 위에 빨간 글씨로, [note]는 버튼 바로 위에 회색 작은 글씨로.
class _BottomButton extends StatelessWidget {
  const _BottomButton({
    required this.label,
    this.onPressed,
    this.error,
    this.note,
  });

  final String label;
  final VoidCallback? onPressed;
  final String? error, note;

  @override
  Widget build(BuildContext context) => SafeArea(
    top: false,
    child: Padding(
      padding: const EdgeInsets.fromLTRB(24, 8, 24, 16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          InlineNotice(error, textAlign: TextAlign.center),
          if (note case final note?)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Text(
                note,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w500,
                  color: AppColors.textTertiary,
                ),
              ),
            ),
          FriendSheetButton(
            label: label,
            filled: true,
            height: 60,
            onPressed: onPressed,
          ),
        ],
      ),
    ),
  );
}

/// 크루에 초대할 친구 고르기. [members]는 이미 멤버라 빼고, [invited]는 '초대함'으로 막아 둡니다.
class CrewFriendPicker extends StatelessWidget {
  const CrewFriendPicker({
    super.key,
    required this.friends,
    required this.selected,
    required this.onToggle,
    this.members = const {},
    this.invited = const {},
  });

  final FriendStore friends;
  final Set<String> selected, members, invited;
  final ValueChanged<String> onToggle;

  @override
  Widget build(BuildContext context) {
    final list = [
      for (final f in friends.friends)
        if (!members.contains(f.uid)) f,
    ];
    if (list.isEmpty) {
      return Text(
        friends.loading
            ? '불러오는 중이에요'
            : friends.friends.isEmpty
            ? '먼저 친구를 추가해주세요'
            : '초대할 수 있는 친구가 모두 크루에 있어요',
        style: TextStyle(color: AppColors.textSecondary),
      );
    }
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (final f in list)
          invited.contains(f.uid)
              ? Opacity(
                  opacity: .5,
                  child: Semantics(
                    label: '${f.name} 님 초대함',
                    excludeSemantics: true,
                    child: FriendChoice(
                      person: f,
                      selected: false,
                      onTap: () {},
                    ),
                  ),
                )
              : FriendChoice(
                  person: f,
                  selected: selected.contains(f.uid),
                  onTap: () => onToggle(f.uid),
                ),
      ],
    );
  }
}

/// 서랍의 '멤버 초대': 크루에 없는 친구를 골라 초대를 보냅니다.
class CrewInvitePage extends StatefulWidget {
  const CrewInvitePage({
    super.key,
    required this.crew,
    required this.friends,
    this.store,
  });

  final Crew crew;
  final FriendStore friends;
  final CrewStore? store;

  @override
  State<CrewInvitePage> createState() => _CrewInvitePageState();
}

class _CrewInvitePageState extends State<CrewInvitePage> {
  CrewStore get _store => widget.store ?? CrewStore.instance;

  final Set<String> _selected = {};
  Set<String> _invited = const {};
  bool _sending = false;

  /// 초대하지 못한 이유. 초대하기 버튼 바로 아래에 빨간 글씨로 보여 줍니다.
  String? _error;

  @override
  void initState() {
    super.initState();
    unawaited(widget.friends.refresh());
    unawaited(_loadInvited());
  }

  Future<void> _loadInvited() async {
    try {
      final invited = await _store.invited(widget.crew.id);
      if (mounted) setState(() => _invited = invited);
    } on FriendException {
      // 못 불러오면 모두 고를 수 있게 둡니다(이미 보낸 초대는 서버가 막습니다).
    }
  }

  Future<void> _send() async {
    if (_sending || _selected.isEmpty) return;
    setState(() {
      _sending = true;
      _error = null;
    });
    var sent = 0;
    String? failed;
    for (final f in widget.friends.friends) {
      if (!_selected.contains(f.uid)) continue;
      try {
        await _store.invite(widget.crew, f);
        sent++;
      } on FriendException catch (e) {
        failed = e.message;
      }
    }
    if (!mounted) return;
    if (sent > 0) {
      // 화면이 닫히는 것으로 보냈다는 걸 알 수 있어 따로 알리지 않습니다.
      Navigator.pop(context);
    } else {
      setState(() {
        _sending = false;
        _error = failed ?? '초대하지 못했어요';
      });
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: AppColors.background,
    appBar: friendAppBar(context, '멤버 초대'),
    body: SafeArea(
      top: false,
      child: ListenableBuilder(
        listenable: widget.friends,
        builder: (context, _) => ListView(
          padding: const EdgeInsets.fromLTRB(24, 12, 24, 24),
          children: [
            Text(
              '${widget.crew.name}에 초대할 친구를 골라주세요',
              style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 16),
            CrewFriendPicker(
              friends: widget.friends,
              selected: _selected,
              members: widget.crew.members.toSet(),
              invited: _invited,
              onToggle: (uid) =>
                  setState(() => _selected.remove(uid) || _selected.add(uid)),
            ),
            const SizedBox(height: 32),
            FriendSheetButton(
              label: _sending
                  ? '보내는 중…'
                  : _selected.isEmpty
                  ? '초대하기'
                  : '${_selected.length}명 초대하기',
              filled: true,
              onPressed: _selected.isEmpty || _sending ? null : _send,
            ),
            InlineNotice(_error, textAlign: TextAlign.center),
          ],
        ),
      ),
    ),
  );
}
