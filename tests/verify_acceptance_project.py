"""Structural/mesh checks; live Bambu editing/export remains a manual acceptance gate."""
from pathlib import Path
import json
import zipfile
import xml.etree.ElementTree as ET
from collections import Counter
ROOT=Path(__file__).resolve().parents[1]
NS={'m':'http://schemas.microsoft.com/3dmanufacturing/core/2015/02'}
def main():
    folder=ROOT/'docs/acceptance'
    cases=json.loads((folder/'cases.json').read_text(encoding='utf-8'))
    assert len(cases['cases'])==8
    with zipfile.ZipFile(folder/'Arabic-3D-Text-Acceptance.3mf') as z:
        assert z.testzip() is None
        for name in z.namelist():assert not name.startswith('/') and '..' not in name.split('/')
        assert json.loads(z.read('Metadata/arabic_acceptance.json'))==cases
        model=ET.fromstring(z.read('3D/3dmodel.model'))
        config=ET.fromstring(z.read('Metadata/model_settings.config'))
        objects={node.attrib['id']:node for node in model.findall('m:resources/m:object',NS)}
        text_parts=config.findall('./object/part/text_info')
        assert [n.attrib['text'] for n in text_parts]==[c['text'] for c in cases['cases']]
        for part in config.findall('./object/part'):assert part.attrib['id'] in objects
        for ident,node in objects.items():
            mesh=node.find('m:mesh',NS)
            if mesh is None:continue
            vertices=[tuple(float(v.attrib[a]) for a in ('x','y','z')) for v in mesh.findall('m:vertices/m:vertex',NS)]
            triangles=[tuple(int(t.attrib[a]) for a in ('v1','v2','v3')) for t in mesh.findall('m:triangles/m:triangle',NS)]
            edges=Counter();winding=Counter();volume6=0.
            for tri in triangles:
                assert len(set(tri))==3 and all(0<=i<len(vertices) for i in tri)
                for a,b in zip(tri,(tri[1],tri[2],tri[0])):
                    edges[tuple(sorted((a,b)))]+=1;winding[(a,b)]+=1
                a,b,c=(vertices[i] for i in tri)
                volume6+=a[0]*(b[1]*c[2]-b[2]*c[1])+a[1]*(b[2]*c[0]-b[0]*c[2])+a[2]*(b[0]*c[1]-b[1]*c[0])
            assert edges and all(n==2 for n in edges.values()),f'Open/nonmanifold mesh {ident}'
            assert all(winding[(a,b)]==winding[(b,a)] for a,b in edges),f'Inconsistent winding {ident}'
            assert volume6>0,f'Nonpositive volume {ident}'
    print('PASS [acceptance] 8 logical editable text cases; reference meshes closed, oriented and positive-volume')
if __name__=='__main__':main()
