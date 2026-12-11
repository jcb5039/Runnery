import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:geocoding/geocoding.dart';
import 'package:geolocator/geolocator.dart';
import 'package:maplibre_gl/maplibre_gl.dart' show LatLng;
import 'package:wakelock_plus/wakelock_plus.dart';

import '../../account/account_store.dart';
import '../../design_system/app_colors.dart';
import '../../design_system/app_component_metrics.dart';
import '../../design_system/app_motion.dart';
import '../../design_system/app_radius.dart';
import '../../design_system/app_spacing.dart';
import '../../design_system/app_text_styles.dart';
import 'calorie_quest.dart';
import 'friend_glide.dart';
import 'running_home_page.dart';
import 'running_live_activity.dart';
import 'running_voice.dart';
import 'running_watch_link.dart';
import 'run_draft.dart';
import 'running_result_page.dart';
import '../../friends/data/record_share.dart';
import '../../friends/crew/crew_run_pages.dart'
    show CrewLeadListener, crewRunColor;
import '../../friends/data/crew_store.dart';
import '../../friends/data/together_live.dart';
import '../../friends/data/together_store.dart';
import '../../friends/friends_feature.dart';
import '../../record/data/record_from_session.dart';
import '../../record/data/record_places.dart';
import '../../record/data/route_thumbnails.dart';
import '../../record/data/running_record_store.dart';
import '../../record/list/detail/record_detail_page.dart' show RecordRouteMap;

part 'running_config.dart';
part 'running_session.dart';
part 'running_cards.dart';
part 'running_widgets.dart';

// ═════════════════════════════════════════════════════
// 06 실시간 러닝 · 06-3 접힌 카드 · 07 일시정지 · 08 종료 확인
// ═════════════════════════════════════════════════════

enum _EndAction { save, keepRunning, discard }

class RunningStartPage extends StatefulWidget {
  const RunningStartPage({
    super.key,
    required this.options,
    this.initialCenter,
    this.togetherId,
    this.crewRun,
  });

  final RunningStartOptions options;

  /// 함께 달리기 대기실에서 시작했으면 그 약속 번호. 저장한 뒤 결과를 약속에 올립니다.
  final String? togetherId;

  /// 크루 대기실에서 함께 출발했으면 그 모집. 같은 모집 사람들과 위치를 주고받고,
  /// 저장한 뒤 내 기록을 모집에 올리며, 결과 화면에서 팀장은 팀을 끝낼 수 있습니다.
  final CrewRunLink? crewRun;

  /// 시작 화면에서 마지막으로 잡힌 위치. 지도가 엉뚱한 곳에서 시작하지 않게 합니다.
  final LatLng? initialCenter;

  @override
  State<RunningStartPage> createState() => _RunningStartPageState();
}

