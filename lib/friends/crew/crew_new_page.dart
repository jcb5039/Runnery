import 'dart:async';

import 'package:flutter/cupertino.dart'
    show
        CupertinoDatePicker,
        CupertinoDatePickerMode,
        CupertinoTheme,
        CupertinoThemeData;
import 'package:flutter/material.dart';

import '../../design_system/app_colors.dart';
import '../../design_system/inline_notice.dart';
import '../data/crew_store.dart';
import '../data/friend_store.dart';
import '../feed/feed_menu.dart' show FriendSheetFrame, showFriendSheet;
import '../widgets/friend_widgets.dart';
import 'crew_room_page.dart';

/// 17-7-1 크루 만들기 · 정보(1/2): 이름(20자), 소개(60자), 주로 달리는 곳, 정기 모임(요일·시각),
/// 공개 설정과 가입 승인. 대표 사진은 사진 서버가 없어 넣지 않고 이름 첫 글자로 보여 줍니다(2026-12-02 결정).
/// '다음'을 누르면 17-7-2 친구 초대(2/2)로 가고, 거기서 크루를 만듭니다.
class CrewNewPage extends StatefulWidget {
  const CrewNewPage({super.key, required this.friends, this.store});

  final FriendStore friends;

  /// 테스트에서만 넣습니다. 없으면 앱 전체 저장소를 씁니다.
  final CrewStore? store;

  @override
  State<CrewNewPage> createState() => _CrewNewPageState();
}

class _CrewNewPageState extends State<CrewNewPage> {
  final _name = TextEditingController();
  final _intro = TextEditingController();
  final _place = TextEditingController();
  final Set<int> _days = {};
  int? _minutes;
  bool _public = false, _approval = true;

  @override
  void initState() {
    super.initState();
    unawaited(widget.friends.refresh());
    for (final c in [_name, _intro, _place]) {
      c.addListener(() => setState(() {}));
    }
  }

  @override
  void dispose() {
    _name.dispose();
    _intro.dispose();
    _place.dispose();
    super.dispose();
  }

  CrewInfo get _info => CrewInfo(
    intro: _intro.text.trim(),
    place: _place.text.trim(),
    days: {..._days},
    minutes: _minutes,
    isPublic: _public,
    approval: _approval,
  );

