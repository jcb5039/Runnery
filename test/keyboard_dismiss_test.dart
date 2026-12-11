import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jump/design_system/keyboard_dismiss.dart';

/// 앱 전체 '입력칸 바깥을 누르면 키보드 내리기'(keyboard_dismiss.dart) 시험.
void main() {
  late FocusNode first, second;
  var pressed = 0, sent = 0;

  Future<void> pump(WidgetTester tester) async {
    first = FocusNode();
    second = FocusNode();
    pressed = 0;
    sent = 0;
    await tester.pumpWidget(
      MaterialApp(
        actions: keyboardDismissActions(),
        home: Scaffold(
          body: Column(
            children: [
              TextField(key: const Key('first'), focusNode: first),
              TextField(key: const Key('second'), focusNode: second),
              ElevatedButton(
                onPressed: () => pressed++,
                child: const Text('함께 시작'),
              ),
              TextFieldTapRegion(
                child: ElevatedButton(
                  onPressed: () => sent++,
                  child: const Text('보내기'),
                ),
              ),
              const Expanded(child: SizedBox.expand()),
            ],
          ),
        ),
      ),
    );
    await tester.tap(find.byKey(const Key('first')));
    await tester.pump();
    expect(first.hasFocus, isTrue);
  }

  testWidgets('빈 곳을 누르면 키보드가 내려감', (tester) async {
    await pump(tester);
    await tester.tapAt(const Offset(200, 500));
    await tester.pump();
    expect(first.hasFocus, isFalse);
  });

  testWidgets('버튼을 누르면 키보드가 내려가고 버튼 기능도 실행됨', (tester) async {
    await pump(tester);
    await tester.tap(find.text('함께 시작'));
    await tester.pump();
    expect(first.hasFocus, isFalse);
    expect(pressed, 1);
  });

  testWidgets('목록을 끌기 시작해도 키보드가 내려감', (tester) async {
    await pump(tester);
    await tester.dragFrom(const Offset(200, 500), const Offset(0, -100));
    await tester.pump();
    expect(first.hasFocus, isFalse);
  });

  testWidgets('다른 입력칸을 누르면 그 칸으로 옮겨감', (tester) async {
    await pump(tester);
    await tester.tap(find.byKey(const Key('second')));
    await tester.pump();
    expect(second.hasFocus, isTrue);
  });

  testWidgets('보내기 버튼(TextFieldTapRegion)은 키보드를 그대로 둠', (tester) async {
    await pump(tester);
    await tester.tap(find.text('보내기'));
    await tester.pump();
    expect(first.hasFocus, isTrue);
    expect(sent, 1);
  });
}
