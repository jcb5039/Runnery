import 'dart:async';

import 'package:flutter/material.dart';

import '../../design_system/app_colors.dart';
import '../../design_system/app_motion.dart';
import '../../friends/feed/feed_menu.dart'
    show FriendSheetFrame, showFriendSheet;
import '../../friends/widgets/friend_widgets.dart' show FriendSheetButton;
import '../../record/data/record_from_session.dart';
import '../../record/data/record_places.dart';
import '../../record/data/route_thumbnails.dart';
import '../../record/data/running_record_store.dart';
import '../../record/models/running_record.dart' as saved;
import 'run_draft.dart';
import 'running_live_activity.dart';
import 'running_result_page.dart';
import 'running_start_page.dart';

enum RunRecoveryChoice { view, delete, later }

/// 앱이 켜질 때(앱 첫 화면) 끝나지 않은 러닝이 남아 있으면 물어봅니다.
/// - 기록 보기: 기록으로 저장하고 평소 러닝을 끝냈을 때와 같은 결과 화면을 엽니다.
/// - 삭제: 한 번 더 묻고 지웁니다.
/// - 나중에: 그대로 두고 다음에 앱을 켤 때 다시 묻습니다.
/// 짧은 기록도 묻지 않고 지우지 않습니다(사용자 결정 2026-12-11).
/// 크루·함께 달리기 결과로는 보내지 않고 내 기록에만 저장합니다(그 러닝은 이미 끝났을 수 있음).
Future<void> maybeRecoverRun(
  BuildContext context, {
  @visibleForTesting RunDraft? draft,
  @visibleForTesting RunningRecordStore? store,
}) async {
  final drafts = draft ?? RunDraft.instance;
  final found = await drafts.load();
  if (found == null || !context.mounted) return;
  // 앱이 갑자기 꺼지면 잠금 화면·다이내믹 아일랜드에 '달리는 중'이 남을 수 있어 닫습니다.
  unawaited(RunningLiveActivity().end());

  var record = recordFromSession(found.record);
  if (found.crewName case final crew?) record = record.withCrew(crew);

  while (true) {
    if (!context.mounted) return;
    final choice = await showFriendSheet<RunRecoveryChoice>(
      context,
      (_) => RunRecoverySheet(record: record),
    );
    if (!context.mounted) return;
    switch (choice) {
      case RunRecoveryChoice.view:
        final records = store ?? RunningRecordStore.instance;
        try {
          await records.save(record);
        } catch (_) {
          if (!context.mounted) return;
          await showDialog<void>(
            context: context,
            builder: (context) => AlertDialog(
              title: const Text('기록을 저장하지 못했어요'),
              content: const Text('다음에 앱을 켤 때 다시 물어볼게요.'),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(context),
                  child: const Text('확인'),
                ),
              ],
            ),
          );
          return;
        }
        await drafts.clear();
        RecordPlaces.instance.fill(records, [record]);
        RouteThumbnails.instance.get(record);
        if (!context.mounted) return;
        await Navigator.of(context).push(
          runningPushRoute(
            RunningResultPage(record: found.record),
            AppMotion.resultPush,
          ),
        );
        return;
      case RunRecoveryChoice.delete:
        final sure = await showFriendSheet<bool>(
          context,
          (_) => const RunRecoveryDeleteSheet(),
        );
        if (sure == true) {
          await drafts.clear();
          return;
        }
        // 취소하면 처음 창으로 돌아갑니다.
        continue;
      case RunRecoveryChoice.later || null:
        return;
    }
  }
}

/// '끝나지 않은 러닝이 있어요' 창. 고른 것을 돌려줍니다(밖을 눌러 닫으면 null = 나중에).
class RunRecoverySheet extends StatelessWidget {
  const RunRecoverySheet({super.key, required this.record});

  final saved.RunningRecord record;

  @override
  Widget build(BuildContext context) => FriendSheetFrame(
    children: [
      const SizedBox(height: 26),
      const Text(
        '끝나지 않은 러닝이 있어요',
        style: TextStyle(
          fontSize: 22,
          fontWeight: FontWeight.w700,
          height: 1.3,
          letterSpacing: -0.44,
        ),
      ),
      const SizedBox(height: 10),
      Text(
        '앱이 꺼지기 전까지 기록된 러닝이에요.',
        style: TextStyle(
          fontSize: 15,
          height: 1.5,
          letterSpacing: -0.15,
          color: AppColors.textSecondary,
        ),
      ),
      const SizedBox(height: 16),
      Text(
        '${record.dateLabel} ${saved.clockText(record.startedAt)}\n'
        '${record.distanceKm.toStringAsFixed(2)}km · ${record.durationLabel}',
        style: const TextStyle(
          fontSize: 17,
          fontWeight: FontWeight.w600,
          height: 1.5,
        ),
      ),
      const SizedBox(height: 22),
      FriendSheetButton(
        label: '기록 보기',
        filled: true,
        height: 56,
        onPressed: () => Navigator.pop(context, RunRecoveryChoice.view),
      ),
      const SizedBox(height: 10),
      FriendSheetButton(
        label: '삭제',
        height: 56,
        onPressed: () => Navigator.pop(context, RunRecoveryChoice.delete),
      ),
      const SizedBox(height: 4),
      TextButton(
        onPressed: () => Navigator.pop(context, RunRecoveryChoice.later),
        child: Text(
          '나중에',
          style: TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w600,
            color: AppColors.textSecondary,
          ),
        ),
      ),
    ],
  );
}

/// 삭제 확인. 삭제를 누르면 true.
class RunRecoveryDeleteSheet extends StatelessWidget {
  const RunRecoveryDeleteSheet({super.key});

  @override
  Widget build(BuildContext context) => FriendSheetFrame(
    children: [
      const SizedBox(height: 26),
      const Text(
        '이 러닝을 삭제할까요?',
        style: TextStyle(
          fontSize: 22,
          fontWeight: FontWeight.w700,
          height: 1.3,
          letterSpacing: -0.44,
        ),
      ),
      const SizedBox(height: 10),
      Text(
        '삭제하면 되돌릴 수 없어요.',
        style: TextStyle(
          fontSize: 15,
          height: 1.5,
          color: AppColors.textSecondary,
        ),
      ),
      const SizedBox(height: 22),
      FriendSheetButton(
        label: '삭제',
        filled: true,
        height: 56,
        onPressed: () => Navigator.pop(context, true),
      ),
      const SizedBox(height: 10),
      FriendSheetButton(
        label: '취소',
        height: 56,
        onPressed: () => Navigator.pop(context, false),
      ),
    ],
  );
}
