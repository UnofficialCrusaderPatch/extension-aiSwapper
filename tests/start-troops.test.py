"""Real Lua integration over reference PE memory; native calls are stubbed.

Needs lupa.lua54 and pefile. This is not native gameplay/ABI acceptance.
Pass --fixtures with licensed SHC/Extreme reference files and --framework-zip
with the targeted UCP code.zip, so discovery and extraction use that runtime.
"""
import argparse
from pathlib import Path
import re
import struct
import zipfile

import pefile
from lupa.lua54 import LuaRuntime

parser = argparse.ArgumentParser()
parser.add_argument('--fixtures', type=Path, required=True)
parser.add_argument('--framework-zip', type=Path, required=True)
args = parser.parse_args()
root = Path(__file__).resolve().parents[1]
framework = zipfile.ZipFile(args.framework_zip).read('utils.lua').decode()


class Fixture:
    def __init__(self, filename):
        self.pe = pefile.PE(str(args.fixtures / filename))
        self.base = self.pe.OPTIONAL_HEADER.ImageBase
        self.memory = bytearray(self.pe.get_memory_mapped_image())
        self.lua = LuaRuntime(unpack_returned_tuples=True)
        self.calls, self.hooks, self.exposed, self.writes = [], [], [], []
        self.next_unit, self.full, self.original_calls = 100, False, 0
        self.lua.execute('core={}; log=function() end; VERBOSE=0; WARNING=1; ERROR=2')
        core = self.lua.globals().core
        core.AOBScan = self.scan
        core.scanForAOB = self.scan
        core.readInteger = self.read
        core.writeInteger = self.write
        core.readBytes = lambda addr, size: self.lua.table_from(
            self.memory[addr-self.base:addr-self.base+size])
        core.exposeCode = self.expose
        core.hookCode = self.hook
        self.lua.execute('package.preload.core=function() return core end')
        self.lua.globals().utils = self.lua.execute(framework)
        self.lua.globals().sourceRoot = root.as_posix()
        self.lua.execute('package.path=sourceRoot.."/?.lua;"..package.path')
        self.troops = self.lua.eval('require("scripts.troops")')[0]

    def scan(self, signature, start=None, stop=None):
        regex = b''.join(b'.' if s == '?' else re.escape(bytes([int(s, 16)]))
                         for s in signature.split())
        match = re.compile(regex, re.S).search(
            self.memory, max(0, (start or self.base)-self.base),
            len(self.memory) if stop is None else stop-self.base+1)
        return self.base + match.start() if match else None

    def read(self, addr):
        return struct.unpack_from('<i', self.memory, addr-self.base)[0]

    def write(self, addr, value):
        self.writes.append((addr, value))
        struct.pack_into('<i', self.memory, addr-self.base, value)

    def expose(self, addr, argc, convention):
        self.exposed.append((addr, argc, convention))
        def invoke(*values):
            assert len(values) == argc
            self.calls.append((argc, values))
            if argc == 7:
                if self.full:
                    return 0
                self.next_unit += 1
                return self.next_unit
            return 0
        return invoke

    def hook(self, callback, addr, argc, convention, size):
        assert (argc, convention, size) == (1, 0, 6)
        self.hooks.append(callback)
        def original(arg):
            assert arg == 123
            self.original_calls += 1
            self.calls.append(('original', arg))
            return 456
        return original

    def set(self, data):
        self.troops.setStartTroops(3, '', 'Wolf', self.lua.table_from(data, recursive=True))

    def setup(self):
        site = self.scan('89 44 24 10 BE ? ? ? ? C7 44 24 14 ? ? ? ? 8B 44 24 10 83 3C 85 ? ? ? ? FF BB 64 00 00 00')
        self.characters, self.humans = self.read(site+13), self.read(site+24)
        site = self.scan('89 4C 24 18 C7 44 24 14 14 00 00 00 BD ? ? ? ? 8D 64 24 00 83 3C 8D ? ? ? ? FF 75 0E 83 3C 8D ? ? ? ? 00')
        self.xy, self.ais = self.read(site+13), self.read(site+34)
        site = self.scan('8B 54 24 14 8B 02 8B 0D ? ? ? ? 8B 1C 8D ? ? ? ? 83 E8 01 EB 02 33 C0 8B 15 ? ? ? ? 8D 0C 42')
        self.advantage, self.mode = self.read(site+8), self.read(site+28)
        self.write(self.mode, 1)
        self.write(self.advantage, 3)
        for player in range(1, 9):
            offset = (player-1)*0x39f4
            self.write(self.humans+player*4, -1)
            self.write(self.ais+player*4, 2 if player in (2, 7) else 0)
            self.write(self.characters+offset, 5)
            self.write(self.xy+offset, 100+player)
            self.write(self.xy+offset+4, 120+player)


