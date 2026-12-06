"""Developer-only generator for the committed editable 3MF acceptance fixture.

Reference meshes use HarfBuzz shaping (including marks) and Unicode BiDi levels,
independently of the add-on shaper. End users do not need these Python packages.
"""
from pathlib import Path
from itertools import groupby
import hashlib
import json
import zipfile
import xml.etree.ElementTree as ET
import numpy as np
import trimesh
import uharfbuzz as hb
from fontTools.ttLib import TTFont
from fontTools.pens.basePen import BasePen
from shapely.geometry import Polygon
from shapely import affinity
from bidi import algorithm as bidi

ROOT = Path(__file__).resolve().parents[1]
OUT = ROOT / 'docs' / 'acceptance'
FONT_PATH = Path('C:/Windows/Fonts/segoeui.ttf')
NS = 'http://schemas.microsoft.com/3dmanufacturing/core/2015/02'
ET.register_namespace('', NS)
CASES = [
    {'id': 'joining', 'text': 'سهيل — الطباعة ثلاثية الأبعاد', 'check': 'Joined letters stay joined after editing and reopening.'},
    {'id': 'lam-alef', 'text': 'لا لأ لإ لآ — بلا أخطاء', 'check': 'All four lam-alef forms survive insert, delete, undo and redo.'},
    {'id': 'diacritics', 'text': 'العَرَبِيَّةُ — سُهَيْل', 'check': 'Marks remain in editable text. Inspect mark placement; report any missing marks in regenerated geometry.'},
    {'id': 'mixed-label', 'text': 'PLA 1: الطباعة 0.20 mm (-5)', 'check': 'PLA 1, decimal, units, parentheses and sign keep their order.'},
    {'id': 'multiline', 'text': 'السطر الأول\nالسطر الثاني\nPLA 2 / PETG', 'check': 'Line order, spacing, alignment and text height remain stable.'},
    {'id': 'filename', 'text': 'ملف model_v1.2.3mf جاهز', 'check': 'The filename stays contiguous and unchanged.'},
    {'id': 'numbers', 'text': '123.45 / ١٢٣٫٤٥ / 100%', 'check': 'Both digit systems, separators and percent signs remain readable.'},
    {'id': 'brackets', 'text': 'المادة (PETG 2) [0.4 mm]', 'check': 'Brackets pair correctly and enclose their intended labels.'},
]

class OutlinePen(BasePen):
    def __init__(self, glyphs):
        super().__init__(glyphs); self.contours = []; self.points = []
    def _moveTo(self, point): self.points = [point]
    def _lineTo(self, point): self.points.append(point)
    def _qCurveToOne(self, control, end):
        start = self._getCurrentPoint()
        for t in np.linspace(0, 1, 13)[1:]:
            self.points.append(tuple((1-t)**2*start[i]+2*(1-t)*t*control[i]+t*t*end[i] for i in (0,1)))
    def _curveToOne(self, c1, c2, end):
        start = self._getCurrentPoint()
        for t in np.linspace(0, 1, 17)[1:]:
            self.points.append(tuple((1-t)**3*start[i]+3*(1-t)**2*t*c1[i]+3*(1-t)*t*t*c2[i]+t**3*end[i] for i in (0,1)))
    def _closePath(self):
        if len(self.points) >= 3: self.contours.append(self.points)
        self.points = []
    def _endPath(self): self._closePath()

def visual_runs(text):
    storage = bidi.get_empty_storage()
    storage['base_level'] = bidi.get_base_level(text)
    storage['base_dir'] = 'R' if storage['base_level'] else 'L'
    bidi.get_embedding_levels(text, storage)
    bidi.explicit_embed_and_overrides(storage)
    bidi.resolve_weak_types(storage)
    bidi.resolve_neutral_types(storage, False)
    bidi.resolve_implicit_levels(storage, False)
    logical = []
    for index, (level, chars) in enumerate(groupby(storage['chars'], key=lambda c: c['level'])):
        chars = list(chars)
        logical.append((''.join(c['ch'] for c in chars), level))
        for c in chars: c['run_id'] = index
    bidi.reorder_resolved_levels(storage, False)
    order = [rid for rid, _ in groupby(c['run_id'] for c in storage['chars'])]
    return [logical[i] for i in order]

