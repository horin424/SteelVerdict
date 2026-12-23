import 'dart:math';
import 'dart:ui';

/// How well [a] can be read on [b]: from 1 (not at all) to 21. Small texts
/// need at least 4.5 (WCAG 2, level AA).
double contrast(Color a, Color b) {
  final x = a.computeLuminance(), y = b.computeLuminance();
  return (max(x, y) + 0.05) / (min(x, y) + 0.05);
}
