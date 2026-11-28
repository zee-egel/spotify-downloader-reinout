"""Safe cleanup checks: only temporary files, no live services or real downloads."""
import json
import tempfile
import threading
import urllib.error
import urllib.parse
import urllib.request
from http.server import ThreadingHTTPServer
from pathlib import Path
from unittest.mock import patch

import app


class TestHandler(app.Handler):
    def auth(self):
        self.user, self.username = 'owner', 'test'
        return True

    def runs(self):
        return []

    def log_message(self, *args):
        pass


def check(browser=False):
    with tempfile.TemporaryDirectory() as temporary, patch.object(app, 'ROOT', Path(temporary).resolve()):
        root = Path(temporary).resolve()
        (root / 'keep.mp3').write_bytes(b'keep')
        (root / 'remove.mp3').write_bytes(b'remove')
        (root / 'album').mkdir()
        (root / 'album' / 'track.mp3').write_bytes(b'audio')
        (root / 'profiles' / 'extra').mkdir(parents=True)
        (root / 'profiles' / 'extra' / 'private.mp3').write_bytes(b'private')
        (root / 'escape').symlink_to('/etc')
        for paths in [[], ['../outside'], ['/etc'], ['.'], ['profiles'], ['profiles/extra/private.mp3'], ['escape/passwd']]:
            try:
                app.cleanup_plan(paths, root)
                raise AssertionError(paths)
            except ValueError:
                pass
        _, _, plan = app.cleanup_plan(['album', 'album/track.mp3'], root)
        assert plan['files'] == 1 and plan['bytes'] == 5
        assert 'private.mp3' not in app.library_view(root=root)['html']
        assert 'data-path="profiles"' not in app.library_view(root=root)['html']
        (root / 'album' / 'linked').symlink_to(root / 'keep.mp3')
        try:
            app.cleanup_plan(['album'], root)
            raise AssertionError('Nested symlink accepted')
        except ValueError:
            pass
        (root / 'album' / 'linked').unlink()
        (root / 'album' / 'active.part').write_bytes(b'partial')
        try:
            app.cleanup_plan(['album'], root)
            raise AssertionError('Partial download accepted')
        except ValueError:
            pass
        (root / 'album' / 'active.part').unlink()
        server = ThreadingHTTPServer(('127.0.0.1', 0), TestHandler)
        threading.Thread(target=server.serve_forever, daemon=True).start()
        base = f'http://127.0.0.1:{server.server_port}'

        def request(paths, action='preview', fingerprint='', origin=True):
            body = urllib.parse.urlencode([('action', action), ('fingerprint', fingerprint)] + [('path', path) for path in paths]).encode()
            headers = {'Origin': base} if origin else {}
            try:
                with urllib.request.urlopen(urllib.request.Request(base + '/cleanup', body, headers)) as response:
                    return response.status, json.load(response)
            except urllib.error.HTTPError as error:
                return error.code, json.loads(error.read()) if error.code == 400 else None

        try:
            assert request(['remove.mp3'], origin=False)[0] == 403
            assert request(['remove.mp3'], 'delete', 'ongeldig-é')[0] == 400
            status, preview = request(['remove.mp3', 'album'])
            assert status == 200 and preview['files'] == 2 and preview['bytes'] == 11
            assert (root / 'remove.mp3').exists()  # preview never deletes
            (root / 'album' / 'new.mp3').write_bytes(b'new')
            assert request(['remove.mp3', 'album'], 'delete', preview['fingerprint'])[0] == 400
            assert (root / 'remove.mp3').exists()
            _, preview = request(['remove.mp3'])
            status, result = request(['remove.mp3'], 'delete', preview['fingerprint'])
            assert status == 200 and result['files'] == 1
            assert not (root / 'remove.mp3').exists() and (root / 'keep.mp3').exists()
            # A different profile cannot use root-relative paths to delete owner files.
            private_root = root / 'profiles' / 'extra'
            try:
                app.cleanup_plan(['../../keep.mp3'], private_root)
                raise AssertionError('Profile escape accepted')
            except ValueError:
                pass
            if browser:
                check_browser(base, root)
            assert (root / 'profiles' / 'extra' / 'private.mp3').read_bytes() == b'private'
            # Deleting a whole collection removes its directory, not just its tracks.
            (root / 'whole-playlist').mkdir()
            (root / 'whole-playlist' / 'track.mp3').write_bytes(b'audio')
            _, preview = request(['whole-playlist'])
            assert preview['files'] == 1 and preview['folders'] == 1
            assert request(['whole-playlist'], 'delete', preview['fingerprint'])[0] == 200
            assert not (root / 'whole-playlist').exists() and (root / 'keep.mp3').exists()
            # A directory left empty after deleting individual tracks is deletable too.
            (root / 'empty-playlist').mkdir()
            _, preview = request(['empty-playlist'])
            assert preview['files'] == 0 and preview['folders'] == 1
            assert request(['empty-playlist'], 'delete', preview['fingerprint'])[0] == 200
            assert not (root / 'empty-playlist').exists()
        finally:
            server.shutdown()
            server.server_close()
    print('Cleanup checks passed')


