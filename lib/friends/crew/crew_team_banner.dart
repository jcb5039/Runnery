part of 'crew_run_pages.dart';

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

  /// 팀장 필독 안내를 이번에 이미 띄웠는지('팀 끝내기' 버튼이 처음 보일 때 한 번).
  bool _leadNoticeAsked = false;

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
          // 결과 화면의 팀 끝내기는 빨간 바탕에 검정 글씨(2026-12-08 사용자 결정).
          action = FriendPillButton(
            label: '팀 끝내기',
            fillColor: AppColors.teamEnd,
            textColor: const Color(0xFF0B0B0B),
            onPressed: () => _end(context, run, running.length),
          );
          // 버튼이 처음 보일 때 '크루원이 모두 끝내면 팀 끝내기를 눌러 주세요' 필독 안내를 한 번 띄웁니다.
          if (!_leadNoticeAsked) {
            _leadNoticeAsked = true;
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (mounted) {
                unawaited(
                  CrewLeadNotice.show(context, CrewLeadNoticeKind.result),
                );
              }
            });
          }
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

/// 크루로 함께 달리는 동안, 팀장이 나가서 팀 끝내기가 나에게 넘어오면 '팀 끝내기를 맡았어요'를 한 번 알려 줍니다.
/// (예전에는 2시간 뒤 종료 투표도 물었지만 2026-12-08에 없앴습니다, 사용자 결정.)
class CrewLeadListener extends StatefulWidget {
  const CrewLeadListener({
    super.key,
    required this.link,
    required this.child,
    this.store,
  });

  final CrewRunLink link;
  final Widget child;
  final CrewStore? store;

  @override
  State<CrewLeadListener> createState() => _CrewLeadListenerState();
}

class _CrewLeadListenerState extends State<CrewLeadListener> {
  CrewStore get _store => widget.store ?? CrewStore.instance;

  StreamSubscription<CrewRun?>? _sub;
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
    }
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

  @override
  Widget build(BuildContext context) => widget.child;
}
