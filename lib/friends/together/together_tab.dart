import 'dart:async';

import 'package:flutter/material.dart';

import '../../design_system/app_colors.dart';
import '../../design_system/app_radius.dart';
import '../../design_system/inline_notice.dart';
import '../../home/running/running_start_page.dart' show runningNumberStyle;
import '../../record/models/running_record.dart' show clockText;
import '../data/friend_store.dart';
import '../data/together_store.dart';
import '../widgets/friend_widgets.dart';
import 'together_done_page.dart';
import 'together_lobby_page.dart';
import 'together_new_page.dart';

/// 17-4 함께 달리기(시안): 친구와 함께 달리기, 받은 요청(받은 요청 카드와 보낸·수락한 약속, 누르면 대기실), 지난 약속.
class TogetherTab extends StatefulWidget {
  const TogetherTab({super.key, required this.friends, this.store});

  final FriendStore friends;

  /// 테스트에서만 넣습니다. 없으면 앱 전체 저장소를 씁니다.
  final TogetherStore? store;

  @override
  State<TogetherTab> createState() => _TogetherTabState();
}

class _TogetherTabState extends State<TogetherTab> {
  TogetherStore get _store => widget.store ?? TogetherStore.instance;

  /// 이 화면에서 답한 요청. 답한 뒤에도 결과 카드를 잠시 보여 줍니다.
  final Map<String, (Together, TogetherStatus)> _answered = {};
  final Set<String> _busy = {};

  /// 답하지 못하면 그 약속 카드 바로 아래에 빨간 글씨로 알립니다(약속 번호).
  final _notices = Notices();

  @override
  void initState() {
    super.initState();
    unawaited(_store.refresh());
  }

  @override
  void dispose() {
    _notices.dispose();
    super.dispose();
  }

  Future<void> _open(Widget page) async {
    await Navigator.of(context)
        .push(MaterialPageRoute<void>(builder: (_) => page));
    unawaited(_store.refresh());
  }

  // 2026-12-11: 날짜·시간·목표 거리 없이 친구만 고르면 바로 대기실로 가는 방식([TogetherNewPage.quick])으로 엽니다.
  void _openNew() => _open(
    TogetherNewPage(friends: widget.friends, store: widget.store, quick: true),
  );

