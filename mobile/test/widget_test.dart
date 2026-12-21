import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:local_news_breaker/main.dart';

void main() {
  setUpAll(() async {
    Hive.init('./.hive_test');
    await Hive.openBox('todos');
    await Hive.openBox('cache');
    await Hive.openBox('user');
    await Hive.openBox('settings');
    await Hive.openBox('search_prefs');
  });

  testWidgets('App renders navigation', (WidgetTester tester) async {
    await tester.pumpWidget(const LocalNewsBreakerApp());
    await tester.pump();
    final nav = find.byType(NavigationBar);
    expect(nav, findsOneWidget);
    expect(find.descendant(of: nav, matching: find.text('Report')), findsOneWidget);
    expect(find.descendant(of: nav, matching: find.text('To-Do')), findsOneWidget);
    expect(find.descendant(of: nav, matching: find.text('Settings')), findsOneWidget);
  });
}
