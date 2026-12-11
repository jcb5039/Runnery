part of 'running_home_page.dart';

// ── 시작 시트 ─────────────────────────────────────────

class _StartSheet extends StatefulWidget {
  const _StartSheet({
    required this.mode,
    required this.goalKm,
    required this.goalMinutes,
    required this.onGoalKmChanged,
    required this.onGoalMinutesChanged,
    required this.onEditingChanged,
    required this.voiceGuide,
    required this.autoPause,
    required this.canStart,
    required this.onModeChanged,
    required this.onVoiceGuideToggled,
    required this.onAutoPauseToggled,
    required this.onStart,
  });

  final RunningMode mode;
  final double goalKm;
  final int goalMinutes;
  final ValueChanged<double> onGoalKmChanged;
  final ValueChanged<int> onGoalMinutesChanged;

  /// 목표 키패드가 열리고 닫힐 때. 열려 있는 동안 지도 버튼을 숨겨 시트가 위로 올라갈 자리를 만듭니다.
  final ValueChanged<bool> onEditingChanged;
  final bool voiceGuide;
  final bool autoPause;
  final bool canStart;
  final ValueChanged<RunningMode> onModeChanged;
  final VoidCallback onVoiceGuideToggled;
  final VoidCallback onAutoPauseToggled;
  final VoidCallback onStart;

  @override
  State<_StartSheet> createState() => _StartSheetState();
}

class _StartSheetState extends State<_StartSheet>
    with RunningGoalInput<_StartSheet> {
  @override
  RunningMode get goalMode => widget.mode;
  @override
  double get goalKm => widget.goalKm;
  @override
  int get goalMinutes => widget.goalMinutes;
  @override
  void setGoalKm(double km) => widget.onGoalKmChanged(km);
  @override
  void setGoalMinutes(int minutes) => widget.onGoalMinutesChanged(minutes);
  @override
  void goalEditingChanged(bool editing) => widget.onEditingChanged(editing);

  String get _description => switch (widget.mode) {
    RunningMode.free =>
      widget.voiceGuide
          ? '목표 없이 편하게 달려요. 1 km마다 음성으로 알려드려요.'
          : '목표 없이 편하게 달려요.',
    RunningMode.distanceGoal =>
      widget.voiceGuide ? '정한 거리를 채우면 음성으로 알려드려요.' : '정한 거리까지 달려요.',
    RunningMode.timeGoal =>
      widget.voiceGuide ? '정한 시간을 채우면 음성으로 알려드려요.' : '정한 시간 동안 달려요.',
  };

  @override
  void dispose() {
    disposeGoalInput();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final editing = goalEditing;
    final notice = goalNotice;
    return Container(
      padding: const EdgeInsets.all(AppSpacing.space5),
      decoration: BoxDecoration(
        color: AppColors.background.withValues(alpha: 0.96),
        borderRadius: AppRadius.sheetBorder,
        border: Border.all(color: AppColors.divider),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // 키패드를 여는 동안에는 숫자·시작하기·키패드만 남겨 작은 화면에서도 가려지지 않게 합니다.
          if (!editing) ...[
            Text(
              '목표를 정해주세요',
              style: TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.w700,
                color: AppColors.textPrimary,
              ),
            ),
            const SizedBox(height: AppSpacing.space4),
            RunningModeSegment(
              selected: widget.mode,
              onChanged: widget.onModeChanged,
            ),
          ],
          if (widget.mode != RunningMode.free) goalPicker(),
          const SizedBox(height: AppSpacing.space3),
          if (notice != null)
            Text(notice, style: TextStyle(fontSize: 12, color: AppColors.error))
          else if (!editing)
            Text(
              _description,
              style: TextStyle(fontSize: 12, color: AppColors.textSecondary),
            ),
          if (!editing) ...[
            const SizedBox(height: AppSpacing.space3),
            Wrap(
              spacing: AppSpacing.space2,
              runSpacing: AppSpacing.space2,
              children: [
                StatusChip(
                  label: widget.voiceGuide ? '음성 안내 켜짐' : '음성 안내 꺼짐',
                  icon: widget.voiceGuide
                      ? Icons.volume_up_outlined
                      : Icons.volume_off_outlined,
                  floating: false,
                  onTap: widget.onVoiceGuideToggled,
                ),
                if (RunningConfig.autoPauseAvailable)
                  StatusChip(
                    label: widget.autoPause ? '자동 일시정지 켜짐' : '자동 일시정지 꺼짐',
                    icon: Icons.pause,
                    floating: false,
                    onTap: widget.onAutoPauseToggled,
                  ),
              ],
            ),
          ],
          const SizedBox(height: AppSpacing.space5),
          PrimaryButton(
            label: widget.canStart ? '시작하기' : 'GPS를 잡으면 시작할 수 있어요',
            icon: Icons.play_arrow_rounded,
            loading: !widget.canStart,
            onPressed: widget.canStart ? widget.onStart : null,
          ),
          AnimatedSize(
            duration: AppMotion.startSheet,
            curve: AppMotion.pushSlideCurve,
            alignment: Alignment.topCenter,
            // 숫자·키패드 바깥(지도, 칩, 시작하기 등)을 누르면 입력을 확정합니다.
            child: editing
                ? goalKeypad()
                : const SizedBox(width: double.infinity),
          ),
        ],
      ),
    );
  }
}

