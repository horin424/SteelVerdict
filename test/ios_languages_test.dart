import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:strategy_game/core/l10n/app_localizations.dart';

/// The App Store lists the languages of the .lproj folders inside the app.
/// Until 27 Dec 2026 en.lproj and ja.lproj lay in the iPhone folder without
/// being part of the Xcode project, so Apple listed English only.
void main() {
  final languages = [
    for (final locale in AppLocalizations.supportedLocales) locale.languageCode,
  ];
  late final project = _read(
    File('ios/Runner.xcodeproj/project.pbxproj').readAsStringSync(),
  );
  late final objects = project['objects'] as Map;
  Map object(Object? id) => objects[id] as Map;
  List<Map> all(Object? ids) => [for (final id in ids as List) object(id)];
  late final main = object(project['rootObject']);

  test('the Xcode project knows the languages', () {
    expect(main['knownRegions'], containsAll(languages));
  });

  test('the app contains a folder for each language', () {
    final app = all(main['targets']).singleWhere((t) => t['name'] == 'Runner');
    final copied = [
      for (final phase in all(app['buildPhases']))
        if (phase['isa'] == 'PBXResourcesBuildPhase')
          for (final file in all(phase['files'])) object(file['fileRef']),
    ];
    final names = copied.where((file) => file['name'] == 'InfoPlist.strings');
    expect(names, hasLength(1));
    final paths = [
      for (final file in all(names.single['children'])) file['path'],
    ];
    expect(paths, [for (final l in languages) '$l.lproj/InfoPlist.strings']);
    for (final path in paths) {
      expect(File('ios/Runner/$path').existsSync(), isTrue, reason: '$path');
    }
  });
}

/// Reads Xcode's project file: maps { a = b; }, lists ( a, b, ) and words.
Map _read(String text) {
  final words = RegExp(r'"(?:\\.|[^"\\])*"|[{}()=;,]|[^\s{}()=;,"]+')
      .allMatches(
        text.replaceAll(RegExp(r'/\*.*?\*/|^//.*$', multiLine: true), ''),
      )
      .map((word) => word[0]!)
      .toList();
  var at = 0;
  void expectWord(String word) => expect(words[at++], word, reason: 'word $at');
  Object value() {
    switch (words[at++]) {
      case '{':
        final map = <String, Object>{};
        while (words[at] != '}') {
          final key = words[at++];
          expectWord('=');
          map[key] = value();
          expectWord(';');
        }
        at++;
        return map;
      case '(':
        final list = <Object>[];
        while (words[at] != ')') {
          list.add(value());
          expectWord(',');
        }
        at++;
        return list;
      case final word:
        return word.startsWith('"') ? word.substring(1, word.length - 1) : word;
    }
  }

  final all = value() as Map;
  expect(at, words.length);
  return all;
}
