import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:aux_player/ui/brand.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

const _iosCorner = 0.0;
const _maskableCorner = 0.0;
const _desktopInset = 0.08;
const _windowsIcoSizes = [16, 24, 32, 48, 64, 256];
const _thumbIcoSizes = [16, 20, 24, 32, 40, 48];
const _thumbMargin = 0.18;
const _thumbBar = 0.14;

Future<Uint8List> _render(int size, AuxLogoPainter painter) async {
  final recorder = ui.PictureRecorder();
  painter.paint(Canvas(recorder), Size.square(size.toDouble()));
  final image = await recorder.endRecording().toImage(size, size);
  final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
  return bytes!.buffer.asUint8List();
}

int _pngSize(File file) {
  final bytes = file.readAsBytesSync();
  return ByteData.sublistView(bytes, 16, 20).getUint32(0);
}

Future<void> _overwrite(String glob, AuxLogoPainter Function(String name) painterFor) async {
  final directory = Directory(glob);
  for (final file in directory.listSync().whereType<File>().where((file) => file.path.endsWith('.png'))) {
    file.writeAsBytesSync(await _render(_pngSize(file), painterFor(file.uri.pathSegments.last)));
  }
}

Uint8List _ico(List<(int, Uint8List)> images) {
  const headerSize = 6;
  const entrySize = 16;
  final builder = BytesBuilder();
  final header = ByteData(headerSize)
    ..setUint16(2, 1, Endian.little)
    ..setUint16(4, images.length, Endian.little);
  builder.add(header.buffer.asUint8List());
  var offset = headerSize + entrySize * images.length;
  for (final (size, png) in images) {
    final entry = ByteData(entrySize)
      ..setUint8(0, size >= 256 ? 0 : size)
      ..setUint8(1, size >= 256 ? 0 : size)
      ..setUint16(4, 1, Endian.little)
      ..setUint16(6, 32, Endian.little)
      ..setUint32(8, png.length, Endian.little)
      ..setUint32(12, offset, Endian.little);
    builder.add(entry.buffer.asUint8List());
    offset += png.length;
  }
  for (final (_, png) in images) {
    builder.add(png);
  }
  return builder.toBytes();
}

enum _Glyph { previous, play, pause, next }

class _GlyphPainter {
  const _GlyphPainter(this.glyph);

  final _Glyph glyph;

  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = Colors.white;
    final side = size.shortestSide;
    final low = side * _thumbMargin;
    final high = side * (1 - _thumbMargin);
    final bar = side * _thumbBar;
    Path triangle(double left, double right, {required bool pointsRight}) => Path()
      ..moveTo(pointsRight ? left : right, low)
      ..lineTo(pointsRight ? right : left, side / 2)
      ..lineTo(pointsRight ? left : right, high)
      ..close();
    switch (glyph) {
      case _Glyph.play:
        canvas.drawPath(triangle(low + bar / 2, high, pointsRight: true), paint);
      case _Glyph.pause:
        canvas.drawRect(Rect.fromLTRB(low + bar / 2, low, low + bar * 2, high), paint);
        canvas.drawRect(Rect.fromLTRB(high - bar * 2, low, high - bar / 2, high), paint);
      case _Glyph.next:
        canvas.drawPath(triangle(low, high - bar, pointsRight: true), paint);
        canvas.drawRect(Rect.fromLTRB(high - bar, low, high, high), paint);
      case _Glyph.previous:
        canvas.drawRect(Rect.fromLTRB(low, low, low + bar, high), paint);
        canvas.drawPath(triangle(low + bar, high, pointsRight: false), paint);
    }
  }
}

Future<Uint8List> _renderGlyph(int size, _Glyph glyph) async {
  final recorder = ui.PictureRecorder();
  _GlyphPainter(glyph).paint(Canvas(recorder), Size.square(size.toDouble()));
  final image = await recorder.endRecording().toImage(size, size);
  final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
  return bytes!.buffer.asUint8List();
}

void main() {
  testWidgets('write the Aux icon into every platform', (tester) async {
    await tester.runAsync(() async {
      const rounded = AuxLogoPainter();
      const square = AuxLogoPainter(cornerRatio: _iosCorner);
      const desktop = AuxLogoPainter(inset: _desktopInset);
      for (final density in ['mdpi', 'hdpi', 'xhdpi', 'xxhdpi', 'xxxhdpi']) {
        await _overwrite('android/app/src/main/res/mipmap-$density', (_) => rounded);
      }
      await _overwrite('ios/Runner/Assets.xcassets/AppIcon.appiconset', (_) => square);
      await _overwrite('macos/Runner/Assets.xcassets/AppIcon.appiconset', (_) => desktop);
      await _overwrite(
        'web/icons',
        (name) => name.contains('maskable') ? const AuxLogoPainter(cornerRatio: _maskableCorner) : rounded,
      );
      File('web/favicon.png').writeAsBytesSync(await _render(_pngSize(File('web/favicon.png')), rounded));
      for (final glyph in _Glyph.values) {
        File('windows/runner/resources/thumb_${glyph.name}.ico').writeAsBytesSync(_ico([
          for (final size in _thumbIcoSizes) (size, await _renderGlyph(size, glyph)),
        ]));
      }
      File('windows/runner/resources/app_icon.ico').writeAsBytesSync(_ico([
        for (final size in _windowsIcoSizes) (size, await _render(size, size <= 32 ? rounded : desktop)),
      ]));
    });
  });
}