  Future<void> _answer(Together t, TogetherStatus status) async {
    if (_busy.contains(t.id)) return;
    setState(() => _busy.add(t.id));
    try {
      await _store.answer(t, status);
      setState(() {
        status == TogetherStatus.pending
            ? _answered.remove(t.id)
            : _answered[t.id] = (t, status);
      });
    } on FriendException catch (e) {
      if (mounted) _notices.show(t.id, e.message);
    } finally {
      if (mounted) setState(() => _busy.remove(t.id));
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([_store, widget.friends]),
    builder: (context, _) {
      final me = _store.me;
      if (me == null) return const SizedBox.shrink();
      // 친구가 없으면 약속을 잡을 수 없으니 먼저 친구를 추가하라고 알려 줍니다(2026-12-11).
      final noFriends =
          widget.friends.friends.isEmpty && !widget.friends.loading;
      final requests = _store.requests;
      final active = _store.active;
      final past = _store.past;
      final answered = _answered.values.toList();
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _newButton(),
          if (noFriends)
            Padding(
              padding: const EdgeInsets.only(top: 14),
              child: Text(
                '친구를 추가해야 함께 달리기를 이용할 수 있어요',
                key: const ValueKey('together-no-friends'),
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  color: AppColors.textSecondary,
                ),
              ),
            ),
          // 2026-12-11: '받은 요청' 한 칸에 받은 요청 카드(거절·수락)와, 내가 보냈거나 수락한 약속을 함께 보여 줍니다
          // (예전 '진행 중인 약속' 칸을 합침).
          const SizedBox(height: 30),
          FriendSectionHeader(
            title: '받은 요청',
            meta: requests.isEmpty && active.isEmpty
                ? null
                : '${requests.length + active.length}개',
          ),
          for (final t in requests) ...[
            TogetherRequestCard(
              together: t,
              store: _store,
              busy: _busy.contains(t.id),
              onAnswer: (status) => _answer(t, status),
            ),
            NoticeSlot(notices: _notices, id: t.id),
          ],
          for (final (t, status) in answered) ...[
            TogetherAnsweredCard(
              together: t,
              store: _store,
              status: status,
              onUndo: () => _answer(t, TogetherStatus.pending),
            ),
            NoticeSlot(notices: _notices, id: t.id),
          ],
          const SizedBox(height: 4),
          if (_store.error case final error?
              when active.isEmpty && requests.isEmpty)
            _note(error)
          else if (active.isEmpty && requests.isEmpty && answered.isEmpty)
            _note(_store.loading ? '불러오는 중이에요' : '받은 요청이 없어요')
          else
            for (final (i, t) in active.indexed)
              _TogetherRow(
                together: t,
                store: _store,
                divider: i > 0,
                chip: _activeChip(t, me.uid),
                detail: t.goalLabel,
                onTap: () =>
                    _open(TogetherLobbyPage(id: t.id, store: widget.store)),
              ),
          if (past.isNotEmpty) ...[
            const SizedBox(height: 30),
            FriendSectionHeader(title: '지난 약속', meta: '${past.length}개'),
            const SizedBox(height: 4),
            for (final (i, t) in past.indexed)
              _TogetherRow(
                together: t,
                store: _store,
                divider: i > 0,
                past: true,
                chip: _pastChip(t),
                detail: t.results.isEmpty
                    ? t.goalLabel
                    : '${t.goalLabel} · 함께 ${t.totalKm.toStringAsFixed(2)} km',
                onTap: () => _open(
                  TogetherDonePage(
                    id: t.id,
                    friends: widget.friends,
                    store: widget.store,
                  ),
                ),
              ),
          ],
        ],
      );
    },
  );

  FriendChip _activeChip(Together t, String me) {
    if (t.startedAt != null) return const FriendChip(label: '시작했어요');
    final others = t.others(me);
    if (others.every((m) => t.statusOf(m) == TogetherStatus.declined)) {
      return const FriendChip(label: '모두 거절했어요', muted: true);
    }
    return t.allAccepted(me)
        ? const FriendChip(label: '모두 수락', filled: true, icon: Icons.check)
        : const FriendChip(label: '수락 기다리는 중', muted: true);
  }

  FriendChip _pastChip(Together t) {
    // 목표가 없으면 끝까지 달린 사람을 모두 셉니다.
    final finished = t.results.values
        .where((r) => !t.hasGoal || t.reachedGoal(r))
        .length;
    final accepted = t.members
        .where((m) => t.statusOf(m) == TogetherStatus.accepted)
        .length;
    // 목표가 없으면 끝까지 달린 사람을 '달렸어요'로 셉니다.
    final done = t.hasGoal ? '완주' : '달렸어요';
    if (t.results.isEmpty) return const FriendChip(label: '기록 없음', muted: true);
    if (finished == accepted && accepted > 0) {
      return FriendChip(
        label: accepted == 2 ? '둘 다 $done' : '모두 $done',
        icon: Icons.check,
      );
    }
    return FriendChip(label: '$finished명 $done', icon: Icons.check);
  }

  Widget _newButton() => Material(
    color: AppColors.primary,
    borderRadius: AppRadius.sheetBorder,
    clipBehavior: Clip.antiAlias,
    child: InkWell(
      onTap: _openNew,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 88),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 16, 16, 16),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '친구와 함께 달리기',
                      style: TextStyle(
                        fontSize: 22,
                        fontWeight: FontWeight.w800,
                        height: 1,
                        letterSpacing: -0.66,
                        color: const Color(0xFF0B0B0B),
                      ),
                    ),
                  ],
                ),
              ),
              Container(
                width: 56,
                height: 56,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: const Color(0xFF0B0B0B),
                ),
                alignment: Alignment.center,
                child: FriendIcon(
                  FriendIconKind.plus,
                  size: 24,
                  color: AppColors.primary,
                  strokeWidth: 2,
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );

  Widget _note(String text) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 20),
    child: Text(
      text,
      textAlign: TextAlign.center,
      style: TextStyle(fontSize: 13, color: AppColors.textTertiary),
    ),
  );
}

