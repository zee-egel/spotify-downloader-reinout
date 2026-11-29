"""Push routing, account isolation, revocation and persistent completion receipts."""
import json
import os
import tempfile
from pathlib import Path
from unittest.mock import patch

import app
import push_notifications as push


def check():
    with tempfile.TemporaryDirectory() as temporary:
        state = Path(temporary) / 'state.json'
        device, token = 'a' * 32, 'b' * 64
        with patch.dict(os.environ, STATE_FILE=str(state)), patch.object(app, 'STATE', state):
            for ident, value, environment in [('bad', token, 'production'), (device, 'invalid', 'production'), (device, token, 'bad')]:
                try:
                    push.register('owner', ident, value, environment)
                    raise AssertionError('Invalid device accepted')
                except ValueError:
                    pass
            push.register('owner', device, token, 'production')
            push.unregister('extra', device)
            run = {'id': 'run', 'submissionId': 'submission', 'owner': 'owner', 'notificationChannel': 'ios',
                   'notificationDevice': device, 'workflow': {'phase': 'progress', 'totalSpotifyTracks': 1,
                   'tracks': [{'title': 'Song', 'status': 'completed'}]}}
            state.write_text(json.dumps([run]))
            with patch.object(push, 'send_completion', return_value=True) as send:
                app.push_completions()
                send.assert_not_called()
                run['workflow']['phase'] = 'final'
                state.write_text(json.dumps([run]))
                app.push_completions()
                app.push_completions()
                assert send.call_count == 1
                assert json.loads(state.read_text())[0]['pushDelivered']
            run.pop('notificationChannel')
            state.write_text(json.dumps([run]))
            with patch.object(push, 'send_completion') as send:
                app.push_completions()
                send.assert_not_called()
            retry = {**run, 'notificationChannel': 'ios'}
            state.write_text(json.dumps([retry]))
            with patch.object(push, 'send_completion', side_effect=ValueError('Temporary failure')) as send, patch('logging.exception'):
                app.push_completions()
                app.push_completions()
                assert send.call_count == 1
                assert not json.loads(state.read_text())[0]['pushDelivered']
            summary = app.run_view(run, [])
            assert push.send_completion({**run, 'owner': 'extra'}, summary)
            push.register('extra', device, token, 'production')
            assert push.send_completion(run, summary)  # Account switch revokes the old account.
            push.unregister('extra', device)
            assert push.send_completion({**run, 'owner': 'extra'}, summary)
            with app.profiles.database() as db:
                assert not db.execute('SELECT * FROM push_devices').fetchall()
            push.register('owner', device, token, 'production')
            if os.environ.get('TEST_APNS_TRANSPORT') == '1':
                import httpx
                import jwt
                from cryptography.hazmat.primitives.asymmetric import ec
                from cryptography.hazmat.primitives import serialization
                key = ec.generate_private_key(ec.SECP256R1())
                pem = key.private_bytes(serialization.Encoding.PEM, serialization.PrivateFormat.PKCS8, serialization.NoEncryption()).decode()
                with patch.dict(os.environ, APNS_PRIVATE_KEY=pem, APNS_KEY_ID='test-key', APNS_TEAM_ID='test-team'), patch('httpx.Client') as client:
                    post = client.return_value.__enter__.return_value.post
                    post.return_value = httpx.Response(200)
                    assert push.send_completion(run, summary)
                    args, kwargs = post.call_args
                    assert args[0] == 'https://api.push.apple.com/3/device/' + token
                    assert kwargs['headers']['apns-topic'] == 'dance.reinout.discsituation'
                    signed = kwargs['headers']['authorization'].removeprefix('bearer ')
                    assert jwt.decode(signed, key.public_key(), algorithms=['ES256'])['iss'] == 'test-team'
                    assert '1 van 1' in kwargs['json']['aps']['alert']['body']
                    post.return_value = httpx.Response(503, json={'reason': 'ServiceUnavailable'})
                    try:
                        push.send_completion(run, summary)
                        raise AssertionError('Temporary error silently accepted')
                    except ValueError:
                        pass
                    post.return_value = httpx.Response(410, json={'reason': 'Unregistered'})
                    assert push.send_completion(run, summary)
                    post.reset_mock()
                    assert push.send_completion(run, summary)
                    post.assert_not_called()
    print('Push checks passed: validation, isolation, final-only delivery, deduplication and revocation')


if __name__ == '__main__':
    check()
