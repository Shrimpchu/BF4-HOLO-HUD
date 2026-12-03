"""Render the live HUD geometry on a neutral background using synthetic data."""
from pathlib import Path
import sys

from PIL import Image, ImageDraw

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "tests"))
from test_hud import MOCK, runtime


def main():
    lua, api = runtime()
    lua.execute(MOCK)
    player = lua.eval("player(28,4)")
    player.weapon.capacity = 36
    view = api.core.snapshot(player, None)
    view.mode = lua.eval("{kind='fire',value=1}")
    pose = lua.eval("{x=29,y=14,depth=.15}")
    tube = lua.table()
    frames = []
    for i in range(96):
        seconds = i / 25
        api.core.alerts(view, seconds)
        api.render.crt(tube, pose, seconds, "avatar", 1)
        api.render.draw(lua.globals().canvas, view, pose, 1, .93)
        api.render.draw_mode(lua.globals().textcanvas, view, pose, 1, .93)
        img = Image.new("RGB", (940, 460), (32, 39, 44))
        draw = ImageDraw.Draw(img, "RGBA")
        for ops in (lua.globals().ops, lua.globals().mode_ops):
            for tri in ops.values():
                if tri[10] > 0:
                    xy = [(tri[j]*4, tri[j+1]*4) for j in (1, 3, 5)]
                    draw.polygon(xy, fill=tuple(tri[j] for j in range(7, 11)))
        frames.append(img.resize((470, 230), Image.Resampling.LANCZOS))
    dest = ROOT.parent / "BF4-HoloHUD-CRT-Ink.gif"
    frames[0].save(dest, save_all=True, append_images=frames[1:], duration=40, loop=0, optimize=True)
    print(dest)


if __name__ == "__main__":
    main()
