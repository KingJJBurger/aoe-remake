"""Rebuild the Markdown evidence in isolation and check C and C++ layouts."""
import re
import runpy
import subprocess
import tempfile
from pathlib import Path
import disc

ROOT=disc.OUT
SIZES={
    'IsoDir':33,'Drs':64,'DrsTable':12,'DrsFile':12,'Slp':32,'Frame':32,
    'Edge':4,'Chunk':8,'WaveFmt':16,'Campaign':264,'Mission':520,'Scenario':20,
    'Cell':3,'Placement':23,'ScenarioPlayer':80,'DatHeader':12,'Color':36,'Sound':10,'Sample':19,
    'Graphic':77,'Surface':45,'EffectGroup':33,'Effect':11,'Civ':25,
    'ObjectPrefix':138,'ActionPrefix':45,'Task':59,'ClassValue':4,'Combat':52,
    'Cost':6,'Production':25,'TechCost':5,'Research':54,'VA32':4,
    'Prototype32':0x128,'Instance32':0x49,'World32':0x88,'Span32':12,
    'Sync32':32,'CommView32':0x107fc,'EdgePair':8,'EdgeRun':3,'Tile32':24,
    'PaletteEntry':4,'Research32':60,'ResearchState32':8,'ResearchList32':16,
    'Effect32':12,'EffectGroup32':44,
}
FIELDS={
    'ObjectPrefix':dict(hp=18,sight=20,op2=48,grid_index=67,capacity=70,count=137),
    'Prototype32':dict(category=0x14,hp=0x26,sight=0x28,op2=0x52,grid_index=0x66,
                       capacity=0x7c,speed=0xb8,work=0xe4,base=0x100,defense=0x104,
                       attacks=0x10c,interval=0x120,threshold=0x126),
    'Instance32':dict(cell=0x1c,hp=0x30,amount=0x44),
    'World32':dict(count=0x3c,players=0x40,seed=0x78,seconds=0x84),
    'CommView32':dict(index=0x10288,inhibit=0x10448,limit=0x10478,clock=0x10588,
                      mode=0x1060c,delay=0x10644,status=0x10788,first=0x107c6,turns=0x107d4),
    'Research':dict(minimum=23,host=25,duration=31,effect=33,length=52),
    'Research32':dict(minimum=12,flags=26,duration=30,effect=32,host=40),
    'ResearchState32':dict(state=4),'Task':dict(UNKNOWN21=21),'Graphic':dict(id=74),
    'ActionPrefix':dict(work=29,targets=33,tasks=43),'Frame':dict(w=16,x=24),
}

def layouts():
    source='#include <stddef.h>\n#include "layouts.h"\n'
    source+='#ifndef __cplusplus\n#define static_assert _Static_assert\n#endif\n'
    for name,n in SIZES.items():
        source+=f'static_assert(sizeof({name})=={n},"{name}");\n'
    for name,fields in FIELDS.items():
        for field,n in fields.items():
            source+=f'static_assert(offsetof({name},{field})=={n},"{name}.{field}");\n'
    for cc,lang,std in [('gcc','c','c11'),('g++','c++','c++17')]:
        subprocess.run([cc,'-x',lang,'-std='+std,'-Wall','-Werror','-I',str(ROOT),
                        '-fsyntax-only','-'],input=source,text=True,check=True)
    print(len(SIZES),'sizes and',sum(map(len,FIELDS.values())),'field offsets OK in C and C++')

def documents():
    for path in ROOT.glob('*.md'):
        text=path.read_text(encoding='utf8')
        assert '\0' not in text and text.count('```')%2==0,path
        for link in re.findall(r'\]\(([^)]+)\)',text):
            assert (ROOT/link).is_file(),(path,link)
        width=None
        for i,line in enumerate(text.splitlines(),1):
            if line.startswith('|'):
                width=width or line.count('|')
                assert line.count('|')==width and line.endswith('|'),(path,i,line)
            else:
                width=None

def regenerate():
    with tempfile.TemporaryDirectory() as tmp:
        disc.OUT=Path(tmp)
        try:
            disc.Disc().inventory()
            for script in ('formats','database','engine','display'):
                runpy.run_path(str(ROOT/(script+'.py')),run_name='__main__')
            found=list(disc.OUT.glob('*.md'))
            assert len(found)==39,len(found)
            for p in found:
                assert p.read_bytes()==(ROOT/p.name).read_bytes(),p.name
            print(len(found),'tables byte-identical')
        finally:
            disc.OUT=ROOT

if __name__=='__main__':
    layouts()
    documents()
    regenerate()
