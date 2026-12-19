"""Regenerate Flutter IconData and Studio previews from the selected A vectors.
Run with Python, fonttools and skia-pathops. No runtime SVG parser required.
"""
from pathlib import Path
import json
from xml.etree import ElementTree as ET
import pathops as sk
from fontTools.fontBuilder import FontBuilder
from fontTools.pens.ttGlyphPen import TTGlyphPen
from fontTools.pens.basePen import BasePen
from fontTools.pens.svgPathPen import SVGPathPen
from fontTools.misc.bezierTools import splitQuadraticAtT
from fontTools.pens.cu2quPen import Cu2QuPen
from fontTools.pens.transformPen import TransformPen
from fontTools.svgLib.path import parse_path

BASE = Path(__file__).resolve().parent
UI = BASE.parents[1] / 'native/astra_ui'
# Append only. Codepoints must survive the insertion of new symbols.
KEYS = [k + state for k in (
    'dan tune pip grid quality line rec lock fit full send play refresh sound '
    'heart hot area record search recent prefs').split()
    for state in ('', 'Active')] + ['emptyFollowing', 'emptySearch', 'offline', 'loadError']


# The original tint planes occupy U+E12E to U+E134. Extend after those
# planes so updating the typeface keeps every 6.3 control binary-compatible.
EXTRA = [name + state for name in ('roomMenu', 'localTools', 'snapshot', 'cast', 'rewind',
                                     'listen', 'videoMode', 'adjust', 'rows', 'shareScreen',
                                     'previous', 'next', 'seekAhead', 'episodes', 'captions', 'discussion',
                                     'liveEdge', 'switchRoom', 'frameScan', 'orientation', 'displays')
         for state in ('', 'Active')]


def shape(node):
    if node.tag.endswith('path'):
        return node.get('d')
    if node.tag.endswith('circle'):
        x,y,r = (float(node.get(i)) for i in ('cx','cy','r'))
        return f'M{x-r} {y}a{r} {r} 0 1 0 {2*r} 0a{r} {r} 0 1 0 {-2*r} 0Z'
    if not node.tag.endswith('rect'):
        raise ValueError(node.tag)
    x,y,w,h,r = (float(node.get(i)) for i in ('x','y','width','height','rx'))
    a = f'a{r} {r} 0 0 1 '
    return (f'M{x+r} {y}h{w-2*r}{a}{r} {r}v{h-2*r}{a}{-r} {r}'
            f'h{2*r-w}{a}{-r} {-r}v{2*r-h}{a}{r} {-r}Z')


def inside(p):
    # 20 x 20 design area, after y inversion and the baseline offset.
    return 200 <= p[0] <= 2200 and -200 <= p[1] <= 1800


class BoundedOutline(BasePen):
    # Some font consumers use the control box instead of the actual ink
    # bounds. Subdivide exactly, preserving both outline and stroke weight.
    def __init__(self):
        super().__init__(None)
        self.dest = TTGlyphPen(None)

    def _moveTo(self, p):
        self.dest.moveTo(p)

    def _lineTo(self, p):
        self.dest.lineTo(p)

    def _closePath(self):
        self.dest.closePath()

    def _qCurveToOne(self, control, end):
        def emit(a, b, c, depth=0):
            if inside(b):
                self.dest.qCurveTo(b, c)
                return
            if depth >= 12:
                raise ValueError('Curve leaves the icon area')
            for part in splitQuadraticAtT(a, b, c, .5):
                emit(*part, depth + 1)
        emit(self._getCurrentPoint(), control, end)


def geometry(svg, tint=False):
    result = sk.Path()
    for node in svg:
        for attr in ('fill', 'stroke'):
            color = node.get(attr, svg.get(attr))
            if color == 'none' or (color == '#d6e8ff') != tint:
                continue
            part = sk.Path()
            parse_path(shape(node), part.getPen())
            if attr == 'stroke':
                part.stroke(1.75, sk.LineCap.ROUND_CAP, sk.LineJoin.ROUND_JOIN, 4)
                part.convertConicsToQuads(.001)
            op = sk.PathOp.DIFFERENCE if color == '#fff' else sk.PathOp.UNION
            result = sk.op(result, part, op)
    return result


