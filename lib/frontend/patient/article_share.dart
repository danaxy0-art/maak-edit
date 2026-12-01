import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart';

/// Sharing a Health Library article, and its publish date.
///
/// Share opens the phone's share sheet (WhatsApp, Messages, email, and so on)
/// with the article's title, summary and source link. Articles live inside
/// Ma'ak, so the text also says where to read the whole article.

const _months = [
  'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
  'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
];

/// "Published 28 Nov 2026", in the device's time zone; null when the article
/// has no publish date.
String? articlePublishedLabel(Map<String, dynamic> article) {
  final published = DateTime.tryParse('${article['published_at'] ?? ''}');
  if (published == null) return null;
  final d = published.toLocal();
  return 'Published ${d.day} ${_months[d.month - 1]} ${d.year}';
}

/// The text placed in the share sheet.
String articleShareText(Map<String, dynamic> article) {
  final title = '${article['title'] ?? ''}'.trim();
  final summary = '${article['summary'] ?? ''}'.trim();
  final sourceName = '${article['source_name'] ?? ''}'.trim();
  final sourceUrl = '${article['source_url'] ?? ''}'.trim();
  return [
    if (title.isNotEmpty) title,
    if (summary.isNotEmpty) summary,
    if (sourceUrl.isNotEmpty)
      'Source${sourceName.isEmpty ? '' : ' ($sourceName)'}: $sourceUrl',
    "Read the full article in the Ma'ak Health Library.",
  ].join('\n\n');
}

/// Opens the share sheet for [article]. [context] should be the share
/// button's, so the sheet points at it on tablets.
Future<void> shareArticle(
  BuildContext context,
  Map<String, dynamic> article,
) async {
  final box = context.findRenderObject() as RenderBox?;
  final origin = box == null || !box.hasSize
      ? null
      : box.localToGlobal(Offset.zero) & box.size;
  final messenger = ScaffoldMessenger.maybeOf(context);
  try {
    await SharePlus.instance.share(
      ShareParams(
        title: '${article['title'] ?? 'Health article'}',
        subject: '${article['title'] ?? 'Health article'}',
        text: articleShareText(article),
        sharePositionOrigin: origin,
      ),
    );
  } catch (_) {
    messenger?.showSnackBar(
      const SnackBar(content: Text('Could not open sharing on this device.')),
    );
  }
}

/// Share icon button, in the same coral as like, comment and save.
class ArticleShareButton extends StatelessWidget {
  final Map<String, dynamic> article;
  final Color color;
  const ArticleShareButton({
    super.key,
    required this.article,
    required this.color,
  });

  @override
  Widget build(BuildContext context) => Builder(
    builder: (buttonContext) => IconButton(
      key: ValueKey('share_article_${article['id']}'),
      tooltip: 'Share article',
      onPressed: () => shareArticle(buttonContext, article),
      icon: Icon(Icons.share_outlined, color: color),
    ),
  );
}
