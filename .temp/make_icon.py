"""生成 bilibili-danmu2ass 的 logo 与 Windows 图标（多尺寸 .ico）

设计语义（自上而下）：两条错落的白色弹幕条（零散滚动弹幕）→ 向下的转换箭头
→ 一条居中规整的 B 站粉字幕条（整理后的成品字幕）。
配色：淡蓝渐变底（B 站蓝）+ B 站粉点缀，与工具界面主色一致。
抗锯齿：4 倍超采样绘制后 LANCZOS 缩小。
"""
import sys
import os

sys.path.insert(0, os.path.join(os.path.dirname(__file__), "pylib"))

from PIL import Image, ImageDraw

BASE = 128  # 设计稿基准尺寸
SS = 4      # 超采样倍率
CORNER = 28


def lerp(a, b, t):
    return a + (b - a) * t


def make_logo(size: int) -> Image.Image:
    big = size * SS
    s = big / BASE

    img = Image.new("RGBA", (big, big), (0, 0, 0, 0))

    # 渐变底（#4A8BF5 → #2A62D8），按行插值
    top = (74, 139, 245)
    bottom = (42, 98, 216)
    grad = Image.new("RGB", (1, big))
    for y in range(big):
        t = y / max(1, big - 1)
        grad.putpixel((0, y), (
            int(lerp(top[0], bottom[0], t)),
            int(lerp(top[1], bottom[1], t)),
            int(lerp(top[2], bottom[2], t)),
        ))
    grad = grad.resize((big, big))

    # 圆角遮罩（超采样下边缘平滑）
    mask = Image.new("L", (big, big), 0)
    md = ImageDraw.Draw(mask)
    md.rounded_rectangle([0, 0, big - 1, big - 1], radius=int(CORNER * s), fill=255)
    img.paste(grad, (0, 0), mask)

    d = ImageDraw.Draw(img)

    def bar(x1, y, x2, h, color):
        d.rounded_rectangle(
            [int(x1 * s), int(y * s), int(x2 * s), int((y + h) * s)],
            radius=int(h * s / 2),
            fill=color,
        )

    # 零散弹幕（错落但重心居中，间距 6/6/6 均匀）
    bar(22, 26, 100, 14, (255, 255, 255, 255))
    bar(28, 46, 106, 14, (255, 255, 255, 220))

    # 转换箭头（向下三角，顶点圆角柔化）
    ax, ay, ah, aw = 64, 66, 14, 20
    d.polygon(
        [
            (int((ax - aw / 2) * s), int(ay * s)),
            (int((ax + aw / 2) * s), int(ay * s)),
            (int(ax * s), int((ay + ah) * s)),
        ],
        fill=(255, 255, 255, 210),
    )
    r = int(1.5 * s)
    d.ellipse(
        [int(ax * s) - r, int((ay + ah) * s) - r, int(ax * s) + r, int((ay + ah) * s) + r],
        fill=(255, 255, 255, 210),
    )

    # 规整成品字幕（略带长、柔和 B 站粉）
    bar(22, 86, 106, 14, (250, 128, 160, 240))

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