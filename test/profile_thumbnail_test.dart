import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:runnery_new/account/profile_thumbnail.dart';
import 'package:runnery_new/friends/data/friend_models.dart';

void main() {
  testWidgets('긴 사진을 가운데 정사각형으로 잘라 작은 PNG로 만들어요', (tester) async {
    final dir = Directory.systemTemp.createTempSync('runnery_thumb_test_');
    addTearDown(() => dir.deleteSync(recursive: true));
    await tester.runAsync(() async {
      // 1200×800 사진처럼 점이 고르게 섞인 그림(압축이 잘 안 되는 경우)을 만듭니다.
      final recorder = ui.PictureRecorder();
      final canvas = Canvas(recorder);
      final random = math.Random(1);
      for (var x = 0; x < 1200; x += 8) {
        for (var y = 0; y < 800; y += 8) {
          canvas.drawRect(
            Rect.fromLTWH(x.toDouble(), y.toDouble(), 8, 8),
            Paint()..color = Color(0xFF000000 | random.nextInt(0xFFFFFF)),
          );
        }
      }
      final picture = await recorder.endRecording().toImage(1200, 800);
      final png = await picture.toByteData(format: ui.ImageByteFormat.png);
      final file = File('${dir.path}/photo.png')
        ..writeAsBytesSync(png!.buffer.asUint8List());

      final thumb = await makeProfileThumbnail(file);
      expect(thumb, isNotNull);
      expect(thumb!.length, lessThanOrEqualTo(PublicProfile.maxPhotoBytes));
      final codec = await ui.instantiateImageCodec(thumb);
      final image = (await codec.getNextFrame()).image;
      expect(image.width, profileThumbnailSize);
      expect(image.height, profileThumbnailSize);

      // 그림이 아닌 파일은 null.
      final broken = File('${dir.path}/broken.jpg')..writeAsBytesSync([1, 2]);
      expect(await makeProfileThumbnail(broken), isNull);
    });
  });
}
