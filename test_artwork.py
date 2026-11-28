"""Real FFmpeg artwork roundtrips; generated audio only, no external services."""
import json
import subprocess
import tempfile
from pathlib import Path
from unittest.mock import patch

import app
import audio_metadata


def run(*args):
    return subprocess.run(args, check=True, capture_output=True).stdout


def check():
    with tempfile.TemporaryDirectory() as temporary:
        root = Path(temporary)
        cover = root / 'cover.jpg'
        run('ffmpeg', '-v', 'error', '-f', 'lavfi', '-i', 'color=c=red:s=32x32', '-frames:v', '1', str(cover))
        replacement = root / 'replacement.jpg'
        run('ffmpeg', '-v', 'error', '-f', 'lavfi', '-i', 'color=c=blue:s=32x32', '-frames:v', '1', str(replacement))
        for suffix, codec in [('mp3', 'libmp3lame'), ('flac', 'flac'), ('m4a', 'aac'),
                              ('ogg', 'vorbis'), ('opus', 'libopus'), ('aiff', 'pcm_s16be')]:
            path = root / ('song.' + suffix)
            run('ffmpeg', '-v', 'error', '-f', 'lavfi', '-i', 'sine=frequency=440:duration=0.2',
                '-metadata', 'album=Keep album', '-ac', '2', '-c:a', codec, '-strict', '-2',
                *(['-write_id3v2', '1'] if suffix == 'aiff' else []), str(path))
            with patch.object(audio_metadata, 'cover_bytes', return_value=(cover.read_bytes(), 'image/jpeg')):
                destination, result = audio_metadata.tag_audio(path, {'coverUrl': 'https://i.scdn.co/cover'})
            assert result['status'] == 'tagged', (suffix, result)
            info = json.loads(run('ffprobe', '-v', 'error', '-show_streams', '-show_format', '-of', 'json', str(destination)))
            assert any(s.get('disposition', {}).get('attached_pic') for s in info['streams']), (suffix, info)
            assert any({key.lower(): value for key, value in tags.items()}.get('album') == 'Keep album' for tags in
                       [info['format'].get('tags', {})] + [s.get('tags', {}) for s in info['streams']]), suffix
            # Repeated tagging must replace artwork, not accumulate duplicate pictures.
            with patch.object(audio_metadata, 'cover_bytes', return_value=(replacement.read_bytes(), 'image/jpeg')):
                _, result = audio_metadata.tag_audio(path, {'title': 'Song', 'artist': 'Artist', 'coverUrl': 'https://i.scdn.co/cover'})
            assert result['status'] == 'tagged', (suffix, result)
            info = json.loads(run('ffprobe', '-v', 'error', '-show_streams', '-of', 'json', str(path)))
            assert sum(s.get('disposition', {}).get('attached_pic', 0) for s in info['streams']) == 1, suffix
            embedded = run('ffmpeg', '-v', 'error', '-i', str(path), '-map', '0:v:0', '-c:v', 'copy', '-f', 'image2pipe', '-')
            assert embedded == replacement.read_bytes(), ('wrong cover', suffix)
            _, result = audio_metadata.tag_audio(path, {'title': 'Updated', 'artist': 'Artist'})
            assert result['status'] == 'tagged', (suffix, result)
            info = json.loads(run('ffprobe', '-v', 'error', '-show_streams', '-of', 'json', str(path)))
            assert any(s.get('disposition', {}).get('attached_pic') for s in info['streams']), ('existing cover lost', suffix)
    check_metadata_flow()
    check_late_cover()
    print('Artwork checks passed: MP3, FLAC, M4A, Ogg, Opus, AIFF and status metadata')


def check_metadata_flow():
    cover = 'https://i.scdn.co/album'
    run = {'id': 'playlist', 'submissionId': 'import', 'submitted': '2026-01-01',
           'spotifyMetadata': {'track': {'title': 'Song', 'artist': 'Artist', 'coverUrl': cover}},
           'workflow': {'tracks': [{'spotifyId': 'track', 'batchId': 'batch'}]}}
    status = app.run_view(run, [])
    assert status['coverUrl'] == cover and status['tracks'][0]['coverUrl'] == cover
    handler = object.__new__(app.Handler)
    handler.user = 'owner'
    transfers = [{'batchId': 'batch', 'username': 'peer', 'filename': 'file.mp3', 'date': ''}]
    with patch.object(app, 'read_runs', return_value=[run]), patch.object(app, 'transfer_snapshot', return_value=(transfers, None)):
        visible, _ = handler.transfers()
    assert visible[0]['coverUrl'] == cover and visible[0]['title'] == 'Song'


def check_late_cover():
    with tempfile.TemporaryDirectory() as temporary:
        root = Path(temporary).resolve()
        target = root / 'song.mp3'
        target.write_bytes(b'audio')
        cover = 'https://i.scdn.co/new-cover'
        run = {'submissionId': 'import', 'spotifyMetadata': {'track': {'title': 'Song', 'artist': 'Artist', 'coverUrl': cover}},
               'workflow': {'tracks': [{'spotifyId': 'track', 'username': 'peer', 'filename': 'song.mp3'}]},
               'tagging': {'track:transfer': {'status': 'tagged', 'attempts': 3}}}
        transfer = {'id': 'transfer', 'kind': 'completed', 'username': 'peer', 'filename': 'song.mp3',
                    'localFilename': str(target), 'batchId': '', 'date': '', 'size': 5}
        with patch.object(app, 'ROOT', root), patch.object(app, 'read_runs', return_value=[run]), \
                patch.object(app, 'transfer_snapshot', return_value=([transfer], None)), patch.object(app, 'save_runs'), \
                patch.object(app, 'tag_audio', return_value=(target, {'status': 'tagged'})) as tag:
            app.tag_completed_downloads()
            tag.assert_called_once()
            assert run['tagging']['track:transfer']['coverUrl'] == cover
            assert run['tagging']['track:transfer']['attempts'] == 1
            app.tag_completed_downloads()
            tag.assert_called_once()


if __name__ == '__main__':
    check()
