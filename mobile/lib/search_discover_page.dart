part of 'main.dart';

// ─── Search + Discover store (Hive hybrid) ───────────────────────────────────

class SearchPrefsStore {
  static Box get _box => Hive.box('search_prefs');

  static List<String> get followedTopics =>
      (_box.get('followedTopics') as List?)?.map((e) => e.toString()).toList() ?? [];

  static List<String> get savedStoryIds =>
      (_box.get('savedStoryIds') as List?)?.map((e) => e.toString()).toList() ?? [];

  static List<String> get recentSearches =>
      (_box.get('recentSearches') as List?)?.map((e) => e.toString()).toList() ?? [];

  static void addRecentSearch(String q) {
    final trimmed = q.trim();
    if (trimmed.isEmpty) return;
    final list = recentSearches.where((s) => s.toLowerCase() != trimmed.toLowerCase()).toList();
    _box.put('recentSearches', [trimmed, ...list].take(10).toList());
  }

  static bool isSaved(String id) => savedStoryIds.contains(id);

  static void toggleSaved(String id) {
    final ids = savedStoryIds;
    if (ids.contains(id)) {
      _box.put('savedStoryIds', ids.where((e) => e != id).toList());
    } else {
      _box.put('savedStoryIds', [id, ...ids]);
    }
  }

  static bool isFollowing(String topic) =>
      followedTopics.map((e) => e.toLowerCase()).contains(topic.toLowerCase());

  static void toggleFollowTopic(String topic) {
    final t = topic.trim();
    if (t.isEmpty) return;
    final list = followedTopics;
    if (list.map((e) => e.toLowerCase()).contains(t.toLowerCase())) {
      _box.put('followedTopics', list.where((e) => e.toLowerCase() != t.toLowerCase()).toList());
    } else {
      _box.put('followedTopics', [t, ...list]);
    }
  }

  /// Stories picked in Search for Report handoff (Hive hybrid).
  static Set<String> loadReportPickIds() {
    final raw = _box.get('reportPickStoryIds');
    if (raw is! List) return {};
    return raw.map((e) => e.toString()).where((e) => e.isNotEmpty).toSet();
  }

  static void saveReportPickIds(Set<String> ids) {
    _box.put('reportPickStoryIds', ids.toList());
  }
}

enum SearchDiscoverTab { explore, latest, following, saved }

enum SearchSort { recent, relevant, discussed }

enum SearchDateRange { all, day, week, month }

class SearchFilters {
  const SearchFilters({
    this.category,
    this.location = '',
    this.verifiedOnly = false,
    this.breakingOnly = false,
    this.hasMedia = false,
    this.newOnly = false,
    this.dateRange = SearchDateRange.all,
    this.sort = SearchSort.recent,
  });

  final String? category;
  final String location;
  final bool verifiedOnly;
  final bool breakingOnly;
  final bool hasMedia;
  final bool newOnly;
  final SearchDateRange dateRange;
  final SearchSort sort;

  SearchFilters copyWith({
    String? category,
    String? location,
    bool? verifiedOnly,
    bool? breakingOnly,
    bool? hasMedia,
    bool? newOnly,
    SearchDateRange? dateRange,
    SearchSort? sort,
    bool clearCategory = false,
  }) =>
      SearchFilters(
        category: clearCategory ? null : (category ?? this.category),
        location: location ?? this.location,
        verifiedOnly: verifiedOnly ?? this.verifiedOnly,
        breakingOnly: breakingOnly ?? this.breakingOnly,
        hasMedia: hasMedia ?? this.hasMedia,
        newOnly: newOnly ?? this.newOnly,
        dateRange: dateRange ?? this.dateRange,
        sort: sort ?? this.sort,
      );

  String get summary {
    final parts = <String>[];
    if (category != null) parts.add(category!);
    parts.add(switch (dateRange) {
      SearchDateRange.day => 'Last 24h',
      SearchDateRange.week => 'Last 7 days',
      SearchDateRange.month => 'Last 30 days',
      SearchDateRange.all => 'Any date',
    });
    if (newOnly) parts.add('New');
    if (verifiedOnly) parts.add('Verified');
    if (breakingOnly) parts.add('Breaking');
    return parts.join(' · ');
  }
}

String _storyId(Map<String, dynamic> s) => s['id']?.toString() ?? s['title']?.toString() ?? '';

String _storySummary(Map<String, dynamic> item) {
  final s = item['summary']?.toString() ?? '';
  if (s.isNotEmpty) return s;
  final b = item['body']?.toString() ?? '';
  return b.length > 160 ? '${b.substring(0, 157)}…' : b;
}

DateTime? _storyTime(Map<String, dynamic> item) {
  for (final k in ['published_at', 'created_at', 'updated_at']) {
    final d = DateTime.tryParse(item[k]?.toString() ?? '');
    if (d != null) return d;
  }
  return null;
}

String _timeAgo(Map<String, dynamic> item) {
  final t = _storyTime(item);
  if (t == null) return '';
  final diff = DateTime.now().difference(t);
  if (diff.inMinutes < 1) return 'Just now';
  if (diff.inMinutes < 60) return '${diff.inMinutes} min ago';
  if (diff.inHours < 24) return '${diff.inHours} hr ago';
  if (diff.inDays < 7) return '${diff.inDays} days ago';
  return '${t.month}/${t.day}/${t.year}';
}

bool _isVerifiedStory(Map<String, dynamic> s) {
  final ti = _truth(s['truth_index']);
  return ti != null && ti >= 70;
}

bool _hasMedia(Map<String, dynamic> s) {
  final m = s['media_urls'];
  return m is List && m.isNotEmpty;
}

bool _isLiveStory(Map<String, dynamic> s) {
  final t = _storyTime(s);
  if (t == null || DateTime.now().difference(t).inHours > 3) return false;
  final text = '${s['title']} ${s['body']}'.toLowerCase();
  return RegExp(r'\b(live|breaking|underway|emergency summit)\b').hasMatch(text);
}

bool _isDevelopingStory(Map<String, dynamic> s) {
  if (s['status']?.toString() == 'pending') return true;
  final text = '${s['title']} ${s['body']}'.toLowerCase();
  return RegExp(r'\b(developing|update|alert|disruption)\b').hasMatch(text);
}

bool _isNewStory(Map<String, dynamic> s) {
  final t = _storyTime(s);
  return t != null && DateTime.now().difference(t).inMinutes <= 90;
}

