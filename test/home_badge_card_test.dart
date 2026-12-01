// Volunteer home: badge card says how many more help seekers the next badge
// takes.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:maak_app/backend/services/volunteer_stats_service.dart';
import 'package:maak_app/frontend/redesign/badges.dart';

import 'helpers/screen_harness.dart';

void main() {
  setUpAll(setUpScreenHarness);

  testScreen('"Help X more help seekers to earn this badge"', (tester) async {
    await pumpScreen(
      tester,
      Scaffold(
        body: HomeBadgeCard(
          load: () async => const BadgeProgress(
            supported: 2,
            badge: BadgeLevel.beginner,
            next: BadgeLevel.intermediate,
            nextMin: 5,
            currentMin: 1,
          ),
        ),
      ),
    );
    expect(find.text('Next: Intermediate badge'), findsOneWidget);
    expect(
      find.text('Help 3 more help seekers to earn this badge.'),
      findsOneWidget,
    );
    expect(find.byType(LinearProgressIndicator), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testScreen('one more, and no badge yet', (tester) async {
    await pumpScreen(
      tester,
      Scaffold(
        body: HomeBadgeCard(
          load: () async => const BadgeProgress(
            supported: 0,
            next: BadgeLevel.beginner,
            nextMin: 1,
          ),
        ),
      ),
    );
    expect(find.text('Next: Beginner badge'), findsOneWidget);
    expect(
      find.text('Help 1 more help seeker to earn this badge.'),
      findsOneWidget,
    );
  });

  testScreen('highest badge reached', (tester) async {
    await pumpScreen(
      tester,
      Scaffold(
        body: HomeBadgeCard(
          load: () async => const BadgeProgress(
            supported: 20,
            badge: BadgeLevel.expert,
            currentMin: 15,
          ),
        ),
      ),
    );
    expect(find.text('Expert badge'), findsOneWidget);
    expect(find.textContaining('highest badge'), findsOneWidget);
    expect(find.byType(LinearProgressIndicator), findsNothing);
  });

  testScreen('a loading error shows nothing on the home page', (tester) async {
    await pumpScreen(
      tester,
      Scaffold(
        body: HomeBadgeCard(load: () async => throw Exception('offline')),
      ),
    );
    expect(find.byKey(const ValueKey('home_badge_card')), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
