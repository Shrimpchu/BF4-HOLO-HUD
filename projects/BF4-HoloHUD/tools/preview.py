"""Render the actual Lua geometry to a PNG and GIF, with synthetic example data."""
from pathlib import Path
import sys, math, argparse
ROOT=Path(__file__).resolve().parents[1]
sys.path.insert(0,str(ROOT/'tests'))
from test_hud import runtime, MOCK
from PIL import Image, ImageDraw

lua,api=runtime();lua.execute(MOCK)
parser=argparse.ArgumentParser();parser.add_argument('--warning',action='store_true');parser.add_argument('--heat',action='store_true');parser.add_argument('--modes',action='store_true');parser.add_argument('--c4',action='store_true');args=parser.parse_args()
v=api.core.snapshot(lua.eval('player(2,197)' if args.warning else 'player(28,194)'),None)
if args.warning: v.health=42
suffix='-warning' if args.warning else ''
if args.heat:
    p=lua.eval('player()');p.weapon.ammo_type='heat';p.weapon.heat=lua.eval('{frac=.92,sinks=2}')
    v=api.core.snapshot(p,None);suffix='-heat'
v.mode=lua.eval("{kind='fire',value=1}")
mode_clock=api.core.mode_clock()
fire=lua.eval("{kind='fire',value=1}");extra=lua.eval("{kind='rpm',value=850}")
if args.modes: suffix='-mode-transition'
if args.c4:
    v.mode=lua.eval("{kind='ammo',value=2,label='引爆'}");v.rounds=1;v.reserve=4;suffix='-c4'
def render(phase=0):
    api.core.alerts(v,phase/math.pi)
    if args.modes:
        v.mode=mode_clock.update(mode_clock,'preview',phase/math.pi,fire,extra)
        v.mode_alpha=mode_clock.alpha
    pose=lua.table_from({'x':66+math.sin(phase)*3,'y':40+math.cos(phase*2),'depth':.15+math.sin(phase)*.025})
    api.render.draw(lua.globals().canvas,v,pose,1,1)
    api.render.draw_mode(lua.globals().textcanvas,v,pose,1,1)
    scale=6;size=(310*scale,140*scale)
    image=Image.new('RGBA',size,(45,49,50,255))
    draw=ImageDraw.Draw(image)
    for y in range(size[1]):
        z=int(40+15*y/size[1]);draw.line((0,y,size[0],y),fill=(z,z+3,z+4,255))
    layer=Image.new('RGBA',size,(0,0,0,0));d=ImageDraw.Draw(layer)
    for op in list(lua.globals().ops.values())+list(lua.globals().mode_ops.values()):
        a=list(op.values());color=tuple(int(x) for x in a[6:10])
        if not color[3]: continue
        d.polygon([(a[i]*scale,a[i+1]*scale) for i in (0,2,4)],fill=color)
    image=Image.alpha_composite(image,layer).convert('RGB').resize((930,420),Image.Resampling.LANCZOS)
    return image
render().save(ROOT.parent/('BF4-HoloHUD'+suffix+'-preview.png'))
frames=[render(i*math.pi/20) for i in range(160 if args.modes else 40)]
frames[0].save(ROOT.parent/('BF4-HoloHUD'+suffix+'-motion-preview.gif'),save_all=True,append_images=frames[1:],duration=50,loop=0)
print('Rendered synthetic preview from the actual Lua draw calls; not a game screenshot.')
