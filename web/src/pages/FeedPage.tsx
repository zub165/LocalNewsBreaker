import { useCallback, useEffect, useState } from 'react';
import { api } from '../api/client';
import { StoryCard } from '../components/StoryCard';
import { hybridStore } from '../storage/hybridStore';
import { CATEGORIES, langCode, languageLabel, type Story, type StoryCategory } from '../types/story';

function isBlogStory(s: Story): boolean {
  return Boolean(s.publish_targets?.includes('blog') || s.story_format === 'blog' || s.story_format === 'opinion');
}

function SkeletonGrid() {
  return (
    <div className="skeleton-grid">
      {Array.from({ length: 6 }).map((_, i) => (
        <div key={i} className="skeleton-card">
          <div className="skeleton-line skeleton-line-sm" />
          <div className="skeleton-line" />
          <div className="skeleton-line" />
          <div className="skeleton-line" />
        </div>
      ))}
    </div>
  );
}

export function FeedPage() {
  const [stories, setStories] = useState<Story[]>([]);
  const [category, setCategory] = useState<StoryCategory | 'all'>('all');
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState<string | null>(null);
  const [fromCache, setFromCache] = useState(false);
  const [fromPublicFeed, setFromPublicFeed] = useState(false);
  const [savedTick, setSavedTick] = useState(0);
  const [view, setView] = useState<'paper' | 'blog'>('paper');
  const [origin, setOrigin] = useState<'citizen' | 'wire'>('citizen');
  const [language, setLanguage] = useState('all');

  const load = useCallback(async () => {
    setLoading(true);
    setError(null);
    try {
      const { stories: data, source } = await api.fetchNews({
        category: category === 'all' ? undefined : category,
        origin,
        limit: 50,
      });
      setStories(data);
      hybridStore.cacheFeed(data);
      setFromCache(false);
      setFromPublicFeed(source === 'public');
    } catch (e) {
      const cached = hybridStore.getCachedFeed();
      if (cached.length) {
        setStories(cached);
        setFromCache(true);
        setError(`Live feed unavailable — showing cached stories (${hybridStore.getFeedCachedAt()?.slice(0, 10) ?? 'unknown date'}).`);
      } else {
        setError(e instanceof Error ? e.message : 'Failed to load feed');
      }
    } finally {
      setLoading(false);
    }
  }, [category, origin]);

  useEffect(() => {
    void load();
  }, [load]);

  const languages = [...new Set(stories.flatMap((s) => [langCode(s.language), ...Object.keys(s.translations ?? {})]))];
  const visible = stories.filter(
    (s) =>
      (view === 'paper' || isBlogStory(s)) &&
      (language === 'all' || langCode(s.language) === language || Boolean(s.translations?.[language])),
  );

  const toggleSave = (id: number, story: Story) => {
    hybridStore.toggleSaved(id, story);
    setSavedTick((n) => n + 1);
  };

  return (
    <div>
      <h1 className="page-title">World Feed</h1>
      <p className="page-sub">Reporter stories stay in this feed. Imported headlines are under Wire, capped per section.</p>

      <div className="chip-row">
        <button type="button" className={`chip ${origin === 'citizen' ? 'active' : ''}`} onClick={() => setOrigin('citizen')}>
          Reporters
        </button>
        <button type="button" className={`chip ${origin === 'wire' ? 'active' : ''}`} onClick={() => setOrigin('wire')}>
          Wire
        </button>
      </div>

      <div className="chip-row">
        <button type="button" className={`chip ${view === 'paper' ? 'active' : ''}`} onClick={() => setView('paper')}>
          📰 Online newspaper
        </button>
        <button type="button" className={`chip ${view === 'blog' ? 'active' : ''}`} onClick={() => setView('blog')}>
          ✍️ Blog
        </button>
        {languages.length > 1 ? (
          <select value={language} onChange={(e) => setLanguage(e.target.value)} aria-label="Language">
            <option value="all">All languages</option>
            {languages.map((code) => (
              <option key={code} value={code}>{languageLabel(code)}</option>
            ))}
          </select>
        ) : null}
      </div>

      <div className="chip-row">
        <button type="button" className={`chip ${category === 'all' ? 'active' : ''}`} onClick={() => setCategory('all')}>
          All
        </button>
        {CATEGORIES.map((c) => (
          <button
            key={c.value}
            type="button"
            className={`chip ${category === c.value ? 'active' : ''}`}
            onClick={() => setCategory(c.value)}
          >
            {c.label}
          </button>
        ))}
        <button type="button" className="btn btn-outline btn-sm" onClick={() => void load()} disabled={loading}>
          {loading ? 'Loading\u2026' : 'Refresh'}
        </button>
      </div>

      {error ? <div className={`alert ${fromCache || fromPublicFeed ? 'alert-info' : 'alert-error'}`}>{error}</div> : null}

      {loading && !stories.length ? (
        <SkeletonGrid />
      ) : !loading && !visible.length ? (
        <div className="empty-state">
          <div className="empty-state-icon">{'\uD83D\uDCF0'}</div>
          <div className="empty-state-title">
            {view === 'blog' ? 'No blog posts yet' : origin === 'wire' ? 'No wire stories in this section' : 'No reporter stories yet'}
          </div>
          <p>{origin === 'wire' ? 'Imported headlines are capped so they do not fill the reporter feed.' : 'Be the first to report local news. Imported headlines are under Wire.'}</p>
        </div>
      ) : (
        <div className="story-grid" key={savedTick}>
          {visible.map((s) => (
            <StoryCard key={s.id} story={s} saved={hybridStore.isSaved(s.id)} onToggleSave={toggleSave} />
          ))}
        </div>
      )}
    </div>
  );
}
