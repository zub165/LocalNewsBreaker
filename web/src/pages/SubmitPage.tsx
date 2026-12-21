import { FormEvent, useEffect, useRef, useState } from 'react';
import { api } from '../api/client';
import { hybridStore } from '../storage/hybridStore';
import {
  CATEGORIES,
  PUBLISH_TARGETS,
  STORY_FORMATS,
  STORY_LANGUAGES,
  isRtl,
  languageLabel,
  langCode,
  type PublishTarget,
  type StoryCategory,
  type StoryFormat,
  type StoryTranslation,
} from '../types/story';

interface Attachment {
  file?: File;
  url?: string;
  name: string;
  kind: string;
}

const AI_TOOLS: { action: string; label: string }[] = [
  { action: 'expand', label: 'Notes → story' },
  { action: 'headline', label: 'Headlines' },
  { action: 'summary', label: 'Subhead' },
  { action: 'proofread', label: 'Proofread' },
  { action: 'blog', label: 'Blog version' },
  { action: 'tags', label: 'Tags' },
  { action: 'social', label: 'Social post' },
];

const QUICK_TRANSLATE = ['en', 'ur', 'ar', 'hi', 'bn', 'pa', 'es', 'fr', 'zh', 'tr'];

function fileKind(file: File): string {
  if (file.type.startsWith('image/')) return 'photo';
  if (file.type.startsWith('audio/')) return 'audio';
  if (file.type.startsWith('video/')) return 'video';
  return 'file';
}

