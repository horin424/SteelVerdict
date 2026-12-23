import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

/// How well [a] can be read on [b]: from 1 (not at all) to 21. Small texts
/// need at least 4.5 (WCAG 2, level AA).
double contrast(Color a, Color b) {
  final x = a.computeLuminance(), y = b.computeLuminance();
  return (max(x, y) + 0.05) / (min(x, y) + 0.05);
}

/// What draws a text: [object], or the one inside it.
RenderParagraph _paragraph(RenderObject object) {
  if (object is RenderParagraph) return object;
  late RenderParagraph inside;
  object.visitChildren((child) => inside = _paragraph(child));
  return inside;
}

/// The [contrast] of a [text] where it stands on the screen: its colour, made
/// fainter by the Opacity widgets around it, on the colour that most of its box
/// has. (Flutter's own check compares pixels, and the edges of thin letters
/// mislead it.)
Future<double> contrastOnScreen(WidgetTester tester, Element text) async {
  final label = _paragraph(text.renderObject!);
  final view = tester.binding.renderViews.single;
  final (width, pixels) = (await tester.runAsync(() async {
    final image = await (view.debugLayer! as OffsetLayer).toImage(
      view.paintBounds,
      pixelRatio: 1 / view.flutterView.devicePixelRatio,
    );
    final bytes = await image.toByteData(
      format: ui.ImageByteFormat.rawStraightRgba,
    );
    return (image.width, bytes!);
  }))!;

  final box = MatrixUtils.transformRect(
    label.getTransformTo(null),
    Offset.zero & label.size,
  );
  final counts = <int, int>{};
  for (var y = box.top.ceil(); y < box.bottom.floor(); y++) {
    for (var x = box.left.ceil(); x < box.right.floor(); x++) {
      counts.update(
        pixels.getUint32((y * width + x) * 4),
        (n) => n + 1,
        ifAbsent: () => 1,
      );
    }
  }
  final rgba = counts.entries.reduce((a, b) => b.value > a.value ? b : a).key;
  final behind = Color.fromARGB(
    255,
    rgba >> 24,
    rgba >> 16 & 255,
    rgba >> 8 & 255,
  );

  final color = label.text.style!.color!;
  var alpha = color.a;
  for (
    RenderObject? around = label.parent;
    around != null;
    around = around.parent
  ) {
    if (around is RenderOpacity) alpha *= around.opacity;
  }
  return contrast(
    Color.alphaBlend(color.withValues(alpha: alpha), behind),
    behind,
  );
}