def make_text_mesh(text, tt, hb_font, glyphs):
    pieces = []; scale = 4.5 / tt['head'].unitsPerEm
    glyph_order = tt.getGlyphOrder()
    for row, line in enumerate(text.splitlines()):
        x = 0
        for run, level in visual_runs(line):
            buf = hb.Buffer(); buf.add_str(run); buf.guess_segment_properties()
            buf.direction = 'rtl' if level % 2 else 'ltr'
            hb.shape(hb_font, buf)
            for info, pos in zip(buf.glyph_infos, buf.glyph_positions):
                if info.codepoint == 0: raise ValueError(f'Font missing a glyph in {text!r}')
                pen = OutlinePen(glyphs); glyphs[glyph_order[info.codepoint]].draw(pen)
                shape = Polygon()
                for contour in pen.contours:
                    polygon = Polygon(contour).buffer(0)
                    if not polygon.is_empty: shape = shape.symmetric_difference(polygon)
                shape = affinity.scale(shape, xfact=scale, yfact=scale, origin=(0,0))
                shape = affinity.translate(shape, xoff=(x+pos.x_offset)*scale, yoff=pos.y_offset*scale-row*5.5)
                polygons = [shape] if shape.geom_type == 'Polygon' else getattr(shape, 'geoms', [])
                for polygon in polygons:
                    if polygon.area > 1e-8:
                        mesh = trimesh.creation.extrude_polygon(polygon, 0.8, engine='earcut')
                        pieces.append(mesh)
                x += pos.x_advance
    mesh = trimesh.util.concatenate(pieces)
    if not mesh.is_watertight: raise ValueError('Reference text mesh is not watertight')
    extent = mesh.extents[0]
    if extent > 138: mesh.apply_scale([138/extent,138/extent,1])
    center = (mesh.bounds[0]+mesh.bounds[1])/2
    mesh.apply_translation([-center[0],-center[1],1.8-mesh.bounds[0][2]])
    return mesh

def add_mesh(resources, ident, name, mesh):
    obj = ET.SubElement(resources, f'{{{NS}}}object', {'id':str(ident),'type':'model','name':name})
    node = ET.SubElement(obj,f'{{{NS}}}mesh')
    vertices=ET.SubElement(node,f'{{{NS}}}vertices');triangles=ET.SubElement(node,f'{{{NS}}}triangles')
    for vertex in mesh.vertices:
        ET.SubElement(vertices,f'{{{NS}}}vertex',dict(zip(('x','y','z'),(f'{v:.7f}' for v in vertex))))
    for face in mesh.faces:
        ET.SubElement(triangles,f'{{{NS}}}triangle',dict(zip(('v1','v2','v3'),(str(int(v)) for v in face))))

