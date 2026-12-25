"""Generate simulation facts from the user's German 1997 VER 3.7 data file."""
import argparse
import re
import struct
import zlib
from read_classic_research import ROOT, TECH_IDS, read_table

SRC = ROOT / "crates/aoe-sim/src"
UNITS = dict(Villager=83, Clubman=73, Axeman=74, Bowman=4, Scout=299, Swordsman=75,
             Cavalry=37, Hoplite=93, Priest=125, Catapult=35, Ballista=11, CompositeBowman=6,
             Chariot=40, ChariotArcher=41, HorseArcher=39, WarElephant=46, FishingBoat=13,
             TradeBoat=15, WarGalley=19, Trireme=21, TransportShip=17, ElephantArcher=25, CatapultTrireme=250)
UPGRADES = dict(Swordsman=[(76,'BroadSwordsman'),(77,'LongSwordsman'),(282,'Legion')],
                Cavalry=[(38,'HeavyCavalry'),(283,'Cataphract')], Hoplite=[(94,'Phalanx'),(291,'Centurion')],
                Catapult=[(36,'CatapultUpgrade'),(280,'HeavyCatapult')], Bowman=[(5,'ImprovedBowman')],
                Ballista=[(279,'Helepolis')], FishingBoat=[(14,'FishingShip')], TradeBoat=[(16,'MerchantShip')],
                TransportShip=[(18,'HeavyTransport')], WarGalley=[(20,'WarGalleyUpgrade')],
                HorseArcher=[(281,'HeavyHorseArcher')], CatapultTrireme=[(277,'Juggernaut')])
GATES = dict(Ballista=58, ChariotArcher=59, HorseArcher=60, ElephantArcher=61, Chariot=68,
             Cavalry=69, WarElephant=70, Hoplite=92, Swordsman=64, Axeman=63, CompositeBowman=57,
             Trireme=7, CatapultTrireme=9)


def records(raw):
    def short(p):
        return struct.unpack_from('<h', raw, p)[0]

    def real(p):
        return struct.unpack_from('<f', raw, p)[0]

    # Unit name is immediately followed by the repeated id, then movement data.
    # Only read trainable class 70 records in the first non-Gaia civilization.
    result = {}
    for match in re.finditer(rb'[A-Za-z][A-Za-z_0-9-]*\0', raw[224610:283790]):
        end = 224610 + match.end()
        unit = short(end)
        start = 224610 + match.start() - 144
        for header in range(start, start-100, -1):
            if raw[header] == 70 and short(header+3) == unit and short(header+1) == len(match.group()):
                start = header
                break
        else:
            continue
        for p in range(end+90, end+610):
            fields = struct.unpack_from('<11h', raw, p)
            if fields[10] not in (0,12,45,49,87,101,104,109) or not 1 <= fields[9] <= 180:
                continue
            if fields[2] != 1 or fields[8] != 0 or (fields[6:8] != (4,1) and fields[3:6] != (4,1,0)):
                continue
            costs = [0]*4
            if fields[0] not in range(4) or fields[3] not in range(-1,5) or fields[5] not in (0,1):
                continue
            for i in (0,3):
                if fields[i+2]:
                    costs[fields[i]] += fields[i+1]
            result[unit] = dict(max_hp=short(start+18), line_of_sight=round(real(start+20)),
                                speed_per_tick=round(real(end+2)*50), attack=short(p-10), armor=short(p-12),
                                range=round(real(p-8)*1000), attack_cooldown_ticks=round(real(p-4)*20),
                                splash_radius=round(real(p-46)*1000), train_ticks=fields[9],
                                cost=[costs[0], costs[1], costs[3], costs[2]])
            break
    return result


def restrictions(raw):
    assert struct.unpack_from('<I', raw, 134860)[0] == 140
    pos = 134864
    effects = []
    for _ in range(140):
        count = struct.unpack_from('<H', raw, pos+31)[0]
        effects.append([struct.unpack_from('<Bhhhf', raw, pos+33+i*11) for i in range(count)])
        pos += 33 + count*11
    assert pos == 147272
    table = read_table()
    for pos in range(222711, 222711+12*61080, 61080):
        civ = raw[pos+1:pos+21].rstrip(b'\0').decode()
        effect = struct.unpack_from('<h',raw,pos+23)[0]
        disabled = {int(value) for op,_,_,_,value in effects[effect] if op == 102}
        while True:
            unavailable = {idx for idx,t in table.items()
                           if sum(req not in disabled for req in t['requires']) < t['minimum']}
            if unavailable <= disabled:
                break
            disabled |= unavailable
        yield civ, disabled


