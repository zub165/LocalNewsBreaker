import { useEffect, useState } from 'react';
import { useParams } from 'react-router-dom';
import { api } from '../api/client';
import { TruthBadge } from '../components/StoryCard';
import { hybridStore } from '../storage/hybridStore';
import { apiOrigin } from '../api/client';
import { isRtl, langCode, languageLabel, mediaKind, storyPublisher, storyDate, type Story } from '../types/story';

function absoluteUrl(url: string): string {
  if (/^https?:\/\//.test(url)) return url;
  const base = apiOrigin() || 'https://citizen-api.mywaitime.com';
  return `${base}${url.startsWith('/') ? '' : '/'}${url}`;
}

export function StoryPage() {
  const { id } = useParams();
  const storyId = Number(id);
  const [story, setStory] = useState<Story | null>(null);
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState<string | null>(null);
  const [saved, setSaved] = useState(false);
  const [viewLang, setViewLang] = useState<string | null>(null);

  useEffect(() => {
    if (!Number.isFinite(storyId)) {
      setError('Invalid story ID');
      setLoading(false);
      return;
    }

    let cancelled = false;
    (async () => {
      setLoading(true);
      setError(null);
      try {
        const data = await api.fetchStory(storyId);
        if (!cancelled) {
          setStory(data);
          setSaved(hybridStore.isSaved(storyId));
        }
      } catch (e) {
        const cached = hybridStore.getCachedFeed().find((s) => s.id === storyId);
        if (!cancelled) {
          if (cached) {
            setStory(cached);
            setSaved(hybridStore.isSaved(storyId));
            setError('Showing cached copy \u2014 live story unavailable.');
          } else {
            setError(e instanceof Error ? e.message : 'Story not found');
          }
        }
      } finally {
        if (!cancelled) setLoading(false);
      }
    })();

    return () => {
      cancelled = true;
    };
  }, [storyId]);

  if (loading) return <p className="page-sub">Loading story…</p>;
  if (error && !story) return <div className="alert alert-error">{error}</div>;
  if (!story) return <div className="empty-state">Story not found.</div>;

  const date = storyDate(story);
  const publisher = storyPublisher(story);
  const externalUrl = story.external_url;
  const baseLang = langCode(story.language);
  const translations = story.translations ?? {};
  const lang = viewLang && translations[viewLang] ? viewLang : baseLang;
  const tr = lang === baseLang ? null : translations[lang];
  const title = tr?.title || story.title;
  const subhead = tr ? tr.subhead : story.subhead;
  const body = tr?.body || story.body;
  const dir = isRtl(lang) ? 'rtl' : 'ltr';
  const textStyle = isRtl(lang)
    ? { fontFamily: lang === 'ur' ? "'Noto Nastaliq Urdu', serif" : "'Noto Naskh Arabic', serif", lineHeight: lang === 'ur' ? 2.1 : 1.8 }
    : undefined;

  return (
    <article className="story-detail">
      {error ? <div className="alert alert-info">{error}</div> : null}
      <div className="story-meta">
        <span className="badge badge-cat">{story.category}</span>
        <TruthBadge value={story.truth_index} />
        <span title="Publisher">{'\uD83D\uDCF0'} {publisher}</span>
        {story.location ? <span>{'\uD83D\uDCCD'} {story.location}</span> : null}
        {date ? <span>{'\uD83D\uDCC5'} {new Date(date).toLocaleString()}</span> : null}
        <span className={`badge ${story.status === 'published' ? 'badge-published' : story.status === 'pending' ? 'badge-pending' : 'badge-status'}`}>
          {story.status}
        </span>
      </div>
      {Object.keys(translations).length ? (
        <div className="chip-row" style={{ margin: '0.5rem 0' }}>
          {[baseLang, ...Object.keys(translations).filter((k) => k !== baseLang)].map((code) => (
            <button key={code} type="button" className={`btn btn-sm ${code === lang ? 'btn-primary' : 'btn-outline'}`} onClick={() => setViewLang(code)}>
              {languageLabel(code)}
            </button>
          ))}
        </div>
      ) : null}
      <h1 dir={dir} lang={lang} style={textStyle}>{title}</h1>
      {subhead ? <p className="page-sub" dir={dir} lang={lang} style={{ ...textStyle, fontStyle: 'italic' }}>{subhead}</p> : null}
      {story.byline ? <p className="hint">By {story.byline}</p> : null}
      {externalUrl ? (
        <p style={{ marginTop: '0.75rem' }}>
          <a href={externalUrl} target="_blank" rel="noreferrer" className="btn btn-outline btn-sm">
            View original article
          </a>
        </p>
      ) : null}
      {story.truth_rationale ? (
        <div className="status-banner">
          {'\uD83E\uDD16'} <strong>Truth Index rationale:</strong> {story.truth_rationale}
        </div>
      ) : null}
      {story.media_urls?.length ? (
        <div style={{ margin: '1.25rem 0', display: 'flex', flexDirection: 'column', gap: '0.75rem' }}>
          {story.media_urls.map((raw) => {
            const url = absoluteUrl(raw);
            const kind = mediaKind(url);
            if (kind === 'photo') return <img key={url} src={url} alt="" loading="lazy" style={{ maxWidth: '100%', borderRadius: 10 }} />;
            if (kind === 'audio') return <audio key={url} controls preload="none" src={url} style={{ width: '100%' }} />;
            if (kind === 'video') return <video key={url} controls preload="metadata" src={url} style={{ maxWidth: '100%', borderRadius: 10 }} />;
            return (
              <a key={url} href={url} target="_blank" rel="noreferrer" className="btn btn-outline btn-sm" style={{ alignSelf: 'flex-start' }}>
                🔗 {url}
              </a>
            );
          })}
        </div>
      ) : null}
      <div className="story-body" dir={dir} lang={lang} style={textStyle}>{body}</div>
      {story.tags?.length ? <p className="hint">{story.tags.map((t) => `#${t}`).join(' ')}</p> : null}
      <div style={{ marginTop: '1.5rem', display: 'flex', gap: '0.5rem', flexWrap: 'wrap' }}>
        <button
          type="button"
          className={`btn btn-outline save-btn${saved ? ' saved' : ''}`}
          onClick={() => {
            hybridStore.toggleSaved(story.id, story);
            setSaved(hybridStore.isSaved(story.id));
          }}
        >
          {saved ? '\u2605 Saved' : '\u2606 Save locally'}
        </button>
        <a className="btn btn-ghost" href="#/">
          {'\u2190'} Back to feed
        </a>
      </div>
    </article>
  );
}
