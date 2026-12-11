import 'package:flutter/widgets.dart';

/// 앱 전체에서 입력칸 바깥을 누르면 키보드를 내립니다(`MaterialApp.actions`에 넣음).
///
/// Flutter 기본값은 아이폰·안드로이드에서 손가락으로 바깥을 눌러도 아무것도 하지 않아,
/// 빈 곳·버튼을 눌러도 키보드가 남았습니다. 이 동작으로 빈 곳, 버튼('함께 시작' 등),
/// 목록을 끌기 시작할 때 모두 키보드가 내려갑니다. 버튼의 원래 기능은 그대로 실행됩니다.
///
/// 키보드를 그대로 두는 경우:
/// - 다른 입력칸을 누를 때: 입력칸은 모두 같은 묶음이라 '바깥'으로 치지 않습니다.
/// - 누른 뒤에도 이어서 입력해야 하는 버튼(크루 채팅 보내기 등): 버튼을
///   [TextFieldTapRegion]으로 감싸면 입력칸의 일부로 봅니다.
/// - 입력칸에 따로 `onTapOutside`를 정해 둔 곳(러닝 목표 숫자판 등): 그쪽 동작을 따릅니다.
class DismissKeyboardOnTapOutsideAction
    extends ContextAction<EditableTextTapOutsideIntent> {
  @override
  void invoke(EditableTextTapOutsideIntent intent, [BuildContext? context]) {
    intent.focusNode.unfocus();
  }
}

/// [MaterialApp.actions]에 넣을 값: Flutter 기본 동작 + 바깥을 누르면 키보드 내리기.
Map<Type, Action<Intent>> keyboardDismissActions() => {
  ...WidgetsApp.defaultActions,
  EditableTextTapOutsideIntent: DismissKeyboardOnTapOutsideAction(),
};