List<Map<String, dynamic>> _applySearchFilters(
  List<Map<String, dynamic>> items,
  SearchFilters f,
) {
  return items.where((s) {
    if (f.category != null && !_storyMatchesCategory(s, f.category!.toLowerCase())) return false;
    if (f.location.trim().isNotEmpty) {
      final loc = s['location']?.toString().toLowerCase() ?? '';
      if (!loc.contains(f.location.trim().toLowerCase())) return false;
    }
    if (f.verifiedOnly && !_isVerifiedStory(s)) return false;
    if (f.breakingOnly && !_isLiveStory(s) && !_isDevelopingStory(s)) return false;
    if (f.hasMedia && !_hasMedia(s)) return false;
    if (f.newOnly && !_isNewStory(s)) return false;
    final t = _storyTime(s);
    if (f.dateRange != SearchDateRange.all && t != null) {
      final maxAge = switch (f.dateRange) {
        SearchDateRange.day => const Duration(hours: 24),
        SearchDateRange.week => const Duration(days: 7),
        SearchDateRange.month => const Duration(days: 30),
        SearchDateRange.all => const Duration(days: 99999),
      };
      if (DateTime.now().difference(t) > maxAge) return false;
    }
    return true;
  }).toList();
}

List<Map<String, dynamic>> _sortStories(List<Map<String, dynamic>> items, SearchSort sort) {
  final list = List<Map<String, dynamic>>.from(items);
  switch (sort) {
    case SearchSort.recent:
      list.sort((a, b) {
        final ta = _storyTime(a) ?? DateTime.fromMillisecondsSinceEpoch(0);
        final tb = _storyTime(b) ?? DateTime.fromMillisecondsSinceEpoch(0);
        return tb.compareTo(ta);
      });
    case SearchSort.relevant:
      list.sort((a, b) {
        final ta = _truth(a['truth_index']) ?? 0;
        final tb = _truth(b['truth_index']) ?? 0;
        return tb.compareTo(ta);
      });
    case SearchSort.discussed:
      list.sort((a, b) {
        final la = (a['body']?.toString() ?? '').length;
        final lb = (b['body']?.toString() ?? '').length;
        return lb.compareTo(la);
      });
  }
  return list;
}

List<Map<String, dynamic>> _forYouStories(
  List<Map<String, dynamic>> items,
  List<String> interests, {
  String defaultCategory = 'local',
}) {
  final interestSet = {
    ...interests.map((e) => e.toLowerCase()),
    defaultCategory.toLowerCase(),
  };
  final matched = items.where((s) {
    final cat = s['category']?.toString().toLowerCase() ?? '';
    return interestSet.any((i) => cat == i || cat.contains(i) || i.contains(cat));
  }).toList();
  if (defaultCategory.toLowerCase() == 'local') {
    final local = matched
        .where((s) => (s['category']?.toString().toLowerCase() ?? '') == 'local')
        .toList();
    if (local.isNotEmpty) {
      final rest = matched.where((s) => !local.contains(s)).toList();
      return [...local, ...rest].take(6).toList();
    }
  }
  return (matched.isEmpty ? items : matched).take(6).toList();
}

/// Published stories in the local category — powers the "Local For You" rail.
List<Map<String, dynamic>> _localForYouStories(List<Map<String, dynamic>> items) {
  final local = items
      .where((s) => (s['category']?.toString().toLowerCase() ?? '') == 'local')
      .toList();
  local.sort((a, b) {
    final ta = _storyTime(a) ?? DateTime.fromMillisecondsSinceEpoch(0);
    final tb = _storyTime(b) ?? DateTime.fromMillisecondsSinceEpoch(0);
    return tb.compareTo(ta);
  });
  return local.take(6).toList();
}

class _LiveUpdate {
  const _LiveUpdate({required this.label, required this.title, required this.subtitle, required this.isLive});
  final String label;
  final String title;
  final String subtitle;
  final bool isLive;
}

List<_LiveUpdate> _liveUpdates(List<Map<String, dynamic>> items) {
  final updates = <_LiveUpdate>[];
  for (final s in items) {
    if (_isLiveStory(s)) {
      updates.add(_LiveUpdate(
        label: 'LIVE',
        title: s['title']?.toString() ?? 'Live update',
        subtitle: 'Updated ${_timeAgo(s)}',
        isLive: true,
      ));
    } else if (_isDevelopingStory(s)) {
      updates.add(_LiveUpdate(
        label: 'DEVELOPING',
        title: s['title']?.toString() ?? 'Developing story',
        subtitle: 'Updated ${_timeAgo(s)}',
        isLive: false,
      ));
    } else if (_isNewStory(s)) {
      updates.add(_LiveUpdate(
        label: 'NEW',
        title: s['title']?.toString() ?? 'New story',
        subtitle: 'Published ${_timeAgo(s)}',
        isLive: false,
      ));
    }
    if (updates.length >= 5) break;
  }
  return updates;
}

// ─── Search + Discover page ──────────────────────────────────────────────────

class SearchPage extends StatefulWidget {
  const SearchPage({super.key});
  @override
  State<SearchPage> createState() => _SearchPageState();
}

class _SearchPageState extends State<SearchPage> {
  final _q = TextEditingController();
  Future<StoryFeed>? _feedFuture;
  Future<StoryFeed>? _searchFuture;
  SearchDiscoverTab _tab = SearchDiscoverTab.explore;
  SearchFilters _filters = const SearchFilters();
  bool _searchMode = false;
  bool _pickMode = false;
  final Set<String> _pickedIds = SearchPrefsStore.loadReportPickIds();
  List<Map<String, dynamic>> _lastFeedItems = const [];
  List<Map<String, dynamic>> _pickPool = const [];
  AppStateProvider? _appState;
  int _lastFeedRefresh = 0;

  static const _trendingTopics = ['World Affairs', 'AI', 'Markets', 'Local', 'Sports'];
  static const _browseCategories = [
    'World', 'Politics', 'Business', 'Tech', 'Science', 'Sports', 'Local', 'Health', 'Culture',
  ];
  static const _trendingSearches = ['Global food prices', 'AI technology', 'Hurricane season'];

