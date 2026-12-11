import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';

import '../../legal/legal_doc_page.dart';
import '../../legal/legal_docs.dart';
import '../../design_system/app_colors.dart';
import '../../design_system/inline_notice.dart';
import '../../friends/friends_feature.dart';
import '../../friends/data/record_share.dart';
import '../../friends/share/record_share_switch.dart';
import '../../home/running/calorie_quest.dart';
import '../../home/running/running_start_page.dart' show RunningConfig;

/// 러닝 설정. 기기에 저장되어 앱을 다시 켜도 유지되고, 러닝 시작 화면의 기본값으로 쓰입니다.
class ProfileSettings extends ChangeNotifier {
  ProfileSettings({Future<Directory> Function()? directory})
    : _directory = directory ?? getApplicationDocumentsDirectory;

  /// 앱 전체가 쓰는 설정. 테스트에서는 새로 만들어 씁니다.
  static final instance = ProfileSettings();
  static const countdownOptions = ['없음', '3초', '5초', '10초'];
  static const themeModeOptions = ['라이트', '다크', '시스템 설정'];

  final Future<Directory> Function() _directory;
  Future<void>? _loading;

  bool voice = true;
  bool autoPause = true;
  bool calorieQuest = true;

  /// 러닝 전 스트레칭 안내. 켜져 있으면 홈의 '러닝'에서 스트레칭 화면을 먼저 보여 줍니다.
  bool stretch = true;

  /// 사용 통계 보내기(어떤 탭을 얼마나 쓰는지). 처음은 켜져 있고, 끄면 보내지 않습니다.
  /// 오류 보고(lib/analytics/crash_report.dart)도 이 스위치를 따릅니다.
  bool analytics = true;

  /// 칼로리 퀘스트를 다시 시작하는 주기. 처음에는 일간입니다.
  CalorieQuestPeriod calorieQuestPeriod = CalorieQuestPeriod.daily;
  String countdown = '3초';

  /// 화면 모드. 처음에는 '시스템 설정'(아이폰 다크 모드를 따름)이라 앱을 켤 때 iOS 시작 화면과 색이 같습니다.
  String themeMode = '시스템 설정';

  /// 위치정보 사용 안내(시안 25-1)를 처음 홈에 들어올 때 이미 보여 줬는지. 한 번만 보여 줍니다.
  bool locationIntroShown = false;

  /// 크루 대기실·러닝 결과 화면의 팀장 필독 안내에서 '다시 표시하지 않음'을 골랐는지(따로 기억, 2026-12-08).
  bool crewLobbyNoticeHidden = false;
  bool crewResultNoticeHidden = false;

  /// 17-19 알림에서 '모두 읽음'을 누른 때. 이 뒤에 생긴 알림에 빨간 점을 붙입니다.
  DateTime? noticesReadAt;

  /// 지금 써야 할 색. [platform]은 아이폰의 다크 모드 여부입니다.
  AppPalette paletteFor(Brightness platform) => switch (themeMode) {
    '다크' => AppColors.dark,
    '시스템 설정' => platform == Brightness.dark ? AppColors.dark : AppColors.light,
    _ => AppColors.light,
  };

  /// 카운트다운 초. '없음'이면 0.
  int get countdownSeconds => switch (countdown) {
    '없음' => 0,
    '5초' => 5,
    '10초' => 10,
    _ => 3,
  };

  Future<File> _file() async =>
      File('${(await _directory()).path}/settings.json');

