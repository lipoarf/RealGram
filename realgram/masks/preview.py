"""Pictures of the masks: `python preview.py sheet out.png skull robot` or `python preview.py icons folder`."""
import base64, json, os, subprocess, sys, tempfile, urllib.parse
HERE = os.path.dirname(os.path.abspath(__file__))
MESHES = os.path.join(HERE, '..', '..', 'submodules', 'RealGram', 'RealGramMasks', 'Resources')
BROWSERS = ['C:/Program Files/Google/Chrome/Application/chrome.exe', 'C:/Program Files (x86)/Microsoft/Edge/Application/msedge.exe', '/Applications/Google Chrome.app/Contents/MacOS/Google Chrome']


def render(path, names, scene):
    with tempfile.TemporaryDirectory() as folder:
        data = {n: base64.b64encode(open(os.path.join(MESHES, n + '.rgmask'), 'rb').read()).decode() for n in names}
        with open(os.path.join(folder, 'data.js'), 'w') as file:
            file.write('const SHADER=' + json.dumps(open(os.path.join(HERE, 'shader.glsl')).read()) + ';const MASKDATA=' + json.dumps(data))
        page = open(os.path.join(HERE, 'preview.html')).read()
        if not scene.get('bg'):
            page = page.replace('background:#667', 'background:transparent')
        # The scene goes into the page itself: Windows limits how long a command may be.
        page = page.replace('JSON.parse(decodeURIComponent(location.hash.slice(1)))', json.dumps(scene))
        with open(os.path.join(folder, 'page.html'), 'w') as file:
            file.write(page)
        browser = next(b for b in BROWSERS if os.path.exists(b))
        subprocess.run([browser, '--headless=new', '--use-angle=swiftshader', '--enable-unsafe-swiftshader', '--hide-scrollbars', '--user-data-dir=' + os.path.join(folder, 'profile'),
                        '--default-background-color=00000000', '--window-size=%d,%d' % (scene['w'], scene['h']), '--virtual-time-budget=4000', '--screenshot=' + os.path.abspath(path),
                        'file:///' + os.path.join(folder, 'page.html').replace('\\', '/')], check=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=110)


def sheet(path, names, side=330):
    poses = [dict(), dict(yaw=32, pitch=4), dict(yaw=-24, pitch=-14, jaw=0.30, level=1.0), dict(yaw=8, roll=14, pitch=16, open=0.0)]
    views = [dict(pose, box=[i * side, j * side, side, side], mask=name, half=name in ('boss', 'fox'), cy=-0.10, scale=0.36) for j, name in enumerate(names) for i, pose in enumerate(poses)]
    render(path, list(names) + ['head'], dict(w=side * len(poses), h=side * len(names), bg=[0.36, 0.38, 0.43, 1], views=views))


def icons(folder, side=192, over=4):
    """The masks' portraits for the app's carousel: drawn larger and scaled down."""
    from PIL import Image
    names = ['robot', 'demon', 'skull', 'neon', 'fox', 'alien', 'gas', 'boss']
    big = side * over // 2
    with tempfile.TemporaryDirectory() as place:
        path = os.path.join(place, 'icons.png')
        views = [dict(box=[(i % 4) * big, (i // 4) * big, big, big], mask=name, hide=True, half=False, yaw=16, pitch=5, cy=-0.12, scale=0.44, jaw=0.0, level=0.8, nohead=True) for i, name in enumerate(names)]
        render(path, names + ['head'], dict(w=big * 4, h=big * 2, views=views))
        sheet = Image.open(path).convert('RGBA')
        for i, name in enumerate(names):
            image = sheet.crop(((i % 4) * big, (i // 4) * big, (i % 4 + 1) * big, (i // 4 + 1) * big))
            # The mask fills its picture, whatever its shape.
            box = image.getbbox()
            size = max(box[2] - box[0], box[3] - box[1]) + 4
            cx, cy = (box[0] + box[2]) / 2, (box[1] + box[3]) / 2
            image = image.crop((int(cx - size / 2), int(cy - size / 2), int(cx + size / 2), int(cy + size / 2))).resize((side, side), Image.LANCZOS)
            image.save(os.path.join(folder, 'mask-%s@3x.png' % name), optimize=True)


if __name__ == '__main__':
    if sys.argv[1] == 'icons':
        icons(sys.argv[2])
    if sys.argv[1] == 'sheet':
        sheet(sys.argv[2], sys.argv[3:])