export function SubmitPage() {
  const prefs = hybridStore.getPrefs();
  const loggedIn = Boolean(hybridStore.getToken());
  const [title, setTitle] = useState('');
  const [subhead, setSubhead] = useState('');
  const [body, setBody] = useState('');
  const [location, setLocation] = useState('');
  const [category, setCategory] = useState<StoryCategory>(prefs.defaultCategory as StoryCategory);
  const [language, setLanguage] = useState(() => {
    const nav = langCode(typeof navigator !== 'undefined' ? navigator.language : 'en');
    return STORY_LANGUAGES.some((l) => l.code === nav) ? nav : 'en';
  });
  const [format, setFormat] = useState<StoryFormat>('news');
  const [targets, setTargets] = useState<PublishTarget[]>(['online']);
  const [tags, setTags] = useState<string[]>([]);
  const [attachments, setAttachments] = useState<Attachment[]>([]);
  const [linkUrl, setLinkUrl] = useState('');
  const [translateTo, setTranslateTo] = useState<string[]>([]);
  const [translations, setTranslations] = useState<Record<string, StoryTranslation>>({});
  const [headlineIdeas, setHeadlineIdeas] = useState<string[]>([]);
  const [aiPreview, setAiPreview] = useState<{ action: string; text: string } | null>(null);
  const [undoBody, setUndoBody] = useState<string | null>(null);
  const [busy, setBusy] = useState<string | null>(null);
  const [recording, setRecording] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const [success, setSuccess] = useState<string | null>(null);
  const [blogHtml, setBlogHtml] = useState<string | null>(null);
  const recorder = useRef<MediaRecorder | null>(null);
  const chunks = useRef<Blob[]>([]);

  const dir = isRtl(language) ? 'rtl' : 'ltr';

  useEffect(() => () => recorder.current?.stream.getTracks().forEach((t) => t.stop()), []);

  function fail(err: unknown, fallback: string) {
    setError(err instanceof Error ? err.message : fallback);
    setSuccess(null);
  }

  function toggleTarget(t: PublishTarget) {
    setTargets((cur) => (cur.includes(t) ? (cur.length > 1 ? cur.filter((x) => x !== t) : cur) : [...cur, t]));
  }

  function addFiles(files: FileList | null) {
    if (!files) return;
    setAttachments((cur) => [...cur, ...Array.from(files).map((f) => ({ file: f, name: f.name, kind: fileKind(f) }))]);
  }

  function addLink() {
    const raw = linkUrl.trim();
    if (!raw) return;
    try {
      const u = new URL(raw.startsWith('http') ? raw : `https://${raw}`);
      setAttachments((cur) => [...cur, { url: u.toString(), name: u.toString(), kind: 'link' }]);
      setLinkUrl('');
    } catch {
      setError('That does not look like a web address');
    }
  }

  async function toggleRecording() {
    if (recording) {
      recorder.current?.stop();
      return;
    }
    try {
      const stream = await navigator.mediaDevices.getUserMedia({ audio: true });
      const rec = new MediaRecorder(stream);
      chunks.current = [];
      rec.ondataavailable = (e) => chunks.current.push(e.data);
      rec.onstop = () => {
        stream.getTracks().forEach((t) => t.stop());
        setRecording(false);
        const type = rec.mimeType || 'audio/webm';
        const ext = type.includes('mp4') ? 'm4a' : type.includes('ogg') ? 'ogg' : 'webm';
        const file = new File(chunks.current, `voice-${Date.now()}.${ext}`, { type });
        setAttachments((cur) => [...cur, { file, name: file.name, kind: 'audio' }]);
        setSuccess('Recording attached — click "Voice to text" to write it into Details.');
      };
      rec.start();
      recorder.current = rec;
      setRecording(true);
    } catch {
      setError('Microphone permission was denied or no microphone is available.');
    }
  }

  async function transcribe(index: number) {
    const a = attachments[index];
    if (!a.file) return;
    setBusy('transcribe');
    setError(null);
    try {
      const r = await api.uploadMedia(a.file, { transcribe: true, language });
      setAttachments((cur) => cur.map((x, i) => (i === index ? { ...x, url: r.url } : x)));
      const text = r.text?.trim();
      if (text) {
        setBody((b) => (b.trim() ? `${b.trim()}\n\n${text}` : text));
        setSuccess('Voice converted to text in Details.');
      } else {
        setError(r.warning || 'No speech detected in this clip.');
      }
    } catch (err) {
      fail(err, 'Voice to text failed');
    } finally {
      setBusy(null);
    }
  }

  async function runAssist(action: string) {
    if (body.trim().length < (action === 'expand' ? 10 : 20)) {
      setError('Write at least a few sentences in Details first.');
      return;
    }
    setBusy(action);
    setError(null);
    try {
      const r = await api.writingAssist({ action, title: title.trim(), body: body.trim(), language });
      const result = r.result?.trim() ?? '';
      if (action === 'headline') setHeadlineIdeas(r.suggestions ?? []);
      else if (action === 'summary') setSubhead(result);
      else if (action === 'tags') setTags(r.suggestions?.length ? r.suggestions : result.split(',').map((t) => t.trim()));
      else if (action === 'social') {
        await navigator.clipboard.writeText(result);
        setSuccess('Social post copied to clipboard.');
      } else setAiPreview({ action, text: result });
    } catch (err) {
      fail(err, 'AI tool failed');
    } finally {
      setBusy(null);
    }
  }

  async function runTranslate() {
    const target_languages = translateTo.filter((c) => c !== language).slice(0, 5);
    if (!target_languages.length) return;
    setBusy('translate');
    setError(null);
    try {
      const out = await api.translateStory({
        title: title.trim(),
        subhead: subhead.trim(),
        body: body.trim(),
        source_language: language,
        target_languages,
      });
      setTranslations((cur) => ({ ...cur, ...out }));
      setSuccess(`Translated into ${Object.keys(out).map(languageLabel).join(', ')}.`);
    } catch (err) {
      fail(err, 'Translation failed');
    } finally {
      setBusy(null);
    }
  }

  function buildBlogHtml(mediaUrls: string[]): string {
    const esc = (s: string) => s.replace(/[&<>"]/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;' })[c]!);
    const media = mediaUrls
      .map((u) => {
        const lower = u.toLowerCase();
        if (/\.(jpg|jpeg|png|webp|gif)$/.test(lower)) return `<img src="${esc(u)}" alt="" style="max-width:100%">`;
        if (/\.(mp3|m4a|aac|wav|ogg|opus)$/.test(lower)) return `<audio controls src="${esc(u)}"></audio>`;
        if (/\.(mp4|mov|m4v|webm)$/.test(lower)) return `<video controls src="${esc(u)}" style="max-width:100%"></video>`;
        return `<p><a href="${esc(u)}">${esc(u)}</a></p>`;
      })
      .join('\n');
    const paras = body
      .trim()
      .split(/\n\s*\n/)
      .map((p) => `<p>${esc(p.trim()).replace(/\n/g, '<br>')}</p>`)
      .join('\n');
    return `<article lang="${language}" dir="${dir}">
  <h1>${esc(title.trim())}</h1>
  ${subhead.trim() ? `<p><em>${esc(subhead.trim())}</em></p>` : ''}
  ${media}
  ${paras}
  ${tags.length ? `<p>${tags.map((t) => `#${esc(t)}`).join(' ')}</p>` : ''}
  <p><small>Published with LocalNewsBreaker</small></p>
</article>`;
  }

  async function onSubmit(e: FormEvent) {
    e.preventDefault();
    if (recording) recorder.current?.stop();
    setBusy('submit');
    setError(null);
    setSuccess(null);
    setBlogHtml(null);
    try {
      const uploaded = [...attachments];
      for (let i = 0; i < uploaded.length; i += 1) {
        const a = uploaded[i];
        if (a.url || !a.file) continue;
        setBusy(`Uploading ${a.kind} ${i + 1}/${uploaded.length}…`);
        try {
          const r = await api.uploadMedia(a.file);
          uploaded[i] = { ...a, url: r.url };
        } catch (err) {
          throw new Error(`Could not upload ${a.name}: ${err instanceof Error ? err.message : 'error'}`);
        }
      }
      setAttachments(uploaded);
      const media_urls = uploaded.map((a) => a.url).filter((u): u is string => Boolean(u));
      setBusy('submit');
      const res = await api.submitStory({
        title: title.trim(),
        subhead: subhead.trim(),
        body: body.trim(),
        category,
        location: location.trim(),
        language,
        story_format: format,
        publish_targets: targets,
        tags,
        translations,
        media_urls,
      });
      const truth = res.truth_index;
      setSuccess(
        `Story #${res.id ?? '?'} ${res.status === 'published' ? 'published' : 'sent for editor review'} → ${targets
          .map((t) => PUBLISH_TARGETS.find((p) => p.value === t)?.label)
          .join(', ')}${truth != null ? ` · Truth Index ${truth <= 1 ? Math.round(truth * 100) : Math.round(truth)}%` : ''}.`,
      );
      if (targets.includes('blog')) setBlogHtml(buildBlogHtml(media_urls));
      setTitle('');
      setSubhead('');
      setBody('');
      setLocation('');
      setAttachments([]);
      setTranslations({});
      setTranslateTo([]);
      setTags([]);
      setHeadlineIdeas([]);
    } catch (err) {
      fail(err, 'Submit failed');
    } finally {
      setBusy(null);
    }
  }

  const textStyle = isRtl(language) ? { fontFamily: language === 'ur' ? "'Noto Nastaliq Urdu', serif" : "'Noto Naskh Arabic', serif", lineHeight: language === 'ur' ? 2.1 : 1.8 } : undefined;
  const submitting = busy === 'submit' || Boolean(busy?.startsWith('Uploading'));

  return (
    <div>
      <h1 className="page-title">Report News</h1>
      <p className="page-sub">Write in any language, attach photos, audio or video, and publish to the online paper, blog, or daily PDF edition.</p>

      {error ? <div className="alert alert-error">{error}</div> : null}
      {success ? <div className="alert alert-success">{success}</div> : null}
      {blogHtml ? (
        <div className="form-card" style={{ marginBottom: '1rem' }}>
          <strong>Blog post ready</strong>
          <p className="hint">Paste this HTML into WordPress, Blogger or Medium.</p>
          <div style={{ display: 'flex', gap: '0.5rem' }}>
            <button type="button" className="btn btn-outline btn-sm" onClick={() => void navigator.clipboard.writeText(blogHtml).then(() => setSuccess('Blog HTML copied.'))}>
              Copy HTML
            </button>
            <button type="button" className="btn btn-ghost btn-sm" onClick={() => setBlogHtml(null)}>
              Close
            </button>
          </div>
        </div>
      ) : null}

      <form className="form-card form-grid" onSubmit={(e) => void onSubmit(e)}>
        <label>
          Story language
          <select value={language} onChange={(e) => { setLanguage(e.target.value); setTranslateTo((t) => t.filter((c) => c !== e.target.value)); }}>
            {STORY_LANGUAGES.map((l) => (
              <option key={l.code} value={l.code}>
                {l.label} · {l.code.toUpperCase()}{isRtl(l.code) ? ' (RTL)' : ''}
              </option>
            ))}
          </select>
        </label>
        <div>
          <span className="hint">Format</span>
          <div className="chip-row">
            {STORY_FORMATS.map((f) => (
              <button key={f.value} type="button" className={`btn btn-sm ${format === f.value ? 'btn-primary' : 'btn-outline'}`}
                onClick={() => { setFormat(f.value); if (f.value === 'blog' || f.value === 'opinion') setTargets((t) => (t.includes('blog') ? t : [...t, 'blog'])); }}>
                {f.label}
              </button>
            ))}
          </div>
          <span className="hint">Publish to</span>
          <div className="chip-row">
            {PUBLISH_TARGETS.map((t) => (
              <button key={t.value} type="button" className={`btn btn-sm ${targets.includes(t.value) ? 'btn-primary' : 'btn-outline'}`} onClick={() => toggleTarget(t.value)}>
                {targets.includes(t.value) ? '✓ ' : ''}{t.label}
              </button>
            ))}
          </div>
        </div>
        <label>
          Headline *
          <input dir={dir} style={textStyle} value={title} onChange={(e) => setTitle(e.target.value)} required minLength={5} placeholder="e.g. Downtown power outage affects businesses" />
        </label>
        {headlineIdeas.length ? (
          <div className="chip-row">
            {headlineIdeas.map((h) => (
              <button key={h} type="button" dir={dir} className="btn btn-outline btn-sm" onClick={() => { setTitle(h); setHeadlineIdeas([]); }}>
                {h}
              </button>
            ))}
          </div>
        ) : null}
        <label>
          Subhead (optional)
          <input dir={dir} style={textStyle} value={subhead} onChange={(e) => setSubhead(e.target.value)} maxLength={300} placeholder="One-line summary under the headline" />
        </label>
        <label>
          Story details *
          <span className="hint">What happened? Key facts, quotes and context (min. 20 characters)</span>
          <textarea dir={dir} style={textStyle} value={body} onChange={(e) => setBody(e.target.value)} required minLength={20} placeholder="Describe the event in detail…" />
          <span className="hint" style={{ textAlign: 'right' }}>{body.length} characters</span>
        </label>
        {undoBody != null ? (
          <button type="button" className="btn btn-ghost btn-sm" onClick={() => { setBody(undoBody); setUndoBody(null); }}>
            Undo AI change
          </button>
        ) : null}

        <div>
          <span className="hint">Smart writing tools ({languageLabel(language)}){loggedIn ? '' : ' — sign in to use'}</span>
          <div className="chip-row">
            {AI_TOOLS.map((t) => (
              <button key={t.action} type="button" className="btn btn-outline btn-sm" disabled={!loggedIn || busy != null} onClick={() => void runAssist(t.action)}>
                {busy === t.action ? '…' : t.label}
              </button>
            ))}
          </div>
          {tags.length ? <p className="hint">{tags.map((t) => `#${t}`).join(' ')}</p> : null}
        </div>
        {aiPreview ? (
          <div className="status-banner">
            <strong>{aiPreview.action === 'proofread' ? 'Proofread version' : aiPreview.action === 'blog' ? 'Blog version' : 'Story draft'}</strong>
            <div dir={dir} style={{ ...textStyle, whiteSpace: 'pre-wrap', margin: '0.5rem 0' }}>{aiPreview.text}</div>
            <button type="button" className="btn btn-primary btn-sm" onClick={() => {
              setUndoBody(body);
              setBody(aiPreview.text);
              if (aiPreview.action === 'blog') { setFormat('blog'); setTargets((t) => (t.includes('blog') ? t : [...t, 'blog'])); }
              setAiPreview(null);
            }}>
              Use this
            </button>{' '}
            <button type="button" className="btn btn-ghost btn-sm" onClick={() => setAiPreview(null)}>Keep mine</button>
          </div>
        ) : null}

        <div>
          <span className="hint">Publish in more languages (up to 5)</span>
          <div className="chip-row">
            {[...new Set([...QUICK_TRANSLATE, ...translateTo])].filter((c) => c !== language).map((c) => (
              <button key={c} type="button" className={`btn btn-sm ${translateTo.includes(c) ? 'btn-primary' : 'btn-outline'}`}
                onClick={() => setTranslateTo((cur) => (cur.includes(c) ? cur.filter((x) => x !== c) : cur.length < 5 ? [...cur, c] : cur))}>
                {languageLabel(c)}
              </button>
            ))}
            <select value="" onChange={(e) => e.target.value && setTranslateTo((cur) => (cur.length < 5 && !cur.includes(e.target.value) ? [...cur, e.target.value] : cur))}>
              <option value="">More…</option>
              {STORY_LANGUAGES.filter((l) => l.code !== language).map((l) => (
                <option key={l.code} value={l.code}>{l.label}</option>
              ))}
            </select>
          </div>
          <button type="button" className="btn btn-outline btn-sm" disabled={!loggedIn || busy != null || !translateTo.length} onClick={() => void runTranslate()}>
            {busy === 'translate' ? 'Translating…' : 'Translate'}
          </button>
          {Object.entries(translations).map(([code, t]) => (
            <details key={code} style={{ marginTop: '0.5rem' }}>
              <summary>
                {'✓'} {languageLabel(code)} — <span dir={isRtl(code) ? 'rtl' : 'ltr'}>{t.title}</span>{' '}
                <button type="button" className="btn btn-ghost btn-sm" onClick={() => setTranslations((cur) => { const n = { ...cur }; delete n[code]; return n; })}>Remove</button>
              </summary>
              <div dir={isRtl(code) ? 'rtl' : 'ltr'} style={{ whiteSpace: 'pre-wrap' }}>{[t.subhead, t.body].filter(Boolean).join('\n\n')}</div>
            </details>
          ))}
        </div>

        <label>
          Location
          <input value={location} onChange={(e) => setLocation(e.target.value)} placeholder="City, neighborhood, or landmark" />
        </label>
        <label>
          Category
          <select value={category} onChange={(e) => setCategory(e.target.value as StoryCategory)}>
            {CATEGORIES.map((c) => (
              <option key={c.value} value={c.value}>
                {c.label}
              </option>
            ))}
          </select>
        </label>

        <div>
          <span className="hint">Photos (10 MB), audio (25 MB), video (48 MB) and links</span>
          <div className="chip-row">
            <label className="btn btn-outline btn-sm">
              Add photo / audio / video
              <input type="file" accept="image/*,audio/*,video/*" multiple hidden onChange={(e) => { addFiles(e.target.files); e.target.value = ''; }} />
            </label>
            <button type="button" className={`btn btn-sm ${recording ? 'btn-primary' : 'btn-outline'}`} onClick={() => void toggleRecording()}>
              {recording ? '■ Stop recording' : '🎙 Record voice'}
            </button>
          </div>
          <div className="chip-row">
            <input value={linkUrl} onChange={(e) => setLinkUrl(e.target.value)} placeholder="https://… YouTube, source article, live stream" />
            <button type="button" className="btn btn-outline btn-sm" onClick={addLink}>Attach link</button>
          </div>
          {attachments.map((a, i) => (
            <div key={`${a.name}-${i}`} className="chip-row">
              <span>{a.kind.toUpperCase()} · {a.name}{a.url && a.file ? ' · uploaded' : ''}</span>
              {a.file && (a.kind === 'audio' || a.kind === 'video') ? (
                <button type="button" className="btn btn-ghost btn-sm" disabled={!loggedIn || busy != null} onClick={() => void transcribe(i)}>
                  {busy === 'transcribe' ? '…' : 'Voice to text'}
                </button>
              ) : null}
              <button type="button" className="btn btn-ghost btn-sm" onClick={() => setAttachments((cur) => cur.filter((_, j) => j !== i))}>Remove</button>
            </div>
          ))}
        </div>

        <button type="submit" className="btn btn-primary" disabled={busy != null} style={{ marginTop: '0.5rem' }}>
          {submitting ? (busy === 'submit' ? 'Submitting…' : busy) : `Submit for ${targets.map((t) => PUBLISH_TARGETS.find((p) => p.value === t)?.label).join(' + ')}`}
        </button>
      </form>
    </div>
  );
}
