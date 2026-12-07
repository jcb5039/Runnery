import 'dart:async';
import 'dart:io' show File;
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show HapticFeedback;
import 'package:geolocator/geolocator.dart' show Geolocator, Position;
import 'package:maplibre_gl/maplibre_gl.dart' show LatLng;
import 'package:wakelock_plus/wakelock_plus.dart';

import '../../design_system/app_colors.dart';
import '../../design_system/inline_notice.dart';
import '../../home/running/running_home_page.dart'
    show
        GpsStatusChip,
        MapCircleButton,
        MapUserLocation,
        MapZoom,
        JumpMap,
        JumpMapController,
        RunningLocationState,
        RunningMode,
        RunningStartOptions,
        StatusChip,
        runningLocationActive;
import '../../record/list/detail/record_detail_page.dart' show RecordRouteMap;
import '../../home/running/running_start_page.dart';
import '../../profile/setting/profile_setting.dart';
import '../../record/data/route_thumbnails.dart';
import '../../record/models/running_record.dart' show clockText;
import '../data/crew_store.dart';
import '../data/friend_store.dart';
import '../widgets/friend_widgets.dart';
import '../../home/running/location_permission.dart';
import 'crew_team_result_page.dart' show teamClock;

/// 대기실 이름표 색 16가지(시안 17-12-1). 번호는 서버의 색 번호와 같습니다.
/// 두 화면 모드에서 같은 색을 씁니다(이름표는 사람을 구분하는 표시라서).
const crewRunColors = [
  Color(0xFFFF7A00), // 주황
  Color(0xFFFF9A52), // 살구
  Color(0xFFF5C400), // 노랑
  Color(0xFFDCCB2E), // 레몬
  Color(0xFFCFA86E), // 모래
  Color(0xFFB9822E), // 갈색
  Color(0xFF8E5B3B), // 밤색
  Color(0xFFC4573A), // 벽돌
  Color(0xFFA33456), // 와인
  Color(0xFFF27BB6), // 분홍
  Color(0xFFFF4F8B), // 핫핑크
  Color(0xFFFF9EC8), // 연분홍
  Color(0xFFA05CF0), // 보라
  Color(0xFFB994FF), // 라벤더
  Color(0xFF7342CF), // 진보라
  Color(0xFFD13FC2), // 자홍
];

/// 색 이름(시안 17-12-1). 화면 읽기 기능이 읽어 줍니다.
const crewRunColorNames = [
  '주황',
  '살구',
  '노랑',
  '레몬',
  '모래',
  '갈색',
  '밤색',
  '벽돌',
  '와인',
  '분홍',
  '핫핑크',
  '연분홍',
  '보라',
  '라벤더',
  '진보라',
  '자홍',
];

Color crewRunColor(int i) =>
    crewRunColors[i.clamp(0, crewRunColors.length - 1)];

