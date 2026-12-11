import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:maplibre_gl/maplibre_gl.dart' show LatLng;

import '../../account/account_store.dart';
import '../../record/data/record_from_session.dart';
import '../../record/data/record_places.dart';
import '../../record/data/running_record_store.dart';
import '../../record/models/running_record.dart' as saved;
import 'running_start_page.dart';

/// 애플워치에서 시작해 워치 GPS로 기록한 러닝을 폰 기록으로 저장합니다.
/// 워치는 끝난 러닝을 맡겨 보내고(폰이 멀리 있거나 꺼져 있어도 연결되면 전달), iOS 쪽이 파일로 둔 것을
/// 여기서 가져가 폰에서 끝낸 러닝과 같은 방법([recordFromSession])으로 저장합니다.
/// 칼로리·구간·속도 그래프는 폰 공식으로 계산하고, 체중은 지금 계정 체중을 씁니다.
/// 같은 러닝은 시작·끝 시각으로 만든 같은 id라 두 번 받아도 하나만 남습니다.
class WatchRunImport {
  WatchRunImport({
    @visibleForTesting MethodChannel? channel,
    @visibleForTesting RunningRecordStore? store,
    @visibleForTesting bool? supported,
  }) : _channel = channel ?? const MethodChannel('jump/watch_runs'),
       _records = store ?? RunningRecordStore.instance,
       _supported =
           supported ??
           (!kIsWeb && defaultTargetPlatform == TargetPlatform.iOS);

  static final instance = WatchRunImport();

  final MethodChannel _channel;
  final RunningRecordStore _records;
  final bool _supported;
  Future<void> _running = Future.value();

  /// 앱 화면이 열리면 부릅니다. 쌓여 있던 기록을 저장하고, 이후 도착하는 기록도 받습니다.
  void start() {
    if (!_supported) return;
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'arrived') unawaited(importPending());
    });
    unawaited(importPending());
  }

  /// 쌓인 기록을 차례로 저장합니다. 동시에 불려도 한 번에 하나씩 합니다.
  Future<void> importPending() =>
      _running = _running.then((_) => _import()).catchError((_) {});

  Future<void> _import() async {
    final pending =
        await _channel.invokeListMethod<Map<Object?, Object?>>('pending') ??
        const [];
    for (final item in pending) {
      final key = item['key'];
      final run = item['run'];
      if (key is! String || run is! Map) continue;
      final saved.RunningRecord record;
      try {
        record = recordFromSession(
          recordFromWatch(
            run,
            weightKg:
                AccountStore.instance.current?.weightKg ??
                RunningConfig.defaultWeightKg,
          ),
        );
      } catch (_) {
        // 읽을 수 없는 기록은 다시 시도해도 같으니 지웁니다.
        await _channel.invokeMethod<void>('done', key);
        continue;
      }
      // 저장에 실패하면 파일을 남겨 다음에 다시 시도합니다.
      await _records.save(record);
      RecordPlaces.instance.fill(_records, [record]);
      await _channel.invokeMethod<void>('done', key);
    }
  }

  /// 워치가 보낸 기록을 폰의 끝난 러닝 모양으로 바꿉니다.
  /// 좌표 하나는 [위도, 경도, 시각(초), 운동 시간(초), 누적 거리(m), 오차(m)] 6개 숫자입니다.
  /// 앱이 꺼졌을 때 남긴 폰 러닝 임시 기록(run_draft.dart)도 같은 모양이라 함께 씁니다.
  static RunningRecord recordFromWatch(
    Map<Object?, Object?> run, {
    required double weightKg,
  }) {
    double number(Object? v) => (v as num).toDouble();
    DateTime time(Object? seconds) =>
        DateTime.fromMicrosecondsSinceEpoch((number(seconds) * 1e6).round());
    Duration duration(Object? seconds) =>
        Duration(microseconds: (number(seconds) * 1e6).round());
    List<TrackPoint> points(Object? flat) {
      final values = [for (final v in flat as List) number(v)];
      return [
        for (var i = 0; i + 5 < values.length; i += 6)
          TrackPoint(
            latLng: LatLng(values[i], values[i + 1]),
            time: time(values[i + 2]),
            moving: duration(values[i + 3]),
            meters: values[i + 4],
            accuracy: values[i + 5],
          ),
      ];
    }

    final diagnostics = run['diagnostics'];
    return RunningRecord(
      startedAt: time(run['startedAt']),
      endedAt: time(run['endedAt']),
      distanceMeters: number(run['distance']),
      movingDuration: duration(run['moving']),
      weightKg: weightKg,
      segments: [
        for (final s in run['segments'] as List)
          if (points(s) case final p when p.isNotEmpty) p,
      ],
      pausePoints: points(run['pauses'] ?? const []),
      diagnostics: diagnostics is Map
          ? {for (final e in diagnostics.entries) '${e.key}': e.value}
          : const {'source': 'watch'},
    );
  }
}
