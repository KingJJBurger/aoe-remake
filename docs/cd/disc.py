"""Reproduce the inventory from the local disc. Python 3, no dependencies."""
from pathlib import Path
import struct
import hashlib
import re
import zlib
from collections import Counter

OUT = Path(__file__).resolve().parent
SRC = OUT.parents[1] / 'AOE'
if not __debug__:
    raise RuntimeError("Prüfungen erfordern Python ohne -O")

def get(data, pos, fmt='I'):
    return struct.unpack_from('<'+fmt,data,pos)

def string(data):
    return data.split(b'\0')[0].decode('latin1')

def sha(data):
    return hashlib.sha256(data).hexdigest()

def table(filename, title, labels, rows, intro=''):
    def line(row):
        return '| '+' | '.join(str(x).replace('|','&#124;').replace('\n',' ') for x in row)+' |\n'
    with (OUT/(filename+'.md')).open('w', encoding='utf8') as f:
        f.write('# '+title+'\n\n'+(intro+'\n\n' if intro else ''))
        f.write(line(labels.split('|'))+line(['---']*len(labels.split('|'))))
        for row in rows:
            f.write(line(row))

def inflate(data):
    d=zlib.decompressobj(-15)
    out=d.decompress(data)+d.flush()
    assert d.eof and not d.unused_data and not d.unconsumed_tail
    return out

class Disc:
    def __init__(self):
        b=self.iso=(SRC/'AOE.iso').read_bytes()
        assert b[32768:32775]==b'\1CD001\1' and b[34816:34823]==b'\xffCD001\1'
        assert get(b,32848)[0]*2048==len(b) and get(b,32896,'H')==(2048,)
        self.idx={}
        def visit(p,path):
            l,n=get(b,p+2,'I4xI')
            assert (l,n)==struct.unpack_from('>I4xI',b,p+6)
            a=l*2048
            directory=bool(b[p+25]&2)
            assert a+n<=len(b) and path not in self.idx and not b[p+25]&128
            self.idx[path]=(a,n,p,directory)
            if directory:
                q=a
                while q<a+n:
                    if not b[q]:
                        q+=2048-q%2048
                        continue
                    name=b[q+33:q+33+b[q+32]]
                    if name not in (b'\0',b'\1'):
                        visit(q,path+'/'+name.decode('ascii').removesuffix(';1'))
                    q+=b[q]
        visit(32924,'')
    def __getitem__(self,k):
        a,n,_,_=self.idx[k]
        return self.iso[a:a+n]
    def inventory(self):
        tracks=(SRC/'AOE.cue').read_bytes()
        entries=re.findall(rb'INDEX (\d+) (\d+):(\d+):(\d+)',tracks)
        starts=[(int(m)*60+int(s))*75+int(f) for i,m,s,f in entries]
        with (SRC/'AOE.bin').open('rb') as raw:
            for i in range(len(self.iso)//2048):
                sector=raw.read(2352)
                assert sector[15]==1 and sector[16:2064]==self.iso[i*2048:(i+1)*2048],i
            end=raw.seek(0,2)
            assert end%2352==0
            raw.seek(0)
            h=hashlib.sha256()
            while chunk:=raw.read(1048576):
                h.update(chunk)
        table('medium','1.1 · Lokale Quellen','Datei|Bytes|SHA-256',[
            ('AOE.bin',end,h.hexdigest()),('AOE.cue',len(tracks),sha(tracks)),('AOE.iso',len(self.iso),sha(self.iso))],
            f'Alle {len(self.iso)//2048} ISO-Blöcke stimmen mit BIN ab Sektor 0, jeweils +16 bis +2063, überein.')
        table('spuren','1.2 · CUE-Indizes','Track|Index|Sektor|BIN-Offset|Ende exklusiv',
              [(i//2+1 if i%2==0 else i//2+2,entries[i][0].decode(),s,s*2352,starts[i+1]*2352 if i+1<len(starts) else end) for i,s in enumerate(starts)])
        rows=[]
        types=Counter()
        for path,(a,n,p,d) in sorted(self.idx.items()):
            ext='Ordner' if d else (Path(path).suffix.upper() or 'ohne Suffix')
            types[ext]+=1
            rows.append((path or '/',ext,p,a//2048,a,n,sha(self[path])))
        table('inventar','1.3 · Vollständiger ISO-Baum','Pfad|Typ|Record ISO|LBA|ISO-Offset|Bytes|SHA-256',rows)
        table('typen','1.4 · Typen nach Dateinamen','Suffix|Anzahl',sorted(types.items()))
        print(types)

def drs(b):
    count,first=get(b,56,'II')
    assert b[40:49]==b'1.00tribe'
    cursor=64+12*count
    for i in range(count):
        tag,p,n=get(b,64+i*12,'4sII')
        assert p==cursor
        for j in range(n):
            key,a,size=get(b,cursor,'III')
            assert a==first and a+size<=len(b)
            yield tag[::-1].strip().decode(),key,cursor,a,b[a:a+size]
            cursor+=12
            first+=size
    assert cursor==get(b,60)[0] and first==len(b)

if __name__=='__main__':
    Disc().inventory()