/// 이름표 색 위에 올릴 글자 색(밝은 색이면 검정).
Color _onColor(Color c) =>
    c.computeLuminance() > .45 ? const Color(0xFF0B0B0B) : Colors.white;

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
                hintText: '제목을 입력해 주세요',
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
  });

  final String crewId, runId, title;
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
              // 큰 모집은 조 이름을 보여 줍니다.
              if (run.isBig) ...[
                const SizedBox(height: 8),
                Text(run.groups.join(' · '), style: caption),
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
                      FriendPillButton(
                        label: '팀 끝내기',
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

/// 17-9-1·17-12 크루 대기실. 팀장은 모두 준비되면 러닝 시작을 누르고, 팀원은 이름을 눌러 색을 고른 뒤
/// 준비 완료를 누릅니다. 준비 완료 뒤에는 '준비 취소'를 눌러야 나갈 수 있고, 팀장이 나가면 모집이 없어집니다.
class CrewLobbyPage extends StatefulWidget {
  const CrewLobbyPage({
    super.key,
    required this.crewId,
    required this.runId,
    required this.friends,
    this.store,
    this.checkLocation,
    this.startRun,
  });

  final String crewId, runId;
  final FriendStore friends;
  final CrewStore? store;

  /// 테스트에서만 넣습니다. 없으면 위치 권한을 확인하고 진짜 러닝 화면을 엽니다.
  final Future<bool> Function()? checkLocation;
  final Future<void> Function(BuildContext context, CrewRunLink link)? startRun;

  /// 러닝 시작을 누른 뒤 모두가 함께 세는 초.
  static const countdownSeconds = 3;

  /// [checkLocation]을 넣지 않았을 때 쓰는 위치 확인. 채팅방에서 연 대기실을 시험할 때만 바꿉니다.
  /// 없으면 위치 안내(시안 25-1~25-3)를 띄우는 [ensureRunningLocation]을 씁니다.
  static Future<bool> Function()? defaultCheckLocation;

  @override
  State<CrewLobbyPage> createState() => _CrewLobbyPageState();
}

class _CrewLobbyPageState extends State<CrewLobbyPage> {
  CrewStore get _store => widget.store ?? CrewStore.instance;

  StreamSubscription<CrewRun?>? _sub;
  CrewRun? _run;
  bool _busy = false, _leaving = false, _closedShown = false;
  bool _counting = false, _launched = false;
  bool? _locationOk;

  /// 큰 모집에서 사람이 직접 펼치거나 접은 조(조 번호 → 펼침). 없으면 내 조만 펼쳐 둡니다.
  final _opened = <int, bool>{};

  /// 서버에 '대기실에 있어요'를 걸어 뒀는지. 앱이 꺼지면 30초 뒤 서버가 모집에서 뺍니다(2026-12-05).
  bool _inLobby = false;

  /// 지도 바탕에 쓸 마지막 위치(위치 권한이 있을 때).
  Position? _position;
  final _map = JumpMapController();

  /// 안 되면 누른 곳 가까이에 빨간 글씨로 알립니다.
  /// 자리: 'top' 뒤로 가기가 있는 제목 줄 아래, 'me' 내 색상 아래(큰 모집은 조 칸 아래),
  /// 'actions' 맨 아래 버튼 바로 위.
  final _notices = Notices();

  String get _me => _store.me?.uid ?? '';

  @override
  void initState() {
    super.initState();
    _sub = _store
        .watchRun(widget.crewId, widget.runId)
        .listen(_onRun, onError: (Object _) {});
    unawaited(_checkLocation());
    // 기다리는 동안 화면이 저절로 꺼지지 않게 합니다. 화면이 꺼지면 앱 연결이 끊겨 꺼진 것으로 보이기 때문이에요.
    WakelockPlus.enable().catchError((Object _) {});
  }

  /// 대기실에 있는 동안만 서버에 '여기 있어요'를 걸어 둡니다.
  void _syncLobby(CrewRun? run) {
    final here = run != null && run.isOpen && run.members.contains(_me);
    if (here == _inLobby) return;
    _inLobby = here;
    unawaited(
      here
          ? _store.enterLobby(widget.crewId, widget.runId)
          : _store.leaveLobby(widget.runId),
    );
  }

  Future<void> _checkLocation() async {
    final check =
        widget.checkLocation ??
        CrewLobbyPage.defaultCheckLocation ??
        () => ensureRunningLocation(context);
    bool ok;
    try {
      ok = await check();
    } catch (_) {
      ok = false;
    }
    if (mounted) setState(() => _locationOk = ok);
    if (ok) {
      try {
        final last = await Geolocator.getLastKnownPosition();
        if (mounted && last != null) setState(() => _position = last);
      } catch (_) {
        // 위치를 못 받으면 지도는 기본 자리에서 보여 줍니다.
      }
    }
  }

  @override
  void dispose() {
    _sub?.cancel();
    _syncLobby(null);
    // 러닝 화면으로 넘어갔으면 러닝 화면이 화면을 켜 두므로 끄지 않습니다.
    if (!_launched) WakelockPlus.disable().catchError((Object _) {});
    _notices.dispose();
    _map.dispose();
    super.dispose();
  }

  void _onRun(CrewRun? run) {
    if (!mounted) return;
    _syncLobby(run);
    // 모집이 닫히면 서버에서 지워져 null이 옵니다. 안내를 띄우는 동안 마지막 모습을 그대로 둡니다.
    setState(() => _run = run ?? _run);
    if (run != null) unawaited(_store.loadPeople(run.members));
    // 팀장이 러닝 시작을 누르면 대기실의 모두가 함께 셉니다.
    if (run != null &&
        run.isStarted &&
        run.members.contains(_me) &&
        !run.results.containsKey(_me) &&
        !_counting &&
        !_launched) {
      setState(() => _counting = true);
      return;
    }
    // 팀장이 나가 모집이 닫혔거나, 내가 빠졌으면 채팅방으로 돌아갑니다.
    final gone =
        run == null ||
        run.status == CrewRunStatus.closed ||
        !run.members.contains(_me);
    if (gone && !_leaving && !_closedShown && run?.host != _me) {
      _closedShown = true;
      unawaited(_showClosed());
    }
  }

  Future<void> _showClosed() async {
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: AppColors.sheet,
      showDragHandle: true,
      isDismissible: false,
      enableDrag: false,
      builder: (context) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 10, 24, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                '모집이 닫혔어요',
                style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 10),
              Text(
                '팀장이 대기실을 나가 이 모집이 없어졌어요. 채팅방으로 돌아갈게요.',
                style: TextStyle(
                  fontSize: 15,
                  height: 1.5,
                  color: AppColors.textSecondary,
                ),
              ),
              const SizedBox(height: 26),
              FriendSheetButton(
                label: '확인',
                filled: true,
                onPressed: () => Navigator.pop(context),
              ),
            ],
          ),
        ),
      ),
    );
    if (mounted) Navigator.pop(context);
  }

  /// 카운트다운이 끝나면 러닝 화면을 엽니다. 달리기가 끝나면 결과 화면을 거쳐 처음 화면으로 돌아갑니다.
  Future<void> _launch() async {
    if (_launched) return;
    _launched = true;
    setState(() => _counting = false);
    final link = CrewRunLink(
      crewId: widget.crewId,
      runId: widget.runId,
      crewName: _store.byId(widget.crewId)?.name ?? '크루',
    );
    await (widget.startRun ?? _defaultStartRun)(context, link);
  }

  static Future<void> _defaultStartRun(
    BuildContext context,
    CrewRunLink link,
  ) async {
    final settings = ProfileSettings.instance;
    await settings.load();
    if (!context.mounted) return;
    runningLocationActive.value = true;
    try {
      await Navigator.of(context).pushReplacement(
        MaterialPageRoute<void>(
          builder: (_) => RunningStartPage(
            crewRun: link,
            options: RunningStartOptions(
              mode: RunningMode.free,
              voiceGuide: settings.voice,
              autoPause: settings.autoPause,
              calorieQuest: settings.calorieQuest,
              calorieQuestPeriod: settings.calorieQuestPeriod,
            ),
          ),
        ),
      );
    } finally {
      runningLocationActive.value = false;
    }
  }

  Future<void> _act(
    Future<void> Function() task, {
    String at = 'actions',
  }) async {
    if (_busy) return;
    setState(() => _busy = true);
    _notices.clear(at);
    try {
      await task();
    } on FriendException catch (e) {
      if (mounted) _notices.show(at, e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// 뒤로 가기: 팀장이면 확인한 뒤 모집을 닫고 나갑니다.
  Future<void> _tryLeave() async {
    final run = _run;
    if (run == null || !run.isOpen || !run.members.contains(_me)) {
      Navigator.pop(context);
      return;
    }
    if (run.host == _me) {
      final ok = await showModalBottomSheet<bool>(
        context: context,
        backgroundColor: AppColors.sheet,
        showDragHandle: true,
        builder: (context) => SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(24, 10, 24, 24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text(
                  '대기실을 나갈까요?',
                  style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 10),
                Text(
                  '팀장이 나가면 이 모집이 없어지고, 들어와 있던 사람들도 채팅방으로 돌아가요.',
                  style: TextStyle(
                    fontSize: 15,
                    height: 1.5,
                    color: AppColors.textSecondary,
                  ),
                ),
                const SizedBox(height: 26),
                FriendSheetButton(
                  label: '나가기',
                  filled: true,
                  onPressed: () => Navigator.pop(context, true),
                ),
                const SizedBox(height: 10),
                FriendSheetButton(
                  label: '머무르기',
                  onPressed: () => Navigator.pop(context, false),
                ),
              ],
            ),
          ),
        ),
      );
      if (ok != true || !mounted) return;
    }
    _leaving = true;
    try {
      await _store.leaveRun(run);
      if (mounted) Navigator.pop(context);
    } on FriendException catch (e) {
      _leaving = false;
      if (mounted) _notices.show('top', e.message);
    }
  }

  /// 서버에 보내는 중인 색·조. 그 동그라미·버튼에 도는 표시를 둡니다(몰리면 앱이 몇 번 다시 보내느라
  /// 몇 초 걸려서, 2026-12-07).
  int? _pendingColor, _pendingGroup;

  /// 대기실의 색 동그라미를 누르면 바로 내 색을 바꿉니다(2026-12-05 색 고르기 창 대신).
  void _setColor(CrewRun run, int color, {String at = 'me'}) {
    if (_busy || !run.isOpen || color == run.colorOf(_me)) return;
    setState(() => _pendingColor = color);
    unawaited(
      _act(() => _store.setRunColor(run, color), at: at).whenComplete(() {
        if (mounted) setState(() => _pendingColor = null);
      }),
    );
  }

  /// 큰 모집에서 [g]번 조로 들어가거나 옮깁니다.
  void _setGroup(CrewRun run, int g) {
    if (_busy) return;
    setState(() => _pendingGroup = g);
    unawaited(
      _act(() => _store.setRunGroup(run, g), at: 'me').whenComplete(() {
        if (mounted) setState(() => _pendingGroup = null);
      }),
    );
  }

  /// 지도 바탕(시안 17-9-1). 테스트처럼 지도를 끈 곳에서는 바탕색만 둡니다.
  Widget _mapBackground() {
    if (!RecordRouteMap.basemapEnabled) {
      return ColoredBox(color: AppColors.mapLand);
    }
    final p = _position;
    final point = p == null ? null : LatLng(p.latitude, p.longitude);
    return IgnorePointer(
      child: JumpMap(
        controller: _map,
        initialCenter: point ?? const LatLng(37.5665, 126.9780),
        initialZoom: MapZoom.basic,
        interactive: false,
        userLocation: point == null
            ? null
            : MapUserLocation(point, p!.accuracy.clamp(8, 80)),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final run = _run;
    final voice = ProfileSettings.instance.voice;
    return PopScope(
      // 직접 나가기를 처리합니다(팀장이면 확인).
      // 함께 세는 동안(17-12-3)은 누구도 먼저 나가지 않게 막습니다.
      canPop:
          !_counting &&
          (run == null || !run.isOpen || !run.members.contains(_me)),
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && !_counting) unawaited(_tryLeave());
      },
      child: Scaffold(
        backgroundColor: AppColors.mapLand,
        body: Stack(
          children: [
            Positioned.fill(child: _mapBackground()),
            // 지도 위 글자가 잘 읽히도록 바탕색을 반쯤 덮습니다(카운트다운 화면과 같음).
            Positioned.fill(
              child: ColoredBox(
                color: AppColors.background.withValues(alpha: 0.55),
              ),
            ),
            SafeArea(
              child: run == null
                  ? const Center(
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : _content(run, voice: voice),
            ),
          ],
        ),
      ),
    );
  }

  /// 17-9-1·17-12-2 대기실: 위쪽 나가기·음성·GPS, 가운데 '참여 인원' 고리, 제목, 이름표와 내 색상(큰 모집은
  /// 조 칸), 아래 버튼. 준비 완료는 없앴어요(2026-12-05): 들어오면 바로 이 화면이고 팀장이 시작하면 출발합니다.
  Widget _content(CrewRun run, {required bool voice}) {
    final host = run.host == _me;
    final hostName = host ? '내가' : '${_store.nameOf(run.host)} 님이';
    final note = TextStyle(
      fontSize: 14,
      fontWeight: FontWeight.w500,
      height: 1.4,
      color: AppColors.textTertiary,
    );
    final width = MediaQuery.sizeOf(context).width;
    // 큰 모집은 조 칸이 들어갈 자리를 남기려고 고리를 조금 작게 그립니다.
    final ringSize = run.isBig
        ? math.min(width * 0.5, 188.0)
        : math.min(width * 0.7, 272.0);
    final myGroup = run.groupIndexOf(_me);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 6, 16, 0),
          child: Row(
            children: [
              MapCircleButton(
                icon: Icons.arrow_back_ios_new,
                tooltip: '대기실 나가기',
                onPressed: () {
                  if (!_counting) unawaited(_tryLeave());
                },
              ),
              const SizedBox(width: 8),
              // 화면이 좁으면 칩을 통째로 줄입니다.
              Flexible(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: StatusChip(
                    label: voice ? '음성 안내 켜짐' : '음성 안내 꺼짐',
                    icon: voice
                        ? Icons.volume_up_outlined
                        : Icons.volume_off_outlined,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Flexible(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerRight,
                  child: GpsStatusChip(
                    locationState: _locationOk == false
                        ? RunningLocationState.denied
                        : RunningLocationState.ready,
                    position: _position,
                    compact: true,
                  ),
                ),
              ),
            ],
          ),
        ),
        NoticeSlot(
          notices: _notices,
          id: 'top',
          textAlign: TextAlign.center,
          padding: const EdgeInsets.fromLTRB(24, 8, 24, 0),
        ),
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(24, 24, 24, 16),
            children: [
              Center(
                child: SizedBox.square(
                  dimension: ringSize,
                  child: _counting
                      // 17-12-3: 같은 고리 안에서 3·2·1을 세고, 끝나면 모두 함께 러닝을 시작합니다.
                      ? _LobbyCountdown(
                          seconds: CrewLobbyPage.countdownSeconds,
                          size: ringSize,
                          onFinished: _launch,
                        )
                      : CustomPaint(
                          painter: _LobbyRing(AppColors.divider),
                          child: Semantics(
                            label:
                                '최대 ${run.capacity}명 중 ${run.members.length}명 참여',
                            excludeSemantics: true,
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                // 큰 모집의 '100/100'처럼 길어지면 줄바꿈하지 않고 고리 안에 들어가게 글자만 줄입니다
                                // (2026-12-07, 예전에는 마지막 0이 아래 줄로 밀림).
                                SizedBox(
                                  width: ringSize * 0.82,
                                  child: FittedBox(
                                    fit: BoxFit.scaleDown,
                                    child: Text.rich(
                                      maxLines: 1,
                                      softWrap: false,
                                      TextSpan(
                                        children: [
                                          TextSpan(
                                            text: '${run.members.length}',
                                            style: runningNumberStyle(
                                              ringSize * 0.47,
                                              weight: FontWeight.w600,
                                            ).copyWith(height: 0.8),
                                          ),
                                          TextSpan(
                                            text: '/${run.capacity}',
                                            style: runningNumberStyle(
                                              ringSize * 0.22,
                                              weight: FontWeight.w600,
                                              color: AppColors.textTertiary,
                                            ).copyWith(height: 0.8),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                                const SizedBox(height: 18),
                                Text(
                                  '명 참여',
                                  style: TextStyle(
                                    fontSize: 15,
                                    fontWeight: FontWeight.w600,
                                    height: 1,
                                    letterSpacing: -0.15,
                                    color: AppColors.textSecondary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                ),
              ),
              const SizedBox(height: 28),
              Text(
                run.title,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.w700,
                  height: 1.3,
                  letterSpacing: -0.44,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                run.isBig
                    ? '$hostName 열었어요 · ${run.groups.length}개 조'
                    : '$hostName 열었어요',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w500,
                  height: 1,
                  letterSpacing: -0.065,
                  color: AppColors.textTertiary,
                ),
              ),
              if (run.isBig) ...[
                const SizedBox(height: 22),
                for (var g = 0; g < run.groups.length; g++) ...[
                  if (g > 0) const SizedBox(height: 10),
                  _groupCard(run, g, mine: g == myGroup),
                ],
                NoticeSlot(
                  notices: _notices,
                  id: 'me',
                  textAlign: TextAlign.center,
                ),
              ] else ...[
                const SizedBox(height: 16),
                Wrap(
                  alignment: WrapAlignment.center,
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final uid in [
                      run.host,
                      ...run.members.where((m) => m != run.host),
                    ])
                      _MemberChip(run: run, uid: uid, me: _me, store: _store),
                  ],
                ),
                if (run.isOpen) ...[
                  const SizedBox(height: 22),
                  _colorTitle(),
                  const SizedBox(height: 4),
                  _ColorRow(
                    run: run,
                    me: _me,
                    store: _store,
                    onPick: _busy ? null : (c) => _setColor(run, c),
                    pending: _pendingColor,
                  ),
                ],
                NoticeSlot(
                  notices: _notices,
                  id: 'me',
                  textAlign: TextAlign.center,
                ),
              ],
              if (_locationOk == false) ...[
                const SizedBox(height: 16),
                Text(
                  '위치 권한을 켜야 함께 출발할 수 있어요. 설정에서 위치를 허용해 주세요.',
                  textAlign: TextAlign.center,
                  style: note.copyWith(color: AppColors.error),
                ),
              ],
            ],
          ),
        ),
        NoticeSlot(
          notices: _notices,
          id: 'actions',
          textAlign: TextAlign.center,
          padding: const EdgeInsets.fromLTRB(24, 6, 24, 0),
        ),
        // 세는 동안에는 버튼을 숨깁니다(높이는 그대로 둬 화면이 흔들리지 않게).
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 8, 24, 16),
          child: _counting
              ? const SizedBox(height: 56)
              : host
              ? FilledButton.icon(
                  onPressed: run.canStart && !_busy && _locationOk == true
                      ? () => _act(() => _store.startRun(run))
                      : null,
                  icon: const FriendIcon(
                    FriendIconKind.play,
                    size: 18,
                    color: Color(0xFF0B0B0B),
                  ),
                  label: const Text('러닝 시작'),
                  style: FilledButton.styleFrom(
                    minimumSize: const Size.fromHeight(56),
                    backgroundColor: AppColors.primary,
                    foregroundColor: const Color(0xFF0B0B0B),
                    disabledBackgroundColor: AppColors.borderDefault,
                    shape: const StadiumBorder(),
                    textStyle: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                      letterSpacing: -0.19,
                    ),
                  ),
                )
              // 팀원: 누를 버튼 없이 지금 할 일을 알려 주는 회색 칸(준비 완료 버튼 자리).
              : Container(
                  height: 56,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: AppColors.divider,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    run.isBig && myGroup == null
                        ? '들어갈 조를 골라 주세요'
                        : '팀장이 시작하면 함께 출발해요',
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                      letterSpacing: -0.19,
                      color: AppColors.textTertiary,
                    ),
                  ),
                ),
        ),
      ],
    );
  }

  /// '내 색상 ─────' 제목 줄.
  Widget _colorTitle() => Row(
    children: [
      Text(
        '내 색상',
        style: TextStyle(
          fontSize: 13,
          fontWeight: FontWeight.w600,
          height: 1,
          color: AppColors.textSecondary,
        ),
      ),
      const SizedBox(width: 12),
      Expanded(child: Container(height: 1, color: AppColors.borderDefault)),
    ],
  );

  /// 큰 모집의 조 칸 하나. 처음엔 접혀 있고(이름 · 인원 · 얼굴 · 들어가기), 내 조는 펼쳐서 이름표와 내 색상을
  /// 보여 줍니다. 다른 조는 이름 줄을 눌러 펼쳐 볼 수 있어요(이름표만).
  Widget _groupCard(CrewRun run, int g, {required bool mine}) {
    final people = run.membersOf(g);
    final open = _opened[g] ?? mine;
    final full = people.length >= CrewRun.groupMax;
    final hasGroup = run.groupIndexOf(_me) != null;
    final small = TextStyle(
      fontSize: 13,
      fontWeight: FontWeight.w600,
      height: 1,
      color: AppColors.textTertiary,
    );
    return Container(
      decoration: BoxDecoration(
        color: AppColors.background.withValues(alpha: 0.9),
        border: Border.all(
          color: mine ? AppColors.textPrimary : AppColors.divider,
        ),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Semantics(
                  button: true,
                  expanded: open,
                  label:
                      '${run.groups[g]}, ${people.length}명, ${open ? '접기' : '펼치기'}',
                  excludeSemantics: true,
                  child: InkWell(
                    borderRadius: BorderRadius.circular(16),
                    onTap: () => setState(() => _opened[g] = !open),
                    child: SizedBox(
                      height: 60,
                      child: Row(
                        children: [
                          const SizedBox(width: 16),
                          Flexible(
                            child: Text(
                              run.groups[g],
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w700,
                                height: 1,
                                letterSpacing: -0.22,
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Text(
                            '${people.length}/${CrewRun.groupMax}',
                            style: small,
                          ),
                          if (!open && people.isNotEmpty) ...[
                            const SizedBox(width: 10),
                            _faces(run, people.take(4).toList()),
                          ],
                          const Spacer(),
                          AnimatedRotation(
                            turns: open ? 0.5 : 0,
                            duration: const Duration(milliseconds: 150),
                            child: Icon(
                              Icons.keyboard_arrow_down_rounded,
                              size: 20,
                              color: AppColors.textSecondary,
                            ),
                          ),
                          const SizedBox(width: 8),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              if (mine)
                Container(
                  height: 32,
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: AppColors.textPrimary,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    '내 조',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      height: 1,
                      color: AppColors.onInverse,
                    ),
                  ),
                )
              else if (full)
                Text('자리 없음', style: small)
              else if (run.isOpen)
                OutlinedButton(
                  onPressed: _busy ? null : () => _setGroup(run, g),
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(0, 32),
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    tapTargetSize: MaterialTapTargetSize.padded,
                    foregroundColor: AppColors.textPrimary,
                    disabledForegroundColor: _pendingGroup == g
                        ? AppColors.textPrimary
                        : null,
                    side: BorderSide(color: AppColors.borderDefault),
                    shape: const StadiumBorder(),
                    textStyle: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  child: _pendingGroup == g
                      ? Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            SizedBox.square(
                              dimension: 12,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: AppColors.textPrimary,
                              ),
                            ),
                            const SizedBox(width: 6),
                            const Text('옮기는 중'),
                          ],
                        )
                      : Text(hasGroup ? '옮기기' : '들어가기'),
                ),
              const SizedBox(width: 12),
            ],
          ),
          if (open)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (people.isEmpty)
                    Text('아직 아무도 없어요', style: small)
                  else
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        for (final uid in people)
                          _MemberChip(
                            run: run,
                            uid: uid,
                            me: _me,
                            store: _store,
                          ),
                      ],
                    ),
                  if (mine && run.isOpen) ...[
                    const SizedBox(height: 18),
                    _colorTitle(),
                    const SizedBox(height: 4),
                    _ColorRow(
                      run: run,
                      me: _me,
                      store: _store,
                      onPick: _busy ? null : (c) => _setColor(run, c),
                      pending: _pendingColor,
                    ),
                  ],
                ],
              ),
            ),
        ],
      ),
    );
  }

  /// 접힌 조 칸의 얼굴(고른 색 테두리, 24, 조금씩 겹침).
  Widget _faces(CrewRun run, List<String> people) => SizedBox(
    width: 24 + (people.length - 1) * 17,
    height: 24,
    child: Stack(
      children: [
        for (final (i, m) in people.indexed)
          Positioned(
            left: i * 17,
            child: Container(
              width: 24,
              height: 24,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: AppColors.background,
                border: Border.all(
                  color: crewRunColor(run.colorOf(m)),
                  width: 2,
                ),
                image: avatarPhoto(
                  (m == _me ? _store.me?.photo : null) ??
                      _store.person(m)?.photo,
                ),
              ),
              child:
                  ((m == _me ? _store.me?.photo : null) ??
                          _store.person(m)?.photo) !=
                      null
                  ? null
                  : Text(
                      _store.person(m)?.initial ?? (m == _me ? '나' : '·'),
                      style: const TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.w700,
                        height: 1,
                      ),
                    ),
            ),
          ),
      ],
    ),
  );
}

