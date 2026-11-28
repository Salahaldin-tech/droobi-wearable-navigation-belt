import 'package:droobi/l10n/l10n.dart';
import 'package:droobi/models/destination.dart';
import 'package:droobi/models/campus_destination.dart';
import 'package:droobi/screens/destination/destination_search_screen.dart';
import 'package:droobi/screens/navigation/live_navigation_screen.dart';
import 'package:droobi/screens/university/university_locations_screen.dart';
import 'package:droobi/services/navigation/navigation_service.dart';
import 'package:droobi/services/search/destination_search_service.dart';
import 'package:droobi/state/destination_search_notifier.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'ui_test_harness.dart';

List<String> _names(String query) =>
    searchUniversityItems(query).map((item) => item.name).toList();

Future<void> _pumpFrames(WidgetTester tester) async {
  for (var i = 0; i < 4; i++) {
    await tester.pump(const Duration(milliseconds: 250));
  }
}

/// Regular (Nominatim) search stub: no network in tests, no web results.
class _NoWebResults implements DestinationSearchService {
  @override
  Future<List<Destination>> searchDestinations(String query,
          {String? city}) async =>
      const [];
}

List<Override> _searchOverrides([List<Override> extra = const []]) => [
      ...appOverrides(),
      destinationSearchServiceProvider.overrideWithValue(_NoWebResults()),
      ...extra,
    ];

/// Types [text] and presses the Search button.
Future<void> _search(WidgetTester tester, String text, bool isArabic) async {
  await tester.enterText(find.byType(TextField), text);
  await _pumpFrames(tester);
  await tester.tap(
      find.widgetWithText(ElevatedButton, isArabic ? 'بحث' : 'Search'));
  await _pumpFrames(tester);
}

void main() {
  setUpAll(loadAppFonts);

  group('searchUniversityItems', () {
    test('blank query returns nothing', () {
      expect(searchUniversityItems(''), isEmpty);
      expect(searchUniversityItems('   '), isEmpty);
    });

    test('English partial, case-insensitive matching', () {
      expect(_names('Eng'), contains('Faculty of Engineering'));
      expect(_names('eng'), contains('Faculty of Engineering'));
      expect(_names('cafe'), ['Cafeteria']);
      expect(_names('gate 3'), ['Gate 3']);
      expect(_names('den-a'), ['Dentistry – DEN-A']);
    });

    test('Arabic partial matching with spelling variants', () {
      expect(_names('هند'), ['Faculty of Engineering']);
      expect(_names('الكافتيريا'), ['Cafeteria']);
      // Arabic-Indic vs. ASCII digits, ta marbuta vs. ha.
      expect(_names('البوابه 3'), ['Gate 3']);
      // Alef without hamza/madda.
      expect(_names('الاداب'), ['Faculty of Arts and Education']);
    });

    test('every item maps to the Uni screen list (no duplicates)', () {
      final names = allUniversityItems.map((i) => i.name).toList();
      expect(names.toSet().length, names.length);
      // Navigable items resolve through the same coordinate source.
      for (final d in campusDestinations) {
        expect(names, contains(d.name));
      }
    });
  });

  group('Search screen shows university destinations', () {
    for (final language in AppLanguage.values) {
      final isArabic = language == AppLanguage.arabic;
      final query = isArabic ? 'هند' : 'Eng';
      final label = isArabic ? 'كلية الهندسة' : 'Faculty of Engineering';

      testWidgets('${language.code}: "$query" appears only after Search',
          (tester) async {
        final sectionTitle =
            isArabic ? 'وجهات الجامعة' : 'University destinations';
        await tester.pumpWidget(localizedApp(
          language: language,
          home: const DestinationSearchScreen(),
          overrides: _searchOverrides(),
        ));
        await _pumpFrames(tester);

        // Typing alone shows nothing.
        await tester.enterText(find.byType(TextField), query.substring(0, 1));
        await _pumpFrames(tester);
        await tester.enterText(find.byType(TextField), query);
        await _pumpFrames(tester);
        expect(find.text(label), findsNothing);
        expect(find.text(sectionTitle), findsNothing);

        // Pressing Search shows the matches.
        await tester.tap(
            find.widgetWithText(ElevatedButton, isArabic ? 'بحث' : 'Search'));
        await _pumpFrames(tester);
        expect(find.text(label), findsOneWidget);
        expect(find.text(sectionTitle), findsOneWidget);

        // Clearing removes the campus results.
        await tester.enterText(find.byType(TextField), '');
        await _pumpFrames(tester);
        expect(find.text(label), findsNothing);
      });

      testWidgets('${language.code}: keyboard search key also shows matches',
          (tester) async {
        await tester.pumpWidget(localizedApp(
          language: language,
          home: const DestinationSearchScreen(),
          overrides: _searchOverrides(),
        ));
        await _pumpFrames(tester);
        await tester.enterText(find.byType(TextField), query);
        await tester.testTextInput.receiveAction(TextInputAction.search);
        await _pumpFrames(tester);
        expect(find.text(label), findsOneWidget);
      });

      testWidgets('${language.code}: tapping a navigable result opens '
          'campus live navigation', (tester) async {
        await tester.pumpWidget(localizedApp(
          language: language,
          home: const DestinationSearchScreen(),
          overrides: _searchOverrides(navigationOverrides(
            const NavigationSnapshot(state: NavigationState.navigating),
          )),
        ));
        await _pumpFrames(tester);
        await _search(tester, query, isArabic);

        await tester.tap(find.text(label));
        await _pumpFrames(tester);

        final screen = tester.widget<LiveNavigationScreen>(
          find.byType(LiveNavigationScreen),
        );
        expect(screen.campusNavigation, isTrue);
        expect(
          screen.destination,
          campusDestinationByName('Faculty of Engineering')!.position,
        );
      });

      testWidgets('${language.code}: unavailable result shows the Uni '
          'screen message', (tester) async {
        await tester.pumpWidget(localizedApp(
          language: language,
          home: const DestinationSearchScreen(),
          overrides: _searchOverrides(),
        ));
        await _pumpFrames(tester);
        await _search(tester, isArabic ? 'مكتب' : 'Libr', isArabic);

        await tester.tap(find.widgetWithText(
            ListTile, isArabic ? 'المكتبة' : 'Library'));
        await _pumpFrames(tester);

        expect(
          find.text(isArabic ? 'المكتبة غير متاح بعد.' : 'Library is not '
              'available yet.'),
          findsOneWidget,
        );
        expect(find.byType(LiveNavigationScreen), findsNothing);
      });
    }
  });
}
