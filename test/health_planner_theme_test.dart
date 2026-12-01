// My health planner: the add-reminder form uses the app's style, and Title,
// Date and Time are marked required with a red star (like registration).
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:maak_app/frontend/redesign/personal_reminder_form.dart';
import 'package:maak_app/frontend/redesign/ui.dart';
import 'package:maak_app/frontend/theme/app_theme.dart';

import 'helpers/screen_harness.dart';

/// The red " *" span after [label], if any.
TextSpan? _star(WidgetTester tester, String label) {
  for (final rich in tester.widgetList<RichText>(find.byType(RichText))) {
    final span = rich.text;
    if (span is! TextSpan) continue;
    final root = span.children?.isNotEmpty == true ? span : null;
    final inner = root?.children?.whereType<TextSpan>().toList() ?? const [];
    for (final s in inner) {
      if (s.text == label) {
        final star = s.children?.whereType<TextSpan>().where(
          (c) => c.text == ' *',
        );
        if (star != null && star.isNotEmpty) return star.first;
      }
    }
  }
  return null;
}

void main() {
  setUpAll(setUpScreenHarness);

  testScreen('Title, Date and Time have a red star; the page uses the app '
      'background', (tester) async {
    await pumpScreen(tester, const PersonalReminderForm());
    for (final label in ['Title', 'Date', 'Time']) {
      final star = _star(tester, label);
      expect(star, isNotNull, reason: '$label should have a star');
      expect(star!.style?.color, AppColors.error, reason: label);
    }
    // Optional fields have no star.
    expect(_star(tester, 'Notes & questions'), isNull);
    expect(find.byType(BotanicalScaffold), findsOneWidget);
    expect(find.text('Save reminder'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