/// 17-12-3 함께 세기: 고리가 매 초 12시 방향부터 주황으로 한 바퀴 차고, 가운데 숫자가 3·2·1로 바뀝니다.
/// 건너뛸 수 없고, 다 세면 [onFinished]를 부릅니다.
class _LobbyCountdown extends StatefulWidget {
  const _LobbyCountdown({
    required this.seconds,
    required this.size,
    required this.onFinished,
  });

  final int seconds;
  final double size;
  final VoidCallback onFinished;

  @override
  State<_LobbyCountdown> createState() => _LobbyCountdownState();
}

class _LobbyCountdownState extends State<_LobbyCountdown>
    with SingleTickerProviderStateMixin {
  late final _controller = AnimationController(
    vsync: this,
    duration: Duration(seconds: widget.seconds),
  )..forward().whenComplete(_finish);
  bool _done = false;

  void _finish() {
    if (_done || !mounted) return;
    _done = true;
    HapticFeedback.mediumImpact();
    widget.onFinished();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _controller,
    builder: (context, _) {
      final t = _controller.value * widget.seconds;
      final number = (widget.seconds - t.floor()).clamp(1, widget.seconds);
      final progress = _controller.isCompleted ? 1.0 : t % 1;
      return Semantics(
        liveRegion: true,
        label: '$number',
        excludeSemantics: true,
        child: CustomPaint(
          painter: _LobbyRing(AppColors.divider, progress: progress),
          child: Center(
            child: Text(
              '$number',
              style: runningNumberStyle(
                widget.size * 0.8,
                weight: FontWeight.w600,
              ).copyWith(height: 0.8),
            ),
          ),
        ),
      );
    },
  );
}

