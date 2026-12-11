import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import 'running_start_page.dart';
import 'watch_run_import.dart';

/// 달리는 중인 러닝의 임시 기록. 러닝 기록은 '종료 → 저장'을 누를 때만 저장되므로,
/// 그 전에 앱이 꺼지면(앱 전환 화면에서 밀어 끄기, 오류, iOS 메모리 정리, 배터리 방전) 기록이 사라집니다.
/// 그래서 달리는 동안 [interval]마다, 일시정지·재개할 때, 앱이 뒤로 갈 때 지금까지의 기록을
/// 폰의 `run_draft.json`에 적어 두고, 정상적으로 끝나면 지웁니다.
/// 앱을 다시 켰을 때 이 파일이 남아 있으면 끝나지 않은 러닝입니다(run_recovery.dart 가 물어봄).
///
/// 모양은 워치가 보내는 기록과 같아서 [WatchRunImport.recordFromWatch]로 읽습니다.
/// 좌표 하나는 [위도, 경도, 시각(초), 운동 시간(초), 누적 거리(m), 오차(m)] 6개 숫자입니다.
class RunDraft {
  RunDraft({
    @visibleForTesting Future<Directory> Function()? directory,
    @visibleForTesting DateTime Function()? now,
  }) : _directory = directory ?? getApplicationDocumentsDirectory,
       _now = now ?? DateTime.now;

  static final instance = RunDraft();

  /// 달리는 동안 이 간격보다 자주 쓰지 않습니다.
  static const interval = Duration(seconds: 10);

  static const fileName = 'run_draft.json';

  final Future<Directory> Function() _directory;
  final DateTime Function() _now;

  DateTime? _lastWrite;
  RunningStatus? _lastStatus;

  /// 쓰기·지우기를 차례로 합니다(지운 뒤에 앞서 시작한 쓰기가 파일을 되살리지 않도록).
  Future<void> _queue = Future.value();

  /// 다 쓴 뒤 바꿔치기하므로 쓰는 도중에 앱이 꺼져도 파일이 깨지지 않습니다.
  Future<File> _file() async => File('${(await _directory()).path}/$fileName');

  /// 러닝 화면이 세션이 바뀔 때마다 부릅니다. [interval]이 지났거나, 일시정지·재개처럼
  /// 상태가 바뀌었거나, [force]면 적습니다. 시작 전·끝난 뒤에는 적지 않습니다.
  void update(RunningSession session, {bool force = false, String? crewName}) {
    final status = session.status;
    if (session.startedAt == null ||
        status == RunningStatus.idle ||
        status == RunningStatus.finished) {
      return;
    }
    final now = _now();
    final changed = status != _lastStatus;
    final due = _lastWrite == null || now.difference(_lastWrite!) >= interval;
    if (!force && !changed && !due) return;
    _lastWrite = now;
    _lastStatus = status;
    final json = encode(session.snapshot(), crewName: crewName);
    _queue = _queue.then((_) => _write(json)).catchError((Object _) {});
  }

  Future<void> _write(String json) async {
    final file = await _file();
    final temp = File('${file.path}.tmp');
    await temp.writeAsString(json, flush: true);
    await temp.rename(file.path);
  }

  /// 러닝을 저장했거나 버렸을 때, 또는 되살린 기록을 처리했을 때 지웁니다.
  Future<void> clear() {
    _lastWrite = null;
    _lastStatus = null;
    return _queue = _queue
        .then((_) async {
          final file = await _file();
          if (await file.exists()) await file.delete();
        })
        .catchError((Object _) {});
  }

  /// 남아 있는 임시 기록. 없으면 null, 읽을 수 없는 파일은 지우고 null.
  Future<RunDraftRecord?> load() async {
    await _queue;
    final File file;
    try {
      file = await _file();
      if (!await file.exists()) return null;
    } catch (_) {
      return null;
    }
    try {
      final json = jsonDecode(await file.readAsString());
      return decode(json as Map<String, Object?>);
    } catch (_) {
      await clear();
      return null;
    }
  }

  /// 세션 기록을 워치 기록과 같은 JSON 모양으로 바꿉니다.
  @visibleForTesting
  static String encode(RunningRecord r, {String? crewName}) {
    double seconds(DateTime t) => t.microsecondsSinceEpoch / 1e6;
    double span(Duration d) => d.inMicroseconds / 1e6;
    List<double> flat(List<TrackPoint> points) => [
      for (final p in points) ...[
        p.latLng.latitude,
        p.latLng.longitude,
        seconds(p.time),
        span(p.moving),
        p.meters,
        p.accuracy,
      ],
    ];
    return jsonEncode({
      'startedAt': seconds(r.startedAt),
      'endedAt': seconds(r.endedAt),
      'distance': r.distanceMeters,
      'moving': span(r.movingDuration),
      'weightKg': r.weightKg,
      'segments': [for (final s in r.segments) flat(s)],
      'pauses': flat(r.pausePoints),
      'diagnostics': {...?r.diagnostics, 'source': 'phone', 'recovered': true},
      'crewName': ?crewName,
    });
  }

  @visibleForTesting
  static RunDraftRecord decode(Map<String, Object?> json) => RunDraftRecord(
    WatchRunImport.recordFromWatch(
      json,
      weightKg: (json['weightKg'] as num).toDouble(),
    ),
    crewName: json['crewName'] as String?,
  );
}

/// 앱이 꺼지기 전까지 남은 러닝과, 크루로 함께 달렸다면 그 크루 이름.
class RunDraftRecord {
  const RunDraftRecord(this.record, {this.crewName});

  final RunningRecord record;
  final String? crewName;
}
