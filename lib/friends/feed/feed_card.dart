import 'package:flutter/material.dart';

import '../../design_system/app_colors.dart';
import '../../home/running/running_start_page.dart' show runningNumberStyle;
import '../../record/models/running_record.dart' show durationWords, paceText;
import '../data/friend_models.dart';
import '../widgets/friend_widgets.dart';

/// 거리(항상), 고른 항목(시간·페이스·칼로리), 햇반 환산. 공유 미리 보기도 씁니다.
class PostStats extends StatelessWidget {
  const PostStats({super.key, required this.post, this.distanceSize = 30});

  final FeedPost post;
  final double distanceSize;

  @override
  Widget build(BuildContext context) {
    final details = [
      if (post.movingSeconds case final s?) durationWords(s),
      if (post.paceSeconds case final p?) '${paceText(p)}/km',
      if (post.kcal case final k?) '$k kcal',
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.baseline,
          textBaseline: TextBaseline.alphabetic,
          children: [
            Text(
              post.distanceKm.toStringAsFixed(2),
              style: runningNumberStyle(distanceSize, weight: FontWeight.w600),
            ),
            const SizedBox(width: 4),
            Text(
              'km',
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: AppColors.textSecondary,
              ),
            ),
          ],
        ),
        if (details.isNotEmpty) ...[
          const SizedBox(height: 10),
          Text(
            details.join(' · '),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w500,
              color: AppColors.textSecondary,
            ),
          ),
        ],
        if (post.hetbahn case final count?) ...[
          const SizedBox(height: 10),
          Row(
            children: [
              FriendIcon(
                FriendIconKind.rice,
                size: 16,
                color: AppColors.textSecondary,
              ),
              const SizedBox(width: 6),
              Flexible(
                child: Text.rich(
                  TextSpan(
                    text: '즉석밥 약 ',
                    children: [
                      TextSpan(
                        text: '${count.toStringAsFixed(1)}개',
                        style: TextStyle(color: AppColors.primaryText),
                      ),
                    ],
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
        ],
      ],
    );
  }
}
