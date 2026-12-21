"""Patches the web project created by `flutter create --platforms=web` so that it installs like an app
on iPhone / iPad (Safari > Share > Add to Home Screen): name, full-screen mode, dark background,
camera QR scanner library."""
import json, pathlib, re, sys

NAME = 'e-logbook'
BG = '#06142C'

idx = pathlib.Path('web/index.html')
if not idx.exists():
    sys.exit('web/index.html not found - run `flutter create --platforms=web` first')
h = idx.read_text()

h = re.sub(r'<title>.*?</title>', f'<title>{NAME}</title>', h, flags=re.S)
h = re.sub(r'(<meta name="apple-mobile-web-app-title" content=")[^"]*(")', rf'\g<1>{NAME}\2', h)
h = re.sub(r'(<meta name="description" content=")[^"]*(")', r'\1Offline pilot logbook, currency and clearance manager.\2', h)

extra = []
if 'name="viewport"' not in h:
    extra.append('<meta name="viewport" content="width=device-width, initial-scale=1.0, viewport-fit=cover">')
if 'name="apple-mobile-web-app-capable"' not in h:
    extra.append('<meta name="apple-mobile-web-app-capable" content="yes">')
if 'name="mobile-web-app-capable"' not in h:
    extra.append('<meta name="mobile-web-app-capable" content="yes">')
if 'apple-mobile-web-app-status-bar-style' not in h:
    extra.append('<meta name="apple-mobile-web-app-status-bar-style" content="black-translucent">')
if 'name="theme-color"' not in h:
    extra.append(f'<meta name="theme-color" content="{BG}">')
if 'apple-mobile-web-app-title' not in h:
    extra.append(f'<meta name="apple-mobile-web-app-title" content="{NAME}">')
if 'rel="apple-touch-icon"' not in h:
    extra.append('<link rel="apple-touch-icon" href="icons/Icon-192.png">')
# dark background so there is no white flash while the app loads
extra.append(f'<style>html,body{{background:{BG};margin:0;height:100%}}</style>')
# QR code reader library used by the camera scanner (mobile_scanner on the web)
if '@zxing/library' not in h:
    extra.append('<script src="https://unpkg.com/@zxing/library@0.21.3/umd/index.min.js"></script>')

# Cloudflare Web Analytics
if 'static.cloudflareinsights.com/beacon.min.js' not in h:
    extra.append("""<script type='module' src='https://static.cloudflareinsights.com/beacon.min.js' data-cf-beacon='{"token":"9a88c83afd2b40afab9c2e80ce265318"}'></script>""")

h = h.replace('</head>', '  ' + '\n  '.join(extra) + '\n</head>', 1)
idx.write_text(h)

man = pathlib.Path('web/manifest.json')
if man.exists():
    m = json.loads(man.read_text())
    m.update({
        'name': NAME,
        'short_name': NAME,
        'description': 'Offline pilot logbook, currency and clearance manager.',
        'display': 'standalone',
        'orientation': 'portrait-primary',
        'background_color': BG,
        'theme_color': BG,
    })
    man.write_text(json.dumps(m, indent=2))
print('Web project patched')
