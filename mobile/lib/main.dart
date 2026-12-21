import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:fl_chart/fl_chart.dart';
import 'package:shimmer/shimmer.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:share_plus/share_plus.dart';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:provider/provider.dart';
import 'package:uuid/uuid.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:path_provider/path_provider.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:printing/printing.dart';
import 'package:pdf/pdf.dart';
import 'package:image_picker/image_picker.dart';
import 'package:file_picker/file_picker.dart';
import 'package:record/record.dart';
import 'package:video_player/video_player.dart';
import 'package:chewie/chewie.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'theme/app_palettes.dart';
import 'l10n/app_localizations.dart';

part 'search_discover_page.dart';
part 'newspaper_layouts.dart';

const String kApiBaseUrl = String.fromEnvironment(
  'API_BASE_URL',
  defaultValue: 'https://citizen-api.mywaitime.com',
);

const String kPrivacyUrl = 'https://zub165.github.io/LocalNewsBreaker/privacy.html';
const String kSupportUrl = 'https://zub165.github.io/LocalNewsBreaker/support.html';
const String kDeleteAccountUrl = 'https://zub165.github.io/LocalNewsBreaker/delete-account.html';
const String kContactEmail = 'zub165@yahoo.com';
const String kPublisherName = 'LocalNewsBreaker';
/// Google Play News policy: hide articles older than this in release builds.
const Duration kMaxNewsStoryAge = Duration(days: 30);
const String kPublicFeedUrl = 'https://zub165.github.io/LocalNewsBreaker/feed.json';
const String kAppVersion = '1.0.59';

/// NewsAPI key for Insights fetch (set in root `.env` → NEWS_API_KEY, passed via --dart-define).
const String kNewsApiKey = String.fromEnvironment('NEWS_API_KEY', defaultValue: '');

/// Languages a reporter can write a story in (server translates between any of them).
const Map<String, String> kStoryLanguages = {
  'en': 'English',
  'ur': 'اردو',
  'ar': 'العربية',
  'hi': 'हिन्दी',
  'bn': 'বাংলা',
  'pa': 'ਪੰਜਾਬੀ',
  'fa': 'فارسی',
  'ps': 'پښتو',
  'sd': 'سنڌي',
  'es': 'Español',
  'fr': 'Français',
  'de': 'Deutsch',
  'it': 'Italiano',
  'pt': 'Português',
  'ru': 'Русский',
  'zh': '中文',
  'ja': '日本語',
  'ko': '한국어',
  'tr': 'Türkçe',
  'id': 'Bahasa Indonesia',
  'ms': 'Bahasa Melayu',
  'sw': 'Kiswahili',
  'ta': 'தமிழ்',
  'te': 'తెలుగు',
  'gu': 'ગુજરાતી',
  'mr': 'मराठी',
  'nl': 'Nederlands',
  'pl': 'Polski',
  'uk': 'Українська',
  'vi': 'Tiếng Việt',
  'th': 'ไทย',
  'fil': 'Filipino',
  'he': 'עברית',
};

const Set<String> kRtlLanguages = {'ar', 'ur', 'fa', 'ps', 'sd', 'he'};

String _langCode(String? code) => (code ?? 'en').split(RegExp('[-_]')).first.toLowerCase();

bool isRtlLanguage(String? code) => kRtlLanguages.contains(_langCode(code));

TextDirection storyTextDirection(String? code) => isRtlLanguage(code) ? TextDirection.rtl : TextDirection.ltr;

/// Nastaliq for Urdu, Naskh for other Arabic-script languages; system fonts elsewhere.
TextStyle storyTextStyle(String? code, [TextStyle base = const TextStyle()]) {
  switch (_langCode(code)) {
    case 'ur':
      return base.copyWith(fontFamily: 'NotoNastaliqUrdu', height: 2.1);
    case 'ar':
    case 'fa':
    case 'ps':
    case 'sd':
      return base.copyWith(fontFamily: 'NotoNaskhArabic', height: 1.7);
    default:
      return base;
  }
}

String storyLanguageLabel(String? code) => kStoryLanguages[_langCode(code)] ?? _langCode(code).toUpperCase();

/// Where a reporter's story should appear after editor approval.
const Map<String, String> kPublishTargets = {
  'online': 'Online newspaper',
  'blog': 'Blog',
  'newspaper': 'Daily newspaper (PDF)',
};

const Map<String, String> kStoryFormats = {
  'news': 'News',
  'blog': 'Blog post',
  'opinion': 'Opinion',
  'audio': 'Audio report',
  'video': 'Video report',
  'photo': 'Photo story',
};

/// Production API: `https://citizen-api.mywaitime.com/api/v1/` (falls back to `/api/`).
/// Pattern: Hive first → POST with client_uuid → save server id → list/GET/PATCH/DELETE by id.

/// iPad requires [Share.share] popover anchor or the share button appears unresponsive.
Rect? _shareOriginFor(BuildContext context) {
  final renderObject = context.findRenderObject();
  if (renderObject is! RenderBox || !renderObject.hasSize) return null;
  final origin = renderObject.localToGlobal(Offset.zero);
  return origin & renderObject.size;
}

Future<void> shareAppText(BuildContext anchorContext, String text) async {
  await Share.share(
    text,
    sharePositionOrigin: _shareOriginFor(anchorContext),
  );
}

Future<void> shareAppFiles(
  BuildContext anchorContext, {
  required List<XFile> files,
  String? text,
}) async {
  await Share.shareXFiles(
    files,
    text: text,
    sharePositionOrigin: _shareOriginFor(anchorContext),
  );
}

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Hive.initFlutter();
  await Hive.openBox('todos');
  await Hive.openBox('cache');
  await Hive.openBox('user');
  await Hive.openBox('settings');
  await Hive.openBox('search_prefs');
  await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  // Do not set statusBarColor / navigationBarColor — deprecated on Android 15+.
  SystemChrome.setSystemUIOverlayStyle(const SystemUiOverlayStyle(
    statusBarIconBrightness: Brightness.dark,
    statusBarBrightness: Brightness.light,
    systemNavigationBarIconBrightness: Brightness.dark,
    systemNavigationBarContrastEnforced: false,
  ));
  runApp(const LocalNewsBreakerApp());
}

class LocalNewsBreakerApp extends StatelessWidget {
  const LocalNewsBreakerApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MultiProvider(
      providers: [
        ChangeNotifierProvider(create: (_) => ThemeProvider()),
        ChangeNotifierProvider(create: (_) => SettingsProvider()),
        ChangeNotifierProvider(create: (_) => UserProvider()),
        ChangeNotifierProvider(create: (_) => ConnectivityProvider()),
        ChangeNotifierProvider(create: (_) => AppStateProvider()),
      ],
      child: Consumer2<ThemeProvider, SettingsProvider>(
        builder: (context, theme, settings, _) => MaterialApp(
          title: 'LocalNewsBreaker',
          debugShowCheckedModeBanner: false,
          locale: Locale(settings.language),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: const [
            appLocalizationsDelegate,
            ...AppLocalizations.delegates,
          ],
          themeMode: theme.palette.isDark ? ThemeMode.dark : ThemeMode.light,
          theme: themeFromPalette(theme.palette.isDark ? paletteById('light') : theme.palette),
          darkTheme: themeFromPalette(theme.palette.isDark ? theme.palette : paletteById('dark')),
          home: const HomeShell(),
        ),
      ),
    );
  }
}

class ThemeProvider extends ChangeNotifier {
  bool _isDark = false;
  String _colorTheme = 'light';

  bool get isDark => _isDark || paletteById(_colorTheme).isDark;
  String get colorTheme => _colorTheme;
  AppPalette get palette {
    final p = paletteById(_colorTheme);
    if (_colorTheme == 'light' && _isDark) return paletteById('dark');
    if (_colorTheme == 'dark' && !_isDark) return paletteById('light');
    return p;
  }

  ThemeProvider() {
    final b = Hive.box('settings');
    _isDark = b.get('darkMode', defaultValue: false) as bool;
    _colorTheme = b.get('app_color_theme', defaultValue: 'light')?.toString() ?? 'light';
  }

  void toggle() {
    setDark(!_isDark);
  }

  void setDark(bool value) {
    if (_isDark == value) return;
    _isDark = value;
    Hive.box('settings').put('darkMode', _isDark);
    if (value && _colorTheme == 'light') {
      _colorTheme = 'dark';
      Hive.box('settings').put('app_color_theme', _colorTheme);
    } else if (!value && _colorTheme == 'dark') {
      _colorTheme = 'light';
      Hive.box('settings').put('app_color_theme', _colorTheme);
    }
    notifyListeners();
  }

  void setColorTheme(String id) {
    final p = paletteById(id);
    _colorTheme = p.id;
    _isDark = p.isDark;
    Hive.box('settings').put('app_color_theme', _colorTheme);
    Hive.box('settings').put('darkMode', _isDark);
    notifyListeners();
  }
}

/// Local + optional cloud-sync preferences (Hive first, PATCH /users/me/settings/ when signed in).
class SettingsProvider extends ChangeNotifier {
  bool _notifications = true;
  String _defaultCategory = 'local';
  String _language = 'en';
  List<String> _newsInterests = ['world', 'local', 'tech'];

  bool get notificationsEnabled => _notifications;
  String get defaultCategory => _defaultCategory;
  String get language => _language;
  List<String> get newsInterests => List.unmodifiable(_newsInterests);

  SettingsProvider() {
    final b = Hive.box('settings');
    _notifications = b.get('notificationsEnabled', defaultValue: true) as bool;
    _defaultCategory = b.get('defaultCategory', defaultValue: 'local')?.toString() ?? 'local';
    _language = b.get('language', defaultValue: 'en')?.toString() ?? 'en';
    final interests = b.get('newsInterests');
    if (interests is List) {
      _newsInterests = interests.map((e) => e.toString()).toList();
    }
  }

  void _saveLocal() {
    final b = Hive.box('settings');
    b.put('notificationsEnabled', _notifications);
    b.put('defaultCategory', _defaultCategory);
    b.put('language', _language);
    b.put('newsInterests', _newsInterests);
  }

  Map<String, dynamic> toRemotePayload({bool? darkMode}) => {
    if (darkMode != null) 'dark_mode': darkMode,
    'notifications_enabled': _notifications,
    'default_category': _defaultCategory,
    'language': _language,
  };

  void applyRemote(Map<String, dynamic> remote, ThemeProvider theme) {
    if (remote['dark_mode'] is bool) theme.setDark(remote['dark_mode'] as bool);
    if (remote['notifications_enabled'] is bool) _notifications = remote['notifications_enabled'] as bool;
    if (remote['default_category'] != null) _defaultCategory = remote['default_category'].toString();
    if (remote['language'] != null) _language = remote['language'].toString();
    _saveLocal();
    notifyListeners();
  }

  Future<void> syncFromCloud(ThemeProvider theme) async {
    if (AuthStore.accessToken == null) return;
    try {
      final remote = await Api.fetchUserSettings();
      applyRemote(remote, theme);
    } catch (_) {}
  }

  Future<void> pushToCloud(ThemeProvider theme) async {
    if (AuthStore.accessToken == null) return;
    try {
      await Api.patchUserSettings(toRemotePayload(darkMode: theme.isDark));
    } catch (_) {}
  }

  Future<void> setNotifications(bool value, ThemeProvider theme) async {
    _notifications = value;
    _saveLocal();
    notifyListeners();
    await pushToCloud(theme);
  }

  Future<void> setDefaultCategory(String value, ThemeProvider theme) async {
    _defaultCategory = value;
    _saveLocal();
    notifyListeners();
    await pushToCloud(theme);
  }

  Future<void> setLanguage(String value, ThemeProvider theme) async {
    _language = value;
    _saveLocal();
    notifyListeners();
    await pushToCloud(theme);
  }

  Future<void> setDarkMode(bool value, ThemeProvider theme) async {
    theme.setDark(value);
    await pushToCloud(theme);
  }

  Future<void> setNewsInterests(List<String> values, ThemeProvider theme) async {
    _newsInterests = values.isEmpty ? ['world'] : values;
    _saveLocal();
    notifyListeners();
    await pushToCloud(theme);
  }

  void toggleNewsInterest(String key, ThemeProvider theme) {
    final k = key.toLowerCase();
    if (_newsInterests.contains(k)) {
      if (_newsInterests.length > 1) _newsInterests = _newsInterests.where((e) => e != k).toList();
    } else {
      _newsInterests = [..._newsInterests, k];
    }
    _saveLocal();
    notifyListeners();
    pushToCloud(theme);
  }
}

class UserProvider extends ChangeNotifier {
  String? _id, _username, _name, _email, _role;
  bool _isLoggedIn = false;

  bool get isLoggedIn =>
      AuthStore.accessToken != null && AuthStore.accessToken!.isNotEmpty;
  String? get id => _id;
  String? get username => _username;
  String? get name => _name;
  String? get email => _email;
  /// `reporter` (default), `editor`, or `admin`
  String get role => _role ?? 'reporter';
  bool get isEditor => role == 'editor' || role == 'admin';
  /// Editors can submit stories too.
  bool get isReporter => role == 'reporter' || isEditor;

  UserProvider() {
    final b = Hive.box('user');
    _id = b.get('id')?.toString();
    _username = b.get('username');
    _name = b.get('name');
    _email = b.get('email');
    _role = b.get('role')?.toString();
    _isLoggedIn = AuthStore.accessToken != null;
  }

  static String _roleFromUser(Map<String, dynamic> u) {
    final r = u['role']?.toString().toLowerCase();
    if (r == 'editor' || r == 'admin') return r!;
    if (u['is_staff'] == true || u['is_superuser'] == true) return 'editor';
    return 'reporter';
  }

  void _applySession(Map<String, dynamic> data) {
    final user = data['user'];
    if (user is Map) {
      final u = Map<String, dynamic>.from(user);
      _id = u['id']?.toString();
      _username = u['username']?.toString();
      _email = u['email']?.toString();
      _role = _roleFromUser(u);
      _name = (u['first_name']?.toString().isNotEmpty == true)
          ? u['first_name']?.toString()
          : _username;
      final b = Hive.box('user');
      b.put('id', _id);
      b.put('username', _username);
      b.put('email', _email);
      b.put('name', _name);
      b.put('role', _role);
    }
    _isLoggedIn = AuthStore.accessToken != null;
    notifyListeners();
  }

  void syncAuthFromStore() {
    if (!isLoggedIn && _isLoggedIn) _clearLocal();
  }

  void expireSession() {
    AuthStore.clear();
    _clearLocal();
  }

  void _clearLocal() {
    _id = _username = _name = _email = null;
    _role = null;
    _isLoggedIn = false;
    notifyListeners();
  }

  Future<void> refreshProfile() async {
    if (!isLoggedIn) return;
    try {
      final me = await Api.fetchMe();
      _applySession({'user': me});
    } catch (e) {
      final msg = e.toString();
      if (msg.contains('401') || msg.toLowerCase().contains('token')) {
        AuthStore.clear();
        _clearLocal();
      }
    }
  }

  Future<String?> login(String username, String password) async {
    try {
      final data = await Api.login(username.trim(), password);
      _applySession(data);
      return null;
    } catch (e) {
      return e.toString().replaceFirst('Exception: ', '');
    }
  }

  Future<String?> register(String username, String email, String password) async {
    try {
      final data = await Api.register(username.trim(), email.trim(), password);
      _applySession(data);
      return null;
    } catch (e) {
      return e.toString().replaceFirst('Exception: ', '');
    }
  }

  Future<void> logout() async {
    await Api.logout();
    _clearLocal();
  }

  Future<String?> deleteAccount() async {
    try {
      await Api.deleteAccount();
      AuthStore.clearAllAccountLocalData();
      _clearLocal();
      return null;
    } catch (e) {
      return e.toString().replaceFirst('Exception: ', '');
    }
  }
}

class ConnectivityProvider extends ChangeNotifier {
  bool _isOnline = true;
  bool get isOnline => _isOnline;
  late final StreamSubscription<List<ConnectivityResult>> _sub;

  ConnectivityProvider() {
    Connectivity().checkConnectivity().then((r) {
      final online = r.isNotEmpty && r.first != ConnectivityResult.none;
      if (online != _isOnline) {
        _isOnline = online;
        notifyListeners();
      }
    });
    _sub = Connectivity().onConnectivityChanged.listen((r) {
      final online = r.isNotEmpty && r.first != ConnectivityResult.none;
      if (online != _isOnline) {
        _isOnline = online;
        notifyListeners();
      }
    });
  }

  @override
  void dispose() {
    _sub.cancel();
    super.dispose();
  }
}

/// Bottom nav tab indices — use for cross-tab navigation.
const int kTabWorld = 0;
const int kTabReport = 1;
const int kTabSearch = 2;
const int kTabPapers = 3;
const int kTabInsights = 4;
const int kTabTodo = 5;
const int kTabSettings = 6;

/// Cross-tab navigation, feed refresh, and draft handoff between tabs.
class AppStateProvider extends ChangeNotifier {
  int _feedRefresh = 0;
  int? _pendingTab;
  int? _pendingReportSubTab;
  int? _pendingPapersSubTab;
  bool _pendingSearchPickMode = false;
  String? _insightsAnalyzeText;
  String? _reportDraftTitle;
  String? _reportDraftBody;
  String? _reportDraftSubhead;
  String? _reportDraftLocation;
  String? _reportDraftCategory;

  int get feedRefresh => _feedRefresh;

  void requestRefresh() {
    _feedRefresh++;
    notifyListeners();
  }

  void goToTab(
    int tab, {
    int reportSubTab = 0,
    int papersSubTab = 0,
    bool searchPickMode = false,
    String? insightsAnalyzeText,
  }) {
    _pendingTab = tab;
    _pendingReportSubTab = reportSubTab;
    _pendingPapersSubTab = papersSubTab;
    if (searchPickMode) _pendingSearchPickMode = true;
    if (insightsAnalyzeText != null && insightsAnalyzeText.trim().isNotEmpty) {
      _insightsAnalyzeText = insightsAnalyzeText.trim();
    }
    notifyListeners();
  }

  int? takePendingTab() {
    final t = _pendingTab;
    _pendingTab = null;
    return t;
  }

  int? takeReportSubTab() {
    final s = _pendingReportSubTab;
    _pendingReportSubTab = null;
    return s;
  }

  int? takePapersSubTab() {
    final s = _pendingPapersSubTab;
    _pendingPapersSubTab = null;
    return s;
  }

  bool takeSearchPickMode() {
    final v = _pendingSearchPickMode;
    _pendingSearchPickMode = false;
    return v;
  }

  String? takeInsightsAnalyzeText() {
    final t = _insightsAnalyzeText;
    _insightsAnalyzeText = null;
    return t;
  }

  void setReportDraft({
    String? title,
    String? body,
    String? subhead,
    String? location,
    String? category,
  }) {
    _reportDraftTitle = title;
    _reportDraftBody = body;
    _reportDraftSubhead = subhead;
    _reportDraftLocation = location;
    _reportDraftCategory = category;
    notifyListeners();
  }

  Map<String, String?>? takeReportDraft() {
    final hasContent = (_reportDraftBody != null && _reportDraftBody!.isNotEmpty) ||
        (_reportDraftTitle != null && _reportDraftTitle!.isNotEmpty);
    if (!hasContent) return null;
    final draft = {
      'title': _reportDraftTitle,
      'body': _reportDraftBody,
      'subhead': _reportDraftSubhead,
      'location': _reportDraftLocation,
      'category': _reportDraftCategory,
    };
    _reportDraftTitle = null;
    _reportDraftBody = null;
    _reportDraftSubhead = null;
    _reportDraftLocation = null;
    _reportDraftCategory = null;
    return draft;
  }
}