  @override
  void initState() {
    super.initState();
    _feedFuture = Api.fetchDiscoverFeed();
    _q.addListener(() {
      if (mounted) setState(() {});
      if (_q.text.trim().isEmpty && _searchMode) {
        setState(() {
          _searchMode = false;
          _searchFuture = null;
        });
      }
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final app = context.read<AppStateProvider>();
    if (!identical(_appState, app)) {
      _appState?.removeListener(_onAppHandoff);
      _appState = app;
      _lastFeedRefresh = app.feedRefresh;
      app.addListener(_onAppHandoff);
    }
    _onAppHandoff();
  }

  void _onAppHandoff() {
    if (!mounted || _appState == null) return;
    if (_appState!.feedRefresh != _lastFeedRefresh) {
      _lastFeedRefresh = _appState!.feedRefresh;
      _reloadFeed();
    }
    if (_appState!.takeSearchPickMode()) {
      setState(() {
        _pickMode = true;
        _searchMode = false;
        _tab = SearchDiscoverTab.latest;
        _pickedIds
          ..clear()
          ..addAll(SearchPrefsStore.loadReportPickIds());
      });
    }
  }

  @override
  void dispose() {
    _appState?.removeListener(_onAppHandoff);
    _q.dispose();
    super.dispose();
  }

  void _reloadFeed() {
    setState(() {
      _feedFuture = Api.fetchDiscoverFeed();
    });
  }

  void _persistPicks() => SearchPrefsStore.saveReportPickIds(_pickedIds);

  void _togglePickMode() {
    setState(() {
      _pickMode = !_pickMode;
      if (_pickMode) {
        _searchMode = false;
        _tab = SearchDiscoverTab.latest;
      }
    });
  }

  void _togglePicked(String id, bool picked) {
    setState(() {
      if (picked) {
        _pickedIds.add(id);
      } else {
        _pickedIds.remove(id);
      }
      _persistPicks();
    });
  }

  void _clearPicks() {
    setState(() {
      _pickedIds.clear();
      _persistPicks();
    });
  }

  void _pickAllVisible(List<Map<String, dynamic>> items) {
    setState(() {
      for (final s in items) {
        final id = _storyId(s);
        if (id.isNotEmpty) _pickedIds.add(id);
      }
      _persistPicks();
    });
  }

  List<Map<String, dynamic>> _pickedStories(List<Map<String, dynamic>> pool) {
    return pool.where((s) => _pickedIds.contains(_storyId(s))).toList();
  }

  Future<void> _reviewAndAddToReport(List<Map<String, dynamic>> pool) async {
    final picked = _pickedStories(pool);
    if (picked.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Select at least one story (tap checkbox or story row)')),
      );
      return;
    }
    final proceed = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) => _ReportPickReviewSheet(stories: picked),
    );
    if (proceed == true && mounted) {
      _prefillReportFromStories(context, picked);
      setState(() {
        _pickedIds.clear();
        _pickMode = false;
        _persistPicks();
      });
    }
  }

  void _runSearch([String? query]) {
    final text = (query ?? _q.text).trim();
    if (text.isEmpty) return;
    SearchPrefsStore.addRecentSearch(text);
    setState(() {
      _searchMode = true;
      if (query != null) _q.text = query;
      _searchFuture = Api.search(text);
    });
  }

  Future<void> _addSearchAsTodo() async {
    final text = _q.text.trim();
    if (text.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Type something to add as a To-Do task')),
      );
      return;
    }
    final err = await TodoStore.add(text);
    if (!mounted) return;
    if (err != null) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(err)));
      return;
    }
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('Added "$text" to Release Checklist'),
        action: SnackBarAction(
          label: 'Open To-Do',
          onPressed: () => context.read<AppStateProvider>().goToTab(kTabTodo),
        ),
      ),
    );
  }

  void _openFilters() async {
    final result = await showModalBottomSheet<SearchFilters>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) => _SearchFiltersSheet(initial: _filters),
    );
    if (result != null) setState(() => _filters = result);
  }

  void _openStory(BuildContext context, Map<String, dynamic> story) {
    Navigator.push(context, MaterialPageRoute(builder: (_) => StoryDetail(item: story)));
  }

  List<Map<String, dynamic>> _processItems(List<Map<String, dynamic>> raw) {
    var items = _applySearchFilters(raw, _filters);
    items = _sortStories(items, _filters.sort);
    return items;
  }

  List<Map<String, dynamic>> _tabItems(List<Map<String, dynamic>> all, {List<String> interests = const []}) {
    switch (_tab) {
      case SearchDiscoverTab.explore:
        return _processItems(all);
      case SearchDiscoverTab.latest:
        return _sortStories(_processItems(all), SearchSort.recent);
      case SearchDiscoverTab.following:
        final topics = {
          ...SearchPrefsStore.followedTopics.map((e) => e.toLowerCase()),
          ...interests,
        };
        return _processItems(all.where((s) {
          final cat = s['category']?.toString().toLowerCase() ?? '';
          final title = s['title']?.toString().toLowerCase() ?? '';
          return topics.any((t) => cat.contains(t) || title.contains(t));
        }).toList());
      case SearchDiscoverTab.saved:
        final ids = SearchPrefsStore.savedStoryIds.toSet();
        return _processItems(all.where((s) => ids.contains(_storyId(s))).toList());
    }
  }

  void _onChipTap(String chip) {
    if (chip == 'My Stories') {
      context.read<AppStateProvider>().goToTab(kTabReport, reportSubTab: 1);
      return;
    }
    if (chip == 'Saved') {
      setState(() {
        _searchMode = false;
        _tab = SearchDiscoverTab.saved;
      });
      return;
    }
    if (chip == 'Following') {
      setState(() {
        _searchMode = false;
        _tab = SearchDiscoverTab.following;
      });
      return;
    }
    if (chip == 'Near Me' || chip == 'Local') {
      setState(() {
        _filters = _filters.copyWith(category: 'local', location: '', clearCategory: false);
        _searchMode = false;
        _tab = SearchDiscoverTab.explore;
      });
      return;
    }
    if (chip == 'Breaking News' || chip == 'Trending Reports') {
      setState(() {
        _filters = _filters.copyWith(breakingOnly: true);
        _searchMode = false;
      });
      return;
    }
    if (chip == 'New Stories') {
      setState(() {
        _filters = _filters.copyWith(newOnly: true);
        _searchMode = false;
        _tab = SearchDiscoverTab.latest;
        _pickMode = true;
      });
      return;
    }
    if (chip == 'Unverified') {
      setState(() {
        _filters = const SearchFilters();
        _searchMode = false;
      });
      _runSearch('pending verification');
      return;
    }
    if (_browseCategories.contains(chip) || _trendingTopics.contains(chip)) {
      setState(() {
        _filters = _filters.copyWith(category: chip.toLowerCase().replaceAll(' affairs', ''));
        _searchMode = false;
        _tab = SearchDiscoverTab.explore;
      });
      return;
    }
    _runSearch(chip);
  }

  Widget _discoverTabStrip() {
    return _verticalToolStrip(
      width: 44,
      children: [
        _verticalToolButton(
          icon: Icons.explore_outlined,
          tooltip: 'Explore',
          selected: _tab == SearchDiscoverTab.explore,
          onPressed: () => setState(() => _tab = SearchDiscoverTab.explore),
        ),
        _verticalToolButton(
          icon: Icons.schedule,
          tooltip: 'Latest',
          selected: _tab == SearchDiscoverTab.latest,
          onPressed: () => setState(() => _tab = SearchDiscoverTab.latest),
        ),
        _verticalToolButton(
          icon: Icons.rss_feed,
          tooltip: 'Following',
          selected: _tab == SearchDiscoverTab.following,
          onPressed: () => setState(() => _tab = SearchDiscoverTab.following),
        ),
        _verticalToolButton(
          icon: Icons.bookmark_outline,
          tooltip: 'Saved',
          selected: _tab == SearchDiscoverTab.saved,
          onPressed: () => setState(() => _tab = SearchDiscoverTab.saved),
        ),
      ],
    );
  }

  Widget _discoverQuickTools() {
    return _verticalToolStrip(
      children: [
        _verticalToolButton(
          icon: Icons.playlist_add_check,
          tooltip: 'Pick for Report',
          selected: _pickMode,
          onPressed: _togglePickMode,
        ),
        _verticalToolButton(icon: Icons.fiber_new, tooltip: 'New stories', onPressed: () => _onChipTap('New Stories')),
        _verticalToolButton(icon: Icons.place_outlined, tooltip: 'Local For You', onPressed: () => _onChipTap('Local')),
        _verticalToolButton(icon: Icons.campaign_outlined, tooltip: 'Breaking', onPressed: () => _onChipTap('Breaking News')),
        _verticalToolButton(icon: Icons.smart_toy_outlined, tooltip: 'AI', onPressed: () => _onChipTap('AI')),
        _verticalToolButton(icon: Icons.edit_note, tooltip: 'My Stories', onPressed: () => _onChipTap('My Stories')),
        _verticalToolButton(icon: Icons.bookmark_outline, tooltip: 'Saved', onPressed: () => _onChipTap('Saved')),
        _verticalToolButton(icon: Icons.tune, tooltip: 'Filters', onPressed: _openFilters),
      ],
    );
  }

  Widget _pickModeBanner() {
    if (!_pickMode) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 6, 16, 0),
      child: Card(
        color: const Color(0xFFCC0000).withValues(alpha: 0.07),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Row(
                children: [
                  Icon(Icons.playlist_add_check, color: Color(0xFFCC0000), size: 18),
                  SizedBox(width: 8),
                  Text('Pick stories for Report', style: TextStyle(fontWeight: FontWeight.bold)),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                'Feed: citizen API (published + pending), cached offline. '
                'Check Truth Index, select stories, then tap Add to Report.',
                style: TextStyle(fontSize: 11, color: Colors.grey[700], height: 1.35),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _pickActionBar(List<Map<String, dynamic>> pool) {
    if (!_pickMode || _pickedIds.isEmpty) return const SizedBox.shrink();
    final picked = _pickedStories(pool);
    final truthVals = picked.map((s) => _truth(s['truth_index'])).whereType<int>().toList();
    final avg = truthVals.isEmpty ? null : (truthVals.reduce((a, b) => a + b) / truthVals.length).round();
  return Material(
      elevation: 8,
      color: Theme.of(context).colorScheme.surface,
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text('${picked.length} selected', style: const TextStyle(fontWeight: FontWeight.bold)),
                    if (avg != null)
                      Text('Avg Truth Index: $avg%', style: TextStyle(fontSize: 11, color: Colors.grey[700]))
                    else
                      Text('Truth Index pending on some picks', style: TextStyle(fontSize: 11, color: Colors.grey[700])),
                  ],
                ),
              ),
              TextButton(onPressed: _clearPicks, child: const Text('Clear')),
              const SizedBox(width: 4),
              FilledButton.icon(
                onPressed: () => _reviewAndAddToReport(pool),
                icon: const Icon(Icons.edit_note, size: 18),
                label: const Text('Review & Report'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _storyCard(
    BuildContext context,
    Map<String, dynamic> story, {
    required VoidCallback onChanged,
    VoidCallback? onReload,
    bool compact = false,
    bool featured = false,
  }) {
    final id = _storyId(story);
    final pickProps = (
      pickMode: _pickMode,
      isPicked: _pickedIds.contains(id),
      onPickChanged: (v) => _togglePicked(id, v),
      onOpen: () => _openStory(context, story),
    );
    if (featured) {
      return _FeaturedStoryCard(
        item: story,
        onTap: pickProps.pickMode ? () => _togglePicked(id, !pickProps.isPicked) : pickProps.onOpen,
        onChanged: onChanged,
        onReload: onReload,
        pickMode: pickProps.pickMode,
        isPicked: pickProps.isPicked,
        onPickChanged: pickProps.onPickChanged,
        onOpenDetail: pickProps.onOpen,
      );
    }
    return _DiscoverStoryCard(
      item: story,
      compact: compact,
      onTap: pickProps.pickMode ? () => _togglePicked(id, !pickProps.isPicked) : pickProps.onOpen,
      onChanged: onChanged,
      onReload: onReload,
      pickMode: pickProps.pickMode,
      isPicked: pickProps.isPicked,
      onPickChanged: pickProps.onPickChanged,
      onOpenDetail: pickProps.onOpen,
    );
  }

  Widget _emptyLocalForYou(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Card(
        color: const Color(0xFFCC0000).withValues(alpha: 0.05),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Row(
                children: [
                  Icon(Icons.place_outlined, color: Color(0xFFCC0000), size: 20),
                  SizedBox(width: 8),
                  Text('No local stories yet', style: TextStyle(fontWeight: FontWeight.bold)),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                'Local reports appear here after you or your community submit them from Report. '
                'Tap the pin icon on the left to filter local category.',
                style: TextStyle(fontSize: 12, color: Colors.grey[700], height: 1.4),
              ),
              const SizedBox(height: 12),
              FilledButton.tonalIcon(
                onPressed: () => context.read<AppStateProvider>().goToTab(kTabReport, reportSubTab: 0),
                icon: const Icon(Icons.edit_note, size: 18),
                label: const Text('Report local news'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<SettingsProvider>();
    return Scaffold(
      appBar: AppBar(
        title: const Row(
          children: [
            Icon(Icons.search, color: Color(0xFFCC0000), size: 22),
            SizedBox(width: 8),
            Text('Discover', style: TextStyle(fontWeight: FontWeight.bold)),
          ],
        ),
        actions: [
          if (_pickMode && _lastFeedItems.isNotEmpty)
            IconButton(
              icon: const Icon(Icons.select_all),
              tooltip: 'Select visible stories',
              onPressed: () => _pickAllVisible(_processItems(_tabItems(_lastFeedItems))),
            ),
          IconButton(
            icon: Icon(_pickMode ? Icons.playlist_add_check : Icons.playlist_add),
            tooltip: _pickMode ? 'Exit pick mode' : 'Pick stories for Report',
            onPressed: _togglePickMode,
          ),
          IconButton(icon: const Icon(Icons.refresh), tooltip: 'Refresh feed', onPressed: _reloadFeed),
        ],
      ),
      bottomNavigationBar: _pickMode ? _pickActionBar(_pickPool) : null,
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            child: TextField(
              controller: _q,
              onSubmitted: _runSearch,
              decoration: InputDecoration(
                hintText: 'Search headlines, people, places…',
                prefixIcon: Container(
                  margin: const EdgeInsets.only(left: 4),
                  decoration: BoxDecoration(
                    color: const Color(0xFFCC0000).withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: const Icon(Icons.search, color: Color(0xFFCC0000)),
                ),
                suffixIcon: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (_q.text.trim().isNotEmpty)
                      IconButton(
                        icon: const Icon(Icons.playlist_add_check, color: Color(0xFFCC0000)),
                        tooltip: 'Add as To-Do task',
                        onPressed: _addSearchAsTodo,
                      ),
                    if (SearchPrefsStore.recentSearches.isNotEmpty && _q.text.isEmpty)
                      PopupMenuButton<String>(
                        icon: const Icon(Icons.history, size: 20),
                        tooltip: 'Recent searches',
                        onSelected: (q) {
                          _q.text = q;
                          _runSearch(q);
                        },
                        itemBuilder: (_) => SearchPrefsStore.recentSearches.take(5).map((q) => PopupMenuItem(value: q, child: Text(q))).toList(),
                      ),
                    IconButton(
                      icon: const Icon(Icons.tune),
                      tooltip: 'Filters',
                      onPressed: _openFilters,
                    ),
                  ],
                ),
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
                filled: true,
                fillColor: Theme.of(context).colorScheme.surfaceContainerHighest.withValues(alpha: 0.35),
              ),
            ),
          ),
          if (_filters.summary != 'Any date' || _filters.category != null || _filters.verifiedOnly || _filters.newOnly)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 6, 16, 0),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Chip(
                  avatar: const Icon(Icons.filter_list, size: 16),
                  label: Text('${_filters.summary}${_filters.sort != SearchSort.recent ? ' · ${_filters.sort.name}' : ''}'),
                  onDeleted: () => setState(() => _filters = const SearchFilters()),
                ),
              ),
            ),
          _pickModeBanner(),
          if (!_searchMode) ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 6, 16, 0),
              child: Text(
                'Tabs & shortcuts on the left — tap icons to switch views',
                style: TextStyle(fontSize: 11, color: Colors.grey[600]),
              ),
            ),
          ],
          Expanded(
            child: _searchMode
                ? _buildSearchResults()
                : Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Padding(
                        padding: const EdgeInsets.fromLTRB(6, 4, 0, 8),
                        child: Column(
                          children: [
                            _discoverTabStrip(),
                            const SizedBox(height: 6),
                            Expanded(child: SingleChildScrollView(child: _discoverQuickTools())),
                          ],
                        ),
                      ),
                      Expanded(child: _buildDiscoverFeed(settings)),
                    ],
                  ),
          ),
        ],
      ),
    );
  }

  Widget _buildSearchResults() {
    return FutureBuilder<StoryFeed>(
      future: _searchFuture,
      builder: (c, s) {
        if (s.connectionState != ConnectionState.done) {
          return const Column(
            children: [
              LinearProgressIndicator(minHeight: 3),
              Expanded(
                child: Center(
                  child: Text('Searching…', style: TextStyle(color: Colors.black54)),
                ),
              ),
            ],
          );
        }
        if (s.hasError) return Center(child: Text('${s.error}'));
        final feed = s.data!;
        var items = _processItems(feed.items);
        if (items.isEmpty) return _emptySearchState();
        _lastFeedItems = feed.items;
        _pickPool = feed.items;
        return ListView.builder(
          padding: const EdgeInsets.all(16),
          itemCount: items.length + 1,
          itemBuilder: (_, i) {
            if (i == 0) return _feedSourceBanner(feed.source);
            return _storyCard(
              c,
              items[i - 1],
              onChanged: () => setState(() {}),
              onReload: () {
                _reloadFeed();
                setState(() {});
              },
            );
          },
        );
      },
    );
  }

  Widget _emptySearchState() {
    return ListView(
      padding: const EdgeInsets.all(24),
      children: [
        const Icon(Icons.travel_explore, size: 56, color: Color(0xFFCC0000)),
        const SizedBox(height: 16),
        const Text('Search news from around the world', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 18), textAlign: TextAlign.center),
        const SizedBox(height: 12),
        Text('Try searching for:', style: TextStyle(color: Colors.grey[700])),
        const SizedBox(height: 8),
        ...['AI regulation', 'Tampa local news', 'Global markets', 'Climate research'].map(
          (e) => ListTile(
            leading: const Icon(Icons.search, size: 20),
            title: Text(e),
            onTap: () => _runSearch(e),
          ),
        ),
        const SizedBox(height: 16),
        const Text('Trending Searches', style: TextStyle(fontWeight: FontWeight.bold)),
        const SizedBox(height: 8),
        ..._trendingSearches.asMap().entries.map(
          (e) => ListTile(
            leading: CircleAvatar(
              radius: 14,
              backgroundColor: const Color(0xFFCC0000).withValues(alpha: 0.12),
              child: Text('${e.key + 1}', style: const TextStyle(fontSize: 12, color: Color(0xFFCC0000))),
            ),
            title: Text(e.value),
            onTap: () => _runSearch(e.value),
          ),
        ),
        const SizedBox(height: 8),
        const Text('Or explore today\'s top stories below.', style: TextStyle(fontSize: 12)),
        const SizedBox(height: 16),
        FilledButton(onPressed: () => setState(() => _searchMode = false), child: const Text('Browse discover feed')),
      ],
    );
  }

  Widget _buildDiscoverFeed(SettingsProvider settings) {
    return FutureBuilder<StoryFeed>(
      future: _feedFuture,
      builder: (c, s) {
        if (s.connectionState != ConnectionState.done) {
          return const Column(
            children: [
              LinearProgressIndicator(minHeight: 3),
              Expanded(
                child: Center(
                  child: Text('Loading discover feed…', style: TextStyle(color: Colors.black54)),
                ),
              ),
            ],
          );
        }
        if (s.hasError) {
          return Center(child: Text('Could not load feed: ${s.error}'));
        }
        final feed = s.data!;
        final all = feed.items;
        _lastFeedItems = all;
        _pickPool = all;
        final items = _tabItems(all, interests: settings.newsInterests);
        final forYou = _forYouStories(
          all,
          settings.newsInterests,
          defaultCategory: settings.defaultCategory,
        );
        final localForYou = _localForYouStories(all);
        final live = _liveUpdates(all);
        final featured = forYou.isNotEmpty
            ? forYou.first
            : (items.isNotEmpty ? items.first : null);
        final latest = items.length > 1 ? items.sublist(1, items.length.clamp(1, 20)) : <Map<String, dynamic>>[];

        return RefreshIndicator(
          onRefresh: () async {
            _reloadFeed();
            await _feedFuture;
          },
          child: ListView(
            padding: const EdgeInsets.only(bottom: 24),
            children: [
              _feedSourceBanner(feed.source),
              if (live.isNotEmpty && _tab == SearchDiscoverTab.explore) ...[
                _sectionTitle('Live & Developing'),
                ...live.map(_liveTile),
              ],
              if (_tab == SearchDiscoverTab.following && settings.newsInterests.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                  child: Text(
                    'Because you follow ${settings.newsInterests.take(3).join(", ")}',
                    style: TextStyle(fontSize: 12, color: Colors.grey[600], fontStyle: FontStyle.italic),
                  ),
                ),
              if (featured != null && _tab != SearchDiscoverTab.saved) ...[
                _sectionTitle(_tab == SearchDiscoverTab.explore ? 'For You' : _tabLabel(_tab)),
                _storyCard(
                  c,
                  featured,
                  featured: true,
                  onChanged: () => setState(() {}),
                  onReload: () {
                    _reloadFeed();
                    setState(() {});
                  },
                ),
              ],
              if (_tab == SearchDiscoverTab.explore) ...[
                _sectionTitle('Local For You'),
                if (localForYou.isEmpty)
                  _emptyLocalForYou(c)
                else
                  ...localForYou.map(
                    (story) => Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      child: _storyCard(
                        c,
                        story,
                        compact: true,
                        onChanged: () => setState(() {}),
                        onReload: () {
                          _reloadFeed();
                          setState(() {});
                        },
                      ),
                    ),
                  ),
              ],
              if (latest.isNotEmpty) ...[
                _sectionTitle('Latest News'),
                ...latest.map(
                  (story) => Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: _storyCard(
                      c,
                      story,
                      compact: true,
                      onChanged: () => setState(() {}),
                      onReload: () {
                        _reloadFeed();
                        setState(() {});
                      },
                    ),
                  ),
                ),
              ],
              if (items.isEmpty)
                Padding(
                  padding: const EdgeInsets.all(32),
                  child: Text(
                    _tab == SearchDiscoverTab.saved
                        ? 'No saved stories yet. Tap ♡ on any article.'
                        : 'No stories match this view. Try Explore or adjust filters.',
                    textAlign: TextAlign.center,
                  ),
                ),
              if (_tab == SearchDiscoverTab.explore) ...[
                _sectionTitle('Browse by Category'),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: _browseCategories
                        .map((cat) => ActionChip(
                              label: Text(cat),
                              onPressed: () => _onChipTap(cat),
                            ))
                        .toList(),
                  ),
                ),
                if (SearchPrefsStore.recentSearches.isNotEmpty) ...[
                  _sectionTitle('Recent Searches'),
                  ...SearchPrefsStore.recentSearches.map(
                    (q) => ListTile(
                      leading: const Icon(Icons.history),
                      title: Text(q),
                      onTap: () => _runSearch(q),
                    ),
                  ),
                ],
              ],
            ],
          ),
        );
      },
    );
  }

  String _tabLabel(SearchDiscoverTab t) => switch (t) {
        SearchDiscoverTab.latest => 'Latest',
        SearchDiscoverTab.following => 'Following',
        SearchDiscoverTab.saved => 'Saved',
        _ => 'For You',
      };

  Widget _sectionTitle(String title) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
        child: Row(
          children: [
            Container(width: 3, height: 16, decoration: BoxDecoration(color: const Color(0xFFCC0000), borderRadius: BorderRadius.circular(2))),
            const SizedBox(width: 8),
            Text(title, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
          ],
        ),
      );

  Widget _liveTile(_LiveUpdate u) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (u.isLive)
              Container(
                width: 8,
                height: 8,
                margin: const EdgeInsets.only(top: 6, right: 8),
                decoration: const BoxDecoration(color: Colors.red, shape: BoxShape.circle),
              )
            else
              Text('●', style: TextStyle(color: Colors.grey[600], fontSize: 12)),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('${u.label}  ${u.title}', style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
                  Text(u.subtitle, style: TextStyle(fontSize: 11, color: Colors.grey[600])),
                ],
              ),
            ),
          ],
        ),
      );
}

