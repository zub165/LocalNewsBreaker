export type StoryCategory =
  | 'world'
  | 'politics'
  | 'business'
  | 'tech'
  | 'science'
  | 'health'
  | 'sports'
  | 'entertainment'
  | 'local';

export type StoryStatus = 'draft' | 'pending' | 'published' | 'rejected';

export interface Story {
  id: number;
  title: string;
  body: string;
  status: StoryStatus;
  category: StoryCategory;
  truth_index: number | null;
  truth_rationale?: string;
  media_urls: string[];
  location: string;
  language: string;
  source: string;
  publisher?: string;
  external_url?: string;
  created_at: string | null;
  updated_at?: string | null;
  published_at?: string | null;
  is_external?: boolean;
  subhead?: string;
  byline?: string;
  direction?: 'rtl' | 'ltr';
  story_format?: StoryFormat;
  publish_targets?: PublishTarget[];
  tags?: string[];
  translations?: Record<string, StoryTranslation>;
}

export interface StoryTranslation {
  title?: string;
  subhead?: string;
  body?: string;
}

export type PublishTarget = 'online' | 'blog' | 'newspaper';
export type StoryFormat = 'news' | 'blog' | 'opinion' | 'audio' | 'video' | 'photo';

export const PUBLISH_TARGETS: { value: PublishTarget; label: string }[] = [
  { value: 'online', label: 'Online newspaper' },
  { value: 'blog', label: 'Blog' },
  { value: 'newspaper', label: 'Daily newspaper (PDF)' },
];

export const STORY_FORMATS: { value: StoryFormat; label: string }[] = [
  { value: 'news', label: 'News' },
  { value: 'blog', label: 'Blog post' },
  { value: 'opinion', label: 'Opinion' },
  { value: 'audio', label: 'Audio report' },
  { value: 'video', label: 'Video report' },
  { value: 'photo', label: 'Photo story' },
];

/** Same list as the mobile app and the API's `newsroom/languages` endpoint. */
export const STORY_LANGUAGES: { code: string; label: string }[] = [
  ['en', 'English'], ['ur', 'اردو'], ['ar', 'العربية'], ['hi', 'हिन्दी'], ['bn', 'বাংলা'], ['pa', 'ਪੰਜਾਬੀ'],
  ['fa', 'فارسی'], ['ps', 'پښتو'], ['sd', 'سنڌي'], ['es', 'Español'], ['fr', 'Français'], ['de', 'Deutsch'],
  ['it', 'Italiano'], ['pt', 'Português'], ['ru', 'Русский'], ['zh', '中文'], ['ja', '日本語'], ['ko', '한국어'],
  ['tr', 'Türkçe'], ['id', 'Bahasa Indonesia'], ['ms', 'Bahasa Melayu'], ['sw', 'Kiswahili'], ['ta', 'தமிழ்'],
  ['te', 'తెలుగు'], ['gu', 'ગુજરાતી'], ['mr', 'मराठी'], ['nl', 'Nederlands'], ['pl', 'Polski'],
  ['uk', 'Українська'], ['vi', 'Tiếng Việt'], ['th', 'ไทย'], ['fil', 'Filipino'], ['he', 'עברית'],
].map(([code, label]) => ({ code, label }));

const RTL = new Set(['ar', 'ur', 'fa', 'ps', 'sd', 'he']);

export function langCode(code?: string | null): string {
  return (code || 'en').split(/[-_]/)[0].toLowerCase();
}

export function isRtl(code?: string | null): boolean {
  return RTL.has(langCode(code));
}

export function languageLabel(code?: string | null): string {
  const c = langCode(code);
  return STORY_LANGUAGES.find((l) => l.code === c)?.label ?? c.toUpperCase();
}

export function mediaKind(url: string): 'photo' | 'audio' | 'video' | 'link' {
  let path = url.toLowerCase();
  try {
    path = new URL(url).pathname.toLowerCase();
  } catch {
    /* relative */
  }
  if (/\.(jpg|jpeg|png|webp|gif|heic)$/.test(path)) return 'photo';
  if (/\.(mp3|m4a|aac|wav|ogg|oga|opus|amr)$/.test(path)) return 'audio';
  if (/\.(mp4|mov|m4v|webm|3gp|mkv)$/.test(path)) return 'video';
  return 'link';
}

export interface User {
  id: number;
  username: string;
  email: string;
  first_name?: string;
  last_name?: string;
  is_staff?: boolean;
  is_superuser?: boolean;
  role?: 'admin' | 'editor' | 'reporter' | 'guest';
}

export interface AuthSession {
  access: string;
  user: User;
}

export const CATEGORIES: { value: StoryCategory; label: string }[] = [
  { value: 'local', label: 'Local' },
  { value: 'world', label: 'World' },
  { value: 'politics', label: 'Politics' },
  { value: 'business', label: 'Business' },
  { value: 'tech', label: 'Tech' },
  { value: 'science', label: 'Science' },
  { value: 'health', label: 'Health' },
  { value: 'sports', label: 'Sports' },
  { value: 'entertainment', label: 'Entertainment' },
];

export function storyPublisher(story: Story): string {
  if (story.publisher?.trim()) return story.publisher.trim();
  const title = story.title ?? '';
  if (title.includes(' - ')) return title.split(' - ').pop()!.trim();
  if (story.source?.startsWith('rss:')) {
    return story.source
      .replace('rss:', '')
      .split('-')
      .map((w) => w.charAt(0).toUpperCase() + w.slice(1))
      .join(' ');
  }
  if (story.source?.includes('citizen')) return 'LocalNewsBreaker Citizen Reporter';
  return story.source || 'LocalNewsBreaker';
}

export function storyDate(story: Story): string | null {
  return story.published_at || story.created_at;
}

const MAX_STORY_AGE_MS = 30 * 24 * 60 * 60 * 1000;

export function isWireStory(story: Story): boolean {
  return Boolean(story.is_external) || String(story.source || '').startsWith('rss:');
}

export function isFreshStory(story: Story): boolean {
  if (!isWireStory(story)) return true;
  const raw = storyDate(story);
  if (!raw) return false;
  const dt = new Date(raw);
  if (Number.isNaN(dt.getTime())) return false;
  return Date.now() - dt.getTime() <= MAX_STORY_AGE_MS;
}

export function capWirePerCategory(stories: Story[], maxPer = 8): Story[] {
  const counts: Record<string, number> = {};
  return stories.filter((s) => {
    if (!isWireStory(s)) return true;
    const cat = s.category || 'world';
    const n = counts[cat] ?? 0;
    if (n >= maxPer) return false;
    counts[cat] = n + 1;
    return true;
  });
}

export function truthPercent(value: number | null | undefined): number {
  if (value == null || Number.isNaN(value)) return 0;
  if (value <= 1) return Math.round(value * 100);
  return Math.round(value);
}

export function truthLabel(value: number | null | undefined): string {
  const pct = truthPercent(value);
  if (pct >= 80) return 'High confidence';
  if (pct >= 60) return 'Moderate';
  if (pct >= 40) return 'Review suggested';
  return 'Low confidence';
}
