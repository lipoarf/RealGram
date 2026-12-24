"""Made-up screens with a season's pictures laid over them the way RealGramSeasonOverlay lays them."""
import os
import random

from PIL import Image, ImageDraw, ImageFont

W, H, S = 393, 852, 3
THEMES = {
    "sakura": (0xe0508f, 0xffe1ee, (0xffc7dd, 0xe6c9f5), 0xff7eb6, 0x7a2350, (0x2a0c1c, 0x1a0b26)),
    "winter": (0x2f7fd6, 0xdcecff, (0xc4ddf7, 0xe6f1fb), 0x7cc0ff, 0x1f4d86, (0x0a1a30, 0x10203a)),
    "autumn": (0xd9641e, 0xffe6cc, (0xf8d6a6, 0xf1b98a), 0xffa04d, 0x7a3a16, (0x241207, 0x2e170c)),
}


def rgb(v):
    return ((v >> 16) & 255, (v >> 8) & 255, v & 255)


def font(size, bold=False):
    return ImageFont.truetype("C:/Windows/Fonts/%s" % ("segoeuib.ttf" if bold else "segoeui.ttf"), int(size * S))


def screen(season, dark, chat):
    accent, bubble, wall = THEMES[season][3:] if dark else THEMES[season][:3]
    back, ink, gray = ((14, 16, 20), (255, 255, 255), (140, 142, 150)) if dark else ((255, 255, 255), (0, 0, 0), (142, 142, 147))
    image = Image.new("RGB", (W * S, H * S), back)
    d = ImageDraw.Draw(image)

    def text(x, y, s, size, color, bold=False, anchor="la"):
        d.text((x * S, y * S), s, font=font(size, bold), fill=color, anchor=anchor)

    def box(x, y, w, h, r, color):
        d.rounded_rectangle([x * S, y * S, (x + w) * S, (y + h) * S], r * S, fill=color)
    if chat:
        a, b = rgb(wall[0]), rgb(wall[1])
        for y in range(H * S):
            t = y / (H * S)
            d.line([(0, y), (W * S, y)], fill=tuple(int(p + (q - p) * t) for p, q in zip(a, b)))
        other = (38, 40, 48) if dark else (255, 255, 255)
        rows = [(0, "Привет! Ты сегодня во сколько?", 230), (1, "Думаю, к семи освобожусь", 210), (0, "Отлично, тогда в парке", 190), (1, "Давай", 80), (0, "Там сейчас очень красиво, все", 236), (0, "деревья в цвету", 150), (1, "Возьму фотоаппарат", 180), (0, "Супер", 74), (1, "До встречи", 110)]
        y = 128
        for own, s, w in rows * 2:
            if y > 740:
                break
            x = W - 12 - w if own else 12
            box(x, y, w, 38, 17, rgb(bubble) if own else other)
            text(x + 12, y + 8, s, 15, ink)
            y += 46
        box(12, 56, 44, 44, 22, other)
        text(34, 78, "‹", 26, rgb(accent), anchor="mm")
        box(W - 56, 56, 44, 44, 22, rgb(accent))
        box(90, 56, 213, 44, 22, other)
        text(W / 2, 70, "Аня", 16, ink, True, "mm")
        text(W / 2, 88, "в сети", 12, rgb(accent), anchor="mm")
        box(56, 790, W - 112, 42, 21, other)
        text(74, 799, "Сообщение", 16, gray)
        box(10, 790, 42, 42, 21, other)
        box(W - 52, 790, 42, 42, 21, rgb(accent))
    else:
        text(W / 2, 78, "Чаты", 17, ink, True, "mm")
        text(18, 68, "Изм.", 16, rgb(accent))
        box(W - 52, 60, 36, 36, 18, rgb(accent))
        box(14, 108, W - 28, 38, 19, (30, 32, 38) if dark else (240, 240, 243))
        text(W / 2, 127, "Поиск", 15, gray, anchor="mm")
        names = ["Аня", "Работа", "Миша", "Одноклассники", "Мама", "Дима", "Новости", "Избранное", "Катя"]
        for i, name in enumerate(names):
            y = 160 + i * 74
            color = [(255, 140, 90), (90, 160, 255), (120, 200, 120), (190, 130, 240), (255, 110, 150), (80, 200, 200), (250, 180, 60), rgb(accent), (240, 120, 120)][i]
            d.ellipse([12 * S, y * S, 72 * S, (y + 60) * S], fill=color)
            text(42, y + 30, name[0], 24, (255, 255, 255), True, "mm")
            text(84, y + 5, name, 16, ink, True)
            text(84, y + 27, "Хорошо, тогда договорились", 14.5, gray)
            text(W - 14, y + 7, "12:4%d" % i, 13, gray, anchor="ra")
            if i % 3 == 0:
                box(W - 38, y + 30, 24, 20, 10, rgb(accent))
                text(W - 26, y + 40, str(i + 2), 12, (255, 255, 255), True, "mm")
            d.line([(84 * S, (y + 67) * S), (W * S, (y + 67) * S)], fill=(40, 42, 50) if dark else (228, 228, 232), width=2)
        box(50, 780, W - 100, 54, 27, (34, 36, 44) if dark else (246, 246, 248))
        for i, s in enumerate(("Контакты", "Звонки", "Чаты", "Настройки")):
            text(92 + i * 70, 818, s, 10, rgb(accent) if i == 2 else gray, anchor="mm")
    text(40, 18, "9:41", 16, ink, True)
    return image


