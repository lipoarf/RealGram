"""Draws the icons of RealGramShapes.swift with a browser: `python preview.py out.png`."""
import os, re, subprocess, sys, tempfile
HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, '..', 'masks'))
from preview import BROWSERS


def path(shape):
    kind, *words = shape.split()
    if kind == 'path':
        return ' '.join(words)
    n = [float(w) for w in words]
    if kind == 'circle':
        x, y, r = n
        return f'M{x - r} {y}a{r} {r} 0 1 0 {2 * r} 0a{r} {r} 0 1 0 {-2 * r} 0Z'
    x, y, w, h, r = n
    return f'M{x + r} {y}h{w - 2 * r}a{r} {r} 0 0 1 {r} {r}v{h - 2 * r}a{r} {r} 0 0 1 {-r} {r}h{-(w - 2 * r)}a{r} {r} 0 0 1 {-r} {-r}v{-(h - 2 * r)}a{r} {r} 0 0 1 {r} {-r}Z'


source = open(os.path.join(HERE, '..', '..', 'submodules/RealGram/RealGramIcons/Sources/RealGramShapes.swift'), encoding='utf-8').read()
icons = re.findall(r'static let (\w+) = "(.+)"', source)
html = '<body style="margin:0;background:#1c1f26;color:#fff;font:12px sans-serif"><div style="display:flex;flex-wrap:wrap">'
for name, text in icons:
    drawn = ''.join(f'<path fill-rule="evenodd" d="{" ".join(path(s) for s in layer.split(";"))}"/>' for layer in text.split('|'))
    svg = lambda side: f'<svg width="{side}" height="{side}" viewBox="0 0 24 24" fill="#fff">{drawn}</svg>'
    html += f'<div style="width:150px;height:170px;text-align:center">{svg(110)}<br>{svg(24)} {svg(18)}<br>{name}</div>'
with tempfile.TemporaryDirectory() as folder:
    page = os.path.join(folder, 'page.html')
    open(page, 'w', encoding='utf-8').write(html)
    browser = next(b for b in BROWSERS if os.path.exists(b))
    subprocess.run([browser, '--headless=new', '--hide-scrollbars', '--force-device-scale-factor=2', '--user-data-dir=' + os.path.join(folder, 'profile'), '--window-size=600,350', '--screenshot=' + os.path.abspath(sys.argv[1]), 'file:///' + page.replace('\\', '/')], check=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=50)
