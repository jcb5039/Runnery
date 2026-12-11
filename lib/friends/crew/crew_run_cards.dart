part of 'crew_run_pages.dart';

/// 이름표 동그라미: 고른 색 바탕에 이름 첫 글자.
class CrewRunTag extends StatelessWidget {
  const CrewRunTag({
    super.key,
    required this.initial,
    required this.color,
    this.size = 40,
  });

  final String initial;
  final int color;
  final double size;

  @override
  Widget build(BuildContext context) {
    final c = crewRunColor(color);
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(shape: BoxShape.circle, color: c),
      child: Text(
        initial,
        style: TextStyle(
          fontSize: size * .4,
          fontWeight: FontWeight.w700,
          color: _onColor(c),
        ),
      ),
    );
  }
}

/// 17-9 'OO 크루 러닝' 만들기(채팅방 위로 올라오는 창): 제목을 정하면 크루 채팅방에 모집 카드가 올라갑니다.
/// 만들면 모집 번호를 돌려주며 닫히고, 채팅방이 대기실을 엽니다.
Future<String?> showCrewRunTitleSheet(
  BuildContext context, {
  required String crewId,
  CrewStore? store,
}) => showModalBottomSheet<String>(
  context: context,
  isScrollControlled: true,
  backgroundColor: AppColors.card,
  barrierColor: const Color(0xA8000000),
  shape: RoundedRectangleBorder(
    side: BorderSide(color: AppColors.borderDefault),
    borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
  ),
  builder: (_) => _CrewRunTitleSheet(crewId: crewId, store: store),
);

class _CrewRunTitleSheet extends StatefulWidget {
  const _CrewRunTitleSheet({required this.crewId, this.store});

  final String crewId;
  final CrewStore? store;

  @override
  State<_CrewRunTitleSheet> createState() => _CrewRunTitleSheetState();
}

class _CrewRunTitleSheetState extends State<_CrewRunTitleSheet> {
  CrewStore get _store => widget.store ?? CrewStore.instance;
  final _title = TextEditingController();
  bool _sending = false;

  /// '20명 이상'(큰 모집)을 골랐는지.
  bool _big = false;

  /// 조 이름 칸. 크루에 기억한 지난번 이름이 있으면 그것으로, 없으면 '1조, 2조'로 채웁니다.
  late final List<TextEditingController> _groups = [
    for (final name in _savedGroups()) TextEditingController(text: name),
  ];

  /// 조 이름 칸마다 입력 중인지 알려고 둡니다(입력 중에는 '터치하여 이름 변경'을 숨김).
  late final List<FocusNode> _groupFocus = [
    for (final _ in _groups) _newFocus(),
  ];

  FocusNode _newFocus() => FocusNode()..addListener(() => setState(() {}));

  /// 열지 못한 이유. 만들기 버튼 바로 아래에 빨간 글씨로 보여 줍니다.
  String? _error;

  List<String> _savedGroups() {
    final saved = _store.byId(widget.crewId)?.runGroups ?? const [];
    return saved.length >= CrewRun.minGroups &&
            saved.length <= CrewRun.maxGroups
        ? saved
        : CrewRun.defaultGroups;
  }

  @override
  void dispose() {
    _title.dispose();
    for (final c in _groups) {
      c.dispose();
    }
    for (final f in _groupFocus) {
      f.dispose();
    }
    super.dispose();
  }

  bool get _ready =>
      _title.text.trim().isNotEmpty &&
      (!_big || _groups.every((c) => c.text.trim().isNotEmpty));

  Future<void> _create() async {
    if (_sending || !_ready) return;
    setState(() {
      _sending = true;
      _error = null;
    });
    try {
      final id = await _store.openRun(
        widget.crewId,
        _title.text,
        groups: _big ? [for (final c in _groups) c.text] : null,
      );
      if (mounted) Navigator.pop(context, id);
    } on FriendException catch (e) {
      if (mounted) {
        setState(() {
          _sending = false;
          _error = e.message;
        });
      }
    }
  }

  void _addGroup() {
    if (_groups.length >= CrewRun.maxGroups) return;
    setState(() {
      _groups.add(TextEditingController(text: '${_groups.length + 1}조'));
      _groupFocus.add(_newFocus());
    });
  }

