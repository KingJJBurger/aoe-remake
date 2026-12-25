"""Convert the local CD's multiplayer SCNs and skirmish build orders. No campaigns."""
from pathlib import Path
import argparse
import base64
import os
import uuid
import json
import re
import struct
import zlib
from read_classic_research import ROOT, HOSTS, TECH_IDS
from read_classic_rules import UNITS, UPGRADES

GAME = ROOT / 'assets/original/cd_extract/GAME'
OUT = ROOT / 'godot-client/assets/themes/original/classic'
UNIT = {v:k for k,v in UNITS.items()}
UNIT.update({idx:name for name,line in UPGRADES.items() for idx,_ in line})
BUILDING = {**HOSTS, 70:'House', 50:'Farm', 79:'WatchTower', 276:'Wonder'}
SCRIPTS = dict(Greek='GREEKP', Egyptian='EGYPTC EGYPTW', Babylonian='BABYLO', Assyrian='ASSYRI',
               Minoan='MINOAC', Hittite='HITTIT', Phoenician='PHOENI', Sumerian='SUMERI',
               Persian='PERSIA', Shang='SHANGC SHANGH', Yamato='YAMATO', Choson='CHOSON')


def town_layout():
    """Store CTY center positions exactly in half tiles, in file order."""
    sites = []
    for line in (GAME/'DATA/DEFAULT.CTY').read_text(encoding='cp1252').splitlines():
        fields = line.split()
        if len(fields) >= 7 and not line.startswith('//'):
            sites.append((int(fields[6]), round(float(fields[0])*2), round(float(fields[1])*2)))
    return sites


def personalities():
    # DEFAULT.PER contains no parameter values on this release. Empty values
    # retain the difficulty rules from the existing skirmish controller.
    keys = {16:'attack_min', 26:'attack_max', 36:'attack_groups', 46:'separation',
            22:'sentry_range', 25:'defend_min', 28:'defend_max', 38:'defend_groups'}
    result = {}
    for path in sorted((GAME/'DATA').glob('*.PER')):
        profile = {}
        for line in path.read_text(encoding='cp1252').splitlines():
            if line.strip() == 'END':
                break
            match = re.match(r'\s*(\d+)\s+(\d+)', line)
            if match and int(match[1]) in keys:
                profile[keys[int(match[1])]] = int(match[2])
        if profile:
            result[path.stem] = dict(name=path.stem, **profile)
    return result


def plan(path):
    types = (ROOT/'crates/aoe-protocol/src/sim_types.rs').read_text().split('pub enum TechId {')[1].split('}')[0]
    techs = {TECH_IDS[int(n)]:k for k,n in re.findall(r'(\w+) = (\d+)',types) if TECH_IDS[int(n)]}
    orders = dict(name=path.stem, buildings=[], units=[], techs=[], sites=town_layout())
    age = 0
    totals = {}
    for line in path.read_text(encoding='cp1252').splitlines():
        match = re.match(r'\s*([BUTCR])(\d+)\s+\S+\s+(\d+)\s+(-?\d+)',line)
        if not match:
            continue
        op = match[1]
        idx, count, host = map(int, match.groups()[1:])
        if op == 'C' and idx in (101,102,103):
            age = idx - 100
        elif op == 'R' and idx in techs:
            orders['techs'].append([age,techs[idx]])
        elif op == 'B' and idx in BUILDING:
            name = BUILDING[idx]
            totals[name] = totals.get(name,0) + count
            orders['buildings'].append([age,name,totals[name]])
        elif op in 'TU' and idx in UNIT and host in HOSTS:
            name = UNIT[idx]
            totals[name] = totals.get(name,0) + count
            orders['units'].append([age,HOSTS[host],name,totals[name]])
    if not orders['units'] or not orders['buildings']:
        raise ValueError(f'No orders in {path}')
    return orders