def transparent_svg(src):
    # The editable masters use white as the subtract operation. A reusable
    # picture must have holes, even over a changing video or a glass surface.
    if '#d6e8ff' in src:
        raise ValueError('A two-layer icon needs a separate tint path')
    pen = SVGPathPen(None, ntos=lambda value: str(round(value, 4)))
    geometry(ET.fromstring(src)).draw(pen)
    return ('<svg xmlns="http://www.w3.org/2000/svg" width="24" height="24" '
            'viewBox="0 0 24 24" fill="currentColor">\n'
            '<path fill-rule="evenodd" d="' + pen.getCommands() + '"/>\n</svg>\n')


def glyph(svg, tint=False):
    result = geometry(svg, tint)
    pen = TTGlyphPen(None)
    # 100 font units per design unit, baseline 20/24 from the top.
    result.draw(TransformPen(Cu2QuPen(pen, .6, reverse_direction=True),
                             (100,0,0,-100,0,2000)))
    outline = pen.glyph()
    if not all(map(inside, outline.coordinates)):
        bounded = BoundedOutline()
        outline.draw(bounded, None)
        outline = bounded.dest.glyph()
        if not all(map(inside, outline.coordinates)):
            raise ValueError('Icon leaves the 20 x 20 design area')
    return outline


def main():
    icons = {k:(BASE/'icons'/f'{k}.svg').read_text('utf8') for k in KEYS}
    codes = {0xe100+i:k for i,k in enumerate(KEYS)}
    paths = {'.notdef':TTGlyphPen(None).glyph()}
    for k,svg in icons.items():
        paths[k] = glyph(ET.fromstring(svg))
    for key in KEYS[-4:] + ['gridActive', 'recordActive', 'searchActive']:
        codes[0xe100+len(codes)] = key+'Tint'
        paths[key+'Tint'] = glyph(ET.fromstring(icons[key]), tint=True)
    for key in EXTRA:
        codes[0xe100+len(codes)] = key
        icons[key] = (BASE/'icons'/f'{key}.svg').read_text('utf8')
        paths[key] = glyph(ET.fromstring(icons[key]))
    font = FontBuilder(2400, isTTF=True)
    font.setupGlyphOrder(list(paths))
    font.setupCharacterMap(codes)
    font.setupGlyf(paths)
    font.setupHorizontalMetrics({k:(2400,getattr(v,'xMin',0)) for k,v in paths.items()})
    font.setupHorizontalHeader(ascent=2000,descent=-400)
    font.setupNameTable({'familyName':'PureLive Media','styleName':'Regular',
                         'fullName':'PureLive Media Regular','psName':'PureLiveMedia-Regular'})
    font.setupOS2(sTypoAscender=2000,sTypoDescender=-400,usWinAscent=2000,usWinDescent=400)
    font.setupPost()
    font.font.recalcTimestamp = False
    font.font['head'].created = font.font['head'].modified = 3800000000
    font.save(UI/'assets/PureLiveMedia.ttf')
    lines = ["// Generated by design/studio/media_icons.py. Edit icons/*.svg instead.",
             "import 'package:material_ui/material_ui.dart' show IconData;", "",
             "abstract final class AstraIcons {",
             "  static const _family = 'PureLiveMedia';",
             "  static const _package = 'purelive_astra_ui';"]
    for code,k in codes.items():
        lines.append(f"  static const {k} = IconData(0x{code:x}, fontFamily: _family, fontPackage: _package);")
    (UI/'lib/src/media_icons.dart').write_text('\n'.join(lines+['}', '']), 'utf8', newline='\n')
    exports = BASE/'cutouts'
    exports.mkdir(exist_ok=True)
    for name, src in icons.items():
        if '#fff' in src:
            icons[name] = transparent_svg(src)
            (exports/f'{name}.svg').write_text(icons[name], 'utf8', newline='\n')
    (BASE/'media-icons.js').write_text('// Generated by media_icons.py\nwindow.astraMedia = '+
        json.dumps(icons,indent=2)+';\n','utf8',newline='\n')


if __name__ == '__main__':
    main()