def overlay(image, pictures, season, seed):
    rng = random.Random(seed)
    layer = Image.new("RGBA", image.size, (0, 0, 0, 0))
    corner, side = pictures[season + "-corner"], pictures[season + "-side"]
    layer.alpha_composite(corner, (image.width - corner.width, 0))
    left = corner.transpose(Image.FLIP_LEFT_RIGHT).resize((int(corner.width * 0.8), int(corner.height * 0.8)), Image.LANCZOS)
    layer.alpha_composite(left, (0, 0))
    mirrored = side.transpose(Image.FLIP_LEFT_RIGHT)
    layer.alpha_composite(mirrored, (0, int(H * S * 0.50)))
    layer.alpha_composite(side, (image.width - side.width, int(H * S * 0.64)))
    falling = [p for n, p in pictures.items() if n.startswith(season + "-fall")]
    for _ in range(20 if season != "winter" else 12):
        p = rng.choice(falling)
        k = rng.uniform(0.55, 1.05)
        p = p.resize((int(p.width * k), int(p.height * k * rng.uniform(0.6, 1.0))), Image.LANCZOS).rotate(rng.uniform(0, 360), Image.BICUBIC, expand=True)
        layer.alpha_composite(p, (rng.randint(0, image.width - p.width), rng.randint(0, image.height - p.height)))
    if season == "winter":
        dot = pictures["winter-dot"]
        for _ in range(70):
            k = rng.uniform(0.3, 1.0)
            p = dot.resize((max(2, int(dot.width * k)),) * 2, Image.LANCZOS)
            layer.alpha_composite(p, (rng.randint(0, image.width - p.width), rng.randint(0, image.height - p.height)))
    result = image.convert("RGBA")
    result.alpha_composite(layer)
    return result.convert("RGB")


def make(pictures, folder):
    os.makedirs(folder, exist_ok=True)
    for season in THEMES:
        shots = [overlay(screen(season, dark, chat), pictures, season, 3 + dark * 2 + chat) for dark, chat in ((0, 0), (0, 1), (1, 0), (1, 1))]
        sheet = Image.new("RGB", (W * S * 4 + 90, H * S), (120, 120, 120))
        for i, shot in enumerate(shots):
            sheet.paste(shot, (i * (W * S + 30), 0))
        sheet.resize((sheet.width // 3, sheet.height // 3), Image.LANCZOS).save(os.path.join(folder, season + ".png"))
        parts = Image.new("RGB", (1200, 620), (150, 160, 170))
        parts.paste(pictures[season + "-corner"], (20, 20), pictures[season + "-corner"])
        parts.paste(pictures[season + "-side"], (580, 20), pictures[season + "-side"])
        x = 800
        for name, p in pictures.items():
            if name.startswith(season + "-fall") or name == season + "-dot":
                parts.paste(p, (x, 40), p)
                x += p.width + 14
        parts.save(os.path.join(folder, season + "-parts.png"))
