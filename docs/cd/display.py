"""Cross-check UI, palette and rendering data in the ISO."""
from disc import Disc, drs, get, table, string, sha
from engine import PE

def normalize(mask):
    for side,corners in [(128,9),(64,12),(32,6),(16,3)]:
        if mask & side:
            mask &= ~corners
    return mask

def report(d):
    ui=[]
    palettes=[]
    for t,k,p,a,b in drs(d['/GAME/DATA/INTERFAC.DRS']):
        if t!='bina':
            continue
        if b.startswith(b'background1_files'):
            off=0
            for line in b.splitlines(True):
                fields=line.decode('latin1').split()
                if fields:
                    ui.append((k,off,a+off,fields[0],' '.join(fields[1:])))
                off+=len(line)
        if b.startswith(b'JASC-PAL'):
            assert b.startswith(b'JASC-PAL\r\n0100\r\n256\r\n')
            off=21
            for i,line in enumerate(b[21:].splitlines(True)):
                palettes.append((k,i,off,a+off,*map(int,line.split())))
                off+=len(line)
            assert off==len(b) and i==255
        if k==50909:
            assert b==d['/GAME/DATA/SHADOW.COL']
    table('ui','4.1 · UI-Parameter','ID|Relativ|INTERFAC.DRS|Feld|Argumente',ui)
    table('paletten','4.2 · Farbwerte','ID|Index|Relativ|INTERFAC.DRS|R|G|B',palettes)
    b=d['/GAME/DATA/TILEEDGE.DAT']
    blocks=get(b,0,'17I')+(len(b),)
    canonical=[x for x in range(256) if normalize(x)==x]
    assert len(canonical)==47
    table('masken','4.6 · Nachbarschaftsmaske','Maske|Reduziert|Paar',
          [(hex(x),hex(normalize(x)),canonical.index(normalize(x))) for x in range(256)])
    edges=[]
    for i,base in enumerate(blocks[:-1]):
        entries=get(b,base,'94I')
        assert entries[1]==0 and entries[0]==base+376
        offsets=[(j,a) for j,a in enumerate(entries) if a]+[(94,blocks[i+1])]
        for (j,a),(_,end) in zip(offsets,offsets[1:]):
            assert end>a and (end-a)%3==0 and b[end-3:end]==b'\xff'*3
            edges.append((i,base,j//2,j%2,a,end,(end-a)//3-1))
    table('kanten','4.3 · TILEEDGE.DAT','Form|Basis|Paar|Teil|Anfang|Ende|Tripel ohne Abschluss',edges)
    g=PE(d['/GAME/EMPIRES.EXE'])
    assert get(g.b,g.va(0x54a4bc),'ff')==(1,0)
    assert get(g.b,g.va(0x54a4ec))==(0x3a83126f,)
    assert string(g.b[g.va(0x55f558):])=='scr6'
    jumps=[]
    for addr,n in [(0x416150,17),(0x547400,16),(0x547440,16),(0x547480,16),(0x5474c0,16)]:
        for i,v in enumerate(get(g.b,g.va(addr),f'{n}I')):
            jumps.append((hex(addr),i,g.va(addr)+4*i,hex(v),g.va(v)))
    table('spruenge','4.4 · Sprungtabellen','VA|Index|Datei|Ziel-VA|Ziel Datei',jumps)
    language=PE(d['/GAME/LANGUAGE.DLL'])
    texts=list(language.strings())
    table('sprache','4.5 · Textindex LANGUAGE.DLL','ID|Sprache|Längenwort|UTF-16-Einheiten|SHA-256 Nutzbytes',
          [(i,lang,p,n,sha(language.b[p+2:p+2+n*2])) for i,lang,p,n,_ in texts])
    print(len(edges),'edge lists',len(ui),'UI rows',len(palettes),'palette rows',len(texts),'texts')

if __name__=='__main__':
    report(Disc())