/// 목표 고르기(거리·시간)의 숫자 입력·키패드·−/+·자주 쓰는 값. 혼자 달릴 때의 시작 시트와
/// '친구와 함께 달리기'(together_new_page.dart)가 같이 씁니다(2026-12-11).
mixin RunningGoalInput<T extends StatefulWidget> on State<T> {
  RunningMode get goalMode;
  double get goalKm;
  int get goalMinutes;
  void setGoalKm(double km);
  void setGoalMinutes(int minutes);

  /// 키패드가 열리고 닫힐 때.
  void goalEditingChanged(bool editing) {}

  /// 숫자와 키패드를 한 영역으로 묶어, 그 바깥을 누르면 입력을 확정합니다.
  final Object _keypadRegion = Object();

  /// 키패드로 입력 중인 글자. null이면 키패드가 닫혀 있습니다.
  String? _input;
  String? _notice;
  Timer? _noticeTimer;

  bool get goalEditing => _input != null;

  /// 잘못 넣은 값 안내(2.5초 뒤 사라짐).
  String? get goalNotice => _notice;

  bool get _distance => goalMode == RunningMode.distanceGoal;

  void disposeGoalInput() => _noticeTimer?.cancel();

  void _showNotice(String text) {
    HapticFeedback.heavyImpact();
    _noticeTimer?.cancel();
    setState(() => _notice = text);
    _noticeTimer = Timer(const Duration(milliseconds: 2500), () {
      if (mounted) setState(() => _notice = null);
    });
  }

  void _openKeypad() {
    if (_input != null) return;
    HapticFeedback.selectionClick();
    setState(() => _input = '');
    goalEditingChanged(true);
  }

  /// 키패드를 닫고 값을 확정합니다. 빈 값이면 이전 값을 그대로 둡니다.
  void closeGoalKeypad() {
    final input = _input;
    if (input == null) return;
    setState(() => _input = null);
    goalEditingChanged(false);
    if (input.isEmpty) return;
    if (_distance) {
      final km = double.tryParse(input);
      if (km == null || km < RunningGoal.minKm || km > RunningGoal.maxKm) {
        return _showNotice('0.1 ~ 99.99 km 사이로 입력해주세요');
      }
      setGoalKm(RunningGoal.roundKm(km));
    } else {
      final (h, m) = _timeDigits(input);
      if (m > 59) return _showNotice('분은 59분까지 입력할 수 있어요');
      final minutes = h * 60 + m;
      if (minutes < RunningGoal.minMinutes ||
          minutes > RunningGoal.maxMinutes) {
        return _showNotice('1분 ~ 9시간 59분 사이로 입력해주세요');
      }
      setGoalMinutes(minutes);
    }
  }

  /// 시간은 오른쪽부터 채웁니다: 4 → 00:04, 45 → 00:45, 130 → 01:30.
  static (int, int) _timeDigits(String input) {
    final digits = input.padLeft(4, '0');
    return (int.parse(digits.substring(0, 2)), int.parse(digits.substring(2)));
  }

  void _onKey(String key) {
    final input = _input;
    if (input == null) return;
    HapticFeedback.selectionClick();
    final String next;
    if (key == '⌫') {
      next = input.isEmpty ? input : input.substring(0, input.length - 1);
    } else if (_distance) {
      final dot = input.indexOf('.');
      if (key == '.') {
        next = dot >= 0 ? input : (input.isEmpty ? '0.' : '$input.');
      } else if (dot >= 0) {
        // 소수점 아래는 둘째 자리까지.
        next = input.length - dot > 2 ? input : input + key;
      } else {
        // 정수는 두 자리(99)까지, 앞자리 0은 하나만.
        next = input == '0'
            ? key
            : input.length >= 2
            ? input
            : input + key;
      }
    } else {
      // 4자리(9:59)까지. 맨 앞의 0은 의미가 없어 받지 않습니다.
      next = input.length >= 4 || (input.isEmpty && key == '0')
          ? input
          : input + key;
    }
    setState(() => _input = next);
  }

  String get _valueText {
    final input = _input;
    if (_distance) {
      if (input == null) return goalKm.toStringAsFixed(2);
      return input.isEmpty ? '0.00' : input;
    }
    final (h, m) = input == null
        ? (goalMinutes ~/ 60, goalMinutes % 60)
        : _timeDigits(input);
    return '${h.toString().padLeft(2, '0')}:${m.toString().padLeft(2, '0')}';
  }

  /// 큰 목표 숫자, 양옆 −/+, 자주 쓰는 값.
  Widget goalPicker() {
    final km = goalKm, minutes = goalMinutes;
    final editing = _input != null;
    final double? snappedDown = _distance
        ? RunningGoal.roundKm(
            ((km / RunningGoal.kmStep - 1e-9).ceil() - 1) * RunningGoal.kmStep,
          )
        : null;
    final double? snappedUp = _distance
        ? RunningGoal.roundKm(
            ((km / RunningGoal.kmStep + 1e-9).floor() + 1) * RunningGoal.kmStep,
          )
        : null;
    return _GoalPicker(
      value: _valueText,
      showPresets: !editing,
      unit: _distance ? '킬로미터' : '시간 : 분',
      unitShort: _distance ? 'km' : null,
      editing: editing,
      dimmed: editing && _input!.isEmpty,
      tapRegion: _keypadRegion,
      onValueTap: _openKeypad,
      presets: _distance
          ? [
              for (final p in RunningGoal.kmPresets)
                (RunningGoal.km(p), (p - km).abs() < 0.001, () => setGoalKm(p)),
            ]
          : [
              for (final p in RunningGoal.minutePresets)
                (RunningGoal.minutes(p), p == minutes, () => setGoalMinutes(p)),
            ],
      onMinus: _distance
          ? (snappedDown! >= RunningGoal.minKm
                ? () => setGoalKm(snappedDown)
                : null)
          : (minutes - RunningGoal.minuteStep >= RunningGoal.minMinutes
                ? () => setGoalMinutes(minutes - RunningGoal.minuteStep)
                : null),
      onPlus: _distance
          ? (snappedUp! <= RunningGoal.maxKm
                ? () => setGoalKm(snappedUp)
                : null)
          : (minutes + RunningGoal.minuteStep <= RunningGoal.maxMinutes
                ? () => setGoalMinutes(minutes + RunningGoal.minuteStep)
                : null),
    );
  }

  /// 목표 직접 입력 키패드. 숫자·키패드 바깥을 누르면 입력을 확정합니다.
  Widget goalKeypad() => TapRegion(
    groupId: _keypadRegion,
    onTapOutside: (_) => closeGoalKeypad(),
    child: _GoalKeypad(
      decimal: _distance,
      onKey: _onKey,
      onDone: closeGoalKeypad,
    ),
  );
}

