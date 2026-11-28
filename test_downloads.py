"""Download metadata survives the recent-import limit, without external services."""
from unittest.mock import patch
import json
import sys
from pathlib import Path

import app
from views import render_html


def check_download_context():
    old = {'id': 'playlist', 'submissionId': 'old-import', 'submitted': '2026-01-01',
           'name': 'Old playlist', 'workflow': {'tracks': [
               {'batchId': 'old-batch', 'artist': 'Artist', 'title': 'Song'},
               {'username': 'peer', 'filename': 'matched.mp3', 'title': 'Matched song'},
           ]}}
    private = {'id': 'private', 'owner': 'extra', 'name': 'Private playlist',
               'workflow': {'tracks': [{'batchId': 'private-batch', 'title': 'Private song'}]}}
    transfers = [
        {'id': 'old', 'batchId': 'old-batch', 'username': 'peer', 'filename': 'old.mp3', 'date': ''},
        {'id': 'matched', 'batchId': 'different-batch', 'username': 'peer', 'filename': 'matched.mp3', 'date': '2026-02-01'},
        {'id': 'private', 'batchId': 'private-batch', 'username': 'other', 'filename': 'private.mp3', 'date': ''},
    ]
    handler = object.__new__(app.Handler)
    handler.user = 'owner'
    with patch.object(app, 'read_runs', return_value=[old, private]), patch.object(app, 'transfer_snapshot', return_value=(transfers, None)):
        visible, error = handler.transfers()
        assert error is None
        assert visible[0]['importId'] == 'old-import'
        assert visible[0]['title'] == 'Song'
        assert visible[0]['artist'] == 'Artist'
        assert visible[1]['title'] == 'Matched song'
        handler.user = 'extra'
        visible, _ = handler.transfers()
        assert len(visible) == 1 and visible[0]['importName'] == 'Private playlist'


