"""Static PE32 evidence, only /GAME files from the ISO."""
from disc import Disc, get, string, table, sha, Counter
import re

class PE:
    def __init__(self,b):
        self.b=b
        self.pe=p=get(b,60)[0]
        assert b[:2]==b'MZ' and b[p:p+4]==b'PE\0\0'
        arch,n,stamp,_,_,size=get(b,p+4,'HHIIIH')
        assert arch==332 and get(b,p+24,'H')[0]==267
        self.entry,self.base=get(b,p+40,'I8xI')
        self.sec=[]
        for i in range(n):
            pos=p+24+size+40*i
            name,v,r,l,a=get(b,pos,'8s4I')
            self.sec.append((string(name),v,r,l,a,pos))
    def off(self,rva):
        for _,_,r,l,a,_ in self.sec:
            if r<=rva<r+l:
                return a+rva-r
        raise ValueError(hex(rva))
    def va(self,address):
        return self.off(address-self.base)
    def cstring(self,rva):
        p=self.off(rva)
        return self.b[p:self.b.index(0,p)].decode('latin1')
    def directory(self,i):
        return get(self.b,self.pe+120+8*i)[0]
    def imports(self):
        if not self.directory(1):
            return
        p=self.off(self.directory(1))
        while True:
            orig,_,_,name,ptr=get(self.b,p,'5I')
            if not name:
                break
            dll=self.cstring(name)
            a=self.off(orig or ptr)
            while item:=get(self.b,a)[0]:
                yield (dll,hex(self.base+ptr),self.off(ptr),
                       '#'+str(item&65535) if item>>31 else self.cstring(item+2))
                a+=4
                ptr+=4
            p+=20
    def exports(self):
        if not self.directory(0):
            return
        base,_,n,functions,names,ordinals=get(self.b,self.off(self.directory(0))+16,'6I')
        for i in range(n):
            key=get(self.b,self.off(ordinals)+2*i,'H')[0]
            rva=get(self.b,self.off(functions)+4*key)[0]
            yield (key+base,self.cstring(get(self.b,self.off(names)+4*i)[0]),hex(self.base+rva),self.off(rva))
    def resources(self):
        root=self.off(self.directory(2))
        def walk(p,path):
            for i in range(sum(get(self.b,p+12,'HH'))):
                name,a=get(self.b,p+16+i*8,'II')
                if a>>31:
                    yield from walk(root+(a&0x7fffffff),path+(name,))
                else:
                    rva,n=get(self.b,root+a,'II')
                    yield path+(name,),self.off(rva),n
        yield from walk(root,())
    def strings(self):
        for (t,block,lang),p,n in self.resources():
            if t!=6:
                continue
            end=p+n
            for i in range(16):
                l=get(self.b,p,'H')[0]
                if l:
                    yield ((block-1)*16+i,lang,p,l,self.b[p+2:p+2+l*2].decode('utf-16le'))
                p+=2+l*2
            assert p==end

def scripts(d):
    ai=[]
    per=[]
    counts=Counter()
    for path in sorted(d.idx):
        if not path.endswith(('.AI','.PER')):
            continue
        p=0
        for line,raw in enumerate(d[path].splitlines(True),1):
            items=raw.split(b'//',1)[0].decode('latin1').split()
            if items:
                row=(path.split('/')[-1],line,p)
                if path.endswith('.PER'):
                    per.append((*row,' '.join(items)))
                else:
                    assert re.fullmatch('[BURCT][0-9]+',items[0]) and len(items) in (4,5)
                    op=items[0][0]
                    counts[op,len(items)]+=1
                    ai.append((*row,op,int(items[0][1:]),*items[2:4],items[4] if len(items)>4 else '–'))
            p+=len(raw)
    table('strategien','3.1 · AI-Verweise nach Quellzeile','Datei|Zeile|Byte|Op|ID|Feld 3|Feld 4|Feld 5',ai)
    table('profile','3.2 · PER-Parameter','Datei|Zeile|Byte|Felder vor Kommentar',per)
    print(len(ai),'AI',len(per),'PER',counts)

