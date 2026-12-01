// Health Library: share text and the "Published" date shown on articles.
import 'package:flutter_test/flutter_test.dart';
import 'package:maak_app/frontend/patient/article_share.dart';

void main() {
  final article = {
    'id': 'a1',
    'title': 'Living well with diabetes',
    'summary': 'A short practical summary.',
    'source_name': 'WHO',
    'source_url': 'https://www.who.int/diabetes',
    'published_at': DateTime(2026, 11, 28, 10).toUtc().toIso8601String(),
  };

  test('share text: title, summary, source and where to read it', () {
    final text = articleShareText(article);
    expect(text, startsWith('Living well with diabetes'));
    expect(text, contains('A short practical summary.'));
    expect(text, contains('Source (WHO): https://www.who.int/diabetes'));
    expect(text, contains("Ma'ak Health Library"));
  });

  test('no source: no empty source line', () {
    final text = articleShareText({...article, 'source_url': ''});
    expect(text, isNot(contains('Source')));
  });

  test('publish date label', () {
    expect(articlePublishedLabel(article), 'Published 28 Nov 2026');
    expect(articlePublishedLabel({...article, 'published_at': null}), isNull);
  });
}