class HomeShell extends StatefulWidget {
  const HomeShell({super.key});
  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  int _index = 0;
  AppStateProvider? _appState;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) context.read<UserProvider>().refreshProfile();
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final app = context.read<AppStateProvider>();
    if (!identical(_appState, app)) {
      _appState?.removeListener(_onAppState);
      _appState = app;
      app.addListener(_onAppState);
    }
  }

  @override
  void dispose() {
    _appState?.removeListener(_onAppState);
    super.dispose();
  }

  void _onAppState() {
    if (!mounted) return;
    final tab = _appState?.takePendingTab();
    if (tab != null && tab != _index) {
      setState(() => _index = tab);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Consumer<ConnectivityProvider>(
      builder: (ctx, conn, _) => Stack(
        children: [
          Scaffold(
            body: SafeArea(
              child: IndexedStack(
                index: _index,
                children: const [
                  FeedPage(),
                  SubmitPage(),
                  SearchPage(),
                  PdfPage(),
                  StatsPage(),
                  TodoPage(),
                  SettingsPage(),
                ],
              ),
            ),
            bottomNavigationBar: NavigationBar(
              selectedIndex: _index,
              onDestinationSelected: (i) => setState(() => _index = i),
              destinations: [
                NavigationDestination(icon: const Icon(Icons.public_outlined), label: AppLocalizations.of(context).t('world')),
                NavigationDestination(icon: const Icon(Icons.add_circle_outline), label: AppLocalizations.of(context).t('report')),
                NavigationDestination(icon: const Icon(Icons.search), label: AppLocalizations.of(context).t('search')),
                NavigationDestination(icon: const Icon(Icons.article_outlined), label: AppLocalizations.of(context).t('papers')),
                NavigationDestination(icon: const Icon(Icons.insights), label: AppLocalizations.of(context).t('insights')),
                NavigationDestination(icon: const Icon(Icons.checklist), label: AppLocalizations.of(context).t('todo')),
                NavigationDestination(icon: const Icon(Icons.settings_outlined), label: AppLocalizations.of(context).t('settings')),
              ],
            ),
          ),
          if (!conn.isOnline)
            Positioned(
              top: 0, left: 0, right: 0,
              child: Container(
                color: Colors.orange,
                padding: const EdgeInsets.all(8),
                child: const Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(Icons.wifi_off, color: Colors.white, size: 16),
                    SizedBox(width: 8),
                    Text('Offline', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

bool _storyMatchesCategory(Map<String, dynamic> item, String? categoryLower) {
  if (categoryLower == null || categoryLower.isEmpty) return true;
  final c = item['category']?.toString().toLowerCase() ?? '';
  return c == categoryLower;
}

/// Parses API JSON into a list of story maps. Handles several backend shapes.
List<dynamic> _parseNewsBody(dynamic decoded) {
  if (decoded is List) return decoded;
  if (decoded is! Map) return [];
  final m = decoded;
  for (final key in ['stories', 'results', 'data', 'items', 'news']) {
    final v = m[key];
    if (v is List) return v;
  }
  return [];
}

class StoryFeed {
  const StoryFeed({
    required this.items,
    required this.source,
  });

  final List<Map<String, dynamic>> items;
  /// `live` = GoDaddy API, `cache` = last good fetch, `sample` = built-in demo
  final String source;

  bool get isSample => source == 'sample';
  bool get isLive => source == 'live';
}

/// Minimum Truth Index (0–100) for a story to appear in the server PDF edition.
const int kPdfTruthMin = 70;

Widget _verticalToolButton({
  required IconData icon,
  required String tooltip,
  required VoidCallback onPressed,
  Color? color,
  bool selected = false,
}) {
  final c = color ?? const Color(0xFFCC0000);
  return Tooltip(
    message: tooltip,
    child: Material(
      color: selected ? c.withValues(alpha: 0.14) : Colors.transparent,
      child: InkWell(
        onTap: onPressed,
        child: SizedBox(
          width: 40,
          height: 40,
          child: Icon(icon, size: 19, color: selected ? c : c.withValues(alpha: selected ? 1 : 0.85)),
        ),
      ),
    ),
  );
}

Widget _verticalToolStrip({required List<Widget> children, double width = 42}) {
  return Container(
    width: width,
    decoration: BoxDecoration(
      color: const Color(0xFFCC0000).withValues(alpha: 0.05),
      borderRadius: BorderRadius.circular(10),
      border: Border.all(color: const Color(0xFFCC0000).withValues(alpha: 0.12)),
    ),
    child: Column(mainAxisSize: MainAxisSize.min, children: children),
  );
}

/// Published + pending stories for the Daily Edition preview tabs.
class EditionPreviewBundle {
  const EditionPreviewBundle({
    required this.published,
    required this.excluded,
    required this.pending,
    this.pool = const [],
  });

  /// Published stories that meet the PDF truth threshold (≥ [kPdfTruthMin]).
  final List<Map<String, dynamic>> published;
  /// Published but below PDF truth threshold — visible in feed, not in PDF.
  final List<Map<String, dynamic>> excluded;
  final List<Map<String, dynamic>> pending;
  /// All published + pending candidates for manual newspaper selection.
  final List<Map<String, dynamic>> pool;

  bool get isEmpty => published.isEmpty && excluded.isEmpty && pending.isEmpty;
}

List<Map<String, dynamic>> _sampleStories() => _mock.map((e) => Map<String, dynamic>.from(e)).toList();

void _cacheStories(List<dynamic> items) {
  try {
    Hive.box('cache').put(
      'published_news',
      items.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList(),
    );
  } catch (_) {}
}

List<Map<String, dynamic>> _cachedStories() {
  try {
    final raw = Hive.box('cache').get('published_news');
    if (raw is List) {
      return raw.map((e) => Map<String, dynamic>.from(e as Map)).toList();
    }
  } catch (_) {}
  return [];
}

List<Map<String, dynamic>> _filterCategory(List<Map<String, dynamic>> items, String? category) {
  final cat = category?.toLowerCase();
  if (cat == null || cat.isEmpty || cat == 'all') return items;
  return items.where((e) => _storyMatchesCategory(e, cat)).toList();
}

/// JWT session stored in Hive `user` box (hybrid with backend auth).
class AuthStore {
  static String? get accessToken => Hive.box('user').get('access')?.toString();

  static Map<String, String> headers() {
    final token = accessToken;
    if (token == null || token.isEmpty) return {};
    return {'Authorization': 'Bearer $token'};
  }

  static void saveSession({
    required String access,
    String? refresh,
    Map<String, dynamic>? user,
  }) {
    final b = Hive.box('user');
    b.put('access', access);
    if (refresh != null) b.put('refresh', refresh);
    if (user != null) {
      b.put('id', user['id']?.toString());
      b.put('username', user['username']);
      b.put('email', user['email']);
      final name = user['first_name']?.toString();
      b.put('name', (name != null && name.isNotEmpty) ? name : user['username']);
      final role = user['role']?.toString();
      if (role != null) b.put('role', role);
      if (user['is_staff'] == true) b.put('role', 'editor');
    }
  }

  static void clear() => Hive.box('user').clear();

  /// Wipe synced/local account data after Delete Account (privacy policy).
  static void clearAllAccountLocalData() {
    Hive.box('user').clear();
    Hive.box('todos').clear();
    Hive.box('cache').clear();
  }
}

/// Hybrid local hide when server reject/delete is unavailable (GoDaddy combined-api).
class HiddenStoriesStore {
  static const _key = 'hidden_story_keys';

  static Set<String> all() {
    try {
      final raw = Hive.box('cache').get(_key);
      if (raw is List) return raw.map((e) => e.toString()).toSet();
    } catch (_) {}
    return {};
  }

  static void hide(String key) {
    if (key.isEmpty) return;
    final next = all()..add(key);
    Hive.box('cache').put(_key, next.toList());
  }

  static void unhide(String key) {
    final next = all()..remove(key);
    Hive.box('cache').put(_key, next.toList());
  }

  static bool isHidden(Map<String, dynamic> story) => all().contains(_storyHideKey(story));

  static void clearAll() => Hive.box('cache').delete(_key);
}

String _storyHideKey(Map<String, dynamic> story) {
  final id = story['id'];
  if (id != null && '$id'.isNotEmpty && id != 0) return 'id:$id';
  final title = '${story['title'] ?? ''}'.trim().toLowerCase();
  if (title.isNotEmpty) return 'title:$title';
  final link = '${story['url'] ?? story['source'] ?? ''}'.trim().toLowerCase();
  if (link.isNotEmpty) return 'link:$link';
  return 'hash:${story.hashCode}';
}

List<Map<String, dynamic>> _filterHiddenStories(List<Map<String, dynamic>> items) =>
    items.where((s) => !HiddenStoriesStore.isHidden(s)).toList();

class Api {
  static Uri _u(String p, [Map<String, String>? q]) =>
      Uri.parse(kApiBaseUrl).replace(path: '/api$p', queryParameters: q);

  static String _err(int s, String b) {
    final trimmed = b.trim();
    if (trimmed.startsWith('{') || trimmed.startsWith('[')) {
      try {
        final d = jsonDecode(trimmed);
        if (d is Map) {
          final detail = d['detail'] ?? d['error'] ?? d['message'];
          if (detail != null) return '$detail';
          final details = d['details'];
          if (details is Map) {
            final inner = details['detail'] ?? details['credentials'] ?? details['messages'];
            if (inner != null) return '$inner';
          }
        }
      } catch (_) {}
    }
    if (trimmed.contains('<!DOCTYPE') || trimmed.contains('<html')) {
      return 'HTTP $s (server returned HTML — check API_BASE_URL)';
    }
    if (trimmed.length > 400) return trimmed.substring(0, 400);
    return trimmed.isEmpty ? 'HTTP $s' : trimmed;
  }

  static Future<http.Response> _getWithFallback(
    List<String> paths,
    Map<String, String>? q,
  ) async {
    http.Response? last;
    for (final p in paths) {
      final r = await http.get(_u(p, q));
      if (r.statusCode == 404 && p != paths.last) continue;
      last = r;
      break;
    }
    if (last == null) throw Exception('No API path matched');
    return last;
  }

  static Future<http.Response> _getWithRetry(
    List<String> paths,
    Map<String, String>? q, {
    int attempts = 3,
  }) async {
    Object? lastError;
    for (var i = 0; i < attempts; i++) {
      try {
        final r = await _getWithFallback(paths, q);
        if ((r.statusCode == 429 || r.statusCode >= 500) && i < attempts - 1) {
          await Future<void>.delayed(Duration(seconds: 2 * (i + 1)));
          continue;
        }
        return r;
      } catch (e) {
        lastError = e;
        if (i < attempts - 1) {
          await Future<void>.delayed(Duration(seconds: 2 * (i + 1)));
        }
      }
    }
    throw Exception(lastError ?? 'API request failed');
  }

  static Future<StoryFeed> _fetchPublicFeedFallback({String? category}) async {
    try {
      final r = await http.get(Uri.parse(kPublicFeedUrl));
      if (r.statusCode >= 400) return const StoryFeed(items: [], source: 'cache');
      final decoded = jsonDecode(r.body);
      final raw = decoded is Map ? (decoded['stories'] ?? decoded['results']) : decoded;
      if (raw is! List) return const StoryFeed(items: [], source: 'cache');
      final items = raw
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList();
      final fresh = _sortStoriesByDate(
        _filterCategory(_filterNewsPolicyStories(_filterHiddenStories(items)), category),
      );
      if (fresh.isEmpty) return const StoryFeed(items: [], source: 'cache');
      _cacheStories(fresh);
      return StoryFeed(items: fresh, source: 'cache');
    } catch (_) {
      return const StoryFeed(items: [], source: 'cache');
    }
  }

  static Future<http.Response> _postWithFallback(
    List<String> paths,
    Map<String, dynamic> body,
  ) async {
    http.Response? last;
    final encoded = jsonEncode(body);
    for (final p in paths) {
      final r = await http.post(
        _u(p),
        headers: {'Content-Type': 'application/json'},
        body: encoded,
      );
      if (r.statusCode == 404 && p != paths.last) continue;
      last = r;
      break;
    }
    if (last == null) throw Exception('No API path matched');
    return last;
  }

  static Map<String, String> _jsonHeaders({bool auth = false}) {
    final h = <String, String>{'Content-Type': 'application/json'};
    if (auth) h.addAll(AuthStore.headers());
    return h;
  }

  static Map<String, dynamic> _decodeObject(http.Response r) {
    if (r.statusCode >= 400) throw Exception(_err(r.statusCode, r.body));
    final decoded = jsonDecode(r.body);
    if (decoded is Map<String, dynamic>) return decoded;
    if (decoded is Map) return Map<String, dynamic>.from(decoded);
    return {'data': decoded};
  }

  static List<Map<String, dynamic>> _decodeList(dynamic decoded) {
    if (decoded is List) {
      return decoded.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
    }
    if (decoded is Map) {
      for (final key in ['results', 'stories', 'data', 'items']) {
        final v = decoded[key];
        if (v is List) {
          return v.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
        }
      }
    }
    return [];
  }

  static Map<String, dynamic> _sessionFromResponse(http.Response r) {
    final map = _decodeObject(r);
    final access = map['access'] ?? map['token'];
    if (access != null) {
      AuthStore.saveSession(
        access: access.toString(),
        refresh: map['refresh']?.toString(),
        user: map['user'] is Map ? Map<String, dynamic>.from(map['user'] as Map) : null,
      );
    }
    return map;
  }

  static Future<http.Response> _authRequest(
    String method,
    String path, {
    Map<String, dynamic>? body,
  }) async {
    final uri = _u(path);
    final headers = _jsonHeaders(auth: true);
    http.Response r;
    switch (method) {
      case 'GET':
        r = await http.get(uri, headers: headers);
      case 'POST':
        r = await http.post(uri, headers: headers, body: body != null ? jsonEncode(body) : null);
      case 'PATCH':
        r = await http.patch(uri, headers: headers, body: jsonEncode(body ?? {}));
      case 'DELETE':
        r = await http.delete(uri, headers: headers);
      default:
        throw Exception('Unsupported method $method');
    }
    return r;
  }

  static Future<StoryFeed> fetchNews({
    String? status,
    String? category,
    int limit = 100,
    int offset = 0,
  }) async {
    final mergeRss = offset == 0 && (status == null || status == 'published');
    final q = <String, String>{
      'limit': '$limit',
      'offset': '$offset',
      if (status != null) 'status': status,
      if (category != null) 'category': category,
    };
    if (status != null && status != 'published') {
      // Review queues are editor-only on the server — never fall back to cached published stories.
      final r = await http.get(_u('/v1/news/', q), headers: AuthStore.headers());
      if (r.statusCode == 401) {
        AuthStore.clear();
        throw Exception('Session expired — sign in again to review stories');
      }
      if (r.statusCode >= 400) throw Exception(_err(r.statusCode, r.body));
      final items = _parseNewsBody(jsonDecode(r.body))
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .where((s) => s['status']?.toString().toLowerCase() == status)
          .toList();
      return StoryFeed(items: _sortStoriesByDate(items), source: 'live');
    }
    try {
      final r = await _getWithRetry(['/v1/news/', '/news'], q);
      if (r.statusCode >= 400) throw Exception(_err(r.statusCode, r.body));
      final raw = jsonDecode(r.body);
      final parsed = _sortStoriesByDate(
        _parseNewsBody(raw)
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList(),
      );
      if (parsed.isNotEmpty) {
        final visible = _sortStoriesByDate(_filterNewsPolicyStories(_filterHiddenStories(parsed)));
        final scoped = _filterCategory(visible, category);
        if (scoped.isNotEmpty) {
          _cacheStories(visible);
          final merged = mergeRss ? await _fillCategoryWithRssIfNeeded(scoped, category) : scoped;
          return StoryFeed(items: merged, source: 'live');
        }
      }
      if (mergeRss) {
        final rssOnly = await _rssHeadlinesForCategory(category);
        if (rssOnly.isNotEmpty) {
          return StoryFeed(
            items: _sortStoriesByDate(
              _filterCategory(_filterNewsPolicyStories(_filterHiddenStories(rssOnly)), category),
            ),
            source: 'live',
          );
        }
      }
      final cached = _sortStoriesByDate(_filterCategory(
        _filterNewsPolicyStories(_filterHiddenStories(_cachedStories())),
        category,
      ));
      if (cached.isNotEmpty) {
        final merged = mergeRss ? await _fillCategoryWithRssIfNeeded(cached, category) : cached;
        return StoryFeed(items: merged, source: 'cache');
      }
      final fallback = await _fetchPublicFeedFallback(category: category);
      if (fallback.items.isNotEmpty) return fallback;
      if (mergeRss) {
        final rssOnly = await _rssHeadlinesForCategory(category);
        if (rssOnly.isNotEmpty) {
          return StoryFeed(
            items: _sortStoriesByDate(_filterNewsPolicyStories(_filterHiddenStories(rssOnly))),
            source: 'live',
          );
        }
      }
      if (kReleaseMode) {
        return const StoryFeed(items: [], source: 'live');
      }
      return StoryFeed(
        items: _filterCategory(_filterHiddenStories(_sampleStories()), category),
        source: 'sample',
      );
    } catch (_) {
      if (mergeRss) {
        try {
          final rssOnly = await _rssHeadlinesForCategory(category);
          if (rssOnly.isNotEmpty) {
            return StoryFeed(
              items: _sortStoriesByDate(
                _filterCategory(_filterNewsPolicyStories(_filterHiddenStories(rssOnly)), category),
              ),
              source: 'live',
            );
          }
        } catch (_) {}
      }
      final cached = _sortStoriesByDate(_filterCategory(
        _filterNewsPolicyStories(_filterHiddenStories(_cachedStories())),
        category,
      ));
      if (cached.isNotEmpty) {
        return StoryFeed(items: cached, source: 'cache');
      }
      final fallback = await _fetchPublicFeedFallback(category: category);
      if (fallback.items.isNotEmpty) return fallback;
      if (kReleaseMode) {
        return const StoryFeed(items: [], source: 'live');
      }
      return StoryFeed(
        items: _filterCategory(_filterHiddenStories(_sampleStories()), category),
        source: 'sample',
      );
    }
  }

  static const _rssCacheTtl = Duration(minutes: 20);

  static String _rssCacheKeyFor(String? category) {
    final cat = category?.toLowerCase();
    if (cat == null || cat.isEmpty || cat == 'all') return 'rss_story_feed_all';
    return 'rss_story_feed_$cat';
  }

  static String _rssCacheAtKeyFor(String? category) => '${_rssCacheKeyFor(category)}_at';

  static String _normStoryTitle(String? title) =>
      (title ?? '').trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');

  /// Free RSS sources when the citizen API has no fresh stories for a chip.
  static List<String> _rssKeysForCategory(String? category) {
    final cat = category?.toLowerCase();
    if (cat == null || cat.isEmpty || cat == 'all') {
      return ['bbc', 'npr', 'guardian', 'guardian_science', 'bbc_health', 'guardian_sport', 'guardian_culture'];
    }
    switch (cat) {
      case 'world':
        return ['bbc', 'npr', 'guardian', 'aljazeera', 'dw'];
      case 'politics':
        return ['guardian_politics', 'bbc_politics'];
      case 'business':
        return ['bbc_business', 'guardian_business', 'reuters'];
      case 'tech':
        return ['techcrunch', 'hackernews'];
      case 'science':
        return ['guardian_science', 'bbc_science'];
      case 'health':
        return ['bbc_health', 'npr_health'];
      case 'sports':
        return ['guardian_sport', 'espn_top'];
      case 'entertainment':
        return ['guardian_culture'];
      case 'local':
        return [];
      default:
        return [];
    }
  }

  static Future<List<Map<String, dynamic>>> _rssHeadlinesForCategory(String? category) async {
    final keys = _rssKeysForCategory(category);
    if (keys.isEmpty) return [];
    final box = Hive.box('cache');
    final cacheKey = _rssCacheKeyFor(category);
    final cacheAtKey = _rssCacheAtKeyFor(category);
    final cachedAt = DateTime.tryParse(box.get(cacheAtKey)?.toString() ?? '');
    if (cachedAt != null && DateTime.now().difference(cachedAt) < _rssCacheTtl) {
      final raw = box.get(cacheKey);
      if (raw is List) {
        final all = raw
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList();
        if (all.isNotEmpty) return _filterCategory(all, category);
      }
    }
    final items = await NewsContentFetcher.fetchRssStoryItems(sourceKeys: keys, perFeed: 5);
    if (items.isNotEmpty) {
      box.put(cacheKey, items);
      box.put(cacheAtKey, DateTime.now().toIso8601String());
    }
    return _filterCategory(items, category);
  }

  /// If a category chip has no fresh API stories, fill from free RSS (not for Local).
  static Future<List<Map<String, dynamic>>> _fillCategoryWithRssIfNeeded(
    List<Map<String, dynamic>> citizen,
    String? category,
  ) async {
    final cat = category?.toLowerCase();
    if (cat == 'local') return citizen;
    final needFill = citizen.isEmpty ||
        (cat != null &&
            cat.isNotEmpty &&
            cat != 'all' &&
            !citizen.any((s) => (s['category']?.toString().toLowerCase() ?? '') == cat));
    if (!needFill && cat != null && cat.isNotEmpty && cat != 'all') {
      return citizen;
    }
    if (citizen.isNotEmpty && (cat == null || cat.isEmpty || cat == 'all')) {
      // All tab already has Local — still top up with topic RSS so other chips aren't empty-only.
      final rss = await _rssHeadlinesForCategory(null);
      return _mergeStoryLists(citizen, rss);
    }
    if (citizen.isEmpty) {
      final rss = await _rssHeadlinesForCategory(category);
      return _sortStoriesByDate(_filterNewsPolicyStories(rss));
    }
    return citizen;
  }

  static List<Map<String, dynamic>> _mergeStoryLists(
    List<Map<String, dynamic>> primary,
    List<Map<String, dynamic>> extra,
  ) {
    final seen = primary
        .map((s) => _normStoryTitle(s['title']?.toString()))
        .where((t) => t.isNotEmpty)
        .toSet();
    final out = List<Map<String, dynamic>>.from(primary);
    for (final s in extra) {
      final t = _normStoryTitle(s['title']?.toString());
      if (t.isEmpty || seen.contains(t)) continue;
      seen.add(t);
      out.add(s);
    }
    return _sortStoriesByDate(_filterNewsPolicyStories(out));
  }

  /// AI Truth Index for arbitrary text (RSS review, Insights handoff).
  static Future<Map<String, dynamic>> analyzeText({
    required String title,
    String body = '',
  }) async {
    final r = await _postWithFallback(
      ['/v1/analyze/', '/analyze/'],
      {'title': title, 'body': body.isEmpty ? title : body},
    );
    if (r.statusCode >= 400) throw Exception(_err(r.statusCode, r.body));
    final decoded = jsonDecode(r.body);
    if (decoded is! Map) throw Exception('Invalid analyze response');
    return Map<String, dynamic>.from(decoded);
  }

  /// Full discover pool: published + pending from the citizen API (Hive cache fallback).
  static Future<StoryFeed> fetchDiscoverFeed({
    int publishedLimit = 200,
    int pendingLimit = 50,
  }) async {
    final published = await fetchNews(status: 'published', limit: publishedLimit);
    final pending = await fetchNews(status: 'pending', limit: pendingLimit);
    final byId = <String, Map<String, dynamic>>{};
    for (final s in [...published.items, ...pending.items]) {
      final id = s['id']?.toString();
      if (id != null && id.isNotEmpty) {
        byId[id] = s;
      } else {
        byId['${s['title']}_${s.hashCode}'] = s;
      }
    }
    final merged = _sortStoriesByDate(byId.values.toList());
    if (merged.isEmpty) {
      return published.items.isEmpty ? pending : published;
    }
    final source = published.source == 'live' || pending.source == 'live'
        ? 'live'
        : (published.source == 'cache' || pending.source == 'cache' ? 'cache' : published.source);
    return StoryFeed(items: merged, source: source);
  }

  static Future<StoryFeed> search(String q) async {
    try {
      final r = await _getWithFallback(['/v1/search/', '/search'], {'q': q});
      if (r.statusCode >= 400) throw Exception(_err(r.statusCode, r.body));
      final decoded = jsonDecode(r.body);
      final raw = decoded is List ? decoded : _parseNewsBody(decoded);
      final items = raw
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList();
      if (items.isNotEmpty) {
        return StoryFeed(items: _filterNewsPolicyStories(_filterHiddenStories(items)), source: 'live');
      }
    } catch (_) {}
    if (kReleaseMode) {
      return const StoryFeed(items: [], source: 'live');
    }
    final sample = _filterHiddenStories(_sampleStories())
        .where((i) => i['title'].toString().toLowerCase().contains(q.toLowerCase()))
        .toList();
    return StoryFeed(items: sample, source: 'sample');
  }

  static Future<Map<String, dynamic>> submit(Map<String, dynamic> b) async {
    final encoded = jsonEncode(b);
    http.Response? last;
    for (final p in ['/v1/submit/', '/submit']) {
      final token = AuthStore.accessToken;
      var headers = _jsonHeaders(auth: token != null && token.isNotEmpty);
      var r = await http.post(_u(p), headers: headers, body: encoded);
      if (r.statusCode == 401 && token != null) {
        headers = _jsonHeaders(auth: false);
        r = await http.post(_u(p), headers: headers, body: encoded);
      }
      if (r.statusCode == 404 && p != '/submit') continue;
      last = r;
      break;
    }
    if (last == null) throw Exception('No API path matched');
    if (last.statusCode >= 400) throw Exception(_err(last.statusCode, last.body));
    final decoded = jsonDecode(last.body);
    Map<String, dynamic> result;
    if (decoded is Map<String, dynamic>) {
      result = decoded;
    } else if (decoded is Map) {
      result = Map<String, dynamic>.from(decoded);
    } else {
      result = {'message': 'Submitted'};
    }
    return result;
  }

  /// Upload a photo / audio / video file; with [transcribe] the server also returns a Whisper transcript.
  static Future<Map<String, dynamic>> uploadMedia({
    required String path,
    required String name,
    bool transcribe = false,
    String? language,
  }) async {
    final bytes = await XFile(path).readAsBytes();
    final req = http.MultipartRequest('POST', _u(transcribe ? '/v1/media/transcribe/' : '/v1/media/upload/'))
      ..headers.addAll(AuthStore.headers())
      ..files.add(http.MultipartFile.fromBytes('file', bytes, filename: name));
    if (language != null) req.fields['language'] = language;
    final streamed = await req.send().timeout(const Duration(minutes: 4));
    return _decodeObject(await http.Response.fromStream(streamed));
  }

  static Future<Map<String, dynamic>> _aiPost(String path, Map<String, dynamic> body) async {
    if (AuthStore.accessToken == null) {
      throw Exception('Sign in (World → profile) to use smart AI tools');
    }
    final r = await http
        .post(_u(path), headers: _jsonHeaders(auth: true), body: jsonEncode(body))
        .timeout(const Duration(minutes: 3));
    if (r.statusCode == 401) throw Exception('Session expired — sign in again to use AI tools');
    return _decodeObject(r);
  }

  /// `{lang: {title, subhead, body}}` for up to 5 target languages.
  static Future<Map<String, Map<String, String>>> translateStory({
    required String title,
    String subhead = '',
    required String body,
    required String sourceLanguage,
    required List<String> targets,
  }) async {
    final map = await _aiPost('/v1/translate/', {
      'title': title,
      'subhead': subhead,
      'body': body,
      'source_language': sourceLanguage,
      'target_languages': targets.take(5).toList(),
    });
    final raw = map['translations'];
    final out = <String, Map<String, String>>{};
    if (raw is Map) {
      raw.forEach((lang, fields) {
        if (fields is Map) {
          out['$lang'] = fields.map((k, v) => MapEntry('$k', '$v'));
        }
      });
    }
    return out;
  }

  /// action: headline | summary | proofread | blog | tags | social | expand
  static Future<Map<String, dynamic>> writingAssist({
    required String action,
    required String title,
    required String body,
    required String language,
  }) =>
      _aiPost('/v1/assist/', {'action': action, 'title': title, 'body': body, 'language': language});

  static Future<PdfGenerationResult> generatePdf() async {
    final r = await _getWithFallback(['/v1/generate-pdf/', '/generate-pdf'], null);
    if (r.statusCode >= 400) throw Exception(_err(r.statusCode, r.body));
    final ct = r.headers['content-type'] ?? '';
    final isPdf = ct.contains('pdf') ||
        (r.bodyBytes.length >= 4 &&
            r.bodyBytes[0] == 0x25 &&
            r.bodyBytes[1] == 0x50 &&
            r.bodyBytes[2] == 0x44 &&
            r.bodyBytes[3] == 0x46);
    if (isPdf) {
      return PdfGenerationResult(
        message: 'PDF ready (${r.bodyBytes.length} bytes)',
        bytes: r.bodyBytes,
      );
    }
    final decoded = jsonDecode(r.body);
    if (decoded is Map) {
      final m = Map<String, dynamic>.from(decoded);
      final url = m['pdf_url']?.toString();
      return PdfGenerationResult(
        message: m['message']?.toString() ?? 'PDF generated',
        pdfUrl: url != null ? _absoluteMediaUrl(url) : null,
        storiesCount: m['stories_count'] is int ? m['stories_count'] as int : int.tryParse('${m['stories_count']}'),
      );
    }
    return const PdfGenerationResult(message: 'Generated');
  }

  static String _absoluteMediaUrl(String path) {
    if (path.startsWith('http://') || path.startsWith('https://')) return path;
    final base = Uri.parse(kApiBaseUrl);
    final port = base.hasPort ? ':${base.port}' : '';
    return '${base.scheme}://${base.host}$port$path';
  }

  /// Stories that match backend PDF rules: published + truth index threshold.
  static Future<List<Map<String, dynamic>>> fetchEditionStories() async {
    final bundle = await fetchEditionPreviewBundle();
    return bundle.published;
  }

  static Future<EditionPreviewBundle> fetchEditionPreviewBundle() async {
    final publishedFeed = await fetchNews(status: 'published', limit: 100);
    StoryFeed pendingFeed;
    try {
      pendingFeed = await fetchNews(status: 'pending', limit: 50);
    } catch (_) {
      pendingFeed = const StoryFeed(items: [], source: 'live');
    }
    final allPublished = _filterNewsPolicyStories(_filterHiddenStories(_publishedStories(publishedFeed.items)));
    final pendingList = _filterNewsPolicyStories(_filterHiddenStories(pendingFeed.items
          .where((s) => s['status']?.toString().toLowerCase() == 'pending')
          .toList()));
    final poolById = <int, Map<String, dynamic>>{};
    for (final s in [...allPublished, ...pendingList]) {
      final id = int.tryParse('${s['id']}');
      if (id != null) poolById[id] = s;
    }
    return EditionPreviewBundle(
      published: allPublished.where((s) => _pdfEditionQualifies(s['truth_index'])).toList(),
      excluded: allPublished.where((s) => !_pdfEditionQualifies(s['truth_index'])).toList(),
      pending: pendingList,
      pool: poolById.values.toList(),
    );
  }

  static Future<Map<String, dynamic>> register(
    String username,
    String email,
    String password,
  ) async {
    final r = await _postWithFallback(['/v1/auth/register/', '/auth/register/'], {
      'username': username,
      'email': email,
      'password': password,
    });
    return _sessionFromResponse(r);
  }

  static Future<Map<String, dynamic>> login(String username, String password) async {
    final r = await _postWithFallback(['/v1/auth/login/', '/auth/login/'], {
      'username': username,
      'password': password,
    });
    return _sessionFromResponse(r);
  }

  static Future<void> logout() async {
    if (AuthStore.accessToken != null) {
      try {
        await _authRequest('POST', '/v1/auth/logout/', body: {});
      } catch (_) {}
    }
    AuthStore.clear();
  }

  static Future<Map<String, dynamic>> fetchMe() async {
    final r = await _authRequest('GET', '/v1/users/me/');
    return _decodeObject(r);
  }

  static Future<void> deleteAccount() async {
    final r = await _authRequest('DELETE', '/v1/users/me/');
    if (r.statusCode >= 400) throw Exception(_err(r.statusCode, r.body));
    AuthStore.clearAllAccountLocalData();
  }

  static Future<StoryFeed> fetchMySubmissions() async {
    final token = AuthStore.accessToken;
    if (token == null || token.isEmpty) {
      return const StoryFeed(items: [], source: 'sample');
    }
    try {
      final r = await _authRequest('GET', '/v1/news/my/');
      if (r.statusCode == 401 || r.statusCode == 403) {
        AuthStore.clear();
        return const StoryFeed(items: [], source: 'cache');
      }
      if (r.statusCode >= 400) {
        return const StoryFeed(items: [], source: 'cache');
      }
      final decoded = jsonDecode(r.body);
      final items = _decodeList(decoded);
      return StoryFeed(items: items, source: 'live');
    } catch (_) {
      return const StoryFeed(items: [], source: 'cache');
    }
  }

  static Future<List<Map<String, dynamic>>> fetchTasks() async {
    final r = await _authRequest('GET', '/v1/tasks/');
    if (r.statusCode >= 400) throw Exception(_err(r.statusCode, r.body));
    final decoded = jsonDecode(r.body);
    return _decodeList(decoded);
  }

  static Future<Map<String, dynamic>> createTask({
    required String title,
    required String clientUuid,
    String? content,
    String taskType = 'release',
  }) async {
    final r = await _authRequest('POST', '/v1/tasks/', body: {
      'title': title,
      'client_uuid': clientUuid,
      if (content != null) 'content': content,
      'task_type': taskType,
    });
    return _decodeObject(r);
  }

  static Future<Map<String, dynamic>> patchTask(
    String serverId, {
    bool? completed,
    String? title,
    String? content,
  }) async {
    final body = <String, dynamic>{};
    if (completed != null) body['completed'] = completed;
    if (title != null) body['title'] = title;
    if (content != null) body['content'] = content;
    final r = await _authRequest('PATCH', '/v1/tasks/$serverId/', body: body);
    return _decodeObject(r);
  }

  static Future<void> deleteTask(String serverId) async {
    final r = await _authRequest('DELETE', '/v1/tasks/$serverId/');
    if (r.statusCode >= 400) throw Exception(_err(r.statusCode, r.body));
  }

  static Future<Map<String, dynamic>> fetchStory(String id) async {
    final r = await _getWithFallback(['/v1/stories/$id/', '/stories/$id'], null);
    return _decodeObject(r);
  }

  /// Hybrid sync: list cloud rows (match local via client_uuid after create).
  static Future<List<Map<String, dynamic>>> fetchProjects() async {
    final r = await _authRequest('GET', '/v1/projects/');
    if (r.statusCode >= 400) throw Exception(_err(r.statusCode, r.body));
    return _decodeList(jsonDecode(r.body));
  }

  /// POST create — send client_uuid; save returned id for later PATCH/DELETE/GET.
  static Future<Map<String, dynamic>> createProject({
    required String clientUuid,
    required String name,
    String description = '',
    String location = '',
  }) async {
    final r = await _authRequest('POST', '/v1/projects/create/', body: {
      'client_uuid': clientUuid,
      'name': name,
      'description': description,
      'location': location,
    });
    return _decodeObject(r);
  }

  /// Full cloud payload when opening a project.
  static Future<Map<String, dynamic>> fetchProjectFull(String serverId) async {
    final r = await _authRequest('GET', '/v1/projects/$serverId/');
    return _decodeObject(r);
  }

  static Future<Map<String, dynamic>> patchProject(
    String serverId, {
    required Map<String, dynamic> body,
  }) async {
    final r = await _authRequest('PATCH', '/v1/projects/$serverId/', body: body);
    return _decodeObject(r);
  }

  static Future<void> deleteProject(String serverId) async {
    final r = await _authRequest('DELETE', '/v1/projects/$serverId/');
    if (r.statusCode >= 400) throw Exception(_err(r.statusCode, r.body));
  }

  static Future<Map<String, dynamic>> checkHealth() async {
    try {
      final r = await _getWithFallback(['/v1/health/', '/health'], null);
      if (r.statusCode == 429) {
        final msg = _err(r.statusCode, r.body);
        return {
          'status': 'throttled',
          'message': msg,
          'http_code': 429,
        };
      }
      if (r.statusCode >= 400) {
        return {
          'status': 'error',
          'message': _err(r.statusCode, r.body),
          'http_code': r.statusCode,
        };
      }
      return _decodeObject(r);
    } catch (e) {
      return {'status': 'error', 'message': '$e'};
    }
  }

  static Future<Map<String, dynamic>> fetchUserSettings() async {
    final r = await _authRequest('GET', '/v1/users/me/settings/');
    if (r.statusCode == 404) return {};
    return _decodeObject(r);
  }

  static Future<Map<String, dynamic>> patchUserSettings(Map<String, dynamic> body) async {
    final r = await _authRequest('PATCH', '/v1/users/me/settings/', body: body);
    if (r.statusCode == 404) return body;
    return _decodeObject(r);
  }

  /// Editor: pending submissions awaiting approval.
  static Future<StoryFeed> fetchPendingStories({int limit = 50}) =>
      fetchNews(status: 'pending', limit: limit);

  /// Editor: publish or reject a story (`status`: published | rejected).
  static String? _storyStatusFromResponse(Map<String, dynamic> map) {
    final direct = map['status']?.toString();
    if (direct != null && direct.isNotEmpty) return direct;
    final data = map['data'];
    if (data is Map) return data['status']?.toString();
    return null;
  }

  /// Editor / author moderation: PATCH the status (never DELETE), then the legacy approve endpoint.
  static Future<Map<String, dynamic>> moderateStory(
    dynamic storyId, {
    required String status,
  }) async {
    final id = storyId is int ? storyId : int.tryParse(storyId.toString());
    if (id == null) throw Exception('Invalid story id');
    if (AuthStore.accessToken == null) {
      throw Exception('Sign in as an editor to publish or reject stories');
    }
    final patch = await http.patch(
      _u('/v1/stories/$id/'),
      headers: _jsonHeaders(auth: true),
      body: jsonEncode({'status': status}),
    );
    if (patch.statusCode == 401) throw Exception('Session expired — sign in again');
    if (patch.statusCode == 403) {
      throw Exception(status == 'published'
          ? 'Only editors can publish stories'
          : 'Only editors or the story author can remove this story');
    }
    if (patch.statusCode != 404 && patch.statusCode != 405) {
      final map = _decodeObject(patch);
      final actual = _storyStatusFromResponse(map)?.toLowerCase();
      if (actual != null && actual != status.toLowerCase()) {
        throw Exception('Server kept status "$actual" (expected $status)');
      }
      return map;
    }
    final r = await http.post(
      _u('/v1/approve/'),
      headers: _jsonHeaders(auth: true),
      body: jsonEncode({'id': id, 'status': status}),
    );
    return _decodeObject(r);
  }

  static Future<Map<String, dynamic>> deleteOrRejectStory(
    dynamic storyId, {
    String status = 'rejected',
  }) =>
      moderateStory(storyId, status: status);
}

class PdfGenerationResult {
  const PdfGenerationResult({
    required this.message,
    this.bytes,
    this.pdfUrl,
    this.storiesCount,
  });

  final String message;
  final List<int>? bytes;
  final String? pdfUrl;
  final int? storiesCount;

  bool get hasFile => bytes != null && bytes!.isNotEmpty;
  bool get hasUrl => pdfUrl != null && pdfUrl!.isNotEmpty;
}

bool _pdfEditionQualifies(dynamic raw) {
  final ti = _truth(raw);
  if (ti == null) return false;
  return ti >= kPdfTruthMin;
}

List<Map<String, dynamic>> _publishedStories(List<Map<String, dynamic>> items) {
  return items.where((s) {
    final status = s['status']?.toString().toLowerCase();
    return status == null || status.isEmpty || status == 'published';
  }).toList();
}

DateTime? _storyPublishedAt(Map<String, dynamic> story) {
  for (final key in ['published_at', 'created_at', 'updated_at']) {
    final raw = story[key]?.toString();
    if (raw != null && raw.isNotEmpty) {
      final dt = DateTime.tryParse(raw);
      if (dt != null) return dt.toLocal();
    }
  }
  return null;
}

String _formatStoryDate(DateTime? dt) {
  if (dt == null) return 'Date not verified';
  const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
  final h = dt.hour.toString().padLeft(2, '0');
  final m = dt.minute.toString().padLeft(2, '0');
  return '${months[dt.month - 1]} ${dt.day}, ${dt.year} · $h:$m';
}

bool _storyIsExternal(Map<String, dynamic> story) {
  if (story['is_external'] == true) return true;
  final src = story['source']?.toString() ?? '';
  return src.startsWith('rss:');
}

String _storyDisplayTitle(Map<String, dynamic> story) {
  final title = story['title']?.toString().trim() ?? '';
  if (title.isNotEmpty &&
      title.toLowerCase() != 'untitled' &&
      title.toLowerCase() != 'submit fallback') {
    return title;
  }
  final body = (story['summary'] ?? story['body'] ?? '').toString().trim();
  if (body.isEmpty) return title.isNotEmpty ? title : 'Untitled local report';
  final first = body.split(RegExp(r'[\n.!?]')).map((s) => s.trim()).firstWhere(
        (s) => s.length >= 8,
        orElse: () => body,
      );
  if (first.length > 100) return '${first.substring(0, 97)}…';
  return first.isEmpty ? 'Untitled local report' : first;
}

String _storyPublisher(Map<String, dynamic> story) {
  final author = story['author']?.toString().trim();
  if (author != null && author.isNotEmpty) return author;

  final title = story['title']?.toString() ?? '';
  if (title.contains(' - ')) {
    final publisher = title.split(' - ').last.trim();
    if (publisher.isNotEmpty) return publisher;
  }

  final source = story['source']?.toString() ?? '';
  if (source.contains('rss:')) {
    final key = source.replaceFirst('rss:', '').replaceAll('-', ' ');
    return key
        .split(' ')
        .where((w) => w.isNotEmpty)
        .map((w) => '${w[0].toUpperCase()}${w.substring(1)}')
        .join(' ');
  }
  if (source.contains('citizen_app') || source.contains('user')) {
    return '$kPublisherName Citizen Reporter';
  }
  if (source.isNotEmpty && !source.contains('endpoint_test') && !source.contains('test')) {
    return source;
  }
  return kPublisherName;
}

String? _storyOriginalUrl(Map<String, dynamic> story) {
  final link = story['link']?.toString();
  if (link != null && link.startsWith('http')) return link;
  final external = story['external_url']?.toString();
  if (external != null && external.startsWith('http')) return external;
  final direct = story['url']?.toString();
  if (direct != null && direct.startsWith('http')) return direct;
  final media = story['media_urls'];
  if (media is List) {
    for (final m in media) {
      final u = m?.toString() ?? '';
      if (u.startsWith('http')) return u;
    }
  }
  return null;
}

bool _storyIsFresh(Map<String, dynamic> story) {
  final dt = _storyPublishedAt(story);
  if (dt == null) return !kReleaseMode;
  return DateTime.now().difference(dt) <= kMaxNewsStoryAge;
}

List<Map<String, dynamic>> _filterNewsPolicyStories(List<Map<String, dynamic>> items) {
  if (!kReleaseMode) return items;
  return items.where(_storyIsFresh).toList();
}

List<Map<String, dynamic>> _sortStoriesByDate(List<Map<String, dynamic>> items) {
  final copy = List<Map<String, dynamic>>.from(items);
  copy.sort((a, b) {
    final da = _storyPublishedAt(a);
    final db = _storyPublishedAt(b);
    if (da == null && db == null) return 0;
    if (da == null) return 1;
    if (db == null) return -1;
    return db.compareTo(da);
  });
  return copy;
}

Widget _newsFreshnessBanner() {
  return Container(
    width: double.infinity,
    margin: const EdgeInsets.fromLTRB(16, 8, 16, 0),
    padding: const EdgeInsets.all(10),
    decoration: BoxDecoration(
      color: Colors.green.withValues(alpha: 0.08),
      borderRadius: BorderRadius.circular(8),
      border: Border.all(color: Colors.green.withValues(alpha: 0.25)),
    ),
    child: const Text(
      'Live · citizen API + free RSS when a category has no fresh stories · last 30 days',
      style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: Colors.green),
    ),
  );
}

Widget _emptyNewsFeed(BuildContext context, {String? source}) {
  return ListView(
    physics: const AlwaysScrollableScrollPhysics(),
    children: [
      SizedBox(height: MediaQuery.sizeOf(context).height * 0.12),
      Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          children: [
            Icon(Icons.newspaper_outlined, size: 56, color: Colors.grey[400]),
            const SizedBox(height: 16),
            const Text(
              'No recent published stories',
              textAlign: TextAlign.center,
              style: TextStyle(fontWeight: FontWeight.bold, fontSize: 17),
            ),
            const SizedBox(height: 10),
            Text(
              source == 'cache'
                  ? 'Cached stories are older than 30 days or unavailable. Pull down to refresh from the live API.'
                  : 'Editors publish community reports and RSS headlines daily. Pull to refresh or report news from your area.',
              textAlign: TextAlign.center,
              style: TextStyle(color: Colors.grey[600], height: 1.4),
            ),
            const SizedBox(height: 20),
            FilledButton.icon(
              onPressed: () => context.read<AppStateProvider>().goToTab(1, reportSubTab: 0),
              icon: const Icon(Icons.edit_note),
              label: const Text('Report local news'),
            ),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const ContactPage())),
              icon: const Icon(Icons.mail_outline),
              label: Text('Contact $kContactEmail'),
            ),
          ],
        ),
      ),
    ],
  );
}

class ContactPage extends StatelessWidget {
  const ContactPage({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Row(
          children: [
            Icon(Icons.contact_mail, color: Color(0xFFCC0000), size: 22),
            SizedBox(width: 8),
            Text('Contact & Publisher', style: TextStyle(fontWeight: FontWeight.bold)),
          ],
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('Publisher', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
                  const SizedBox(height: 8),
                  Text(kPublisherName, style: const TextStyle(fontSize: 15)),
                  const SizedBox(height: 4),
                  Text(
                    'Community news platform aggregating citizen reports and licensed RSS headlines. '
                    'Each article shows its original publisher and publication date.',
                    style: TextStyle(color: Colors.grey[700], height: 1.4),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          Card(
            child: Column(
              children: [
                ListTile(
                  leading: const Icon(Icons.email_outlined, color: Color(0xFFCC0000)),
                  title: const Text('Email support'),
                  subtitle: Text(kContactEmail),
                  onTap: () => _openExternalUrl('mailto:$kContactEmail'),
                ),
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(Icons.language),
                  title: const Text('Support website'),
                  subtitle: Text(kSupportUrl),
                  onTap: () => _openExternalUrl(kSupportUrl),
                ),
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(Icons.privacy_tip_outlined),
                  title: const Text('Privacy policy'),
                  onTap: () => _openExternalUrl(kPrivacyUrl),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          const Text(
            'For news corrections, takedown requests, or editorial questions, email us with the article title and publisher shown on the story detail screen.',
            style: TextStyle(fontSize: 13, height: 1.4),
          ),
        ],
      ),
    );
  }
}

Future<File?> _savePdfBytes(List<int> bytes) async {
  final dir = await getApplicationDocumentsDirectory();
  final file = File('${dir.path}/local_news_breaker_edition.pdf');
  await file.writeAsBytes(bytes, flush: true);
  return file;
}

Future<PdfGenerationResult> _generateLocalEditionPdf(String html, int storyCount) async {
  try {
    // ignore: deprecated_member_use
    final bytes = await Printing.convertHtml(
      format: PdfPageFormat.letter,
      html: html,
    );
    if (bytes.isEmpty) throw Exception('Empty PDF');
    return PdfGenerationResult(
      message: 'Newspaper PDF ready ($storyCount ${storyCount == 1 ? 'story' : 'stories'})',
      bytes: bytes,
      storiesCount: storyCount,
    );
  } catch (e) {
    final server = await Api.generatePdf();
    return PdfGenerationResult(
      message: '${server.message} (local layout failed: $e)',
      bytes: server.bytes,
      pdfUrl: server.pdfUrl,
      storiesCount: server.storiesCount ?? storyCount,
    );
  }
}

Future<void> _openPdfResult(BuildContext context, PdfGenerationResult result) async {
  final messenger = ScaffoldMessenger.of(context);
  Uint8List? bytes;
  if (result.hasFile) {
    bytes = Uint8List.fromList(result.bytes!);
  } else if (result.hasUrl) {
    try {
      final r = await http.get(Uri.parse(result.pdfUrl!));
      if (r.statusCode < 400) bytes = r.bodyBytes;
    } catch (_) {}
  }
  if (bytes == null || bytes.isEmpty) {
    messenger.showSnackBar(const SnackBar(content: Text('No PDF file to open — check API response')));
    return;
  }
  if (!context.mounted) return;
  await Navigator.push(
    context,
    MaterialPageRoute(
      builder: (_) => InAppPdfViewerPage(bytes: bytes!, title: 'Daily Edition PDF'),
    ),
  );
}

class InAppPdfViewerPage extends StatelessWidget {
  const InAppPdfViewerPage({super.key, required this.bytes, required this.title});
  final Uint8List bytes;
  final String title;

  Future<void> _share(BuildContext anchorContext) async {
    final origin = _shareOriginFor(anchorContext);
    final file = await _savePdfBytes(bytes);
    if (file == null) return;
    await Share.shareXFiles(
      [XFile(file.path)],
      text: 'LocalNewsBreaker daily edition',
      sharePositionOrigin: origin,
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(title),
      actions: [
        Builder(
          builder: (btnContext) => IconButton(
            icon: const Icon(Icons.share),
            tooltip: 'Share PDF',
            onPressed: () => _share(btnContext),
          ),
        ),
      ],
    ),
    body: PdfPreview(
      maxPageWidth: 700,
      canChangePageFormat: true,
      canChangeOrientation: true,
      allowPrinting: true,
      allowSharing: true,
      pdfFileName: 'local_news_breaker_edition.pdf',
      build: (_) async => bytes,
    ),
  );
}

final List<Map<String, dynamic>> _mock = [
  {'id': 1, 'title': 'Breaking: Climate Summit Reaches Historic Deal', 'summary': 'World leaders sign new climate accord with binding targets.', 'body': 'Historic agreement reached by 195 countries...', 'location': 'Geneva', 'category': 'world', 'truth_index': 0.92, 'truth_rationale': 'Verified from multiple sources', 'media_urls': [], 'source': 'citizen_app', 'created_at': DateTime.now().subtract(const Duration(hours: 2)).toIso8601String()},
  {'id': 2, 'title': 'Tech Giant Unveils Revolutionary AI Assistant', 'summary': 'New AI promises to transform daily productivity.', 'body': 'Major breakthrough in artificial intelligence...', 'location': 'San Francisco', 'category': 'tech', 'truth_index': 0.88, 'truth_rationale': 'Confirmed at product event', 'media_urls': [], 'source': 'citizen_app', 'created_at': DateTime.now().subtract(const Duration(hours: 5)).toIso8601String()},
  {'id': 3, 'title': 'Stock Markets Rally on Economic Data', 'summary': 'S&P 500 reaches all-time high.', 'body': 'Positive jobs report drives market gains...', 'location': 'New York', 'category': 'business', 'truth_index': 0.95, 'truth_rationale': 'Verified market data', 'media_urls': [], 'source': 'citizen_app', 'created_at': DateTime.now().subtract(const Duration(hours: 8)).toIso8601String()},
  {'id': 4, 'title': 'Earthquake Strikes Japan', 'summary': '6.2 magnitude quake, tsunami warning.', 'body': 'Emergency services responding...', 'location': 'Tokyo', 'category': 'world', 'truth_index': 0.78, 'truth_rationale': 'Seismic data confirmed', 'media_urls': [], 'source': 'citizen_app', 'created_at': DateTime.now().subtract(const Duration(hours: 1)).toIso8601String()},
  {'id': 5, 'title': 'Championship Final Set for Sunday', 'summary': 'Two teams to face off in final.', 'body': 'Exciting matchup expected...', 'location': 'London', 'category': 'sports', 'truth_index': 1.0, 'truth_rationale': 'Official announcement', 'media_urls': [], 'source': 'citizen_app', 'created_at': DateTime.now().subtract(const Duration(days: 1)).toIso8601String()},
];

void _addStoryToEdition(Map<String, dynamic> story) {
  final id = int.tryParse('${story['id']}');
  if (id == null) return;
  final ids = EditionSelectionStore.loadSelectedIds()..add(id);
  EditionSelectionStore.saveSelectedIds(ids);
}

String _storyTextForAnalysis(Map<String, dynamic> story) {
  final title = story['title']?.toString().trim() ?? '';
  final body = story['body']?.toString().trim();
  final summary = story['summary']?.toString().trim();
  final text = (body != null && body.isNotEmpty) ? body : (summary ?? '');
  if (title.isEmpty) return text;
  if (text.isEmpty) return title;
  return '$title\n\n$text';
}

void _sendStoryToInsights(BuildContext context, Map<String, dynamic> story) {
  context.read<AppStateProvider>().goToTab(
    kTabInsights,
    insightsAnalyzeText: _storyTextForAnalysis(story),
  );
  ScaffoldMessenger.of(context).showSnackBar(
    const SnackBar(content: Text('Story sent to Insights — tap Analyze')),
  );
}

void _sendStoryToSearchPick(BuildContext context, Map<String, dynamic> story) {
  final id = story['id']?.toString() ?? story['title']?.toString() ?? '';
  if (id.isNotEmpty) {
    final ids = SearchPrefsStore.loadReportPickIds()..add(id);
    SearchPrefsStore.saveReportPickIds(ids);
  }
  context.read<AppStateProvider>().goToTab(kTabSearch, searchPickMode: true);
  ScaffoldMessenger.of(context).showSnackBar(
    const SnackBar(content: Text('Story added to Search picks')),
  );
}

void _sendStoryToEditionTab(BuildContext context, Map<String, dynamic> story) {
  _addStoryToEdition(story);
  context.read<AppStateProvider>().goToTab(kTabPapers, papersSubTab: 0);
  ScaffoldMessenger.of(context).showSnackBar(
    const SnackBar(content: Text('Story selected in Papers → Preview')),
  );
}

Widget _storyCrossTabStrip(BuildContext context, Map<String, dynamic> story) {
  return Padding(
    padding: const EdgeInsets.only(top: 8),
    child: Wrap(
      spacing: 6,
      runSpacing: 4,
      children: [
        ActionChip(
          avatar: const Icon(Icons.edit_note, size: 16),
          label: const Text('Report', style: TextStyle(fontSize: 11)),
          onPressed: () => _prefillReportFromStory(context, story),
        ),
        ActionChip(
          avatar: const Icon(Icons.search, size: 16),
          label: const Text('Search', style: TextStyle(fontSize: 11)),
          onPressed: () => _sendStoryToSearchPick(context, story),
        ),
        ActionChip(
          avatar: const Icon(Icons.article_outlined, size: 16),
          label: const Text('Papers', style: TextStyle(fontSize: 11)),
          onPressed: () => _sendStoryToEditionTab(context, story),
        ),
        ActionChip(
          avatar: const Icon(Icons.insights, size: 16),
          label: const Text('Analyze', style: TextStyle(fontSize: 11)),
          onPressed: () => _sendStoryToInsights(context, story),
        ),
      ],
    ),
  );
}

Widget _feedSourceBanner(String source) {
  if (source == 'live') return const SizedBox.shrink();
  final label = source == 'cache'
      ? 'Showing cached stories (offline or empty live feed)'
      : 'Showing sample stories — publish in Django admin for live feed';
  final color = source == 'cache' ? Colors.orange : Colors.blueGrey;
  return Container(
    width: double.infinity,
    margin: const EdgeInsets.fromLTRB(16, 8, 16, 0),
    padding: const EdgeInsets.all(10),
    decoration: BoxDecoration(
      color: color.withValues(alpha: 0.12),
      borderRadius: BorderRadius.circular(8),
      border: Border.all(color: color.withValues(alpha: 0.35)),
    ),
    child: Text(label, style: TextStyle(color: color, fontWeight: FontWeight.w600, fontSize: 12)),
  );
}

final List<String> _categories = ['All', 'World', 'Politics', 'Business', 'Tech', 'Science', 'Health', 'Sports', 'Entertainment', 'Local'];

String _categoryLabelFromKey(String key) {
  if (key.isEmpty) return 'World';
  final lower = key.toLowerCase();
  for (final c in _categories) {
    if (c.toLowerCase() == lower) return c;
  }
  return 'World';
}

void _openStory(BuildContext context, Map<String, dynamic> story) {
  Navigator.push(
    context,
    MaterialPageRoute(builder: (_) => StoryDetail(item: story)),
  );
}

void _prefillReportFromStory(BuildContext context, Map<String, dynamic> story) {
  _prefillReportFromStories(context, [story]);
}

void _prefillReportFromStories(BuildContext context, List<Map<String, dynamic>> stories) {
  if (stories.isEmpty) return;
  if (stories.length == 1) {
    final story = stories.first;
    final body = story['body']?.toString().trim();
    final summary = story['summary']?.toString().trim();
    context.read<AppStateProvider>().setReportDraft(
      title: story['title']?.toString(),
      body: (body != null && body.isNotEmpty) ? body : (summary ?? ''),
      subhead: story['subhead']?.toString(),
      location: story['location']?.toString(),
      category: story['category']?.toString(),
    );
    context.read<AppStateProvider>().goToTab(1, reportSubTab: 0);
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Story loaded in Report — edit and resubmit')),
    );
    return;
  }

  final lead = stories.first;
  final combinedBody = stories.map((story) {
    final title = story['title']?.toString() ?? 'Untitled';
    final ti = _truth(story['truth_index']);
    final rationale = story['truth_rationale']?.toString().trim();
    final body = story['body']?.toString().trim();
    final summary = story['summary']?.toString().trim();
    final text = (body != null && body.isNotEmpty) ? body : (summary ?? '');
    final loc = story['location']?.toString().trim();
    final tiLine = ti != null ? 'Truth Index: $ti%' : 'Truth Index: pending review';
    final rationaleLine = (rationale != null && rationale.isNotEmpty) ? '\nRationale: $rationale' : '';
    final locLine = (loc != null && loc.isNotEmpty) ? '\nLocation: $loc' : '';
    return '[$title]\n$tiLine$rationaleLine$locLine\n\n$text';
  }).join('\n\n---\n\n');

  context.read<AppStateProvider>().setReportDraft(
    title: 'Roundup: ${lead['title']?.toString() ?? 'Selected stories'} (+${stories.length - 1} more)',
    body: combinedBody,
    subhead: 'Compiled from Search — review Truth Index before publishing',
    location: lead['location']?.toString(),
    category: lead['category']?.toString(),
  );
  context.read<AppStateProvider>().goToTab(1, reportSubTab: 0);
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(content: Text('${stories.length} stories loaded in Report — edit and submit')),
  );
}

Future<void> _moderateStoryStatus(
  BuildContext context,
  Map<String, dynamic> story,
  String status, {
  VoidCallback? onDone,
}) async {
  final messenger = ScaffoldMessenger.of(context);
  final hideKey = _storyHideKey(story);
  if (status == 'rejected') {
    HiddenStoriesStore.hide(hideKey);
  }

  final id = story['id'];
  if (id == null) {
    if (!context.mounted) return;
    messenger.showSnackBar(const SnackBar(
      content: Text('Story hidden on this device'),
      backgroundColor: Colors.orange,
    ));
    context.read<AppStateProvider>().requestRefresh();
    onDone?.call();
    return;
  }

  try {
    await Api.deleteOrRejectStory(id, status: status);
  } catch (e) {
    if (!context.mounted) return;
    messenger.showSnackBar(SnackBar(
      content: Text(
        status == 'rejected'
            ? 'Hidden on device. Server: $e'
            : '$e',
      ),
      backgroundColor: Colors.orange,
      duration: const Duration(seconds: 5),
    ));
    context.read<AppStateProvider>().requestRefresh();
    onDone?.call();
    return;
  }

  if (!context.mounted) return;
  messenger.showSnackBar(SnackBar(
    content: Text(status == 'rejected' ? 'Story removed from feed' : 'Story updated'),
    backgroundColor: status == 'rejected' ? Colors.orange : Colors.green,
  ));
  context.read<AppStateProvider>().requestRefresh();
  onDone?.call();
}

Future<void> _confirmRemoveStoryFromFeed(
  BuildContext context,
  Map<String, dynamic> story, {
  VoidCallback? onDone,
}) async {
  final title = story['title']?.toString() ?? 'this story';
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('Remove story?'),
      content: Text(
        '“$title” will be marked rejected and removed from the edition and search feed. '
        'You can submit an improved version from Report.',
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
        FilledButton(
          style: FilledButton.styleFrom(backgroundColor: Colors.red),
          onPressed: () => Navigator.pop(ctx, true),
          child: const Text('Remove'),
        ),
      ],
    ),
  );
  if (ok == true && context.mounted) {
    await _moderateStoryStatus(context, story, 'rejected', onDone: onDone);
  }
}

void _requireSignInForCurator(BuildContext context) {
  ScaffoldMessenger.of(context).showSnackBar(
    const SnackBar(
      content: Text('Sign in from World → profile to edit or delete stories'),
      backgroundColor: Colors.orange,
    ),
  );
}

Widget _storyCuratorTools(
  BuildContext context, {
  required Map<String, dynamic> story,
  VoidCallback? onChanged,
  bool showPublish = false,
}) {
  final loggedIn = context.watch<UserProvider>().isLoggedIn;
  return _verticalToolStrip(
    children: [
      _verticalToolButton(
        icon: Icons.visibility_outlined,
        tooltip: 'Story details',
        onPressed: () => _openStory(context, story),
      ),
      _verticalToolButton(
        icon: Icons.search,
        tooltip: 'Pick in Search',
        onPressed: () => _sendStoryToSearchPick(context, story),
      ),
      _verticalToolButton(
        icon: Icons.article_outlined,
        tooltip: 'Add to Papers',
        onPressed: () => _sendStoryToEditionTab(context, story),
      ),
      _verticalToolButton(
        icon: Icons.insights,
        tooltip: 'Analyze in Insights',
        onPressed: () => _sendStoryToInsights(context, story),
      ),
      _verticalToolButton(
        icon: Icons.edit_outlined,
        tooltip: 'Edit in Report',
        onPressed: () {
          if (!loggedIn) {
            _requireSignInForCurator(context);
            return;
          }
          _prefillReportFromStory(context, story);
        },
      ),
      _verticalToolButton(
        icon: Icons.delete_outline,
        tooltip: 'Delete story',
        color: Colors.red,
        onPressed: () => _confirmRemoveStoryFromFeed(context, story, onDone: onChanged),
      ),
      if (showPublish)
        _verticalToolButton(
          icon: Icons.check_circle_outline,
          tooltip: 'Publish',
          color: Colors.green,
          onPressed: () {
            if (!loggedIn) {
              _requireSignInForCurator(context);
              return;
            }
            _moderateStoryStatus(context, story, 'published', onDone: onChanged);
          },
        ),
    ],
  );
}

String _escapeHtml(String raw) => raw
    .replaceAll('&', '&amp;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;')
    .replaceAll('"', '&quot;');

String _titleCase(String s) {
  if (s.trim().isEmpty) return s;
  return s.trim().split(RegExp(r'\s+')).map((w) {
    if (w.isEmpty) return w;
    return w[0].toUpperCase() + w.substring(1).toLowerCase();
  }).join(' ');
}

/// Builds print-style newspaper HTML for advanced WebView preview.
String buildNewspaperHtml({
  Map<String, String>? draft,
  List<Map<String, dynamic>> editionStories = const [],
  List<Map<String, dynamic>> pendingStories = const [],
  String paperName = 'LocalNewsBreaker',
  String editionTagline = 'Community Truth Index Edition',
  String editionFooter = 'Advanced preview — final PDF layout may differ slightly',
  NewspaperLayoutStyle layout = NewspaperLayoutStyle.standard,
}) =>
    buildEditionNewspaperHtml(
      draft: draft,
      editionStories: editionStories,
      pendingStories: pendingStories,
      paperName: paperName,
      editionTagline: editionTagline,
      editionFooter: editionFooter,
      layout: layout,
    );

/// Masthead text for daily edition preview (Hive `settings` box).
class EditionCustomizeStore {
  static Box get _box => Hive.box('settings');

  static String get paperName =>
      _box.get('editionPaperName', defaultValue: 'LocalNewsBreaker')?.toString() ?? 'LocalNewsBreaker';

  static String get tagline =>
      _box.get('editionTagline', defaultValue: 'Community Truth Index Edition')?.toString() ??
      'Community Truth Index Edition';

  static String get footer =>
      _box.get('editionFooter', defaultValue: 'Advanced preview — final PDF layout may differ slightly')?.toString() ??
      'Advanced preview — final PDF layout may differ slightly';

  static void save({String? paperName, String? tagline, String? footer}) {
    if (paperName != null) _box.put('editionPaperName', paperName.trim());
    if (tagline != null) _box.put('editionTagline', tagline.trim());
    if (footer != null) _box.put('editionFooter', footer.trim());
  }
}

/// Editor picks which stories go into today's newspaper PDF (Hive `settings`).
class EditionSelectionStore {
  static Box get _box => Hive.box('settings');

  static Set<int> loadSelectedIds() {
    final raw = _box.get('editionSelectedStoryIds');
    if (raw is! List) return {};
    return raw.map((e) => int.tryParse('$e')).whereType<int>().toSet();
  }

  static void saveSelectedIds(Set<int> ids) {
    _box.put('editionSelectedStoryIds', ids.toList());
  }
}

String _weekday(int w) => const ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'][w - 1];
String _month(int m) => const ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'][m - 1];

/// Formats plain text into newspaper-style HTML paragraphs and block quotes.
String _formatBodyHtml(String text) {
  final blocks = text.split(RegExp(r'\n\s*\n'));
  return blocks.map((block) {
    final trimmed = block.trim();
    if (trimmed.isEmpty) return '';
    if (trimmed.startsWith('"') && trimmed.endsWith('"') && trimmed.length > 2) {
      return '<div class="quote">${_escapeHtml(trimmed)}</div>';
    }
    if (trimmed.startsWith('—') || trimmed.startsWith('--')) {
      return '<div class="quote">${_escapeHtml(trimmed)}</div>';
    }
    return '<p>${_escapeHtml(trimmed).replaceAll('\n', '<br>')}</p>';
  }).where((b) => b.isNotEmpty).join('\n');
}

void _openNewspaperPreview(BuildContext context, {required String html, String title = 'Newspaper Preview'}) {
  Navigator.push(
    context,
    MaterialPageRoute(
      builder: (_) => NewspaperPreviewPage(title: title, html: html),
    ),
  );
}

class NewspaperPreviewPage extends StatefulWidget {
  const NewspaperPreviewPage({super.key, required this.title, required this.html});
  final String title;
  final String html;

  @override
  State<NewspaperPreviewPage> createState() => _NewspaperPreviewPageState();
}

class _NewspaperPreviewPageState extends State<NewspaperPreviewPage> {
  late final WebViewController _controller;

  @override
  void initState() {
    super.initState();
    _controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.disabled)
      ..setBackgroundColor(const Color(0xFFECE6D9))
      ..loadHtmlString(widget.html);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(widget.title),
      actions: [
        IconButton(
          icon: const Icon(Icons.refresh),
          onPressed: () => _controller.loadHtmlString(widget.html),
        ),
      ],
    ),
    body: WebViewWidget(controller: _controller),
  );
}

