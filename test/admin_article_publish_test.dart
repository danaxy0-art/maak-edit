// Publishing an article from its admin page asks for confirmation first, and
// the dialog's two buttons stay side by side on one line, even on a narrow
// phone with large text.
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:maak_app/frontend/redesign/admin.dart';

import 'helpers/screen_harness.dart';

final _statusCalls = <String>[];

Map<String, dynamic> _article(String status) => {
  'id': 'art-1',
  'title': 'Living well with diabetes',
  'summary': 'A short practical summary.',
  'content': 'Long article content that is clearly over twenty characters.',
  'condition_id': 'cond-1',
  'condition_name': 'Diabetes',
  'source_name': 'WHO',
  'source_url': 'https://www.who.int/diabetes',
  'image_url': null,
  'status': status,
  'published_at': status == 'published' ? '2026-11-28T10:00:00Z' : null,
  'updated_at': '2026-11-28T10:00:00Z',
  'like_count': 0,
  'comment_count': 0,
};

Future<void> _open(WidgetTester tester, {double textScale = 1}) async {
  var status = 'draft';
  _statusCalls.clear();
  await signIn('Amal Admin');
  fakeBackend = backendFrom({
    '/rpc/admin_set_article_status': (http.Request request) async {
      status = (jsonDecode(request.body) as Map)['p_status'] as String;
      _statusCalls.add(status);
      return jsonResponse(request, null);
    },
    '/rpc/admin_list_articles': (http.Request request) async =>
        jsonResponse(request, [_article(status)]),
    '/rpc/get_article_comments': <Object>[],
  });
  await pumpScreen(
    tester,
    AdminArticleDetailPage(article: _article('draft')),
    size: const Size(320, 900),
    textScale: textScale,
  );
}

void main() {
  setUpAll(setUpScreenHarness);

  testScreen('Publish asks first; Cancel keeps the draft', (tester) async {
    await _open(tester);
    await tester.tap(find.text('Publish article'));
    await settle(tester);
    expect(find.text('Publish article?'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await settle(tester);
    expect(_statusCalls, isEmpty);
    expect(find.text('Publish article'), findsOneWidget);

    await tester.tap(find.text('Publish article'));
    await settle(tester);
    await tester.tap(
      find.descendant(
        of: find.byKey(const ValueKey('article_confirm_buttons')),
        matching: find.text('Publish'),
      ),
    );
    await settle(tester);
    expect(_statusCalls, ['published']);
    expect(find.text('Move to drafts'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testScreen('dialog buttons stay on one line on a narrow phone with large '
      'text', (tester) async {
    await _open(tester, textScale: 1.6);
    await tester.tap(find.text('Publish article'));
    await settle(tester);
    final buttons = find.byKey(const ValueKey('article_confirm_buttons'));
    final cancel = tester.getRect(
      find.descendant(of: buttons, matching: find.byType(OutlinedButton)),
    );
    final publish = tester.getRect(
      find.descendant(of: buttons, matching: find.byType(FilledButton)),
    );
    // Side by side: same row, not stacked.
    expect(publish.top, closeTo(cancel.top, 1));
    expect(publish.left, greaterThan(cancel.right));
    // Each label is a single line (its text is not taller than one line).
    for (final label in ['Cancel', 'Publish']) {
      final text = find.descendant(of: buttons, matching: find.text(label));
      expect(tester.getSize(text).height, lessThan(40), reason: label);
    }
    expect(tester.takeException(), isNull);
  });
}