def binaries(d):
    sections,exports,imports=[],[],[]
    for path in sorted(d.idx):
        if not path.startswith('/GAME/') or not path.endswith(('.DLL','.EXE')):
            continue
        pe=PE(d[path])
        for name,v,r,l,a,p in pe.sec:
            sections.append((path,pe.pe,hex(pe.base),hex(pe.entry),name,p,hex(r),v,a,l))
        exports.extend((path,*row) for row in pe.exports())
        imports.extend((path,*row) for row in pe.imports())
    table('pe','3.3 · PE32-Sektionen','Modul|PE ab|ImageBase|Entry RVA|Name|Record|RVA|VirtualSize|Datei ab|RawSize',sections)
    table('importe','3.4 · Importe','Modul|DLL|IAT VA|Datei ab|Symbol',imports)
    table('exporte','3.5 · Benannte Exporte','Modul|Ordinal|Symbol|VA|Datei ab',exports)
    game=PE(d['/GAME/EMPIRES.EXE'])
    b=game.b
    assert d.iso[33581:33598]==b'1997092501000000\x04'
    assert ((16,1,1033),1527844,752) in game.resources()
    for off,value in [(1528112,'Age of Empires'),(1528176,'00.08.68.0917'),(1528520,'1.0')]:
        assert b.startswith((value+'\0').encode('utf-16le'),off)
    assert get(b,game.va(0x455c4c),'6I')==(0x455b6e,0x455b91,0x455bcb,0x455be4,0x455bf7,0x455c17)
    for v,val in [(0x54d9f4,0x503390),(0x551f04,0x503390),(0x54a950,0x41dd90),
                  (0x54f044,0x4a8bf0),(0x552480,0),(0x54a004,0x4d4950),(0x54a0b8,0x408470),(0x552cf8,0x52aff0),(0x552cfc,0x52b060),
                  (0x550ef0,0x52aff0),(0x550ef4,0x52b060),(0x551e20,0x3a83126f)]:
        assert get(b,game.va(v))[0]==val
    for v in [0x552ed0,0x54f080]:
        assert get(b,game.va(v),'d')[0]==0
    masks=[]
    for base in (0x55e8f0,0x55e938):
        for i,v in enumerate(get(b,game.va(base),'17I')):
            runs=[]
            for j in range(64):
                dy,l,r=get(b,game.va(v+12*j),'3i')
                if dy==999:
                    break
                runs.append((dy,l,r))
            assert dy==999
            masks.append((hex(base),i,hex(v),game.va(v),len(runs),sum(r-l+1 for _,l,r in runs),
                          ' '.join(f'{dy}/{l}/{r}' for dy,l,r in runs)))
    table('sicht','3.7 · Sichtmasken','Basis|Index|VA|Datei|Läufe|Zellen vor Clipping|dy/links/rechts',masks)
    spans=[
        (0x4d4950,0x4d4a0f,'Nachrichtenschleife'),(0x408470,0x408724,'Leerlauf bis Epilog'),
        (0x503390,0x5035ad,'Weltschritt bis RNG-Übergabe'),(0x507f30,0x508386,'Schrittauswahl'),
        (0x50a590,0x50a610,'Rundenvergleich'),(0x509105,0x50915f,'Empfangsausschnitt'),
        (0x4adae2,0x4add4c,'Vergleichsdiagnosen'),(0x532a70,0x532aaa,'Zufallszustand'),
        (0x532e78,0x532e9f,'Konvertierung'),(0x4a8f30,0x4a9116,'Serialisierung'),
        (0x4a9120,0x4a91da,'Klassenwert'),(0x52af6d,0x52afea,'Trefferzweig'),
        (0x52aff0,0x52b05d,'Abzug'),(0x52b060,0x52b142,'Skalierte Summe'),
        (0x451a76,0x451b76,'Transfer'),(0x49d0e0,0x49d219,'Zielauswahl bis Sonderfall'),
        (0x417e00,0x417e84,'Raster-ID'),(0x4c0350,0x4c0367,'Zellzugriff'),
        (0x4c03b0,0x4c047c,'Umkreistest bis Erfolg'),(0x40a1f9,0x40a335,'Sichtzuwachs'),
        (0x40a401,0x40a42d,'Sichtabnahme'),(0x472a45,0x472bd8,'Angriffsentscheidung'),
        (0x43bc90,0x43beb3,'Aufruf des Weltschritts'),(0x4ac4d6,0x4ac526,'Forschungszeit'),
        (0x519c40,0x519c72,'Effektübergabe'),(0x519c90,0x519e80,'Forschungsfelder'),
        (0x51a100,0x51a219,'Abschluss und Fortschritt'),(0x51a470,0x51a651,'Kosten und Start'),
        (0x51a730,0x51a89d,'Voraussetzungen'),(0x51aac0,0x51ab5a,'Sperren'),
        (0x41dd90,0x41de04,'Op 102'),(0x4c99f0,0x4c9a13,'Sperraufruf'),
        (0x455b10,0x455c64,'Effektverteilung'),(0x5180e0,0x5181ee,'Op 4'),
        (0x459110,0x4591b7,'Basisselektoren'),(0x4592b0,0x459817,'Objektbasis'),
        (0x517880,0x5178ec,'Op 1 und 2'),(0x459fa0,0x459faa,'Op 2 Ziel'),
        (0x518320,0x518390,'Op 3'),(0x4a8bf0,0x4a8de8,'Selektoren'),(0x452956,0x4529b3,'Produktion'),
        (0x415bf0,0x416194,'Projektion und Hangtabelle'),(0x4b5f4c,0x4b603a,'Nachbarschaft'),
        (0x548bf3,0x5492e0,'SLP-Zweige'),(0x401f88,0x402021,'Palettenwechsel'),
        (0x43b0d3,0x43b56b,'Ansichtslayout'),(0x44c6eb,0x44c848,'Audioinitialisierung')]
    table('belege','3.6 · Codebereiche EMPIRES.EXE','Zweck|VA|Ende exklusiv|Datei ab|Bytes|SHA-256',
          [(label,hex(a),hex(e),game.va(a),e-a,sha(b[game.va(a):game.va(e)])) for a,e,label in spans])

if __name__=='__main__':
    d=Disc()
    binaries(d)
    scripts(d)