  /// 저장된 설정을 한 번만 읽습니다. 파일이 없거나 깨졌으면 기본값을 씁니다.
  Future<void> load() => _loading ??= () async {
    try {
      final file = await _file();
      if (!await file.exists()) return;
      final json =
          jsonDecode(await file.readAsString()) as Map<String, dynamic>;
      voice = json['voice'] as bool? ?? voice;
      autoPause = json['autoPause'] as bool? ?? autoPause;
      calorieQuest = json['calorieQuest'] as bool? ?? calorieQuest;
      stretch = json['stretch'] as bool? ?? stretch;
      analytics = json['analytics'] as bool? ?? analytics;
      locationIntroShown =
          json['locationIntroShown'] as bool? ?? locationIntroShown;
      crewLobbyNoticeHidden =
          json['crewLobbyNoticeHidden'] as bool? ?? crewLobbyNoticeHidden;
      crewResultNoticeHidden =
          json['crewResultNoticeHidden'] as bool? ?? crewResultNoticeHidden;
      calorieQuestPeriod = CalorieQuestPeriod.fromLabel(
        json['calorieQuestPeriod'] as String?,
      );
      final saved = json['countdown'] as String?;
      if (countdownOptions.contains(saved)) countdown = saved!;
      final mode = json['themeMode'] as String?;
      if (themeModeOptions.contains(mode)) themeMode = mode!;
      if (json['noticesReadAt'] case final int ms) {
        noticesReadAt = DateTime.fromMillisecondsSinceEpoch(ms);
      }
      notifyListeners();
    } catch (_) {
      // 읽지 못하면 기본값으로 둡니다.
    }
  }();

  void update(VoidCallback change) {
    change();
    notifyListeners();
    _save();
  }

  Future<void> _save() async {
    try {
      final file = await _file();
      final temporary = File('${file.path}.tmp');
      await temporary.writeAsString(
        jsonEncode({
          'voice': voice,
          'autoPause': autoPause,
          'calorieQuest': calorieQuest,
          'stretch': stretch,
          'analytics': analytics,
          'locationIntroShown': locationIntroShown,
          'crewLobbyNoticeHidden': crewLobbyNoticeHidden,
          'crewResultNoticeHidden': crewResultNoticeHidden,
          'calorieQuestPeriod': calorieQuestPeriod.label,
          'countdown': countdown,
          'themeMode': themeMode,
          'noticesReadAt': ?noticesReadAt?.millisecondsSinceEpoch,
        }),
        flush: true,
      );
      await temporary.rename(file.path);
    } catch (_) {
      // 저장에 실패해도 이번 실행 동안은 바뀐 값을 씁니다.
    }
  }
}

class ProfileSettingPage extends StatelessWidget {
  const ProfileSettingPage({
    super.key,
    required this.settings,
    this.onLogout,
    this.onEditProfile,
    this.onChangePassword,
    this.onDeleteAccount,
    this.passwordNote,
    this.recordShare,
  });
  final ProfileSettings settings;

  /// 테스트에서만 넣습니다. '친구에게 기록 공유' 스위치가 쓸 공유 담당.
  final RecordShare? recordShare;

  /// 비밀번호를 바꿀 수 없는 이유(예: 소셜 계정). 있으면 '비밀번호 변경'을 눌렀을 때 그 줄 바로 아래에 보여 줍니다.
  final String? passwordNote;
  final VoidCallback? onLogout;

  /// '개인 정보 수정'. 없으면 준비 중 안내를 띄웁니다.
  final VoidCallback? onEditProfile;

  /// '비밀번호 변경'. 없으면 준비 중 안내를 띄웁니다.
  final VoidCallback? onChangePassword;

  /// 맨 아래 '회원탈퇴'(시안 29-2부터). 없으면 준비 중 안내를 띄웁니다.
  final VoidCallback? onDeleteAccount;

  /// 아직 없는 기능을 누르면 그 줄 바로 아래에 안내를 보여 줍니다.
  void _pending(Notices notices, String label) =>
      notices.show(label, '$label 기능은 준비 중이에요');

