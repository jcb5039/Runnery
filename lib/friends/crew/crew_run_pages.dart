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
import 'crew_lead_notice.dart';
import 'crew_team_result_page.dart' show teamClock;

part 'crew_run_cards.dart';
part 'crew_team_banner.dart';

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

  /// 팀장 필독 안내를 이번에 이미 띄웠는지(대기실을 열 때 한 번).
  bool _leadNoticeAsked = false;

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
    // 팀장에게 '러닝이 끝나면 팀 끝내기를 눌러야 크루 기록이 저장돼요' 필독 안내를 한 번 띄웁니다(2026-12-08).
    if (run != null && run.isOpen && run.host == _me && !_leadNoticeAsked) {
      _leadNoticeAsked = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && !_counting) {
          unawaited(CrewLeadNotice.show(context, CrewLeadNoticeKind.lobby));
        }
      });
    }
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
