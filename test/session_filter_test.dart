// Sessions page: opens on Upcoming, nearest session first; the filter
// switches between All, Upcoming, Canceled and Completed without reloading.
// The new-slot time dialog opens at the current time and warns at once
// about a time that has passed.
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:maak_app/frontend/redesign/sessions.dart';

import 'helpers/screen_harness.dart';

Map<String, dynamic> _s(
  String id,
  String name,
  String display,
  Duration fromNow,
) {
  final start = DateTime.now().add(fromNow);
  return {
    'id': id,
    'slot_id': 'slot-$id',
    'volunteer_id': 'vol-1',
    'seeker_id': 'seek-1',
    'starts_at': start.toUtc().toIso8601String(),
    'ends_at': start.add(const Duration(hours: 1)).toUtc().toIso8601String(),
    'status': display == 'completed' ? 'accepted' : display,
    'display_status': display,
    'is_volunteer': false,
    'contact_name': name,
    'reschedule_count': 0,
    'canceled_by_me': false,
  };
}

final _rows = [
  _s('far', 'Far Away', 'accepted', const Duration(days: 6)),
  _s('done', 'Was Done', 'completed', const Duration(days: -2)),
  _s('near', 'Very Near', 'pending', const Duration(days: 1)),
  _s('gone', 'Got Canceled', 'canceled', const Duration(days: 3)),
  _s('no', 'Was Declined', 'rejected', const Duration(days: 4)),
];

void main() {
  setUpAll(setUpScreenHarness);

  Future<void> open(WidgetTester tester) async {
    fakeBackend = backendFrom({'/rpc/my_maak_sessions': _rows});
    await tester.runAsync(() => signIn('Layla'));
    await pumpScreen(
      tester,
      const SessionsPage(role: 'help_seeker'),
      size: const Size(390, 2400),
    );
  }

  Future<void> choose(WidgetTester tester, String name) async {
    await tester.tap(find.byKey(ValueKey('session_filter_$name')));
    await settle(tester);
  }

  double top(WidgetTester tester, String text) =>
      tester.getTopLeft(find.text(text)).dy;

  testScreen('opens on Upcoming, nearest first', (tester) async {
    await open(tester);
    expect(find.text('Very Near'), findsOneWidget);
    expect(find.text('Far Away'), findsOneWidget);
    expect(find.text('Was Done'), findsNothing);
    expect(find.text('Got Canceled'), findsNothing);
    expect(top(tester, 'Very Near'), lessThan(top(tester, 'Far Away')));
    expect(find.text('Add a time slot'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testScreen('Canceled, Completed and All', (tester) async {
    await open(tester);
    await choose(tester, 'canceled');
    expect(find.text('Got Canceled'), findsOneWidget);
    expect(find.text('Was Declined'), findsOneWidget);
    expect(find.text('Very Near'), findsNothing);

    await choose(tester, 'completed');
    expect(find.text('Was Done'), findsOneWidget);
    expect(find.text('Got Canceled'), findsNothing);

    await choose(tester, 'all');
    for (final name in [
      'Very Near',
      'Got Canceled',
      'Was Declined',
      'Far Away',
      'Was Done',
    ]) {
      expect(find.text(name), findsOneWidget, reason: name);
    }
    // Upcoming ones first (nearest at the top), then past ones.
    expect(top(tester, 'Very Near'), lessThan(top(tester, 'Got Canceled')));
    expect(top(tester, 'Got Canceled'), lessThan(top(tester, 'Far Away')));
    expect(top(tester, 'Far Away'), lessThan(top(tester, 'Was Done')));
    expect(tester.takeException(), isNull);
  });

  testScreen('an empty filter says so', (tester) async {
    fakeBackend = backendFrom({
      '/rpc/my_maak_sessions': [_rows[1]],
    });
    await tester.runAsync(() => signIn('Layla'));
    await pumpScreen(tester, const SessionsPage(role: 'help_seeker'));
    expect(find.text('No upcoming sessions'), findsOneWidget);
  });

  testScreen('new slot: the time opens at now and warns at once about the '
      'past', (tester) async {
    fakeBackend = backendFrom({'/rpc/my_maak_time_slots': <Object>[]});
    await tester.runAsync(() => signIn('Rana'));
    await pumpScreen(tester, const AvailabilityPage());
    await tester.tap(find.text('Add a time slot'));
    await settle(tester);
    // Date picker: choose today.
    final today = DateTime.now().day;
    await tester.tap(find.text('$today').last);
    await tester.tap(find.text('OK'));
    await settle(tester);

    final picker = tester.widget<CupertinoDatePicker>(
      find.byKey(const ValueKey('slot_start_time_picker')),
    );
    final now = DateTime.now();
    expect(picker.initialDateTime!.hour, now.hour);
    expect(
      (picker.initialDateTime!.minute - now.minute).abs(),
      lessThanOrEqualTo(1),
    );
    // Today at the current minute has already started: told straight away,
    // and Next is disabled.
    expect(
      find.byKey(const ValueKey('slot_time_past_message')),
      findsOneWidget,
    );
    final next = tester.widget<FilledButton>(
      find.byKey(const ValueKey('slot_time_next')),
    );
    expect(next.onPressed, isNull);
    expect(tester.takeException(), isNull);
  });
}