class _InlineNewspaperPreview extends StatefulWidget {
  const _InlineNewspaperPreview({required this.html, this.height = 420});
  final String html;
  final double height;

  @override
  State<_InlineNewspaperPreview> createState() => _InlineNewspaperPreviewState();
}

class _InlineNewspaperPreviewState extends State<_InlineNewspaperPreview> {
  late final WebViewController _controller;

  @override
  void initState() {
    super.initState();
    _controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.disabled)
      ..setBackgroundColor(const Color(0xFFECE6D9))
      ..loadHtmlString(widget.html);
  }

  @override
  void didUpdateWidget(covariant _InlineNewspaperPreview oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.html != widget.html) {
      _controller.loadHtmlString(widget.html);
    }
  }

  @override
  Widget build(BuildContext context) {
    final webView = WebViewWidget(controller: _controller);
    return ClipRRect(
      borderRadius: BorderRadius.circular(12),
      child: widget.height.isFinite
          ? SizedBox(height: widget.height, child: webView)
          : SizedBox.expand(child: webView),
    );
  }
}

class FeedPage extends StatefulWidget {
  const FeedPage({super.key});
  @override
  State<FeedPage> createState() => _FeedPageState();
}

class _FeedPageState extends State<FeedPage> with SingleTickerProviderStateMixin {
  late TabController _tabController;
  late Future<StoryFeed> _future;
  String _selectedCategory = 'All';
  AppStateProvider? _appState;
  int _lastFeedRefresh = 0;
  bool _defaultCatApplied = false;

  void _reloadFeed() {
    setState(() {
      _future = Api.fetchNews(
        category: _selectedCategory == 'All' ? null : _selectedCategory.toLowerCase(),
      );
    });
  }

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: _categories.length, vsync: this);
    _tabController.addListener(() {
      if (!_tabController.indexIsChanging) {
        setState(() {
          _selectedCategory = _categories[_tabController.index];
          _future = Api.fetchNews(
            category: _selectedCategory == 'All' ? null : _selectedCategory.toLowerCase(),
          );
        });
      }
    });
    _future = Api.fetchNews();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_defaultCatApplied) {
      _defaultCatApplied = true;
      // Release: default World tab to All so reviewers always see live headlines.
      if (!kReleaseMode) {
        final cat = context.read<SettingsProvider>().defaultCategory;
        final label = _categoryLabelFromKey(cat);
        final idx = _categories.indexOf(label);
        if (idx > 0) {
          _selectedCategory = label;
          _tabController.index = idx;
          _future = Api.fetchNews(category: cat.toLowerCase());
        }
      }
    }
    final app = context.read<AppStateProvider>();
    if (!identical(_appState, app)) {
      _appState?.removeListener(_onAppRefresh);
      _appState = app;
      _lastFeedRefresh = app.feedRefresh;
      app.addListener(_onAppRefresh);
    }
  }

  void _onAppRefresh() {
    if (!mounted || _appState == null) return;
    if (_appState!.feedRefresh != _lastFeedRefresh) {
      _lastFeedRefresh = _appState!.feedRefresh;
      _reloadFeed();
    }
  }

  @override
  void dispose() {
    _appState?.removeListener(_onAppRefresh);
    _tabController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Row(
          children: [
            Icon(Icons.public, color: Color(0xFFCC0000), size: 22),
            SizedBox(width: 8),
            Text('LocalNewsBreaker', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 18)),
          ],
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh),
            tooltip: 'Refresh feed',
            onPressed: _reloadFeed,
          ),
          IconButton(
            icon: Consumer<ThemeProvider>(builder: (c, t, _) => Icon(t.isDark ? Icons.light_mode : Icons.dark_mode)),
            onPressed: () => context.read<ThemeProvider>().toggle(),
          ),
          IconButton(
            icon: const Icon(Icons.person_outline),
            onPressed: () => showModalBottomSheet(context: context, isScrollControlled: true, builder: (_) => const AccountSheet()),
          ),
        ],
      ),
      body: NestedScrollView(
        headerSliverBuilder: (c, b) => [
          SliverToBoxAdapter(
            child: Container(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Icon(Icons.trending_up, size: 16, color: Color(0xFFCC0000)),
                      const SizedBox(width: 6),
                      Text('Trending Now', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: Colors.grey[600])),
                    ],
                  ),
                  const SizedBox(height: 8),
                  SizedBox(
                    height: 36,
                    child: ListView(
                      scrollDirection: Axis.horizontal,
                      children: _categories.map((c) {
                        final isActive = _selectedCategory == c;
                        return Padding(
                          padding: const EdgeInsets.only(right: 8),
                          child: ChoiceChip(
                            label: Text(c, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: isActive ? Colors.white : null)),
                            selected: isActive,
                            selectedColor: const Color(0xFFCC0000),
                            backgroundColor: Theme.of(context).colorScheme.surfaceContainerHighest.withValues(alpha: 0.5),
                            onSelected: (_) {
                              setState(() {
                                _selectedCategory = c;
                                _future = Api.fetchNews(
                                  category: _selectedCategory == 'All' ? null : _selectedCategory.toLowerCase(),
                                );
                              });
                            },
                          ),
                        );
                      }).toList(),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
        body: RefreshIndicator(
          onRefresh: () async {
            _reloadFeed();
            await _future;
          },
          child: FutureBuilder<StoryFeed>(
            future: _future,
            builder: (c, s) {
              if (s.connectionState != ConnectionState.done) {
                return ListView.builder(
                  itemCount: 5,
                  padding: const EdgeInsets.all(16),
                  itemBuilder: (_, __) => Padding(
                    padding: const EdgeInsets.only(bottom: 16),
                    child: Shimmer.fromColors(
                      baseColor: Colors.grey[300]!,
                      highlightColor: Colors.grey[100]!,
                      child: Container(height: 120, decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(12))),
                    ),
                  ),
                );
              }
              if (s.hasError) {
                return Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.error, size: 48, color: Colors.red),
                      const SizedBox(height: 16),
                      Text('${s.error}'),
                      const SizedBox(height: 16),
                      FilledButton.icon(
                        onPressed: () => setState(() {
                          _future = Api.fetchNews(
                            category: _selectedCategory == 'All' ? null : _selectedCategory.toLowerCase(),
                          );
                        }),
                        icon: const Icon(Icons.refresh),
                        label: const Text('Retry'),
                      ),
                    ],
                  ),
                );
              }
              final feed = s.data!;
              var items = feed.items;
              if (items.isEmpty && _selectedCategory != 'All') {
                return ListView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  children: [
                    Padding(
                      padding: const EdgeInsets.all(24),
                      child: Column(
                        children: [
                          Text(
                            'No recent $_selectedCategory stories (last 30 days).',
                            textAlign: TextAlign.center,
                            style: TextStyle(color: Colors.grey[700], fontWeight: FontWeight.w600),
                          ),
                          const SizedBox(height: 8),
                          Text(
                            _selectedCategory == 'Local'
                                ? 'Local stories come from citizen reporters — submit one from the Report tab.'
                                : 'Wire/RSS for this category is older than 30 days (Play news policy). '
                                    'Recent citizen reports are under Local / All. Ask the backend to re-ingest RSS.',
                            textAlign: TextAlign.center,
                            style: TextStyle(color: Colors.grey[600], fontSize: 13),
                          ),
                          const SizedBox(height: 12),
                          FilledButton(
                            onPressed: () {
                              setState(() {
                                _selectedCategory = 'Local';
                                final idx = _categories.indexOf('Local');
                                if (idx >= 0) _tabController.index = idx;
                                _future = Api.fetchNews(category: 'local');
                              });
                            },
                            child: const Text('Show Local'),
                          ),
                          const SizedBox(height: 8),
                          OutlinedButton(
                            onPressed: () {
                              setState(() {
                                _selectedCategory = 'All';
                                _tabController.index = 0;
                                _future = Api.fetchNews();
                              });
                            },
                            child: const Text('Show all categories'),
                          ),
                        ],
                      ),
                    ),
                  ],
                );
              }
              if (items.isEmpty) {
                return _emptyNewsFeed(c, source: feed.source);
              }
              return ListView.builder(
                itemCount: items.length + (feed.source == 'live' ? 2 : 1),
                padding: const EdgeInsets.all(16),
                itemBuilder: (_, i) {
                  if (feed.source == 'live' && i == 0) return _newsFreshnessBanner();
                  final bannerIndex = feed.source == 'live' ? 1 : 0;
                  if (i == bannerIndex) return _feedSourceBanner(feed.source);
                  final story = items[i - (feed.source == 'live' ? 2 : 1)];
                  return StoryCard(
                    item: story,
                    onTap: () => Navigator.push(
                      c,
                      MaterialPageRoute(builder: (_) => StoryDetail(item: story)),
                    ),
                  );
                },
              );
            },
          ),
        ),
      ),
    );
  }
}

Color _categoryColor(String cat) {
  switch (cat.toLowerCase()) {
    case 'world': return const Color(0xFF4A6CF7);
    case 'politics': return const Color(0xFFE17055);
    case 'business': return const Color(0xFF00B894);
    case 'tech': return const Color(0xFF0984E3);
    case 'science': return const Color(0xFFA29BFE);
    case 'health': return const Color(0xFF00B894);
    case 'sports': return const Color(0xFFFDCB6E);
    case 'entertainment': return const Color(0xFFFD79A8);
    case 'local': return const Color(0xFF636E72);
    default: return const Color(0xFFCC0000);
  }
}

Color _categoryColorLight(String cat) {
  return _categoryColor(cat).withValues(alpha: 0.12);
}

class StoryCard extends StatelessWidget {
  final Map item;
  final VoidCallback? onTap;
  const StoryCard({super.key, required this.item, this.onTap});
  @override
  Widget build(BuildContext context) {
    final story = Map<String, dynamic>.from(item);
    final t = _storyDisplayTitle(story);
    final rawTitle = story['title']?.toString().trim() ?? '';
    final s = story['summary']?.toString() ?? story['body']?.toString() ?? '';
    final l = story['location']?.toString() ?? '';
    final c = story['category']?.toString() ?? '';
    final ti = _truth(story['truth_index']);
    final catColor = _categoryColor(c);
    final catLight = _categoryColorLight(c);
    final publisher = _storyPublisher(story);
    final published = _formatStoryDate(_storyPublishedAt(story));
    final isExternal = _storyIsExternal(story);
    final missingHeadline = rawTitle.isEmpty ||
        rawTitle.toLowerCase() == 'untitled' ||
        rawTitle.toLowerCase() == 'submit fallback';
    return Card(
      elevation: 0,
      margin: const EdgeInsets.only(bottom: 12),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: catLight.withValues(alpha: 0.5)),
      ),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            gradient: LinearGradient(
              colors: [catLight.withValues(alpha: 0.15), Colors.transparent],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
          ),
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    if (c.isNotEmpty)
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                        decoration: BoxDecoration(
                          color: catColor.withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(6),
                          border: Border.all(color: catColor.withValues(alpha: 0.2)),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.fiber_manual_record, size: 8, color: catColor),
                            const SizedBox(width: 4),
                            Text(c.toUpperCase(), style: TextStyle(color: catColor, fontSize: 10, fontWeight: FontWeight.bold)),
                          ],
                        ),
                      ),
                    if (ti != null) ...[
                      const SizedBox(width: 8),
                      _TruthBadge(truth: ti),
                    ],
                    if (isExternal) ...[
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                        decoration: BoxDecoration(
                          color: Colors.blueGrey.withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(6),
                          border: Border.all(color: Colors.blueGrey.withValues(alpha: 0.25)),
                        ),
                        child: const Text(
                          'EXTERNAL',
                          style: TextStyle(color: Colors.blueGrey, fontSize: 10, fontWeight: FontWeight.bold),
                        ),
                      ),
                    ],
                    if (missingHeadline) ...[
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                        decoration: BoxDecoration(
                          color: Colors.orange.withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: const Text(
                          'NO HEADLINE',
                          style: TextStyle(color: Colors.orange, fontSize: 10, fontWeight: FontWeight.bold),
                        ),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 10),
                Text(t.isEmpty ? 'Untitled' : t, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16, height: 1.3)),
                if (missingHeadline)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(
                      'Headline was missing — showing first line of the report',
                      style: TextStyle(fontSize: 11, color: Colors.orange[800]),
                    ),
                  ),
                const SizedBox(height: 8),
                Text(s, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(color: Colors.grey[600], height: 1.4)),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Icon(Icons.article_outlined, size: 14, color: Colors.grey[500]),
                    const SizedBox(width: 4),
                    Expanded(
                      child: Text(
                        publisher,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: Colors.grey[600], fontSize: 11, fontWeight: FontWeight.w600),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Row(
                  children: [
                    Icon(Icons.schedule, size: 14, color: Colors.grey[400]),
                    const SizedBox(width: 4),
                    Text(published, style: TextStyle(color: Colors.grey[500], fontSize: 11)),
                  ],
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    if (l.isNotEmpty) ...[
                      Icon(Icons.place, size: 14, color: Colors.grey[400]),
                      const SizedBox(width: 4),
                      Flexible(child: Text(l, overflow: TextOverflow.ellipsis, style: TextStyle(color: Colors.grey[500], fontSize: 12))),
                    ],
                    const Spacer(),
                    Builder(
                      builder: (btnContext) => IconButton(
                        icon: Icon(Icons.share, size: 20, color: Colors.grey[400]),
                        onPressed: () => shareAppText(btnContext, '$t\n\n$s'),
                        constraints: const BoxConstraints(minWidth: 36, minHeight: 36),
                        padding: EdgeInsets.zero,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _TruthBadge extends StatelessWidget {
  final int truth;
  const _TruthBadge({required this.truth});
  @override
  Widget build(BuildContext context) {
    final color = truth >= 80 ? Colors.green : truth >= 60 ? Colors.orange : Colors.red;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(color: color.withValues(alpha: 0.1), borderRadius: BorderRadius.circular(20), border: Border.all(color: color.withValues(alpha: 0.3))),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.verified, size: 12, color: color),
          const SizedBox(width: 4),
          Text('$truth%', style: TextStyle(color: color, fontWeight: FontWeight.bold, fontSize: 11)),
        ],
      ),
    );
  }
}

