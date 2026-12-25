"""Show a local EMPIRES.EXE code interval using preferred virtual addresses."""
import argparse
import subprocess
from tempfile import TemporaryDirectory
from pathlib import Path
from disc import Disc,sha
from engine import PE

def main():
    parser=argparse.ArgumentParser(description=__doc__)
    for name in ('start','end'):
        parser.add_argument(name,type=lambda s:int(s,0))
    args=parser.parse_args()
    g=PE(Disc()['/GAME/EMPIRES.EXE'])
    assert sha(g.b)=='31419aba2164150a5aeafec678c2648a5168bc4414d066c7642ea58f5504f2e1'
    a,e=args.start,args.end
    if not any(n in ('.text','THIS_COD') and g.base+r<=a<e<=g.base+r+min(v,l)
               for n,v,r,l,_,_ in g.sec):
        parser.error('Erwartet wird ein halboffenes Intervall innerhalb einer Codesektion.')
    offset=g.va(a)
    print('EMPIRES.EXE',offset,e-a,sha(g.b[offset:offset+e-a]),flush=True)
    with TemporaryDirectory() as tmp:
        path=Path(tmp)/'EMPIRES.EXE'
        path.write_bytes(g.b)
        subprocess.run(['objdump','-d','-Mintel','--start-address='+hex(a),
                        '--stop-address='+hex(e),str(path)],check=True)

if __name__=='__main__':
    main()