/// 약속 한 줄: 날짜 상자, 시각, 상태 표시, 목표, 함께하는 친구.
class _TogetherRow extends StatelessWidget {
  const _TogetherRow({
    required this.together,
    required this.store,
    required this.chip,
    required this.detail,
    required this.onTap,
    this.divider = true,
    this.past = false,
  });

  final Together together;
  final TogetherStore store;
  final Widget chip;
  final String detail;
  final VoidCallback onTap;
  final bool divider, past;

  @override
  Widget build(BuildContext context) {
    final t = together;
    final others = t.others(store.me?.uid ?? '');
    final shown = others.take(3).toList();
    return InkWell(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 16),
        decoration: BoxDecoration(
          border: Border(
            top: BorderSide(
              color: divider ? AppColors.divider : Colors.transparent,
            ),
          ),
        ),
        child: Row(
          children: [
            Container(
              width: 52,
              height: 64,
              decoration: BoxDecoration(
                borderRadius: AppRadius.thumbnailBorder,
                border: Border.all(
                  color: past ? AppColors.divider : AppColors.borderDefault,
                ),
              ),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text('${t.startsAt.month}월', style: _small),
                  const SizedBox(height: 6),
                  Text(
                    '${t.startsAt.day}',
                    // 시안처럼 줄 높이를 좁혀 64 상자 안에 맞춥니다.
                    style: runningNumberStyle(
                      24,
                      weight: FontWeight.w600,
                      color: past
                          ? AppColors.textTertiary
                          : AppColors.textPrimary,
                    ).copyWith(height: 0.8),
                  ),
                  const SizedBox(height: 6),
                  Text(weekdayLetter(t.startsAt), style: _small),
                ],
              ),
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          togetherTimeLabel(t.startsAt, store.now),
                          style: const TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      chip,
                    ],
                  ),
                  const SizedBox(height: 9),
                  Text(
                    detail,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w500,
                      color: AppColors.textSecondary,
                    ),
                  ),
                  const SizedBox(height: 9),
                  Row(
                    children: [
                      // 얼굴은 6씩 겹치고, 이름과는 8 띄웁니다(시안).
                      for (final (i, m) in shown.indexed)
                        Align(
                          widthFactor: i == shown.length - 1 ? 1 : 18 / 24,
                          alignment: Alignment.centerLeft,
                          child: FriendAvatar(
                            initial: store.person(m)?.initial ?? '친',
                            photo: store.person(m)?.photo,
                            size: 24,
                          ),
                        ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          store.names(t),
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
                ],
              ),
            ),
            // 지난 약속은 누르면 기록 화면이 열린다는 '>'를 붙입니다(시안).
            if (past) ...[
              const SizedBox(width: 8),
              FriendIcon(
                FriendIconKind.chevronRight,
                size: 18,
                color: AppColors.textTertiary,
              ),
            ],
          ],
        ),
      ),
    );
  }

  static TextStyle get _small => TextStyle(
    fontSize: 11,
    fontWeight: FontWeight.w600,
    height: 1,
    color: AppColors.textSecondary,
  );
}

/// 받은 함께 달리기 요청 카드: 보낸 사람, 날짜·시간, 목표, 함께하는 친구, 거절·수락.
/// 함께 달리기 탭과 알림 화면이 같이 씁니다.
class TogetherRequestCard extends StatelessWidget {
  const TogetherRequestCard({
    super.key,
    required this.together,
    required this.store,
    required this.onAnswer,
    this.busy = false,
  });

  final Together together;
  final TogetherStore store;
  final ValueChanged<TogetherStatus> onAnswer;

  /// 답을 보내는 중이면 버튼을 막습니다.
  final bool busy;

