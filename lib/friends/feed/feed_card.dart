import 'dart:io';

import 'package:flutter/material.dart';

import '../../design_system/app_colors.dart';
import '../../design_system/inline_notice.dart';
import '../../design_system/app_radius.dart';
import '../../home/running/running_start_page.dart' show runningNumberStyle;
import '../../record/data/route_thumbnails.dart';
import '../../record/list/detail/record_detail_page.dart' show RecordRouteMap;
import '../../record/models/running_record.dart' show durationWords, paceText;
import '../data/friend_models.dart';
import '../widgets/friend_widgets.dart';

/// 17 친구 피드 카드: 친구, 달린 시각·장소, 경로 모양, 거리와 고른 항목(시안대로 응원 버튼 없음).
/// 친구 기록은 이름을 누르면 친구 달력([onOpenFriend])이, '더보기'를 누르면 신고·차단([onMore])이 열립니다.
class FeedCard extends StatelessWidget {
  const FeedCard({
    super.key,
    required this.item,
    this.onOpenFriend,
    this.onMore,
    this.divider = true,
    this.now,
  });

  final FeedItem item;
  final VoidCallback? onOpenFriend, onMore;
  final bool divider;

  /// 테스트에서만 넣습니다. '오늘·어제'를 정하는 기준 시각.
  final DateTime? now;