def check_browser(base, root):
    from playwright.sync_api import sync_playwright
    with sync_playwright() as p:
        browser = p.chromium.launch()
        page = browser.new_page(viewport={'width': 1280, 'height': 900})
        errors = []
        page.on('pageerror', lambda error: errors.append(str(error)))
        page.add_init_script('window.EventSource = class {close() {}};')
        page.goto(base + '/#files')
        page.locator('#cleanup-toggle').click()
        page.locator('[data-path="keep.mp3"] .cleanup-checkbox').check()
        page.locator('#library-search').fill('album')
        assert 'buiten zoekresultaten' in page.locator('#cleanup-count').inner_text()
        page.locator('#cleanup-all').check()
        assert '2 geselecteerd' in page.locator('#cleanup-count').inner_text()
        page.locator('#library-search').fill('')
        # Live HTML replacements preserve checkbox selection.
        page.evaluate('snapshot.library.html += "<!-- live update -->"; renderLibrary()')
        assert page.locator('[data-path="keep.mp3"] .cleanup-checkbox').is_checked()
        page.locator('[data-path="keep.mp3"] .cleanup-checkbox').uncheck()
        page.locator('#cleanup-review').click()
        page.wait_for_function('document.getElementById("cleanup-dialog").open')
        assert '2 bestanden' in page.locator('#cleanup-summary').inner_text()
        assert page.locator('#cleanup-cancel').evaluate('(el) => el === document.activeElement')
        page.keyboard.press('Escape')
        assert not page.locator('#cleanup-dialog').is_visible()
        assert (root / 'album').exists()
        for theme in ['light', 'dark']:
            page.locator('#theme').select_option(theme)
            page.locator('#cleanup-review').click()
            page.wait_for_function('document.getElementById("cleanup-dialog").open')
            page.screenshot(path=f'/private/var/folders/ww/fz9v36rd37nd3rq_zn_ypqsh0000gn/T/opencode/cleanup-{theme}.png')
            page.locator('#cleanup-cancel').click()
        page.set_viewport_size({'width': 390, 'height': 844})
        assert page.evaluate('document.documentElement.scrollWidth <= innerWidth')
        page.locator('#cleanup-review').click()
        page.wait_for_function('document.getElementById("cleanup-dialog").open')
        page.screenshot(path='/private/var/folders/ww/fz9v36rd37nd3rq_zn_ypqsh0000gn/T/opencode/cleanup-mobile.png')
        page.locator('#cleanup-confirm').click()
        page.wait_for_function('!document.getElementById("cleanup-dialog").open')
        assert '2 bestanden verwijderd' in page.locator('#cleanup-feedback').inner_text()
        assert not (root / 'album').exists()
        assert (root / 'keep.mp3').exists()
        assert page.locator('[data-path="keep.mp3"]').count() == 1
        assert page.locator('#cleanup-review').is_disabled()
        assert not errors, errors
        browser.close()
    print('Cleanup browser checks passed: selection, search, confirmation, cancel, delete, light/dark/mobile')


if __name__ == '__main__':
    import sys
    check('--browser' in sys.argv)