  @override
  Widget build(BuildContext context) {
    final t = together, now = store.now;
    final host = store.person(t.host);
    final others = [
      for (final m in t.members)
        if (m != t.host && m != store.me?.uid) store.person(m)?.name ?? '친구',
    ];
    return Container(
      margin: const EdgeInsets.only(top: 14),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: const BorderRadius.all(Radius.circular(20)),
        border: Border.all(color: AppColors.divider),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              FriendAvatar(initial: host?.initial ?? '친', photo: host?.photo),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${host?.name ?? '친구'} 님이 함께 달리자고 해요',
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      agoLabel(t.createdAt ?? now, now),
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w500,
                        color: AppColors.textTertiary,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          TogetherRequestCard._infoLine(
            FriendIconKind.calendar,
            '${t.startsAt.month}월 ${t.startsAt.day}일 (${weekdayLetter(t.startsAt)}) '
            '${clockText(t.startsAt)}',
          ),
          const SizedBox(height: 10),
          TogetherRequestCard._infoLine(FriendIconKind.flag, t.goalLabel),
          if (others.isNotEmpty) ...[
            const SizedBox(height: 10),
            TogetherRequestCard._infoLine(
              FriendIconKind.people,
              '함께: ${others.join(', ')}',
            ),
          ],
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: FriendSheetButton(
                  label: '거절',
                  height: 44,
                  fontSize: 15,
                  onPressed: busy
                      ? null
                      : () => onAnswer(TogetherStatus.declined),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: FriendSheetButton(
                  label: '수락',
                  filled: true,
                  height: 44,
                  fontSize: 15,
                  onPressed: busy
                      ? null
                      : () => onAnswer(TogetherStatus.accepted),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  static Widget _infoLine(FriendIconKind icon, String text) => Row(
    children: [
      FriendIcon(icon, size: 16, color: AppColors.textSecondary),
      const SizedBox(width: 8),
      Expanded(
        child: Text(
          text,
          style: const TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w500,
            letterSpacing: -0.14,
          ),
        ),
      ),
    ],
  );
}

/// 답한 요청: 수락했으면 '아래 약속을 누르면 대기실로 가요', 거절했으면 '되돌리기'.
class TogetherAnsweredCard extends StatelessWidget {
  const TogetherAnsweredCard({
    super.key,
    required this.together,
    required this.store,
    required this.status,
    required this.onUndo,
  });

  final Together together;
  final TogetherStore store;
  final TogetherStatus status;
  final VoidCallback onUndo;

  @override
  Widget build(BuildContext context) {
    final host = store.person(together.host)?.name ?? '친구';
    final accepted = status == TogetherStatus.accepted;
    return Container(
      margin: const EdgeInsets.only(top: 14),
      constraints: const BoxConstraints(minHeight: 64),
      padding: EdgeInsets.fromLTRB(16, 12, accepted ? 16 : 4, 12),
      decoration: BoxDecoration(
        borderRadius: const BorderRadius.all(Radius.circular(20)),
        border: Border.all(color: AppColors.divider),
      ),
      child: Row(
        children: [
          if (accepted) ...[
            Container(
              width: 28,
              height: 28,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: AppColors.textPrimary,
              ),
              alignment: Alignment.center,
              child: FriendIcon(
                FriendIconKind.check,
                size: 16,
                color: AppColors.background,
              ),
            ),
            const SizedBox(width: 12),
          ],
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  accepted ? '$host 님과의 약속을 수락했어요' : '$host 님의 요청을 거절했어요',
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: accepted ? FontWeight.w700 : FontWeight.w500,
                    color: accepted
                        ? AppColors.textPrimary
                        : AppColors.textSecondary,
                  ),
                ),
                if (accepted) ...[
                  const SizedBox(height: 6),
                  Text(
                    '아래 약속을 누르면 대기실로 가요',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w500,
                      color: AppColors.textTertiary,
                    ),
                  ),
                ],
              ],
            ),
          ),
          if (!accepted)
            TextButton(
              onPressed: onUndo,
              style: TextButton.styleFrom(
                foregroundColor: AppColors.textPrimary,
              ),
              child: const Text(
                '되돌리기',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  decoration: TextDecoration.underline,
                ),
              ),
            ),
        ],
      ),
    );
  }
}