  @override
  Widget build(BuildContext context) {
    final post = item.post;
    final meta = [
      feedTimeLabel(post.startedAt, now ?? DateTime.now()),
      ?post.placeLabel,
    ].join(' · ');
    return Semantics(
      container: true,
      label: '${item.friend.name} 님의 러닝',
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 18),
        decoration: BoxDecoration(
          border: Border(
            top: BorderSide(
              color: divider ? AppColors.divider : Colors.transparent,
            ),
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Semantics(
                    container: true,
                    button: onOpenFriend != null,
                    label: onOpenFriend == null
                        ? null
                        : '${item.friend.name} 님 러닝 달력 보기',
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: onOpenFriend,
                      child: Row(
                        children: [
                          FriendAvatar(
                            initial: item.friend.initial,
                            photo: item.friend.photo,
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  item.friend.name,
                                  style: const TextStyle(
                                    fontSize: 15,
                                    fontWeight: FontWeight.w700,
                                    letterSpacing: -0.225,
                                  ),
                                ),
                                const SizedBox(height: 6),
                                Text(
                                  meta,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w500,
                                    letterSpacing: -0.12,
                                    color: AppColors.textTertiary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                // 시안처럼 버튼이 오른쪽 끝까지 붙도록 12만큼 밀어 둡니다.
                if (onMore case final more?) ...[
                  const SizedBox(width: 4),
                  Transform.translate(
                    offset: const Offset(12, 0),
                    child: FriendIconButton(
                      tooltip: '${item.friend.name} 님 더보기 · 신고 · 차단',
                      icon: FriendIconKind.more,
                      color: AppColors.textSecondary,
                      onPressed: more,
                    ),
                  ),
                ],
              ],
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                FeedRouteThumbnail(post: post),
                const SizedBox(width: 16),
                Expanded(child: PostStats(post: post)),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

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
                    text: '햇반 약 ',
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

/// 경로 지도를 공개한 기록은 지도 사진, 아니면 경로 모양만 그린 그림.
class FeedRouteThumbnail extends StatefulWidget {
  const FeedRouteThumbnail({super.key, required this.post});

  final FeedPost post;

  @override
  State<FeedRouteThumbnail> createState() => _FeedRouteThumbnailState();
}

class _FeedRouteThumbnailState extends State<FeedRouteThumbnail> {
  Future<File?>? _photo;
  Brightness? _loadedFor;
  List<(double, double)>? _loadedRoute;

  void _load() {
    final post = widget.post;
    _loadedFor = AppColors.current.brightness;
    _loadedRoute = post.route;
    // 위젯 테스트처럼 지도 엔진이 없으면 경로 모양만 그립니다.
    _photo = RecordRouteMap.basemapEnabled && post.route.isNotEmpty
        ? RouteThumbnails.instance.forRoute(
            '${post.ownerUid}_${post.recordId}',
            post.route,
          )
        : null;
  }

  @override
  Widget build(BuildContext context) {
    // 화면 모드가 바뀌거나 다시 올린 기록이면 사진을 다시 고릅니다.
    if (_loadedFor != AppColors.current.brightness ||
        !identical(_loadedRoute, widget.post.route)) {
      _load();
    }
    return FutureBuilder<File?>(
      future: _photo,
      builder: (context, snapshot) {
        final file = snapshot.data;
        if (file == null) {
          return RouteShapeThumbnail(
            shape: widget.post.shape,
            caption: widget.post.route.isEmpty ? '경로 없음' : null,
          );
        }
        return Semantics(
          label: '경로 지도',
          // 시안처럼 지도 사진 둘레에 얇은 구분선을 겹칩니다.
          child: Container(
            foregroundDecoration: BoxDecoration(
              borderRadius: AppRadius.thumbnailBorder,
              border: Border.all(color: AppColors.divider),
            ),
            child: ClipRRect(
              borderRadius: AppRadius.thumbnailBorder,
              child: Image.file(
                file,
                width: RouteThumbnails.size,
                height: RouteThumbnails.size,
                fit: BoxFit.cover,
                gaplessPlayback: true,
              ),
            ),
          ),
        );
      },
    );
  }
}

/// 지도 없이 경로 모양만 그린 작은 그림.
class RouteShapeThumbnail extends StatelessWidget {
  const RouteShapeThumbnail({
    super.key,
    required this.shape,
    this.size = 88,
    this.caption,
  });

  final List<(double, double)> shape;
  final double size;

  /// 그림 아래쪽에 붙이는 작은 글자(지도 없이 모양만 보낸 기록이면 '경로 없음').
  final String? caption;

  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    decoration: BoxDecoration(
      color: AppColors.mapLand,
      borderRadius: AppRadius.thumbnailBorder,
      border: Border.all(color: AppColors.divider),
    ),
    child: Stack(
      fit: StackFit.expand,
      children: [
        shape.length < 2
            ? Icon(
                Icons.directions_run,
                color: AppColors.textTertiary,
                size: 28,
              )
            : CustomPaint(painter: _ShapePainter(shape)),
        if (caption case final text?)
          Positioned(
            left: 0,
            right: 0,
            bottom: 4,
            child: Text(
              text,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 10,
                fontWeight: FontWeight.w600,
                color: AppColors.textTertiary,
              ),
            ),
          ),
      ],
    ),
  );
}

class _ShapePainter extends CustomPainter {
  _ShapePainter(this.shape);

  final List<(double, double)> shape;

  @override
  void paint(Canvas canvas, Size size) {
    const inset = 14.0;
    final side = size.shortestSide - inset * 2;
    Offset at((double, double) p) =>
        Offset(inset + p.$1 * side, inset + p.$2 * side);
    final path = Path()..moveTo(at(shape.first).dx, at(shape.first).dy);
    for (final p in shape.skip(1)) {
      path.lineTo(at(p).dx, at(p).dy);
    }
    canvas.drawPath(
      path,
      Paint()
        ..color = AppColors.primary
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
  }

  @override
  bool shouldRepaint(_ShapePainter oldDelegate) => oldDelegate.shape != shape;
}

/// 친구 피드 카드 묶음(최신순). 비어 있을 때와 불러오지 못했을 때 안내를 보여 줍니다.
class FeedSection extends StatelessWidget {
  const FeedSection({
    super.key,
    required this.items,
    this.onOpenFriend,
    this.onMore,
    this.error,
    this.notices,
  });

  final List<FeedItem> items;

  /// 차단이 안 되면 그 카드 바로 아래에 빨간 글씨로 알립니다(자리 이름 'feed:카드 key').
  final Notices? notices;

  /// 친구 이름을 눌렀을 때(친구 달력)와 '더보기'를 눌렀을 때(신고·차단).
  final ValueChanged<FeedItem>? onOpenFriend, onMore;
  final String? error;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      if (items.isEmpty)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 32),
          child: Text(
            error ?? '아직 친구들이 공유한 러닝이 없어요',
            textAlign: TextAlign.center,
            style: TextStyle(color: AppColors.textSecondary),
          ),
        )
      else
        for (final (i, item) in items.indexed) ...[
          FeedCard(
            key: ValueKey(item.key),
            item: item,
            divider: i > 0,
            onOpenFriend: switch (onOpenFriend) {
              final open? => () => open(item),
              null => null,
            },
            onMore: switch (onMore) {
              final more? => () => more(item),
              null => null,
            },
          ),
          if (notices case final n?)
            NoticeSlot(
              notices: n,
              id: 'feed:${item.key}',
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 10),
            ),
        ],
    ],
  );
}