def generate(raw):
    facts = records(raw)
    required = set(UNITS.values()) | {idx for group in UPGRADES.values() for idx,_ in group}
    if required - facts.keys():
        raise ValueError(f"Missing DAT unit records {required - facts.keys()}")
    code = (SRC/'data.rs').read_text()
    for name, idx in UNITS.items():
        a = code.index(f'UnitKind::{name} => UnitStats {{')
        b = code.index('\n        },', a)
        entry = code[a:b]
        for field, value in facts[idx].items():
            if field == 'range' and value == 0:
                value = 1200  # Engine melee contact radius
            if field in ('speed_per_tick','range','splash_radius'):
                value = f'Fixed::from_milli({value:_})' if value else 'Fixed::ZERO'
            if field == 'cost':
                value = 'ResourceCost::new(' + ', '.join(map(str,value)) + ')'
            if field == 'train_ticks':
                value = f'{value} * 20'
            entry, count = re.subn(rf'\n            {field}: .*',f'\n            {field}: {value},',entry)
            assert count == 1, (field,name)
        code = code[:a] + entry + code[b:]
    yield SRC/'data.rs', code
    out = ['//! Generated with tools/read_classic_rules.py --write (German VER 3.7).',
           'use aoe_protocol::{lobby::CivilizationId, sim_types::{TechId, UnitKind}};',
           'use crate::data::UnitUpgradeBonus;', '',
           'pub const fn restrictions(civ: CivilizationId) -> Option<(u128, u64)> {',
           '    Some(match civ {']
    types = (ROOT/'crates/aoe-protocol/src/sim_types.rs').read_text().split('pub enum UnitKind {')[1].split('}')[0]
    kinds = {key:int(num) for key,num in re.findall(r'(\w+) = (\d+)',types)}
    for civ, disabled in restrictions(raw):
        techs = sum(1<<n for n,idx in enumerate(TECH_IDS) if idx and idx in disabled)
        units = sum(1<<kinds[name] for name,idx in GATES.items() if idx in disabled)
        out.append(f'        CivilizationId::{civ} => (0x{techs:x}, 0x{units:x}),')
    out.extend(['        _ => return None,','    })','}', '',
                f'pub const CD_TECHS: u128 = 0x{sum(1<<n for n,v in enumerate(TECH_IDS) if v):x};',
                f'pub const CD_UNITS: u64 = 0x{sum(1<<kinds[k] for k in UNITS):x};','',
                'pub fn upgrade(kind: UnitKind, techs: &std::collections::BTreeSet<TechId>) -> UnitUpgradeBonus {',
                '    match kind {'])
    for name, line in UPGRADES.items():
        for tier,(idx,tech) in reversed(list(enumerate(line,1))):
            out.extend([f'        UnitKind::{name} if techs.contains(&TechId::{tech}) => UnitUpgradeBonus {{',
                        f'            tier: {tier},'])
            for field, delta in [('max_hp','hp_bonus'),('attack','attack_bonus'),('armor','armor_bonus'),
                    ('range','range_milli_bonus'),('splash_radius','splash_milli_bonus'),
                    ('speed_per_tick','speed_milli_bonus'),('line_of_sight','los_bonus')]:
                value = facts[idx][field] - facts[UNITS[name]][field]
                if value:
                    out.append(f'            {delta}: {value:_},')
            if facts[idx]['attack_cooldown_ticks'] != facts[UNITS[name]]['attack_cooldown_ticks']:
                out.append(f"            cooldown: Some({facts[idx]['attack_cooldown_ticks']}),")
            if name in ('FishingBoat','TradeBoat','TransportShip'):
                out.append('            '+dict(FishingBoat='carry_bonus: 10,', TradeBoat='carry_bonus: 15,',
                                               TransportShip='transport_bonus: 5,')[name])
            out.extend(['            ..Default::default()', '        },'])
    out.extend(['        _ => UnitUpgradeBonus::default(),', '    }', '}', ''])
    yield SRC/'classic.rs', '\n'.join(out)


if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    parser.add_argument('--write',action='store_true')
    args = parser.parse_args()
    raw = zlib.decompress((ROOT/'assets/original/cd_extract/GAME/DATA/EMPIRES.DAT').read_bytes(),-15)
    for path, code in generate(raw):
        if args.write:
            path.write_text(code)
        elif path.read_text() != code:
            raise SystemExit(f'Out of sync: {path}')
    print('Verified 23 base units, 17 upgrades and 12 civilization trees.')