/// 대기실 가운데 고리(두께 2, 구분선 색). [progress]가 있으면 그만큼 주황(두께 3)으로 채웁니다.
class _LobbyRing extends CustomPainter {
  _LobbyRing(this.color, {this.progress});

  final Color color;
  final double? progress;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final r = size.shortestSide / 2 - 4;
    canvas.drawCircle(
      center,
      r,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2,
    );
    final p = progress;
    if (p == null || p <= 0) return;
    canvas.drawArc(
      Rect.fromCircle(center: center, radius: r),
      -math.pi / 2,
      2 * math.pi * p,
      false,
      Paint()
        ..color = AppColors.primary
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3
        ..strokeCap = StrokeCap.round,
    );
  }

  @override
  bool shouldRepaint(_LobbyRing old) =>
      old.color != color || old.progress != progress;
}

/// 대기실 이름표: 고른 색 테두리, 사진(없으면 첫 글자), 닉네임, '나 · 팀장'.
class _MemberChip extends StatelessWidget {
  const _MemberChip({
    required this.run,
    required this.uid,
    required this.me,
    required this.store,
  });

  final CrewRun run;
  final String uid, me;
  final CrewStore store;

  @override
  Widget build(BuildContext context) {
    final isMe = uid == me, isHost = uid == run.host;
    final color = crewRunColor(run.colorOf(uid));
    final name = isMe ? (store.me?.name ?? '나') : store.nameOf(uid);
    final photo = (isMe ? store.me?.photo : null) ?? store.person(uid)?.photo;
    return Semantics(
      label: '$name${isMe ? ', 나' : ''}${isHost ? ', 팀장' : ''}',
      excludeSemantics: true,
      child: Container(
        height: 32,
        padding: const EdgeInsets.fromLTRB(3, 0, 10, 0),
        decoration: BoxDecoration(
          color: AppColors.background.withValues(alpha: 0.78),
          border: Border.all(color: color),
          borderRadius: BorderRadius.circular(999),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 24,
              height: 24,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: AppColors.background,
                border: Border.all(color: color, width: 2),
                image: avatarPhoto(photo),
              ),
              child: photo != null
                  ? null
                  : Text(
                      store.person(uid)?.initial ?? (isMe ? '나' : '·'),
                      style: const TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.w700,
                        height: 1,
                      ),
                    ),
            ),
            const SizedBox(width: 6),
            Text(
              name,
              style: const TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                height: 1,
                letterSpacing: -0.13,
              ),
            ),
            if (isMe || isHost) ...[
              const SizedBox(width: 4),
              Text(
                [if (isMe) '나', if (isHost) '팀장'].join(' · '),
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  height: 1,
                  color: AppColors.textTertiary,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// 17-12-1 내 색상: 16가지 중 하나를 누르면 바로 바뀝니다(2026-12-05 색 고르기 창 대신 대기실에 바로).
/// 다른 사람이 고른 색은 흐린 바탕에 그 사람 사진(없으면 첫 글자)이 있고 고를 수 없습니다.
/// 큰 모집은 같은 조 사람이 고른 색만 막습니다(지도에는 내 조만 보여서).
class _ColorRow extends StatelessWidget {
  const _ColorRow({
    required this.run,
    required this.me,
    required this.store,
    required this.onPick,
    this.pending,
  });

  final CrewRun run;
  final String me;
  final CrewStore store;

  /// 색을 눌렀을 때. 서버에 보내는 중이면 null(누를 수 없음).
  final ValueChanged<int>? onPick;

  /// 서버에 보내는 중인 색. 그 동그라미에 도는 표시를 둡니다(몰리면 몇 초 걸려서, 2026-12-07).
  final int? pending;

  @override
  Widget build(BuildContext context) {
    final rivals = run.isBig && run.groupIndexOf(me) == null
        ? const <String>[]
        : run.sameGroup(me);
    final taken = {
      for (final uid in rivals)
        if (uid != me) run.colorOf(uid): uid,
    };
    return Wrap(
      alignment: WrapAlignment.center,
      children: [
        for (var i = 0; i < CrewRun.colorCount; i++) _swatch(i, taken[i]),
      ],
    );
  }

  /// 색 하나(누르는 자리 42×44, 동그라미 32). 고른 색은 ✓.
  Widget _swatch(int i, String? takenBy) {
    final c = crewRunColor(i);
    final selected = run.colorOf(me) == i && takenBy == null;
    final name = crewRunColorNames[i % crewRunColorNames.length];
    final photo = takenBy == null ? null : store.person(takenBy)?.photo;
    return Semantics(
      button: takenBy == null,
      selected: selected,
      label: takenBy == null
          ? '$name${selected ? ', 고름' : ''}'
          : '$name · ${store.nameOf(takenBy)} 님이 골랐어요',
      excludeSemantics: true,
      child: GestureDetector(
        onTap: takenBy == null && onPick != null ? () => onPick!(i) : null,
        child: SizedBox(
          width: 42,
          height: 44,
          child: Center(
            child: Container(
              width: 32,
              height: 32,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: takenBy == null ? c : c.withValues(alpha: 0.28),
                border: takenBy == null ? null : Border.all(color: c, width: 2),
                image: avatarPhoto(photo),
              ),
              child: pending == i && takenBy == null
                  ? SizedBox.square(
                      dimension: 16,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: _onColor(c),
                      ),
                    )
                  : takenBy != null
                  ? photo != null
                        ? null
                        : Text(
                            store.person(takenBy)?.initial ?? '·',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              height: 1,
                              color: AppColors.textPrimary,
                            ),
                          )
                  : selected
                  ? Icon(Icons.check_rounded, size: 18, color: _onColor(c))
                  : null,
            ),
          ),
        ),
      ),
    );
  }
}

