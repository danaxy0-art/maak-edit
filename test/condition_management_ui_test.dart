// Condition requests and deleted conditions (maak-edit_9): status badges,
// "already listed" names added automatically, and the "please update your
// conditions" prompt.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' show ClientException;
import 'package:maak_app/frontend/redesign/feedback.dart';
import 'package:maak_app/backend/validation/other_condition_policy.dart';
import 'package:maak_app/frontend/redesign/condition_reviews.dart';
import 'package:maak_app/frontend/redesign/conditions_update_prompt.dart';

import 'helpers/screen_harness.dart';

final _options = <Map<String, dynamic>>[
  {'name': 'Diabetes', 'aliases': ['Sugar disease', 'السكري'], 'is_active': true},
  {'name': 'Asthma', 'aliases': <String>[], 'is_active': true},
  {'name': 'Other', 'is_other': true, 'is_active': true},
  {'name': 'Not specified', 'is_placeholder': true, 'is_active': false},
];

void main() {
  setUpAll(setUpScreenHarness);

  test('a lost connection on the web is named, other errors show their type', () {
    expect(
      friendlyError(ClientException('Failed to fetch')),
      'Could not reach the server. Check your internet connection and try again.',
    );
    expect(friendlyError(StateError('x')), contains('(StateError)'));
  });

  test('a linked name maps to its condition (any case and spacing)', () {
    expect(listedConditionFor('  sugar   DISEASE ', _options), 'Diabetes');
    expect(listedConditionFor('السكري', _options), 'Diabetes');
    expect(listedConditionFor('asthma', _options), 'Asthma');
    expect(listedConditionFor('Asth', _options), isNull);
    expect(listedConditionFor('Other', _options), isNull);
    expect(listedConditionFor('Not specified', _options), isNull);
  });

  test('every status has its own badge colour', () {
    final styles = [
      'pending', 'accepted', 'linked', 'rejected',
    ].map(conditionRequestStatusStyle).toList();
    expect(styles.map((s) => s.label), [
      'Pending', 'Accepted', 'Linked', 'Rejected',
    ]);
    expect(styles.map((s) => s.background).toSet(), hasLength(4));
  });

  testScreen('status badge', (tester) async {
    await pumpScreen(
      tester,
      const Scaffold(body: Center(child: ConditionStatusBadge('linked'))),
    );
    expect(find.text('Linked'), findsOneWidget);
    expect(find.byKey(const ValueKey('condition_status_linked')), findsOneWidget);
  });

  test('update prompt names the removed condition', () {
    expect(
      ConditionsUpdatePrompt.message({'removed_condition_name': 'Lupus'}),
      contains('"Lupus" was removed'),
    );
    expect(ConditionsUpdatePrompt.message({}), contains('A condition was removed'));
  });

  testScreen('update prompt shows once, buttons on one line', (tester) async {
    ConditionsUpdatePrompt.resetForTest();
    var loads = 0;
    Future<Map<String, dynamic>?> load() async {
      loads++;
      return {'removed_condition_name': 'Lupus'};
    }

    await pumpScreen(
      tester,
      Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () => ConditionsUpdatePrompt.showIfNeeded(
              context,
              role: 'help_seeker',
              load: load,
            ),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('conditions_update_dialog')), findsOneWidget);
    final later = tester.getCenter(find.text('Later'));
    final update = tester.getCenter(find.text('Update conditions'));
    expect(later.dy, update.dy);
    await tester.tap(find.text('Later'));
    await tester.pumpAndSettle();

    // "Later" is respected until the next app start.
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('conditions_update_dialog')), findsNothing);
    expect(loads, 1);
    expect(tester.takeException(), isNull);
  });

  testScreen('admins are never prompted', (tester) async {
    ConditionsUpdatePrompt.resetForTest();
    var loads = 0;
    await pumpScreen(
      tester,
      Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () => ConditionsUpdatePrompt.showIfNeeded(
              context,
              role: 'admin',
              load: () async {
                loads++;
                return {'removed_condition_name': 'Lupus'};
              },
            ),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(loads, 0);
    expect(find.byKey(const ValueKey('conditions_update_dialog')), findsNothing);
  });
}