  void _next() => Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => CrewNewInvitePage(
        name: _name.text.trim(),
        info: _info,
        friends: widget.friends,
        store: widget.store,
      ),
    ),
  );

  Future<void> _pickTime() async {
    var picked = _minutes ?? 7 * 60;
    final ok = await showFriendSheet<bool>(
      context,
      (context) => FriendSheetFrame(
        children: [
          const SizedBox(height: 22),
          const Text(
            '정기 모임 시각',
            style: TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.w700,
              height: 1.3,
              letterSpacing: -0.4,
            ),
          ),
          SizedBox(
            height: 200,
            child: CupertinoTheme(
              data: CupertinoThemeData(
                brightness: AppColors.isDark
                    ? Brightness.dark
                    : Brightness.light,
              ),
              child: CupertinoDatePicker(
                mode: CupertinoDatePickerMode.time,
                minuteInterval: 10,
                initialDateTime: DateTime(2026, 1, 1, 0, picked - picked % 10),
                onDateTimeChanged: (t) => picked = t.hour * 60 + t.minute,
              ),
            ),
          ),
          const SizedBox(height: 10),
          FriendSheetButton(
            label: '확인',
            filled: true,
            height: 56,
            onPressed: () => Navigator.pop(context, true),
          ),
        ],
      ),
    );
    if (ok == true && mounted) setState(() => _minutes = picked);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: AppColors.background,
    appBar: friendAppBar(context, '크루 만들기', actions: [_StepLabel('1/2')]),
    body: Column(
      children: [
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(24, 16, 24, 24),
            children: [
              _label('크루 이름'),
              const SizedBox(height: 10),
              _lineField(_name, hint: '예: 여의도 퇴근런', max: Crew.maxName),
              const SizedBox(height: 26),
              _label('소개'),
              const SizedBox(height: 10),
              _boxField(
                _intro,
                hint: '어떤 크루인지 짧게 알려 주세요',
                max: CrewInfo.maxIntro,
                lines: 3,
              ),
              const SizedBox(height: 8),
              _count(_intro, CrewInfo.maxIntro),
              const SizedBox(height: 34),
              const FriendSectionHeader(title: '활동', meta: '나중에 바꿀 수 있어요'),
              const SizedBox(height: 18),
              _label('주로 달리는 곳'),
              const SizedBox(height: 10),
              _boxField(_place, hint: '예: 여의도 한강공원', max: CrewInfo.maxPlace),
              const SizedBox(height: 24),
              _label('정기 모임'),
              const SizedBox(height: 10),
              Row(
                children: [
                  for (final (i, d) in CrewInfo.dayNames.indexed) ...[
                    if (i > 0) const SizedBox(width: 6),
                    Expanded(child: _dayChip(i, d)),
                  ],
                ],
              ),
              const SizedBox(height: 10),
              _timeButton(),
              const SizedBox(height: 34),
              const FriendSectionHeader(title: '공개 설정'),
              const SizedBox(height: 16),
              _visibility(
                public: true,
                title: '공개 크루',
                body: '누구나 크루를 찾아보고 가입을 신청할 수 있어요',
              ),
              const SizedBox(height: 8),
              _visibility(
                public: false,
                title: '비공개 크루',
                body: '초대받은 사람만 들어올 수 있어요',
              ),
              if (_public) ...[
                const SizedBox(height: 14),
                Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            '가입 승인',
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w500,
                              height: 1.2,
                              letterSpacing: -0.24,
                            ),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            '크루장이 승인해야 크루에 들어올 수 있어요',
                            style: TextStyle(
                              fontSize: 12,
                              height: 1.3,
                              color: AppColors.textTertiary,
                            ),
                          ),
                        ],
                      ),
                    ),
                    // 설정 화면의 스위치와 같은 모양(흰 바탕·검은 동그라미).
                    Switch(
                      value: _approval,
                      onChanged: (v) => setState(() => _approval = v),
                      activeTrackColor: AppColors.textPrimary,
                      activeThumbColor: AppColors.background,
                      inactiveTrackColor: AppColors.divider,
                      inactiveThumbColor: AppColors.textSecondary,
                      trackOutlineColor: const WidgetStatePropertyAll(
                        Colors.transparent,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  '크루 찾기와 가입 신청은 준비 중이에요. 지금은 초대나 초대 코드로만 들어올 수 있어요.',
                  style: TextStyle(
                    fontSize: 12,
                    height: 1.45,
                    color: AppColors.textTertiary,
                  ),
                ),
              ],
            ],
          ),
        ),
        _BottomButton(
          label: '다음',
          onPressed: _name.text.trim().isEmpty ? null : _next,
        ),
      ],
    ),
  );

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

  Widget _count(TextEditingController c, int max) => Align(
    alignment: Alignment.centerRight,
    child: Text(
      '${c.text.characters.length}/$max',
      style: TextStyle(fontSize: 12, color: AppColors.textTertiary),
    ),
  );

  /// 크루 이름: 아래 선만 있는 칸, 오른쪽에 글자 수.
  Widget _lineField(
    TextEditingController c, {
    required String hint,
    required int max,
  }) => Container(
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
            textInputAction: TextInputAction.next,
            style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w500),
            decoration: InputDecoration(
              isCollapsed: true,
              border: InputBorder.none,
              counterText: '',
              hintText: hint,
              hintStyle: TextStyle(color: AppColors.textTertiary),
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

  /// 테두리 상자 칸(모서리 16).
  Widget _boxField(
    TextEditingController c, {
    required String hint,
    required int max,
    int lines = 1,
  }) => TextField(
    controller: c,
    maxLength: max,
    minLines: lines,
    maxLines: lines,
    style: const TextStyle(fontSize: 15, height: 1.5, letterSpacing: -0.15),
    decoration: InputDecoration(
      counterText: '',
      hintText: hint,
      hintStyle: TextStyle(color: AppColors.textTertiary),
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: BorderSide(color: AppColors.borderControl),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: BorderSide(color: AppColors.textPrimary),
      ),
    ),
  );

  /// 요일 동그라미(높이 44). 고르면 흰 바탕.
  Widget _dayChip(int day, String label) {
    final on = _days.contains(day);
    return Semantics(
      button: true,
      selected: on,
      label: '$label요일',
      excludeSemantics: true,
      child: GestureDetector(
        onTap: () => setState(() => _days.remove(day) || _days.add(day)),
        child: Container(
          height: 44,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: on ? AppColors.textPrimary : Colors.transparent,
            borderRadius: BorderRadius.circular(999),
            border: Border.all(
              color: on ? AppColors.textPrimary : AppColors.borderDefault,
            ),
          ),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 14,
              height: 1,
              fontWeight: on ? FontWeight.w700 : FontWeight.w500,
              color: on ? AppColors.background : AppColors.textSecondary,
            ),
          ),
        ),
      ),
    );
  }

  /// 정기 모임 시각 고르기(높이 52, 테두리 상자).
  Widget _timeButton() => Semantics(
    button: true,
    label: '정기 모임 시각 고르기',
    excludeSemantics: true,
    child: GestureDetector(
      onTap: _pickTime,
      child: Container(
        height: 52,
        padding: const EdgeInsets.only(left: 16, right: 14),
        decoration: BoxDecoration(
          border: Border.all(color: AppColors.borderDefault),
          borderRadius: BorderRadius.circular(16),
        ),
        child: Row(
          children: [
            Expanded(
              child: Text(
                switch (_minutes) {
                  final m? => CrewInfo.clockWords(m, dropZero: false),
                  null => '시각 고르기',
                },
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w500,
                  height: 1,
                  color: _minutes == null
                      ? AppColors.textTertiary
                      : AppColors.textPrimary,
                ),
              ),
            ),
            FriendIcon(
              FriendIconKind.chevronRight,
              size: 18,
              color: AppColors.textTertiary,
              strokeWidth: 1.5,
            ),
          ],
        ),
      ),
    ),
  );

  /// 공개·비공개 고르기 카드. 고르면 흰 테두리와 채운 동그라미.
  Widget _visibility({
    required bool public,
    required String title,
    required String body,
  }) {
    final on = _public == public;
    return Semantics(
      button: true,
      selected: on,
      label: title,
      excludeSemantics: true,
      child: GestureDetector(
        onTap: () => setState(() => _public = public),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: on ? AppColors.textPrimary : AppColors.borderDefault,
              width: on ? 1.5 : 1,
            ),
          ),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        height: 1,
                        letterSpacing: -0.22,
                      ),
                    ),
                    const SizedBox(height: 7),
                    Text(
                      body,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w500,
                        height: 1.35,
                        color: AppColors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              Container(
                width: 22,
                height: 22,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: on ? AppColors.textPrimary : AppColors.borderControl,
                    width: on ? 7 : 1.5,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 제목 줄 오른쪽 '1/2'.
class _StepLabel extends StatelessWidget {
  const _StepLabel(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Center(
    child: Text(
      text,
      style: TextStyle(
        fontSize: 13,
        fontWeight: FontWeight.w600,
        color: AppColors.textTertiary,
      ),
    ),
  );
}

/// 화면 아래 고정 버튼(높이 60). 실패 이유는 버튼 바로 위에 빨간 글씨로.
class _BottomButton extends StatelessWidget {
  const _BottomButton({required this.label, this.onPressed, this.error});

  final String label;
  final VoidCallback? onPressed;
  final String? error;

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

/// 17-7-2 크루 만들기 · 친구 초대(2/2): 함께할 친구를 고르고 크루를 만듭니다(나중에 채팅방에서도 초대 가능).
/// 시안의 '초대 링크'는 앱을 여는 링크가 없어, 만든 뒤 채팅방 메뉴의 초대 코드로 안내합니다.
class CrewNewInvitePage extends StatefulWidget {
  const CrewNewInvitePage({
    super.key,
    required this.name,
    required this.info,
    required this.friends,
    this.store,
  });

  final String name;
  final CrewInfo info;
  final FriendStore friends;
  final CrewStore? store;

  @override
  State<CrewNewInvitePage> createState() => _CrewNewInvitePageState();
}

class _CrewNewInvitePageState extends State<CrewNewInvitePage> {
  CrewStore get _store => widget.store ?? CrewStore.instance;

  final _search = TextEditingController();
  final Set<String> _selected = {};
  bool _sending = false;

  /// 만들지 못한 이유. 만들기 버튼 바로 위에 빨간 글씨로 보여 줍니다.
  String? _error;

  @override
  void initState() {
    super.initState();
    _search.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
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
      final id = await _store.create(widget.name, chosen, info: widget.info);
      if (!mounted) return;
      // 1단계 화면까지 닫고 채팅방을 엽니다.
      final nav = Navigator.of(context)..pop();
      await nav.pushReplacement(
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
      appBar: friendAppBar(
        context,
        '친구 초대',
        actions: [const _StepLabel('2/2')],
      ),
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
                    const Text(
                      '함께할 친구를 골라 주세요',
                      style: TextStyle(
                        fontSize: 22,
                        fontWeight: FontWeight.w700,
                        height: 1.3,
                        letterSpacing: -0.44,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      '나중에 크루 채팅방에서도 초대할 수 있어요.',
                      style: TextStyle(
                        fontSize: 15,
                        height: 1.5,
                        letterSpacing: -0.15,
                        color: AppColors.textSecondary,
                      ),
                    ),
                    const SizedBox(height: 18),
                    Container(
                      height: 46,
                      decoration: BoxDecoration(
                        border: Border(
                          bottom: BorderSide(color: AppColors.borderControl),
                        ),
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
                              style: const TextStyle(
                                fontSize: 17,
                                fontWeight: FontWeight.w500,
                              ),
                              decoration: InputDecoration(
                                isCollapsed: true,
                                border: InputBorder.none,
                                hintText: '친구 이름 검색',
                                hintStyle: TextStyle(
                                  color: AppColors.textTertiary,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 26),
                    FriendSectionHeader(
                      title: '내 친구',
                      meta: n > 0 ? '$n명 골랐어요' : '골라 주세요',
                    ),
                    const SizedBox(height: 6),
                    if (widget.friends.friends.isEmpty)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 20),
                        child: Text(
                          widget.friends.loading
                              ? '불러오는 중이에요'
                              : '아직 친구가 없어요. 크루를 먼저 만들고 초대 코드로 불러도 돼요.',
                          style: TextStyle(color: AppColors.textSecondary),
                        ),
                      )
                    else
                      for (final (i, f) in list.indexed)
                        _pick(f, first: i == 0),
                    const SizedBox(height: 24),
                    Container(
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: AppColors.card,
                        borderRadius: BorderRadius.circular(16),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            '초대 코드로 부르기',
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
                              height: 1.2,
                              letterSpacing: -0.22,
                            ),
                          ),
                          const SizedBox(height: 7),
                          Text(
                            '친구가 아닌 사람도 초대 코드로 들어올 수 있어요. 크루를 만든 뒤 채팅방 메뉴에서 코드를 복사해 보내 주세요.',
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w500,
                              height: 1.35,
                              color: AppColors.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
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
            error: _error,
            onPressed: _sending ? null : _create,
          ),
        ],
      ),
    );
  }

  /// 친구 한 줄: 얼굴, 이름·@아이디, 오른쪽 동그라미(고르면 흰 바탕에 ✓).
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
              FriendAvatar(initial: f.initial),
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
                    const SizedBox(height: 6),
                    Text(
                      '@${f.id}',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w500,
                        height: 1,
                        color: AppColors.textTertiary,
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
                  color: on ? AppColors.textPrimary : Colors.transparent,
                  border: on
                      ? null
                      : Border.all(color: AppColors.borderControl, width: 1.5),
                ),
                child: on
                    ? FriendIcon(
                        FriendIconKind.check,
                        size: 14,
                        color: AppColors.background,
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
            ? '먼저 친구를 추가해 주세요'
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
              '${widget.crew.name}에 초대할 친구를 골라 주세요',
              style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 6),
            Text(
              '친구가 알림에서 수락하면 크루에 들어와요. 흐린 친구는 이미 초대했어요.',
              style: TextStyle(fontSize: 12, color: AppColors.textTertiary),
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
