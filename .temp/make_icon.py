"""生成 bilibili-danmu2ass 的 logo 与 Windows 图标（多尺寸 .ico）

设计语义（对角线构图）：
  左上：字母 D（B站粉，代表弹幕）→ 中间：斜向转换箭头（粉→蓝渐变）
  → 右下：字母 A（蓝，代表字幕）。整体表达「弹幕 → 字幕」的转换。
配色：浅粉→浅蓝对角渐变底，与两个字母的颜色呼应，界面主题一致。
抗锯齿：4 倍超采样绘制后 LANCZOS 缩小。
"""
import sys
import os
import math

sys.path.insert(0, os.path.join(os.path.dirname(__file__), "pylib"))

from PIL import Image, ImageDraw

BASE = 128  # 设计稿基准尺寸
SS = 4      # 超采样倍率
CORNER = 28

PINK_TOP = (0xFB, 0x72, 0x99)
PINK_BOT = (0xE0, 0x5C, 0x85)
BLUE_TOP = (0x3B, 0x82, 0xF6)
BLUE_BOT = (0x24, 0x5E, 0xDB)


def lerp3(c1, c2, t):
    return tuple(int(c1[i] + (c2[i] - c1[i]) * t) for i in range(3))


def grad(size, c1, c2, vertical, i0, i1):
    """整幅渐变图，i0..i1 之间从 c1 过渡到 c2，外侧截断（clamp）"""
    big = size[0]
    col = Image.new("RGB", (1, big) if vertical else (big, 1))
    n = max(1, i1 - i0)
    for i in range(big):
        t = min(1.0, max(0.0, (i - i0) / n))
        col.putpixel((0, i) if vertical else (i, 0), lerp3(c1, c2, t))
    return col.resize((big, big))


def thick_line(d, s, p1, p2, w):
    """带圆头的粗线段（把线画成旋转矩形 + 两端圆）"""
    x1, y1 = p1
    x2, y2 = p2
    dx, dy = x2 - x1, y2 - y1
    length = math.hypot(dx, dy)
    ux, uy = dx / length, dy / length
    px, py = -uy, ux
    h = w / 2
    d.polygon(
        [
            ((x1 + px * h) * s, (y1 + py * h) * s),
            ((x2 + px * h) * s, (y2 + py * h) * s),
            ((x2 - px * h) * s, (y2 - py * h) * s),
            ((x1 - px * h) * s, (y1 - py * h) * s),
        ],
        fill=255,
    )
    for (x, y) in (p1, p2):
        d.ellipse([(x - h) * s, (y - h) * s, (x + h) * s, (y + h) * s], fill=255)


def make_logo(size: int) -> Image.Image:
    big = size * SS
    s = big / BASE
    S = lambda v: int(round(v * s))

    img = Image.new("RGBA", (big, big), (0, 0, 0, 0))

    # ---- 圆角底：浅粉（左上）→ 浅蓝（右下）对角渐变 ----
    small = Image.new("RGB", (2, 2))
    small.putpixel((0, 0), (0xFF, 0xF1, 0xF6))
    small.putpixel((1, 0), (0xF6, 0xF2, 0xFA))
    small.putpixel((0, 1), (0xF6, 0xF2, 0xFA))
    small.putpixel((1, 1), (0xED, 0xF4, 0xFF))
    bgimg = small.resize((big, big), Image.BICUBIC)
    mask = Image.new("L", (big, big), 0)
    ImageDraw.Draw(mask).rounded_rectangle(
        [0, 0, big - 1, big - 1], radius=int(CORNER * s), fill=255
    )
    img.paste(bgimg, (0, 0), mask)

    # ---- D（B站粉，弹幕，左上）----
    dm = Image.new("L", (big, big), 0)
    dd = ImageDraw.Draw(dm)
    # 右侧半圆（外圆 r=24.25，圆心 30,40）
    dd.pieslice(
        [S(30 - 24.25), S(40 - 24.25), S(30 + 24.25), S(40 + 24.25)], -90, 90, fill=255
    )
    # 左侧竖杆 + 上下横档（矩形右端与半圆相接，左角用补圆变圆角）
    dd.rectangle([S(14.75), S(15.75), S(30), S(64.25)], fill=255)
    for cy in (15.75, 64.25):
        dd.ellipse([S(14.75 - 5.25), S(cy - 5.25), S(14.75 + 5.25), S(cy + 5.25)], fill=255)
    # 挖出字腔（左半矩形 + 右半内圆，标准字形直角）
    dd.rectangle([S(25.25), S(26.25), S(30), S(53.75)], fill=0)
    dd.pieslice(
        [S(30 - 13.75), S(40 - 13.75), S(30 + 13.75), S(40 + 13.75)], -90, 90, fill=0
    )
    img.paste(
        grad((big, big), PINK_TOP, PINK_BOT, True, S(15.75), S(64.25)), (0, 0), dm
    )

    # ---- A（蓝，字幕，右下）----
    am = Image.new("L", (big, big), 0)
    ad = ImageDraw.Draw(am)
    thick_line(ad, s, (78, 106), (93, 69), 10.5)
    thick_line(ad, s, (93, 69), (108, 106), 10.5)
    ad.rounded_rectangle([S(78.75), S(93.75), S(107.25), S(104.25)], radius=S(5.25), fill=255)
    img.paste(
        grad((big, big), BLUE_TOP, BLUE_BOT, True, S(63.75), S(111.25)), (0, 0), am
    )

    # ---- 转换箭头：粉 → 蓝斜向渐变（实心三角头，不与字母接触）----
    rm = Image.new("L", (big, big), 0)
    rd = ImageDraw.Draw(rm)
    thick_line(rd, s, (56.5, 59.5), (62, 65), 10)
    rd.polygon([(S(67.7), S(59.3)), (S(78), S(81)), (S(56.3), S(70.7))], fill=255)
    img.paste(
        grad((big, big), PINK_TOP, BLUE_TOP, False, S(52), S(80)), (0, 0), rm
    )

    return img.resize((size, size), Image.LANCZOS)


def main():
    out_dir = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
    make_logo(512).save(os.path.join(out_dir, "icon_preview.png"))

    sizes = [256, 128, 64, 48, 32, 16]
    imgs = [make_logo(n) for n in sizes]
    imgs[0].save(
        os.path.join(out_dir, "icon.ico"),
        format="ICO",
        sizes=[(n, n) for n in sizes],
        append_images=imgs[1:],
    )
    print("OK: icon.ico / icon_preview.png")
    print("ico size:", os.path.getsize(os.path.join(out_dir, "icon.ico")), "bytes")


if __name__ == "__main__":
    main()