def scenario(path):
    if path.stat().st_size > 8_000_000:
        raise ValueError(f'Scenario exceeds the import limit: {path}')
    blob = path.read_bytes()
    if len(blob) < 20 or blob[:4] != b'1.11':
        raise ValueError(path)
    offset = 8 + struct.unpack_from('<I',blob,4)[0]
    if not 20 <= offset < len(blob):
        raise ValueError(f'Invalid scenario header: {path}')
    title = blob[20:offset].decode('cp1252', 'replace').partition('\n')[0].partition('\0')[0]
    limit = re.search(r'(\d+)-Spieler',title)
    title = re.split(r'\s*\(',title.replace('Mehrspieler - ',''))[0].strip()
    decoder = zlib.decompressobj(-15)
    raw = decoder.decompress(blob[offset:], 4_000_001)
    if not decoder.eof or len(raw) > 4_000_000:
        raise ValueError(f'Incomplete or oversized scenario: {path}')
    for side in range(32,257):
        start = raw.rfind(struct.pack('<II',side,side))
        end = start+8+3*side*side
        if start >= 0 and raw[end:end+4] == struct.pack('<I',9) and max(raw[start+9:end:3]) <= 8:
            break
    else:
        raise ValueError(f'Missing terrain: {path}')
    terrain = list(raw[start+8:end:3])
    height = list(raw[start+9:end:3])
    # Nine object lists follow eight player stockpiles of four floats each.
    pos = end+4+8*16
    gaia, players = [], []
    for owner in range(9):
        count, = struct.unpack_from('<I',raw,pos)
        pos += 4
        objects = []
        for _ in range(count):
            x,y,_,_,kind,_,_ = struct.unpack_from('<fffIHBf',raw,pos)
            pos += 23
            if 0 <= x < side and 0 <= y < side:
                objects.append([kind,int(x),int(y)])
        if owner == 0:
            gaia = objects
        elif any(k in (109,83) for k,x,y in objects):
            players.append(objects)
    if limit:
        players = players[:int(limit[1])]
    if not 2 <= len(players) <= 8:
        raise ValueError((path, len(players)))
    return title, dict(side=side, terrain=terrain, height=height, gaia=gaia, players=players), dict(
        header=base64.b64encode(blob[:offset]).decode(),
        body=base64.b64encode(zlib.compress(raw)).decode(), size=len(raw), start=start+8)


def write(name,obj):
    (OUT/name).write_text(json.dumps(obj,separators=(',',':')))


def extract():
    OUT.mkdir(parents=True,exist_ok=True)
    maps = []
    for path in sorted((GAME/'SCENARIO').glob('MU*.SCN')):
        title, data, source = scenario(path)
        write(path.stem+'.source.json', source)
        write(path.stem+'.json', data)
        maps.append(dict(id=path.stem,title=title,players=len(data['players']),side=data['side']))
    orders = {civ:[plan(p) for base in names.split() for p in sorted((GAME/'DATA').glob(base+'_*.AI'))]
              for civ,names in SCRIPTS.items()}
    assert all(orders.values())
    profiles = personalities()
    write('personalities.json', profiles)
    write('orders.json',orders)
    write('index.json', sorted(maps,key=lambda m:(m['title'],m['players'])))
    print(len(maps),'maps,',len(profiles),'profiles,',sum(map(len,orders.values())),'civilization build orders')


def import_scenario(path, folder):
    title, data, source = scenario(path)
    if (data['side'] not in (120, 144, 200) or len(data['gaia']) > 2 * data['side']**2
            or any(len(group) > 1000 for group in data['players'])):
        raise ValueError('Unsupported dimensions or object count')
    folder.mkdir(parents=True, exist_ok=True)
    name = 'import-' + uuid.uuid4().hex
    data['source'] = name + '.scn-source'
    data['title'] = (title or path.stem)[:48]
    with (folder/data['source']).open('x') as out:
        json.dump(source, out, separators=(',', ':'))
    copy = folder/(name + '.json')
    with copy.open('x') as out:
        json.dump(data, out, separators=(',', ':'))
    print(data['title'], '→', copy)


if __name__ == '__main__':
    data_home = Path(os.environ.get('XDG_DATA_HOME', Path.home()/'.local/share'))
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--import-scn', type=Path, help='Import a local 1.11 skirmish SCN as an editable copy')
    parser.add_argument('--output-dir', type=Path, default=data_home/'godot/app_userdata/AoE 1 Remake/scenarios')
    args = parser.parse_args()
    if args.import_scn:
        try:
            import_scenario(args.import_scn, args.output_dir)
        except (ValueError, OSError, zlib.error, struct.error) as error:
            parser.error(str(error))
    else:
        extract()
