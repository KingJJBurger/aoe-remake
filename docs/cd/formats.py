from disc import Disc, get, string, inflate, sha, table, drs, Counter

import re

def mapinfo(r):
    hits=[]
    for match in re.finditer(rb'(?=([\x20-\xff]\0\0\0)\1)',r):
        a=match.start()
        n=r[a]
        end=a+8+3*n*n
        if r[end:end+4]!=b'\t\0\0\0':
            continue
        p=end+132
        counts=[]
        for i in range(9):
            if p+4>len(r):
                break
            c=get(r,p)[0]
            counts.append(c)
            p+=4+c*23
        if len(counts)==9 and r[p:p+4]==b'\t\0\0\0':
            hits.append((a,n,end,','.join(map(str,counts)),p))
    assert len(hits)==1,hits
    return hits[0]

def scenario(b):
    h,u,v,l=get(b,4,'4I')
    assert b[:4]==b'1.11' and h==20+l
    r=inflate(b[8+h:])
    return (h+8,u,v,l,*get(b,20+l,'II'),len(r),*mapinfo(r),sha(r)),r

def scenarios(d):
    rows=[]
    for path in d.idx:
        if path.endswith('.SCN'):
            b=d[path]
            rows.append((path,'–',0,len(b),*scenario(b)[0]))
        if path.endswith('.CPN'):
            b=d[path]
            n=get(b,260)[0]
            assert b[:4]==b'1.00'
            pos=264+n*520
            for i in range(n):
                p=264+i*520
                size,a=get(b,p,'II')
                assert a==pos
                rows.append((path,string(b[p+263:p+518]),a,size,*scenario(b[a:a+size])[0]))
                pos+=size
            assert pos==len(b)
    table('szenarien','1.5 · SCN und CPN','Quelle|Name in CPN|SCN-Basis|Länge|Stream relativ|U8|U12|Textbytes|U20+L|U24+L|Entpackt|Karte|N|Rasterende|9 Anzahlen|Rest ab|SHA-256 entpackt',rows)
    print(len(rows),'SCN')

def wave(b):
    assert b[:4]==b'RIFF' and b[8:12]==b'WAVE'
    p=12
    end=get(b,4)[0]+8
    chunks=[]
    fmt=None
    while p+8<=end:
        tag,n=get(b,p,'4sI')
        if p+8+n>min(len(b),end):
            chunks.append('UNKNOWN@%d+%d'%(p,len(b)-p))
            break
        chunks.append('%s@%d+%d'%(tag.decode('latin1'),p,n))
        if tag==b'fmt ':
            fmt=get(b,p+8,'HHIIHH')
        assert p+8+n<=len(b)
        p+=8+n+(n%2)
    return (*fmt,', '.join(chunks),end,len(b)-end,p-end)

def slp(b,stats):
    n=get(b,4)[0]
    assert b[:4]==b'2.0N'
    for i in range(n):
        info=get(b,32+32*i,'4I4i')
        cmds,edges,_,_,w,h,_,_=info
        assert w>0 and h>0
        for y in range(h):
            left,right=get(b,edges+4*y,'HH')
            if left==0x8000 or right==0x8000:
                stats['leer']+=1
                continue
            x=left
            p=get(b,cmds+4*y)[0]
            start=p
            while True:
                c=b[p]
                p+=1
                k=c&15
                if k==15:
                    stats['Ende']+=1
                    break
                if c&3 in (0,1):
                    k=c&3
                    m=c>>2
                elif k in (2,3):
                    m=((c&240)<<4)+b[p]
                    p+=1
                elif k==14:
                    raise ValueError(('UNKNOWN',p-1,c))
                else:
                    m=c>>4
                    if not m:
                        m=b[p]
                        p+=1
                x+=m
                p+=m if k in (0,2,6) else int(k in (7,10))
                stats[hex(k)]+=1
            assert x+right==w,(i,y,x,right,w,start,p)
        yield (i,*info)

def assets(d):
    rows,wavs,frames,stats=[],[],[],Counter()
    for path in d.idx:
        if path.endswith('.WAV'):
            wavs.append((path,*wave(d[path])))
        if not path.endswith('.DRS'):
            continue
        for tag,key,p,a,b in drs(d[path]):
            name=path.split('/')[-1]+'#'+str(key)
            kind=tag
            if tag=='wav':
                wavs.append((name,*wave(b)))
            if tag=='slp':
                frames.extend((name,*info) for info in slp(b,stats))
            if tag=='bina':
                if b.startswith(b'JASC-PAL'):
                    lines=b.splitlines()
                    assert int(lines[2])==len(lines)-3==256
                    for line in lines[3:]:
                        assert len(line.split())==3 and all(0<=int(x)<=255 for x in line.split())
                    kind='JASC-PAL'
                elif b.startswith(b'BM'):
                    kind='BMP'
                elif b.startswith(b'background1_files'):
                    kind='UI'
                elif b==d['/GAME/DATA/TILEEDGE.DAT']:
                    kind='TILEEDGE.DAT'
                elif all(x.strip().isdigit() for x in b.splitlines()):
                    kind='Zahlen × '+str(len(b.splitlines()))
                else:
                    kind='UNKNOWN'
            rows.append((name,p,tag,kind,a,len(b),sha(b)))
    table('archive','1.6 · DRS-Einträge','Archiv#ID|Record|Tag|Befund|Offset|Bytes|SHA-256',rows)
    table('frames','1.7 · SLP-Frames','Archiv#ID|Index|Cmd|Rand|U8|U12|Breite|Höhe|X|Y',frames)
    table('audio','1.8 · WAVE','Quelle|Format|Kanäle|Hz|Byte/s|Block|Bits|Chunks @Header+Nutzgröße|RIFF-Ende|Rest|Cursor−Ende',wavs)
    table('opcodes','1.9 · Zeilenprüfung','Gruppe|Anzahl',sorted(stats.items()))
    print(len(rows),'DRS',len(wavs),'WAVE',len(frames),'frames',stats)

if __name__=='__main__':
    d=Disc()
    scenarios(d)
    assets(d)
