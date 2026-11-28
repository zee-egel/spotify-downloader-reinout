"""Render the shared SVG with the browser tooling used by the local UI checks."""
from pathlib import Path

from PIL import Image
from playwright.sync_api import sync_playwright


ROOT = Path(__file__).resolve().parent.parent
ASSETS = ROOT / 'native/DiscSituation/Assets.xcassets'


def generate():
    with sync_playwright() as playwright:
        browser = playwright.chromium.launch()
        page = browser.new_page(viewport={'width': 1024, 'height': 1024}, device_scale_factor=1)
        page.goto((ROOT / 'branding/bandje.svg').as_uri())
        page.locator('svg').screenshot(path=str(ASSETS / 'AppIcon.appiconset/AppIcon.png'))
        browser.close()
    with Image.open(ASSETS / 'AppIcon.appiconset/AppIcon.png') as source:
        image = source.convert('RGB')
        image.save(ASSETS / 'AppIcon.appiconset/AppIcon.png')
        image.save(ASSETS / 'BandjeIcon.imageset/BandjeIcon.png')
        image.resize((180, 180), Image.Resampling.LANCZOS).save(ROOT / 'bandje-icon.png')
        image.save(ROOT / 'favicon.ico', sizes=[(16, 16), (32, 32), (48, 48), (64, 64), (128, 128), (256, 256)])


if __name__ == '__main__':
    generate()