class _FeaturedStoryCard extends StatelessWidget {
  const _FeaturedStoryCard({
    required this.item,
    required this.onTap,
    required this.onChanged,
    this.onReload,
    this.pickMode = false,
    this.isPicked = false,
    this.onPickChanged,
    this.onOpenDetail,
  });
  final Map<String, dynamic> item;
  final VoidCallback onTap;
  final VoidCallback onChanged;
  final VoidCallback? onReload;
  final bool pickMode;
  final bool isPicked;
  final ValueChanged<bool>? onPickChanged;
  final VoidCallback? onOpenDetail;

  @override
  Widget build(BuildContext context) {
    final id = _storyId(item);
    final cat = item['category']?.toString() ?? '';
    final title = item['title']?.toString() ?? 'Untitled';
    final summary = _storySummary(item);
    final ago = _timeAgo(item);
    final pending = item['status']?.toString() == 'pending';
    final verified = _isVerifiedStory(item);
    final ti = _truth(item['truth_index']);

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (pickMode)
            Padding(
              padding: const EdgeInsets.only(top: 12, right: 4),
              child: Checkbox(
                value: isPicked,
                activeColor: const Color(0xFFCC0000),
                onChanged: onPickChanged == null ? null : (v) => onPickChanged!(v ?? false),
              ),
            ),
          Expanded(
            child: Card(
              clipBehavior: Clip.antiAlias,
              elevation: 0,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: BorderSide(color: Colors.grey.shade300)),
              child: InkWell(
                onTap: onTap,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      height: 160,
                      width: double.infinity,
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          colors: [
                            _categoryColor(cat).withValues(alpha: 0.25),
                            _categoryColor(cat).withValues(alpha: 0.05),
                          ],
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                        ),
                      ),
                      child: Stack(
                        children: [
                          Center(
                            child: Icon(
                              cat == 'breaking' ? Icons.bolt : Icons.article,
                              size: 64,
                              color: _categoryColor(cat).withValues(alpha: 0.25),
                            ),
                          ),
                          Positioned(
                            left: 12,
                            top: 12,
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                              decoration: BoxDecoration(
                                color: _categoryColor(cat),
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: Text(
                                cat.toUpperCase(),
                                style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.bold, letterSpacing: 0.5),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.all(14),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          if (pending)
                            const Text('REPORTER SUBMISSION · Awaiting editor verification', style: TextStyle(fontSize: 10, color: Colors.orange, fontWeight: FontWeight.bold))
                          else if (ti != null) ...[
                            Row(
                              children: [
                                _TruthBadge(truth: ti),
                                if (verified) ...[
                                  const SizedBox(width: 8),
                                  const Text('Verified', style: TextStyle(fontSize: 10, color: Colors.green, fontWeight: FontWeight.bold)),
                                ],
                              ],
                            ),
                          ],
                          Text('${cat.toUpperCase()} · $ago', style: TextStyle(fontSize: 11, color: Colors.grey[600])),
                          const SizedBox(height: 6),
                          Text(title, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 20, height: 1.2)),
                          const SizedBox(height: 8),
                          Text(summary, maxLines: 3, overflow: TextOverflow.ellipsis, style: TextStyle(color: Colors.grey[700], height: 1.4)),
                          const SizedBox(height: 10),
                          if (!pickMode)
                            _StoryActions(id: id, item: item, topic: cat, onChanged: onChanged),
                          if (pickMode && onOpenDetail != null)
                            Align(
                              alignment: Alignment.centerRight,
                              child: TextButton.icon(
                                onPressed: onOpenDetail,
                                icon: const Icon(Icons.open_in_new, size: 16),
                                label: const Text('Read full story', style: TextStyle(fontSize: 12)),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          _storyCuratorTools(context, story: item, onChanged: onReload ?? onChanged),
        ],
      ),
    );
  }
}

class _DiscoverStoryCard extends StatelessWidget {
  const _DiscoverStoryCard({
    required this.item,
    required this.onTap,
    required this.onChanged,
    this.compact = false,
    this.onReload,
    this.pickMode = false,
    this.isPicked = false,
    this.onPickChanged,
    this.onOpenDetail,
  });
  final Map<String, dynamic> item;
  final VoidCallback onTap;
  final VoidCallback onChanged;
  final VoidCallback? onReload;
  final bool compact;
  final bool pickMode;
  final bool isPicked;
  final ValueChanged<bool>? onPickChanged;
  final VoidCallback? onOpenDetail;

  @override
  Widget build(BuildContext context) {
    final id = _storyId(item);
    final cat = item['category']?.toString() ?? '';
    final title = item['title']?.toString() ?? 'Untitled';
    final summary = _storySummary(item);
    final loc = item['location']?.toString() ?? '';
    final ago = _timeAgo(item);
    final live = _isLiveStory(item);
    final pending = item['status']?.toString() == 'pending';
    final ti = _truth(item['truth_index']);

    return Card(
      elevation: 0,
      margin: const EdgeInsets.only(bottom: 10),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12), side: BorderSide(color: Colors.grey.shade200)),
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.all(8),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (pickMode)
              Padding(
                padding: const EdgeInsets.only(top: 8, right: 2),
                child: Checkbox(
                  value: isPicked,
                  activeColor: const Color(0xFFCC0000),
                  onChanged: onPickChanged == null ? null : (v) => onPickChanged!(v ?? false),
                ),
              ),
            Expanded(
              child: InkWell(
                onTap: onTap,
                borderRadius: BorderRadius.circular(8),
                child: Padding(
                  padding: const EdgeInsets.all(4),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        width: compact ? 72 : 88,
                        height: compact ? 72 : 88,
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            colors: [
                              _categoryColor(cat).withValues(alpha: 0.3),
                              _categoryColor(cat).withValues(alpha: 0.05),
                            ],
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                          ),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Icon(Icons.article_outlined, color: _categoryColor(cat).withValues(alpha: 0.6)),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              live ? 'LIVE · ${cat.toUpperCase()}' : '${cat.toUpperCase()} · $ago',
                              style: TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: live ? Colors.red : Colors.grey[600]),
                            ),
                            if (ti != null) ...[
                              const SizedBox(height: 4),
                              _TruthBadge(truth: ti),
                            ],
                            const SizedBox(height: 4),
                            Text(title, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontWeight: FontWeight.bold, fontSize: compact ? 14 : 15)),
                            if (!compact) ...[
                              const SizedBox(height: 4),
                              Text(summary, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: Colors.grey[600])),
                            ],
                            if (loc.isNotEmpty)
                              Text(loc, style: TextStyle(fontSize: 11, color: Colors.grey[500])),
                            Text(
                              '${_storyPublisher(item)} · ${_formatStoryDate(_storyPublishedAt(item))}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(fontSize: 10, color: Colors.grey[600], fontWeight: FontWeight.w500),
                            ),
                            if (pending)
                              const Text('Awaiting verification', style: TextStyle(fontSize: 10, color: Colors.orange)),
                            if (pickMode && onOpenDetail != null)
                              TextButton(
                                onPressed: onOpenDetail,
                                style: TextButton.styleFrom(
                                  padding: EdgeInsets.zero,
                                  minimumSize: const Size(0, 28),
                                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                                ),
                                child: const Text('Read', style: TextStyle(fontSize: 11)),
                              )
                            else
                              _StoryActions(id: id, item: item, topic: cat, compact: true, onChanged: onChanged),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            _storyCuratorTools(context, story: item, onChanged: onReload ?? onChanged),
          ],
        ),
      ),
    );
  }
}