/// '팀을 끝낼까요?' 확인 창. 결과 화면 맨 위 줄과 채팅방의 '러닝 진행 중' 카드가 함께 씁니다.
/// [running]은 아직 달리는 팀원 수(나 빼고). '팀 끝내기'를 누르면 true.
Future<bool> confirmEndTeam(BuildContext context, int running) async {
  final ok = await showModalBottomSheet<bool>(
    context: context,
    backgroundColor: AppColors.sheet,
    showDragHandle: true,
    builder: (context) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 10, 24, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
              '팀을 끝낼까요?',
              style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 10),
            Text(
              '팀 기록은 지금까지의 기록으로 남아요. 아직 달리는 $running명은 각자 계속 달리고, 원할 때 끝낼 수 있어요.',
              style: TextStyle(
                fontSize: 15,
                height: 1.5,
                color: AppColors.textSecondary,
              ),
            ),
            const SizedBox(height: 26),
            FriendSheetButton(
              label: '팀 끝내기',
              filled: true,
              onPressed: () => Navigator.pop(context, true),
            ),
            const SizedBox(height: 10),
            FriendSheetButton(
              label: '취소',
              onPressed: () => Navigator.pop(context, false),
            ),
          ],
        ),
      ),
    ),
  );
  return ok == true;
}

