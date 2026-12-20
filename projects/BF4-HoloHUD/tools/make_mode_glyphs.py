"""Convert Bold font outlines to perspective-ready triangle meshes."""
from pathlib import Path
import sys, argparse, json
ROOT=Path(__file__).resolve().parents[1]
from fontTools.ttLib import TTFont
from fontTools.pens.basePen import BasePen
from shapely.geometry import Polygon, LineString
from shapely.ops import polygonize, unary_union
from shapely import constrained_delaunay_triangles

class FlattenPen(BasePen):
    def __init__(self,glyphs): super().__init__(glyphs);self.contours=[];self.points=[]
    def _moveTo(self,p): self.points=[p]
    def _lineTo(self,p): self.points.append(p)
    def _qCurveToOne(self,p1,p2):
        p0=self._getCurrentPoint()
        for i in range(1,9):
            t=i/8;s=1-t
            self.points.append(tuple(s*s*p0[j]+2*s*t*p1[j]+t*t*p2[j] for j in [0,1]))
    def _curveToOne(self,p1,p2,p3):
        p0=self._getCurrentPoint()
        for i in range(1,9):
            t=i/8;s=1-t
            self.points.append(tuple(s**3*p0[j]+3*s*s*t*p1[j]+3*s*t*t*p2[j]+t**3*p3[j] for j in [0,1]))
    def _closePath(self):
        if len(self.points)>=3:self.contours.append(self.points)
        self.points=[]
    def _endPath(self): self._closePath()

def lua_value(v):
    if isinstance(v,dict):return '{'+','.join('['+json.dumps(k,ensure_ascii=False)+']='+lua_value(x) for k,x in v.items())+'}'
    if isinstance(v,list):return '{'+','.join(lua_value(x) for x in v)+'}'
    return json.dumps(v,ensure_ascii=False)

def font_header(font):
    name = font['name'].getDebugName(4) or font['name'].getDebugName(1) or 'Custom Font'
    weight = font['OS/2'].usWeightClass if 'OS/2' in font else 700
    return f'-- {name}, weight {weight}. Generated for BF4 Holo HUD.\n'

def generate(font_path):
    font=TTFont(font_path);upm=font['head'].unitsPerEm
    glyphs=font.getGlyphSet(location={'wght':700}) if 'fvar' in font else font.getGlyphSet()
    cmap=font.getBestCmap()
    chars='安不部署引爆步枪榴霰齐全自动半连发高爆反坦射集束炸弹导非0123456789- RPM填补药'
    meshes={}
    for ch in sorted(set(chars)):
        glyph=glyphs[cmap[ord(ch)]];pen=FlattenPen(glyphs);glyph.draw(pen)
        contours=[];edges=[]
        for contour in pen.contours:
            area=sum(a[0]*b[1]-b[0]*a[1] for a,b in zip(contour,contour[1:]+contour[:1]))
            poly=Polygon(contour)
            if not poly.is_valid:poly=poly.buffer(0)
            contours.append((poly,1 if area>0 else -1))
            edges.append(LineString(contour+[contour[0]]))
        # Fonts use non-zero winding. XOR would cut holes where bold strokes overlap.
        faces=list(polygonize(unary_union(edges)))
        shape=unary_union([face for face in faces if sum(sign for poly,sign in contours
                           if poly.covers(face.representative_point()))!=0])
        shape=shape.simplify(upm*.010,preserve_topology=True)
        tris=[]
        for tri in constrained_delaunay_triangles(shape).geoms:
            points=list(tri.exterior.coords)[:3]
            tris.append([round(z,5) for x,y in points for z in (x/upm,.88-y/upm)])
        meshes[ch]={'advance':round(glyph.width/upm,5),'triangles':tris}
    labels=['安全','不安全','部署','引爆','步枪','榴弹','霰弹','齐射','全自动','半自动','连发','高爆反坦','高射','集束炸弹','高爆','导引','非导引']
    max_digit=max(len(meshes[ch]['triangles']) for ch in '0123456789')
    budget=max(max(sum(len(meshes[ch]['triangles']) for ch in s) for s in labels),
               4*max_digit+sum(len(meshes[ch]['triangles']) for ch in ' RPM'))
    budget+=sum(len(meshes[ch]['triangles']) for ch in 'R填补弹药')
    data={'budget':budget,'glyphs':meshes}
    (ROOT/'src/mode_glyphs.lua').write_text(font_header(font)+'local ModeGlyphs = '+lua_value(data)+'\n',encoding='utf-8')
    print(json.dumps({'glyphs':len(meshes),'fixed_triangle_budget':budget}))

if __name__=='__main__':
    p=argparse.ArgumentParser();p.add_argument('font');generate(p.parse_args().font)
