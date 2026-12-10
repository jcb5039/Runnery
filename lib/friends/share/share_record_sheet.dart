import 'package:flutter/material.dart';

import '../../design_system/app_colors.dart';
import '../../record/models/running_record.dart';
import '../data/friend_store.dart';
import '../data/record_share.dart';
import '../feed/feed_card.dart';
import '../widgets/friend_widgets.dart';

/// 18-3 친구에게 기록 공유. 시간·페이스·칼로리·햇반과 지도까지 전부 친구 피드에 올립니다(항목 고르기 없음).
Future<void> showShareRecordSheet(
  BuildContext context,
  RunningRecord record, {
  RecordShare? share,
}) async {
  final sharer = share ?? RecordShare.instance;
  // 올리거나 취소하면 창이 닫히는 것으로 결과를 알 수 있어 따로 알리지 않습니다.
  // 실패·로그인 안내는 창 안의 공유 버튼 바로 위에 빨간 글씨로 보여 줍니다.
  await showModalBottomSheet<void>(
    context: context,
    backgroundColor: AppColors.sheet,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (_) => _ShareSheet(record: record, share: sharer),
  );
}

class _ShareSheet extends StatefulWidget {
  const _ShareSheet({required this.record, required this.share});

  final RunningRecord record;
  final RecordShare share;

  @override
  State<_ShareSheet> createState() => _ShareSheetState();
}

class _ShareSheetState extends State<_ShareSheet> {
  String? _error;
  bool _sending = false;

  @override
  void initState() {
    super.initState();
    if (widget.share.me == null) _error = '로그인이 필요해요';
  }

  Future<void> _send() async {
    if (_sending) return;
    setState(() {
      _sending = true;
      _error = null;
    });
    try {
      await widget.share.share(widget.record);
      if (mounted) Navigator.pop(context);
    } on FriendException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Future<void> _unshare() async {
    if (_sending) return;
    setState(() => _sending = true);
    try {
      await widget.share.unshare(widget.record.id);
      if (mounted) Navigator.pop(context);
    } on FriendException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final shared = widget.share.isShared(widget.record.id);
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(24, 6, 24, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
              '친구에게 기록 공유',
              style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 10),
            Text(
              shared
                  ? '이미 공유한 기록이에요. 다시 올리면 지금 내용으로 바뀌어요.'
                  : '시간·페이스·칼로리·즉석밥과 지도까지 친구 피드에 올라가요. '
                        '지도는 출발·도착 근처 200m를 빼고 보여줘요.',
              style: TextStyle(
                fontSize: 15,
                height: 1.5,
                color: AppColors.textSecondary,
              ),
            ),
            const SizedBox(height: 18),
            _preview(),
            if (_error case final error?) ...[
              const SizedBox(height: 8),
              Text(
                error,
                style: TextStyle(fontSize: 13, color: AppColors.error),
              ),
            ],
            const SizedBox(height: 16),
            FriendSheetButton(
              label: _sending
                  ? '보내는 중이에요'
                  : shared
                  ? '다시 올리기'
                  : '친구에게 공유',
              filled: true,
              onPressed: _send,
            ),
            if (shared) ...[
              const SizedBox(height: 10),
              FriendSheetButton(label: '공유 취소', onPressed: _unshare),
            ],
          ],
        ),
      ),
    );
  }

  Widget _preview() {
    final me = widget.share.me;
    final record = widget.record;
    final route = [
      if (record.startPlace != unknownPlace) record.startPlace,
      if (record.endPlace != unknownPlace) record.endPlace,
    ].join(' → ');
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.background,
        borderRadius: const BorderRadius.all(Radius.circular(20)),
        border: Border.all(color: AppColors.divider),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              FriendAvatar(
                initial: me?.initial ?? '나',
                photo: me?.photo,
                size: 32,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      me?.name ?? '',
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 5),
                    Text(
                      route.isEmpty ? '방금 전' : '방금 전 · $route',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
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
          const SizedBox(height: 12),
          PostStats(
            post: postFor(me?.uid ?? '', record, const ShareFields()),
            distanceSize: 36,
          ),
        ],
      ),
    );
  }
}
