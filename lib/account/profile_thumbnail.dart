import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';

/// 다른 사람에게 보이는 작은 프로필 사진의 한 변(픽셀). 앱의 동그라미(최대 44)를 선명하게 보일 만큼입니다.
const profileThumbnailSize = 96;

/// 프로필 사진 파일을 가운데 정사각형으로 잘라 [profileThumbnailSize] 크기 PNG로 만듭니다.
/// 서버에 올리는 공개 사진이고, 읽지 못하는 파일이면 null입니다.
Future<Uint8List?> makeProfileThumbnail(File file) async {
  ui.Codec? codec;
  ui.Image? source, square;
  try {
    final buffer = await ui.ImmutableBuffer.fromUint8List(
      await file.readAsBytes(),
    );
    final descriptor = await ui.ImageDescriptor.encoded(buffer);
    // 짧은 변을 목표 크기에 맞춰 줄여서 읽습니다(큰 사진을 그대로 풀지 않게).
    final scale =
        profileThumbnailSize / math.min(descriptor.width, descriptor.height);
    codec = await descriptor.instantiateCodec(
      targetWidth: math.max(1, (descriptor.width * scale).round()),
      targetHeight: math.max(1, (descriptor.height * scale).round()),
    );
    source = (await codec.getNextFrame()).image;
    const size = profileThumbnailSize;
    final side = math.min(source.width, source.height).toDouble();
    final recorder = ui.PictureRecorder();
    ui.Canvas(recorder).drawImageRect(
      source,
      ui.Rect.fromCenter(
        center: ui.Offset(source.width / 2, source.height / 2),
        width: side,
        height: side,
      ),
      const ui.Rect.fromLTWH(0, 0, size * 1.0, size * 1.0),
      ui.Paint()..filterQuality = ui.FilterQuality.medium,
    );
    square = await recorder.endRecording().toImage(size, size);
    final data = await square.toByteData(format: ui.ImageByteFormat.png);
    return data?.buffer.asUint8List();
  } catch (_) {
    return null;
  } finally {
    source?.dispose();
    square?.dispose();
    codec?.dispose();
  }
}