  void _removeGroup(int i) {
    if (_groups.length <= CrewRun.minGroups) return;
    setState(() {
      _groups.removeAt(i).dispose();
      _groupFocus.removeAt(i).dispose();
    });
  }

  TextStyle get _label => TextStyle(
    fontSize: 13,
    fontWeight: FontWeight.w600,
    height: 1,
    color: AppColors.textSecondary,
  );

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
    child: SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(24, 10, 24, 16),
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
            // 'OO 크루 러닝'(2026-12-05 사용자 요청, 기록 목록의 'OO 크루'와 같은 띄어쓰기).
            Text(
              '${_store.byId(widget.crewId)?.name ?? ''} 크루 러닝'.trim(),
              style: const TextStyle(
                fontSize: 22,
                fontWeight: FontWeight.w700,
                height: 1.3,
                letterSpacing: -0.44,
              ),
            ),
            const SizedBox(height: 26),
            Text('제목', style: _label),
            const SizedBox(height: 10),
            TextField(
              controller: _title,
              autofocus: true,
              maxLength: CrewRun.maxTitle,
              buildCounter: (
                _, {
                required currentLength,
                required isFocused,
                maxLength,
              }) => null,
              onChanged: (_) => setState(() {}),
              onSubmitted: (_) => _create(),
              style: const TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w500,
                letterSpacing: -0.17,
              ),
              cursorColor: AppColors.textPrimary,
              decoration: InputDecoration(
                hintText: '제목을 입력해주세요',
                hintStyle: TextStyle(color: AppColors.textTertiary),
                isDense: true,
                contentPadding: const EdgeInsets.symmetric(vertical: 12),
                enabledBorder: UnderlineInputBorder(
                  borderSide: BorderSide(
                    color: AppColors.textPrimary,
                    width: 2,
                  ),
                ),
                focusedBorder: UnderlineInputBorder(
                  borderSide: BorderSide(
                    color: AppColors.textPrimary,
                    width: 2,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 22),
            Text('인원', style: _label),
            const SizedBox(height: 10),
            CrewPillTabs(
              labels: const ['20명 이하', '20명 이상'],
              selected: _big ? 1 : 0,
              onSelect: (i) => setState(() => _big = i == 1),
            ),
            if (_big) ...[
              const SizedBox(height: 22),
              Row(
                children: [
                  Expanded(child: Text('조 이름', style: _label)),
                  Text(
                    '${_groups.length}개 조',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w500,
                      height: 1,
                      color: AppColors.textTertiary,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              for (final (i, c) in _groups.indexed) _groupRow(i, c),
              if (_groups.length < CrewRun.maxGroups)
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    onPressed: _addGroup,
                    icon: Icon(
                      Icons.add,
                      size: 18,
                      color: AppColors.textPrimary,
                    ),
                    label: const Text('조 추가'),
                    style: TextButton.styleFrom(
                      foregroundColor: AppColors.textPrimary,
                      padding: EdgeInsets.zero,
                      minimumSize: const Size(0, 44),
                      textStyle: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
            ],
            const SizedBox(height: 18),
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: AppColors.background,
                border: Border.all(color: AppColors.divider),
                borderRadius: BorderRadius.circular(16),
              ),
              child: Row(
                children: [
                  FriendIcon(
                    FriendIconKind.people,
                    size: 18,
                    color: AppColors.textSecondary,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      _big
                          ? '최대 ${_groups.length * CrewRun.groupMax}명 · 한 조에 ${CrewRun.groupMax}명까지 함께 달려요'
                          : '최대 ${CrewRun.maxRunners}명까지 함께 달릴 수 있어요',
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w500,
                        height: 1.4,
                        letterSpacing: -0.14,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 22),
            FriendSheetButton(
              label: _sending ? '만드는 중…' : '만들기',
              filled: true,
              height: 56,
              onPressed: !_ready || _sending ? null : _create,
            ),
            InlineNotice(_error, textAlign: TextAlign.center),
          ],
        ),
      ),
    ),
  );

  /// 조 이름 한 줄: 번호 · 이름 칸 · 지우기(3개 이상일 때).
  Widget _groupRow(int i, TextEditingController c) => Container(
    height: 52,
    decoration: BoxDecoration(
      border: Border(bottom: BorderSide(color: AppColors.divider)),
    ),
    child: Row(
      children: [
        SizedBox(
          width: 22,
          child: Text(
            '${i + 1}',
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: AppColors.textTertiary,
            ),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: TextField(
            controller: c,
            focusNode: _groupFocus[i],
            maxLength: CrewRun.maxGroupName,
            buildCounter: (
              _, {
              required currentLength,
              required isFocused,
              maxLength,
            }) => null,
            onChanged: (_) => setState(() {}),
            style: const TextStyle(
              fontSize: 17,
              fontWeight: FontWeight.w500,
              letterSpacing: -0.17,
            ),
            cursorColor: AppColors.textPrimary,
            decoration: InputDecoration(
              hintText: '조 이름',
              hintStyle: TextStyle(color: AppColors.textTertiary),
              isDense: true,
              border: InputBorder.none,
              contentPadding: EdgeInsets.zero,
            ),
          ),
        ),
        // 이름을 바꿀 수 있다는 흐린 안내. 입력하는 동안에는 숨겨 긴 이름과 겹치지 않게 합니다.
        if (!_groupFocus[i].hasFocus)
          Text(
            '터치하여 이름 변경',
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w500,
              color: AppColors.textTertiary.withValues(alpha: 0.7),
            ),
          ),
        if (_groups.length > CrewRun.minGroups)
          IconButton(
            tooltip: '${c.text.isEmpty ? '${i + 1}번째 조' : c.text} 지우기',
            onPressed: () => _removeGroup(i),
            icon: Icon(Icons.close, size: 18, color: AppColors.textTertiary),
          ),
      ],
    ),
  );
}

/// 알약 모양 고르기 줄(높이 40, 테두리 알약 안에 고른 칸만 채움). 기록 보기의 '종합 · 페이스순'과 같은 모양입니다.
/// 크루 러닝 만들기의 '20명 이하 / 20명 이상', 기록 보기의 조 고르기에 씁니다.
class CrewPillTabs extends StatelessWidget {
  const CrewPillTabs({
    super.key,
    required this.labels,
    required this.selected,
    required this.onSelect,
  });