class _RunningStartPageState extends State<RunningStartPage>
    with TickerProviderStateMixin {
  static const _zoom = MapZoom.running;

  late final _session = RunningSession(
    autoPause: RunningConfig.autoPauseAvailable && widget.options.autoPause,
    weightKg:
        AccountStore.instance.current?.weightKg ??
        RunningConfig.defaultWeightKg,
  );
  final _map = JumpMapController();

  /// 함께 달리는 사람의 점을 받은 위치 사이로 천천히 옮깁니다(2026-12-11). 지도는 0.5초마다 다시
  /// 만들어지고(러닝 시계), 그때마다 지금 그릴 자리를 계산합니다.
  final _glide = FriendGlide();

  /// 내 위치를 따라가는지. 지도를 옮기거나 확대·축소하면 그 자리에 고정하고(저절로 돌아가지 않음),
  /// '현재 위치' 버튼을 누를 때만 다시 따라갑니다. 확대 정도는 러닝을 끝낼 때까지 사용자가 정한 값을 씁니다.
  bool _followUser = true;
  bool _ending = false;
  bool _goalReached = false;

  /// 0이면 원래 화면, 1이면 집중 화면(달리기 속도일 때 숫자를 외곽선으로 크게, 지도는 선명하게).
  late final _focus = AnimationController(
    vsync: this,
    duration: AppMotion.runningTransition,
  );
  bool _focused = false;

  /// 달성을 알린 칼로리 퀘스트 단계 수.
  int _questShown = 0;
  bool _questSheetOpen = false;

  /// 오늘(또는 이번 주) 이미 저장한 러닝의 칼로리. 퀘스트는 여기에 이번 러닝을 더해 셉니다.
  double _questBase = 0;
  double get _questKcal => _questBase + _session.calories;
  late final _liveActivity = RunningLiveActivity(
    onControl: _controlFromLockScreen,
  );

  final _voice = RunningVoice();

  /// 애플워치에 러닝 상태를 보내고 워치 버튼을 받습니다.
  late final _watch = RunningWatchLink(
    onControl: _controlFromWatch,
    onEvent: _session.diagnostics.event,
  );

  /// 음성 안내. 시작 화면에서 고른 값으로 시작하고, 워치에서 끄고 켤 수 있어요.
  late bool _voiceOn = widget.options.voiceGuide;

  /// 마지막으로 읽어 준 km. 1km를 넘을 때마다 한 번씩 안내합니다.
  int _spokenKm = 0;

  /// 앱이 백그라운드로 가고 돌아온 시각을 진단 기록에 남깁니다.
  late final AppLifecycleListener _lifecycle;
  Position? _followedPosition;

  /// 함께 달리기면 친구들과 거리·위치·지나간 길을 주고받습니다.
  TogetherLive? _live;

  @override
  void initState() {
    super.initState();
    // 달리는 중 기록을 보기 쉽도록 러닝 화면에서는 화면이 자동으로 꺼지지 않게 합니다.
    // (화면을 직접 꺼도 위치는 계속 받습니다.)
    WakelockPlus.enable();
    _session
      ..addListener(_followCamera)
      ..addListener(_checkGoal)
      ..addListener(_checkQuest)
      ..addListener(_updateLiveActivity)
      ..addListener(_updateWatch)
      ..addListener(_announceKm)
      ..addListener(_announceAutoPause)
      ..addListener(_checkFocus)
      ..addListener(_saveDraft)
      ..start();
    if (widget.togetherId case final id?) {
      _live = TogetherLive(id)..start();
      _session.addListener(_shareLive);
    } else if (widget.crewRun case final crew?) {
      _live = TogetherLive.channel(
        CrewStore.instance.liveChannel(crew.crewId, crew.runId),
      )..start();
      _session.addListener(_shareLive);
    }
    // '5킬로미터예요', '30분이에요': 거리는 받침이 없고 시간은 받침이 있습니다.
    final goal = _goalText;
    _say(
      goal == null
          ? '러닝을 시작합니다.'
          : '러닝을 시작합니다. 목표는 $goal${widget.options.mode == RunningMode.distanceGoal ? '예요' : '이에요'}.',
    );
    _liveActivity.start(_liveActivityState());
    _watch
      ..start()
      ..update(
        paused: false,
        autoPaused: false,
        ending: false,
        elapsed: Duration.zero,
        meters: 0,
        averagePace: null,
        voice: _voiceOn,
        routeCount: 0,
        routeSlice: _routeSlice,
        force: true,
      );
    _loadQuestBase();
    _lifecycle = AppLifecycleListener(
      onStateChange: (state) {
        _session.diagnostics.event('app', {'state': state.name});
        // 앱이 뒤로 가면 바로 적어 둡니다. 뒤에 있는 동안 iOS가 앱을 끌 수 있습니다.
        if (state != AppLifecycleState.resumed) _saveDraft(force: true);
      },
    );
  }

  @override
  void dispose() {
    // 끝났거나 화면을 닫으면 친구들에게 보이던 내 위치·지나간 길을 지웁니다.
    _live?.dispose();
    WakelockPlus.disable();
    _lifecycle.dispose();
    _liveActivity.end();
    _watch.end();
    _session.dispose();
    _map.dispose();
    _focus.dispose();
    super.dispose();
  }

  /// 앱이 꺼져도 다음에 되살릴 수 있게 지금까지의 기록을 적어 둡니다(10초마다, 상태가 바뀔 때).
  void _saveDraft({bool force = false}) => RunDraft.instance.update(
    _session,
    force: force,
    crewName: widget.crewRun?.crewName,
  );

  /// 지도에 그릴 함께 달리는 사람.
  /// 크루: 거리와 상관없이 모두, 먼저 끝낸 팀원도 끝난 자리까지 그립니다(멀면 화면 밖이라 지도를 움직여 봐요).
  /// 친구 약속: 달리는 중이거나 잠깐 멈춘, 1km 안의 친구만 그립니다.
  bool _showFriend(LiveFriend f) {
    if (widget.crewRun != null) return f.state != LiveFriendState.waiting;
    return (f.state == LiveFriendState.running ||
            f.state == LiveFriendState.paused) &&
        (_awayMeters(f) ?? double.infinity) <=
            RunningConfig.friendMapRadiusMeters;
  }

  void _followCamera() {
    // 화면이 안 보일 때는 지도를 움직이지 않아 배터리를 아낍니다. 돌아오면 다음 위치에서 따라갑니다.
    if (WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed) {
      return;
    }
    final p = _session.lastPosition;
    if (p == null || identical(p, _followedPosition)) return;
    _followedPosition = p;
    if (_followUser) _map.follow(LatLng(p.latitude, p.longitude));
  }

  void _shareLive() {
    final p = _session.lastPosition;
    final routePoint = _session.segments.lastOrNull?.lastOrNull?.latLng;
    _live?.update(
      meters: _session.distanceMeters,
      moving: _session.elapsed,
      paused: _session.status != RunningStatus.running || _session.autoPaused,
      position: p == null ? null : (p.latitude, p.longitude),
      routePoint: routePoint == null
          ? null
          : (routePoint.latitude, routePoint.longitude),
    );
  }

  /// 내 위치에서 친구까지 거리(m). 둘 중 하나라도 위치를 모르면 null.
  double? _awayMeters(LiveFriend f) {
    final me = _session.lastPosition;
    final friend = f.run?.position;
    if (me == null || friend == null) return null;
    return Geolocator.distanceBetween(
      me.latitude,
      me.longitude,
      friend.$1,
      friend.$2,
    );
  }

  /// 다이내믹 아일랜드에 보낼 값. 거리는 화면처럼 0.01 km 단위로 맞춥니다.
  Map<String, Object?> _liveActivityState() => {
    'distanceKm': double.parse(RunningFormat.km(_session.distanceMeters)),
    'pace': RunningFormat.livePace(_session.paceSecondsPerKm),
    'paused': _session.status == RunningStatus.paused || _session.autoPaused,
    'goal': widget.options.goalStatus(
      _session.distanceMeters,
      _session.elapsed,
    ),
    'elapsedSeconds': _session.elapsed.inSeconds,
    // 다이내믹 아일랜드 작은 칸: 거리 목표만 km, 자유·시간 목표는 달리는 시간을 보여 줍니다.
    'showTime': widget.options.mode != RunningMode.distanceGoal,
  };

  void _updateLiveActivity() => _liveActivity.update(_liveActivityState());

  void _updateWatch({bool force = false}) => _watch.update(
    paused: _session.status == RunningStatus.paused || _session.autoPaused,
    autoPaused: _session.autoPaused,
    ending: _ending,
    elapsed: _session.elapsed,
    meters: _session.distanceMeters,
    averagePace: _session.paceSecondsPerKm,
    voice: _voiceOn,
    routeCount: _session.segments.fold(0, (n, s) => n + s.length),
    routeSlice: _routeSlice,
    calories: _session.calories,
    weightKg: _session.weightKg,
    force: force,
  );

  /// 지나온 길의 [from]번째 점부터 [count]개(여러 구간을 이어서 셉니다).
  List<(double, double)> _routeSlice(int from, int count) {
    final result = <(double, double)>[];
    var index = 0;
    for (final segment in _session.segments) {
      if (result.length >= count) break;
      if (index + segment.length <= from) {
        index += segment.length;
        continue;
      }
      for (var i = from > index ? from - index : 0; i < segment.length; i++) {
        if (result.length >= count) break;
        final p = segment[i].latLng;
        result.add((p.latitude, p.longitude));
      }
      index += segment.length;
    }
    return result;
  }

  /// 워치 버튼. 종료는 폰에 종료 확인 창을 띄우고, 저장은 폰에서 합니다.
  void _controlFromWatch(String action) {
    if (!mounted) return;
    switch (action) {
      case 'end':
        _openEndSheet();
      case 'voice':
        setState(() => _voiceOn = !_voiceOn);
        _say('음성 안내를 켰어요.');
      default:
        _controlFromLockScreen(action);
    }
    _updateWatch(force: true);
  }

  /// 음성 안내가 켜져 있을 때만 읽습니다.
  void _say(String text) {
    if (_voiceOn) _voice.speak(text);
  }

  /// 읽기용 목표. 예: 5킬로미터, 30분. 자유 러닝이면 null.
  String? get _goalText => switch (widget.options.mode) {
    RunningMode.free => null,
    RunningMode.distanceGoal => RunningVoice.km(widget.options.goalKm),
    RunningMode.timeGoal => RunningGoal.minutes(widget.options.goalMinutes),
  };

  bool _wasAutoPaused = false;

  /// 자동 일시정지가 걸리고 풀릴 때 알려 줍니다.
  void _announceAutoPause() {
    final autoPaused = _session.autoPaused;
    if (autoPaused == _wasAutoPaused) return;
    _wasAutoPaused = autoPaused;
    _say(autoPaused ? '자동 일시정지.' : '다시 측정합니다.');
  }

  /// 1km마다 거리·시간·평균 페이스를 읽어 줍니다. 거리 목표면 남은 거리도 알려 줍니다.
  void _announceKm() {
    final km = (_session.distanceMeters / 1000).floor();
    if (km <= _spokenKm) return;
    _spokenKm = km;
    final pace = _session.paceSecondsPerKm;
    final options = widget.options;
    final left = options.mode == RunningMode.distanceGoal
        ? options.goalKm - _session.distanceMeters / 1000
        : null;
    _say(
      [
        '$km킬로미터.',
        '시간 ${RunningVoice.duration(_session.elapsed)}.',
        if (pace != null)
          '평균 페이스 ${RunningVoice.duration(Duration(seconds: pace.round()))}.',
        if (left != null && left > 0.05)
          '목표까지 ${left.toStringAsFixed(1)}킬로미터 남았어요.',
      ].join(' '),
    );
  }

  /// 목표를 처음 채운 순간 한 번만 진동과 음성으로 알립니다. 러닝은 계속 이어집니다.
  void _checkGoal() {
    if (_goalReached) return;
    final progress = widget.options.goalProgress(
      _session.distanceMeters,
      _session.elapsed,
    );
    if (progress == null || progress < 1) return;
    _goalReached = true;
    HapticFeedback.heavyImpact();
    _say(
      widget.options.mode == RunningMode.distanceGoal
          ? '목표 거리 $_goalText를 달성했어요. 계속 달려도 돼요.'
          : '목표 시간 $_goalText을 채웠어요. 계속 달려도 돼요.',
    );
    // 화면에는 러닝 카드의 목표 문구가 '목표 달성!'으로 바뀌어 보입니다(아래 알림은 버튼을 가려서 쓰지 않음).
  }

  Future<void> _loadQuestBase() async {
    if (!widget.options.calorieQuest) return;
    final since = widget.options.calorieQuestPeriod.start(DateTime.now());
    try {
      final records = await RunningRecordStore.instance.load();
      if (!mounted) return;
      var base = 0.0;
      for (final r in records) {
        if (!r.startedAt.isBefore(since)) base += r.energyKcal;
      }
      setState(() {
        _questBase = base;
        // 이전 러닝에서 이미 넘은 단계는 다시 알리지 않습니다.
        _questShown = math.max(
          _questShown,
          CalorieQuest.completed(
            base,
            period: widget.options.calorieQuestPeriod,
          ),
        );
      });
    } catch (_) {
      // 기록을 못 읽으면 이번 러닝 칼로리만으로 셉니다.
    }
  }

  /// 칼로리 퀘스트 단계를 새로 넘으면 진동·음성으로 알리고 달성 창을 띄웁니다. 기록은 계속됩니다.
  void _checkQuest() {
    if (!widget.options.calorieQuest) return;
    final done = CalorieQuest.completed(
      _questKcal,
      period: widget.options.calorieQuestPeriod,
    );
    if (done <= _questShown) return;
    _questShown = done;
    final stage = widget.options.calorieQuestPeriod.stages[done - 1];
    HapticFeedback.heavyImpact();
    _say('칼로리 퀘스트 $done단계 달성. ${stage.fullName}만큼 소모했어요.');
    // 이미 창이 떠 있거나 종료 확인 중이면 창은 띄우지 않습니다(카드의 퀘스트 줄은 바뀝니다).
    if (_ending || _questSheetOpen) return;
    _questSheetOpen = true;
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      barrierColor: AppColors.scrim,
      isScrollControlled: true,
      builder: (_) => CalorieQuestAchievedSheet(
        stageIndex: done - 1,
        period: widget.options.calorieQuestPeriod,
        listenable: _session,
        calories: () => _questKcal,
        elapsed: () => _session.elapsed,
      ),
    ).whenComplete(() => _questSheetOpen = false);
  }

  void _openQuestPage() {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => CalorieQuestPage(
          listenable: _session,
          calories: () => _questKcal,
          period: widget.options.calorieQuestPeriod,
        ),
      ),
    );
  }

  /// 시속 8km 이상이 3초 넘게 이어지면 집중 화면으로, 시속 8km 미만이 3초 넘게 이어지면 원래 화면으로 바꿉니다.
  /// 일시정지하면 바로 원래 화면입니다.
  void _checkFocus() {
    final fast = _session.runningFast;
    if (fast == _focused) return;
    _focused = fast;
    // 집중 화면에서는 함께 달리는 사람에게 위치를 덜 자주(10초마다) 올립니다.
    _live?.focused = fast;
    if (fast) {
      // 지도를 옮겨 고정했으면 집중 화면이 되어도 그 자리에 둡니다.
      _focus.forward();
    } else {
      _focus.reverse();
    }
  }

  /// '현재 위치' 버튼: 내 위치로 옮겨 다시 따라갑니다. 확대 정도는 지금 그대로 둡니다.
  void _recenter() {
    setState(() => _followUser = true);
    final p = _session.lastPosition;
    if (p != null) _map.moveTo(LatLng(p.latitude, p.longitude));
  }

  void _pause() {
    HapticFeedback.mediumImpact();
    _say('일시정지했어요.');
    _session.pause();
  }

  void _resume() {
    HapticFeedback.mediumImpact();
    // 자동 일시정지에서 다시 잴 때는 '다시 측정합니다' 안내가 따로 나옵니다.
    if (_session.autoPaused) return _session.resumeAutoPause();
    _say('다시 시작합니다.');
    _session.resume();
  }

  /// 잠금 화면 버튼. 화면과 상태가 이미 같거나 종료 창이 열려 있으면 무시합니다.
  void _controlFromLockScreen(String action) {
    if (!mounted || _ending) return;
    final stopped =
        _session.status == RunningStatus.paused || _session.autoPaused;
    if (action == 'pause' && !stopped) _pause();
    if (action == 'resume' && stopped) _resume();
  }

  Future<void> _openEndSheet() async {
    if (_ending) return;
    _ending = true;
    final wasRunning = _session.status == RunningStatus.running;
    _session.pause();
    final action = await showModalBottomSheet<_EndAction>(
      context: context,
      backgroundColor: Colors.transparent,
      barrierColor: AppColors.scrim,
      isScrollControlled: true,
      sheetAnimationStyle: const AnimationStyle(
        duration: AppMotion.endConfirmation,
      ),
      builder: (_) => _EndConfirmSheet(session: _session),
    );
    if (!mounted) return;

    switch (action) {
      case _EndAction.save:
        final record = _session.finish();
        // 크루로 함께 달렸으면 기록에 '○○ 크루와 함께'를 남깁니다.
        final saved = switch (widget.crewRun) {
          final crew? => recordFromSession(record).withCrew(crew.crewName),
          null => recordFromSession(record),
        };
        while (mounted) {
          try {
            await RunningRecordStore.instance.save(saved);
            unawaited(RunDraft.instance.clear());
            RecordPlaces.instance.fill(RunningRecordStore.instance, [saved]);
            // 결과 화면을 보는 동안 목록용 지도 사진을 미리 만들어, 목록에 들어가면 바로 보이게 합니다.
            RouteThumbnails.instance.get(saved);
            if (widget.togetherId case final id?) {
              unawaited(TogetherStore.instance.runFinished(id, saved));
            }
            if (widget.crewRun case final crew?) {
              unawaited(
                CrewStore.instance
                    .finishRun(
                      crew.crewId,
                      crew.runId,
                      recordId: saved.id,
                      distanceKm: saved.distanceKm,
                      movingSeconds: saved.movingSeconds,
                      kcal: saved.calories,
                    )
                    .catchError((Object _) {}),
              );
            }
            // 자동 공유를 켜 두었으면 장소 이름을 찾은 뒤 친구 피드에 올립니다.
            // 친구 기능이 꺼져 있으면(1차 출시) 올리지 않습니다.
            if (FriendsFeature.available) {
              unawaited(
                record.places.then(
                  (p) => RecordShare.instance.shareIfAuto(
                    saved.withPlaces(area: p.area, start: p.start, end: p.end),
                  ),
                ),
              );
            }
            break;
          } catch (_) {
            if (!mounted) return;
            final retry = await showDialog<bool>(
              context: context,
              barrierDismissible: false,
              builder: (context) => PopScope(
                canPop: false,
                child: AlertDialog(
                  title: const Text('기록 저장 실패'),
                  content: const Text(
                    '러닝 기록을 저장하지 못했어요. 저장 공간을 확인하고 다시 시도해주세요.',
                  ),
                  actions: [
                    TextButton(
                      onPressed: () => Navigator.pop(context, false),
                      child: const Text('저장하지 않고 종료'),
                    ),
                    TextButton(
                      onPressed: () => Navigator.pop(context, true),
                      child: const Text('다시 저장'),
                    ),
                  ],
                ),
              ),
            );
            if (retry != true) {
              if (mounted) Navigator.of(context).pop();
              return;
            }
          }
        }
        if (!mounted) return;
        Navigator.of(context).pushReplacement(
          runningPushRoute(
            RunningResultPage(record: record, crewRun: widget.crewRun),
            AppMotion.resultPush,
          ),
        );
      case _EndAction.discard:
        _session.finish();
        unawaited(RunDraft.instance.clear());
        Navigator.of(context).pop();
      case _EndAction.keepRunning || null:
        _ending = false;
        if (wasRunning) _session.resume();
    }
  }

  @override
  Widget build(BuildContext context) {
    final page = _page(context);
    // 크루로 함께 달리는 중이면 팀 끝내기가 나에게 넘어올 때 알려 줍니다.
    return switch (widget.crewRun) {
      final crew? => CrewLeadListener(link: crew, child: page),
      null => page,
    };
  }

  Widget _page(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _openEndSheet();
      },
      child: Scaffold(
        backgroundColor: AppColors.mapLand,
        body: Stack(
          children: [
            ListenableBuilder(
              listenable: Listenable.merge([_session, ?_live]),
              builder: (context, _) => _buildMap(context),
            ),
            // 넘기는 동안 매 프레임 다시 그리므로 지도와 따로 둡니다.
            ListenableBuilder(
              listenable: Listenable.merge([_session, _focus, ?_live]),
              builder: (context, _) => _buildControls(context),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildMap(BuildContext context) {
    final position = _session.lastPosition;
    final point = position == null
        ? null
        : LatLng(position.latitude, position.longitude);
    final firstPoint = _session.segments.firstOrNull?.firstOrNull;
    final pausePoint = _session.currentPausePoint;
    final shown = [
      for (final f in _live?.friends ?? const <LiveFriend>[])
        if (f.run?.position case final position?)
          if (_showFriend(f)) (f, position),
    ];
    _glide.retain({for (final (f, _) in shown) f.uid});
    final friends = [
      for (final (f, position) in shown)
        () {
          _glide.update(f.uid, position, f.run!.route);
          final (lat, lng) = _glide.at(f.uid) ?? position;
          final route = f.run!.route.take(_glide.visibleRoute(f.uid));
          return MapFriend(
            LatLng(lat, lng),
            f.name,
            route: [for (final (a, b) in route) LatLng(a, b)],
            color: switch (f.color) {
              final i? => crewRunColor(i),
              null => null,
            },
            tail: true,
          );
        }(),
    ];

    return JumpMap(
      controller: _map,
      initialCenter:
          point ?? widget.initialCenter ?? const LatLng(37.5665, 126.9780),
      initialZoom: _zoom,
      routeWidth: RouteWidth.running,
      // 집중 모드에서는 지명·도로 이름·장소(지하철역 등) 글자를 숨겨 숫자와 경로만 보이게 합니다.
      // 친구 이름표와 내 위치 표시는 그대로 둡니다. 일시정지해 원래 화면이 되면 다시 보입니다.
      showLabels: !_focused,
      // 경로가 1초마다 늘어날 때마다 다시 그리면 지명·도로명이 깜빡여 5초마다 그립니다(기록은 그대로 1초마다).
      routeUpdateInterval: const Duration(seconds: 5),
      // 친구 점은 받은 위치 사이를 천천히 따라가므로 1초마다 옮깁니다(2026-12-11).
      friendUpdateInterval: const Duration(seconds: 1),
      route: [
        for (final segment in _session.segments)
          [for (final p in segment) p.latLng],
      ],
      markers: [
        if (firstPoint != null)
          MapMarker(firstPoint.latLng, MapMarkerKind.start),
        if (pausePoint != null)
          MapMarker(pausePoint.latLng, MapMarkerKind.pause),
      ],
      // 일시정지 중에는 현재 위치 대신 일시정지 마커를 보여줍니다.
      userLocation: point == null || pausePoint != null
          ? null
          : MapUserLocation(point, position!.accuracy.clamp(5, 60)),
      friends: friends,
      onUserGesture: () {
        if (_followUser) setState(() => _followUser = false);
      },
    );
  }

  // 카드·버튼은 지도 위에 겹쳐야 그 위의 드래그가 지도를 움직이지 않습니다.
  Widget _buildControls(BuildContext context) {
    final paused = _session.status == RunningStatus.paused;
    final focus = _focus.value;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: !AppColors.isDark
          ? SystemUiOverlayStyle.dark
          : SystemUiOverlayStyle.light,
      child: Stack(
        children: [
          // 집중 화면이 되면 위 카드는 사라지고, 같은 숫자가 가운데로 크게 내려옵니다.
          // 카드는 끌어서 원하는 곳에 둘 수 있습니다.
          // 함께 달리는 사람은 카드 아래 칩 없이 지도 위 점·이름표로만 보여 줍니다(2026-12-05 사용자 결정,
          // 20명이면 칩이 19줄 쌓여 지도를 가렸음).
          _MovableCard(
            focus: focus,
            child: _RunningCard(
              session: _session,
              options: widget.options,
              questKcal: _questKcal,
              onOpenQuest: _openQuestPage,
            ),
          ),
          // 러닝 중 GPS 안내(시안 26-3, 26-4): 위 카드 아래쪽에 띄웁니다.
          if (_session.gpsNotice case final notice?)
            Positioned(
              left: 12,
              right: 12,
              top: MediaQuery.paddingOf(context).top + 163,
              child: GpsNoticeCard(
                notice: notice,
                onDismiss: _session.dismissGpsNotice,
              ),
            ),
          if (focus > 0)
            Positioned.fill(
              child: IgnorePointer(
                ignoring: focus < 1,
                child: Opacity(
                  opacity: focus,
                  child: Transform.translate(
                    // 위에서 아래로 내려오며 나타납니다.
                    offset: Offset(0, -AppSpacing.space10 * (1 - focus)),
                    child: _FocusStats(
                      session: _session,
                      options: widget.options,
                      questKcal: _questKcal,
                      onOpenQuest: _openQuestPage,
                    ),
                  ),
                ),
              ),
            ),
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.only(bottom: AppSpacing.space2),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Column(
                          children: [
                            // 집중 화면에서는 현재 위치 버튼을 숨깁니다.
                            IgnorePointer(
                              ignoring: focus > 0,
                              child: Opacity(
                                opacity: 1 - focus,
                                child: MapCircleButton(
                                  icon: _followUser
                                      ? Icons.my_location
                                      : Icons.location_searching,
                                  tooltip: '현재 위치',
                                  onPressed: _recenter,
                                ),
                              ),
                            ),
                            const SizedBox(height: AppSpacing.space4),
                            _ControlButton(
                              tooltip: '러닝 종료',
                              color: mapFloatingColor,
                              onPressed: _openEndSheet,
                              child: Container(
                                width: 16,
                                height: 16,
                                decoration: BoxDecoration(
                                  color: AppColors.textPrimary,
                                  borderRadius: BorderRadius.circular(3),
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(width: AppSpacing.space6),
                        // 자동 일시정지 중에도 재개 버튼을 보여 줍니다.
                        paused || _session.autoPaused
                            ? _ControlButton(
                                tooltip: '다시 시작',
                                color: AppColors.primary,
                                onPressed: _resume,
                                child: const Icon(
                                  Icons.play_arrow_rounded,
                                  size: 34,
                                  color: Colors.black,
                                ),
                              )
                            : _ControlButton(
                                tooltip: '일시정지',
                                color: AppColors.textPrimary,
                                onPressed: _pause,
                                child: Icon(
                                  Icons.pause,
                                  size: 30,
                                  color: AppColors.onInverse,
                                ),
                              ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
