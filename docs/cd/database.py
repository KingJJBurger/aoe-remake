"""Sequential VER 3.7 reader. Offsets refer to uncompressed bytes."""
from disc import Disc, get, string, inflate, sha, table, Counter

def join(xs):
    return ', '.join(map(str,xs)) or '–'

def pairs(xs):
    return join('/'.join(map(str,row)) for row in xs)

def front(b):
    assert b[:8]==b'VER 3.7\0'
    m,n=get(b,8,'HH')
    assert (m,n)==(11,23)
    table('matrix','2.1 · Terrainmatrix','Zeile|Offset|Werte in Terrainreihenfolge',
          [(i,56+4*n*i,join(get(b,56+4*n*i,'23f'))) for i in range(m)])
    p=56+4*n*m
    colors=get(b,p,'H')[0]
    p+=2
    table('farben','2.2 · Farbtabellen','Offset|Dateiname|ID|U32|U34|U35',
          [(a,string(b[a:a+30]),*get(b,a+30,'hhBB')) for a in range(p,p+36*colors,36)])
    p+=36*colors
    count=get(b,p,'H')[0]
    p+=2
    sounds=[]
    for i in range(count):
        j,u,num,v=get(b,p,'HhHI')
        assert i==j
        head=p
        p+=10
        for _ in range(num):
            sounds.append((i,head,u,v,p,string(b[p:p+13]),*get(b,p+13,'ih')))
            p+=19
        if not num:
            sounds.append((i,head,u,v,'–','–','–','–'))
    table('tonindex','2.3 · Tonverweise','Gruppe|Kopf|U2|U6|Eintrag|Name|DRS-ID|U17',sounds)
    count=get(b,p,'H')[0]
    p+=2
    slots=get(b,p,f'{count}I')
    p+=4*count
    graphics=[]
    for i,s in enumerate(slots):
        if not s:
            continue
        nd,sound,flag,nf,angles=get(b,p+52,'HhBHH')
        assert get(b,p+74,'H')[0]==i
        end=p+77+nd*16+bool(flag)*angles*12
        graphics.append((i,p,end,string(b[p:p+21]),string(b[p+21:p+34]),get(b,p+34,'i')[0],
                         nd,sound,flag,nf,angles,*get(b,p+61,'3f')))
        p=end
    table('grafiken','2.4 · Grafikindex','ID|Start|Ende|Name|Datei|SLP|Zusätze|Ton|Flag|Frames?|Richtungen?|F61|F65|F69',graphics)
    assert p==91672
    table('geometrie','2.5 · Geometriedaten','i|Offset|A|B|C',
          [(i,91696+i*6,*get(b,91696+i*6,'3h')) for i in range(19)])
    assert get(b,127912,'HH')==(n,7)
    for name,title,start,count,size in [('terrain','2.6 · Terrain',91812,n,408),('grenzen','2.7 · Grenztypen',106308,7,1440)]:
        table(name,title,'ID|Offset|U0|Name|Datei|SLP|U32|U36|Bytes 40–44',
              [(i,q,get(b,q,'H')[0],string(b[q+2:q+15]),string(b[q+15:q+28]),*get(b,q+28,'3i'),join(b[q+40:q+45]))
               for i in range(count) for q in [start+i*size]])
    count=get(b,127976)[0]
    rows=[]
    p=127984+count*72
    for i in range(count):
        h=127984+72*i
        assert b[h+4:h+40]==b[p:p+36]
        key=get(b,h)[0]
        rows.append((key,h,p,'Kopf',join(get(b,p,'9i'))))
        p+=36
        for j,size in enumerate((44,24,44,0)):
            assert b[p:p+8]==b[h+40+j*8:h+48+j*8]
            num=get(b,p)[0]
            assert size or num==0
            p+=8
            for _ in range(num):
                rows.append((key,h,p,j,join(get(b,p,f'{size//4}i'))))
                p+=size
    table('karten','2.8 · Kartenvorlagen','ID|Index|Offset|Gruppe|Rohwörter',rows)
    assert p==134860
    return p