class StoryDetail extends StatefulWidget {
  final Map item;
  const StoryDetail({super.key, required this.item});
  @override
  State<StoryDetail> createState() => _StoryDetailState();
}

class _StoryDetailState extends State<StoryDetail> {
  late final FlutterTts _tts;
  bool _speaking = false;
  Map<String, dynamic>? _full;
  bool _loading = false;
  String? _viewLang;

  Map<String, dynamic> get _item {
    if (_full != null) return _full!;
    return Map<String, dynamic>.from(widget.item);
  }

  @override
  void initState() {
    super.initState();
    _tts = FlutterTts();
    _tts.setCompletionHandler(() {
      if (mounted) setState(() => _speaking = false);
    });
    _loadFullStoryIfNeeded();
  }

  Future<void> _loadFullStoryIfNeeded() async {
    final body = widget.item['body']?.toString() ?? '';
    final id = widget.item['id']?.toString();
    if (body.isNotEmpty || id == null) return;
    setState(() => _loading = true);
    try {
      final story = await Api.fetchStory(id);
      if (mounted) setState(() { _full = story; _loading = false; });
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  void dispose() {
    _tts.stop();
    super.dispose();
  }

  Future<void> _toggleSpeech(String text, String language) async {
    if (_speaking) {
      await _tts.stop();
      if (mounted) setState(() => _speaking = false);
    } else {
      setState(() => _speaking = true);
      try {
        await _tts.setLanguage(_ttsLocale(language));
      } catch (_) {}
      await _tts.speak(text);
    }
  }

  @override
  Widget build(BuildContext context) {
    final baseLang = _langCode(_item['language']?.toString());
    final translations = <String, Map<String, String>>{};
    if (_item['translations'] is Map) {
      (_item['translations'] as Map).forEach((k, v) {
        if (v is Map) translations['$k'] = v.map((a, b) => MapEntry('$a', '${b ?? ''}'));
      });
    }
    final lang = _viewLang != null && translations.containsKey(_viewLang) ? _viewLang! : baseLang;
    final tr = lang == baseLang ? null : translations[lang];
    final t = (tr?['title']?.isNotEmpty == true ? tr!['title'] : _item['title']?.toString()) ?? '';
    final summary = _item['summary']?.toString().trim() ?? '';
    final rawBody = _item['body']?.toString().trim() ?? '';
    final b = tr?['body']?.isNotEmpty == true ? tr!['body']! : rawBody;
    final subhead = tr != null ? (tr['subhead'] ?? '') : (_item['subhead']?.toString().trim() ?? '');
    final deck = subhead.isNotEmpty
        ? subhead
        : (tr == null && summary.isNotEmpty && rawBody.isNotEmpty && !rawBody.startsWith(summary) ? summary : '');
    final displayBody = b.isNotEmpty ? b : summary;
    final dir = storyTextDirection(lang);
    final mediaUrls = (_item['media_urls'] is List)
        ? (_item['media_urls'] as List).map((e) => '$e').where((e) => e.isNotEmpty).toList()
        : <String>[];
    final l = _item['location']?.toString() ?? '';
    final c = _item['category']?.toString() ?? '';
    final ti = _truth(_item['truth_index']);
    final r = _item['truth_rationale']?.toString() ?? '';
    final modelVersion = _item['model_version']?.toString() ?? '';
    final author = _storyAuthorName(_item);
    final publisher = _storyPublisher(_item);
    final published = _formatStoryDate(_storyPublishedAt(_item));
    final originalUrl = _storyOriginalUrl(_item);
    final isExternal = _storyIsExternal(_item);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Story Details'),
        actions: [
          Builder(
            builder: (btnContext) => IconButton(
              icon: const Icon(Icons.share),
              onPressed: () => shareAppText(btnContext, '$t\n\n$displayBody'),
            ),
          ),
        ],
      ),
      body: Column(
        children: [
          if (_loading) const LinearProgressIndicator(minHeight: 3),
          Expanded(
            child: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (c.isNotEmpty) Container(padding: const EdgeInsets.all(8), decoration: BoxDecoration(color: const Color(0xFFCC0000), borderRadius: BorderRadius.circular(4)), child: Text(c.toUpperCase(), style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold))),
            const SizedBox(height: 16),
            if (translations.isNotEmpty) ...[
              Wrap(
                spacing: 6,
                children: [baseLang, ...translations.keys.where((k) => k != baseLang)]
                    .map((code) => ChoiceChip(
                          label: Text(storyLanguageLabel(code)),
                          selected: lang == code,
                          onSelected: (_) => setState(() => _viewLang = code),
                        ))
                    .toList(),
              ),
              const SizedBox(height: 12),
            ],
            Text(
              t.isEmpty ? 'Loading story…' : t,
              textDirection: dir,
              style: storyTextStyle(lang, const TextStyle(fontSize: 24, fontWeight: FontWeight.bold)),
            ),
            if (deck.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(
                deck,
                textDirection: dir,
                style: storyTextStyle(
                  lang,
                  TextStyle(fontSize: 17, fontStyle: FontStyle.italic, color: Theme.of(context).hintColor),
                ),
              ),
            ],
            const SizedBox(height: 8),
            if (l.isNotEmpty) Text(l, style: TextStyle(color: Colors.grey[600])),
            const SizedBox(height: 12),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('Source & publication', style: TextStyle(fontWeight: FontWeight.bold)),
                    const SizedBox(height: 8),
                    _detailMetaRow(Icons.business_outlined, 'Publisher', publisher),
                    if (author.isNotEmpty)
                      _detailMetaRow(Icons.person_outline, 'Author', author),
                    if (isExternal)
                      _detailMetaRow(Icons.public, 'Source type', 'External RSS / wire'),
                    _detailMetaRow(Icons.schedule, 'Published', published),
                    if (originalUrl != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: TextButton.icon(
                          onPressed: () => _openExternalUrl(originalUrl),
                          icon: const Icon(Icons.open_in_new, size: 18),
                          label: const Text('View original article'),
                        ),
                      ),
                  ],
                ),
              ),
            ),
            if (ti != null) ...[
              const SizedBox(height: 16),
              Card(
                color: (ti >= 80 ? Colors.green : ti >= 60 ? Colors.orange : Colors.red).withValues(alpha: 0.1),
                child: Padding(padding: const EdgeInsets.all(16), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('AI Truth Index: $ti%', style: TextStyle(fontWeight: FontWeight.bold, color: ti >= 80 ? Colors.green : ti >= 60 ? Colors.orange : Colors.red)),
                  if (r.isNotEmpty) ...[const SizedBox(height: 8), Text(r)],
                  if (modelVersion.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    Text('Model: $modelVersion', style: TextStyle(fontSize: 12, color: Colors.grey[600])),
                  ],
                ])),
              ),
            ],
            const SizedBox(height: 16),
            if (mediaUrls.isNotEmpty) ...[
              _StoryMediaGallery(urls: mediaUrls),
              const SizedBox(height: 16),
            ],
            Text(
              displayBody.isEmpty && _loading ? 'Loading full article…' : displayBody,
              textDirection: dir,
              style: storyTextStyle(lang, const TextStyle(fontSize: 16, height: 1.6)),
            ),
            const SizedBox(height: 24),
            Row(
              children: [
                Expanded(child: FilledButton.icon(onPressed: () => _toggleSpeech('$t. ${deck.isNotEmpty ? '$deck. ' : ''}$displayBody', lang), icon: Icon(_speaking ? Icons.stop : Icons.volume_up), label: Text(_speaking ? 'Stop' : 'Listen'))),
                const SizedBox(width: 12),
                Expanded(
                  child: Builder(
                    builder: (btnContext) => OutlinedButton.icon(
                      onPressed: () => shareAppText(btnContext, '$t\n\n$displayBody'),
                      icon: const Icon(Icons.share),
                      label: const Text('Share'),
                    ),
                  ),
                ),
              ],
            ),
            _storyCrossTabStrip(context, _item),
          ],
        ),
            ),
          ),
        ],
      ),
    );
  }
}

Widget _detailMetaRow(IconData icon, String label, String value) {
  return Builder(builder: (context) => Padding(
    padding: const EdgeInsets.only(bottom: 4),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 16, color: Colors.grey[600]),
        const SizedBox(width: 8),
        Expanded(
          child: RichText(
            text: TextSpan(
              style: TextStyle(color: Theme.of(context).colorScheme.onSurface, fontSize: 14, height: 1.35),
              children: [
                TextSpan(text: '$label: ', style: const TextStyle(fontWeight: FontWeight.w600)),
                TextSpan(text: value),
              ],
            ),
          ),
        ),
      ],
    ),
  ));
}

String _storyAuthorName(Map<String, dynamic> item) {
  final byline = item['byline']?.toString().trim() ?? '';
  if (byline.isNotEmpty) return byline;
  final a = item['author'];
  if (a is Map) {
    final full = '${a['first_name'] ?? ''} ${a['last_name'] ?? ''}'.trim();
    for (final v in [a['full_name'], a['name'], full, a['username']]) {
      final s = v?.toString().trim() ?? '';
      if (s.isNotEmpty) return s;
    }
    return '';
  }
  return a?.toString().trim() ?? '';
}

String _ttsLocale(String code) => const {
      'en': 'en-US',
      'ur': 'ur-PK',
      'ar': 'ar-SA',
      'hi': 'hi-IN',
      'bn': 'bn-IN',
      'pa': 'pa-IN',
      'fa': 'fa-IR',
      'es': 'es-ES',
      'fr': 'fr-FR',
      'de': 'de-DE',
      'it': 'it-IT',
      'pt': 'pt-BR',
      'ru': 'ru-RU',
      'zh': 'zh-CN',
      'ja': 'ja-JP',
      'ko': 'ko-KR',
      'tr': 'tr-TR',
      'id': 'id-ID',
      'ms': 'ms-MY',
      'ta': 'ta-IN',
      'te': 'te-IN',
      'gu': 'gu-IN',
      'mr': 'mr-IN',
      'nl': 'nl-NL',
      'pl': 'pl-PL',
      'uk': 'uk-UA',
      'vi': 'vi-VN',
      'th': 'th-TH',
      'fil': 'fil-PH',
      'he': 'he-IL',
      'sw': 'sw-KE',
    }[code] ??
    code;

String _absoluteMediaUrl(String url) {
  if (url.startsWith('http://') || url.startsWith('https://')) return url;
  final base = kApiBaseUrl.replaceAll(RegExp(r'/+$'), '');
  return url.startsWith('/') ? '$base$url' : '$base/$url';
}

/// Photos, audio and video attached by a reporter, rendered inline in the reader.
class _StoryMediaGallery extends StatelessWidget {
  const _StoryMediaGallery({required this.urls});
  final List<String> urls;

  static String _kind(String url) {
    final path = Uri.tryParse(url)?.path.toLowerCase() ?? url.toLowerCase();
    if (RegExp(r'\.(jpg|jpeg|png|webp|gif|heic)$').hasMatch(path)) return 'photo';
    if (RegExp(r'\.(mp3|m4a|aac|wav|ogg|oga|opus|amr)$').hasMatch(path)) return 'audio';
    if (RegExp(r'\.(mp4|mov|m4v|webm|3gp|mkv)$').hasMatch(path)) return 'video';
    return 'link';
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: urls.map((raw) {
        final url = _absoluteMediaUrl(raw);
        final kind = _kind(url);
        final Widget child;
        switch (kind) {
          case 'photo':
            child = LayoutBuilder(builder: (context, c) {
              final px = (c.maxWidth * MediaQuery.of(context).devicePixelRatio).round();
              return ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: CachedNetworkImage(
                  imageUrl: url,
                  memCacheWidth: px,
                  maxWidthDiskCache: px,
                  fit: BoxFit.cover,
                  placeholder: (_, _) => const SizedBox(height: 180, child: Center(child: Icon(Icons.image_outlined))),
                  errorWidget: (_, _, _) => const SizedBox(height: 60, child: Center(child: Icon(Icons.broken_image_outlined))),
                ),
              );
            });
          case 'audio':
          case 'video':
            child = _StoryMediaPlayer(url: url, audioOnly: kind == 'audio');
          default:
            child = OutlinedButton.icon(
              onPressed: () => _openExternalUrl(url),
              icon: const Icon(Icons.link),
              label: Text(url, maxLines: 1, overflow: TextOverflow.ellipsis),
            );
        }
        return Padding(padding: const EdgeInsets.only(bottom: 10), child: child);
      }).toList(),
    );
  }
}

class _StoryMediaPlayer extends StatefulWidget {
  const _StoryMediaPlayer({required this.url, required this.audioOnly});
  final String url;
  final bool audioOnly;
  @override
  State<_StoryMediaPlayer> createState() => _StoryMediaPlayerState();
}

class _StoryMediaPlayerState extends State<_StoryMediaPlayer> {
  VideoPlayerController? _video;
  ChewieController? _chewie;
  String? _error;

  Future<void> _start() async {
    setState(() => _error = null);
    final video = VideoPlayerController.networkUrl(Uri.parse(widget.url));
    try {
      await video.initialize().timeout(const Duration(seconds: 25));
      if (!mounted) {
        await video.dispose();
        return;
      }
      setState(() {
        _video = video;
        _chewie = ChewieController(
          videoPlayerController: video,
          autoPlay: true,
          aspectRatio: widget.audioOnly ? 4 : (video.value.aspectRatio > 0 ? video.value.aspectRatio : 16 / 9),
          allowFullScreen: !widget.audioOnly,
        );
      });
    } catch (e) {
      await video.dispose();
      if (mounted) setState(() => _error = 'Could not play this ${widget.audioOnly ? 'audio' : 'video'}');
    }
  }

  @override
  void dispose() {
    _chewie?.dispose();
    _video?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_chewie != null) {
      return ClipRRect(
        borderRadius: BorderRadius.circular(10),
        child: AspectRatio(aspectRatio: _chewie!.aspectRatio ?? 16 / 9, child: Chewie(controller: _chewie!)),
      );
    }
    return Card(
      child: ListTile(
        leading: Icon(widget.audioOnly ? Icons.audiotrack : Icons.play_circle_outline, color: const Color(0xFFCC0000), size: 32),
        title: Text(widget.audioOnly ? 'Play audio report' : 'Play video report'),
        subtitle: Text(_error ?? Uri.parse(widget.url).pathSegments.last, maxLines: 1, overflow: TextOverflow.ellipsis),
        trailing: TextButton(onPressed: () => _openExternalUrl(widget.url), child: const Text('Open')),
        onTap: _start,
      ),
    );
  }
}

class AccountSheet extends StatefulWidget {
  const AccountSheet({super.key});
  @override
  State<AccountSheet> createState() => _AccountSheetState();
}

class _AccountSheetState extends State<AccountSheet> {
  final _username = TextEditingController();
  final _email = TextEditingController();
  final _password = TextEditingController();
  bool _registerMode = false;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _username.dispose();
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _submit(UserProvider user) async {
    if (_username.text.trim().isEmpty || _password.text.isEmpty) {
      setState(() => _error = 'Username and password required');
      return;
    }
    setState(() { _busy = true; _error = null; });
    final err = _registerMode
        ? await user.register(
            _username.text.trim(),
            _email.text.trim().isEmpty ? _username.text.trim() : _email.text.trim(),
            _password.text,
          )
        : await user.login(_username.text.trim(), _password.text);
    if (!mounted) return;
    setState(() => _busy = false);
    if (err != null) {
      setState(() => _error = err);
      return;
    }
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final user = context.watch<UserProvider>();
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom, left: 16, right: 16, top: 24),
      child: user.isLoggedIn ? _loggedInView(user) : _loginView(user),
    );
  }

  Widget _loggedInView(UserProvider user) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(user.name ?? user.username ?? 'Reporter', style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold)),
      if (user.email != null) Text(user.email!, style: TextStyle(color: Colors.grey[600])),
      const SizedBox(height: 8),
      Chip(
        avatar: Icon(user.isEditor ? Icons.rate_review : Icons.edit_note, size: 18, color: const Color(0xFFCC0000)),
        label: Text(user.isEditor ? 'Editor' : 'Reporter'),
        backgroundColor: const Color(0xFFCC0000).withValues(alpha: 0.1),
      ),
      const SizedBox(height: 16),
      const Text('Signed in with GoDaddy API (JWT)', style: TextStyle(fontSize: 12)),
      const SizedBox(height: 24),
      SizedBox(
        width: double.infinity,
        child: OutlinedButton(
          onPressed: _busy ? null : () async {
            setState(() => _busy = true);
            await user.logout();
            if (mounted) Navigator.pop(context);
          },
          child: const Text('Sign Out'),
        ),
      ),
      const SizedBox(height: 8),
      SizedBox(
        width: double.infinity,
        child: TextButton(
          onPressed: _busy ? null : () async {
            final confirmed = await showDialog<bool>(
              context: context,
              builder: (ctx) => AlertDialog(
                title: const Text('Delete account?'),
                content: const Text(
                  'This permanently removes your account and synced data from our servers. '
                  'Published stories may remain anonymized in the public archive.',
                ),
                actions: [
                  TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
                  TextButton(
                    onPressed: () => Navigator.pop(ctx, true),
                    child: const Text('Delete', style: TextStyle(color: Colors.red)),
                  ),
                ],
              ),
            );
            if (confirmed != true || !mounted) return;
            setState(() { _busy = true; _error = null; });
            final messenger = ScaffoldMessenger.of(context);
            final err = await user.deleteAccount();
            if (!mounted) return;
            setState(() => _busy = false);
            if (err != null) {
              setState(() => _error = err);
              return;
            }
            Navigator.pop(context);
            messenger.showSnackBar(const SnackBar(content: Text('Account deleted')));
          },
          child: const Text('Delete Account', style: TextStyle(color: Colors.red)),
        ),
      ),
      if (_error != null) Padding(padding: const EdgeInsets.only(top: 8), child: Text(_error!, style: const TextStyle(color: Colors.red, fontSize: 12))),
    ],
  );

  Widget _loginView(UserProvider user) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(_registerMode ? 'Create account' : 'Sign in', style: const TextStyle(fontSize: 24, fontWeight: FontWeight.bold)),
      const SizedBox(height: 8),
      const Text('Use email as username to sync submissions and to-do list.', style: TextStyle(fontSize: 13)),
      const SizedBox(height: 16),
      TextField(controller: _username, decoration: const InputDecoration(labelText: 'Username / Email'), keyboardType: TextInputType.emailAddress),
      if (_registerMode) ...[
        const SizedBox(height: 12),
        TextField(controller: _email, decoration: const InputDecoration(labelText: 'Email (optional)'), keyboardType: TextInputType.emailAddress),
      ],
      const SizedBox(height: 12),
      TextField(controller: _password, decoration: const InputDecoration(labelText: 'Password'), obscureText: true),
      if (_error != null) Padding(padding: const EdgeInsets.only(top: 8), child: Text(_error!, style: const TextStyle(color: Colors.red, fontSize: 12))),
      const SizedBox(height: 20),
      SizedBox(
        width: double.infinity,
        child: FilledButton(
          onPressed: _busy ? null : () => _submit(user),
          child: _busy
              ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
              : Text(_registerMode ? 'Create Account' : 'Sign In'),
        ),
      ),
      TextButton(
        onPressed: _busy ? null : () => setState(() { _registerMode = !_registerMode; _error = null; }),
        child: Text(_registerMode ? 'Already have an account? Sign in' : 'New reporter? Create account'),
      ),
    ],
  );
}

class _ReportMediaItem {
  _ReportMediaItem({
    required this.path,
    required this.name,
    required this.kind,
  });

  final String path;
  final String name;
  final String kind; // photo | video | audio
  String? url; // set after upload to /v1/media/upload/
}

class SubmitPage extends StatefulWidget {
  const SubmitPage({super.key});
  @override
  State<SubmitPage> createState() => _SubmitPageState();
}

class _SubmitPageState extends State<SubmitPage> with SingleTickerProviderStateMixin {
  late TabController _tabs;
  final _form = GlobalKey<FormState>();
  final _title = TextEditingController();
  final _subhead = TextEditingController();
  final _body = TextEditingController();
  final _loc = TextEditingController();
  String _cat = 'World';
  bool _busy = false;
  Future<StoryFeed>? _myStories;
  bool _wasLoggedIn = false;
  bool _settingsApplied = false;
  AppStateProvider? _appState;
  int _composeTab = 0; // 0 write, 1 preview
  VoidCallback? _draftListener;
  final List<_ReportMediaItem> _media = [];
  final List<String> _links = [];
  int? _liveTruth;
  String? _liveTruthRationale;
  bool _truthBusy = false;
  String _storyLang = 'en';
  String _format = 'news';
  final Set<String> _targets = {'online'};
  final Set<String> _translateTargets = {};
  final Map<String, Map<String, String>> _translations = {};
  List<String> _tags = [];
  String? _aiBusy;
  String? _uploadStatus;
  String? _notice;
  bool _noticeIsError = false;
  final AudioRecorder _recorder = AudioRecorder();
  bool _recording = false;

  @override
  void initState() {
    super.initState();
    _wasLoggedIn = AuthStore.accessToken != null;
    _tabs = TabController(length: 2, vsync: this);
    _tabs.addListener(_onReportTabChanged);
    _draftListener = () { if (mounted) setState(() {}); };
    _title.addListener(_draftListener!);
    _subhead.addListener(_draftListener!);
    _body.addListener(_draftListener!);
    _loc.addListener(_draftListener!);
  }

  void _onReportTabChanged() {
    if (_tabs.indexIsChanging) return;
    if (_tabs.index == 1) _loadMyStories();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final user = context.read<UserProvider>();
    final tabCount = user.isEditor ? 3 : 2;
    if (_tabs.length != tabCount) {
      final idx = _tabs.index;
      _tabs.dispose();
      _tabs = TabController(length: tabCount, vsync: this, initialIndex: idx.clamp(0, tabCount - 1));
    }
    if (!_settingsApplied) {
      _settingsApplied = true;
      final settings = context.read<SettingsProvider>();
      _cat = _categoryLabelFromKey(settings.defaultCategory);
      if (kStoryLanguages.containsKey(settings.language)) _storyLang = settings.language;
    }
    final app = context.read<AppStateProvider>();
    if (!identical(_appState, app)) {
      _appState?.removeListener(_onAppHandoff);
      _appState = app;
      app.addListener(_onAppHandoff);
    }
    final loggedIn = user.isLoggedIn;
    user.syncAuthFromStore();
    if (loggedIn != _wasLoggedIn) {
      _wasLoggedIn = loggedIn;
      _loadMyStories();
    }
  }

  void _onAppHandoff() {
    if (!mounted || _appState == null) return;
    final draft = _appState!.takeReportDraft();
    if (draft != null) {
      if (draft['body'] != null) _body.text = draft['body']!;
      if (draft['title'] != null) _title.text = draft['title']!;
      if (draft['subhead'] != null) _subhead.text = draft['subhead']!;
      if (draft['location'] != null) _loc.text = draft['location']!;
      if (draft['category'] != null) _cat = _categoryLabelFromKey(draft['category']!);
      setState(() => _composeTab = 0);
    }
    final subTab = _appState!.takeReportSubTab();
    if (subTab != null && subTab < _tabs.length) {
      _tabs.animateTo(subTab);
    }
  }

  @override
  void dispose() {
    _appState?.removeListener(_onAppHandoff);
    _tabs.removeListener(_onReportTabChanged);
    if (_draftListener != null) {
      _title.removeListener(_draftListener!);
      _subhead.removeListener(_draftListener!);
      _body.removeListener(_draftListener!);
      _loc.removeListener(_draftListener!);
    }
    _tabs.dispose();
    _title.dispose();
    _subhead.dispose();
    _body.dispose();
    _loc.dispose();
    _recorder.dispose();
    super.dispose();
  }

  Future<void> _loadMyStories() async {
    final token = AuthStore.accessToken;
    if (token == null || token.isEmpty) {
      if (!mounted) return;
      setState(() => _myStories = Future.value(const StoryFeed(items: [], source: 'sample')));
      return;
    }
    final future = Api.fetchMySubmissions();
    if (!mounted) return;
    setState(() => _myStories = future);
    try {
      await future;
      if (mounted) context.read<UserProvider>().syncAuthFromStore();
    } catch (_) {}
  }

  Map<String, String> _draftMap() {
    final body = _body.text.trim();
    final words = body.isEmpty ? 0 : body.split(RegExp(r'\s+')).where((w) => w.isNotEmpty).length;
    final readMin = words == 0 ? 1 : (words / 200).ceil().clamp(1, 99);
    String? risk;
    if (body.length >= 10) {
      final r = NarrativeAnalyzer.analyzeLocal(body);
      risk = '${r.riskLabel} (${r.riskPercent}% · ${r.evidence.length} flags)';
    }
    final user = context.read<UserProvider>();
    return {
      'title': _title.text.trim(),
      'subhead': _subhead.text.trim(),
      'body': body,
      'category': _cat.toLowerCase(),
      'location': _loc.text.trim(),
      'words': '$words',
      'readMin': '$readMin',
      'byline': user.isLoggedIn ? (user.name ?? user.username ?? 'Staff Report') : 'Staff Report',
      'language': _storyLang,
      if (risk != null) 'risk': risk,
    };
  }