/// 결과 화면 기록 카드 맨 위 줄의 크루 팀 기록 안내(지도를 가리지 않게 카드 안에 둡니다).
/// 팀장(팀장이 나갔으면 넘겨받은 사람)은 아직 달리는 사람이 있으면 줄 오른쪽 끝의 '팀 끝내기'를 누를 수 있습니다.
class CrewTeamBanner extends StatefulWidget {
  const CrewTeamBanner({super.key, required this.link, this.store});

  final CrewRunLink link;
  final CrewStore? store;

  @override
  State<CrewTeamBanner> createState() => _CrewTeamBannerState();
}

class _CrewTeamBannerState extends State<CrewTeamBanner> {
  CrewRunLink get link => widget.link;
  CrewStore get _store => widget.store ?? CrewStore.instance;

  /// 팀을 끝내지 못한 이유. '팀 끝내기' 버튼 바로 아래에 빨간 글씨로 보여 줍니다.
  String? _error;

  Future<void> _end(BuildContext context, CrewRun run, int running) async {
    final ok = await confirmEndTeam(context, running);
    if (!ok || !mounted) return;
    setState(() => _error = null);
    try {
      await _store.endTeam(run.crewId, run.id);
    } on FriendException catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  @override
  // 내 끝내기를 팀 기록에 올리는 중인지(CrewStore.finishPending)도 보여 주려고 저장소 변화를 함께 듣습니다.
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _store,
    builder: (context, _) => StreamBuilder<CrewRun?>(
      stream: _store.watchRun(link.crewId, link.runId),
      builder: (context, snapshot) {
        final run = snapshot.data;
        if (run == null) return const SizedBox.shrink();
        final me = _store.me?.uid ?? '';
        final running = [
          for (final m in run.stillRunning)
            if (m != me) m,
        ];
        // 2026-12-07: 몰리거나 인터넷이 없어 내 끝내기를 아직 못 올렸으면 그 상태를 먼저 보여 줍니다
        // (앱이 성공할 때까지 다시 보냄). 올라가면 아래의 원래 문구로 돌아갑니다.
        final pending =
            _store.finishPending(run.id) && !run.results.containsKey(me);
        final delayed = pending && _store.finishDelayed(run.id);
        // 팀장이 나가면 팀 끝내기를 넘겨받은 사람(가장 먼저 들어온, 아직 달리는 사람)이 팀을 끝냅니다.
        final lead = run.teamLead == me;
        final String text;
        Widget? action;
        if (run.isEnded) {
          text =
              '${link.crewName} 팀 기록이 끝났어요 · 함께 ${run.teamKm.toStringAsFixed(2)} km. '
              '크루방 서랍에서 볼 수 있어요';
        } else if (running.isEmpty) {
          text = '${link.crewName} 크루와 함께 달렸어요';
        } else if (lead) {
          text = run.host == me
              ? '팀원 ${running.length}명이 아직 달리고 있어요'
              : '팀장이 나가서 팀 끝내기를 맡았어요 · 팀원 ${running.length}명이 달리는 중';
          action = FriendPillButton(
            label: '팀 끝내기',
            onPressed: () => _end(context, run, running.length),
          );
        } else {
          text = '${_store.nameOf(run.teamLead)} 님이 팀을 끝내면 팀 기록이 정리돼요';
        }
        final shown = !pending
            ? text
            : delayed
            ? '팀 기록에 아직 못 올렸어요 · 자동으로 다시 올려요'
            : '팀 기록에 올리는 중이에요';
        return Padding(
          padding: const EdgeInsets.only(bottom: 14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  if (pending && !delayed)
                    SizedBox.square(
                      dimension: 18,
                      child: Padding(
                        padding: const EdgeInsets.all(2),
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: AppColors.textSecondary,
                        ),
                      ),
                    )
                  else
                    Icon(
                      delayed ? Icons.refresh_rounded : Icons.groups_outlined,
                      size: 18,
                      color: delayed
                          ? AppColors.textPrimary
                          : AppColors.textSecondary,
                    ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      shown,
                      style: const TextStyle(
                        fontSize: 13,
                        height: 1.4,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  if (action != null) ...[const SizedBox(width: 8), action],
                ],
              ),
              if (action != null)
                InlineNotice(_error, textAlign: TextAlign.end),
            ],
          ),
        );
      },
    ),
  );
}

