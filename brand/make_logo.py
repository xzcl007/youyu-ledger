"""生成「有余记账」品牌图标（鱼币徽章 v4 · 浅底平面版）。

输出：
  brand/logo-1024.png
  brand/logo-512.png
  brand/logo.svg

设计：浅蓝（#E8F2FF）圆角方形底，中央浑圆的蓝青色铜钱（#2E7CF6，圆角方孔露出底色），
右侧连出圆润的鲸尾鱼鳍，配一颗平涂琥珀橙鱼眼（#FF9F2E）。
无渐变、无投影、无高光，取「会游的铜钱」=「年年有余」。
几何按可见包围盒光学居中；历史渐变版见 brand/alternates/。
"""
from pathlib import Path
from PIL import Image, ImageChops, ImageDraw

OUT_DIR = Path(__file__).resolve().parent
DESIGN = 512          # 设计画布（与 logo.svg 的 viewBox 一致）
SS = 3                # 超采样倍数
SIZE = DESIGN * SS

# ---- 平面配色 ----
BG = '#E8F2FF'        # 徽章底：品牌浅蓝
FISH = '#2E7CF6'      # 鱼身 / 鱼尾：品牌蓝青
EYE = '#FF9F2E'       # 鱼眼：平涂琥珀橙

# ---- 最终几何（设计坐标，512 画布，按可见包围盒居中后）----
CX, CY = 224.5, 255.9          # 鱼身（铜钱）圆心
RX, RY = 114.0, 98.0           # 鱼身椭圆半径
EYE_POS = (276.5, 213.9, 15.0)  # 鱼眼 x, y, r
HOLE = (224.5, 255.9, 23.0, 12.0)  # 方孔中心 x, y, 半边长, 圆角
# 鱼尾（鲸尾两瓣，圆润端头），与 logo.svg 的 path 一一对应
TAIL_START = (304.5, 255.9)
TAIL_CMDS = [
    ((322.9, 239.8), (348.2, 216.8), (371.2, 189.2)),
    ((382.7, 173.1), (403.4, 177.7), (401.1, 198.4)),
    ((394.2, 228.3), (385.0, 246.7), (373.5, 255.9)),
    ((385.0, 265.1), (394.2, 283.5), (401.1, 313.4)),
    ((403.4, 334.0), (382.7, 338.6), (371.2, 322.6)),
    ((348.2, 294.9), (322.9, 271.9), (304.5, 255.9)),
]


def hex_rgb(value: str) -> tuple[int, int, int]:
    value = value.lstrip('#')
    return (int(value[0:2], 16), int(value[2:4], 16), int(value[4:6], 16))


def cubic(p0, c1, c2, p3, steps: int = 64):
    pts = []
    for i in range(1, steps + 1):
        t = i / steps
        mt = 1 - t
        x = mt ** 3 * p0[0] + 3 * mt ** 2 * t * c1[0] + 3 * mt * t ** 2 * c2[0] + t ** 3 * p3[0]
        y = mt ** 3 * p0[1] + 3 * mt ** 2 * t * c1[1] + 3 * mt * t ** 2 * c2[1] + t ** 3 * p3[1]
        pts.append((x, y))
    return pts


def tail_points():
    pts = [TAIL_START]
    cur = TAIL_START
    for c1, c2, end in TAIL_CMDS:
        pts += cubic(cur, c1, c2, end)
        cur = end
    return pts


def build_icon(final_size: int) -> Image.Image:
    # 纯色底
    result = Image.new('RGBA', (SIZE, SIZE), hex_rgb(BG) + (255,))

    # 圆角外框蒙版
    frame = Image.new('L', (SIZE, SIZE), 0)
    ImageDraw.Draw(frame).rounded_rectangle(
        [0, 0, SIZE - 1, SIZE - 1], radius=int(118 * SS), fill=255
    )

    # 鱼币层：鱼身 + 鱼尾（品牌蓝）
    white = Image.new('RGBA', (SIZE, SIZE), (0, 0, 0, 0))
    draw = ImageDraw.Draw(white)
    draw.ellipse(
        [(CX - RX) * SS, (CY - RY) * SS, (CX + RX) * SS, (CY + RY) * SS],
        fill=hex_rgb(FISH) + (255,),
    )
    draw.polygon([(x * SS, y * SS) for x, y in tail_points()], fill=hex_rgb(FISH) + (255,))

    # 圆角方孔：把 alpha 挖成 0，露出浅蓝徽章底
    hx, hy, hs, hr = HOLE
    hole = Image.new('L', (SIZE, SIZE), 255)
    ImageDraw.Draw(hole).rounded_rectangle(
        [(hx - hs) * SS, (hy - hs) * SS, (hx + hs) * SS, (hy + hs) * SS],
        radius=int(hr * SS), fill=0,
    )
    white.putalpha(ImageChops.multiply(white.getchannel('A'), hole))

    # 平涂琥珀橙鱼眼（平面风格：不加高光）
    ex, ey, er = EYE_POS
    ImageDraw.Draw(white).ellipse(
        [(ex - er) * SS, (ey - er) * SS, (ex + er) * SS, (ey + er) * SS],
        fill=hex_rgb(EYE) + (255,),
    )

    # 叠到底色并裁出圆角
    white.putalpha(ImageChops.multiply(white.getchannel('A'), frame))
    result.alpha_composite(white)
    result.putalpha(frame)
    return result.resize((final_size, final_size), Image.LANCZOS)


def write_svg() -> None:
    d = f'M{TAIL_START[0]} {TAIL_START[1]} '
    for c1, c2, end in TAIL_CMDS:
        d += f'C{c1[0]} {c1[1]} {c2[0]} {c2[1]} {end[0]} {end[1]} '
    d += 'Z'
    hx, hy, hs, hr = HOLE
    ex, ey, er = EYE_POS
    svg = f'''<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 512 512" width="512" height="512" role="img" aria-label="有余记账 logo：会游的铜钱">
  <title>有余记账 · 鱼币徽章</title>
  <defs>
    <mask id="yu-cut">
      <!-- 白色保留，黑色为圆角方孔 -->
      <rect width="512" height="512" rx="118" fill="#FFFFFF"/>
      <rect x="{hx - hs}" y="{hy - hs}" width="{hs * 2}" height="{hs * 2}" rx="{hr}" fill="#000000"/>
    </mask>
  </defs>

  <!-- 浅蓝徽章底（平面风格：无渐变、无投影、无高光） -->
  <rect width="512" height="512" rx="118" fill="{BG}"/>

  <g fill="{FISH}" mask="url(#yu-cut)">
    <!-- 鱼身 = 铜钱 -->
    <ellipse cx="{CX}" cy="{CY}" rx="{RX}" ry="{RY}"/>
    <!-- 圆润鲸尾 -->
    <path d="{d}"/>
  </g>

  <!-- 平涂琥珀橙鱼眼 -->
  <circle cx="{ex}" cy="{ey}" r="{er}" fill="{EYE}"/>
</svg>
'''
    (OUT_DIR / 'logo.svg').write_text(svg, encoding='utf-8')


def main() -> None:
    icon_1024 = build_icon(1024)
    icon_1024.save(OUT_DIR / 'logo-1024.png')
    icon_1024.resize((512, 512), Image.LANCZOS).save(OUT_DIR / 'logo-512.png')
    write_svg()
    print('saved:', OUT_DIR / 'logo-1024.png', OUT_DIR / 'logo-512.png', OUT_DIR / 'logo.svg')


if __name__ == '__main__':
    main()