def effects(b,p):
    count=get(b,p)[0]
    p+=4
    rows=[]
    groups=[]
    for i in range(count):
        name=string(b[p:p+31])
        n=get(b,p+31,'H')[0]
        a=p
        p+=33
        ops=[]
        if not n:
            rows.append((i,name,a,'–','–','–','–','–','–'))
        for _ in range(n):
            op=get(b,p,'Bhhhf')
            rows.append((i,name,a,p,*op))
            ops.append(op)
            p+=11
        groups.append(ops)
    table('effekte','2.9 · Effektgruppen','ID|Name|Kopf|Offset|Op|A|B|C|D',rows)
    assert p==147272
    return groups,p

def units(b,p,groups):
    civs,rows,tasks,extras=[],[],[],[]
    fields=[]
    count=get(b,p,'H')[0]
    p+=2
    for civ in range(count):
        start=p
        name=string(b[p+1:p+21])
        nr,effect=get(b,p+21,'Hh')
        values=get(b,p+25,f'{nr}f')
        p+=25+nr*4
        style,ns=get(b,p,'BH')
        slots=get(b,p+3,f'{ns}I')
        p+=3+4*ns
        blocked=[int(d) for op,a,bb,c,d in groups[effect] if op==102] if effect>=0 else []
        civs.append((civ,name,start,effect,style,sum(map(bool,slots)),join(values),join(blocked)))
        for i,s in enumerate(slots):
            if not s:
                continue
            t,l,j,lang,lang2,cls=get(b,p,'BHH3h')
            assert i==j and t in (10,20,25,30,40,60,70,80,90),(i,p,t,j)
            u=p+144+5*b[p+137]
            fields.append((civ,i,p,*get(b,p+11,'3h'),b[p+24],*get(b,p+25,'3f'),
                           b[p+48],get(b,p+67,'h')[0],get(b,p+70,'h')[0],
                           pairs(get(b,p+116+7*j,'hiB') for j in range(3)),
                           pairs(get(b,p+138+5*j,'hhB') for j in range(b[p+137]))))
            obj=string(b[u:u+l])
            e=u+l
            assert b[e-1]==0 and get(b,e,'H')[0]==i
            hp,los=get(b,p+18,'hf')
            speed=attack=armor=cost=duration=host=k=q=base=distance=reload=blast=proj=work=drop='–'
            if t in (10,90):
                end=e+2
            else:
                speed=get(b,e+2,'f')[0]
                end=e+6
            if 30<=t<=80:
                end=e+23
            if 40<=t<=80:
                work=get(b,e+29,'f')[0]
                drop=join(get(b,e+33,'hh'))
                nt=get(b,e+43,'H')[0]
                end=e+45
                for z in range(nt):
                    tasks.append((civ,i,z,end,*get(b,end,'hhB8h'),*get(b,end+21,'3f')))
                    end+=59
            if t in (60,70,80):
                k=end
                base=b[k]
                end+=1
                lists=[]
                for _ in range(2):
                    num=get(b,end,'H')[0]
                    end+=2
                    lists.append(pairs(get(b,end+4*z,'hh') for z in range(num)))
                    end+=4*num
                attack,armor=lists
                distance,blast,reload,proj=get(b,end+2,'fffh')
                extras.append((civ,i,k,end,*get(b,end+40,'hhff')))
                end+=52
                if t==60:
                    end+=9
                else:
                    q=end
                    cost=pairs(get(b,q+6*z,'3h') for z in range(3))
                    duration,host=get(b,q+18,'hh')
                    end+=25 if t==70 else 41
            rows.append((civ,i,t,obj,p,e,k,q,end,lang,lang2,cls,hp,los,speed,base,attack,armor,
                         distance,blast,reload,proj,cost,duration,host,work,drop))
            p=end
    table('voelker','2.10 · Zivilisationen','ID|Name|Offset|Effekt|Stil?|Belegt|56 Ressourcenfelder|Op 102 · D',civs)
    table('objekte','2.11 · Alle belegten Objektplätze',
          'Ziv|ID|Typ|Name|P|E|K|Q|Ende|Text|Text 2|Klasse|HP|Sicht|Tempo|Basis|Angriff|Rüstung|Reichweite|Radius?|Intervall|Projektil|Kosten|Dauer|Ort|Arbeit?|Ziele?',rows,
          'Rohwerte vor Effekten. Klassen als Klasse/Wert, Kosten als Ressource/Betrag/Flag. P, E, K und Q sind DAT-Offsets gemäß [Schema](datenmodell.md).')
    table('aktionen','2.12 · Aktionssätze','Ziv|ID|Nr.|Offset|U0|U2|U4|U5|U7|U9|U11|U13|U15|U17|U19|F21|F25|F29',tasks)
    table('kampf','2.13 · Zweiter Wertesatz','Ziv|ID|K|R|R+40|R+42|R+44|R+48',extras)
    table('basis','2.16 · Weitere Objektfelder','Ziv|ID|P|Ref11|Ref13|Ref15|U24|F25|F29|F33|Op2 bei 48|Raster 67|Kapazität 70|Tripel ab 116|Einträge ab 138',fields,
          'Alle Feldnummern ab P dezimal. Tripel ab 116 als int16/int32/uint8, ab 138 als int16/int16/uint8. '
          'Die mittleren 32 Bit ab 116 sind als Rohwort ausgegeben. [Serialisierung](engine.md).')
    assert p==955671
    print(len(rows),'objects',len(tasks),'actions',Counter(row[2] for row in rows))
    return p,civs

