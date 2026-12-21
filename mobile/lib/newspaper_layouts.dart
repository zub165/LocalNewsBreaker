part of 'main.dart';

enum NewspaperLayoutStyle {
  standard,
  breakingNews,
  frontPage,
  investigative,
  localNews,
  mobileArticle,
  printEdition;

  String get label => switch (this) {
        NewspaperLayoutStyle.standard => 'Standard',
        NewspaperLayoutStyle.breakingNews => 'Breaking News',
        NewspaperLayoutStyle.frontPage => 'Front Page',
        NewspaperLayoutStyle.investigative => 'Investigative',
        NewspaperLayoutStyle.localNews => 'Local News',
        NewspaperLayoutStyle.mobileArticle => 'Mobile',
        NewspaperLayoutStyle.printEdition => 'Print / PDF',
      };

  IconData get icon => switch (this) {
        NewspaperLayoutStyle.standard => Icons.article_outlined,
        NewspaperLayoutStyle.breakingNews => Icons.campaign_outlined,
        NewspaperLayoutStyle.frontPage => Icons.newspaper,
        NewspaperLayoutStyle.investigative => Icons.manage_search,
        NewspaperLayoutStyle.localNews => Icons.place_outlined,
        NewspaperLayoutStyle.mobileArticle => Icons.phone_android_outlined,
        NewspaperLayoutStyle.printEdition => Icons.print_outlined,
      };

  static NewspaperLayoutStyle fromKey(String? key) {
    if (key == null) return NewspaperLayoutStyle.standard;
    return NewspaperLayoutStyle.values.firstWhere(
      (e) => e.name == key,
      orElse: () => NewspaperLayoutStyle.standard,
    );
  }
}