class _StoryActions extends StatelessWidget {
  const _StoryActions({
    required this.id,
    required this.item,
    required this.topic,
    required this.onChanged,
    this.compact = false,
  });
  final String id;
  final Map<String, dynamic> item;
  final String topic;
  final VoidCallback onChanged;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final saved = SearchPrefsStore.isSaved(id);
    final title = item['title']?.toString() ?? '';
    final body = _storySummary(item);
    return Row(
      children: [
        TextButton.icon(
          style: TextButton.styleFrom(
            padding: EdgeInsets.symmetric(horizontal: compact ? 4 : 8),
            minimumSize: Size(compact ? 36 : 48, 32),
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          ),
          icon: Icon(saved ? Icons.favorite : Icons.favorite_border, size: 18, color: saved ? Colors.red : null),
          label: compact ? const SizedBox.shrink() : const Text('Save', style: TextStyle(fontSize: 12)),
          onPressed: () {
            SearchPrefsStore.toggleSaved(id);
            onChanged();
          },
        ),
        Builder(
          builder: (btnContext) => TextButton.icon(
            style: TextButton.styleFrom(
              padding: EdgeInsets.symmetric(horizontal: compact ? 4 : 8),
              minimumSize: Size(compact ? 36 : 48, 32),
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
            icon: const Icon(Icons.share, size: 18),
            label: compact ? const SizedBox.shrink() : const Text('Share', style: TextStyle(fontSize: 12)),
            onPressed: () => shareAppText(btnContext, '$title\n\n$body'),
          ),
        ),
        PopupMenuButton<String>(
          icon: const Icon(Icons.more_vert, size: 18),
          padding: EdgeInsets.zero,
          onSelected: (v) {
            if (v == 'follow') {
              SearchPrefsStore.toggleFollowTopic(topic);
              onChanged();
            } else if (v == 'edit') {
              if (!context.read<UserProvider>().isLoggedIn) {
                _requireSignInForCurator(context);
                return;
              }
              _prefillReportFromStory(context, item);
            } else if (v == 'delete') {
              if (!context.read<UserProvider>().isLoggedIn) {
                _requireSignInForCurator(context);
                return;
              }
              _confirmRemoveStoryFromFeed(context, item, onDone: onChanged);
            }
          },
          itemBuilder: (_) => [
            PopupMenuItem(
              value: 'edit',
              child: const Row(children: [Icon(Icons.edit_outlined, size: 18), SizedBox(width: 8), Text('Edit in Report')]),
            ),
            PopupMenuItem(
              value: 'delete',
              child: const Row(children: [Icon(Icons.delete_outline, size: 18, color: Colors.red), SizedBox(width: 8), Text('Delete', style: TextStyle(color: Colors.red))]),
            ),
            PopupMenuItem(
              value: 'follow',
              child: Text(SearchPrefsStore.isFollowing(topic) ? 'Unfollow $topic' : 'Follow $topic'),
            ),
          ],
        ),
      ],
    );
  }
}