def tech(b,p,civs,groups):
    requirements=[]
    n=get(b,p,'H')[0]
    p+=2
    rows=[]
    for i in range(n):
        v=get(b,p,'4h'+3*'hhB'+'8hbiiiH')
        l=v[-1]
        name=string(b[p+54:p+54+l])
        assert all(-1<=x<n for x in v[:4])
        requirements.append((v[:4],v[13]))
        rows.append((i,p,name,join(v[:4]),pairs(v[a:a+3] for a in (4,7,10)),*v[13:-1]))
        p+=54+l
    table('technologien','2.14 · Forschung','ID|Offset|Name|Vorgänger|Kosten|Min|Ort|Text|Text 2|Dauer|Effekt|U35|Icon?|U39|U40|U44|U48',rows)
    assert p==len(b)
    print(n,'research',p,'EOF')
    result=[]
    for civ,name,start,effect,*_ in civs:
        ops=groups[effect] if effect>=0 else []
        direct={int(d) for op,a,bb,c,d in ops if op==102}
        assert all(0<=i<n for i in direct)
        unavailable=direct.copy()
        while True:
            new={i for i,(parents,minimum) in enumerate(requirements)
                 if sum(v>=0 and v not in unavailable for v in parents)<minimum}
            if new<=unavailable:
                break
            unavailable.update(new)
        result.append((civ,name,start+23,effect,join(sorted(direct)),join(sorted(unavailable-direct))))
    table('sperren','2.15 · Abhängigkeiten nach Zivilisation',
          'Ziv|Name|DAT-Verweis|Effekt|Direkt durch Op 102|Zusätzlich unter Mindestzahl',result,
          'Statische Folgerung für anfänglich unvollständige Forschung ohne externe Freigaben. '
          'Wiederholt werden Vorgängerslots gezählt, deren ID nicht gesperrt ist. '
          'Die letzte Spalte kennzeichnet nur eine unerfüllbare Mindestzahl, keinen Schreibzugriff auf den Status. '
          'Siehe [Forschung](technologien.md) und [Codepfade](engine.md).')

if __name__=='__main__':
    b=inflate(Disc()['/GAME/DATA/EMPIRES.DAT'])
    print(sha(b))
    groups,p=effects(b,front(b))
    p,civs=units(b,p,groups)
    tech(b,p,civs,groups)
