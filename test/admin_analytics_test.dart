// Admin analytics: overall totals come first and never change with the
// period; the period buttons sit between the two parts; only the activity
// below them follows 7 days / 30 days / All time.
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:maak_app/frontend/redesign/admin.dart';

import 'helpers/screen_harness.dart';

/// Requests made, by p_days ('null' for all time).
final _requests = <String>[];

/// The fake dashboard deliberately returns different overall numbers per
/// period, so the test can prove the overall cards ignore the period.
Map<String, dynamic> _dashboard(int? days) {
  final n = days ?? 50; // all time: 50
  final overallMarker = days == null ? 20 : 999; // 999 must never show
  return {
    'users': {
      'registered': overallMarker,
      'volunteers': 8,
      'help_seekers': 12,
      'active': 18,
      'deactivated': 2,
      'active_volunteers': 7,
      'active_help_seekers': 11,
      'new_registrations': n,
    },
    'applications': {'total': 9, 'pending': 2, 'approved': 6, 'rejected': 1},
    'connections': {
      'total': 14,
      'pending': 3,
      'active': 6,
      'ended': 2,
      'restricted': 1,
      'declined': 1,
      'canceled': 1,
    },
    'sessions': {
      'total': n + 1,
      'pending': 1,
      'confirmed': 2,
      'rejected': 0,
      'canceled': 0,
    },
    'calls': {
      'total': n + 2,
      'connected': 3,
      'missed': 1,
      'total_duration_seconds': 600,
      'average_duration_seconds': 200,
    },
    'safety': {
      'total_reports': n + 3,
      'open_reports': 4,
      'reviewed_reports': 1,
      'dismissed_reports': 1,
      'conversation_ended_reports': 0,
      'blocked_accounts': 2,
      'total_appeals': 1,
      'pending_appeals': 1,
    },
    'ratings': {'average': 4.5, 'total': 6},
    'growth': [
      {'date': '2026-11-27', 'count': 2},
      {'date': '2026-11-28', 'count': 3},
    ],
  };
}

Future<http.Response> _rpc(http.Request request) async {
  final days = (jsonDecode(request.body) as Map)['p_days'] as int?;
  _requests.add('$days');
  return jsonResponse(request, _dashboard(days));
}

Finder _in(String card, String text) => find.descendant(
  of: find.byKey(ValueKey(card)),
  matching: find.text(text),
);

void main() {
  setUpAll(setUpScreenHarness);
  setUp(_requests.clear);

  testScreen('overall first, then the period buttons, then the activity', (
    tester,
  ) async {
    fakeBackend = backendFrom({'/rpc/admin_get_analytics_dashboard': _rpc});
    await pumpScreen(
      tester,
      const AdminAnalyticsPage(),
      size: const Size(390, 4200), // whole page built at once
    );

    final users = tester.getRect(find.byKey(const ValueKey('analytics_users')));
    final moderation = tester.getRect(
      find.byKey(const ValueKey('analytics_moderation')),
    );
    final buttons = tester.getRect(
      find.byKey(const ValueKey('analytics_range_week')),
    );
    final growth = tester.getRect(
      find.byKey(const ValueKey('analytics_growth')),
    );
    expect(users.top, lessThan(moderation.top));
    expect(moderation.bottom, lessThan(buttons.top));
    expect(buttons.bottom, lessThan(growth.top));

    // The small "Selected period" style labels are gone.
    expect(find.text('Selected period'), findsNothing);
    expect(find.textContaining('Current'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testScreen('changing the period updates only the activity', (tester) async {
    fakeBackend = backendFrom({'/rpc/admin_get_analytics_dashboard': _rpc});
    await pumpScreen(
      tester,
      const AdminAnalyticsPage(),
      size: const Size(390, 4200),
    );
    // All time: one shared request for both parts.
    expect(_requests, ['null']);
    expect(_in('analytics_users', '20'), findsOneWidget);
    expect(_in('analytics_growth', '50'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('analytics_range_week')));
    await settle(tester);

    // Only the activity was reloaded, for 7 days.
    expect(_requests, ['null', '7']);
    expect(_in('analytics_growth', '7'), findsOneWidget);
    expect(_in('analytics_sessions', '8'), findsOneWidget);
    expect(_in('analytics_reports', '10'), findsOneWidget);
    // Overall totals kept their all-time values (the 7-day reply's 999 is
    // never shown).
    expect(_in('analytics_users', '20'), findsOneWidget);
    expect(find.text('999'), findsNothing);

    await tester.tap(find.byKey(const ValueKey('analytics_range_month')));
    await settle(tester);
    expect(_requests, ['null', '7', '30']);
    expect(_in('analytics_growth', '30'), findsOneWidget);
    expect(_in('analytics_users', '20'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