String buildEditionNewspaperHtml({
  Map<String, String>? draft,
  List<Map<String, dynamic>> editionStories = const [],
  List<Map<String, dynamic>> pendingStories = const [],
  String paperName = 'LocalNewsBreaker',
  String editionTagline = 'Community Truth Index Edition',
  String editionFooter = 'Advanced preview — final PDF layout may differ slightly',
  NewspaperLayoutStyle layout = NewspaperLayoutStyle.standard,
}) {
  final now = DateTime.now();
  final dateStr = '${_weekday(now.weekday)}, ${_month(now.month)} ${now.day}, ${now.year}';
  final lead = editionStories.isNotEmpty ? editionStories.first : null;

  String articleHtml(Map<String, dynamic> s, {bool pending = false, int maxBody = 220}) {
    final title = s['title']?.toString() ?? 'Untitled';
    final body = s['body']?.toString() ?? s['summary']?.toString() ?? '';
    final cat = s['category']?.toString() ?? '';
    final loc = s['location']?.toString() ?? '';
    final ti = _truth(s['truth_index']);
    final pendingTag = pending ? '<span class="pending-tag">AWAITING REVIEW</span> ' : '';
    final snippet = body.length > maxBody ? '${body.substring(0, maxBody)}…' : body;
    final lang = _langCode(s['language']?.toString());
    return '''
<article class="${pending ? 'pending-article' : ''}" lang="$lang" dir="${isRtlLanguage(lang) ? 'rtl' : 'ltr'}">
  <div class="kicker">$pendingTag${_escapeHtml(cat.toUpperCase())}${loc.isNotEmpty ? ' · ${_escapeHtml(loc)}' : ''}${ti != null ? ' · Truth $ti%' : ''}</div>
  <h3>${_escapeHtml(title)}</h3>
  <p>${_escapeHtml(snippet)}</p>
</article>
''';
  }

  final articles = editionStories.map((s) => articleHtml(s)).join();
  final pendingArticles = pendingStories.map((s) => articleHtml(s, pending: true)).join();

  final draftBlock = draft != null && (draft['title']?.isNotEmpty == true || draft['body']?.isNotEmpty == true)
      ? '''
<div class="lead" lang="${_langCode(draft['language'])}" dir="${isRtlLanguage(draft['language']) ? 'rtl' : 'ltr'}">
  <div class="kicker">${_escapeHtml((draft['category'] ?? 'news').toUpperCase())}${draft['location']?.isNotEmpty == true ? ' · ${_escapeHtml(draft['location']!)}' : ''}</div>
  <h2>${_escapeHtml(draft['title']?.isNotEmpty == true ? draft['title']! : 'Your headline here')}</h2>
  ${draft['subhead']?.isNotEmpty == true ? '<div class="deck">${_escapeHtml(draft['subhead']!)}</div>' : ''}
  <div class="byline">${_escapeHtml(draft['byline'] ?? 'Staff Report')} · Draft preview</div>
  <div class="meta">${draft['words'] ?? '0'} words · ~${draft['readMin'] ?? '1'} min read</div>
  <div class="body">${_formatBodyHtml(draft['body']?.isNotEmpty == true ? draft['body']! : 'Story body will appear here…')}</div>
  ${draft['risk'] != null ? '<div class="risk">Narrative check: ${_escapeHtml(draft['risk']!)}</div>' : ''}
</div>
'''
      : '';

  String layoutBody;
  switch (layout) {
    case NewspaperLayoutStyle.breakingNews:
      layoutBody = '''
<div class="breaking-badge">BREAKING</div>
${lead != null ? articleHtml(lead, maxBody: 480) : draftBlock}
<div class="edition-grid">${editionStories.length > 1 ? editionStories.sublist(1).map((s) => articleHtml(s, maxBody: 120)).join() : ''}</div>
${pendingStories.isNotEmpty ? '<div class="section-title">Awaiting approval</div><div class="edition-grid">$pendingArticles</div>' : ''}
''';
    case NewspaperLayoutStyle.frontPage:
      layoutBody = '''
<div class="front-grid">
  <div class="front-main">
    ${lead != null ? '<div class="hero-placeholder">📰</div>${articleHtml(lead, maxBody: 300)}' : draftBlock}
  </div>
  <div class="front-side">
    <div class="section-title">Also today</div>
    ${editionStories.length > 1 ? editionStories.sublist(1, editionStories.length.clamp(1, 4)).map((s) => articleHtml(s, maxBody: 90)).join() : '<p class="muted">More stories appear as editors publish.</p>'}
    <div class="weather">Weather · Partly cloudy · 82°F</div>
  </div>
</div>
${pendingStories.isNotEmpty ? '<div class="section-title">Pending review</div>$pendingArticles' : ''}
''';
    case NewspaperLayoutStyle.investigative:
      layoutBody = '''
${lead != null ? articleHtml(lead, maxBody: 600) : draftBlock}
<div class="pullquote">"${lead?['body']?.toString().split('.').first ?? 'Key finding from the investigation'}."</div>
<div class="section-title">Timeline &amp; documents</div>
<div class="edition-grid">${editionStories.length > 1 ? editionStories.sublist(1).map((s) => articleHtml(s)).join() : articles}</div>
${pendingStories.isNotEmpty ? '<div class="section-title">Under review</div>$pendingArticles' : ''}
''';
    case NewspaperLayoutStyle.localNews:
      layoutBody = '''
<div class="local-tag">📍 LOCAL EDITION</div>
${lead != null ? articleHtml(lead, maxBody: 400) : draftBlock}
<div class="edition-grid">${editionStories.length > 1 ? editionStories.sublist(1).map((s) => articleHtml(s)).join() : articles}</div>
${pendingStories.isNotEmpty ? '<div class="section-title">Community submissions (preview)</div>$pendingArticles' : ''}
''';
    case NewspaperLayoutStyle.mobileArticle:
      layoutBody = '''
<div class="mobile-wrap">
  ${lead != null ? articleHtml(lead, maxBody: 800) : draftBlock}
  ${editionStories.length > 1 ? editionStories.sublist(1).map((s) => articleHtml(s, maxBody: 160)).join() : ''}
</div>
${pendingStories.isNotEmpty ? '<div class="section-title">Pending</div>$pendingArticles' : ''}
''';
    case NewspaperLayoutStyle.printEdition:
      layoutBody = '''
<div class="print-note">Print layout · A4 broadsheet preview</div>
$draftBlock
${editionStories.isNotEmpty ? '<div class="section-title">In today\'s edition</div><div class="edition-grid print-cols">$articles</div>' : ''}
${pendingStories.isNotEmpty ? '<div class="section-title">Awaiting editor approval (preview only)</div><div class="edition-grid print-cols">$pendingArticles</div>' : ''}
''';
    case NewspaperLayoutStyle.standard:
      layoutBody = '''
$draftBlock
${editionStories.isNotEmpty ? '<div class="section-title">In today\'s edition</div><div class="edition-grid">$articles</div>' : ''}
${pendingStories.isNotEmpty ? '<div class="section-title">Awaiting editor approval (preview only)</div><div class="edition-grid">$pendingArticles</div>' : ''}
${editionStories.isEmpty && pendingStories.isEmpty && draftBlock.isEmpty ? '<p class="muted center">Submit a story from Report, then refresh.</p>' : ''}
''';
  }

  final layoutCss = switch (layout) {
    NewspaperLayoutStyle.breakingNews => '.headline,.lead h2,h3{color:#cc0000}.breaking-badge{background:#cc0000;color:#fff;padding:6px 10px;font-weight:bold;display:inline-block;margin-bottom:10px}',
    NewspaperLayoutStyle.frontPage => '.front-grid{display:grid;grid-template-columns:2fr 1fr;gap:16px}@media(max-width:560px){.front-grid{grid-template-columns:1fr}}.hero-placeholder{font-size:48px;text-align:center;padding:24px;background:#f5f5f5;margin-bottom:10px}.weather{font-size:11px;color:#666;margin-top:12px;padding-top:8px;border-top:1px solid #ddd}',
    NewspaperLayoutStyle.investigative => '.pullquote{border-left:4px solid #111;padding:12px 16px;font-size:18px;font-style:italic;margin:16px 0;background:#fafafa}',
    NewspaperLayoutStyle.localNews => '.local-tag{background:#e8f4ea;border:1px solid #86b891;color:#1b5e20;padding:4px 10px;font-size:11px;display:inline-block;margin-bottom:10px}',
    NewspaperLayoutStyle.mobileArticle => '.mobile-wrap{max-width:420px;margin:0 auto}.page{max-width:100%;border:none;box-shadow:none}',
    NewspaperLayoutStyle.printEdition => '.print-cols{column-count:3}@media(max-width:720px){.print-cols{column-count:2}}.print-note{font-size:10px;color:#666;margin-bottom:8px}',
    NewspaperLayoutStyle.standard => '',
  };

  return '''
<!DOCTYPE html>
<html lang="en">
<head>
<meta charset="UTF-8">
<meta name="viewport" content="width=device-width, initial-scale=1, maximum-scale=1">
<style>
  * { box-sizing: border-box; }
  body { font-family: Georgia, 'Times New Roman', serif; margin: 0; padding: 12px; background: #ece6d9; color: #111; }
  [lang="ur"] { font-family: 'Noto Nastaliq Urdu', 'Jameel Noori Nastaleeq', 'Urdu Typesetting', serif; line-height: 2.1; }
  [lang="ar"], [lang="fa"], [lang="ps"], [lang="sd"] { font-family: 'Noto Naskh Arabic', 'Geeza Pro', serif; line-height: 1.8; }
  [dir="rtl"] { text-align: right; }
  .page { max-width: 720px; margin: 0 auto; background: #fffef8; border: 1px solid #bbb; box-shadow: 0 4px 24px rgba(0,0,0,.12); padding: 16px; }
  .masthead { text-align: center; border-bottom: 4px double #111; padding-bottom: 10px; margin-bottom: 14px; }
  .masthead h1 { font-size: 32px; margin: 0; letter-spacing: 2px; font-variant: small-caps; color: #cc0000; }
  .masthead .sub { font-size: 11px; letter-spacing: 1px; color: #555; margin-top: 4px; }
  .masthead .date { font-size: 12px; color: #666; margin-top: 6px; }
  .layout-tag { font-size: 10px; color: #cc0000; letter-spacing: 1px; margin-top: 4px; }
  .lead { border-left: 4px solid #cc0000; padding-left: 14px; margin-bottom: 18px; }
  .deck { font-size: 15px; line-height: 1.45; color: #444; font-style: italic; margin: 0 0 10px; }
  .byline { font-size: 11px; color: #666; margin-bottom: 10px; }
  .kicker { font-size: 10px; font-weight: bold; letter-spacing: .8px; color: #cc0000; margin-bottom: 4px; }
  .lead h2 { font-size: 26px; line-height: 1.2; margin: 0 0 6px; font-weight: 900; }
  .meta { font-size: 11px; color: #777; font-style: italic; margin-bottom: 10px; }
  .body { font-size: 16px; line-height: 1.7; white-space: pre-wrap; text-align: justify; }
  .section-title { font-size: 13px; font-weight: bold; border-top: 2px solid #111; padding-top: 8px; margin: 16px 0 10px; text-transform: uppercase; letter-spacing: 1px; }
  .edition-grid { column-count: 2; column-gap: 18px; }
  @media (max-width: 520px) { .edition-grid { column-count: 1; } }
  article { break-inside: avoid; border-bottom: 1px solid #ddd; padding: 10px 0; }
  article h3 { font-size: 17px; margin: 0 0 6px; line-height: 1.3; }
  article p { font-size: 14px; line-height: 1.55; margin: 0; color: #333; }
  .pending-tag { background: #fff3cd; color: #856404; font-size: 9px; padding: 2px 5px; border-radius: 3px; }
  .pending-article { opacity: 0.92; border-left: 3px dashed #f59e0b; padding-left: 10px; }
  .muted { color: #888; font-size: 13px; }
  .center { text-align: center; padding: 24px; }
  .footer { text-align: center; font-size: 10px; color: #999; margin-top: 16px; padding-top: 8px; border-top: 1px solid #ddd; }
  $layoutCss
</style>
</head>
<body>
<div class="page">
  <div class="masthead">
    <h1>$paperName</h1>
    <div class="sub">${_escapeHtml(editionTagline)}</div>
    <div class="date">$dateStr</div>
    <div class="layout-tag">${layout.label.toUpperCase()} LAYOUT</div>
  </div>
  $layoutBody
  <div class="footer">${_escapeHtml(editionFooter)}</div>
</div>
</body>
</html>
''';
}