def main():
    OUT.mkdir(parents=True,exist_ok=True)
    font_data=FONT_PATH.read_bytes();tt=TTFont(FONT_PATH);glyphs=tt.getGlyphSet()
    face=hb.Face(font_data);font=hb.Font(face);font.scale=(face.upem,face.upem)
    model=ET.Element(f'{{{NS}}}model',{'unit':'millimeter','{http://www.w3.org/XML/1998/namespace}lang':'en-US'})
    ET.SubElement(model,f'{{{NS}}}metadata',{'name':'Application'}).text='BambuStudio-02.09.02.63'
    resources=ET.SubElement(model,f'{{{NS}}}resources')
    assembly=ET.SubElement(resources,f'{{{NS}}}object',{'id':'1','type':'model','name':'Arabic 3D Text Acceptance'})
    components=ET.SubElement(assembly,f'{{{NS}}}components')
    base=trimesh.creation.box((150,156,2));base.apply_translation([85,88,1])
    add_mesh(resources,2,'Acceptance base',base)
    ET.SubElement(components,f'{{{NS}}}component',{'objectid':'2'})
    config=ET.Element('config'); obj=ET.SubElement(config,'object',{'id':'1'})
    ET.SubElement(obj,'metadata',{'key':'name','value':'Arabic 3D Text Acceptance'})
    part=ET.SubElement(obj,'part',{'id':'2','subtype':'normal_part'})
    ET.SubElement(part,'metadata',{'key':'name','value':'Acceptance base'})
    for i, case in enumerate(CASES):
        ident=i+3; mesh=make_text_mesh(case['text'],tt,font,glyphs)
        mesh.apply_translation([85,151-i*18,0])
        add_mesh(resources,ident,case['id'],mesh)
        ET.SubElement(components,f'{{{NS}}}component',{'objectid':str(ident)})
        part=ET.SubElement(obj,'part',{'id':str(ident),'subtype':'normal_part'})
        ET.SubElement(part,'metadata',{'key':'name','value':case['id']})
        ET.SubElement(part,'metadata',{'key':'extruder','value':'1'})
        # Native Bambu text_info schema from the pinned source: logical editable text,
        # independent reference mesh. No add-on DLL or font binary is embedded.
        ET.SubElement(part,'text_info',{'text':case['text'],'font_name':'Segoe UI','font_version':'2.3',
            'style_name':'Arabic acceptance','font_index':'0','font_size':'4.5','thickness':'0.8','embeded_depth':'0.2',
            'rotate_angle':'0','text_gap':'0','bold':'0','italic':'0','boldness':'0','skew':'0',
            'surface_type':'0','hit_mesh':'0','hit_position':f'85 {151-i*18} 2','hit_normal':'0 0 1'})
    build=ET.SubElement(model,f'{{{NS}}}build');ET.SubElement(build,f'{{{NS}}}item',{'objectid':'1'})
    manifest={'schema_version':1,'reference':'HarfBuzz + Unicode BiDi; independent of the add-on',
        'upstream_commit':'0fb12db2029d38b100d9498c2af309c347a40946',
        'font':'Segoe UI','font_sha256':hashlib.sha256(font_data).hexdigest(),'cases':CASES}
    cases=json.dumps(manifest,ensure_ascii=False,indent=2)+'\n'
    (OUT/'cases.json').write_text(cases,encoding='utf-8')
    members={
        '[Content_Types].xml': '<?xml version="1.0"?><Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types"><Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/><Default Extension="model" ContentType="application/vnd.ms-package.3dmanufacturing-3dmodel+xml"/><Default Extension="config" ContentType="application/xml"/><Default Extension="json" ContentType="application/json"/></Types>',
        '_rels/.rels': '<?xml version="1.0"?><Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Target="/3D/3dmodel.model" Id="rel0" Type="http://schemas.microsoft.com/3dmanufacturing/2013/01/3dmodel"/></Relationships>',
        '3D/3dmodel.model':ET.tostring(model,encoding='utf-8',xml_declaration=True),
        'Metadata/model_settings.config':ET.tostring(config,encoding='utf-8',xml_declaration=True),
        'Metadata/arabic_acceptance.json':cases,
    }
    with zipfile.ZipFile(OUT/'Arabic-3D-Text-Acceptance.3mf','w',zipfile.ZIP_DEFLATED) as z:
        for name, content in members.items():
            info=zipfile.ZipInfo(name,(2026,12,6,0,0,0));info.compress_type=zipfile.ZIP_DEFLATED
            z.writestr(info,content)
    print('Generated editable Arabic 3D text acceptance fixture:',OUT)

if __name__=='__main__':main()
