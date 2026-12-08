import 'package:flutter/animation.dart';

/// 출처: 14 사용자 흐름, 05 현재 위치.
abstract final class AppMotion {
  /// 시작 화면(시안 01-2 J 점프 애니메이션): 가로선 → J 등장·두 번 점프(점, 프) → JUMP → 속도선.
  /// 시안의 7초 반복 중 4.8초까지가 등장, 4.8~5.3초가 사라지는 구간입니다.
  static const splashIntro = Duration(milliseconds: 4800);
  static const splashDelay = Duration(milliseconds: 4800);
  static const splashTransition = Duration(milliseconds: 500);
  static const splashExitCurve = Cubic(0.4, 0, 1, 1);
  static const splashScale = 1.04;
  static const startSheet = Duration(milliseconds: 300);
  static const countdownTransition = Duration(milliseconds: 200);
  static const countdown = Duration(seconds: 3);
  static const runningTransition = Duration(milliseconds: 400);
  static const pauseTransition = Duration(milliseconds: 250);
  static const endConfirmation = Duration(milliseconds: 300);
  static const resultPush = Duration(milliseconds: 350);

  /// 화면을 넘길 때 새 화면이 스르륵 나타나는 시간과, 탭을 바꿀 때 내용이 나타나는 시간
  /// (2026-12-08 사용자 결정. 시안 값이 아니라 폰에서 보고 정한 값).
  static const pageFade = Duration(milliseconds: 200);
  static const tabFade = Duration(milliseconds: 150);

  static const homeDissolve = Duration(milliseconds: 250);
  static const detailPush = Duration(milliseconds: 320);
  static const mapExpand = Duration(milliseconds: 300);
  static const logoutDissolve = Duration(milliseconds: 250);
  static const locationPulseInterval = Duration(milliseconds: 2200);
  static const pushSlideCurve = Cubic(0.2, 0, 0, 1);
  // Smart Animate의 'ease-out'은 정확한 제어점이 없어 Flutter 곡선으로 치환하지 않음.
}