class _SearchFiltersSheet extends StatefulWidget {
  const _SearchFiltersSheet({required this.initial});
  final SearchFilters initial;

  @override
  State<_SearchFiltersSheet> createState() => _SearchFiltersSheetState();
}

class _SearchFiltersSheetState extends State<_SearchFiltersSheet> {
  late SearchFilters _f;
  late TextEditingController _locCtrl;

  @override
  void initState() {
    super.initState();
    _f = widget.initial;
    _locCtrl = TextEditingController(text: _f.location);
  }

  @override
  void dispose() {
    _locCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    const cats = ['All', 'World', 'Politics', 'Business', 'Tech', 'Science', 'Sports', 'Local', 'Health'];
    return Padding(
      padding: EdgeInsets.only(left: 16, right: 16, bottom: MediaQuery.of(context).viewInsets.bottom + 24),
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text('Filters', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 18)),
            const SizedBox(height: 16),
            const Text('Category', style: TextStyle(fontWeight: FontWeight.w600)),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              children: cats.map((c) {
                final sel = c == 'All' ? _f.category == null : _f.category?.toLowerCase() == c.toLowerCase();
                return FilterChip(
                  label: Text(c),
                  selected: sel,
                  onSelected: (_) => setState(() {
                    _f = c == 'All' ? _f.copyWith(clearCategory: true) : _f.copyWith(category: c.toLowerCase());
                  }),
                );
              }).toList(),
            ),
            const SizedBox(height: 16),
            TextField(
              decoration: const InputDecoration(labelText: 'Location', border: OutlineInputBorder()),
              controller: _locCtrl,
              onChanged: (v) => _f = _f.copyWith(location: v),
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<SearchDateRange>(
              initialValue: _f.dateRange,
              decoration: const InputDecoration(labelText: 'Date range', border: OutlineInputBorder()),
              items: const [
                DropdownMenuItem(value: SearchDateRange.all, child: Text('Any time')),
                DropdownMenuItem(value: SearchDateRange.day, child: Text('Last 24 hours')),
                DropdownMenuItem(value: SearchDateRange.week, child: Text('Last 7 days')),
                DropdownMenuItem(value: SearchDateRange.month, child: Text('Last 30 days')),
              ],
              onChanged: (v) => setState(() => _f = _f.copyWith(dateRange: v ?? SearchDateRange.all)),
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<SearchSort>(
              initialValue: _f.sort,
              decoration: const InputDecoration(labelText: 'Sort', border: OutlineInputBorder()),
              items: const [
                DropdownMenuItem(value: SearchSort.recent, child: Text('Most recent')),
                DropdownMenuItem(value: SearchSort.relevant, child: Text('Most relevant (Truth Index)')),
                DropdownMenuItem(value: SearchSort.discussed, child: Text('Most discussed')),
              ],
              onChanged: (v) => setState(() => _f = _f.copyWith(sort: v ?? SearchSort.recent)),
            ),
            SwitchListTile(
              title: const Text('New stories only'),
              subtitle: const Text('Published in the last 90 minutes'),
              value: _f.newOnly,
              onChanged: (v) => setState(() => _f = _f.copyWith(newOnly: v)),
            ),
            SwitchListTile(
              title: const Text('Verified only'),
              subtitle: const Text('Truth Index ≥ 70%'),
              value: _f.verifiedOnly,
              onChanged: (v) => setState(() => _f = _f.copyWith(verifiedOnly: v)),
            ),
            SwitchListTile(
              title: const Text('Breaking / developing'),
              value: _f.breakingOnly,
              onChanged: (v) => setState(() => _f = _f.copyWith(breakingOnly: v)),
            ),
            SwitchListTile(
              title: const Text('Has media'),
              value: _f.hasMedia,
              onChanged: (v) => setState(() => _f = _f.copyWith(hasMedia: v)),
            ),
            const SizedBox(height: 16),
            FilledButton(onPressed: () => Navigator.pop(context, _f), child: const Text('Apply filters')),
          ],
        ),
      ),
    );
  }
}

