"""Native JSON API contract, real HTTP auth, pagination and account boundaries."""
import base64
import json
import os
import tempfile
import threading
import urllib.error
import urllib.parse
import urllib.request
from http.server import ThreadingHTTPServer
from pathlib import Path
from unittest.mock import patch

import app


class QuietHandler(app.Handler):
    def log_message(self, *args):
        pass


def check():
    with tempfile.TemporaryDirectory() as temporary:
        root = Path(temporary).resolve()
        (root / 'album').mkdir()
        (root / 'track + song.mp3').write_bytes(b'audio')
        (root / '.download-active').mkdir()
        (root / 'partial.part').write_bytes(b'partial')
        private = root / 'profiles' / 'extra'
        private.mkdir(parents=True)
        (private / 'private.mp3').write_bytes(b'private')
        state = root / 'state.json'
        # Keep state outside the served download root.
        downloads = root / 'music'
        downloads.mkdir()
        for name in ('album', 'track + song.mp3', '.download-active', 'partial.part', 'profiles'):
            (root / name).rename(downloads / name)
        state.write_text(json.dumps([
            {'id': 'owner-run', 'owner': 'owner', 'name': 'Owner music',
             'spotifyMetadata': {'spotify-id': {'title': 'Song', 'artist': 'DJ', 'coverUrl': 'https://i.scdn.co/test'}},
             'tagging': {'spotify-id:transfer-id': {'filename': 'track + song.mp3'}}},
            {'id': 'private-run', 'owner': 'extra', 'name': 'Private music'},
        ]))
        env = {'APP_USER': 'admin', 'APP_PASSWORD': 'secret', 'EXTRA_APP_USER': 'friend',
               'EXTRA_APP_PASSWORD': 'private', 'STATE_FILE': str(state)}
        with patch.dict(os.environ, env), patch.object(app, 'ROOT', downloads), patch.object(app, 'STATE', state), \
                patch.object(app, 'transfer_snapshot', return_value=([], None)):
            app.profiles.update('owner', spotify={'name': 'DJ', 'access_token': 'NEVER-RETURN'},
                                telegram={'name': 'Bot', 'token': 'NEVER-RETURN', 'chat': '123'})
            server = ThreadingHTTPServer(('127.0.0.1', 0), QuietHandler)
            threading.Thread(target=server.serve_forever, daemon=True).start()
            base = f'http://127.0.0.1:{server.server_port}'

            def request(path, user='admin', password='secret', form=None, origin=True):
                headers = {'Accept': 'application/json', 'Authorization': 'Basic ' + base64.b64encode(f'{user}:{password}'.encode()).decode()}
                if origin:
                    headers['Origin'] = base
                data = urllib.parse.urlencode(form, doseq=True).encode() if form is not None else None
                try:
                    with urllib.request.urlopen(urllib.request.Request(base + path, data, headers)) as response:
                        return response.status, json.load(response)
                except urllib.error.HTTPError as error:
                    body = error.read()
                    return error.code, json.loads(body) if error.headers.get_content_type() == 'application/json' else None

            try:
                with urllib.request.urlopen(base + '/bandje-icon.png') as icon:
                    assert icon.headers.get_content_type() == 'image/png'
                    assert icon.read().startswith(b'\x89PNG\r\n\x1a\n')
                headers = {'Authorization': 'Basic ' + base64.b64encode(b'admin:secret').decode()}
                with urllib.request.urlopen(urllib.request.Request(base + '/', headers=headers)) as response:
                    dashboard = response.read().decode()
                    assert '<title>Bandje</title>' in dashboard
                    assert 'Je muziek, goed bewaard.' in dashboard
                    assert 'The Disc' not in dashboard and 'Situation' not in dashboard
                assert request('/api/profile', password='bad')[0] == 401
                code, profile = request('/api/profile')
                assert code == 200 and profile['spotifyName'] == 'DJ'
                assert 'NEVER-RETURN' not in json.dumps(profile)
                _, library = request('/api/library?limit=1')
                assert library['total'] == 2 and library['nextOffset'] == 1
                assert library['entries'][0]['name'] == 'album'
                _, second = request('/api/library?offset=1&limit=1')
                assert second['entries'][0]['name'] == 'track + song.mp3' and second['nextOffset'] is None
                assert second['entries'][0]['title'] == 'Song' and second['entries'][0]['artist'] == 'DJ'
                for query in ('folder=../', 'folder=profiles/extra', 'limit=501', 'offset=-1', 'limit=no'):
                    assert request('/api/library?' + query)[0] == 400, query
                _, friend = request('/api/library', 'friend', 'private')
                assert [e['name'] for e in friend['entries']] == ['private.mp3']
                _, status = request('/api/status', 'friend', 'private')
                assert [r['name'] for r in status['runs']] == ['Private music']
                assert request('/submit', form={'url': 'invalid'})[1]['error']
                assert request('/api/push/register', form={'device': 'a' * 32, 'token': 'b' * 64, 'environment': 'production'}, origin=False)[0] == 403
                assert request('/api/push/register', form={'device': 'a' * 32, 'token': 'invalid', 'environment': 'production'})[0] == 400
                assert request('/api/push/register', form={'device': 'a' * 32, 'token': 'b' * 64, 'environment': 'production'})[1]['ok']
                with patch.object(app, 'download_direct'):
                    code, submitted = request('/submit', form={'url': 'https://youtu.be/dQw4w9WgXcQ', 'notificationChannel': 'ios', 'notificationDevice': 'a' * 32})
                    assert code == 200 and submitted['ok']
                    assert request('/api/status')[1]['runs'][0]['phase'] == 'progress'
                run = app.read_runs()[0]
                assert run['notificationChannel'] == 'ios' and run['notificationDevice'] == 'a' * 32
                with patch.dict(os.environ, N8N_WEBHOOK_TOKEN='callback-secret'), patch.object(app.profiles, 'telegram') as telegram:
                    payload = json.dumps({'submissionId': run['submissionId'], 'message': 'Queue summary'}).encode()
                    callback = urllib.request.Request(base + '/workflow-notify', payload, {'X-Playlist-Token': 'callback-secret'})
                    with urllib.request.urlopen(callback) as response:
                        assert response.status == 200
                    telegram.assert_not_called()
                    saved = app.read_runs()
                    saved[0].pop('notificationChannel')
                    app.save_runs(saved)
                    with urllib.request.urlopen(callback) as response:
                        assert response.status == 200
                    assert telegram.call_count == 1
                assert request('/api/push/unregister', form={'device': 'a' * 32})[1]['ok']
                with patch.object(app.profiles, 'spotify_start', return_value='https://accounts.spotify.com/authorize?state=test'):
                    assert request('/spotify/connect', form={})[1]['redirect'].startswith('https://accounts.spotify.com/')
                assert request('/profile/telegram-disconnect', form={}, origin=False)[0] == 403
                assert request('/profile/telegram-disconnect', form={})[1]['ok']
                assert request('/clear-history', form={})[1]['ok']
                assert request('/api/status')[1]['runs'] == []
                assert len(request('/api/status', 'friend', 'private')[1]['runs']) == 1
                _, preview = request('/cleanup', form={'action': 'preview', 'path': ['track + song.mp3']})
                assert preview['files'] == 1
                code, result = request('/cleanup', form={'action': 'delete', 'path': ['track + song.mp3'], 'fingerprint': preview['fingerprint']})
                assert code == 200 and result['bytes'] == 5
                assert (downloads / 'profiles/extra/private.mp3').exists()
            finally:
                server.shutdown()
                server.server_close()
    print('Native API checks passed: auth, secrets, pagination, isolation, actions and cleanup')


if __name__ == '__main__':
    check()
