/// 앱 안에서 보여 주는 약관 문서. 글은 docs/ 의 마크다운을 앱에 같이 넣어(assets) 읽습니다.
/// 문서를 고치면 [version] 도 바꿉니다. 가입할 때 동의한 버전이 서버(users/{uid}/settings/consent)에 남습니다.
enum LegalDoc {
  terms('서비스 이용약관', 'docs/terms-of-service.md', '2026-12-06'),
  privacy('개인정보 처리방침', 'docs/privacy-policy.md', '2026-12-06'),
  location('위치기반서비스 이용약관', 'docs/location-terms.md', '2026-12-06');

  const LegalDoc(this.title, this.asset, this.version);

  /// 화면 위쪽 제목.
  final String title;

  /// 앱에 넣은 마크다운 파일 경로(pubspec.yaml 의 assets).
  final String asset;

  /// 문서 버전. 동의 기록에 함께 저장합니다.
  final String version;
}
