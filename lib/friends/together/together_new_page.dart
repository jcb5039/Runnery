import 'dart:async';

import 'package:flutter/material.dart';

import '../../design_system/app_colors.dart';
import '../../design_system/inline_notice.dart';
import '../../design_system/app_radius.dart';
import '../../design_system/app_spacing.dart';
import '../../home/running/running_home_page.dart'
    show RunningGoal, RunningGoalInput, RunningMode, RunningModeSegment;
import '../../home/running/running_start_page.dart' show runningNumberStyle;
import '../../record/models/running_record.dart' show clockText;
import '../data/friend_store.dart';
import '../data/together_store.dart';
import '../widgets/friend_widgets.dart';
import 'together_lobby_page.dart';
import '../../notifications/push_service.dart';

/// 17-5 함께 달리기 약속 만들기: 친구(여러 명), 날짜(오늘부터 7일), 시간, 목표 거리를 골라 보냅니다.
/// [quick]이면 '친구와 함께 달리기': 친구와 목표(혼자 달릴 때와 같은 자유 러닝·거리 목표·시간 목표)를
/// 고르면 지금 시각으로 보내고 바로 대기실로 갑니다.
class TogetherNewPage extends StatefulWidget {
  const TogetherNewPage({
    super.key,
    required this.friends,
    this.preselected = const [],
    this.quick = false,
    this.store,
  });

  final FriendStore friends;

  /// 처음부터 골라 둘 친구 uid(친구 목록·다시 약속 잡기에서 들어올 때).
  final List<String> preselected;
  final bool quick;

  /// 테스트에서만 넣습니다. 없으면 앱 전체 저장소를 씁니다.
  final TogetherStore? store;

  @override
  State<TogetherNewPage> createState() => _TogetherNewPageState();
}

