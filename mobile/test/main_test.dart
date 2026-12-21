import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:local_news_breaker/main.dart';
import 'package:local_news_breaker/l10n/app_localizations.dart';

void main() {
  setUpAll(() async {
    Hive.init('./.hive_test_main');
    await Hive.openBox('todos');
    await Hive.openBox('cache');
    await Hive.openBox('user');
    await Hive.openBox('settings');
    await Hive.openBox('search_prefs');
  });

  group('LocalNewsBreaker App Tests', () {
    testWidgets('App launches and shows title', (WidgetTester tester) async {
      await tester.pumpWidget(const LocalNewsBreakerApp());
      await tester.pump();
      expect(find.text('LocalNewsBreaker'), findsOneWidget);
    });

    testWidgets('Navigation bar shows 7 tabs', (WidgetTester tester) async {
      await tester.pumpWidget(const LocalNewsBreakerApp());
      await tester.pump();
      final nav = find.byType(NavigationBar);
      expect(nav, findsOneWidget);
      expect(find.descendant(of: nav, matching: find.text('Report')), findsOneWidget);
      expect(find.descendant(of: nav, matching: find.text('Search')), findsOneWidget);
      expect(find.descendant(of: nav, matching: find.text('Papers')), findsOneWidget);
      expect(find.descendant(of: nav, matching: find.text('Insights')), findsOneWidget);
      expect(find.descendant(of: nav, matching: find.text('To-Do')), findsOneWidget);
      expect(find.descendant(of: nav, matching: find.text('Settings')), findsOneWidget);
      expect(find.descendant(of: nav, matching: find.text('World')), findsOneWidget);
    });
  });

  group('Multilingual reporter', () {
    test('Arabic-script languages are right-to-left', () {
      for (final code in ['ur', 'ar', 'fa', 'ps', 'sd', 'he', 'ur-PK']) {
        expect(isRtlLanguage(code), isTrue, reason: code);
      }
      expect(isRtlLanguage('en'), isFalse);
      expect(storyTextDirection('hi'), TextDirection.ltr);
      expect(storyTextDirection('ur'), TextDirection.rtl);
    });

    test('Urdu uses Nastaliq, Arabic uses Naskh', () {
      expect(storyTextStyle('ur').fontFamily, 'NotoNastaliqUrdu');
      expect(storyTextStyle('ar').fontFamily, 'NotoNaskhArabic');
      expect(storyTextStyle('en').fontFamily, isNull);
    });

    test('Every app language has every string', () {
      const keys = ['world', 'report', 'publishTo', 'smartTools', 'translate', 'recordVoice', 'online', 'blog', 'newspaper'];
      final english = AppLocalizations(const Locale('en'));
      for (final locale in AppLocalizations.supportedLocales) {
        final l = AppLocalizations(locale);
        for (final k in keys) {
          expect(l.t(k), isNot(k), reason: '${locale.languageCode}.$k missing');
          if (locale.languageCode != 'en') {
            expect(l.t(k) == english.t(k) && k != 'blog', isFalse, reason: '${locale.languageCode}.$k untranslated');
          }
        }
      }
    });

    test('Story language list covers all app languages and publish targets', () {
      for (final locale in AppLocalizations.supportedLocales) {
        expect(kStoryLanguages.containsKey(locale.languageCode), isTrue, reason: locale.languageCode);
      }
      expect(kPublishTargets.keys, containsAll(['online', 'blog', 'newspaper']));
    });
  });
}