for name in ('Stronghold Crusader.exe', 'Stronghold_Crusader_Extreme.exe'):
    f = Fixture(name)
    # Unknown modes retain the previous warning/ignore behavior, including
    # non-table payloads that are not part of the native mode contract.
    f.set({'startTroops': {'future-mode': 42}})
    assert not f.writes and not f.hooks
    f.set({'startTroops': {'normal': {'Tunneler': 0, 'Engineer': 3}}})
    assert not f.hooks and not f.exposed
    for invalid in (-1, 1.5, 2500, False, True, '3'):
        before = len(f.writes)
        try:
            f.set({'startTroops': {'normal': {'Tunneler': 3}, 'deathmatch': {'Tunneler': invalid}}})
        except Exception as error:
            assert 'integer from 0 to 2499' in str(error), error
        else:
            raise AssertionError(('accepted invalid count', invalid))
        assert len(f.writes) == before and not f.hooks
    f.set({'startTroops': {'normal': {'Tunneler': 3, 'Engineer': 3}}})
    assert len(f.hooks) == 1 and [x[1:] for x in f.exposed] == [(7, 1), (2, 1)]
    f.setup()
    assert f.hooks[0](123) == 456
    assert f.calls[0] == ('original', 123)
    spawns = [x[1] for x in f.calls if x[0] == 7]
    roles = [x[1] for x in f.calls if x[0] == 2]
    assert [x[1] for x in spawns] == [2]*3 + [7]*3
    assert all(x[1] == x[2] and x[3:]==((100+x[1])*8, (120+x[1])*8, 8, 5) for x in spawns)
    assert [x[1:] for x in roles] == [(unit,) for unit in range(101,107)]
    # A partial mode update must preserve previously configured normal counts.
    f.set({'startTroops': {'deathmatch': {'Tunneler': 1}}})
    assert len(f.hooks) == 1
    f.calls.clear()
    f.write(f.mode, 3)
    f.write(f.advantage, 5)  # 150%, truncate like the original count copy.
    f.hooks[0](123)
    assert len([x for x in f.calls if x[0] == 7]) == 2
    # A full pool stops immediately per player and never registers ID zero.
    f.calls.clear()
    f.full = True
    f.hooks[0](123)
    assert len([x for x in f.calls if x[0] == 7]) == 2
    assert not any(x[0] == 3 for x in f.calls)
    f.troops.resetStartTroops(3)
    f.calls.clear()
    f.hooks[0](123)
    assert f.calls == [('original', 123)]
    # An override on an omitted mode must not zero that mode's original 20 slots.
    character = f.lua.table_from({'startTroops': {'normal': {'Engineer': 3}}}, recursive=True)
    overrides = f.lua.table_from({'deathmatch': 2})
    before = len(f.writes)
    f.troops.setStartTroops(3, '', 'Wolf', character, overrides)
    assert len(f.writes) == before + 20
    assert character.startTroops.deathmatch is None
    f.full = False
    f.calls.clear()
    f.write(f.advantage, 3)
    f.hooks[0](123)
    assert len([x for x in f.calls if x[0] == 7]) == 4
    print(name + ': config, discovery, ABI argument routing and lifecycle callback checks passed (native calls stubbed)')

    # Recorder owns the ten-byte post-launch observer, not the initializer.
    # Its installed detour must not make this independent capability disappear.
    recorder = Fixture(name)
    launch_caller = recorder.scan('E8 ? ? ? ? 83 C4 04 5E 5D 5B C7 05 ? ? ? ? 01 00 00 00 5F C3')
    observer = launch_caller + 11 - recorder.base
    recorder.memory[observer:observer+10] = bytes.fromhex('E9 00 00 00 00 90 90 90 90 90')
    recorder.set({'startTroops': {'normal': {'Tunneler': 3}}})
    assert len(recorder.hooks) == 1

    # Store AIV Troop Behaviour owns the initial decision gate and row mapper.
    # Neither is part of the defense-call discovery context.
    aiv = Fixture(name)
    for signature, size in (
        ('0F B7 06 66 3D 37 00 74 76 66 3D 1E 00 74 70', 7),
        ('8B 44 24 04 69 C0 90 04 00 00 0F B7 88 ? ? ? ? 66 83 F9 01', 10),
    ):
        start = aiv.scan(signature) - aiv.base
        aiv.memory[start:start+size] = bytes.fromhex('E9 00 00 00 00') + bytes([0x90]) * (size - 5)
    aiv.set({'startTroops': {'normal': {'Tunneler': 3}}})
    assert len(aiv.hooks) == 1

    launch_signature = 'E8 ? ? ? ? 83 C4 04 53 6A 0E B9 ? ? ? ? E8 ? ? ? ? 5F 5E B9 ? ? ? ? 5B E9 ? ? ? ?'
    for failure in ('missing', 'ambiguous', 'occupied'):
        broken = Fixture(name)
        site = broken.scan(launch_signature)
        if failure == 'missing':
            broken.memory[site-broken.base] = 0x90
        elif failure == 'ambiguous':
            size = len(launch_signature.split())
            broken.memory[-256:-256+size] = broken.memory[site-broken.base:site-broken.base+size]
        else:
            target = site+5+broken.read(site+1)
            broken.memory[target-broken.base] = 0xE9
        try:
            broken.set({'startTroops': {'normal': {'Tunneler': 3}}})
        except Exception:
            pass
        else:
            raise AssertionError(('unsafe binding accepted', failure))
        assert not broken.hooks and not broken.writes
    print(name + ': missing, ambiguous and occupied binding rejection passed')

    defense_signature = ('E8 ? ? ? ? 83 C7 01 81 C6 90 04 00 00 3B 3D ? ? ? ? '
                         '0F 8C ? ? ? ? 5E 5F 5D 5B C2 04 00')
    for failure in ('missing', 'ambiguous', 'occupied', 'wrong-pool'):
        broken = Fixture(name)
        site = broken.scan(defense_signature)
        target = site + 5 + broken.read(site + 1)
        if failure == 'missing':
            broken.memory[site-broken.base] = 0x90
        elif failure == 'ambiguous':
            size = len(defense_signature.split())
            broken.memory[-256:-256+size] = broken.memory[site-broken.base:site-broken.base+size]
        elif failure == 'occupied':
            broken.memory[target-broken.base] = 0xE9
        else:
            struct.pack_into('<I', broken.memory, target-broken.base+18, 0)
        try:
            broken.set({'startTroops': {'normal': {'Tunneler': 3}}})
        except Exception:
            pass
        else:
            raise AssertionError(('unsafe defense binding accepted', failure))
        assert not broken.hooks and not broken.writes
    print(name + ': AIV hook independence and defense binding rejection passed')
