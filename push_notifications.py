"""Account-scoped iOS devices and APNs delivery; credentials stay on the server."""
import os
import re
import time

import profiles


def device_id(value):
    if not isinstance(value, str) or not re.fullmatch(r'[a-f0-9]{32}', value):
        raise ValueError('Ongeldig apparaat')
    return value


def devices(db):
    db.execute('CREATE TABLE IF NOT EXISTS push_devices (id TEXT PRIMARY KEY, owner TEXT NOT NULL, token TEXT NOT NULL, environment TEXT NOT NULL)')


def register(owner, ident, token, environment):
    device_id(ident)
    if not re.fullmatch(r'[a-f0-9]{64,200}', token) or environment not in ('sandbox', 'production'):
        raise ValueError('Ongeldig push-token')
    with profiles.LOCK, profiles.database() as db:
        devices(db)
        db.execute('DELETE FROM push_devices WHERE token=? AND environment=?', (token, environment))
        db.execute('INSERT OR REPLACE INTO push_devices VALUES (?, ?, ?, ?)', (ident, owner, token, environment))


def unregister(owner, ident):
    device_id(ident)
    with profiles.LOCK, profiles.database() as db:
        devices(db)
        db.execute('DELETE FROM push_devices WHERE id=? AND owner=?', (ident, owner))


def send_completion(run, summary):
    """Return False while delivery should be retried; never fall back to Telegram."""
    ident = run.get('notificationDevice')
    if not ident:
        return True
    owner = run.get('owner', 'owner')
    with profiles.LOCK, profiles.database() as db:
        devices(db)
        device = db.execute('SELECT token, environment FROM push_devices WHERE id=? AND owner=?', (ident, owner)).fetchone()
    if not device:
        return True  # Revoked permission, logout or account switch cancels delivery.
    key = os.environ.get('APNS_PRIVATE_KEY', '').replace('\\n', '\n')
    key_id, team_id = os.environ.get('APNS_KEY_ID'), os.environ.get('APNS_TEAM_ID')
    if not (key and key_id and team_id):
        raise ValueError('APNs is niet ingesteld: APNS_PRIVATE_KEY, APNS_KEY_ID en APNS_TEAM_ID ontbreken')
    import httpx
    import jwt
    token, environment = device
    authorization = jwt.encode({'iss': team_id, 'iat': int(time.time())}, key, algorithm='ES256', headers={'kid': key_id})
    counts = summary['counts']
    completed = counts['completed'] + counts['already/duplicate']
    total = summary.get('total') or len(summary['tracks'])
    name = (summary.get('name') or 'Je muziek')[:160]
    payload = {'aps': {'alert': {'title': 'Import afgerond', 'body': f'{name}: {completed} van {total} nummers beschikbaar.'},
                       'sound': 'default', 'thread-id': run['submissionId']}, 'submissionId': run['submissionId']}
    host = 'api.sandbox.push.apple.com' if environment == 'sandbox' else 'api.push.apple.com'
    with httpx.Client(http2=True, timeout=15) as client:
        response = client.post(f'https://{host}/3/device/{token}', json=payload, headers={
            'authorization': 'bearer ' + authorization, 'apns-topic': 'dance.reinout.discsituation',
            'apns-push-type': 'alert', 'apns-priority': '10', 'apns-collapse-id': run['submissionId']})
    if response.status_code == 200:
        return True
    reason = response.json().get('reason')
    if response.status_code == 410 or reason in ('BadDeviceToken', 'DeviceTokenNotForTopic'):
        with profiles.LOCK, profiles.database() as db:
            db.execute('DELETE FROM push_devices WHERE id=? AND owner=? AND token=? AND environment=?', (ident, owner, token, environment))
        return True
    raise ValueError(f'APNs weigert melding: {response.status_code} {reason}')
