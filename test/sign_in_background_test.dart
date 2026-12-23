// The sign-in screen's background has to reach every edge, on tall phones too.
// Its box was only as tall as its content, so a dark band showed below it.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:strategy_game/core/l10n/app_localizations.dart';
import 'package:strategy_game/core/theme/app_theme.dart';
import 'package:strategy_game/features/auth/auth_providers.dart';
import 'package:strategy_game/features/auth/screens/auth_screen.dart';
import 'package:strategy_game/services/auth/auth_service.dart';

void main() {
  const screens = {
    'small phone': Size(320, 568),
    'phone': Size(390, 844),
    'tall phone': Size(440, 956),
    'tablet': Size(820, 1180),
  };
  for (final MapEntry(key: name, value: size) in screens.entries) {
    testWidgets('the background fills the screen: $name', (tester) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      tester.view.padding = const FakeViewPadding(top: 59, bottom: 34);
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [authServiceProvider.overrideWithValue(_NoAuth())],
          child: MaterialApp(
            theme: AppTheme.darkTheme,
            locale: const Locale('ja'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: const AuthScreen(),
          ),
        ),
      );
      final background = find.byWidgetPredicate(
        (widget) =>
            widget is Container &&
            widget.decoration is BoxDecoration &&
            (widget.decoration! as BoxDecoration).gradient is LinearGradient,
      );
      expect(tester.getRect(background.first), Offset.zero & size);

      // The email form is shorter than the first view.
      final signIn = find.widgetWithText(OutlinedButton, 'ログイン');
      await tester.ensureVisible(signIn);
      await tester.tap(signIn);
      await tester.pumpAndSettle();
      expect(find.byType(TextFormField), findsNWidgets(2));
      expect(tester.getRect(background.first), Offset.zero & size);
    });
  }
}

class _NoAuth implements AuthService {
  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('${invocation.memberName}');
}
