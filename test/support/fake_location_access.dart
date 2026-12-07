import 'package:jump/home/running/location_permission.dart';

/// 위치 권한 가짜. [status]를 정해 두고, 요청·설정 열기를 셉니다.
class FakeLocationAccess extends LocationAccess {
  FakeLocationAccess(this.current, {this.afterRequest});

  LocationStatus current;

  /// 권한 창에서 사용자가 고른 결과. 없으면 [current] 그대로.
  final LocationStatus? afterRequest;
  int requests = 0, appSettingsOpened = 0, locationSettingsOpened = 0;

  @override
  Future<LocationStatus> status() async => current;

  @override
  Future<LocationStatus> request() async {
    requests++;
    if (afterRequest != null) current = afterRequest!;
    return current;
  }

  @override
  Future<void> openAppSettings() async => appSettingsOpened++;

  @override
  Future<void> openLocationSettings() async => locationSettingsOpened++;
}
