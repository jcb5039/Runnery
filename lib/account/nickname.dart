/// 닉네임 규칙(2026-12-05 결정). 닉네임은 다른 사람에게 보이는 이름이고 한 사람만 씁니다.
/// 이름은 내 프로필 수정에서만 보입니다.
///
/// - 한글(완성된 글자), 영문 대소문자, 숫자, `_` 로 2~12자. 띄어쓰기·자음만·이모지는 안 됩니다.
/// - 화면에는 입력한 그대로 보이고, 같은 닉네임인지는 대소문자를 가리지 않습니다
///   (`RunKing`이 있으면 `runking`은 못 씁니다). 서버 중복 확인 문서 이름은 [key]입니다.
/// - 예전 아이디(영문 소문자·숫자·_ 4~16자)는 그대로 닉네임으로 인정합니다.
///
/// 서버 규칙 `firestore.rules`의 `validId`와 같은 규칙입니다. 바꾸면 함께 바꿉니다.
class Nickname {
  Nickname._();

  static final _pattern = RegExp(r'^[가-힣a-zA-Z0-9_]{2,12}$');
  static final _legacy = RegExp(r'^[a-z0-9_]{4,16}$');

  /// 새로 정하는 닉네임이 규칙에 맞는지.
  static bool isValid(String value) => _pattern.hasMatch(value);

  /// 지금 쓰고 있어도 되는 닉네임인지(예전 아이디 포함).
  static bool isAllowed(String value) =>
      isValid(value) || _legacy.hasMatch(value);

  /// 같은 닉네임인지 가릴 때 쓰는 값(영문은 소문자로).
  static String key(String value) => value.trim().toLowerCase();

  /// 검색창에 친 글자가 닉네임에 쓸 수 있는 글자로만 되어 있는지(앞부분이므로 길이는 보지 않음).
  static bool isSearchable(String value) =>
      RegExp(r'^[가-힣a-z0-9_]+$').hasMatch(value);
}
