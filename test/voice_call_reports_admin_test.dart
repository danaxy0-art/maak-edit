// Admin voice call reports: readable dates, no call id, a styled filter,
// colour-coded status badges and space between reports.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:maak_app/frontend/calls/voice_calls.dart';

import 'helpers/screen_harness.dart';

Map<String, dynamic> _issue(String id, String status, {String? note}) => {
  'id': id,
  'call_id': 'call-$id-0000-1111',
  'reporter_id': 'u1',
  'category': 'Poor audio',
  'description': 'The sound kept cutting out.',
  'status': status,
  'admin_note': note,
  'created_at': '2026-11-28T07:12:00Z',
};

void main() {
  setUpAll(setUpScreenHarness);

  Future<void> open(WidgetTester tester) async {
    fakeBackend = backendFrom({
      '/voice_call_issues': [
        _issue('a', 'open'),
        _issue('b', 'reviewing', note: 'Looking into it'),
        _issue('c', 'resolved'),
        _issue('d', 'dismissed'),
      ],
    });
    await pumpScreen(
      tester,
      const Scaffold(body: AdminVoiceCallIssuesPage(embedded: true)),
      size: const Size(390, 2400),
    );
  }

  testScreen('cards: no call id, readable date, colour badges, spacing', (
    tester,
  ) async {
    await open(tester);
    await tester.tap(find.byKey(const ValueKey('voice_issue_filter_all')));
    await settle(tester);
    expect(find.textContaining('call-a-0000'), findsNothing);
    expect(find.textContaining('Call:'), findsNothing);
    final reported = readableDateTime('2026-11-28T07:12:00Z');
    expect(find.text('Reported $reported'), findsNWidgets(4));
    expect(reported, isNot(contains('T')));
    for (final status in ['open', 'reviewing', 'resolved', 'dismissed']) {
      // An older "reviewing" report has a badge too, labelled Open.
      expect(
        find.byKey(ValueKey('voice_issue_status_$status')),
        findsOneWidget,
        reason: status,
      );
    }
    // Space between consecutive reports.
    final first = tester.getRect(find.byKey(const ValueKey('voice_issue_a')));
    final second = tester.getRect(find.byKey(const ValueKey('voice_issue_b')));
    expect(second.top - first.bottom, greaterThanOrEqualTo(12));
    expect(tester.takeException(), isNull);
  });

  testScreen('opens on Open reports only', (tester) async {
    await open(tester);
    expect(find.byKey(const ValueKey('voice_issue_a')), findsOneWidget);
    // An older "reviewing" report counts as Open.
    expect(find.byKey(const ValueKey('voice_issue_b')), findsOneWidget);
    expect(find.byKey(const ValueKey('voice_issue_c')), findsNothing);
    expect(find.text('Reviewing'), findsNothing);
    expect(find.byKey(const ValueKey('voice_issue_filter_reviewing')), findsNothing);
  });

  testScreen('the segmented filter shows counts and filters', (tester) async {
    await open(tester);
    expect(find.byKey(const ValueKey('voice_issue_filter')), findsOneWidget);
    expect(find.text('Open (2)'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('voice_issue_filter_resolved')));
    await settle(tester);
    expect(find.byKey(const ValueKey('voice_issue_c')), findsOneWidget);
    expect(find.byKey(const ValueKey('voice_issue_a')), findsNothing);
    expect(tester.takeException(), isNull);
  });

  test('readable dates use day month year and 12-hour time', () {
    final text = readableDateTime(
      DateTime(2026, 11, 28, 14, 5).toUtc().toIso8601String(),
    );
    expect(text, '28 Nov 2026 · 2:05 PM');
  });
}
