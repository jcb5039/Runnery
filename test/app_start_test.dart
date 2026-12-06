import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:runnery_new/app_start.dart';
import 'package:runnery_new/design_system/app_motion.dart';

void main() {
  Widget app({bool reduceMotion = false}) => MaterialApp(
    home: MediaQuery(
      data: MediaQueryData(
        size: const Size(390, 844),
        disableAnimations: reduceMotion,
      ),
      child: const AppStartPage(autoNavigate: false),
    ),
  );

  testWidgets('시작 화면: JUMP 와 점프가 나오고 LAST RUN 줄은 없다', (tester) async {
    await tester.pumpWidget(app());
    await tester.pump();
    await tester.pump(AppMotion.splashIntro);
    for (final c in ['J', 'U', 'M', 'P', '점', '프']) {
      expect(find.text(c), findsWidgets);
    }
    expect(find.text('LAST RUN'), findsNothing);
    expect(find.text('KM BY KM'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('움직임 줄이기를 켜면 처음부터 완성된 모습', (tester) async {
    await tester.pumpWidget(app(reduceMotion: true));
    await tester.pump();
    // U 는 등장 전엔 투명합니다. 바로 보이면 완성된 모습입니다.
    final u = tester.widget<Opacity>(
      find
          .ancestor(of: find.text('U').first, matching: find.byType(Opacity))
          .first,
    );
    expect(u.opacity, 1);
  });
}