  final List<String> labels;
  final int selected;
  final ValueChanged<int> onSelect;

  @override
  Widget build(BuildContext context) => Container(
    height: 40,
    padding: const EdgeInsets.all(3),
    decoration: BoxDecoration(
      border: Border.all(color: AppColors.borderDefault),
      borderRadius: BorderRadius.circular(999),
    ),
    child: Row(
      children: [
        for (final (i, label) in labels.indexed) ...[
          if (i > 0) const SizedBox(width: 2),
          Expanded(
            child: Semantics(
              button: true,
              selected: i == selected,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => onSelect(i),
                child: Container(
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: i == selected
                        ? AppColors.textPrimary
                        : Colors.transparent,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 14,
                      height: 1,
                      letterSpacing: -0.14,
                      fontWeight: i == selected
                          ? FontWeight.w700
                          : FontWeight.w500,
                      color: i == selected
                          ? AppColors.background
                          : AppColors.textSecondary,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ],
    ),
  );
}

/// 결과 카드가 맨 아래에 따로 올라간 뒤의 원래 모집 카드: '끝난 러닝이에요 · 제목' 한 줄(2026-12-11).
/// 누르면 기록 보기로 갑니다.
class _EndedLine extends StatelessWidget {
  const _EndedLine({required this.title, required this.mine, this.onTap});

  final String title;
  final bool mine;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.only(
      topLeft: Radius.circular(mine ? 16 : 4),
      topRight: Radius.circular(mine ? 4 : 16),
      bottomLeft: const Radius.circular(16),
      bottomRight: const Radius.circular(16),
    );
    return Material(
      color: AppColors.card,
      shape: RoundedRectangleBorder(
        borderRadius: radius,
        side: BorderSide(color: AppColors.divider),
      ),
      child: InkWell(
        borderRadius: radius,
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              FriendIcon(
                FriendIconKind.people,
                size: 14,
                color: AppColors.textTertiary,
              ),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  '끝난 러닝이에요 · $title',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w500,
                    color: AppColors.textSecondary,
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

/// 17-10 채팅방의 모집 카드: 제목, 연 사람·시각, 참여한 사람, 인원, 참여 버튼. 모집 문서를 지켜봅니다.
/// 출발하면 '러닝 진행 중'(버튼 없음), 팀 달리기가 끝나면 [CrewRunDoneCard]로 바뀝니다.
class CrewRunCard extends StatelessWidget {
  const CrewRunCard({
    super.key,
    required this.crewId,
    required this.runId,
    required this.title,
    required this.at,
    required this.store,
    required this.onJoin,
    required this.onOpen,
    this.onRecord,
    this.onEndTeam,
    this.joining = false,
    this.ending = false,
    this.mine = false,
    this.opening = false,
  });

  final String crewId, runId, title;

  /// 모집을 열 때 올라간 카드면 true. 팀이 끝나 서버가 맨 아래에 결과 카드를 새로 올렸으면([CrewRun.doneCard])
  /// 이 카드는 한 줄로 줄입니다(2026-12-11). 맨 아래 결과 카드(공유 카드)는 false.
  final bool opening;
  final DateTime at;
  final CrewStore store;

  /// 팀 끝내기(러닝 진행 중이고 내가 팀 끝내기를 맡았을 때만 버튼이 보임, 2026-12-07 시안 B안).
  /// 결과 화면에서 그냥 나왔어도 채팅방에서 팀을 끝낼 수 있게 합니다.
  final ValueChanged<CrewRun>? onEndTeam;

  /// 참여를 보내는 중이면 true('들어가는 중', 몰리면 앱이 몇 번 다시 보내서 몇 초 걸림).
  final bool joining;

  /// 팀 끝내기를 보내는 중이면 true(버튼을 누를 수 없음).
  final bool ending;

  /// 참여 버튼(아직 참여하지 않았을 때).
  final ValueChanged<CrewRun> onJoin;

  /// 대기실로 가기(이미 참여했을 때).
  final ValueChanged<CrewRun> onOpen;

  /// 기록 보기(팀 달리기가 끝났을 때 카드를 누르면). 없으면 눌러도 아무 일이 없습니다.
  final ValueChanged<CrewRun>? onRecord;

  /// 내가 연 모집이면 true(오른쪽 말풍선 모양).
  final bool mine;

  @override
  Widget build(BuildContext context) => StreamBuilder<CrewRun?>(
    stream: store.watchRun(crewId, runId),
    builder: (context, snapshot) {
      final run = snapshot.data;
      final me = store.me?.uid ?? '';
      // 결과 카드가 맨 아래에 새로 올라갔으면 원래 모집 카드는 한 줄로 줄입니다(2026-12-11).
      if (run != null && run.isEnded && run.doneCard && opening) {
        return _EndedLine(
          title: run.title,
          mine: mine,
          onTap: onRecord == null ? null : () => onRecord!(run),
        );
      }
      // 팀 달리기가 끝나면 경로 그림과 기록 요약을 담은 작은 카드로 바뀝니다(2026-12-05, 시안 E).
      if (run != null && run.isEnded) {
        return CrewRunDoneCard(
          run: run,
          store: store,
          onTap: onRecord == null ? null : () => onRecord!(run),
          mine: mine,
        );
      }
      final joined = run != null && run.members.contains(me);
      // (상태 글자, 버튼, 상태 점이 주황인지)
      final (status, action, live) = switch (run) {
        null => ('불러오는 중', null, false),
        _ when run.status == CrewRunStatus.closed => ('모집이 닫혔어요', null, false),
        // 출발한 뒤에는 누구도 새로 들어갈 수 없어 버튼을 두지 않습니다.
        _ when run.isStarted => ('러닝 진행 중', null, true),
        _ when joined => ('모으는 중', '대기실로 가기', true),
        _ when run.isFull => ('자리가 다 찼어요', null, false),
        _ => ('모으는 중', '참여', true),
      };
      final running = run == null || !run.isStarted
          ? 0
          : run.stillRunning.length;
      final caption = TextStyle(
        fontSize: 12,
        fontWeight: FontWeight.w500,
        height: 1.45,
        letterSpacing: -0.06,
        color: AppColors.textTertiary,
      );
      // 17-10: 폭 260의 말풍선 카드(연 사람 쪽 모서리만 4).
      return Container(
        width: 260,
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: AppColors.card,
          border: Border.all(color: AppColors.divider),
          borderRadius: mine
              ? const BorderRadius.only(
                  topLeft: Radius.circular(16),
                  topRight: Radius.circular(4),
                  bottomLeft: Radius.circular(16),
                  bottomRight: Radius.circular(16),
                )
              : const BorderRadius.only(
                  topLeft: Radius.circular(4),
                  topRight: Radius.circular(16),
                  bottomLeft: Radius.circular(16),
                  bottomRight: Radius.circular(16),
                ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                FriendIcon(
                  FriendIconKind.people,
                  size: 16,
                  color: AppColors.primaryText,
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    '함께 달리기',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      height: 1,
                      letterSpacing: -0.06,
                      color: AppColors.primaryText,
                    ),
                  ),
                ),
                // 상태(모으는 중·러닝 진행 중 등)는 맨 위 오른쪽 끝에 둡니다. 얼굴 줄에 함께 두면
                // 5명부터 'N/10명 참여'가 잘려서 옮겼어요(2026-12-03, QA.md BUG-01).
                if (run != null) ...[
                  Container(
                    width: 7,
                    height: 7,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: live ? AppColors.primary : AppColors.textTertiary,
                    ),
                  ),
                  const SizedBox(width: 5),
                  Text(
                    status,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      height: 1,
                      color: live
                          ? AppColors.primaryText
                          : AppColors.textTertiary,
                    ),
                  ),
                ],
              ],
            ),
            const SizedBox(height: 10),
            Text(
              title,
              style: const TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w700,
                height: 1.3,
                letterSpacing: -0.36,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              '${run == null ? '' : '${store.nameOf(run.host)} 님이 열었어요 · '}${clockText(at)}',
              style: caption.copyWith(height: 1.4),
            ),
            if (run != null) ...[
              const SizedBox(height: 14),
              Row(
                children: [
                  // 얼굴(최대 5개)을 8씩 겹쳐 놓습니다. 겹친 만큼 줄인 폭의 칸에 위치를 정해 놓아서
                  // 간격이 음수가 되지 않아요(예전에는 3명부터 음수 폭이라 화면이 깨졌어요, QA.md BUG-01).
                  if (run.members.isNotEmpty)
                    SizedBox(
                      width: 28 + 20.0 * (run.members.take(5).length - 1),
                      height: 28,
                      child: Stack(
                        clipBehavior: Clip.none,
                        children: [
                          for (final (i, uid) in run.members.take(5).indexed)
                            Positioned(
                              left: 20.0 * i,
                              child: Container(
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  boxShadow: [
                                    BoxShadow(
                                      color: AppColors.card,
                                      spreadRadius: 2,
                                    ),
                                  ],
                                ),
                                child: FriendAvatar(
                                  initial: store.person(uid)?.initial ?? '·',
                                  photo: store.person(uid)?.photo,
                                  size: 28,
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      '${run.members.length}/${run.capacity}명 참여',
                      maxLines: 1,
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        height: 1,
                        letterSpacing: -0.13,
                      ),
                    ),
                  ),
                ],
              ),
              // 큰 모집은 조 이름을 보여 줍니다. 길면 한 줄에서 '…'로 줄여요(2026-12-08 사용자 결정 B안).
              if (run.isBig) ...[
                const SizedBox(height: 8),
                Text(
                  run.groups.join(' · '),
                  style: caption,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
              if (running > 0) ...[
                const SizedBox(height: 10),
                // B안(2026-12-07): 팀 끝내기를 맡은 사람에게만, 아직 달리는 다른 팀원이 있을 때 줄 오른쪽 끝에.
                if (onEndTeam != null &&
                    run.teamLead == me &&
                    run.stillRunning.any((m) => m != me))
                  Row(
                    children: [
                      Expanded(
                        child: Text('$running명이 함께 달리고 있어요', style: caption),
                      ),
                      const SizedBox(width: 8),
                      // 결과 화면과 같은 빨간 바탕·검정 글씨(2026-12-08 사용자 결정 C안: 확인 창은 그대로).
                      FriendPillButton(
                        label: '팀 끝내기',
                        fillColor: AppColors.teamEnd,
                        textColor: const Color(0xFF0B0B0B),
                        onPressed: ending ? null : () => onEndTeam!(run),
                      ),
                    ],
                  )
                else
                  Text('$running명이 함께 달리고 있어요', style: caption),
              ],
            ],
            if (run != null && action != null) ...[
              const SizedBox(height: 14),
              SizedBox(
                width: double.infinity,
                height: 44,
                child: FilledButton(
                  onPressed: joining
                      ? null
                      : () => joined ? onOpen(run) : onJoin(run),
                  style: FilledButton.styleFrom(
                    backgroundColor: AppColors.primary,
                    foregroundColor: const Color(0xFF0B0B0B),
                    disabledBackgroundColor: AppColors.primary.withValues(
                      alpha: 0.6,
                    ),
                    disabledForegroundColor: const Color(0xFF0B0B0B),
                    shape: const StadiumBorder(),
                    textStyle: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      letterSpacing: -0.15,
                    ),
                  ),
                  child: joining && !joined
                      ? const Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            SizedBox.square(
                              dimension: 16,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Color(0xFF0B0B0B),
                              ),
                            ),
                            SizedBox(width: 8),
                            Text('들어가는 중'),
                          ],
                        )
                      : Text(action),
                ),
              ),
              if (!joined && run.isOpen) ...[
                const SizedBox(height: 10),
                Text(
                  run.isBig
                      ? '참여하면 대기실에서 들어갈 조를 골라요.'
                      : '참여하면 대기실로 들어가요. ${store.nameOf(run.host)} 님이 러닝 시작을 누르면 다 같이 카운트다운해요.',
                  style: caption,
                ),
              ],
            ],
          ],
        ),
      );
    },
  );
}

/// 팀 달리기가 끝난 모집 카드(2026-12-05, 시안 E). 왼쪽은 달린 사람들의 경로 그림, 오른쪽은
/// '참여함'·'참여 안 함', 출발한 날짜, 제목, 거리·시간·인원입니다. 카드 전체를 누르면 기록 보기로 갑니다.
/// 채팅방의 끝난 모집 카드와 '크루 채팅방에 공유'로 올린 카드가 함께 씁니다.
class CrewRunDoneCard extends StatelessWidget {
  const CrewRunDoneCard({
    super.key,
    required this.run,
    required this.store,
    this.onTap,
    this.mine = false,
  });