/// 거리·시간 목표: 크게 보이는 목표 숫자와 양옆 −/+, 자주 쓰는 값 버튼.
class _GoalPicker extends StatelessWidget {
  const _GoalPicker({
    required this.value,
    required this.showPresets,
    required this.unitShort,
    required this.unit,
    required this.editing,
    required this.dimmed,
    required this.tapRegion,
    required this.onValueTap,
    required this.presets,
    required this.onMinus,
    required this.onPlus,
  });

  final String value;
  final bool showPresets;
  final String unit;

  /// 큰 숫자 바로 옆의 짧은 단위. 예: km. 시간은 아래 '시간 : 분' 라벨만 둡니다.
  final String? unitShort;
  final bool editing;

  /// 입력 중인데 아직 아무것도 누르지 않았을 때 흐리게 보입니다.
  final bool dimmed;
  final Object tapRegion;
  final VoidCallback onValueTap;

  /// (문구, 선택됨, 눌렀을 때)
  final List<(String, bool, VoidCallback)> presets;
  final VoidCallback? onMinus;
  final VoidCallback? onPlus;

  @override
  Widget build(BuildContext context) {
    Widget step(IconData icon, String tooltip, VoidCallback? onPressed) =>
        IconButton(
          tooltip: tooltip,
          onPressed: onPressed == null
              ? null
              : () {
                  HapticFeedback.selectionClick();
                  onPressed();
                },
          icon: Icon(icon),
          color: AppColors.textPrimary,
          disabledColor: AppColors.textTertiary,
          style: IconButton.styleFrom(
            side: BorderSide(color: AppColors.borderDefault),
          ),
        );

    return Padding(
      padding: EdgeInsets.only(top: editing ? 0 : AppSpacing.space5),
      child: Column(
        children: [
          Row(
            children: [
              step(Icons.remove, '목표 줄이기', onMinus),
              Expanded(
                child: TapRegion(
                  groupId: tapRegion,
                  child: Semantics(
                    button: true,
                    label: '목표 직접 입력',
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: onValueTap,
                      child: Column(
                        children: [
                          FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              crossAxisAlignment: CrossAxisAlignment.baseline,
                              textBaseline: TextBaseline.alphabetic,
                              children: [
                                Text(
                                  value,
                                  maxLines: 1,
                                  style: TextStyle(
                                    fontSize: 64,
                                    height: 1.05,
                                    fontWeight: FontWeight.w900,
                                    fontStyle: FontStyle.italic,
                                    letterSpacing: -1,
                                    fontFeatures: const [
                                      FontFeature.tabularFigures(),
                                    ],
                                    color: dimmed
                                        ? AppColors.textTertiary
                                        : AppColors.textPrimary,
                                  ),
                                ),
                                if (unitShort != null) ...[
                                  const SizedBox(width: 6),
                                  Text(
                                    unitShort!,
                                    style: TextStyle(
                                      fontSize: 20,
                                      fontWeight: FontWeight.w700,
                                      color: AppColors.textSecondary,
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                          const SizedBox(height: AppSpacing.space2),
                          // 입력 중에는 밑줄을 굵게 해 바로 입력되는 곳임을 보여 줍니다.
                          AnimatedContainer(
                            duration: const Duration(milliseconds: 150),
                            width: 180,
                            height: editing ? 3 : 2,
                            color: AppColors.textPrimary,
                          ),
                          const SizedBox(height: AppSpacing.space2),
                          Text(
                            unit,
                            style: TextStyle(
                              fontSize: 13,
                              color: AppColors.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              step(Icons.add, '목표 늘리기', onPlus),
            ],
          ),
          if (showPresets) ...[
            const SizedBox(height: AppSpacing.space5),
            Row(
              children: [
                for (final (i, (text, selected, onTap)) in presets.indexed) ...[
                  if (i > 0) const SizedBox(width: AppSpacing.space2),
                  Expanded(
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () {
                        HapticFeedback.selectionClick();
                        onTap();
                      },
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 150),
                        height: 36,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: selected
                              ? AppColors.textPrimary
                              : Colors.transparent,
                          borderRadius: AppRadius.pillBorder,
                          border: Border.all(
                            color: selected
                                ? AppColors.textPrimary
                                : AppColors.borderDefault,
                          ),
                        ),
                        child: Text(
                          text,
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: selected
                                ? FontWeight.w700
                                : FontWeight.w500,
                            color: selected
                                ? AppColors.onInverse
                                : AppColors.textSecondary,
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ],
        ],
      ),
    );
  }
}

/// 목표 직접 입력 키패드. 거리는 소수점 키가 있고, 시간은 숫자만 받습니다.
class _GoalKeypad extends StatelessWidget {
  const _GoalKeypad({
    required this.decimal,
    required this.onKey,
    required this.onDone,
  });

  final bool decimal;
  final ValueChanged<String> onKey;
  final VoidCallback onDone;

  @override
  Widget build(BuildContext context) {
    Widget key(String label) => Expanded(
      child: label.isEmpty
          ? const SizedBox(height: 48)
          : InkWell(
              borderRadius: BorderRadius.circular(12),
              onTap: () => onKey(label),
              child: SizedBox(
                height: 48,
                child: Center(
                  child: label == '⌫'
                      ? Icon(
                          Icons.backspace_outlined,
                          color: AppColors.textPrimary,
                          semanticLabel: '지우기',
                        )
                      : Text(
                          label,
                          style: TextStyle(
                            fontSize: 24,
                            fontWeight: FontWeight.w600,
                            color: AppColors.textPrimary,
                          ),
                        ),
                ),
              ),
            ),
    );

    return Padding(
      padding: const EdgeInsets.only(top: AppSpacing.space3),
      child: Column(
        children: [
          Align(
            alignment: Alignment.centerRight,
            child: TextButton(
              onPressed: onDone,
              child: Text(
                '완료',
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                  color: AppColors.textPrimary,
                ),
              ),
            ),
          ),
          for (final row in [
            ['1', '2', '3'],
            ['4', '5', '6'],
            ['7', '8', '9'],
            [decimal ? '.' : '', '0', '⌫'],
          ])
            Row(children: [for (final k in row) key(k)]),
        ],
      ),
    );
  }
}

/// 세그먼트: 높이 44, 선택은 흰 배경 + 검정 글자. (가이드: 선택 탭에 주황 금지)
/// 혼자 달릴 때의 시작 시트와 '친구와 함께 달리기'가 같이 씁니다.
class RunningModeSegment extends StatelessWidget {
  const RunningModeSegment({
    super.key,
    required this.selected,
    required this.onChanged,
  });

  final RunningMode selected;
  final ValueChanged<RunningMode> onChanged;

  static const _labels = {
    RunningMode.free: '자유 러닝',
    RunningMode.distanceGoal: '거리 목표',
    RunningMode.timeGoal: '시간 목표',
  };

  @override
  Widget build(BuildContext context) {
    return Container(
      height: AppComponentMetrics.segmentHeights[1],
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        borderRadius: AppRadius.pillBorder,
        border: Border.all(color: AppColors.borderDefault),
      ),
      child: Row(
        children: [
          for (final mode in RunningMode.values)
            Expanded(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => onChanged(mode),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 150),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: mode == selected
                        ? AppColors.textPrimary
                        : Colors.transparent,
                    borderRadius: AppRadius.pillBorder,
                  ),
                  child: Text(
                    _labels[mode]!,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: mode == selected
                          ? FontWeight.w700
                          : FontWeight.w500,
                      color: mode == selected
                          ? AppColors.onInverse
                          : AppColors.textSecondary,
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
