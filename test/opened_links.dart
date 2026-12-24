import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// Where the app's terms and privacy policy are.
const website = 'https://steelverdict-81c34.web.app';

/// The addresses the app opens from now on. [works] is the phone's answer when
/// it is asked to open one.
List<String> noteOpenedLinks(WidgetTester tester, {bool works = true}) {
  final opened = <String>[];
  const channel = MethodChannel('plugins.flutter.io/url_launcher');
  final messenger = tester.binding.defaultBinaryMessenger;
  messenger.setMockMethodCallHandler(channel, (call) async {
    if (call.method == 'launch') {
      opened.add((call.arguments as Map)['url'] as String);
    }
    return works;
  });
  addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
  return opened;
}