  void _showNotice(String message, {bool error = false}) {
    if (!mounted) return;
    setState(() {
      _notice = message;
      _noticeIsError = error;
    });
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(message),
      backgroundColor: error ? Colors.red : Colors.green,
    ));
  }

  String _friendlyError(Object e) => e.toString().replaceFirst('Exception: ', '');

  Future<void> _runAssist(String action) async {
    final title = _title.text.trim();
    final body = _body.text.trim();
    if (body.length < (action == 'expand' ? 10 : 20)) {
      _showNotice('Write at least a few sentences in Details first', error: true);
      return;
    }
    setState(() => _aiBusy = action);
    try {
      final r = await Api.writingAssist(action: action, title: title, body: body, language: _storyLang);
      if (!mounted) return;
      final result = r['result']?.toString().trim() ?? '';
      final suggestions = (r['suggestions'] is List)
          ? (r['suggestions'] as List).map((e) => e.toString()).where((e) => e.trim().isNotEmpty).toList()
          : <String>[];
      switch (action) {
        case 'headline':
          if (suggestions.isEmpty) throw Exception('No headline ideas returned — try again');
          final pick = await showModalBottomSheet<String>(
            context: context,
            builder: (ctx) => SafeArea(
              child: ListView(
                shrinkWrap: true,
                children: [
                  const ListTile(title: Text('Pick a headline', style: TextStyle(fontWeight: FontWeight.bold))),
                  ...suggestions.map((h) => ListTile(
                        leading: const Icon(Icons.title),
                        title: Text(h, textDirection: storyTextDirection(_storyLang), style: storyTextStyle(_storyLang)),
                        onTap: () => Navigator.pop(ctx, h),
                      )),
                ],
              ),
            ),
          );
          if (pick != null) setState(() => _title.text = pick);
        case 'summary':
          setState(() => _subhead.text = result);
          _showNotice('Subhead written — edit it if needed');
        case 'tags':
          setState(() => _tags = suggestions.isNotEmpty ? suggestions : result.split(',').map((e) => e.trim()).toList());
          _showNotice('${_tags.length} tags added');
        case 'social':
          await Clipboard.setData(ClipboardData(text: result));
          _showNotice('Social post copied to clipboard');
        default:
          if (result.isEmpty) throw Exception('AI returned no text — try again');
          final previous = _body.text;
          final ok = await showDialog<bool>(
            context: context,
            builder: (ctx) => AlertDialog(
              title: Text(action == 'proofread'
                  ? 'Proofread version'
                  : action == 'blog'
                      ? 'Blog version'
                      : 'Story draft from notes'),
              content: SingleChildScrollView(
                child: Text(result, textDirection: storyTextDirection(_storyLang), style: storyTextStyle(_storyLang)),
              ),
              actions: [
                TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Keep mine')),
                FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Use this')),
              ],
            ),
          );
          if (ok == true && mounted) {
            setState(() {
              _body.text = result;
              if (action == 'blog') {
                _format = 'blog';
                _targets.add('blog');
              }
            });
            _refreshLocalTruth();
            ScaffoldMessenger.of(context).showSnackBar(SnackBar(
              content: const Text('Details replaced'),
              action: SnackBarAction(label: 'Undo', onPressed: () => setState(() => _body.text = previous)),
            ));
          }
      }
      if (mounted && _noticeIsError) setState(() => _notice = null);
    } catch (e) {
      _showNotice(_friendlyError(e), error: true);
    } finally {
      if (mounted) setState(() => _aiBusy = null);
    }
  }

  Future<void> _runTranslate() async {
    final targets = _translateTargets.where((t) => t != _storyLang).take(5).toList();
    if (targets.isEmpty) {
      _showNotice('Pick at least one language to translate into', error: true);
      return;
    }
    if (_title.text.trim().isEmpty && _body.text.trim().isEmpty) {
      _showNotice('Write a headline or details first', error: true);
      return;
    }
    setState(() => _aiBusy = 'translate');
    try {
      final out = await Api.translateStory(
        title: _title.text.trim(),
        subhead: _subhead.text.trim(),
        body: _body.text.trim(),
        sourceLanguage: _storyLang,
        targets: targets,
      );
      if (!mounted) return;
      setState(() => _translations.addAll(out));
      _showNotice('Translated into ${out.keys.map(storyLanguageLabel).join(', ')}');
    } catch (e) {
      _showNotice(_friendlyError(e), error: true);
    } finally {
      if (mounted) setState(() => _aiBusy = null);
    }
  }

  Future<void> _toggleRecording() async {
    try {
      if (_recording) {
        final path = await _recorder.stop();
        setState(() => _recording = false);
        if (path != null && path.isNotEmpty) {
          final stamp = DateTime.now().millisecondsSinceEpoch;
          setState(() => _media.add(_ReportMediaItem(path: path, name: 'voice-$stamp.m4a', kind: 'audio')));
          _showNotice('Recording attached — tap the text icon to turn it into words');
        }
        return;
      }
      if (!await _recorder.hasPermission()) {
        _showNotice('Microphone permission is off — enable it in system Settings', error: true);
        return;
      }
      final dir = await getTemporaryDirectory();
      final path = '${dir.path}/voice-${DateTime.now().millisecondsSinceEpoch}.m4a';
      await _recorder.start(const RecordConfig(encoder: AudioEncoder.aacLc), path: path);
      setState(() => _recording = true);
    } catch (e) {
      setState(() => _recording = false);
      _showNotice('Recorder: ${_friendlyError(e)}', error: true);
    }
  }

  Future<void> _transcribe(_ReportMediaItem m) async {
    setState(() => _aiBusy = 'transcribe');
    try {
      final r = await Api.uploadMedia(path: m.path, name: m.name, transcribe: true, language: _storyLang);
      final text = r['text']?.toString().trim() ?? '';
      if (!mounted) return;
      setState(() {
        m.url = r['url']?.toString();
        if (text.isNotEmpty) {
          _body.text = _body.text.trim().isEmpty ? text : '${_body.text.trim()}\n\n$text';
        }
      });
      if (text.isEmpty) {
        _showNotice(r['warning']?.toString() ?? 'No speech detected in this clip', error: true);
      } else {
        _refreshLocalTruth();
        _showNotice('Voice converted to text in Details');
      }
    } catch (e) {
      _showNotice('Voice to text: ${_friendlyError(e)}', error: true);
    } finally {
      if (mounted) setState(() => _aiBusy = null);
    }
  }

  Future<void> _addLink() async {
    final ctrl = TextEditingController();
    final url = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Attach a web link'),
        content: TextField(
          controller: ctrl,
          keyboardType: TextInputType.url,
          autofocus: true,
          decoration: const InputDecoration(hintText: 'https://… (YouTube, source article, live stream)'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, ctrl.text.trim()), child: const Text('Attach')),
        ],
      ),
    );
    ctrl.dispose();
    if (url == null || url.isEmpty) return;
    final uri = Uri.tryParse(url.startsWith('http') ? url : 'https://$url');
    if (uri == null || uri.host.isEmpty) {
      _showNotice('That does not look like a web address', error: true);
      return;
    }
    setState(() => _links.add(uri.toString()));
  }

  Future<List<String>> _uploadPendingMedia() async {
    final pending = _media.where((m) => m.url == null).toList();
    for (var i = 0; i < pending.length; i++) {
      final m = pending[i];
      setState(() => _uploadStatus = 'Uploading ${m.kind} ${i + 1}/${pending.length}…');
      try {
        final r = await Api.uploadMedia(path: m.path, name: m.name);
        m.url = r['url']?.toString();
      } catch (e) {
        throw Exception('Could not upload ${m.name}: ${_friendlyError(e)}');
      }
    }
    if (mounted) setState(() => _uploadStatus = null);
    return [..._media.map((m) => m.url).whereType<String>(), ..._links];
  }

  String _blogHtml(Map<String, dynamic> story) {
    final lang = _langCode(story['language']?.toString());
    final dir = isRtlLanguage(lang) ? 'rtl' : 'ltr';
    final media = (story['media_urls'] as List? ?? []).map((u) {
      final url = _escapeHtml('$u');
      final lower = url.toLowerCase();
      if (RegExp(r'\.(jpg|jpeg|png|webp|gif)$').hasMatch(lower)) return '<img src="$url" alt="" style="max-width:100%">';
      if (RegExp(r'\.(mp3|m4a|aac|wav|ogg|opus)$').hasMatch(lower)) return '<audio controls src="$url"></audio>';
      if (RegExp(r'\.(mp4|mov|m4v|webm)$').hasMatch(lower)) return '<video controls src="$url" style="max-width:100%"></video>';
      return '<p><a href="$url">$url</a></p>';
    }).join('\n');
    final tags = (story['tags'] as List? ?? []).map((t) => '#${_escapeHtml('$t')}').join(' ');
    return '''
<article lang="$lang" dir="$dir">
  <h1>${_escapeHtml('${story['title'] ?? ''}')}</h1>
  ${(story['subhead'] ?? '').toString().isNotEmpty ? '<p><em>${_escapeHtml('${story['subhead']}')}</em></p>' : ''}
  <p><small>${_escapeHtml('${story['byline'] ?? kPublisherName}')} · ${_escapeHtml('${story['location'] ?? ''}')}</small></p>
  $media
  ${_formatBodyHtml('${story['body'] ?? ''}')}
  ${tags.isNotEmpty ? '<p>$tags</p>' : ''}
  <p><small>Published with $kPublisherName</small></p>
</article>''';
  }

  Future<void> _showBlogReady(Map<String, dynamic> story) async {
    final html = _blogHtml(story);
    final text = [
      story['title'],
      if ((story['subhead'] ?? '').toString().isNotEmpty) story['subhead'],
      story['body'],
      ...(story['media_urls'] as List? ?? []),
    ].join('\n\n');
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Blog post ready'),
        content: const Text(
          'Your story was sent for editor review. Copy it as HTML for WordPress / Blogger / Medium, '
          'or share the text now.',
        ),
        actions: [
          TextButton(
            onPressed: () async {
              await Clipboard.setData(ClipboardData(text: html));
              if (ctx.mounted) Navigator.pop(ctx);
              _showNotice('Blog HTML copied');
            },
            child: const Text('Copy HTML'),
          ),
          Builder(
            builder: (btn) => FilledButton.icon(
              onPressed: () {
                shareAppText(btn, text);
                Navigator.pop(ctx);
              },
              icon: const Icon(Icons.share),
              label: const Text('Share'),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _submitStory() async {
    final titleOk = _title.text.trim().isNotEmpty;
    final bodyOk = _body.text.trim().length >= 20;
    if (!titleOk && bodyOk) {
      // Local reports often typed into Details first — promote first line to Headline.
      _title.text = _storyDisplayTitle({'title': '', 'body': _body.text.trim()});
    }
    if (_title.text.trim().isEmpty || !bodyOk) {
      _showNotice('Add a Headline (or write Details first — we can copy it up) and at least 20 characters',
          error: true);
      setState(() => _composeTab = 0);
      return;
    }
    final user = context.read<UserProvider>();
    final app = context.read<AppStateProvider>();
    if (_recording) await _toggleRecording();
    setState(() {
      _busy = true;
      _notice = null;
    });
    try {
      final mediaUrls = await _uploadPendingMedia();
      final payload = <String, dynamic>{
        'title': _title.text.trim(),
        'subhead': _subhead.text.trim(),
        'body': _body.text.trim(),
        'category': _cat.toLowerCase(),
        'location': _loc.text.trim(),
        'media_urls': mediaUrls,
        'language': _storyLang,
        'story_format': _format,
        'publish_targets': _targets.toList(),
        'tags': _tags,
        'translations': _translations,
        if (user.isLoggedIn) 'byline': user.name ?? user.username ?? '',
        'source': 'citizen_app',
      };
      final result = await Api.submit(payload);
      if (!mounted) return;
      final data = result['data'] is Map ? Map<String, dynamic>.from(result['data'] as Map) : result;
      final story = {...payload, ...data};
      final submittedTruth = _truth(data['truth_index']);
      if (_targets.contains('newspaper')) _addStoryToEdition(story);
      final status = data['status']?.toString() ?? 'pending';
      _showNotice(
        '${status == 'published' ? 'Published' : 'Sent for editor review'}'
        '${submittedTruth != null ? ' · Truth Index $submittedTruth%' : ''}'
        ' · ${_targets.map((t) => kPublishTargets[t]).join(', ')}',
      );
      final wantsBlog = _targets.contains('blog');
      _title.clear();
      _subhead.clear();
      _body.clear();
      _loc.clear();
      _media.clear();
      _links.clear();
      _translations.clear();
      _translateTargets.clear();
      _tags = [];
      _liveTruth = null;
      _liveTruthRationale = null;
      _loadMyStories();
      app.requestRefresh();
      setState(() {});
      if (wantsBlog) await _showBlogReady(story);
    } catch (e) {
      final msg = _friendlyError(e);
      _showNotice(
        msg.contains('401') || msg.toLowerCase().contains('token')
            ? 'Session expired — sign out and sign in again, then retry.'
            : msg,
        error: true,
      );
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _uploadStatus = null;
        });
      }
    }
  }

  void _wrapBodySelection(String before, String after) {
    final sel = _body.selection;
    final text = _body.text;
    if (sel.isValid && sel.end > sel.start) {
      final selected = text.substring(sel.start, sel.end);
      _body.text = text.replaceRange(sel.start, sel.end, '$before$selected$after');
      _body.selection = TextSelection.collapsed(offset: sel.start + before.length + selected.length + after.length);
    } else {
      final pos = sel.isValid ? sel.baseOffset : text.length;
      _body.text = '${text.substring(0, pos)}$before$after${text.substring(pos)}';
      _body.selection = TextSelection.collapsed(offset: pos + before.length);
    }
    setState(() {});
  }

  void _insertBodyBlock(String block) {
    final text = _body.text;
    final pos = _body.selection.isValid ? _body.selection.baseOffset : text.length;
    final prefix = text.isEmpty || pos == 0 ? '' : (text.substring(0, pos).endsWith('\n\n') ? '' : '\n\n');
    _body.text = '${text.substring(0, pos)}$prefix$block${text.substring(pos)}';
    setState(() {});
  }

  String _previewHtml() => buildNewspaperHtml(draft: _draftMap());

  Widget _verticalEditTools() {
    return _verticalToolStrip(
      children: [
        _verticalToolButton(
          icon: Icons.title,
          tooltip: 'Copy selection → Headline',
          onPressed: () {
            final sel = _body.selection;
            String text;
            if (sel.isValid && sel.end > sel.start) {
              text = _body.text.substring(sel.start, sel.end).trim();
            } else {
              text = _body.text.trim().split('\n').firstWhere((l) => l.trim().isNotEmpty, orElse: () => '').trim();
            }
            if (text.isEmpty) {
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(content: Text('Select text in Details, or write a first line, then tap again')),
              );
              return;
            }
            if (text.length > 120) text = '${text.substring(0, 117)}…';
            setState(() => _title.text = text);
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(content: Text('Headline updated from Details'), backgroundColor: Colors.green),
            );
          },
        ),
        _verticalToolButton(
          icon: Icons.text_fields,
          tooltip: 'Insert Headline into Details',
          onPressed: () {
            final h = _title.text.trim();
            if (h.isEmpty) {
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(content: Text('Write a Headline first')),
              );
              return;
            }
            final lead = '$h\n\n';
            if (!_body.text.startsWith(h)) {
              setState(() => _body.text = '$lead${_body.text}');
            }
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(content: Text('Headline copied into Details')),
            );
          },
        ),
        _verticalToolButton(
          icon: Icons.format_clear,
          tooltip: 'Trim + Title Case headline',
          onPressed: () => setState(() {
            _title.text = _titleCase(_title.text.trim());
            _subhead.text = _subhead.text.trim();
            _body.text = _body.text.trim().replaceAll(RegExp(r'\n{3,}'), '\n\n');
            _loc.text = _loc.text.trim();
          }),
        ),
        _verticalToolButton(icon: Icons.location_on_outlined, tooltip: 'Dateline', onPressed: () {
          final loc = _loc.text.trim().isEmpty ? 'LOCAL' : _loc.text.trim().toUpperCase();
          final insert = '$loc — ';
          if (!_body.text.startsWith(insert)) {
            setState(() => _body.text = '$insert${_body.text}');
          }
        }),
        _verticalToolButton(icon: Icons.format_quote, tooltip: 'Quote block', onPressed: () => _wrapBodySelection('"', '"')),
        _verticalToolButton(icon: Icons.subtitles_outlined, tooltip: 'New paragraph', onPressed: () => _insertBodyBlock('\n\n')),
        _verticalToolButton(icon: Icons.content_copy, tooltip: 'Copy headline', onPressed: () {
          final t = _title.text.trim().isNotEmpty ? _title.text.trim() : _body.text;
          Clipboard.setData(ClipboardData(text: t));
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Headline copied to clipboard')),
          );
        }),
        _verticalToolButton(icon: Icons.analytics_outlined, tooltip: 'Analyze narrative', onPressed: () {
          final text = '${_title.text}\n${_body.text}'.trim();
          context.read<AppStateProvider>().goToTab(kTabInsights, insightsAnalyzeText: text.isEmpty ? null : text);
        }),
        _verticalToolButton(icon: Icons.search, tooltip: 'Discover stories', onPressed: () => context.read<AppStateProvider>().goToTab(kTabSearch)),
        _verticalToolButton(icon: Icons.article_outlined, tooltip: 'Daily edition', onPressed: () => context.read<AppStateProvider>().goToTab(kTabPapers)),
        _verticalToolButton(icon: Icons.public_outlined, tooltip: 'World feed', onPressed: () => context.read<AppStateProvider>().goToTab(kTabWorld)),
      ],
    );
  }

  void _refreshLocalTruth() {
    final text = '${_title.text}\n${_body.text}'.trim();
    if (text.length < 20) {
      setState(() {
        _liveTruth = null;
        _liveTruthRationale = null;
      });
      return;
    }
    final analysis = NarrativeAnalyzer.analyzeLocal(text);
    // Invert narrative risk into a rough truth estimate for live preview.
    final truth = (100 - (analysis.riskPercent * 0.55)).round().clamp(40, 95);
    setState(() {
      _liveTruth = truth;
      _liveTruthRationale =
          'Live estimate from writing quality (${analysis.riskLabel}). Tap “Check with AI” for server Truth Index.';
    });
  }

  Future<void> _checkTruthWithAi() async {
    final title = _title.text.trim();
    final body = _body.text.trim();
    if (title.isEmpty || body.length < 20) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Add headline + details (20+ chars) first')),
      );
      return;
    }
    setState(() => _truthBusy = true);
    try {
      final r = await Api.analyzeText(title: title, body: body);
      final ti = _truth(r['truth_index']);
      if (!mounted) return;
      setState(() {
        _liveTruth = ti;
        _liveTruthRationale = r['truth_rationale']?.toString() ??
            r['summary']?.toString() ??
            'Server AI Truth Index';
      });
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('AI check failed: $e'), backgroundColor: Colors.orange),
      );
      _refreshLocalTruth();
    } finally {
      if (mounted) setState(() => _truthBusy = false);
    }
  }

  Future<void> _pickPhoto({bool camera = false}) async {
    try {
      final picker = ImagePicker();
      final file = await picker.pickImage(
        source: camera ? ImageSource.camera : ImageSource.gallery,
        maxWidth: 1920,
        imageQuality: 85,
      );
      if (file == null) return;
      setState(() {
        _media.add(_ReportMediaItem(path: file.path, name: file.name, kind: 'photo'));
      });
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Photo: $e')));
    }
  }

  Future<void> _pickVideo({bool camera = false}) async {
    try {
      final picker = ImagePicker();
      final file = await picker.pickVideo(
        source: camera ? ImageSource.camera : ImageSource.gallery,
        maxDuration: const Duration(minutes: 3),
      );
      if (file == null) return;
      setState(() {
        _media.add(_ReportMediaItem(path: file.path, name: file.name, kind: 'video'));
      });
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Video: $e')));
    }
  }

  Future<void> _pickAudio() async {
    try {
      final result = await FilePicker.platform.pickFiles(type: FileType.audio);
      if (result == null || result.files.isEmpty) return;
      final f = result.files.first;
      final path = f.path;
      if (path == null) return;
      setState(() {
        _media.add(_ReportMediaItem(path: path, name: f.name, kind: 'audio'));
      });
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Audio: $e')));
    }
  }

  Widget _truthPreviewCard() {
    final ti = _liveTruth;
    return Card(
      color: (ti == null
              ? Colors.blueGrey
              : ti >= 80
                  ? Colors.green
                  : ti >= 60
                      ? Colors.orange
                      : Colors.red)
          .withValues(alpha: 0.08),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.verified_user, size: 18, color: Color(0xFFCC0000)),
                const SizedBox(width: 8),
                const Expanded(
                  child: Text('AI Truth Index', style: TextStyle(fontWeight: FontWeight.bold)),
                ),
                if (ti != null) _TruthBadge(truth: ti),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              _liveTruthRationale ??
                  'Write a headline and details — Truth Index preview appears here before you submit.',
              style: TextStyle(fontSize: 12, color: Colors.grey[700]),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              children: [
                OutlinedButton.icon(
                  onPressed: _truthBusy ? null : _checkTruthWithAi,
                  icon: _truthBusy
                      ? const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2))
                      : const Icon(Icons.psychology_outlined, size: 18),
                  label: Text(_truthBusy ? 'Checking…' : 'Check with AI'),
                ),
                TextButton(
                  onPressed: _refreshLocalTruth,
                  child: const Text('Refresh estimate'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _noticeBanner() {
    final color = _noticeIsError ? Colors.red : Colors.green;
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.fromLTRB(12, 8, 4, 8),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: color.withValues(alpha: 0.4)),
      ),
      child: Row(
        children: [
          Icon(_noticeIsError ? Icons.error_outline : Icons.check_circle_outline, color: color, size: 20),
          const SizedBox(width: 8),
          Expanded(child: Text(_notice ?? '', style: TextStyle(color: color.shade700, fontSize: 13))),
          IconButton(
            icon: const Icon(Icons.close, size: 18),
            onPressed: () => setState(() => _notice = null),
          ),
        ],
      ),
    );
  }

  Widget _publishSettingsCard() {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(AppLocalizations.of(context).t('publish'), style: const TextStyle(fontWeight: FontWeight.bold)),
            const SizedBox(height: 8),
            DropdownButtonFormField<String>(
              key: ValueKey('lang-$_storyLang'),
              initialValue: _storyLang,
              isExpanded: true,
              decoration: InputDecoration(
                labelText: AppLocalizations.of(context).t('storyLanguage'),
                border: const OutlineInputBorder(),
                isDense: true,
                prefixIcon: const Icon(Icons.translate),
              ),
              items: kStoryLanguages.entries
                  .map((e) => DropdownMenuItem(
                        value: e.key,
                        child: Text('${e.value}  ·  ${e.key.toUpperCase()}${isRtlLanguage(e.key) ? '  (RTL)' : ''}'),
                      ))
                  .toList(),
              onChanged: (v) => setState(() {
                _storyLang = v ?? 'en';
                _translateTargets.remove(_storyLang);
                _translations.remove(_storyLang);
              }),
            ),
            const SizedBox(height: 10),
            Text(AppLocalizations.of(context).t('format'), style: TextStyle(fontSize: 12, color: Theme.of(context).hintColor)),
            Wrap(
              spacing: 6,
              children: kStoryFormats.entries
                  .map((e) => ChoiceChip(
                        label: Text(e.value),
                        selected: _format == e.key,
                        onSelected: (_) => setState(() {
                          _format = e.key;
                          if (e.key == 'blog' || e.key == 'opinion') _targets.add('blog');
                        }),
                      ))
                  .toList(),
            ),
            const SizedBox(height: 6),
            Text(AppLocalizations.of(context).t('publishTo'), style: TextStyle(fontSize: 12, color: Theme.of(context).hintColor)),
            Wrap(
              spacing: 6,
              children: kPublishTargets.entries
                  .map((e) => FilterChip(
                        avatar: Icon(
                          e.key == 'online'
                              ? Icons.public
                              : e.key == 'blog'
                                  ? Icons.article_outlined
                                  : Icons.newspaper,
                          size: 16,
                        ),
                        label: Text(AppLocalizations.of(context).t(e.key)),
                        selected: _targets.contains(e.key),
                        onSelected: (on) => setState(() {
                          if (on) {
                            _targets.add(e.key);
                          } else if (_targets.length > 1) {
                            _targets.remove(e.key);
                          }
                        }),
                      ))
                  .toList(),
            ),
            if (_tags.isNotEmpty) ...[
              const SizedBox(height: 6),
              Wrap(
                spacing: 6,
                runSpacing: -6,
                children: _tags
                    .map((t) => InputChip(
                          label: Text('#$t'),
                          onDeleted: () => setState(() => _tags = [..._tags]..remove(t)),
                        ))
                    .toList(),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _aiChip(String action, IconData icon, String label, bool loggedIn) {
    final busy = _aiBusy == action;
    return ActionChip(
      avatar: busy
          ? const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2))
          : Icon(icon, size: 16),
      label: Text(label),
      onPressed: !loggedIn || _aiBusy != null || _busy ? null : () => _runAssist(action),
    );
  }

  Widget _smartToolsCard(bool loggedIn) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.auto_awesome, size: 18, color: Color(0xFFCC0000)),
                const SizedBox(width: 8),
                Expanded(child: Text(AppLocalizations.of(context).t('smartTools'), style: const TextStyle(fontWeight: FontWeight.bold))),
                Text(storyLanguageLabel(_storyLang), style: TextStyle(fontSize: 12, color: Theme.of(context).hintColor)),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              loggedIn
                  ? 'AI works in the story language. You always review before anything changes.'
                  : 'Sign in (World tab → profile icon) to use AI writing tools.',
              style: TextStyle(fontSize: 12, color: Theme.of(context).hintColor),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                _aiChip('expand', Icons.notes, 'Notes → story', loggedIn),
                _aiChip('headline', Icons.title, 'Headlines', loggedIn),
                _aiChip('summary', Icons.short_text, 'Subhead', loggedIn),
                _aiChip('proofread', Icons.spellcheck, 'Proofread', loggedIn),
                _aiChip('blog', Icons.article_outlined, 'Blog version', loggedIn),
                _aiChip('tags', Icons.sell_outlined, 'Tags', loggedIn),
                _aiChip('social', Icons.campaign_outlined, 'Social post', loggedIn),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _translateCard(bool loggedIn) {
    const quick = ['en', 'ur', 'ar', 'hi', 'bn', 'pa', 'es', 'fr', 'zh', 'tr'];
    final options = {...quick, ..._translateTargets}.where((c) => c != _storyLang).toList();
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.g_translate, size: 18, color: Color(0xFFCC0000)),
                const SizedBox(width: 8),
                Expanded(child: Text(AppLocalizations.of(context).t('translateMore'), style: const TextStyle(fontWeight: FontWeight.bold))),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              'Pick up to 5. Readers see a language switcher on the story.',
              style: TextStyle(fontSize: 12, color: Theme.of(context).hintColor),
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 6,
              runSpacing: -4,
              children: [
                ...options.map((c) => FilterChip(
                      label: Text(storyLanguageLabel(c)),
                      selected: _translateTargets.contains(c),
                      onSelected: (on) => setState(() {
                        if (!on) {
                          _translateTargets.remove(c);
                        } else if (_translateTargets.length < 5) {
                          _translateTargets.add(c);
                        }
                      }),
                    )),
                ActionChip(
                  avatar: const Icon(Icons.add, size: 16),
                  label: const Text('More'),
                  onPressed: () async {
                    final pick = await showModalBottomSheet<String>(
                      context: context,
                      builder: (ctx) => SafeArea(
                        child: ListView(
                          children: kStoryLanguages.entries
                              .where((e) => e.key != _storyLang)
                              .map((e) => ListTile(
                                    title: Text(e.value),
                                    trailing: Text(e.key.toUpperCase()),
                                    onTap: () => Navigator.pop(ctx, e.key),
                                  ))
                              .toList(),
                        ),
                      ),
                    );
                    if (pick != null && _translateTargets.length < 5) setState(() => _translateTargets.add(pick));
                  },
                ),
              ],
            ),
            const SizedBox(height: 6),
            FilledButton.tonalIcon(
              onPressed: !loggedIn || _aiBusy != null || _busy || _translateTargets.isEmpty ? null : _runTranslate,
              icon: _aiBusy == 'translate'
                  ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(Icons.translate),
              label: Text(_aiBusy == 'translate' ? 'Translating…' : AppLocalizations.of(context).t('translate')),
            ),
            ..._translations.entries.map((e) {
              final t = e.value;
              return ExpansionTile(
                tilePadding: EdgeInsets.zero,
                leading: const Icon(Icons.check_circle, color: Colors.green, size: 20),
                title: Text(storyLanguageLabel(e.key)),
                subtitle: Text(
                  t['title'] ?? '',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textDirection: storyTextDirection(e.key),
                  style: storyTextStyle(e.key, const TextStyle(fontSize: 12)),
                ),
                trailing: IconButton(
                  icon: const Icon(Icons.delete_outline),
                  tooltip: 'Remove translation',
                  onPressed: () => setState(() => _translations.remove(e.key)),
                ),
                children: [
                  Directionality(
                    textDirection: storyTextDirection(e.key),
                    child: Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: Text(
                        [t['title'], t['subhead'], t['body']].where((x) => (x ?? '').isNotEmpty).join('\n\n'),
                        style: storyTextStyle(e.key),
                      ),
                    ),
                  ),
                ],
              );
            }),
          ],
        ),
      ),
    );
  }

  Widget _mediaAttachCard() {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(AppLocalizations.of(context).t('mediaAttach'), style: const TextStyle(fontWeight: FontWeight.bold)),
            const SizedBox(height: 4),
            Text(
              'Files upload when you submit (photos 10 MB, audio 25 MB, video 48 MB). '
              'Record a voice note and turn it into text in any language.',
              style: TextStyle(fontSize: 12, color: Theme.of(context).hintColor),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                OutlinedButton.icon(
                  onPressed: () => _pickPhoto(),
                  icon: const Icon(Icons.photo_library_outlined),
                  label: const Text('Photo'),
                ),
                OutlinedButton.icon(
                  onPressed: () => _pickPhoto(camera: true),
                  icon: const Icon(Icons.photo_camera_outlined),
                  label: const Text('Camera'),
                ),
                OutlinedButton.icon(
                  onPressed: () => _pickVideo(),
                  icon: const Icon(Icons.video_library_outlined),
                  label: const Text('Video'),
                ),
                OutlinedButton.icon(
                  onPressed: () => _pickVideo(camera: true),
                  icon: const Icon(Icons.videocam_outlined),
                  label: const Text('Record video'),
                ),
                OutlinedButton.icon(
                  onPressed: _pickAudio,
                  icon: const Icon(Icons.audio_file_outlined),
                  label: const Text('Audio file'),
                ),
                FilledButton.tonalIcon(
                  onPressed: _toggleRecording,
                  style: _recording ? FilledButton.styleFrom(backgroundColor: Colors.red, foregroundColor: Colors.white) : null,
                  icon: Icon(_recording ? Icons.stop : Icons.mic),
                  label: Text(AppLocalizations.of(context).t(_recording ? 'stopRecording' : 'recordVoice')),
                ),
                OutlinedButton.icon(
                  onPressed: _addLink,
                  icon: const Icon(Icons.link),
                  label: const Text('Web link'),
                ),
              ],
            ),
            if (_media.isNotEmpty || _links.isNotEmpty) ...[
              const SizedBox(height: 8),
              ..._media.asMap().entries.map((e) {
                final m = e.value;
                final icon = m.kind == 'video'
                    ? Icons.videocam
                    : m.kind == 'audio'
                        ? Icons.audiotrack
                        : Icons.image;
                return ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(icon, color: const Color(0xFFCC0000)),
                  title: Text(m.name, maxLines: 1, overflow: TextOverflow.ellipsis),
                  subtitle: Text('${m.kind.toUpperCase()}${m.url != null ? ' · uploaded' : ''}'),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (m.kind == 'audio' || m.kind == 'video')
                        IconButton(
                          tooltip: 'Voice to text (${storyLanguageLabel(_storyLang)})',
                          icon: _aiBusy == 'transcribe'
                              ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                              : const Icon(Icons.text_snippet_outlined),
                          onPressed: _aiBusy != null || _busy ? null : () => _transcribe(m),
                        ),
                      IconButton(
                        icon: const Icon(Icons.close),
                        onPressed: _busy ? null : () => setState(() => _media.removeAt(e.key)),
                      ),
                    ],
                  ),
                );
              }),
              ..._links.asMap().entries.map((e) => ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.link, color: Color(0xFFCC0000)),
                    title: Text(e.value, maxLines: 1, overflow: TextOverflow.ellipsis),
                    subtitle: const Text('LINK'),
                    trailing: IconButton(
                      icon: const Icon(Icons.close),
                      onPressed: () => setState(() => _links.removeAt(e.key)),
                    ),
                  )),
            ],
          ],
        ),
      ),
    );
  }

  Widget _releaseJournalCard() {
    return Card(
      color: const Color(0xFFCC0000).withValues(alpha: 0.06),
      child: ListTile(
        leading: const Icon(Icons.newspaper, color: Color(0xFFCC0000)),
        title: const Text('Release local journal'),
        subtitle: const Text('Papers → Preview → Generate PDF → Share with readers'),
        trailing: const Icon(Icons.chevron_right),
        onTap: () => context.read<AppStateProvider>().goToTab(kTabPapers),
      ),
    );
  }

  Widget _composeStatsLine() {
    final body = _body.text;
    final words = body.trim().isEmpty ? 0 : body.trim().split(RegExp(r'\s+')).where((w) => w.isNotEmpty).length;
    final chars = body.length;
    final readMin = (words / 200).ceil().clamp(1, 99);
    NarrativeAnalysisResult? analysis;
    if (body.trim().length >= 10) {
      analysis = NarrativeAnalyzer.analyzeLocal(body.trim());
    }
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Text(
        analysis != null
            ? '$words words · $chars chars · ~$readMin min read · ${analysis.riskLabel} ${analysis.riskPercent}%'
            : '$words words · $chars chars · ~$readMin min read',
        style: TextStyle(fontSize: 12, color: Colors.grey[600], fontWeight: FontWeight.w500),
      ),
    );
  }

  static const _reportCategories = ['World', 'Politics', 'Business', 'Tech', 'Science', 'Health', 'Sports', 'Entertainment', 'Local'];

  @override
  Widget build(BuildContext context) {
    final user = context.watch<UserProvider>();
    final loggedIn = user.isLoggedIn;
    final tabs = <Tab>[
      Tab(text: AppLocalizations.of(context).t('submit'), icon: const Icon(Icons.edit_note)),
      Tab(text: AppLocalizations.of(context).t('myStories'), icon: const Icon(Icons.list_alt)),
      if (user.isEditor) Tab(text: AppLocalizations.of(context).t('review'), icon: const Icon(Icons.rate_review)),
    ];
    return Scaffold(
    appBar: AppBar(
      title: const Row(
        children: [
          Icon(Icons.edit_note, color: Color(0xFFCC0000), size: 22),
          SizedBox(width: 8),
          Text('Report', style: TextStyle(fontWeight: FontWeight.bold)),
        ],
      ),
      bottom: TabBar(
        controller: _tabs,
        tabs: tabs,
        labelColor: const Color(0xFFCC0000),
        indicatorColor: const Color(0xFFCC0000),
      ),
    ),
    body: TabBarView(
      controller: _tabs,
      children: [
        _reporterSubmitForm(loggedIn, user),
        _mySubmissionsList(loggedIn),
        if (user.isEditor) const EditorReviewPanel(),
      ],
    ),
  );
  }

  Widget _reporterSubmitForm(bool loggedIn, UserProvider user) => SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Form(
        key: _form,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (!loggedIn)
              Card(
                color: const Color(0xFFCC0000).withValues(alpha: 0.06),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                  side: BorderSide(color: const Color(0xFFCC0000).withValues(alpha: 0.15)),
                ),
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(
                          color: const Color(0xFFCC0000).withValues(alpha: 0.1),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: const Icon(Icons.login, color: Color(0xFFCC0000), size: 20),
                      ),
                      const SizedBox(width: 12),
                      const Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('Sign in to track submissions', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                            SizedBox(height: 2),
                            Text('World tab → profile icon', style: TextStyle(fontSize: 11, color: Colors.grey)),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            SegmentedButton<int>(
              segments: [
                ButtonSegment(value: 0, label: Text(AppLocalizations.of(context).t('write')), icon: const Icon(Icons.edit)),
                ButtonSegment(value: 1, label: Text(AppLocalizations.of(context).t('preview')), icon: const Icon(Icons.newspaper)),
              ],
              selected: {_composeTab},
              onSelectionChanged: (s) => setState(() => _composeTab = s.first),
            ),
            const SizedBox(height: 12),
            if (_composeTab == 0) ...[
              _composeStatsLine(),
              const SizedBox(height: 12),
              _publishSettingsCard(),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                key: ValueKey(_cat),
                initialValue: _reportCategories.contains(_cat) ? _cat : 'Local',
                decoration: InputDecoration(
                  labelText: AppLocalizations.of(context).t('category'),
                  border: const OutlineInputBorder(),
                  isDense: true,
                ),
                items: _reportCategories
                    .map((c) => DropdownMenuItem(value: c, child: Text(c)))
                    .toList(),
                onChanged: (v) => setState(() => _cat = v ?? 'Local'),
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _title,
                textDirection: storyTextDirection(_storyLang),
                style: storyTextStyle(_storyLang, const TextStyle(fontSize: 17, fontWeight: FontWeight.w600)),
                decoration: InputDecoration(labelText: AppLocalizations.of(context).t('headline'), border: const OutlineInputBorder()),
                validator: (v) => v?.isEmpty == true ? 'Required' : null,
                onChanged: (_) => _refreshLocalTruth(),
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _subhead,
                textDirection: storyTextDirection(_storyLang),
                style: storyTextStyle(_storyLang),
                decoration: InputDecoration(
                  labelText: AppLocalizations.of(context).t('subhead'),
                  border: const OutlineInputBorder(),
                  hintText: 'One-line summary under the headline',
                ),
              ),
              const SizedBox(height: 12),
              TextFormField(controller: _loc, decoration: InputDecoration(labelText: AppLocalizations.of(context).t('location'), border: const OutlineInputBorder())),
              const SizedBox(height: 12),
              _truthPreviewCard(),
              const SizedBox(height: 12),
              _mediaAttachCard(),
              const SizedBox(height: 12),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: _verticalEditTools(),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: TextFormField(
                      controller: _body,
                      maxLines: 12,
                      textDirection: storyTextDirection(_storyLang),
                      style: storyTextStyle(_storyLang),
                      decoration: InputDecoration(
                        labelText: AppLocalizations.of(context).t('details'),
                        alignLabelWithHint: true,
                        border: const OutlineInputBorder(),
                        hintText: 'Lead paragraph, quotes, and facts…',
                      ),
                      validator: (v) => (v?.length ?? 0) < 20 ? 'Min 20 chars' : null,
                      onChanged: (_) {
                        _refreshLocalTruth();
                        setState(() {});
                      },
                    ),
                  ),
                ],
              ),
              Padding(
                padding: const EdgeInsets.only(left: 52, top: 4),
                child: Text(
                  'T = copy Details → Headline · TT = paste Headline into Details',
                  style: TextStyle(fontSize: 11, color: Colors.grey[600]),
                ),
              ),
              const SizedBox(height: 12),
              _smartToolsCard(loggedIn),
              const SizedBox(height: 12),
              _translateCard(loggedIn),
              const SizedBox(height: 12),
              _releaseJournalCard(),
            ] else ...[
              Row(
                children: [
                  const Expanded(
                    child: Text('Advanced newspaper preview', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
                  ),
                  IconButton(
                    icon: const Icon(Icons.fullscreen),
                    tooltip: 'Full screen',
                    onPressed: () => _openNewspaperPreview(context, html: _previewHtml()),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              _InlineNewspaperPreview(html: _previewHtml()),
              const SizedBox(height: 8),
              Text(
                'Live preview updates as you type. Switch to Write to edit.',
                style: TextStyle(fontSize: 12, color: Colors.grey[600]),
              ),
            ],
            const SizedBox(height: 16),
            if (_notice != null) _noticeBanner(),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                SizedBox(
                  width: double.infinity,
                  height: 50,
                  child: FilledButton.icon(
                    onPressed: _busy || _aiBusy != null ? null : _submitStory,
                    icon: _busy ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white)) : const Icon(Icons.send),
                    label: Text(_busy ? (_uploadStatus ?? 'Sending...') : 'Submit for ${_targets.map((t) => kPublishTargets[t]).join(' + ')}',
                        maxLines: 1, overflow: TextOverflow.ellipsis),
                  ),
                ),
                OutlinedButton(
                  onPressed: _busy
                      ? null
                      : () => setState(() {
                            _title.text = 'Local park cleanup draws volunteers';
                            _subhead.text = 'Volunteers plant trees and clear litter along the main trail';
                            _loc.text = 'Springfield';
                            _body.text =
                                'SPRINGFIELD — More than 40 residents joined a Saturday cleanup at the community park. '
                                'Volunteers cleared litter and planted native trees along the main trail.';
                            _cat = 'Local';
                          }),
                  child: const Text('Sample'),
                ),
                OutlinedButton.icon(
                  onPressed: () => _openNewspaperPreview(context, html: _previewHtml(), title: 'Story Preview'),
                  icon: const Icon(Icons.newspaper),
                  label: const Text('Full preview'),
                ),
              ],
            ),
          ],
        ),
      ),
    );

  Widget _mySubmissionsList(bool loggedIn) => SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (!loggedIn)
            const Card(
              child: ListTile(
                leading: Icon(Icons.login),
                title: Text('Sign in to see your submissions'),
                subtitle: Text('World tab → profile icon'),
              ),
            )
          else if (_myStories == null)
            const Card(
              child: ListTile(
                leading: Icon(Icons.list_alt),
                title: Text('Open this tab to load your submissions'),
              ),
            )
          else
            FutureBuilder<StoryFeed>(
              future: _myStories,
              builder: (c, s) {
                if (s.connectionState != ConnectionState.done) {
                  return const Padding(padding: EdgeInsets.all(16), child: Center(child: CircularProgressIndicator()));
                }
                if (s.hasError) return Text('Could not load: ${s.error}');
                final items = s.data?.items ?? [];
                if (items.isEmpty) return const Text('No submissions yet.');
                return Column(
                  children: items.map((story) {
                    final status = story['status']?.toString() ?? 'pending';
                    final ti = _truth(story['truth_index']);
                    final rationale = story['truth_rationale']?.toString() ?? '';
                    return Card(
                      child: ListTile(
                        title: Text(story['title']?.toString() ?? ''),
                        subtitle: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const SizedBox(height: 4),
                            Text('Status: $status'),
                            if (ti != null) ...[
                              const SizedBox(height: 4),
                              Row(
                                children: [
                                  _TruthBadge(truth: ti),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      rationale.isEmpty ? 'Truth Index after submit' : rationale,
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(fontSize: 11, color: Colors.grey[600]),
                                    ),
                                  ),
                                ],
                              ),
                            ] else
                              Text('Truth Index: pending', style: TextStyle(fontSize: 11, color: Colors.grey[600])),
                          ],
                        ),
                        isThreeLine: true,
                        trailing: const Icon(Icons.chevron_right),
                        onTap: () => _openStory(context, story),
                      ),
                    );
                  }).toList(),
                );
              },
            ),
        ],
      ),
    );
}

