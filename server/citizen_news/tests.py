import tempfile
from unittest import mock

from django.contrib.auth.models import Group, User
from django.core.files.uploadedfile import SimpleUploadedFile
from django.test import TestCase, override_settings
from rest_framework.test import APIClient

from .models import Story


@override_settings(TRUTH_AI_ENABLED=False, AUTO_PUBLISH_LOCAL_CITIZEN=False, MEDIA_ROOT=tempfile.mkdtemp())
class NewsroomTests(TestCase):
    def setUp(self):
        self.client = APIClient()
        self.reporter = User.objects.create_user('rep', password='pw-12345')
        self.other = User.objects.create_user('other', password='pw-12345')
        self.editor = User.objects.create_user('ed', password='pw-12345')
        self.editor.groups.add(Group.objects.get_or_create(name='editor')[0])

    def _submit(self, user=None, **extra):
        if user:
            self.client.force_authenticate(user)
        payload = {'title': 'Water main break', 'body': 'A water main broke on Mall Road this morning.' * 2}
        payload.update(extra)
        res = self.client.post('/api/v1/submit/', payload, format='json')
        self.client.force_authenticate(None)
        return res

    def test_submit_saves_multilingual_publishing_fields(self):
        res = self._submit(
            self.reporter, language='ur', subhead='ذیلی سرخی', story_format='blog',
            publish_targets=['newspaper', 'bogus'], tags=['#Lahore', 'water', 'Water'],
            translations={'en': {'title': 'Water main break'}},
        )
        self.assertEqual(res.status_code, 201, res.content)
        data = res.json()
        self.assertEqual(data['direction'], 'rtl')
        self.assertEqual(data['publish_targets'], ['newspaper', 'blog'])
        self.assertEqual(data['tags'], ['Lahore', 'water'])
        self.assertEqual(data['byline'], 'rep')
        self.assertEqual(data['translations']['en']['title'], 'Water main break')

    def test_anonymous_cannot_delete_or_publish(self):
        story_id = self._submit(self.reporter).json()['id']
        self.assertEqual(self.client.delete(f'/api/v1/stories/{story_id}/').status_code, 401)
        self.assertEqual(self.client.post('/api/v1/approve/', {'id': story_id}, format='json').status_code, 401)
        self.assertTrue(Story.objects.filter(pk=story_id).exists())

    def test_reporter_edits_own_pending_story_but_cannot_publish(self):
        story_id = self._submit(self.reporter).json()['id']
        self.client.force_authenticate(self.other)
        self.assertEqual(self.client.patch(f'/api/v1/stories/{story_id}/', {'title': 'x'}, format='json').status_code, 403)
        self.client.force_authenticate(self.reporter)
        self.assertEqual(self.client.patch(f'/api/v1/stories/{story_id}/', {'title': 'Fixed'}, format='json').status_code, 200)
        self.assertEqual(
            self.client.patch(f'/api/v1/stories/{story_id}/', {'status': 'published'}, format='json').status_code, 403,
        )

    def test_editor_publishes_and_role_is_exposed(self):
        story_id = self._submit(self.reporter).json()['id']
        self.client.force_authenticate(self.editor)
        self.assertEqual(self.client.get('/api/v1/users/me/').json()['role'], 'editor')
        res = self.client.post('/api/v1/approve/', {'id': story_id, 'status': 'published'}, format='json')
        self.assertEqual(res.status_code, 200)
        self.assertEqual(Story.objects.get(pk=story_id).status, 'published')

    def test_pending_feed_hidden_from_public(self):
        self._submit(self.reporter)
        self.assertEqual(self.client.get('/api/v1/news/?status=pending').json()['count'], 0)
        self.client.force_authenticate(self.editor)
        self.assertEqual(self.client.get('/api/v1/news/?status=pending').json()['count'], 1)

    def test_target_and_language_filters(self):
        Story.objects.create(title='a', body='b', status='published', publish_targets=['blog'], language='ur')
        Story.objects.create(title='c', body='d', status='published', publish_targets=[], language='en',
                             translations={'ur': {'title': 'ج'}})
        self.assertEqual(self.client.get('/api/v1/news/?target=blog').json()['count'], 1)
        self.assertEqual(self.client.get('/api/v1/news/?target=online').json()['count'], 1)
        self.assertEqual(self.client.get('/api/v1/news/?language=ur').json()['count'], 2)

    def test_media_upload_accepts_audio_and_video(self):
        for name, kind in (('clip.m4a', 'audio'), ('clip.mp4', 'video'), ('pic.jpg', 'image')):
            f = SimpleUploadedFile(name, b'\x00' * 64)
            res = self.client.post('/api/v1/media/upload/', {'file': f}, format='multipart')
            self.assertEqual(res.status_code, 201, res.content)
            self.assertEqual(res.json()['media_type'], kind)
        bad = SimpleUploadedFile('x.exe', b'\x00')
        self.assertEqual(self.client.post('/api/v1/media/upload/', {'file': bad}, format='multipart').status_code, 400)

    @mock.patch('citizen_news.ai_module.newsroom_chat', side_effect=lambda prompt, **kw: 'ترجمہ')
    def test_translate_saves_to_own_story(self, _chat):
        story_id = self._submit(self.reporter).json()['id']
        self.client.force_authenticate(self.reporter)
        res = self.client.post('/api/v1/translate/', {'story_id': story_id, 'target_languages': ['ur', 'en']},
                               format='json')
        self.assertEqual(res.status_code, 200, res.content)
        self.assertEqual(list(res.json()['translations']), ['ur'])
        self.assertEqual(Story.objects.get(pk=story_id).translations['ur']['title'], 'ترجمہ')

    @mock.patch('citizen_news.news_api.transcribe_audio', return_value={'text': 'سلام', 'language': 'ur'})
    def test_transcribe_returns_url_and_text(self, _whisper):
        self.client.force_authenticate(self.reporter)
        f = SimpleUploadedFile('voice.m4a', b'\x00' * 64)
        res = self.client.post('/api/v1/media/transcribe/', {'file': f, 'language': 'ur'}, format='multipart')
        self.assertEqual(res.status_code, 201, res.content)
        self.assertEqual(res.json()['text'], 'سلام')
        self.assertEqual(res.json()['media_type'], 'audio')

    @mock.patch('citizen_news.ai_module.newsroom_chat', return_value='{"suggestions": ["One", "Two"]}')
    def test_assist_headline_requires_login(self, _chat):
        body = {'action': 'headline', 'body': 'Story text here', 'language': 'ur'}
        self.assertEqual(self.client.post('/api/v1/assist/', body, format='json').status_code, 401)
        self.client.force_authenticate(self.reporter)
        res = self.client.post('/api/v1/assist/', body, format='json')
        self.assertEqual(res.json()['suggestions'], ['One', 'Two'])

    def test_citizen_stories_lead_the_feed_and_origin_filter(self):
        Story.objects.create(
            title='Wire headline', body='Imported copy', status='published',
            source='rss:bbc-world', is_external=True, category='world',
        )
        Story.objects.create(
            title='Reporter headline', body='Local report from the street.', status='published',
            source='citizen_app', is_external=False, category='local',
        )
        mixed = self.client.get('/api/v1/news/?status=published&limit=10').json()['results']
        self.assertEqual(mixed[0]['title'], 'Reporter headline')
        citizen = self.client.get('/api/v1/news/?origin=citizen').json()
        self.assertEqual(citizen['count'], 1)
        self.assertEqual(citizen['results'][0]['source'], 'citizen_app')
        wire = self.client.get('/api/v1/news/?origin=wire').json()
        self.assertEqual(wire['count'], 1)
        self.assertTrue(wire['results'][0]['source'].startswith('rss:'))

    def test_prune_caps_wire_stories_per_section(self):
        from .rss_service import prune_wire_stories
        for i in range(6):
            Story.objects.create(
                title=f'Wire {i}', body='Imported', status='published',
                source='rss:espn-top', is_external=True, category='sports',
            )
        prune_wire_stories(keep_days=30, max_per_category=3)
        self.assertEqual(Story.objects.filter(category='sports', source__startswith='rss:').count(), 3)

    def test_login_accepts_email(self):
        User.objects.create_user('mailuser', email='Mail.User@example.com', password='pw-12345')
        r = self.client.post('/api/v1/auth/login/', {'username': 'mail.user@example.com', 'password': 'pw-12345'}, format='json')
        self.assertEqual(r.status_code, 200)
        self.assertEqual(r.json()['user']['username'], 'mailuser')
        bad = self.client.post('/api/v1/auth/login/', {'username': 'mail.user@example.com', 'password': 'wrong'}, format='json')
        self.assertEqual(bad.status_code, 401)
