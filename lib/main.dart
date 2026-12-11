import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:kakao_flutter_sdk_user/kakao_flutter_sdk_user.dart';

import 'analytics/app_analytics.dart';
import 'analytics/crash_report.dart';
import 'app_start.dart';
import 'design_system/app_colors.dart';
import 'design_system/app_theme.dart';
import 'design_system/keyboard_dismiss.dart';
import 'firebase_options.dart';
import 'friends/crew/crew_lead_notice.dart';
import 'account/account_store.dart';
import 'friends/data/crew_backend.dart';
import 'notifications/push_service.dart';
import 'profile/setting/profile_setting.dart';
import 'record/list/detail/record_detail_page.dart';
import 'home/running/running_result_page.dart' show MapReachability;

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // 서버에 연결하지 못해도 앱은 켜지도록, 실패는 로그만 남깁니다.
  try {
    await Firebase.initializeApp(
      options: DefaultFirebaseOptions.currentPlatform,
    );
  } catch (e) {
    debugPrint('Firebase 초기화 실패: $e');
  }
  // 개발용: --dart-define=USE_EMULATOR=true로 실행하면 진짜 서버 대신 맥 안의 연습 서버(에뮬레이터)에
  // 연결합니다. 기본값은 꺼져 있어서 폰에 설치하는 앱은 항상 진짜 서버를 씁니다(docs/emulator.md).
  // 진짜 폰은 맥의 와이파이 주소로 접속해야 해서 --dart-define=EMULATOR_HOST=<주소>로 받습니다
  // (tool/build_dev_ios.sh가 넣어 줌). 시뮬레이터는 기본값 localhost로 충분합니다.
  if (const bool.fromEnvironment('USE_EMULATOR')) {
    const host = String.fromEnvironment(
      'EMULATOR_HOST',
      defaultValue: 'localhost',
    );
    try {
      await FirebaseAuth.instance.useAuthEmulator(host, 9099);
      FirebaseFirestore.instance.useFirestoreEmulator(host, 8085);
      FirebaseFunctions.instanceFor(region: 'asia-northeast3')
          .useFunctionsEmulator(host, 5001);
      FirebaseCrewBackend.liveDatabase.useDatabaseEmulator(host, 9000);
    } catch (e) {
      debugPrint('연습 서버 연결 실패: $e');
    }
  }
  // 카카오 로그인. 네이티브 앱 키는 앱 안에 들어가는 공개용 키입니다(비밀 키 아님).
  KakaoSdk.init(nativeAppKey: '9afd11768de18e3fa3981b8c2ce220b2');
  RecordRouteMap.basemapEnabled = true;
  // 크루 팀장 필독 안내(대기실·결과 화면). 위젯 테스트에서는 꺼 둡니다.
  CrewLeadNotice.enabled = true;
  // 결과 지도 바탕에 닿지 않으면 '지도를 불러오지 못했어요'(시안 26-5)를 보여 줍니다.
  MapReachability.enabled = true;
  // 푸시 알림(앱을 꺼 둔 동안 폰에 뜨는 알림). 위젯 테스트에서는 연결하지 않아 아무 일도 하지 않습니다.
  PushService.instance = PushService(
    messenger: FirebasePushMessenger(),
    tokens: FirestorePushTokens(),
    uid: () => AccountStore.instance.uid,
  );
  // 로그아웃하면 이 폰으로 그 계정의 알림이 더 오지 않게 합니다.
  AccountStore.instance.beforeLogout = PushService.instance.forget;
  // 첫 화면부터 저장된 화면 모드로 그리도록 설정을 먼저 읽습니다.
  await ProfileSettings.instance.load();
  // 사용 통계: 설정을 읽은 뒤에 켜야 끈 사람의 기록이 나가지 않습니다. 연습 서버로 돌릴 때는 보내지 않습니다.
  if (!const bool.fromEnvironment('USE_EMULATOR')) {
    AppAnalytics.instance.attach(ProfileSettings.instance);
  }
  // 오류 보고: 같은 스위치를 따릅니다. 개발 중 실행과 연습 서버에서는 꺼 둡니다.
  CrashReport.instance
    ..attach(
      ProfileSettings.instance,
      allowed: !kDebugMode && !const bool.fromEnvironment('USE_EMULATOR'),
    )
    ..install();
  runApp(const MyApp());
}

class MyApp extends StatefulWidget {
  const MyApp({super.key});

  @override
  State<MyApp> createState() => _MyAppState();
}

/// 화면 모드(라이트·다크·시스템 설정)를 앱 전체에 적용합니다.
class _MyAppState extends State<MyApp> with WidgetsBindingObserver {
  final _settings = ProfileSettings.instance;

  @override
  void initState() {
    super.initState();
    AppColors.current = _palette;
    WidgetsBinding.instance.addObserver(this);
    _settings.addListener(_apply);
  }

  @override
  void dispose() {
    _settings.removeListener(_apply);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  AppPalette get _palette => _settings.paletteFor(
    WidgetsBinding.instance.platformDispatcher.platformBrightness,
  );

  /// 아이폰의 다크 모드가 바뀌면('시스템 설정'일 때) 따라갑니다.
  @override
  void didChangePlatformBrightness() => _apply();

  void _apply() {
    final palette = _palette;
    if (identical(palette, AppColors.current) || !mounted) return;
    AppColors.current = palette;
    setState(() {});
    // 색은 각 화면이 그릴 때 읽으므로, 열려 있는 모든 화면을 새 색으로 다시 그립니다.
    void refresh(Element element) {
      element.markNeedsBuild();
      if (element is RenderObjectElement) element.renderObject.markNeedsPaint();
      element.visitChildren(refresh);
    }

    (context as Element).visitChildren(refresh);
  }

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'JUMP',
    debugShowCheckedModeBanner: false,
    theme: AppTheme.current,
    // 입력칸 바깥(빈 곳·버튼)을 누르면 키보드를 내립니다.
    actions: keyboardDismissActions(),
    home: const AppStartPage(),
  );
}