  Future<void> _choose(
    BuildContext context,
    String title,
    String current,
    List<String> options,
    ValueChanged<String> onSelected,
  ) async {
    final value = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: AppColors.sheet,
      showDragHandle: true,
      builder: (context) => SafeArea(
        // 화면이 낮아도 선택지가 잘리지 않도록 스크롤을 허용합니다.
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                title,
                style: const TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 16),
              for (final option in options)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(option),
                  trailing: option == current
                      // 고른 항목 표시는 주황(2026-12-05 사용자 결정).
                      ? Icon(Icons.check, color: AppColors.primary)
                      : null,
                  onTap: () => Navigator.pop(context, option),
                ),
            ],
          ),
        ),
      ),
    );
    if (value != null) settings.update(() => onSelected(value));
  }

  @override
  Widget build(BuildContext context) =>
      NoticeHost(builder: (context, notices) => _page(context, notices));

  Widget _page(BuildContext context, Notices notices) => Scaffold(
    backgroundColor: AppColors.background,
    appBar: AppBar(
      backgroundColor: AppColors.background,
      surfaceTintColor: Colors.transparent,
      leading: IconButton(
        tooltip: '뒤로',
        icon: const Icon(Icons.arrow_back_ios_new, size: 18),
        onPressed: () => Navigator.pop(context),
      ),
      title: const Text(
        '설정',
        style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
      ),
      centerTitle: true,
    ),
    body: SafeArea(
      top: false,
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 480),
          child: ListenableBuilder(
            listenable: settings,
            builder: (context, _) => ListView(
              padding: const EdgeInsets.fromLTRB(24, 20, 24, 24),
              children: [
                _section('러닝'),
                _toggle(
                  '음성 안내',
                  '1 km마다 거리와 페이스를 알려줘요',
                  settings.voice,
                  (v) => settings.update(() => settings.voice = v),
                ),
                if (RunningConfig.autoPauseAvailable)
                  _toggle(
                    '자동 일시정지',
                    '멈춰 서면 기록을 잠시 멈춰요',
                    settings.autoPause,
                    (v) => settings.update(() => settings.autoPause = v),
                  ),
                _toggle(
                  '칼로리 퀘스트',
                  '소모한 칼로리를 간식 단계로 보여줘요',
                  settings.calorieQuest,
                  (v) => settings.update(() => settings.calorieQuest = v),
                ),
                if (settings.calorieQuest)
                  _row(
                    '칼로리 퀘스트 주기',
                    subtitle: '고른 기간마다 1단계부터 다시 시작해요',
                    value: settings.calorieQuestPeriod.label,
                    onTap: () => _choose(
                      context,
                      '칼로리 퀘스트 주기',
                      settings.calorieQuestPeriod.label,
                      [for (final p in CalorieQuestPeriod.values) p.label],
                      (v) => settings.calorieQuestPeriod =
                          CalorieQuestPeriod.fromLabel(v),
                    ),
                  ),
                _toggle(
                  '스트레칭 안내',
                  '러닝 전에 몸 푸는 동작을 보여줘요',
                  settings.stretch,
                  (v) => settings.update(() => settings.stretch = v),
                ),
                // 값은 서버(친구 공유 설정)에 있어 이 스위치만 따로 불러옵니다. 처음은 켜짐.
                if (FriendsFeature.available)
                  RecordShareSwitch(
                    share: recordShare,
                    builder: (subtitle, value, onChanged) =>
                        _toggle('친구에게 기록 공유', subtitle, value, onChanged),
                  ),
                _row(
                  '카운트다운',
                  value: settings.countdown,
                  onTap: () => _choose(
                    context,
                    '카운트다운',
                    settings.countdown,
                    ProfileSettings.countdownOptions,
                    (v) => settings.countdown = v,
                  ),
                ),
                // 마일 단위는 아직 없어 km만 보여 줍니다.
                _row('거리 단위', value: 'km', divider: false),
                // 시안의 '지도'(1 km 구간 표시·GPS 정확도)는 기능을 만들 때 넣습니다.
                const SizedBox(height: 26),
                _section('화면'),
                // 켜면 다크, 끄면 라이트. 예전에 '시스템 설정'으로 저장했으면 지금 보이는 색을 따릅니다.
                _toggle(
                  '다크 모드',
                  '어두운 화면으로 봐요',
                  AppColors.isDark,
                  (v) => settings.update(
                    () => settings.themeMode = v ? '다크' : '라이트',
                  ),
                  divider: false,
                ),
                const SizedBox(height: 26),
                _section('계정'),
                _row(
                  '개인 정보 수정',
                  onTap: onEditProfile ?? () => _pending(notices, '개인 정보 수정'),
                ),
                NoticeSlot(notices: notices, id: '개인 정보 수정'),
                // 시안의 '알림'은 켜고 끌 알림 설정이 생기면 넣습니다.
                _row(
                  '비밀번호 변경',
                  divider: false,
                  onTap: switch ((passwordNote, onChangePassword)) {
                    (final note?, _) => () => notices.show('비밀번호 변경', note),
                    (null, final change?) => change,
                    (null, null) => () => _pending(notices, '비밀번호 변경'),
                  },
                ),
                NoticeSlot(notices: notices, id: '비밀번호 변경'),
                const SizedBox(height: 26),
                _section('앱 정보'),
                _row(
                  '서비스 이용약관',
                  onTap: () => LegalDocPage.open(context, LegalDoc.terms),
                ),
                _row(
                  '개인정보 처리방침',
                  onTap: () => LegalDocPage.open(context, LegalDoc.privacy),
                ),
                _row(
                  '위치기반서비스 이용약관',
                  onTap: () => LegalDocPage.open(context, LegalDoc.location),
                ),
                _toggle(
                  '사용 통계 보내기',
                  '어떤 화면을 얼마나 쓰는지와 오류 기록을 보내 앱을 고치는 데 써요',
                  settings.analytics,
                  (v) => settings.update(() => settings.analytics = v),
                ),
                _row('버전', value: '1.0.0', divider: false),
                const SizedBox(height: 28),
                Divider(color: AppColors.borderDefault, height: 1),
                Row(
                  children: [
                    TextButton(
                      onPressed: onLogout ?? () => _pending(notices, '로그아웃'),
                      style: TextButton.styleFrom(
                        padding: EdgeInsets.zero,
                        foregroundColor: AppColors.textPrimary,
                      ),
                      child: const Text('로그아웃'),
                    ),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      child: Text(
                        '·',
                        style: TextStyle(color: AppColors.textTertiary),
                      ),
                    ),
                    // 탈퇴는 눈에 덜 띄게 회색으로. 누르면 회원탈퇴 첫 화면(시안 29-2)부터 그대로 이어집니다.
                    TextButton(
                      onPressed:
                          onDeleteAccount ?? () => _pending(notices, '회원탈퇴'),
                      style: TextButton.styleFrom(
                        padding: EdgeInsets.zero,
                        foregroundColor: AppColors.textTertiary,
                      ),
                      child: const Text('회원탈퇴'),
                    ),
                  ],
                ),
                NoticeSlot(notices: notices, id: '로그아웃'),
                NoticeSlot(notices: notices, id: '회원탈퇴'),
              ],
            ),
          ),
        ),
      ),
    ),
  );

  Widget _section(String title) => Padding(
    padding: const EdgeInsets.only(bottom: 6),
    child: Text(
      title,
      style: TextStyle(
        fontSize: 12,
        color: AppColors.textTertiary,
        fontWeight: FontWeight.w600,
      ),
    ),
  );

  Widget _toggle(
    String title,
    String subtitle,
    bool value,
    ValueChanged<bool>? onChanged, {
    bool divider = true,
  }) => _row(
    title,
    subtitle: subtitle,
    divider: divider,
    trailing: Switch(
      value: value,
      onChanged: onChanged,
      activeTrackColor: AppColors.textPrimary,
      activeThumbColor: AppColors.background,
      inactiveTrackColor: AppColors.divider,
      inactiveThumbColor: AppColors.textSecondary,
      trackOutlineColor: const WidgetStatePropertyAll(Colors.transparent),
    ),
    onTap: onChanged == null ? null : () => onChanged(!value),
  );

  Widget _row(
    String title, {
    String? subtitle,
    String? value,
    Widget? trailing,
    VoidCallback? onTap,
    bool divider = true,
  }) => Container(
    decoration: BoxDecoration(
      border: divider
          ? Border(bottom: BorderSide(color: AppColors.divider))
          : null,
    ),
    child: InkWell(
      onTap: onTap,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 60),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 12),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    if (subtitle != null) ...[
                      const SizedBox(height: 4),
                      Text(
                        subtitle,
                        style: TextStyle(
                          fontSize: 12,
                          color: AppColors.textTertiary,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 12),
              if (trailing != null)
                trailing
              else ...[
                if (value != null)
                  Text(
                    value,
                    style: TextStyle(
                      fontSize: 14,
                      color: AppColors.textSecondary,
                    ),
                  ),
                if (onTap != null)
                  Padding(
                    padding: EdgeInsets.only(left: 8),
                    child: Icon(
                      Icons.chevron_right,
                      size: 18,
                      color: AppColors.textTertiary,
                    ),
                  ),
              ],
            ],
          ),
        ),
      ),
    ),
  );
}