class _ReportPickReviewSheet extends StatelessWidget {
  const _ReportPickReviewSheet({required this.stories});
  final List<Map<String, dynamic>> stories;

  @override
  Widget build(BuildContext context) {
    final truthVals = stories.map((s) => _truth(s['truth_index'])).whereType<int>().toList();
    final avg = truthVals.isEmpty ? null : (truthVals.reduce((a, b) => a + b) / truthVals.length).round();
    final lowCount = stories.where((s) {
      final ti = _truth(s['truth_index']);
      return ti != null && ti < kPdfTruthMin;
    }).length;
    final sheetHeight = MediaQuery.of(context).size.height * 0.58;

    return SizedBox(
      height: sheetHeight,
      child: Padding(
        padding: EdgeInsets.fromLTRB(16, 0, 16, 16 + MediaQuery.paddingOf(context).bottom),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text('Review Truth Index', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 18)),
            const SizedBox(height: 6),
            Text(
              'Confirm selected stories before loading them into Report. '
              'You can edit the combined draft before submitting.',
              style: TextStyle(fontSize: 12, color: Colors.grey[700], height: 1.35),
            ),
            if (avg != null) ...[
              const SizedBox(height: 10),
              Row(
                children: [
                  _TruthBadge(truth: avg),
                  const SizedBox(width: 8),
                  Text('Average across ${stories.length} picks', style: TextStyle(fontSize: 12, color: Colors.grey[700])),
                ],
              ),
            ],
            if (lowCount > 0)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  '$lowCount ${lowCount == 1 ? 'story is' : 'stories are'} below $kPdfTruthMin% — review carefully before publishing.',
                  style: const TextStyle(fontSize: 12, color: Colors.orange, fontWeight: FontWeight.w600),
                ),
              ),
            const SizedBox(height: 12),
            Expanded(
              child: ListView.separated(
                itemCount: stories.length,
                separatorBuilder: (_, __) => const Divider(height: 1),
                itemBuilder: (_, i) {
                  final s = stories[i];
                  final ti = _truth(s['truth_index']);
                  final rationale = s['truth_rationale']?.toString().trim();
                  return ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(s['title']?.toString() ?? 'Untitled', style: const TextStyle(fontWeight: FontWeight.w600)),
                    subtitle: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const SizedBox(height: 4),
                        if (ti != null) _TruthBadge(truth: ti) else const Text('Truth Index: pending', style: TextStyle(fontSize: 11)),
                        if (rationale != null && rationale.isNotEmpty)
                          Padding(
                            padding: const EdgeInsets.only(top: 4),
                            child: Text(rationale, style: TextStyle(fontSize: 11, color: Colors.grey[700])),
                          ),
                      ],
                    ),
                  );
                },
              ),
            ),
            FilledButton.icon(
              onPressed: () => Navigator.pop(context, true),
              icon: const Icon(Icons.edit_note),
              label: Text(stories.length == 1 ? 'Add to Report' : 'Add ${stories.length} to Report'),
            ),
          ],
        ),
      ),
    );
  }
}