/// 크루로 함께 달리는 동안, 서버가 종료 투표를 열면 "팀을 종료할까요?"를 묻습니다.
/// 팀장이 나가서 팀 끝내기가 나에게 넘어오면 '팀 끝내기를 맡았어요'를 한 번 알려 줍니다.
/// 한 번 연 투표마다 한 번만 묻고, 이미 끝낸 사람에게는 묻지 않습니다.
class CrewVoteListener extends StatefulWidget {
  const CrewVoteListener({
    super.key,
    required this.link,
    required this.child,
    this.store,
  });

  final CrewRunLink link;
  final Widget child;
  final CrewStore? store;

  @override
  State<CrewVoteListener> createState() => _CrewVoteListenerState();
}

class _CrewVoteListenerState extends State<CrewVoteListener> {
  CrewStore get _store => widget.store ?? CrewStore.instance;

  StreamSubscription<CrewRun?>? _sub;

  /// 이미 물어본 투표(연 시각).
  DateTime? _asked;
  bool _open = false;

  /// '팀 끝내기를 맡았어요' 안내를 이미 띄웠으면 true.
  bool _leadShown = false;

  @override
  void initState() {
    super.initState();
    _sub = _store
        .watchRun(widget.link.crewId, widget.link.runId)
        .listen(_onRun, onError: (Object _) {});
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }

