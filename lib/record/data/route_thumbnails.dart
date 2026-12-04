import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

import '../../design_system/app_colors.dart';
import '../../home/running/running_home_page.dart' show runneryThumbnailStyle;
import '../models/running_record.dart';
import 'route_smoothing.dart';
import 'running_record_store.dart';

/// 기록 목록 썸네일 지도 사진. 기록마다 한 번 iOS 지도 엔진으로 사진을 만들어 저장하고 다시 씁니다.
/// 실제 지도를 화면에 띄우지 않으므로 기록이 많아도 지도 잔상이 생기지 않습니다.
class RouteThumbnails {
  RouteThumbnails({RunningRecordStore? store})
    : _store = store ?? RunningRecordStore.instance;

  static final instance = RouteThumbnails();
  static const _channel = MethodChannel('runnery/route_snapshot');

  /// 썸네일 칸 크기(pt). 화면 배율은 iOS가 맞춥니다.
  static const size = 88.0;

  final RunningRecordStore _store;

  /// 지도 사진은 한 장씩 만듭니다. 여러 장을 한꺼번에 만들면 지도 엔진이 무거워집니다.
  Future<void> _queue = Future.value();

  /// 지도 사진을 만들지 못한 기록과 그 시각(인터넷 없음 등). 잠시 뒤 목록을 다시 열면 다시 시도합니다.
  final _failedAt = <String, DateTime>{};
  static const _retryAfter = Duration(seconds: 30);
  final _making = <String, Future<File?>>{};

  static bool get _supported =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.iOS;

  /// 저장된 사진이 있으면 바로, 없으면 만들어서 돌려줍니다. 만들 수 없으면 null.
  Future<File?> get(RunningRecord record) async {
    // 위치가 하나라도 있으면 그 주변 지도를 보여 줍니다(위치가 없는 기록은 경로 그림 칸).
    if (!_supported || record.route.isEmpty) return null;
    final file = await _store.thumbnailFile(
      record.id,
      light: !AppColors.isDark,
    );
    if (await file.exists()) return file;
    final failedAt = _failedAt[record.id];
    if (failedAt != null && DateTime.now().difference(failedAt) < _retryAfter) {
      return null;
    }
    // 다크·라이트 사진은 따로 만듭니다.
    final key = '${record.id}:${file.path}';
    // 일시정지로 끊긴 구간마다 따로 다듬습니다.
    final segments = <List<(double, double)>>[];
    for (final (i, p) in record.route.indexed) {
      if (i == 0 || p.startsSegment) segments.add([]);
      segments.last.add((p.latitude, p.longitude));
    }
    return _making[key] ??=
        _make(record.id, file, [
          for (final segment in segments)
            for (final (i, (lat, lng)) in smoothRoute(segment).indexed)
              (lat, lng, i == 0),
        ]).whenComplete(() {
          // 중괄호로 감싸 지운 값(이 Future 자신)을 돌려주지 않습니다. 돌려주면 자기 자신을 기다려 끝나지 않습니다.
          _making.remove(key);
        });
  }

  /// 친구 피드 카드의 지도 사진. 폰의 임시 폴더에 두므로 저장 공간이 부족하면 iOS가 지울 수 있고,
  /// 그때는 다시 만듭니다. [key]는 기록마다 다른 이름(친구 uid와 기록 번호)입니다.
  Future<File?> forRoute(String key, List<(double, double)> route) =>
      _temporary('friend_maps', key, [route]);

  /// 아직 저장하지 않은 러닝(종료 확인 창)의 지도 사진. 일시정지로 끊긴 구간마다 따로 그립니다.
  /// [key]는 러닝과 그때까지의 점 개수로, 계속 달리면 새로 만듭니다.
  Future<File?> forSession(String key, List<List<(double, double)>> segments) =>
      _temporary('running_maps', key, segments);

  /// 크루 채팅방의 끝난 모집 카드 지도 사진(2026-12-05). 사람마다 고른 색으로 경로를 겹쳐 그립니다.
  /// [lines]는 (색, 경로) 목록이고, 앞사람이 아래에 그려집니다. 폰의 임시 폴더에 둡니다.
  Future<File?> forCrewRun(
    String key,
    List<(Color, List<(double, double)>)> lines, {
    double size = 84,
  }) => _temporary(
    'crew_maps',
    key,
    [for (final (_, route) in lines) route],
    colors: [for (final (color, _) in lines) color],
    side: size,
  );

  Future<File?> _temporary(
    String folderName,
    String key,
    List<List<(double, double)>> segments, {
    List<Color>? colors,
    double side = size,
  }) async {
    // 점이 둘 이상인 구간만 그립니다. 색이 있으면 남은 구간의 색만 함께 남깁니다.
    final drawn = <List<(double, double)>>[];
    final drawnColors = <Color>[];
    for (final (i, s) in segments.indexed) {
      if (s.length < 2) continue;
      drawn.add(s);
      if (colors != null) drawnColors.add(colors[i]);
    }
    if (!_supported || drawn.isEmpty) return null;
    final folder = await Directory(
      '${(await getTemporaryDirectory()).path}/$folderName',
    ).create(recursive: true);
    final file = File(
      '${folder.path}/$key.map${AppColors.isDark ? '' : '.light'}.png',
    );
    if (await file.exists()) return file;
    final failedAt = _failedAt[key];
    if (failedAt != null && DateTime.now().difference(failedAt) < _retryAfter) {
      return null;
    }
    return _making[file.path] ??=
        _make(
          key,
          file,
          [
            for (final segment in drawn)
              for (final (i, (lat, lng)) in smoothRoute(segment).indexed)
                (lat, lng, i == 0),
          ],
          colors: colors == null ? null : drawnColors,
          side: side,
        ).whenComplete(() {
          _making.remove(file.path);
        });
  }

  /// [points]는 (위도, 경도, 새 구간 시작 여부)입니다.
  Future<File?> _make(
    String id,
    File file,
    List<(double, double, bool)> points, {
    List<Color>? colors,
    double side = size,
  }) {
    final made = _queue.then((_) async {
      try {
        final ok = await _channel.invokeMethod<bool>('snapshot', {
          'style': runneryThumbnailStyle(),
          'light': !AppColors.isDark,
          'lat': [for (final p in points) p.$1],
          'lng': [for (final p in points) p.$2],
          'starts': [for (final p in points) p.$3],
          // 구간마다의 색(ARGB 정수). 없으면 주황 경로 하나로 그립니다.
          'colors': ?colors?.map((c) => c.toARGB32()).toList(),
          'size': side,
          'output': file.path,
        });
        if (ok == true && await file.exists()) return file;
      } catch (_) {
        // 지도 엔진 오류는 경로 그림으로 대신 보여 줍니다.
      }
      _failedAt[id] = DateTime.now();
      return null;
    });
    _queue = made.then<void>((_) {});
    return made;
  }
}
