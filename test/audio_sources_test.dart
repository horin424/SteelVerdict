// Every sound in the app needs a known source and licence: docs/audio_sources.md
// has one line for each file, with its size, so a swapped file shows up here too.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('docs/audio_sources.md has the source and licence of every sound', () {
    final lines = File('docs/audio_sources.md').readAsLinesSync();
    final sounds = Directory(
      'assets/audio',
    ).listSync().whereType<File>().toList();
    expect(sounds, isNotEmpty);

    for (final sound in sounds) {
      final name = sound.uri.pathSegments.last;
      final bytes = sound.lengthSync();
      final rows = lines.where((line) => line.startsWith('| $name | $bytes |'));
      expect(rows, hasLength(1), reason: '$name with $bytes bytes');
      expect(
        rows.single,
        contains('| CC0 | https://'),
        reason: '$name: another licence may need a credit in the app',
      );
    }
  });
}
