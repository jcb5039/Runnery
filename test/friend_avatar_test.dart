import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:runnery_new/friends/widgets/friend_widgets.dart';

/// 1×1 투명 PNG.
final _onePixelPng = Uint8List.fromList(const [
  0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00, 0x00, 0x00, 0x0D, //
  0x49, 0x48, 0x44, 0x52, 0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01,
  0x08, 0x06, 0x00, 0x00, 0x00, 0x1F, 0x15, 0xC4, 0x89, 0x00, 0x00, 0x00,
  0x0D, 0x49, 0x44, 0x41, 0x54, 0x78, 0x9C, 0x63, 0x00, 0x01, 0x00, 0x00,
  0x05, 0x00, 0x01, 0x0D, 0x0A, 0x2D, 0xB4, 0x00, 0x00, 0x00, 0x00, 0x49,
  0x45, 0x4E, 0x44, 0xAE, 0x42, 0x60, 0x82,
]);

void main() {
  Future<void> show(WidgetTester tester, Widget avatar) => tester.pumpWidget(
    MaterialApp(
      home: Scaffold(body: Center(child: avatar)),
    ),
  );

  testWidgets('사진이 없으면 이름 첫 글자를 보여 줘요', (tester) async {
    await show(tester, const FriendAvatar(initial: '민'));
    expect(find.text('민'), findsOneWidget);
  });

  testWidgets('사진이 있으면 첫 글자 대신 사진을 보여 줘요', (tester) async {
    await show(tester, FriendAvatar(initial: '민', photo: _onePixelPng));
    expect(find.text('민'), findsNothing);
    final box = tester.widget<Container>(find.byType(Container).first);
    final image = (box.decoration! as BoxDecoration).image!.image;
    expect(image, isA<MemoryImage>());
  });
}