  final CrewRun run;
  final CrewStore store;
  final VoidCallback? onTap;

  /// 내가 올린 카드면 true(오른쪽 말풍선 모양).
  final bool mine;

  static const _weekdays = ['월', '화', '수', '목', '금', '토', '일'];

  /// '12월 4일 (금) 오후 7:30'.
  static String dateText(DateTime t) =>
      '${t.month}월 ${t.day}일 (${_weekdays[t.weekday - 1]}) ${clockText(t)}';

  @override
  Widget build(BuildContext context) {
    final me = store.me?.uid ?? '';
    // 실제로 출발해 팀 기록이 남은 사람만 '참여함'입니다(대기실에만 있다 나간 사람은 아님).
    final mineEntry = run.team[me];
    final joined = mineEntry != null;
    final km = joined ? mineEntry.distanceKm : run.teamKm;
    final seconds = joined
        ? mineEntry.movingSeconds
        : run.team.values.fold(0, (a, e) => math.max(a, e.movingSeconds));
    final at = run.startedAt ?? run.createdAt;
    final status = joined ? '참여함' : '참여 안 함';
    final radius = mine
        ? const BorderRadius.only(
            topLeft: Radius.circular(16),
            topRight: Radius.circular(4),
            bottomLeft: Radius.circular(16),
            bottomRight: Radius.circular(16),
          )
        : const BorderRadius.only(
            topLeft: Radius.circular(4),
            topRight: Radius.circular(16),
            bottomLeft: Radius.circular(16),
            bottomRight: Radius.circular(16),
          );
    final numberStyle = TextStyle(
      fontSize: 16,
      fontWeight: FontWeight.w700,
      height: 1.2,
      color: AppColors.textPrimary,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    final unitStyle = TextStyle(
      fontSize: 12,
      fontWeight: FontWeight.w500,
      height: 1.2,
      color: AppColors.textSecondary,
    );
    return Semantics(
      button: onTap != null,
      label: '${run.title}, $status, 기록 보기',
      excludeSemantics: true,
      child: Material(
        color: AppColors.card,
        shape: RoundedRectangleBorder(
          borderRadius: radius,
          side: BorderSide(color: AppColors.divider),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: SizedBox(
            width: 260,
            child: Padding(
              padding: const EdgeInsets.all(10),
              child: Row(
                children: [
                  CrewRunRouteThumb(run: run, store: store),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // 시안 E처럼 '● 참여함 · 날짜'와 숫자 줄은 자르지 않고, 안 들어가면 다음 줄로 넘깁니다.
                        Text.rich(
                          TextSpan(
                            children: [
                              WidgetSpan(
                                alignment: PlaceholderAlignment.middle,
                                child: Container(
                                  width: 7,
                                  height: 7,
                                  margin: const EdgeInsets.only(right: 5),
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    color: AppColors.primary,
                                  ),
                                ),
                              ),
                              TextSpan(
                                text: status,
                                style: TextStyle(
                                  fontWeight: FontWeight.w700,
                                  color: AppColors.primaryText,
                                ),
                              ),
                              if (at != null)
                                TextSpan(
                                  text: ' · ${dateText(at)}',
                                  style: TextStyle(
                                    fontWeight: FontWeight.w500,
                                    color: AppColors.textTertiary,
                                  ),
                                ),
                            ],
                          ),
                          style: const TextStyle(fontSize: 12, height: 1.35),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          run.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.w800,
                            height: 1.3,
                            letterSpacing: -0.34,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Wrap(
                          spacing: 8,
                          runSpacing: 2,
                          crossAxisAlignment: WrapCrossAlignment.end,
                          children: [
                            Text.rich(
                              TextSpan(
                                children: [
                                  TextSpan(
                                    text: km.toStringAsFixed(2),
                                    style: numberStyle,
                                  ),
                                  TextSpan(
                                    text: joined ? ' km 나' : ' km 합계',
                                    style: unitStyle,
                                  ),
                                ],
                              ),
                            ),
                            Text(teamClock(seconds), style: numberStyle),
                            Text('${run.team.length}명', style: unitStyle),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 4),
                  Icon(
                    Icons.chevron_right_rounded,
                    size: 20,
                    color: AppColors.textTertiary,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 끝난 모집의 작은 지도(시안 E, 84). 진짜 지도를 띄우면 채팅방이 무거워져서, 아이폰은 지도 사진을
/// 한 번 만들어 그 위에 각자 고른 색으로 경로를 그립니다(기록 목록 썸네일과 같은 방식). 사진이 만들어지기
/// 전이나 안드로이드·인터넷이 없을 때는 지도 바탕색 위에 경로 선만 그립니다. 경로는 팀이 끝난 뒤 서버가
/// 옮겨 적으므로, 비어 있으면 잠시 뒤 몇 번 더 받아 봅니다. 그동안은 사람 아이콘을 보여 줍니다.
class CrewRunRouteThumb extends StatefulWidget {
  const CrewRunRouteThumb({
    super.key,
    required this.run,
    required this.store,
    this.size = 84,
  });
  final CrewRun run;
  final CrewStore store;
  final double size;

  @override
  State<CrewRunRouteThumb> createState() => _CrewRunRouteThumbState();
}

/// 작은 지도용으로 길의 점을 [max]개까지 고릅니다(처음·끝 점은 꼭 남김). 큰 모집은 100명 × 점 수천 개라
/// 채팅방 카드(84×84)에 다 그리면 느려서, 고르게 건너뛰며 줄입니다(2026-12-05).
List<(double, double)> thinRoutePoints(
  List<(double, double)> points, {
  int max = 60,
}) {
  if (points.length <= max || max < 2) return points;
  final step = (points.length - 1) / (max - 1);
  return [for (var i = 0; i < max; i++) points[(i * step).round()]];
}

class _CrewRunRouteThumbState extends State<CrewRunRouteThumb> {
  /// 그릴 선(사람마다 점을 줄인 길). 길을 받을 때 한 번만 만듭니다.
  List<(Color, List<(double, double)>)> _lines = const [];
  File? _photo;
  Timer? _retry;
  int _tries = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final run = widget.run;
    try {
      final routes = await widget.store.cachedRunRoutes(run.crewId, run.id);
      if (!mounted) return;
      setState(() {
        _lines = [
          for (final m in widget.run.members)
            if (routes[m] case final r? when r.points.length >= 2)
              (crewRunColor(r.color), thinRoutePoints(r.points)),
        ];
      });
      if (_hasLine(routes)) return unawaited(_loadPhoto());
      if (!_justEnded || ++_tries >= 3) return;
    } catch (_) {
      // 인터넷이 없으면 사람 아이콘을 그대로 둡니다.
      if (!mounted || !_justEnded || ++_tries >= 3) return;
    }
    _retry = Timer(const Duration(seconds: 5), _load);
  }

  /// 팀이 막 끝났는지(2분 안). 그때만 서버가 경로를 옮겨 적기를 기다리며 다시 받아 봅니다.
  /// 오래전에 끝났는데 경로가 없으면 짧게 달려 경로가 남지 않은 것이라 다시 받지 않아요.
  bool get _justEnded {
    final ended = widget.run.endedAt;
    return ended != null &&
        DateTime.now().difference(ended) < const Duration(minutes: 2);
  }

  static bool _hasLine(Map<String, CrewRunRoute> routes) =>
      routes.values.any((r) => r.points.length >= 2);

  /// 지도 사진(아이폰만). 다크·라이트 사진은 따로 만듭니다.
  Future<void> _loadPhoto() async {
    final run = widget.run;
    final photo = await RouteThumbnails.instance.forCrewRun(
      '${run.crewId}_${run.id}',
      _lines,
      size: widget.size,
    );
    if (mounted && photo != null) setState(() => _photo = photo);
  }

  @override
  void dispose() {
    _retry?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final lines = _lines;
    final photo = _photo;
    return ClipRRect(
      borderRadius: BorderRadius.circular(14),
      child: Container(
        width: widget.size,
        height: widget.size,
        color: AppColors.mapLand,
        child: photo != null
            ? Image.file(
                photo,
                fit: BoxFit.cover,
                gaplessPlayback: true,
                errorBuilder: (_, _, _) =>
                    CustomPaint(painter: _RunRoutesPainter(lines)),
              )
            : lines.isEmpty
            ? Center(
                child: FriendIcon(
                  FriendIconKind.people,
                  size: 22,
                  color: AppColors.textTertiary,
                ),
              )
            : CustomPaint(painter: _RunRoutesPainter(lines)),
      ),
    );
  }
}

class _RunRoutesPainter extends CustomPainter {
  const _RunRoutesPainter(this.lines);

  /// (색, [(위도, 경도)]) 목록. 앞사람이 아래, 뒷사람이 위에 그려집니다.
  final List<(Color, List<(double, double)>)> lines;

  @override
  void paint(Canvas canvas, Size size) {
    var minLat = double.infinity, maxLat = -double.infinity;
    var minLng = double.infinity, maxLng = -double.infinity;
    for (final (_, pts) in lines) {
      for (final (lat, lng) in pts) {
        minLat = math.min(minLat, lat);
        maxLat = math.max(maxLat, lat);
        minLng = math.min(minLng, lng);
        maxLng = math.max(maxLng, lng);
      }
    }
    // 경도 1도의 길이는 위도에 따라 줄어서, 모양이 찌그러지지 않게 맞춥니다.
    final kx = math.cos((minLat + maxLat) / 2 * math.pi / 180);
    final w = math.max((maxLng - minLng) * kx, 1e-6);
    final h = math.max(maxLat - minLat, 1e-6);
    const pad = 10.0;
    final scale = math.min(
      (size.width - pad * 2) / w,
      (size.height - pad * 2) / h,
    );
    final ox = (size.width - w * scale) / 2, oy = (size.height - h * scale) / 2;
    Offset at((double, double) p) =>
        Offset(ox + (p.$2 - minLng) * kx * scale, oy + (maxLat - p.$1) * scale);
    for (final (color, pts) in lines) {
      final path = Path()..moveTo(at(pts.first).dx, at(pts.first).dy);
      for (final p in pts.skip(1)) {
        final o = at(p);
        path.lineTo(o.dx, o.dy);
      }
      canvas.drawPath(
        path,
        Paint()
          ..color = color
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.5
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _RunRoutesPainter old) => old.lines != lines;
}