class EditorReviewPanel extends StatefulWidget {
  const EditorReviewPanel({super.key});
  @override
  State<EditorReviewPanel> createState() => _EditorReviewPanelState();
}

class _EditorReviewPanelState extends State<EditorReviewPanel> {
  late Future<StoryFeed> _pending;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  void _reload() => setState(() {
        _pending = Api.fetchPendingStories();
      });

  Future<void> _moderate(Map<String, dynamic> story, String status) async {
    final id = story['id'];
    final messenger = ScaffoldMessenger.of(context);
    try {
      await Api.moderateStory(id, status: status);
      if (!mounted) return;
      messenger.showSnackBar(SnackBar(
        content: Text(status == 'published' ? 'Story published' : 'Story rejected'),
        backgroundColor: status == 'published' ? Colors.green : Colors.orange,
      ));
      context.read<AppStateProvider>().requestRefresh();
      _reload();
    } catch (e) {
      if (!mounted) return;
      messenger.showSnackBar(SnackBar(
        content: Text(e.toString().replaceFirst('Exception: ', '')),
        backgroundColor: Colors.red,
      ));
    }
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<StoryFeed>(
      future: _pending,
      builder: (context, snap) {
        if (snap.connectionState != ConnectionState.done) {
          return const Column(
            children: [
              LinearProgressIndicator(minHeight: 3),
              Expanded(child: Center(child: Text('Loading review queue…'))),
            ],
          );
        }
        if (snap.hasError) {
          return Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.error_outline, color: Colors.red, size: 36),
                  const SizedBox(height: 8),
                  Text(
                    snap.error.toString().replaceFirst('Exception: ', ''),
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 12),
                  OutlinedButton.icon(onPressed: _reload, icon: const Icon(Icons.refresh), label: const Text('Retry')),
                ],
              ),
            ),
          );
        }
        final items = snap.data?.items ?? [];
        if (items.isEmpty) {
          return Center(
            child: TextButton.icon(
              onPressed: _reload,
              icon: const Icon(Icons.refresh),
              label: const Text('No pending stories to review — refresh'),
            ),
          );
        }
        return ListView.builder(
          padding: const EdgeInsets.all(12),
          itemCount: items.length,
          itemBuilder: (_, i) {
            final story = items[i];
            final ti = _truth(story['truth_index']);
            final body = story['body']?.toString() ?? '';
            return Card(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      story['title']?.toString() ?? '',
                      textDirection: storyTextDirection(story['language']?.toString()),
                      style: storyTextStyle(
                        story['language']?.toString(),
                        const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                      ),
                    ),
                    const SizedBox(height: 4),
                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      children: [
                        storyLanguageLabel(story['language']?.toString()),
                        kStoryFormats[story['story_format']?.toString()] ?? 'News',
                        ...((story['publish_targets'] as List?)?.map((t) => kPublishTargets['$t'] ?? '$t') ??
                            const ['Online newspaper']),
                        if (story['translations'] is Map && (story['translations'] as Map).isNotEmpty)
                          '+${(story['translations'] as Map).length} translations',
                      ]
                          .map((label) => Container(
                                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                                decoration: BoxDecoration(
                                  color: const Color(0xFFCC0000).withValues(alpha: 0.08),
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                child: Text(label, style: const TextStyle(fontSize: 11)),
                              ))
                          .toList(),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '${story['category'] ?? ''} · ${story['location'] ?? ''}${ti != null ? ' · Truth $ti%' : ''}',
                      style: TextStyle(color: Colors.grey[600], fontSize: 12),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      body.length > 160 ? '${body.substring(0, 160)}…' : body,
                      textDirection: storyTextDirection(story['language']?.toString()),
                      style: storyTextStyle(story['language']?.toString()),
                      maxLines: 4,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        TextButton.icon(
                          onPressed: () => _openStory(context, story),
                          icon: const Icon(Icons.visibility),
                          label: const Text('View'),
                        ),
                        const Spacer(),
                        FilledButton.icon(
                          onPressed: () => _moderate(story, 'published'),
                          icon: const Icon(Icons.check),
                          label: const Text('Publish'),
                        ),
                        const SizedBox(width: 8),
                        OutlinedButton.icon(
                          onPressed: () => _moderate(story, 'rejected'),
                          icon: const Icon(Icons.close, color: Colors.red),
                          label: const Text('Reject', style: TextStyle(color: Colors.red)),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }
}

class PdfPage extends StatefulWidget {
  const PdfPage({super.key});
  @override
  State<PdfPage> createState() => _PdfPageState();
}

class _PdfPageState extends State<PdfPage> with SingleTickerProviderStateMixin {
  late TabController _tabs;
  Future<EditionPreviewBundle>? _previewBundle;
  Future<PdfGenerationResult>? _pdfResult;
  PdfGenerationResult? _lastPdf;
  AppStateProvider? _appState;
  int _lastFeedRefresh = 0;
  NewspaperLayoutStyle _newspaperLayout = NewspaperLayoutStyle.standard;
  Set<int> _selectedIds = EditionSelectionStore.loadSelectedIds();

  @override
  void initState() {
    super.initState();
    _tabs = TabController(length: 3, vsync: this);
    final saved = Hive.box('settings').get('newspaperLayout')?.toString();
    _newspaperLayout = NewspaperLayoutStyle.fromKey(saved);
    _reloadEdition();
  }

  void _setLayout(NewspaperLayoutStyle layout) {
    setState(() => _newspaperLayout = layout);
    Hive.box('settings').put('newspaperLayout', layout.name);
  }

  Future<void> _showEditionCustomize() async {
    final paperCtrl = TextEditingController(text: EditionCustomizeStore.paperName);
    final tagCtrl = TextEditingController(text: EditionCustomizeStore.tagline);
    final footCtrl = TextEditingController(text: EditionCustomizeStore.footer);
    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) => Padding(
        padding: EdgeInsets.fromLTRB(16, 8, 16, 16 + MediaQuery.viewInsetsOf(ctx).bottom),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text('Customize edition header', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 18)),
            const SizedBox(height: 6),
            Text(
              'Change masthead text for the Newspaper preview. Layout style chips switch the template; story text is edited in Report.',
              style: TextStyle(fontSize: 12, color: Colors.grey[600]),
            ),
            const SizedBox(height: 12),
            TextField(controller: paperCtrl, decoration: const InputDecoration(labelText: 'Paper name', border: OutlineInputBorder())),
            const SizedBox(height: 10),
            TextField(controller: tagCtrl, decoration: const InputDecoration(labelText: 'Edition tagline', border: OutlineInputBorder())),
            const SizedBox(height: 10),
            TextField(controller: footCtrl, decoration: const InputDecoration(labelText: 'Footer note', border: OutlineInputBorder())),
            const SizedBox(height: 14),
            FilledButton(
              onPressed: () {
                EditionCustomizeStore.save(
                  paperName: paperCtrl.text,
                  tagline: tagCtrl.text,
                  footer: footCtrl.text,
                );
                Navigator.pop(ctx, true);
              },
              child: const Text('Save & refresh preview'),
            ),
          ],
        ),
      ),
    );
    paperCtrl.dispose();
    tagCtrl.dispose();
    footCtrl.dispose();
    if (saved == true && mounted) setState(() {});
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final app = context.read<AppStateProvider>();
    if (!identical(_appState, app)) {
      _appState?.removeListener(_onFeedRefresh);
      _appState = app;
      _lastFeedRefresh = app.feedRefresh;
      app.addListener(_onFeedRefresh);
    }
  }

  void _onFeedRefresh() {
    if (!mounted || _appState == null) return;
    if (_appState!.feedRefresh != _lastFeedRefresh) {
      _lastFeedRefresh = _appState!.feedRefresh;
      _reloadEdition();
    }
    final papersTab = _appState!.takePapersSubTab();
    if (papersTab != null && papersTab >= 0 && papersTab < _tabs.length) {
      _tabs.animateTo(papersTab);
      setState(() {
        _selectedIds = EditionSelectionStore.loadSelectedIds();
      });
    }
  }

  void _reloadEdition() {
    setState(() {
      _previewBundle = Api.fetchEditionPreviewBundle();
    });
    _previewBundle?.then((bundle) {
      if (!mounted) return;
      if (_selectedIds.isEmpty && bundle.pool.isNotEmpty) {
        setState(() {
          _selectedIds = bundle.published
              .map((s) => int.tryParse('${s['id']}'))
              .whereType<int>()
              .toSet();
          EditionSelectionStore.saveSelectedIds(_selectedIds);
        });
      }
    });
  }

  int? _storyId(Map<String, dynamic> story) => int.tryParse('${story['id']}');

  void _persistSelection() => EditionSelectionStore.saveSelectedIds(_selectedIds);

  void _toggleStorySelection(Map<String, dynamic> story, bool selected) {
    final id = _storyId(story);
    if (id == null) return;
    setState(() {
      if (selected) {
        _selectedIds.add(id);
      } else {
        _selectedIds.remove(id);
      }
      _persistSelection();
    });
  }

  void _selectStories(Iterable<Map<String, dynamic>> stories) {
    setState(() {
      for (final s in stories) {
        final id = _storyId(s);
        if (id != null) _selectedIds.add(id);
      }
      _persistSelection();
    });
  }

  void _clearSelection() {
    setState(() {
      _selectedIds.clear();
      _persistSelection();
    });
  }

  ({List<Map<String, dynamic>> edition, List<Map<String, dynamic>> pending}) _selectedForNewspaper(
    List<Map<String, dynamic>> pool,
  ) {
    final selected = pool.where((s) => _selectedIds.contains(_storyId(s))).toList();
    final edition = selected
        .where((s) => (s['status']?.toString().toLowerCase() ?? '') == 'published')
        .toList();
    final pending = selected
        .where((s) => (s['status']?.toString().toLowerCase() ?? '') == 'pending')
        .toList();
    return (edition: edition, pending: pending);
  }

  Future<void> _generate() async {
    final bundle = await _previewBundle;
    if (!mounted || bundle == null) return;
    final split = _selectedForNewspaper(bundle.pool);
    final total = split.edition.length + split.pending.length;
    if (total == 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Select at least one story in Preview, then generate PDF')),
      );
      return;
    }
    final html = buildNewspaperHtml(
      editionStories: split.edition,
      pendingStories: split.pending,
      layout: _newspaperLayout,
      paperName: EditionCustomizeStore.paperName,
      editionTagline: EditionCustomizeStore.tagline,
      editionFooter: EditionCustomizeStore.footer,
    );
    setState(() {
      _pdfResult = _generateLocalEditionPdf(html, total);
    });
    try {
      final result = await _pdfResult;
      if (!mounted || result == null) return;
      setState(() => _lastPdf = result);
      context.read<AppStateProvider>().requestRefresh();
    } catch (_) {}
  }

  @override
  void dispose() {
    _appState?.removeListener(_onFeedRefresh);
    _tabs.dispose();
    super.dispose();
  }

  Widget _previewTruthSummary(List<Map<String, dynamic>> pdfStories, List<Map<String, dynamic>> excluded) {
    final all = [...pdfStories, ...excluded];
    final truthVals = all.map((e) => _truth(e['truth_index'])).whereType<int>().toList();
    final avg = truthVals.isEmpty ? 0.0 : truthVals.reduce((a, b) => a + b) / truthVals.length;
    final lowCount = excluded.length;
    return Card(
      color: const Color(0xFFCC0000).withValues(alpha: 0.06),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Row(
              children: [
                Icon(Icons.verified, color: Color(0xFFCC0000), size: 20),
                SizedBox(width: 8),
                Text('AI Truth Index', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
              ],
            ),
            const SizedBox(height: 8),
            if (truthVals.isEmpty)
              Text('No truth scores yet — scores appear after stories are analyzed on submit.', style: TextStyle(fontSize: 12, color: Colors.grey[700]))
            else ...[
              Row(
                children: [
                  if (avg > 0) ...[
                    _TruthBadge(truth: avg.round()),
                    const SizedBox(width: 10),
                    Text('edition average', style: TextStyle(fontSize: 12, color: Colors.grey[700])),
                  ],
                ],
              ),
              const SizedBox(height: 8),
              Text(
                'PDF includes published stories with Truth Index ≥ $kPdfTruthMin%. '
                '${lowCount > 0 ? '$lowCount published ${lowCount == 1 ? 'story is' : 'stories are'} below that threshold.' : 'All published stories qualify.'}',
                style: const TextStyle(fontSize: 12, height: 1.4),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _storyTile(
    BuildContext context,
    Map<String, dynamic> story,
    int index, {
    bool pending = false,
    bool excluded = false,
    bool isEditor = false,
    bool showSelection = false,
    bool isSelected = false,
    ValueChanged<bool>? onSelectionChanged,
    String? sourceLabel,
  }) {
    final ti = _truth(story['truth_index']);
    final rationale = story['truth_rationale']?.toString() ?? '';
    final cat = story['category']?.toString() ?? '';
    final loc = story['location']?.toString() ?? '';
    return Card(
      color: pending
          ? Colors.orange.withValues(alpha: 0.06)
          : excluded
              ? Colors.red.withValues(alpha: 0.04)
              : null,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(8, 8, 8, 4),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (showSelection)
                  Padding(
                    padding: const EdgeInsets.only(right: 4, top: 4),
                    child: Checkbox(
                      value: isSelected,
                      activeColor: const Color(0xFFCC0000),
                      onChanged: onSelectionChanged == null
                          ? null
                          : (v) => onSelectionChanged(v ?? false),
                    ),
                  ),
                CircleAvatar(
                  backgroundColor: pending
                      ? Colors.orange
                      : excluded
                          ? Colors.red.shade300
                          : const Color(0xFFCC0000),
                  child: Text('${index + 1}', style: const TextStyle(color: Colors.white, fontSize: 12)),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        story['title']?.toString() ?? 'Untitled',
                        style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
                      ),
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 6,
                        runSpacing: 4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          if (ti != null) _TruthBadge(truth: ti),
                          if (pending)
                            _editionStatusChip('Pending review', Colors.orange)
                          else if (excluded)
                            _editionStatusChip('Not in PDF', Colors.red)
                          else
                            _editionStatusChip('In PDF', Colors.green),
                          if (cat.isNotEmpty)
                            Text(cat, style: TextStyle(fontSize: 11, color: Colors.grey[600])),
                          if (loc.isNotEmpty)
                            Text('· $loc', style: TextStyle(fontSize: 11, color: Colors.grey[600])),
                          if (sourceLabel != null)
                            Text('· $sourceLabel', style: TextStyle(fontSize: 11, color: Colors.grey[600])),
                        ],
                      ),
                      if (rationale.isNotEmpty) ...[
                        const SizedBox(height: 6),
                        Text(
                          rationale,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 11, color: Colors.grey[700], height: 1.3),
                        ),
                      ],
                    ],
                  ),
                ),
                _storyCuratorTools(
                  context,
                  story: story,
                  onChanged: _reloadEdition,
                  showPublish: pending && isEditor,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _editionStatusChip(String label, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color.withValues(alpha: 0.35)),
      ),
      child: Text(label, style: TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: color)),
    );
  }

  Widget _previewTab(bool isEditor) {
    return FutureBuilder<EditionPreviewBundle>(
      future: _previewBundle,
      builder: (context, snap) {
        if (snap.connectionState != ConnectionState.done) {
          return const Column(
            children: [
              LinearProgressIndicator(minHeight: 3),
              Expanded(child: Center(child: Text('Loading edition preview…'))),
            ],
          );
        }
        if (snap.hasError) {
          return Center(child: Text('Could not load edition: ${snap.error}'));
        }
        final bundle = snap.data ?? const EditionPreviewBundle(published: [], excluded: [], pending: []);
        final published = bundle.published;
        final excluded = bundle.excluded;
        final pending = bundle.pending;
        final selectedCount = bundle.pool.where((s) => _selectedIds.contains(_storyId(s))).length;
        Widget selectionTile(
          Map<String, dynamic> story,
          int index, {
          bool pendingStory = false,
          bool excludedStory = false,
          required String source,
        }) =>
            _storyTile(
              context,
              story,
              index,
              pending: pendingStory,
              excluded: excludedStory,
              isEditor: isEditor,
              showSelection: true,
              isSelected: _selectedIds.contains(_storyId(story)),
              onSelectionChanged: (v) => _toggleStorySelection(story, v),
              sourceLabel: source,
            );
        return ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Card(
              color: const Color(0xFFCC0000).withValues(alpha: 0.08),
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('Select stories for newspaper', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
                    const SizedBox(height: 6),
                    Text(
                      'Check World feed stories, reporter submissions, and pending reports. '
                      '$selectedCount selected — open Newspaper tab to preview, then Generate PDF.',
                      style: const TextStyle(fontSize: 12),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                FilterChip(
                  label: Text('Select feed (${published.length + excluded.length})'),
                  onSelected: (_) => _selectStories([...published, ...excluded]),
                ),
                FilterChip(
                  label: Text('Select pending (${pending.length})'),
                  onSelected: (_) => _selectStories(pending),
                ),
                FilterChip(
                  label: const Text('Select recommended'),
                  onSelected: (_) => _selectStories(published),
                ),
                FilterChip(
                  label: const Text('Clear all'),
                  onSelected: (_) => _clearSelection(),
                ),
              ],
            ),
            const SizedBox(height: 12),
            _previewTruthSummary(published, excluded),
            const SizedBox(height: 16),
            Text('World feed — recommended (Truth ≥ $kPdfTruthMin%)', style: const TextStyle(fontWeight: FontWeight.bold)),
            const SizedBox(height: 8),
            if (published.isEmpty)
              const Padding(
                padding: EdgeInsets.only(bottom: 16),
                child: Text('No published stories meet the Truth Index threshold yet. Check excluded stories below or approve pending items in Report → Review.'),
              )
            else
              ...published.asMap().entries.map(
                (e) => selectionTile(e.value, e.key, source: 'World feed'),
              ),
            if (excluded.isNotEmpty) ...[
              const SizedBox(height: 20),
              Text('World feed — below Truth threshold', style: const TextStyle(fontWeight: FontWeight.bold)),
              const SizedBox(height: 4),
              Text(
                'You can still add these to the newspaper by checking them.',
                style: TextStyle(fontSize: 12, color: Colors.grey[600]),
              ),
              const SizedBox(height: 8),
              ...excluded.asMap().entries.map(
                (e) => selectionTile(e.value, e.key, excludedStory: true, source: 'World feed'),
              ),
            ],
            if (pending.isNotEmpty) ...[
              const SizedBox(height: 20),
              Text('Reporter submissions — pending review', style: const TextStyle(fontWeight: FontWeight.bold)),
              const SizedBox(height: 4),
              Text(
                'Select to preview in the newspaper. Publish from Report → Review before sharing the final PDF.',
                style: TextStyle(fontSize: 12, color: Colors.grey[600]),
              ),
              const SizedBox(height: 8),
              ...pending.asMap().entries.map(
                (e) => selectionTile(e.value, e.key, pendingStory: true, source: 'Reporter submit'),
              ),
            ],
            const SizedBox(height: 16),
            const Text('Edit edition content', style: TextStyle(fontWeight: FontWeight.bold)),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                FilledButton.tonalIcon(
                  onPressed: () => context.read<AppStateProvider>().goToTab(1, reportSubTab: 0),
                  icon: const Icon(Icons.edit_note),
                  label: const Text('Add story'),
                ),
                if (isEditor)
                  FilledButton.tonalIcon(
                    onPressed: () => context.read<AppStateProvider>().goToTab(1, reportSubTab: 2),
                    icon: const Icon(Icons.rate_review),
                    label: const Text('Review queue'),
                  ),
                OutlinedButton.icon(
                  onPressed: _reloadEdition,
                  icon: const Icon(Icons.refresh),
                  label: const Text('Refresh preview'),
                ),
                FilledButton.icon(
                  onPressed: selectedCount == 0 ? null : () => _tabs.animateTo(1),
                  icon: const Icon(Icons.newspaper),
                  label: Text('Newspaper ($selectedCount)'),
                ),
              ],
            ),
          ],
        );
      },
    );
  }

  Widget _generateTab() {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Container(
          padding: const EdgeInsets.all(24),
          decoration: BoxDecoration(
            gradient: const LinearGradient(colors: [Color(0xFFCC0000), Color(0xFF990000)]),
            borderRadius: BorderRadius.circular(16),
            boxShadow: [BoxShadow(color: const Color(0xFFCC0000).withValues(alpha: 0.3), blurRadius: 16, offset: const Offset(0, 6))],
          ),
          child: Row(
            children: [
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.15), borderRadius: BorderRadius.circular(12)),
                child: const Icon(Icons.picture_as_pdf, size: 36, color: Colors.white),
              ),
              const SizedBox(width: 16),
              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Daily Edition PDF', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 18)),
                    SizedBox(height: 4),
                    Text('Build printable newspaper from selected stories', style: TextStyle(color: Colors.white70, fontSize: 13)),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        if (_pdfResult != null)
          FutureBuilder<PdfGenerationResult>(
            future: _pdfResult,
            builder: (c, s) {
              if (s.connectionState != ConnectionState.done) {
                return const Padding(padding: EdgeInsets.all(32), child: Center(child: CircularProgressIndicator()));
              }
              if (s.hasError) {
                return Card(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      children: [
                        const Icon(Icons.error, color: Colors.red, size: 48),
                        const SizedBox(height: 16),
                        Text('$s.error'),
                      ],
                    ),
                  ),
                );
              }
              final data = s.data!;
              return Card(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    children: [
                      const Icon(Icons.check_circle, color: Colors.green, size: 48),
                      const SizedBox(height: 16),
                      Text(data.message, textAlign: TextAlign.center),
                      if (data.storiesCount != null) ...[
                        const SizedBox(height: 8),
                        Text('${data.storiesCount} stories in PDF', style: TextStyle(color: Colors.grey[600])),
                      ],
                      const SizedBox(height: 16),
                      FilledButton.icon(
                        onPressed: () => _openPdfResult(context, data),
                        icon: const Icon(Icons.visibility),
                        label: const Text('Preview / Open PDF'),
                      ),
                      const SizedBox(height: 8),
                      TextButton.icon(
                        onPressed: _generate,
                        icon: const Icon(Icons.refresh),
                        label: const Text('Regenerate PDF'),
                      ),
                    ],
                  ),
                ),
              );
            },
          )
        else
          Card(
            child: Padding(
              padding: const EdgeInsets.all(32),
              child: Column(
                children: [
                  const Icon(Icons.picture_as_pdf, size: 64, color: Colors.grey),
                  const SizedBox(height: 16),
                  const Text('Select stories in Preview, preview layout in Newspaper, then generate PDF from your selection'),
                  const SizedBox(height: 24),
                  FilledButton.icon(
                    onPressed: _generate,
                    icon: const Icon(Icons.auto_awesome),
                    label: const Text('Generate Now'),
                  ),
                ],
              ),
            ),
          ),
        if (_lastPdf != null && _pdfResult == null) ...[
          const SizedBox(height: 12),
          OutlinedButton.icon(
            onPressed: () => _openPdfResult(context, _lastPdf!),
            icon: const Icon(Icons.picture_as_pdf),
            label: const Text('Open last generated PDF'),
          ),
        ],
      ],
    );
  }

  Widget _verticalLayoutPicker() {
    return _verticalToolStrip(
      width: 44,
      children: NewspaperLayoutStyle.values
          .map(
            (layout) => _verticalToolButton(
              icon: layout.icon,
              tooltip: layout.label,
              selected: _newspaperLayout == layout,
              onPressed: () => _setLayout(layout),
            ),
          )
          .toList(),
    );
  }

  Widget _editionActionTools({required VoidCallback onFullscreen}) {
    return _verticalToolStrip(
      children: [
        _verticalToolButton(icon: Icons.tune, tooltip: 'Customize masthead', onPressed: _showEditionCustomize),
        _verticalToolButton(
          icon: Icons.edit_note,
          tooltip: 'Edit stories',
          onPressed: () => context.read<AppStateProvider>().goToTab(kTabReport, reportSubTab: 0),
        ),
        _verticalToolButton(icon: Icons.search, tooltip: 'Search & pick', onPressed: () => context.read<AppStateProvider>().goToTab(kTabSearch, searchPickMode: true)),
        _verticalToolButton(icon: Icons.insights, tooltip: 'Truth analytics', onPressed: () => context.read<AppStateProvider>().goToTab(kTabInsights)),
        _verticalToolButton(icon: Icons.public_outlined, tooltip: 'World feed', onPressed: () => context.read<AppStateProvider>().goToTab(kTabWorld)),
        _verticalToolButton(icon: Icons.list_alt, tooltip: 'Preview list', onPressed: () => _tabs.animateTo(0)),
        _verticalToolButton(icon: Icons.refresh, tooltip: 'Refresh edition', onPressed: _reloadEdition),
        _verticalToolButton(icon: Icons.fullscreen, tooltip: 'Full screen', onPressed: onFullscreen),
      ],
    );
  }

  Widget _newspaperTab() {
    return FutureBuilder<EditionPreviewBundle>(
      future: _previewBundle,
      builder: (context, snap) {
        if (snap.connectionState != ConnectionState.done) {
          return const Column(
            children: [
              LinearProgressIndicator(minHeight: 3),
              Expanded(child: Center(child: Text('Building newspaper…'))),
            ],
          );
        }
        if (snap.hasError) {
          return Center(child: Text('Could not load edition: ${snap.error}'));
        }
        final bundle = snap.data ?? const EditionPreviewBundle(published: [], excluded: [], pending: []);
        final split = _selectedForNewspaper(bundle.pool);
        final html = buildNewspaperHtml(
          editionStories: split.edition,
          pendingStories: split.pending,
          layout: _newspaperLayout,
          paperName: EditionCustomizeStore.paperName,
          editionTagline: EditionCustomizeStore.tagline,
          editionFooter: EditionCustomizeStore.footer,
        );
        final total = split.edition.length + split.pending.length;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
              child: Text(
                total == 0
                    ? 'Select stories in Preview tab, then return here.'
                    : '$total selected · ${split.edition.length} published · ${split.pending.length} pending · ${_newspaperLayout.label}',
                style: TextStyle(fontSize: 12, color: Colors.grey[600]),
              ),
            ),
            const SizedBox(height: 6),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(8, 0, 12, 12),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Column(
                      children: [
                        Expanded(
                          child: SingleChildScrollView(
                            child: _verticalLayoutPicker(),
                          ),
                        ),
                        const SizedBox(height: 6),
                        _editionActionTools(
                          onFullscreen: () => _openNewspaperPreview(
                            context,
                            html: html,
                            title: '${_newspaperLayout.label} Edition',
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: LayoutBuilder(
                        builder: (context, constraints) => _InlineNewspaperPreview(
                          html: html,
                          height: constraints.maxHeight.isFinite && constraints.maxHeight > 0
                              ? constraints.maxHeight
                              : 420,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final isEditor = context.watch<UserProvider>().isEditor;
    return Scaffold(
      appBar: AppBar(
        title: const Row(
          children: [
            Icon(Icons.newspaper, color: Color(0xFFCC0000), size: 22),
            SizedBox(width: 8),
            Text('Daily Edition', style: TextStyle(fontWeight: FontWeight.bold)),
          ],
        ),
        bottom: TabBar(
          controller: _tabs,
          tabs: const [
            Tab(text: 'Preview', icon: Icon(Icons.list_alt)),
            Tab(text: 'Newspaper', icon: Icon(Icons.newspaper)),
            Tab(text: 'Generate PDF', icon: Icon(Icons.picture_as_pdf)),
          ],
          labelColor: const Color(0xFFCC0000),
          indicatorColor: const Color(0xFFCC0000),
        ),
      ),
      body: TabBarView(
        controller: _tabs,
        children: [
          _previewTab(isEditor),
          _newspaperTab(),
          _generateTab(),
        ],
      ),
    );
  }
}

/// Local narrative analysis (same heuristics as Manufactured Script Detector web app).
class NarrativeAnalysisResult {
  const NarrativeAnalysisResult({
    required this.score,
    required this.isManufactured,
    required this.evidence,
  });

  final double score;
  final bool isManufactured;
  final List<String> evidence;

  int get riskPercent => (score * 100).round();
  String get riskLabel =>
      riskPercent > 65 ? 'HIGH RISK' : riskPercent > 35 ? 'MEDIUM RISK' : 'LOW RISK';
  Color get riskColor =>
      riskPercent > 65 ? Colors.red : riskPercent > 35 ? Colors.orange : Colors.green;
}

class NarrativeAnalyzer {
  static const _emo = [
    'shocking', 'disaster', 'crisis', 'emergency', 'urgent', 'must', 'warning', 'catastrophe', 'devastating',
  ];

  static NarrativeAnalysisResult analyzeLocal(String text) {
    var score = 0.25;
    final evidence = <String>[];
    final lower = text.toLowerCase();
    final words = lower.split(RegExp(r'\s+'));
    final wc = <String, int>{};
    for (final w in words) {
      final clean = w.replaceAll(RegExp(r'[^a-z]'), '');
      if (clean.length > 5) wc[clean] = (wc[clean] ?? 0) + 1;
    }
    wc.forEach((w, n) {
      if (n > 2) {
        score += 0.08;
        evidence.add('Repeated: $w (${n}x)');
      }
    });
    for (final w in _emo) {
      if (lower.contains(w)) {
        score += 0.05;
        evidence.add('Emotional: $w');
      }
    }
    if (RegExp(r'experts say|sources say').hasMatch(lower)) {
      score += 0.08;
      evidence.add('Vague attribution');
    }
    if (RegExp(r'\d+%|\$\d+').hasMatch(text)) {
      score += 0.04;
      evidence.add('Statistics');
    }
    if (text.length > 300 && !RegExp(r'however|but|although').hasMatch(lower)) {
      score += 0.06;
      evidence.add('One-sided narrative');
    }
    if (score > 0.95) score = 0.95;
    return NarrativeAnalysisResult(
      score: score,
      isManufactured: score > 0.35,
      evidence: evidence.isEmpty ? ['Standard content'] : evidence,
    );
  }
}

/// Fetches news text from URLs, RSS, and NewsAPI (same sources as web index.html).
class NewsFetchResult {
  const NewsFetchResult({
    required this.text,
    required this.method,
    this.sourceKey,
  });

  final String text;
  /// `page`, `rss`, or `newsapi`
  final String method;
  final String? sourceKey;

  String get methodLabel {
    switch (method) {
      case 'rss':
        return 'RSS${sourceKey != null ? ' (${sourceKey!.toUpperCase()})' : ''}';
      case 'newsapi':
        return 'NewsAPI (${sourceKey?.toUpperCase() ?? ''})';
      default:
        return 'Web page';
    }
  }
}

class FreeRssFeedEntry {
  const FreeRssFeedEntry({
    required this.name,
    required this.url,
    this.note,
  });

  final String name;
  final String url;
  final String? note;
}

class NewsContentFetcher {
  /// Public catalog — free RSS URLs for Insights tab (fetch headlines or open in browser).
  static const freeRssCatalog = [
    FreeRssFeedEntry(name: 'BBC News', url: 'https://feeds.bbci.co.uk/news/rss.xml'),
    FreeRssFeedEntry(name: 'Reuters', url: 'https://www.reutersagency.com/feed/'),
    FreeRssFeedEntry(name: 'NPR', url: 'https://feeds.npr.org/1001/rss.xml'),
    FreeRssFeedEntry(name: 'The Guardian — World', url: 'https://www.theguardian.com/world/rss'),
    FreeRssFeedEntry(name: 'The Guardian — Tech', url: 'https://www.theguardian.com/technology/rss', note: 'Topic example'),
    FreeRssFeedEntry(name: 'Al Jazeera', url: 'https://www.aljazeera.com/xml/rss/all.xml'),
    FreeRssFeedEntry(name: 'TechCrunch', url: 'https://techcrunch.com/feed/'),
    FreeRssFeedEntry(name: 'Hacker News', url: 'https://hnrss.org/frontpage'),
    FreeRssFeedEntry(name: 'Reddit r/worldnews', url: 'https://www.reddit.com/r/worldnews/.rss'),
  ];

  static const _siteUrls = {
    'bbc': 'https://www.bbc.com/news',
    'cnn': 'https://www.cnn.com',
    'dw': 'https://www.dw.com',
    'aljazeera': 'https://www.aljazeera.com',
    'rt': 'https://www.rt.com',
    'reuters': 'https://www.reuters.com',
    'guardian': 'https://www.theguardian.com',
    'fox': 'https://www.foxnews.com',
    'msnbc': 'https://www.msnbc.com',
  };

  static const _rssFeeds = {
    'bbc': 'https://feeds.bbci.co.uk/news/rss.xml',
    'bbc_politics': 'https://feeds.bbci.co.uk/news/politics/rss.xml',
    'bbc_business': 'https://feeds.bbci.co.uk/news/business/rss.xml',
    'bbc_science': 'https://feeds.bbci.co.uk/news/science_and_environment/rss.xml',
    'bbc_health': 'https://feeds.bbci.co.uk/news/health/rss.xml',
    'cnn': 'http://rss.cnn.com/rss/edition.rss',
    'reuters': 'https://www.reutersagency.com/feed/',
    'guardian': 'https://www.theguardian.com/world/rss',
    'guardian_politics': 'https://www.theguardian.com/politics/rss',
    'guardian_business': 'https://www.theguardian.com/business/rss',
    'guardian_science': 'https://www.theguardian.com/science/rss',
    'guardian_sport': 'https://www.theguardian.com/sport/rss',
    'guardian_culture': 'https://www.theguardian.com/culture/rss',
    'npr': 'https://feeds.npr.org/1001/rss.xml',
    'npr_health': 'https://feeds.npr.org/1128/rss.xml',
    'aljazeera': 'https://www.aljazeera.com/xml/rss/all.xml',
    'techcrunch': 'https://techcrunch.com/feed/',
    'hackernews': 'https://hnrss.org/frontpage',
    'espn_top': 'https://www.espn.com/espn/rss/news',
    'reddit_worldnews': 'https://www.reddit.com/r/worldnews/.rss',
    'dw': 'https://rss.dw.com/rdf/rss-en-all',
    'fox': 'https://moxie.foxnews.com/google-publisher/latest.xml',
  };

  static const _rssCategoryByKey = {
    'bbc': 'world',
    'bbc_politics': 'politics',
    'bbc_business': 'business',
    'bbc_science': 'science',
    'bbc_health': 'health',
    'cnn': 'world',
    'reuters': 'business',
    'guardian': 'world',
    'guardian_politics': 'politics',
    'guardian_business': 'business',
    'guardian_science': 'science',
    'guardian_sport': 'sports',
    'guardian_culture': 'entertainment',
    'npr': 'world',
    'npr_health': 'health',
    'aljazeera': 'world',
    'techcrunch': 'tech',
    'hackernews': 'tech',
    'espn_top': 'sports',
    'reddit_worldnews': 'world',
    'dw': 'world',
    'fox': 'politics',
  };

  static const _newsApiPaths = {
    'bbc': 'top-headlines?country=us',
    'cnn': 'everything?q=latest',
    'reuters': 'top-headlines?category=world',
    'guardian': 'everything?q=world',
    'fox': 'everything?q=fox',
    'dw': 'everything?q=germany',
  };

  static const _domainToSource = {
    'bbc.co.uk': 'bbc',
    'bbc.com': 'bbc',
    'bbci.co.uk': 'bbc',
    'cnn.com': 'cnn',
    'reuters.com': 'reuters',
    'reutersagency.com': 'reuters',
    'theguardian.com': 'guardian',
    'foxnews.com': 'fox',
    'msnbc.com': 'msnbc',
    'dw.com': 'dw',
    'aljazeera.com': 'aljazeera',
    'rt.com': 'rt',
  };

  static String stripHtml(String html) =>
      html.replaceAll(RegExp(r'<[^>]+>'), ' ').replaceAll(RegExp(r'\s+'), ' ').trim();

  static bool looksLikeRss(String url) {
    final u = url.toLowerCase();
    return u.contains('rss') || u.contains('/feed') || u.endsWith('.xml') || u.contains('atom');
  }

  /// Maps a pasted URL hostname to a known outlet key (bbc, cnn, …).
  static String? detectSourceKey(String url) {
    final host = Uri.tryParse(url.trim())?.host.toLowerCase().replaceFirst(RegExp(r'^www\.'), '') ?? '';
    if (host.isEmpty) return null;
    for (final entry in _domainToSource.entries) {
      if (host == entry.key || host.endsWith('.${entry.key}')) return entry.value;
    }
    return null;
  }

  static Future<String> _fetchViaAllOrigins(String url) async {
    final proxy = Uri.parse(
      'https://api.allorigins.win/get?url=${Uri.encodeComponent(url)}',
    );
    final r = await http.get(proxy).timeout(const Duration(seconds: 25));
    if (r.statusCode >= 400) throw Exception('Proxy error (${r.statusCode})');
    final data = jsonDecode(r.body);
    if (data is! Map) throw Exception('Invalid proxy response');
    final raw = data['contents']?.toString() ?? '';
    if (raw.length < 100) throw Exception('Page blocked or empty');
    final text = stripHtml(raw);
    if (text.length < 80) throw Exception('No readable text on page');
    return text.length > 4000 ? text.substring(0, 4000) : text;
  }

  static Future<String> _fetchViaCorsProxy(String url) async {
    final proxy = Uri.parse('https://corsproxy.io/?${Uri.encodeComponent(url)}');
    final r = await http.get(proxy).timeout(const Duration(seconds: 25));
    if (r.statusCode >= 400) throw Exception('Alternate proxy error (${r.statusCode})');
    final raw = r.body;
    if (raw.length < 100) throw Exception('Page blocked or empty');
    final text = stripHtml(raw);
    if (text.length < 80) throw Exception('No readable text on page');
    return text.length > 4000 ? text.substring(0, 4000) : text;
  }

  static Future<String> fetchPageUrl(String url) async {
    final trimmed = url.trim();
    if (trimmed.isEmpty) throw Exception('Enter a URL');
    Object? lastError;
    for (final fetcher in [_fetchViaAllOrigins, _fetchViaCorsProxy]) {
      try {
        return await fetcher(trimmed);
      } catch (e) {
        lastError = e;
      }
    }
    throw Exception(lastError?.toString().replaceFirst('Exception: ', '') ?? 'Fetch failed');
  }

  /// Tries page fetch, then auto-falls back to RSS → NewsAPI for known outlets.
  static Future<NewsFetchResult> fetchSmart(String url) async {
    final trimmed = url.trim();
    if (trimmed.isEmpty) throw Exception('Enter a URL');

    if (looksLikeRss(trimmed)) {
      final text = await _fetchRssUrl(trimmed);
      return NewsFetchResult(text: text, method: 'rss');
    }

    try {
      final text = await fetchPageUrl(trimmed);
      return NewsFetchResult(text: text, method: 'page');
    } catch (_) {
      final key = detectSourceKey(trimmed);
      if (key == null) {
        throw Exception(
          'This site blocks direct fetch. Paste article text manually, or use RSS/NewsAPI chips for major outlets.',
        );
      }
      try {
        final text = await fetchRssHeadlines(key);
        return NewsFetchResult(text: text, method: 'rss', sourceKey: key);
      } catch (_) {}
      final text = await fetchNewsApiHeadlines(key);
      return NewsFetchResult(text: text, method: 'newsapi', sourceKey: key);
    }
  }

  static Future<String> fetchRssHeadlines(String sourceKey) async {
    final rssUrl = _rssFeeds[sourceKey];
    if (rssUrl == null) throw Exception('Unknown RSS source');
    return fetchRssByUrl(rssUrl);
  }

  static Future<String> fetchRssByUrl(String rssUrl) => _fetchRssUrl(rssUrl);

  /// Free RSS headlines as World-feed story maps (BBC, NPR, Guardian, …).
  static Future<List<Map<String, dynamic>>> fetchRssStoryItems({
    required List<String> sourceKeys,
    int perFeed = 4,
  }) async {
    final out = <Map<String, dynamic>>[];
    await Future.wait(sourceKeys.map((key) async {
      try {
        out.addAll(await _fetchRssStoryMaps(key, perFeed));
      } catch (_) {}
    }));
    return out;
  }

  static String _rssCategoryForKey(String key) => _rssCategoryByKey[key] ?? 'world';

  static int _rssBaseTruthScore(String sourceKey) {
    if (sourceKey.startsWith('bbc') || sourceKey == 'reuters') return 88;
    if (sourceKey.startsWith('guardian') || sourceKey == 'npr' || sourceKey.startsWith('npr')) return 86;
    if (sourceKey == 'aljazeera' || sourceKey == 'dw') return 84;
    if (sourceKey == 'techcrunch') return 82;
    if (sourceKey == 'hackernews' || sourceKey == 'espn_top') return 78;
    return 80;
  }

  static void _applyRssTruthIndex(Map<String, dynamic> story, String sourceKey) {
    final title = story['title']?.toString() ?? '';
    final body = story['body']?.toString() ?? story['summary']?.toString() ?? '';
    final analysis = NarrativeAnalyzer.analyzeLocal('$title $body');
    final truth = (_rssBaseTruthScore(sourceKey) - (analysis.riskPercent * 0.12))
        .round()
        .clamp(55, 95);
    story['truth_index'] = truth / 100.0;
    story['truth_rationale'] =
        'RSS headline from ${_rssPublisherLabel(sourceKey)} — automated check; tap original article for full context.';
  }

  static String _rssPublisherLabel(String key) =>
      key.replaceAll('_', ' ').split(' ').map((w) {
        if (w.isEmpty) return w;
        return '${w[0].toUpperCase()}${w.substring(1)}';
      }).join(' ');

  static DateTime? _parseRssPubDate(dynamic raw) {
    if (raw == null) return null;
    final s = raw.toString().trim();
    if (s.isEmpty) return null;
    final iso = DateTime.tryParse(s);
    if (iso != null) return iso.toLocal();
    try {
      final parts = s.split(' ');
      if (parts.length >= 4) {
        const months = {
          'Jan': 1, 'Feb': 2, 'Mar': 3, 'Apr': 4, 'May': 5, 'Jun': 6,
          'Jul': 7, 'Aug': 8, 'Sep': 9, 'Oct': 10, 'Nov': 11, 'Dec': 12,
        };
        final day = int.tryParse(parts[1]);
        final mon = months[parts[2]];
        final year = int.tryParse(parts[3]);
        if (day != null && mon != null && year != null) {
          return DateTime(year, mon, day);
        }
      }
    } catch (_) {}
    return null;
  }

  static Future<List<Map<String, dynamic>>> _fetchRssStoryMaps(String sourceKey, int limit) async {
    final rssUrl = _rssFeeds[sourceKey];
    if (rssUrl == null) return [];
    final uri = Uri.parse(
      'https://api.rss2json.com/v1/api.json?rss_url=${Uri.encodeComponent(rssUrl)}',
    );
    final r = await http.get(uri).timeout(const Duration(seconds: 20));
    if (r.statusCode >= 400) throw Exception('RSS unavailable (${r.statusCode})');
    final data = jsonDecode(r.body);
    if (data is! Map || data['status'] != 'ok') {
      throw Exception('RSS unavailable');
    }
    final items = data['items'];
    if (items is! List || items.isEmpty) return [];
    final out = <Map<String, dynamic>>[];
    for (final raw in items.take(limit)) {
      if (raw is! Map) continue;
      final title = raw['title']?.toString().trim() ?? '';
      if (title.isEmpty) continue;
      final desc = stripHtml(raw['description']?.toString() ?? raw['content']?.toString() ?? '');
      final link = raw['link']?.toString().trim();
      final pub = _parseRssPubDate(raw['pubDate']) ?? DateTime.now();
      final summary = desc.isEmpty
          ? title
          : (desc.length > 220 ? '${desc.substring(0, 217)}…' : desc);
      out.add({
        'id': 'rss:$sourceKey:${title.hashCode.abs()}',
        'title': title,
        'summary': summary,
        'body': desc.isEmpty ? title : desc,
        'category': _rssCategoryForKey(sourceKey),
        'source': 'rss:$sourceKey',
        'author': _rssPublisherLabel(sourceKey),
        if (link != null && link.isNotEmpty) 'link': link,
        'published_at': pub.toIso8601String(),
        'created_at': pub.toIso8601String(),
        'status': 'published',
      });
      _applyRssTruthIndex(out.last, sourceKey);
    }
    return out;
  }

  static Future<String> _fetchRssUrl(String rssUrl) async {
    final uri = Uri.parse(
      'https://api.rss2json.com/v1/api.json?rss_url=${Uri.encodeComponent(rssUrl)}',
    );
    final r = await http.get(uri).timeout(const Duration(seconds: 25));
    if (r.statusCode >= 400) throw Exception('RSS unavailable (${r.statusCode})');
    final data = jsonDecode(r.body);
    if (data is! Map || data['status'] != 'ok') {
      throw Exception('RSS unavailable — try NewsAPI');
    }
    final items = data['items'];
    if (items is! List || items.isEmpty) throw Exception('No RSS items found');
    final chunks = items.take(5).map((i) {
      if (i is! Map) return '';
      final title = i['title']?.toString() ?? '';
      final desc = stripHtml(i['description']?.toString() ?? '');
      if (title.isEmpty) return desc;
      if (desc.isEmpty) return title;
      return '$title. $desc';
    }).where((s) => s.isNotEmpty);
    final body = chunks.join(' ');
    final text = body.isEmpty ? 'Latest headlines' : 'Latest headlines: $body';
    return text.length > 4000 ? text.substring(0, 4000) : text;
  }

  static Future<String> fetchNewsApiHeadlines(String sourceKey) async {
    if (kNewsApiKey.isEmpty) {
      throw Exception('NewsAPI key not set — use --dart-define=NEWS_API_KEY=...');
    }
    final path = _newsApiPaths[sourceKey] ?? 'top-headlines?country=us';
    final uri = Uri.parse('https://newsapi.org/v2/$path&apiKey=$kNewsApiKey');
    final r = await http.get(uri).timeout(const Duration(seconds: 25));
    if (r.statusCode >= 400) throw Exception('NewsAPI error (${r.statusCode})');
    final data = jsonDecode(r.body);
    if (data is! Map) throw Exception('Invalid NewsAPI response');
    final articles = data['articles'];
    if (articles is! List || articles.isEmpty) {
      throw Exception('No articles found — try another source');
    }
    final headlines = articles
        .take(8)
        .map((a) => (a is Map ? a['title'] : null)?.toString() ?? '')
        .where((t) => t.isNotEmpty)
        .join('. ');
    return '📰 Latest ${sourceKey.toUpperCase()} Headlines:\n\n$headlines';
  }

  static String? siteUrl(String sourceKey) => _siteUrls[sourceKey];

  static String? rssUrl(String sourceKey) => _rssFeeds[sourceKey];

  static List<String> get newsApiSources => _newsApiPaths.keys.toList();

  static List<String> get rssSources => _rssFeeds.keys.toList();
}

class StatsPage extends StatefulWidget {
  const StatsPage({super.key});
  @override
  State<StatsPage> createState() => _StatsPageState();
}

class _StatsPageState extends State<StatsPage> {
  late Future<StoryFeed> _f;
  final _analyzeText = TextEditingController();
  final _urlText = TextEditingController();
  NarrativeAnalysisResult? _analysis;
  bool _analyzing = false;
  bool _fetching = false;
  String? _fetchNote;
  String? _suggestedSource;
  int _inputTab = 0; // 0 = text, 1 = url
  AppStateProvider? _appState;
  int _lastFeedRefresh = 0;

  @override
  void initState() { super.initState(); _f = Api.fetchNews(limit: 100); }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final app = context.read<AppStateProvider>();
    if (!identical(_appState, app)) {
      _appState?.removeListener(_onAppRefresh);
      _appState = app;
      _lastFeedRefresh = app.feedRefresh;
      app.addListener(_onAppRefresh);
    }
  }

  void _onAppRefresh() {
    if (!mounted || _appState == null) return;
    if (_appState!.feedRefresh != _lastFeedRefresh) {
      _lastFeedRefresh = _appState!.feedRefresh;
      setState(() {
        _f = Api.fetchNews(limit: 100);
      });
    }
    final analyzeText = _appState!.takeInsightsAnalyzeText();
    if (analyzeText != null && analyzeText.isNotEmpty) {
      _analyzeText.text = analyzeText;
      setState(() => _inputTab = 0);
      if (analyzeText.length >= 20) {
        _runAnalyze();
      }
    }
  }

  void _reloadCharts() => setState(() {
        _f = Api.fetchNews(limit: 100);
      });

  Widget _legendDot(Color color, String label) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(width: 10, height: 10, decoration: BoxDecoration(color: color, shape: BoxShape.circle)),
        const SizedBox(width: 4),
        Text(label, style: const TextStyle(fontSize: 11)),
      ],
    );
  }

  @override
  void dispose() {
    _appState?.removeListener(_onAppRefresh);
    _analyzeText.dispose();
    _urlText.dispose();
    super.dispose();
  }

  Future<void> _loadFetchedText(String text, {String? note}) async {
    if (!mounted) return;
    setState(() {
      _analyzeText.text = text;
      _inputTab = 0;
      _fetching = false;
      _fetchNote = note ?? 'Fetched — tap Analyze';
      _analysis = null;
    });
  }

  Future<void> _fetchUrl() async {
    setState(() {
      _fetching = true;
      _fetchNote = 'Fetching page (with auto-fallback)…';
      _analysis = null;
      _suggestedSource = NewsContentFetcher.detectSourceKey(_urlText.text);
    });
    try {
      final result = await NewsContentFetcher.fetchSmart(_urlText.text);
      final note = result.method == 'page'
          ? 'Fetched from web page — tap Analyze'
          : 'Page blocked — loaded via ${result.methodLabel} instead. Tap Analyze.';
      await _loadFetchedText(result.text, note: note);
    } catch (e) {
      if (!mounted) return;
      final key = NewsContentFetcher.detectSourceKey(_urlText.text);
      setState(() {
        _fetching = false;
        _suggestedSource = key;
        _fetchNote = key != null
            ? '$e\nTry the highlighted ${key.toUpperCase()} chip below.'
            : '$e\nPaste text manually or pick RSS/NewsAPI for a major outlet.';
      });
    }
  }

  Future<void> _fetchRssDirect(FreeRssFeedEntry feed) async {
    _urlText.text = feed.url;
    setState(() {
      _fetching = true;
      _fetchNote = 'Fetching ${feed.name}…';
      _analysis = null;
      _inputTab = 1;
    });
    try {
      final text = await NewsContentFetcher.fetchRssByUrl(feed.url);
      await _loadFetchedText(text, note: '${feed.name} RSS loaded — tap Analyze');
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _fetching = false;
        _fetchNote = '$e\nYou can still open the RSS link in your browser.';
      });
    }
  }

  Future<void> _openRssLink(String url) async {
    final uri = Uri.parse(url);
    if (await canLaunchUrl(uri)) {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    }
  }

  Future<void> _copyRssLink(String url) async {
    await Clipboard.setData(ClipboardData(text: url));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('RSS URL copied')),
    );
  }

  Widget _freeRssFeedsCard() {
    return Card(
      color: const Color(0xFFCC0000).withValues(alpha: 0.04),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Row(
              children: [
                Icon(Icons.rss_feed, color: Color(0xFFCC0000), size: 22),
                SizedBox(width: 8),
                Text('Free RSS feeds', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 17)),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              'Official free news feeds — tap ↓ to load latest headlines into Analyze, or ↗ to open the feed URL.',
              style: TextStyle(fontSize: 12, color: Colors.grey[700], height: 1.35),
            ),
            const SizedBox(height: 12),
            ...NewsContentFetcher.freeRssCatalog.map((feed) {
              return Material(
                color: Colors.transparent,
                child: InkWell(
                  borderRadius: BorderRadius.circular(10),
                  onTap: _fetching ? null : () => _fetchRssDirect(feed),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Container(
                          padding: const EdgeInsets.all(8),
                          decoration: BoxDecoration(
                            color: const Color(0xFFCC0000).withValues(alpha: 0.08),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: const Icon(Icons.article_outlined, size: 18, color: Color(0xFFCC0000)),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(feed.name, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14)),
                              const SizedBox(height: 2),
                              Text(
                                feed.url,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(fontSize: 11, color: Colors.grey[600], height: 1.3),
                              ),
                              if (feed.note != null)
                                Text(feed.note!, style: TextStyle(fontSize: 10, color: Colors.grey[500], fontStyle: FontStyle.italic)),
                            ],
                          ),
                        ),
                        IconButton(
                          icon: const Icon(Icons.download_outlined, size: 20),
                          tooltip: 'Fetch headlines',
                          onPressed: _fetching ? null : () => _fetchRssDirect(feed),
                        ),
                        IconButton(
                          icon: const Icon(Icons.open_in_new, size: 18),
                          tooltip: 'Open RSS URL',
                          onPressed: () => _openRssLink(feed.url),
                        ),
                        IconButton(
                          icon: const Icon(Icons.copy, size: 18),
                          tooltip: 'Copy RSS URL',
                          onPressed: () => _copyRssLink(feed.url),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            }),
            const SizedBox(height: 4),
            Text(
              'Tip: paste any /feed or /rss.xml URL in the URL tab above, or swap Guardian paths for other topics.',
              style: TextStyle(fontSize: 11, color: Colors.grey[600], fontStyle: FontStyle.italic),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _fetchRss(String source) async {
    final rss = NewsContentFetcher.rssUrl(source);
    if (rss != null) _urlText.text = rss;
    setState(() { _fetching = true; _fetchNote = 'Fetching RSS…'; _analysis = null; });
    try {
      final text = await NewsContentFetcher.fetchRssHeadlines(source);
      await _loadFetchedText(text);
    } catch (e) {
      if (!mounted) return;
      setState(() { _fetching = false; _fetchNote = '$e'; });
    }
  }

  Future<void> _fetchNewsApi(String source) async {
    setState(() { _fetching = true; _fetchNote = 'Fetching headlines…'; _analysis = null; });
    try {
      final text = await NewsContentFetcher.fetchNewsApiHeadlines(source);
      await _loadFetchedText(text);
    } catch (e) {
      if (!mounted) return;
      setState(() { _fetching = false; _fetchNote = '$e'; });
    }
  }

  Future<void> _openQuickLink(String source) async {
    final url = NewsContentFetcher.siteUrl(source);
    if (url == null) return;
    _urlText.text = url;
    setState(() => _inputTab = 1);
    final uri = Uri.parse(url);
    if (await canLaunchUrl(uri)) {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    }
  }

  Widget _sourceChips({
    required String title,
    required List<String> sources,
    required void Function(String) onTap,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title, style: TextStyle(fontSize: 12, color: Colors.grey[600], fontWeight: FontWeight.w600)),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: sources.map((s) {
            final highlight = _suggestedSource == s;
            return ActionChip(
              label: Text(s.toUpperCase()),
              backgroundColor: highlight ? const Color(0xFFCC0000).withValues(alpha: 0.15) : null,
              side: highlight ? const BorderSide(color: Color(0xFFCC0000)) : null,
              onPressed: _fetching ? null : () => onTap(s),
            );
          }).toList(),
        ),
      ],
    );
  }

  void _runAnalyze({String? sample}) {
    final text = sample ?? _analyzeText.text;
    if (text.trim().length < 10) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Enter at least 10 characters to analyze')),
      );
      return;
    }
    setState(() => _analyzing = true);
    Future.delayed(const Duration(milliseconds: 400), () {
      if (!mounted) return;
      setState(() {
        _analysis = NarrativeAnalyzer.analyzeLocal(text.trim());
        _analyzing = false;
      });
    });
  }

  Widget _analyzePanel() {
    final r = _analysis;
    final busy = _analyzing || _fetching;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Analyze Narrative', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 18)),
            const SizedBox(height: 4),
            Text(
              'Smart fetch: tries web → RSS → NewsAPI for known outlets',
              style: TextStyle(color: Colors.grey[600], fontSize: 12),
            ),
            const SizedBox(height: 12),
            SegmentedButton<int>(
              segments: const [
                ButtonSegment(value: 0, label: Text('Text'), icon: Icon(Icons.notes)),
                ButtonSegment(value: 1, label: Text('URL'), icon: Icon(Icons.link)),
              ],
              selected: {_inputTab},
              onSelectionChanged: busy ? null : (s) => setState(() => _inputTab = s.first),
            ),
            const SizedBox(height: 12),
            if (_inputTab == 0) ...[
              TextField(
                controller: _analyzeText,
                maxLines: 5,
                decoration: const InputDecoration(
                  hintText: 'Paste news text to analyze for bias and manufactured narratives…',
                  border: OutlineInputBorder(),
                ),
              ),
            ] else ...[
              TextField(
                controller: _urlText,
                decoration: const InputDecoration(
                  hintText: 'Enter news URL or RSS feed…',
                  border: OutlineInputBorder(),
                  prefixIcon: Icon(Icons.link),
                ),
                keyboardType: TextInputType.url,
                onSubmitted: (_) => _fetchUrl(),
              ),
              const SizedBox(height: 8),
              Align(
                alignment: Alignment.centerLeft,
                child: FilledButton.tonalIcon(
                  onPressed: busy ? null : _fetchUrl,
                  icon: const Icon(Icons.download),
                  label: const Text('Fetch URL'),
                ),
              ),
              const SizedBox(height: 16),
              _sourceChips(
                title: 'Live headlines (NewsAPI)',
                sources: const ['bbc', 'cnn', 'reuters', 'guardian', 'fox', 'dw'],
                onTap: _fetchNewsApi,
              ),
              const SizedBox(height: 12),
              _sourceChips(
                title: 'RSS feeds (quick)',
                sources: const ['bbc', 'npr', 'reuters', 'guardian', 'aljazeera', 'techcrunch'],
                onTap: _fetchRss,
              ),
              const SizedBox(height: 12),
              _sourceChips(
                title: 'Open news site',
                sources: const ['bbc', 'cnn', 'dw', 'reuters', 'guardian', 'fox', 'msnbc'],
                onTap: _openQuickLink,
              ),
            ],
            if (_fetchNote != null) ...[
              const SizedBox(height: 8),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: Colors.blueGrey.withValues(alpha: 0.08),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(_fetchNote!, style: TextStyle(fontSize: 12, color: Colors.grey[800])),
              ),
            ],
            if (_fetching) ...[
              const SizedBox(height: 8),
              const LinearProgressIndicator(),
            ],
            const SizedBox(height: 12),
            Row(
              children: [
                FilledButton.icon(
                  onPressed: busy ? null : () => _runAnalyze(),
                  icon: _analyzing
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                        )
                      : const Icon(Icons.search),
                  label: Text(_analyzing ? 'Analyzing…' : 'Analyze'),
                ),
                const SizedBox(width: 8),
                OutlinedButton(
                  onPressed: busy
                      ? null
                      : () => _runAnalyze(
                            sample:
                                'BREAKING: Experts are warning of an absolute CATASTROPHE! The economy is in complete DISASTER! '
                                'Shocking new policies will DESTROY everything! According to anonymous sources, this is unprecedented! '
                                'Emergency measures MUST be taken NOW!',
                          ),
                  child: const Text('Test Sample'),
                ),
              ],
            ),
            if (r != null) ...[
              const SizedBox(height: 16),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: (r.isManufactured ? Colors.amber : Colors.green).withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: r.riskColor.withValues(alpha: 0.4)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      r.isManufactured ? '⚠ Manufactured narrative likely' : '✓ Likely credible content',
                      style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16, color: r.riskColor),
                    ),
                    const SizedBox(height: 8),
                    Text('Risk score: ${r.riskPercent}% · ${r.riskLabel} · ${r.evidence.length} flags'),
                    const SizedBox(height: 8),
                    const Text('Evidence:', style: TextStyle(fontWeight: FontWeight.w600)),
                    ...r.evidence.map((e) => Padding(
                          padding: const EdgeInsets.only(top: 4),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text('• '),
                              Expanded(child: Text(e)),
                            ],
                          ),
                        )),
                    const SizedBox(height: 12),
                    OutlinedButton.icon(
                      onPressed: _analyzeText.text.trim().length < 20
                          ? null
                          : () {
                              context.read<AppStateProvider>().setReportDraft(
                                    title: 'Analyzed narrative',
                                    body: _analyzeText.text.trim(),
                                  );
                              context.read<AppStateProvider>().goToTab(kTabReport, reportSubTab: 0);
                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(content: Text('Draft sent to Report tab')),
                              );
                            },
                      icon: const Icon(Icons.edit_note),
                      label: const Text('Submit as story → Report'),
                    ),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Row(
        children: [
          Icon(Icons.insights, color: Color(0xFFCC0000), size: 22),
          SizedBox(width: 8),
          Text('Insights', style: TextStyle(fontWeight: FontWeight.bold)),
        ],
      ),
      actions: [
        IconButton(icon: const Icon(Icons.refresh), tooltip: 'Refresh charts', onPressed: _reloadCharts),
      ],
    ),
    body: FutureBuilder<StoryFeed>(
      future: _f,
      builder: (c, s) {
        if (s.connectionState != ConnectionState.done) {
          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              const LinearProgressIndicator(minHeight: 3),
              const SizedBox(height: 12),
              _analyzePanel(),
              const SizedBox(height: 16),
              _freeRssFeedsCard(),
            ],
          );
        }
        final feed = s.data;
        final items = feed?.items ?? [];
        if (items.isEmpty) {
          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              _analyzePanel(),
              const SizedBox(height: 16),
              _freeRssFeedsCard(),
              const SizedBox(height: 24),
              const Center(child: Text('No feed data for charts yet')),
            ],
          );
        }
        // _truth() always returns int (0-100 scale); cast<double>() was a runtime crash
        final truthVals = items.map((e) => _truth(e['truth_index'])).whereType<int>().toList();
        final high = truthVals.where((v) => v >= 80).length;
        final mid = truthVals.where((v) => v >= 60 && v < 80).length;
        final low = truthVals.where((v) => v < 60).length;
        // values are already 0-100; no *100 needed
        final avg = truthVals.isEmpty ? 0.0 : truthVals.reduce((a, b) => a + b) / truthVals.length;
        return ListView(
          padding: const EdgeInsets.all(16),
          children: [
            _analyzePanel(),
            const SizedBox(height: 16),
            _freeRssFeedsCard(),
            const SizedBox(height: 16),
            if (feed != null) _feedSourceBanner(feed.source),
            Row(
              children: [
                Expanded(
                  child: Card(
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                    elevation: 2,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 20),
                      child: Column(
                        children: [
                          Container(
                            padding: const EdgeInsets.all(10),
                            decoration: BoxDecoration(
                              color: const Color(0xFFCC0000).withValues(alpha: 0.1),
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: const Icon(Icons.article, color: Color(0xFFCC0000), size: 24),
                          ),
                          const SizedBox(height: 12),
                          Text('${items.length}', style: const TextStyle(fontSize: 28, fontWeight: FontWeight.bold, color: Color(0xFFCC0000))),
                          const SizedBox(height: 4),
                          Text('Total Stories', style: TextStyle(fontSize: 12, color: Colors.grey[600])),
                        ],
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Card(
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                    elevation: 2,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 20),
                      child: Column(
                        children: [
                          Container(
                            padding: const EdgeInsets.all(10),
                            decoration: BoxDecoration(
                              color: Colors.green.withValues(alpha: 0.1),
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: const Icon(Icons.verified, color: Color(0xFF2E7D32), size: 24),
                          ),
                          const SizedBox(height: 12),
                          Text('${avg.toStringAsFixed(1)}%', style: const TextStyle(fontSize: 28, fontWeight: FontWeight.bold, color: Color(0xFF2E7D32))),
                          const SizedBox(height: 4),
                          Text('Avg Truth Index', style: TextStyle(fontSize: 12, color: Colors.grey[600])),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 24),
            Row(
              children: [
                const Icon(Icons.pie_chart, size: 20, color: Color(0xFFCC0000)),
                const SizedBox(width: 8),
                const Text('Truth Distribution', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 18)),
                const Spacer(),
                Text('${truthVals.length} stories', style: TextStyle(fontSize: 12, color: Colors.grey[600])),
              ],
            ),
            const SizedBox(height: 16),
            SizedBox(
              height: 220,
              child: (high + mid + low) == 0
                ? const Center(child: Text('No truth data available'))
                : Column(
                    children: [
                      Expanded(
                        child: PieChart(
                          PieChartData(
                            sectionsSpace: 2,
                            centerSpaceRadius: 44,
                            sections: [
                              if (high > 0) PieChartSectionData(
                                value: high.toDouble(), title: '$high\nhigh', titleStyle: const TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: Colors.white),
                                color: const Color(0xFF2E7D32), radius: 60,
                              ),
                              if (mid > 0) PieChartSectionData(
                                value: mid.toDouble(), title: '$mid\nmid', titleStyle: const TextStyle(fontSize: 10, fontWeight: FontWeight.bold),
                                color: const Color(0xFFE65100), radius: 60,
                              ),
                              if (low > 0) PieChartSectionData(
                                value: low.toDouble(), title: '$low\nlow', titleStyle: const TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: Colors.white),
                                color: const Color(0xFFC62828), radius: 60,
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: 8),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          if (high > 0) ...[
                            _legendDot(const Color(0xFF2E7D32), 'High (80+)'),
                            const SizedBox(width: 16),
                          ],
                          if (mid > 0) ...[
                            _legendDot(const Color(0xFFE65100), 'Mid (60-79)'),
                            const SizedBox(width: 16),
                          ],
                          if (low > 0)
                            _legendDot(const Color(0xFFC62828), 'Low (0-59)'),
                        ],
                      ),
                    ],
                  ),
            ),
            if (items.isNotEmpty) ...[
              const SizedBox(height: 24),
              Row(
                children: [
                  const Icon(Icons.category, size: 20, color: Color(0xFFCC0000)),
                  const SizedBox(width: 8),
                  const Text('By Category', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 18)),
                ],
              ),
              const SizedBox(height: 12),
              ...() {
                final cats = <String, int>{};
                for (final item in items) {
                  final c = item['category']?.toString() ?? 'other';
                  cats[c] = (cats[c] ?? 0) + 1;
                }
                final sorted = cats.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
                return sorted.map((e) => Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Row(
                    children: [
                      Container(
                        width: 4, height: 16,
                        decoration: BoxDecoration(
                          color: _categoryColor(e.key),
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(e.key[0].toUpperCase() + e.key.substring(1), style: const TextStyle(fontSize: 13)),
                      ),
                      Text('${e.value}', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                    ],
                  ),
                ));
              }(),
            ],
          ],
        );
      },
    ),
  );
}

const List<Map<String, String>> _releaseChecklistSeed = [
  {'content': 'Review pending submissions', 'action': 'report_review'},
  {'content': 'Approve stories for today\'s edition', 'action': 'report_review'},
  {'content': 'Pick stories in Search for Report', 'action': 'search'},
  {'content': 'Analyze narrative in Insights', 'action': 'insights'},
  {'content': 'Generate daily PDF', 'action': 'papers'},
  {'content': 'Preview edition before release', 'action': 'world'},
  {'content': 'Release edition to readers', 'action': 'world'},
];

/// Shared Hive store for release checklist tasks (To-Do tab + Search quick-add).
class TodoStore {
  static Box get _box => Hive.box('todos');

  static List<Map<String, dynamic>> get all {
    final d = _box.get('items', defaultValue: []);
    return (d as List).map((e) => Map<String, dynamic>.from(e as Map)).toList();
  }

  static void save(List<Map<String, dynamic>> items) {
    _box.put(
      'items',
      items.map((e) => Map<String, dynamic>.from(e)).toList(),
    );
  }

  static String? actionForTitle(String content) {
    final c = content.trim().toLowerCase();
    for (final e in _releaseChecklistSeed) {
      if (e['content']!.trim().toLowerCase() == c) return e['action'];
    }
    return null;
  }

  static Map<String, dynamic> newRow(String content, {bool done = false, String? action}) {
    final resolvedAction = action ?? actionForTitle(content);
    return {
      'client_uuid': const Uuid().v4(),
      'serverId': null,
      'content': content.trim(),
      'isCompleted': done,
      'source': 'local',
      'task_type': resolvedAction != null ? 'workflow' : 'custom',
      if (resolvedAction != null) 'action': resolvedAction,
    };
  }

  static String rowKey(Map<String, dynamic> t) =>
      t['client_uuid']?.toString() ?? t['id']?.toString() ?? '';

  static String? serverId(Map<String, dynamic> t) => t['serverId']?.toString();

  /// Returns null on success, or an error message.
  static Future<String?> add(String content) async {
    final text = content.trim();
    if (text.isEmpty) return 'Task name is required';
    final row = newRow(text);
    final items = List<Map<String, dynamic>>.from(all)..add(row);
    save(items);

    if (AuthStore.accessToken == null) return null;
    try {
      final created = await Api.createTask(
        title: text,
        clientUuid: rowKey(row),
        content: text,
      );
      final latest = List<Map<String, dynamic>>.from(all);
      final idx = latest.indexWhere((e) => rowKey(e) == rowKey(row));
      if (idx != -1) {
        latest[idx] = {
          ...latest[idx],
          'serverId': created['id']?.toString(),
          'source': 'server',
        };
        save(latest);
      }
    } catch (_) {
      // Local row kept — cloud sync can retry from To-Do tab.
    }
    return null;
  }
}

class TodoPage extends StatefulWidget {
  const TodoPage({super.key});
  @override
  State<TodoPage> createState() => _TodoPageState();
}

class _TodoPageState extends State<TodoPage> {
  final _ctrl = TextEditingController();
  final _inlineEditCtrl = TextEditingController();
  String? _inlineEditKey;
  String _f = 'all';
  bool _syncing = false;
  String? _syncNote;

  List<Map<String, dynamic>> get _allTodos => TodoStore.all;

  List<Map<String, dynamic>> get _todos {
    return _allTodos.where((t) {
      final done = t['isCompleted'] as bool? ?? false;
      if (_f == 'pending') return !done;
      if (_f == 'completed') return done;
      return true;
    }).toList();
  }

  void _save(List<Map<String, dynamic>> t) => TodoStore.save(t);

  String _rowKey(Map<String, dynamic> t) => TodoStore.rowKey(t);

  String? _serverId(Map<String, dynamic> t) => TodoStore.serverId(t);

  bool get _hasAuth => AuthStore.accessToken != null;

  /// Normalize legacy Hive rows to client_uuid + serverId hybrid shape.
  void _migrateLegacyRows() {
    final all = _allTodos;
    var changed = false;
    for (final t in all) {
      if (t['client_uuid'] == null) {
        final legacyId = t['id']?.toString() ?? '';
        if (legacyId.startsWith('local-')) {
          t['client_uuid'] = legacyId.substring(6);
        } else if (legacyId.isNotEmpty && !legacyId.startsWith('local-')) {
          t['client_uuid'] = const Uuid().v4();
          t['serverId'] = legacyId;
          t['source'] = 'server';
        } else {
          t['client_uuid'] = const Uuid().v4();
        }
        changed = true;
      }
      if (t['serverId'] == null) {
        final legacyId = t['id']?.toString() ?? '';
        if (legacyId.isNotEmpty && !legacyId.startsWith('local-')) {
          t['serverId'] = legacyId;
          t['source'] = 'server';
          changed = true;
        }
      }
    }
    if (changed) _save(all);
  }

  Map<String, dynamic> _mapServerTask(Map<String, dynamic> t) {
    final serverId = t['id']?.toString() ?? '';
    final content = t['title']?.toString() ?? t['content']?.toString() ?? '';
    final action = TodoStore.actionForTitle(content);
    return {
      'client_uuid': t['client_uuid']?.toString() ?? serverId,
      'serverId': serverId,
      'content': content,
      'isCompleted': t['completed'] as bool? ?? false,
      'source': 'server',
      'task_type': t['task_type']?.toString() ?? (action != null ? 'workflow' : 'custom'),
      if (action != null) 'action': action,
    };
  }

  Map<String, dynamic> _localRow(String content, {bool done = false, String? action}) =>
      TodoStore.newRow(content, done: done, action: action);

  String _taskSubtitle(Map<String, dynamic> t) {
    final synced = _serverId(t) != null;
    final action = t['action']?.toString();
    final content = (t['content']?.toString() ?? '').trim();
    if (content.isEmpty) return 'Untitled — tap edit to name this task';
    final type = t['task_type']?.toString() ?? (action != null ? 'Workflow step' : 'Custom task');
    final cloud = synced ? 'Cloud' : 'Local';
    if (action != null) return 'Tap name to edit · Tap → to open · $cloud';
    return 'Tap name to edit · $type · $cloud';
  }

  void _seedLocalChecklistIfEmpty() {
    if (_allTodos.isNotEmpty) return;
    _save(_releaseChecklistSeed
        .map((e) => _localRow(e['content']!, action: e['action']))
        .toList());
  }

  void _openTaskAction(Map<String, dynamic> t) {
    final action = t['action']?.toString();
    if (action == null) return;
    final app = context.read<AppStateProvider>();
    final user = context.read<UserProvider>();
    switch (action) {
      case 'report_review':
        if (user.isEditor) {
          app.goToTab(kTabReport, reportSubTab: 2);
        } else {
          app.goToTab(kTabReport, reportSubTab: 0);
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Editor role required for Review — opening Submit')),
          );
        }
        break;
      case 'papers':
        app.goToTab(kTabPapers);
        break;
      case 'world':
        app.goToTab(kTabWorld);
        break;
      case 'insights':
        app.goToTab(kTabInsights);
        break;
      case 'search':
        app.goToTab(kTabSearch, searchPickMode: true);
        break;
      case 'settings':
        app.goToTab(kTabSettings);
        break;
    }
  }

  List<Map<String, dynamic>> _mergeRemote(List<Map<String, dynamic>> remote) {
    final byUuid = <String, Map<String, dynamic>>{};
    final unsyncedLocal = <Map<String, dynamic>>[];
    final serverTitles = remote
        .map((r) => (r['title'] ?? r['content'] ?? '').toString().trim().toLowerCase())
        .where((s) => s.isNotEmpty)
        .toSet();

    for (final t in _allTodos) {
      if (_serverId(t) == null) {
        final content = (t['content']?.toString() ?? '').trim().toLowerCase();
        // Drop seeded locals already mirrored on the server (prevents duplicates after sync).
        if (t['action'] != null && serverTitles.contains(content)) continue;
        unsyncedLocal.add(t);
      } else {
        byUuid[_rowKey(t)] = t;
      }
    }

    for (final r in remote) {
      var mapped = _mapServerTask(r);
      final key = mapped['client_uuid']?.toString() ?? '';
      final existing = byUuid[key];
      if (existing != null && existing['action'] != null) {
        mapped = {...mapped, 'action': existing['action'], 'task_type': 'workflow'};
      }
      byUuid[key] = mapped;
    }

    return [...byUuid.values, ...unsyncedLocal];
  }

  Future<void> _pushUnsyncedLocal() async {
    if (!_hasAuth) return;
    final all = _allTodos;
    var changed = false;
    for (var i = 0; i < all.length; i++) {
      final t = all[i];
      if (_serverId(t) != null) continue;
      try {
        final created = await Api.createTask(
          title: t['content']?.toString() ?? '',
          clientUuid: _rowKey(t),
          content: t['content']?.toString(),
        );
        all[i] = {
          ...t,
          'serverId': created['id']?.toString(),
          'source': 'server',
        };
        changed = true;
      } catch (_) {}
    }
    if (changed) _save(all);
  }

  Future<void> _syncFromServer() async {
    if (!_hasAuth) return;
    setState(() { _syncing = true; _syncNote = null; });
    try {
      await _pushUnsyncedLocal();
      final remote = await Api.fetchTasks();
      _save(_mergeRemote(remote));
      if (mounted) setState(() => _syncNote = 'Synced with GoDaddy (client_uuid + server id)');
    } catch (_) {
      if (mounted) setState(() => _syncNote = 'Sync failed — using local Hive cache');
    } finally {
      if (mounted) setState(() => _syncing = false);
    }
  }

  @override
  void initState() {
    super.initState();
    _migrateLegacyRows();
    _seedLocalChecklistIfEmpty();
    _syncFromServer();
  }

  Future<void> _add() async {
    final text = _ctrl.text.trim();
    if (text.isEmpty) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Type a task first, then tap +')),
        );
      }
      return;
    }
    FocusScope.of(context).unfocus();
    _ctrl.clear();

    // Hive first — always save locally immediately.
    final row = _localRow(text);
    final all = List<Map<String, dynamic>>.from(_allTodos)..add(row);
    _save(all);
    if (mounted) setState(() {});

    if (!_hasAuth) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Added "$text" (saved on device)')),
        );
      }
      return;
    }
    try {
      final created = await Api.createTask(
        title: text,
        clientUuid: _rowKey(row),
        content: text,
      );
      final latest = List<Map<String, dynamic>>.from(_allTodos);
      final idx = latest.indexWhere((e) => _rowKey(e) == _rowKey(row));
      if (idx != -1) {
        latest[idx] = {
          ...latest[idx],
          'serverId': created['id']?.toString(),
          'source': 'server',
        };
        _save(latest);
        if (mounted) setState(() {});
      }
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Added "$text"')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Saved locally — cloud sync failed: $e')),
        );
      }
    }
  }

  void _startInlineEdit(Map<String, dynamic> row) {
    _inlineEditKey = _rowKey(row);
    _inlineEditCtrl.text = row['content']?.toString() ?? '';
    setState(() {});
  }

  Future<void> _commitInlineEdit(Map<String, dynamic> row) async {
    final key = _rowKey(row);
    if (_inlineEditKey != key) return;
    final text = _inlineEditCtrl.text.trim();
    _inlineEditKey = null;
    if (text.isEmpty) {
      if (mounted) {
        setState(() {});
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Task name cannot be empty')),
        );
      }
      return;
    }
    final all = List<Map<String, dynamic>>.from(_allTodos);
    final i = all.indexWhere((e) => _rowKey(e) == key);
    if (i == -1) {
      if (mounted) setState(() {});
      return;
    }
    if (text == (all[i]['content']?.toString() ?? '').trim()) {
      if (mounted) setState(() {});
      return;
    }
    final sid = _serverId(all[i]);
    if (sid != null) {
      try {
        await Api.patchTask(sid, title: text, content: text);
      } catch (e) {
        if (mounted) {
          setState(() {});
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Could not update cloud task: $e')),
          );
        }
        return;
      }
    }
    all[i] = {...all[i], 'content': text};
    _save(all);
    if (mounted) setState(() {});
  }

  Future<void> _toggle(Map<String, dynamic> row) async {
    final all = _allTodos;
    final key = _rowKey(row);
    final i = all.indexWhere((e) => _rowKey(e) == key);
    if (i == -1) return;
    final next = !(all[i]['isCompleted'] as bool? ?? false);
    final sid = _serverId(all[i]);
    if (sid != null) {
      try {
        await Api.patchTask(sid, completed: next);
      } catch (_) {
        return;
      }
    }
    all[i]['isCompleted'] = next;
    _save(all);
    if (mounted) setState(() {});
  }

  Future<void> _del(Map<String, dynamic> row) async {
    final all = _allTodos;
    final key = _rowKey(row);
    final sid = _serverId(row);
    if (sid != null) {
      try {
        await Api.deleteTask(sid);
      } catch (_) {
        return;
      }
    }
    all.removeWhere((e) => _rowKey(e) == key);
    _save(all);
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _ctrl.dispose();
    _inlineEditCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final loggedIn = context.watch<UserProvider>().isLoggedIn;
    return Scaffold(
      appBar: AppBar(
        title: const Row(
          children: [
            Icon(Icons.checklist, color: Color(0xFFCC0000), size: 22),
            SizedBox(width: 8),
            Text('Release Checklist', style: TextStyle(fontWeight: FontWeight.bold)),
          ],
        ),
        actions: [
          if (loggedIn)
            IconButton(
              icon: _syncing
                  ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(Icons.cloud_sync),
              onPressed: _syncing ? null : _syncFromServer,
            ),
        ],
      ),
          body: Column(
        children: [
          if (loggedIn)
            Container(
              width: double.infinity,
              margin: const EdgeInsets.fromLTRB(16, 8, 16, 0),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(
                gradient: LinearGradient(colors: [Colors.green.withValues(alpha: 0.1), Colors.green.withValues(alpha: 0.04)]),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: Colors.green.withValues(alpha: 0.2)),
              ),
              child: Row(
                children: [
                  Icon(Icons.cloud_done, size: 18, color: Colors.green[700]),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      _syncNote ?? 'Synced with server when online',
                      style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: Colors.green[800]),
                    ),
                  ),
                ],
              ),
            ),
          if (!loggedIn)
            Container(
              width: double.infinity,
              margin: const EdgeInsets.fromLTRB(16, 8, 16, 0),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(
                color: Colors.orange.withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: Colors.orange.withValues(alpha: 0.2)),
              ),
              child: const Row(
                children: [
                  Icon(Icons.cloud_off, size: 18, color: Colors.orange),
                  SizedBox(width: 8),
                  Text('Local checklist — sign in to sync', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: Colors.orange)),
                ],
              ),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
            child: Text(
              'Add new tasks below. Tap any task name in the list to edit it.',
              style: TextStyle(fontSize: 12, color: Colors.grey[600]),
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(16),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _ctrl,
                    textInputAction: TextInputAction.done,
                    decoration: const InputDecoration(
                      labelText: 'New task',
                      hintText: 'Type task name…',
                      prefixIcon: Icon(Icons.add_task, color: Color(0xFFCC0000)),
                      border: OutlineInputBorder(borderRadius: BorderRadius.all(Radius.circular(12))),
                    ),
                    onSubmitted: (_) => _add(),
                  ),
                ),
                const SizedBox(width: 12),
                Material(
                  color: const Color(0xFFCC0000),
                  shape: const CircleBorder(),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    onTap: _add,
                    customBorder: const CircleBorder(),
                    child: const SizedBox(
                      width: 48,
                      height: 48,
                      child: Icon(Icons.add, color: Colors.white, size: 28),
                    ),
                  ),
                ),
              ],
            ),
          ),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(
              children: [
                FilterChip(label: const Text('All'), selected: _f == 'all', onSelected: (_) => setState(() => _f = 'all')),
                const SizedBox(width: 8),
                FilterChip(label: const Text('Pending'), selected: _f == 'pending', onSelected: (_) => setState(() => _f = 'pending')),
                const SizedBox(width: 8),
                FilterChip(label: const Text('Done'), selected: _f == 'completed', onSelected: (_) => setState(() => _f = 'completed')),
              ],
            ),
          ),
          const SizedBox(height: 16),
          Expanded(
            child: _todos.isEmpty
                ? const Center(child: Text('No tasks'))
                : ListView.builder(
                    itemCount: _todos.length,
                    itemBuilder: (_, i) {
                      final t = _todos[i];
                      final done = t['isCompleted'] as bool? ?? false;
                      final action = t['action']?.toString();
                      return Card(
                        margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                          side: BorderSide(color: done ? Colors.green.withValues(alpha: 0.2) : Colors.grey.withValues(alpha: 0.15)),
                        ),
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(8, 8, 4, 8),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Padding(
                                padding: const EdgeInsets.only(top: 2),
                                child: SizedBox(
                                  width: 28,
                                  height: 28,
                                  child: Checkbox(
                                    value: done,
                                    onChanged: (_) => _toggle(t),
                                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
                                    activeColor: const Color(0xFFCC0000),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    _inlineEditKey == _rowKey(t)
                                        ? TextField(
                                            controller: _inlineEditCtrl,
                                            autofocus: true,
                                            style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 16),
                                            decoration: const InputDecoration(
                                              isDense: true,
                                              hintText: 'Task name',
                                              border: OutlineInputBorder(),
                                              contentPadding: EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                                            ),
                                            textInputAction: TextInputAction.done,
                                            onSubmitted: (_) => _commitInlineEdit(t),
                                            onTapOutside: (_) => _commitInlineEdit(t),
                                          )
                                        : InkWell(
                                            onTap: () => _startInlineEdit(t),
                                            borderRadius: BorderRadius.circular(6),
                                            child: Padding(
                                              padding: const EdgeInsets.symmetric(vertical: 4),
                                              child: Text(
                                                (t['content']?.toString() ?? '').trim().isEmpty
                                                    ? '(Tap to name this task)'
                                                    : t['content']!.toString(),
                                                style: TextStyle(
                                                  decoration: done ? TextDecoration.lineThrough : null,
                                                  fontWeight: done ? FontWeight.normal : FontWeight.w600,
                                                  color: done ? Colors.grey : const Color(0xFFCC0000),
                                                  fontStyle: (t['content']?.toString() ?? '').trim().isEmpty
                                                      ? FontStyle.italic
                                                      : null,
                                                ),
                                              ),
                                            ),
                                          ),
                                    const SizedBox(height: 2),
                                    Text(
                                      _taskSubtitle(t),
                                      style: const TextStyle(fontSize: 11),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 4),
                              _verticalToolStrip(
                                children: [
                                  _verticalToolButton(
                                    icon: Icons.edit_outlined,
                                    tooltip: 'Edit task name',
                                    onPressed: () => _startInlineEdit(t),
                                  ),
                                  if (action != null)
                                    _verticalToolButton(
                                      icon: Icons.open_in_new,
                                      tooltip: 'Open linked screen',
                                      onPressed: () => _openTaskAction(t),
                                    ),
                                  _verticalToolButton(
                                    icon: Icons.delete_outline,
                                    tooltip: 'Delete task',
                                    onPressed: () => _del(t),
                                    color: Colors.red,
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}

Future<void> _openExternalUrl(String url) async {
  final uri = Uri.parse(url);
  if (!await launchUrl(uri, mode: LaunchMode.externalApplication)) {
    throw Exception('Could not open $url');
  }
}

class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key});
  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  Future<Map<String, dynamic>>? _healthFuture;

  @override
  void initState() {
    super.initState();
    _refreshHealth();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      final theme = context.read<ThemeProvider>();
      await context.read<SettingsProvider>().syncFromCloud(theme);
    });
  }

  void _refreshHealth() {
    setState(() {
      _healthFuture = Api.checkHealth();
    });
  }

  Widget _sectionHeader(String title, IconData icon) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
      child: Row(
        children: [
          Icon(icon, size: 18, color: const Color(0xFFCC0000)),
          const SizedBox(width: 8),
          Text(title, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = context.watch<ThemeProvider>();
    final settings = context.watch<SettingsProvider>();
    final user = context.watch<UserProvider>();
    final categories = ['world', 'politics', 'business', 'tech', 'science', 'health', 'sports', 'local'];

    return Scaffold(
      appBar: AppBar(
        title: const Row(
          children: [
            Icon(Icons.settings, color: Color(0xFFCC0000), size: 22),
            SizedBox(width: 8),
            Text('Settings', style: TextStyle(fontWeight: FontWeight.bold)),
          ],
        ),
        actions: [
          IconButton(icon: const Icon(Icons.refresh), onPressed: _refreshHealth, tooltip: 'Refresh API status'),
        ],
      ),
      body: ListView(
        children: [
          const SizedBox(height: 8),
          _sectionHeader('Appearance & Preferences', Icons.palette_outlined),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Text('Select a theme', style: TextStyle(fontWeight: FontWeight.w600, color: Colors.grey[800])),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              children: kAppPalettes.map((p) {
                final selected = theme.colorTheme == p.id;
                return ChoiceChip(
                  label: Text(p.label),
                  selected: selected,
                  avatar: CircleAvatar(backgroundColor: p.seed, radius: 8),
                  onSelected: (_) => theme.setColorTheme(p.id),
                );
              }).toList(),
            ),
          ),
          SwitchListTile(
            secondary: Container(
              padding: const EdgeInsets.all(6),
              decoration: BoxDecoration(color: Colors.indigo.withValues(alpha: 0.1), borderRadius: BorderRadius.circular(8)),
              child: const Icon(Icons.dark_mode, color: Colors.indigo, size: 20),
            ),
            title: const Text('Dark mode'),
            subtitle: const Text('Saved on device; syncs when signed in'),
            value: theme.isDark,
            onChanged: (v) => settings.setDarkMode(v, theme),
          ),
          SwitchListTile(
            secondary: Container(
              padding: const EdgeInsets.all(6),
              decoration: BoxDecoration(color: Colors.blue.withValues(alpha: 0.1), borderRadius: BorderRadius.circular(8)),
              child: const Icon(Icons.notifications_outlined, color: Colors.blue, size: 20),
            ),
            title: const Text('Notifications'),
            value: settings.notificationsEnabled,
            onChanged: (v) => settings.setNotifications(v, theme),
          ),
          ListTile(
            leading: Container(
              padding: const EdgeInsets.all(6),
              decoration: BoxDecoration(color: Colors.teal.withValues(alpha: 0.1), borderRadius: BorderRadius.circular(8)),
              child: const Icon(Icons.category_outlined, color: Colors.teal, size: 20),
            ),
            title: const Text('Default report category'),
            subtitle: Text(settings.defaultCategory[0].toUpperCase() + settings.defaultCategory.substring(1)),
            trailing: DropdownButton<String>(
              value: categories.contains(settings.defaultCategory) ? settings.defaultCategory : 'local',
              items: categories.map((c) => DropdownMenuItem(value: c, child: Text(c[0].toUpperCase() + c.substring(1)))).toList(),
              onChanged: (v) {
                if (v != null) settings.setDefaultCategory(v, theme);
              },
            ),
          ),
          ListTile(
            leading: Container(
              padding: const EdgeInsets.all(6),
              decoration: BoxDecoration(color: Colors.purple.withValues(alpha: 0.1), borderRadius: BorderRadius.circular(8)),
              child: const Icon(Icons.language, color: Colors.purple, size: 20),
            ),
            title: const Text('Language'),
            subtitle: Text(AppLocalizations.nativeLabels[settings.language] ?? settings.language),
            trailing: DropdownButton<String>(
              value: AppLocalizations.nativeLabels.containsKey(settings.language) ? settings.language : 'en',
              items: AppLocalizations.nativeLabels.entries
                  .map((e) => DropdownMenuItem(value: e.key, child: Text(e.value)))
                  .toList(),
              onChanged: (v) {
                if (v != null) settings.setLanguage(v, theme);
              },
            ),
          ),
          const Divider(),
          _sectionHeader('News Interests', Icons.interests_outlined),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                'world', 'politics', 'tech', 'science', 'business', 'sports', 'local', 'health', 'entertainment', 'weather',
              ].map((key) {
                final selected = settings.newsInterests.contains(key);
                return FilterChip(
                  avatar: selected ? const Icon(Icons.check, size: 14) : null,
                  label: Text(key[0].toUpperCase() + key.substring(1)),
                  selected: selected,
                  selectedColor: _categoryColor(key).withValues(alpha: 0.2),
                  onSelected: (_) => settings.toggleNewsInterest(key, theme),
                );
              }).toList(),
            ),
          ),
          const SizedBox(height: 8),
          const Divider(),
          _sectionHeader('Account', Icons.person_outline),
          ListTile(
            leading: Container(
              padding: const EdgeInsets.all(6),
              decoration: BoxDecoration(color: Colors.green.withValues(alpha: 0.1), borderRadius: BorderRadius.circular(8)),
              child: Icon(user.isLoggedIn ? Icons.person : Icons.login, color: Colors.green, size: 20),
            ),
            title: Text(user.isLoggedIn ? (user.name ?? user.username ?? 'Signed in') : 'Sign in'),
            subtitle: Text(user.isLoggedIn ? (user.email ?? 'JWT session active') : 'Sync submissions and to-do list'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => showModalBottomSheet(
              context: context,
              isScrollControlled: true,
              builder: (_) => const AccountSheet(),
            ),
          ),
          const Divider(),
          _sectionHeader('Connection', Icons.dns_outlined),
          ListTile(
            leading: Container(
              padding: const EdgeInsets.all(6),
              decoration: BoxDecoration(color: Colors.orange.withValues(alpha: 0.1), borderRadius: BorderRadius.circular(8)),
              child: const Icon(Icons.dns_outlined, color: Colors.orange, size: 20),
            ),
            title: const Text('API base URL'),
            subtitle: Text('$kApiBaseUrl\nAll tabs use this HTTPS API'),
          ),
          FutureBuilder<Map<String, dynamic>>(
            future: _healthFuture,
            builder: (context, snapshot) {
              if (snapshot.connectionState != ConnectionState.done) {
                return const ListTile(
                  leading: SizedBox(width: 24, height: 24, child: CircularProgressIndicator(strokeWidth: 2)),
                  title: Text('Checking API status…'),
                );
              }
              if (snapshot.hasError) {
                return ListTile(
                  leading: const Icon(Icons.error_outline, color: Colors.red),
                  title: const Text('API unreachable'),
                  subtitle: Text('$snapshot.error'),
                );
              }
              final data = snapshot.data ?? {};
              final status = '${data['status'] ?? ''}'.toLowerCase();
              final ok = status.contains('ok') || status == 'healthy';
              final throttled = status == 'throttled' || data['http_code'] == 429;
              if (throttled) {
                return ListTile(
                  leading: const Icon(Icons.hourglass_top, color: Colors.orange),
                  title: const Text('API rate limited (temporary)'),
                  subtitle: Text(
                    '${data['message'] ?? 'Too many requests — wait a few minutes, then tap refresh.'}\n'
                    'News feeds may still work; only the health ping was throttled.',
                  ),
                  isThreeLine: true,
                );
              }
              if (status == 'error') {
                return ListTile(
                  leading: const Icon(Icons.error_outline, color: Colors.red),
                  title: const Text('API error'),
                  subtitle: Text('${data['message'] ?? 'Unknown error'}'),
                  isThreeLine: true,
                );
              }
              return ListTile(
                leading: Icon(ok ? Icons.check_circle : Icons.warning_amber, color: ok ? Colors.green : Colors.orange),
                title: Text(ok ? 'API online' : 'API responded'),
                subtitle: Text(
                  'service: ${data['service'] ?? 'unknown'} · v${data['api_version'] ?? '?'} · '
                  'db: ${data['db'] is Map ? (data['db'] as Map)['engine'] ?? '?' : '?'}',
                ),
              );
            },
          ),
          const Divider(),
          const ListTile(
            title: Text('Workflow shortcuts', style: TextStyle(fontWeight: FontWeight.bold)),
            subtitle: Text('Jump between interconnected tabs'),
          ),
          ListTile(
            leading: const Icon(Icons.public_outlined),
            title: const Text('World feed'),
            onTap: () => context.read<AppStateProvider>().goToTab(kTabWorld),
          ),
          ListTile(
            leading: const Icon(Icons.edit_note),
            title: const Text('Report / submit story'),
            onTap: () => context.read<AppStateProvider>().goToTab(kTabReport, reportSubTab: 0),
          ),
          if (user.isEditor)
            ListTile(
              leading: const Icon(Icons.rate_review),
              title: const Text('Editor review queue'),
              onTap: () => context.read<AppStateProvider>().goToTab(kTabReport, reportSubTab: 2),
            ),
          ListTile(
            leading: const Icon(Icons.search),
            title: const Text('Search & pick stories'),
            onTap: () => context.read<AppStateProvider>().goToTab(kTabSearch, searchPickMode: true),
          ),
          ListTile(
            leading: const Icon(Icons.insights),
            title: const Text('Analyze narrative'),
            onTap: () => context.read<AppStateProvider>().goToTab(kTabInsights),
          ),
          ListTile(
            leading: const Icon(Icons.picture_as_pdf),
            title: const Text('Daily PDF edition'),
            onTap: () => context.read<AppStateProvider>().goToTab(kTabPapers),
          ),
          ListTile(
            leading: const Icon(Icons.checklist),
            title: const Text('Release to-do list'),
            onTap: () => context.read<AppStateProvider>().goToTab(kTabTodo),
          ),
          const Divider(),
          _sectionHeader('Contact & publisher', Icons.contact_mail_outlined),
          ListTile(
            leading: Container(
              padding: const EdgeInsets.all(6),
              decoration: BoxDecoration(color: Colors.red.withValues(alpha: 0.1), borderRadius: BorderRadius.circular(8)),
              child: const Icon(Icons.contact_mail, color: Color(0xFFCC0000), size: 20),
            ),
            title: const Text('Contact us'),
            subtitle: Text('$kContactEmail · publisher info'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const ContactPage())),
          ),
          const Divider(),
          const ListTile(
            title: Text('Legal & support', style: TextStyle(fontWeight: FontWeight.bold)),
          ),
          ListTile(
            leading: const Icon(Icons.privacy_tip_outlined),
            title: const Text('Privacy policy'),
            onTap: () => _openExternalUrl(kPrivacyUrl),
          ),
          ListTile(
            leading: const Icon(Icons.help_outline),
            title: const Text('Support'),
            onTap: () => _openExternalUrl(kSupportUrl),
          ),
          ListTile(
            leading: const Icon(Icons.delete_forever, color: Colors.red),
            title: const Text('Delete account info'),
            subtitle: const Text('Built-in delete: World → profile → Delete Account'),
            onTap: () => _openExternalUrl(kDeleteAccountUrl),
          ),
          const Divider(),
          ListTile(
            leading: const Icon(Icons.info_outline),
            title: const Text('App version'),
            subtitle: Text('$kAppVersion · build from pubspec at release time'),
          ),
          const SizedBox(height: 24),
        ],
      ),
    );
  }
}

int? _truth(dynamic v) {
  if (v == null) return null;
  if (v is num) {
    if (v >= 0 && v <= 1) return (v * 100).round();
    return v.round();
  }
  final p = double.tryParse('$v');
  if (p == null) return null;
  return (p >= 0 && p <= 1) ? (p * 100).round() : p.round();
}