class _TogetherNewPageState extends State<TogetherNewPage>
    with RunningGoalInput<TogetherNewPage> {
  TogetherStore get _store => widget.store ?? TogetherStore.instance;

  /// '친구와 함께 달리기'의 목표. 혼자 달릴 때의 시작 시트와 같은 기본값입니다.
  RunningMode _mode = RunningMode.free;
  double _goalKm = RunningGoal.defaultKm;
  int _goalMinutes = RunningGoal.defaultMinutes;

  @override
  RunningMode get goalMode => _mode;
  @override
  double get goalKm => _goalKm;
  @override
  int get goalMinutes => _goalMinutes;
  @override
  void setGoalKm(double km) => setState(() => _goalKm = km);
  @override
  void setGoalMinutes(int minutes) => setState(() => _goalMinutes = minutes);

  @override
  void dispose() {
    disposeGoalInput();
    super.dispose();
  }

  late final Set<String> _selected = {...widget.preselected};
  int _day = 0;
  TimeOfDay _time = const TimeOfDay(hour: 8, minute: 0);
  int _km = 5;
  bool _sending = false;

  /// 보내지 못한 이유. 맨 아래 보내기 버튼 바로 위에 빨간 글씨로 보여 줍니다.
  String? _error;

  /// 오늘부터 7일.
  List<DateTime> get _days {
    final now = _store.now;
    final today = DateTime(now.year, now.month, now.day);
    return [for (var i = 0; i < 7; i++) today.add(Duration(days: i))];
  }

  DateTime get _when {
    final day = _days[_day];
    return DateTime(day.year, day.month, day.day, _time.hour, _time.minute);
  }

  @override
  void initState() {
    super.initState();
    // 오늘 오전 8시가 이미 지났으면 내일로 골라 둡니다.
    if (!_when.isAfter(_store.now)) _day = 1;
    unawaited(widget.friends.refresh());
  }

  Future<void> _pickTime() async {
    final picked = await showTimePicker(
      context: context,
      initialTime: _time,
      helpText: '약속 시간',
      cancelText: '취소',
      confirmText: '확인',
    );
    if (picked != null) setState(() => _time = picked);
  }

  void _toggle(String uid) => setState(() {
    if (!_selected.remove(uid) && _selected.length < Together.maxMembers - 1) {
      _selected.add(uid);
    }
  });

  Future<void> _send(List<PublicProfile> chosen) async {
    if (_sending) return;
    setState(() {
      _sending = true;
      _error = null;
    });
    try {
      if (widget.quick) {
        final id = await _store.startNow(
          chosen,
          goalKm: _mode == RunningMode.distanceGoal ? _goalKm : 0,
          goalMinutes: _mode == RunningMode.timeGoal ? _goalMinutes : 0,
        );
        if (!mounted) return;
        // 요청을 보냈으니 알림 허용을 아직 묻지 않았으면 안내하고 묻습니다(친구의 답을 알림으로 받는 것은 아니고,
        // 다음에 내가 요청을 받을 때를 위해서입니다).
        await PushService.instance.maybeAsk(context);
        if (!mounted) return;
        await Navigator.of(context).pushReplacement(
          MaterialPageRoute<void>(
            builder: (_) => TogetherLobbyPage(
              id: id,
              store: widget.store,
              friends: widget.friends,
            ),
          ),
        );
        return;
      }
      await _store.create(chosen, _when, _km.toDouble());
      if (mounted) await PushService.instance.maybeAsk(context);
      if (mounted) Navigator.pop(context);
    } on FriendException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([widget.friends, _store]),
    builder: (context, _) {
      final friends = widget.friends.friends;
      final chosen = [
        for (final f in friends)
          if (_selected.contains(f.uid)) f,
      ];
      final busyDays = {
        for (final t in _store.active)
          DateTime(t.startsAt.year, t.startsAt.month, t.startsAt.day),
      };
      final quick = widget.quick;
      final inPast = !quick && !_when.isAfter(_store.now);
      final canSend = chosen.isNotEmpty && !inPast && !_sending;
      final day = _days[_day];
      return Scaffold(
        backgroundColor: AppColors.background,
        appBar: friendAppBar(context, quick ? '친구와 함께 달리기' : '함께 달리기 약속'),
        bottomNavigationBar: SafeArea(
          minimum: const EdgeInsets.fromLTRB(24, 8, 24, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              InlineNotice(
                _error,
                textAlign: TextAlign.center,
                padding: const EdgeInsets.only(bottom: 8),
              ),
              FriendSheetButton(
                label: _sending
                    ? '보내는 중이에요'
                    : quick
                    ? '요청 보내기'
                    : '약속 보내기',
                filled: true,
                onPressed: canSend ? () => _send(chosen) : null,
              ),
            ],
          ),
        ),
        body: LayoutBuilder(
          builder: (context, box) => ListView(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.screenHorizontal,
              20,
              AppSpacing.screenHorizontal,
              AppSpacing.space6,
            ),
            children: [
              // '친구와 함께 달리기'는 목표 칸이 화면 위에서 30% 아래쯤에서 시작하게 친구 칸 높이를 채웁니다
              // (친구가 많아 더 길면 그 아래에 이어서, 2026-12-11).
              ConstrainedBox(
                constraints: BoxConstraints(
                  minHeight: quick ? box.maxHeight * 0.3 : 0,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _title('누구와 달릴까요?'),
                    const SizedBox(height: 14),
                    if (friends.isEmpty)
                      Text(
                        widget.friends.loading ? '불러오는 중이에요' : '먼저 친구를 추가해주세요',
                        style: TextStyle(color: AppColors.textSecondary),
                      )
                    else
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          for (final f in friends)
                            FriendChoice(
                              person: f,
                              selected: _selected.contains(f.uid),
                              onTap: () => _toggle(f.uid),
                            ),
                        ],
                      ),
                  ],
                ),
              ),
              if (quick) ...[
                const SizedBox(height: 28),
                _title('목표를 정해주세요'),
                const SizedBox(height: 14),
                RunningModeSegment(
                  selected: _mode,
                  onChanged: (mode) {
                    closeGoalKeypad();
                    setState(() => _mode = mode);
                  },
                ),
                if (_mode != RunningMode.free) goalPicker(),
                if (goalNotice case final notice?) ...[
                  const SizedBox(height: 12),
                  Text(
                    notice,
                    style: TextStyle(fontSize: 12, color: AppColors.error),
                  ),
                ],
                if (goalEditing) goalKeypad(),
              ],
              if (!quick) ...[
                const SizedBox(height: 28),
                _title('날짜'),
                const SizedBox(height: 14),
                Row(
                  children: [
                    for (final (i, d) in _days.indexed) ...[
                      if (i > 0) const SizedBox(width: 4),
                      Expanded(
                        child: _DayChoice(
                          day: d,
                          selected: i == _day,
                          busy: busyDays.contains(d),
                          onTap: () => setState(() => _day = i),
                        ),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 26),
                _title('시간'),
                const SizedBox(height: 10),
                InkWell(
                  onTap: _pickTime,
                  child: Container(
                    height: 46,
                    decoration: BoxDecoration(
                      border: Border(
                        bottom: BorderSide(color: AppColors.borderControl),
                      ),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            clockText(_when),
                            style: const TextStyle(
                              fontSize: 17,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ),
                        Icon(
                          Icons.schedule,
                          size: 20,
                          color: AppColors.textSecondary,
                        ),
                      ],
                    ),
                  ),
                ),
                if (inPast) ...[
                  const SizedBox(height: 8),
                  Text(
                    '지난 시간이에요. 다른 시간을 골라주세요',
                    style: TextStyle(fontSize: 12, color: AppColors.error),
                  ),
                ],
                const SizedBox(height: 26),
                _title('목표 거리'),
                const SizedBox(height: 14),
                Row(
                  children: [
                    for (final (i, km) in Together.kmOptions.indexed) ...[
                      if (i > 0) const SizedBox(width: 8),
                      Expanded(
                        child: FriendPillButton(
                          label: '$km km',
                          filled: km == _km,
                          onPressed: () => setState(() => _km = km),
                        ),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 24),
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: AppColors.surface,
                    borderRadius: const BorderRadius.all(Radius.circular(20)),
                    border: Border.all(color: AppColors.divider),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        Icons.calendar_today_outlined,
                        color: AppColors.textSecondary,
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '${day.month}월 ${day.day}일 (${weekdayLetter(day)}) '
                              '${clockText(_when)} · $_km km',
                              style: const TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const SizedBox(height: 8),
                            Text(
                              chosen.isEmpty
                                  ? '함께 달릴 친구를 골라주세요'
                                  : '${chosen.map((f) => f.name).join(', ')} 님에게 약속을 보내요',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w500,
                                color: AppColors.textSecondary,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
      );
    },
  );

  Widget _title(String text) => Text(
    text,
    style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
  );
}

class _DayChoice extends StatelessWidget {
  const _DayChoice({
    required this.day,
    required this.selected,
    required this.busy,
    required this.onTap,
  });

  final DateTime day;
  final bool selected, busy;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final ink = selected ? AppColors.background : AppColors.textPrimary;
    return Semantics(
      selected: selected,
      button: true,
      label: '${day.month}월 ${day.day}일 ${weekdayLetter(day)}요일',
      excludeSemantics: true,
      child: Material(
        color: selected ? AppColors.textPrimary : Colors.transparent,
        borderRadius: AppRadius.pillBorder,
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: SizedBox(
            height: 66,
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(
                  weekdayLetter(day),
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: selected
                        ? AppColors.background
                        : AppColors.textTertiary,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  '${day.day}',
                  style: runningNumberStyle(
                    22,
                    weight: FontWeight.w600,
                    color: ink,
                  ),
                ),
                const SizedBox(height: 4),
                Container(
                  width: 4,
                  height: 4,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: !busy
                        ? Colors.transparent
                        : selected
                        ? AppColors.background
                        : AppColors.textTertiary,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