  void _onRun(CrewRun? run) {
    final me = _store.me?.uid;
    final vote = run?.vote;
    // 팀장이 나가서 팀 끝내기가 나에게 넘어오면 한 번 알려 줍니다.
    if (mounted &&
        run != null &&
        run.isStarted &&
        run.lead != null &&
        run.lead == me &&
        !run.results.containsKey(me) &&
        !_leadShown &&
        !_open) {
      _leadShown = true;
      unawaited(_showLead());
      return;
    }
    if (!mounted || run == null || vote == null || me == null) return;
    if (!run.isStarted || run.results.containsKey(me) || vote.answered(me)) {
      return;
    }
    if (_open || _asked == vote.askedAt) return;
    _asked = vote.askedAt;
    unawaited(_ask(run));
  }

  Future<void> _showLead() async {
    _open = true;
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: AppColors.sheet,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 10, 24, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                '팀 끝내기를 맡았어요',
                style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 10),
              Text(
                '팀장이 나가서 이제 내가 팀을 끝낼 수 있어요. 러닝을 끝낸 뒤 결과 화면에서 \'팀 끝내기\'를 누르면 돼요.',
                style: TextStyle(
                  fontSize: 15,
                  height: 1.5,
                  color: AppColors.textSecondary,
                ),
              ),
              const SizedBox(height: 26),
              FriendSheetButton(
                label: '확인',
                filled: true,
                onPressed: () => Navigator.pop(context),
              ),
            ],
          ),
        ),
      ),
    );
    _open = false;
  }

  Future<void> _ask(CrewRun run) async {
    _open = true;
    // 누른 답이 서버에 들어갈 때까지 창을 열어 두고, 안 되면 창 안에 이유를 보여 줍니다.
    await showModalBottomSheet<bool>(
      context: context,
      backgroundColor: AppColors.sheet,
      showDragHandle: true,
      // 글이 길어 작은 화면에서도 잘리지 않게 내용 높이만큼 엽니다.
      isScrollControlled: true,
      builder: (context) => _VoteSheet(
        onVote: (end) => _store.voteRun(run.crewId, run.id, end: end),
      ),
    );
    _open = false;
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// 종료 투표 창: '종료' 또는 '끝내지 않기'. 답이 들어가면 닫히고, 안 되면 버튼 바로 위에 이유를 보여 줍니다.
class _VoteSheet extends StatefulWidget {
  const _VoteSheet({required this.onVote});

  final Future<void> Function(bool end) onVote;

  @override
  State<_VoteSheet> createState() => _VoteSheetState();
}

class _VoteSheetState extends State<_VoteSheet> {
  bool _busy = false;
  String? _error;

  Future<void> _vote(bool end) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.onVote(end);
      if (mounted) Navigator.pop(context, end);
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
      padding: const EdgeInsets.fromLTRB(24, 10, 24, 24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text(
            '팀을 종료할까요?',
            style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 10),
          Text(
            '함께 달린 지 2시간이 넘었어요. 참가자 몇 명이 종료를 누르면 팀 기록이 지금까지의 기록으로 끝나요. '
            '30분 동안 아무도 끝내지 않기를 누르지 않아도 끝나요. 내 러닝은 계속돼요.',
            style: TextStyle(
              fontSize: 15,
              height: 1.5,
              color: AppColors.textSecondary,
            ),
          ),
          const SizedBox(height: 26),
          InlineNotice(_error, padding: const EdgeInsets.only(bottom: 10)),
          FriendSheetButton(
            label: '종료',
            filled: true,
            onPressed: _busy ? null : () => _vote(true),
          ),
          const SizedBox(height: 10),
          FriendSheetButton(
            label: '끝내지 않기',
            onPressed: _busy ? null : () => _vote(false),
          ),
        ],
      ),
    ),
  );
}
