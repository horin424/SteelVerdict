// The bell on the home screen and 「編集」 on the profile did nothing when they
// were pressed. A player takes that for a fault, and so may Apple's review.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// `onPressed: () {}` and its like, also with only a comment in it.
final _nothing = RegExp(
  r'\bon[A-Z]\w*:\s*\([^()]*\)\s*(async\s*)?'
  r'(\{(\s|//[^\n]*)*\}|=>\s*null\b)',
);

void main() {
  test('every button of the app does something', () {
    final found = [
      for (final file in Directory('lib').listSync(recursive: true))
        if (file is File && file.path.endsWith('.dart'))
          for (final match in _nothing.allMatches(file.readAsStringSync()))
            '${file.path}: ${match[0]}',
    ];
    expect(found, isEmpty);
  });

  test('the search finds buttons that do nothing, and only those', () {
    for (final code in [
      'onPressed: () {}',
      'onTap: (_) {\n  // Later.\n}',
      'onLongPress: () async {}',
      'onTap: () => null',
    ]) {
      expect(_nothing.hasMatch(code), isTrue, reason: code);
    }
    for (final code in [
      'onPressed: () {\n  save();\n}',
      'onTap: () => context.push(page)',
      'onPressed: null',
    ]) {
      expect(_nothing.hasMatch(code), isFalse, reason: code);
    }
  });
}