def check_browser(browser_name='chromium'):
    """Optional: python3 test_downloads.py --browser (requires Playwright)."""
    from playwright.sync_api import sync_playwright

    runs = [{'id': 'demo', 'submissionId': 'demo', 'kind': 'track', 'name': 'Evening listening',
             'submitted': '2026-11-27T10:00:00Z', 'phase': 'resolving', 'counts': {}, 'tracks': [], 'total': 1}]
    transfers = [dict(id=str(i), batchId=f'b{i}', name=f'An Artist - Beautiful Track {i:03}.flac',
                      username='music-peer', folder='Music/Albums', filename=f'Music/track{i}.flac',
                      kind=['completed', 'queued locally', 'failed', 'downloading'][i % 4],
                      state='InProgress', percent=42, size=30000000, done=12600000, speed=500000,
                      date='2026-11-27T10:00:00Z', order=i, importId='old-import' if i >= 12 else 'demo',
                      importName='A much older playlist' if i >= 12 else 'Evening listening',
                      title=f'Older song {i}', artist='Older Artist') for i in range(537)]
    state = dict(runs=runs, transfers=transfers, error=None)
    body = render_html('import') + render_html('downloads') + render_html(
        'library', crumbs='', refresh_url='/', folder='', sort_name=True, sort_type=False,
        sort_size=False, sort_modified=False, direction_asc=True, direction_desc=False, files='')
    body += render_html('initial-state', state=json.dumps(state)) + render_html('script', source='/ui.js')
    markup = app.page(body).decode()
    with sync_playwright() as p:
        browser = getattr(p, browser_name).launch()
        page = browser.new_page(viewport={'width': 1440, 'height': 1000})
        errors = []
        page.on('pageerror', lambda error: errors.append(str(error)))
        page.add_init_script('window.EventSource = class { constructor() { window.testStream = this; } close() {} };')

        def respond(route):
            path = route.request.url.split('test.local', 1)[1].split('?')[0]
            if path in ('/ui.js', '/ui.css', '/theme.js'):
                route.fulfill(body=Path(path[1:]).read_text(), content_type='text/javascript' if path.endswith('.js') else 'text/css')
            else:
                route.fulfill(body=markup, content_type='text/html')

        page.route('http://test.local/**', respond)
        page.emulate_media(color_scheme='dark')
        page.goto('http://test.local/#transfers')
        assert page.locator('html').get_attribute('data-theme') == 'dark'
        assert page.locator('#theme').input_value() == 'system'
        assert page.locator('html').evaluate('(el) => getComputedStyle(el).colorScheme') == 'dark'
        page.locator('#theme').select_option('light')
        page.reload()
        assert page.locator('html').get_attribute('data-theme') == 'light'
        assert page.locator('#theme').input_value() == 'light'
        page.locator('#theme').select_option('system')
        assert page.locator('html').get_attribute('data-theme') == 'dark'
        page.emulate_media(color_scheme='light')
        page.wait_for_function('document.documentElement.dataset.theme === "light"')
        # All dropdowns, including compact theme/pagination controls, reserve an
        # inset chevron slot rather than relying on the browser's edge-hugging arrow.
        for width in (1440, 390):
            page.set_viewport_size({'width': width, 'height': 1000})
            for theme in ('light', 'dark'):
                page.locator('#theme').select_option(theme)
                for select in page.locator('select').all():
                    style = select.evaluate('''el => {
                        const s = getComputedStyle(el);
                        return {appearance: s.appearance, padding: parseFloat(s.paddingRight),
                                image: s.backgroundImage, position: s.backgroundPositionX,
                                size: s.backgroundSize, minHeight: parseFloat(s.minHeight)};
                    }''')
                    assert style['appearance'] == 'none' and style['padding'] == 42, style
                    assert 'data:image/svg+xml' in style['image'] and '13px' in style['position'], style
                    assert style['size'] == '16px 16px' and style['minHeight'] >= 44, style
        if browser_name == 'chromium':
            page.emulate_media(forced_colors='active')
            assert page.locator('#theme').evaluate('el => getComputedStyle(el).appearance') == 'auto'
            assert page.locator('#theme').evaluate('el => getComputedStyle(el).backgroundImage') == 'none'
            page.emulate_media(forced_colors='none')
        page.set_viewport_size({'width': 1440, 'height': 1000})
        page.locator('#theme').select_option('dark')
        page.reload()
        assert page.locator('html').get_attribute('data-theme') == 'dark'
        # Text and status badges retain readable contrast in both themes.
        for theme in ('light', 'dark'):
            page.locator('#theme').select_option(theme)
            ratios = page.evaluate('''() => {
                const rgb = value => value.match(/[\\d.]+/g).slice(0,3).map(Number);
                const luminance = color => rgb(color).map(n => {
                    n /= 255; return n <= .04045 ? n / 12.92 : ((n + .055) / 1.055) ** 2.4;
                }).reduce((sum, n, i) => sum + n * [.2126,.7152,.0722][i], 0);
                return ['html', '.download-context', '.badge.active', '.primary', '.theme-picker select'].map(selector => {
                    const el = document.querySelector(selector), style = getComputedStyle(el);
                    let background = style.backgroundColor, parent = el.parentElement;
                    while (background === 'rgba(0, 0, 0, 0)' && parent) {
                        background = getComputedStyle(parent).backgroundColor; parent = parent.parentElement;
                    }
                    const values = [luminance(style.color), luminance(background)].sort((a,b) => a-b);
                    return [selector, (values[1] + .05) / (values[0] + .05)];
                });
            }''')
            assert all(ratio >= 4.5 for _, ratio in ratios), (theme, ratios)
        page.locator('#theme').select_option('dark')
        assert page.locator('.download-row').count() == 50
        assert page.locator('#transfer-results').inner_text() == '1–50 van 537 downloads'
        page.locator('#transfer-next').click()
        assert page.locator('#transfer-results').inner_text() == '51–100 van 537 downloads'
        page.locator('#transfer-page').select_option('11')
        assert page.locator('.download-row').count() == 37
        page.locator('#transfer-search').fill('Older Artist song 530')
        assert page.locator('.download-row').count() == 1
        page.locator('#transfer-reset').click()
        page.locator('[data-status="failed"]').click()
        assert page.locator('[data-status="failed"]').get_attribute('aria-pressed') == 'true'
        assert '134' in page.locator('#transfer-results').inner_text()
        page.locator('.download-row > summary').first.click()
        assert page.locator('.download-row[open]').count() == 1
        page.locator('#transfer-list').evaluate('(el) => el.scrollTop = 150')
        transfers[2]['state'] = 'Updated failure'
        page.evaluate('(state) => window.testStream.onmessage({data: JSON.stringify(state)})', state)
        assert page.locator('.download-row[open]').count() == 1
        assert page.locator('#transfer-list').evaluate('(el) => el.scrollTop') == 150
        page.locator('#transfer-reset').click()
        assert page.locator('#transfer-list').evaluate('(el) => el.scrollTop') == 0
        page.locator('#transfer-import').select_option('old-import')
        assert '525' in page.locator('#transfer-results').inner_text()
        page.locator('#transfer-reset').click()
        page.screenshot(path='/private/var/folders/ww/fz9v36rd37nd3rq_zn_ypqsh0000gn/T/opencode/downloads-desktop.png', full_page=True)
        assert page.evaluate('document.documentElement.scrollWidth <= innerWidth')
        page.set_viewport_size({'width': 390, 'height': 844})
        page.screenshot(path='/private/var/folders/ww/fz9v36rd37nd3rq_zn_ypqsh0000gn/T/opencode/downloads-mobile.png', full_page=True)
        assert page.evaluate('document.documentElement.scrollWidth <= innerWidth')
        page.locator('#transfer-next').click()
        assert page.locator('#transfer-results').inner_text() == '51–100 van 537 downloads'
        page.goto('http://test.local/#start')
        assert 'Track uitlezen…' in page.locator('#run-list').inner_text()
        # Shared layout also works without the dashboard's ui.js (profile/error pages).
        page.route('http://test.local/profile', lambda route: route.fulfill(
            body=app.page('<h1>Profiel</h1>').decode(), content_type='text/html'))
        page.goto('http://test.local/profile')
        assert page.locator('#theme').input_value() == 'dark'
        page.locator('#theme').select_option('light')
        assert page.locator('html').get_attribute('data-theme') == 'light'
        page.add_init_script('Object.defineProperty(window, "localStorage", {get() {throw new Error("Storage blocked");}})')
        page.goto('http://test.local/profile')
        page.locator('#theme').select_option('dark')
        assert page.locator('html').get_attribute('data-theme') == 'dark'
        assert not errors, errors
        browser.close()
    print('Browser checks passed: 537 downloads, filters, pagination, live updates, desktop and mobile')


if __name__ == '__main__':
    check_download_context()
    print('Download context checks passed')
    if '--browser' in sys.argv:
        check_browser('webkit' if '--webkit' in sys.argv else 'chromium')
