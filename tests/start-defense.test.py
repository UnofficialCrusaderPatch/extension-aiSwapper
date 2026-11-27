"""Execute the production-resolved defense service and original group callees.

Uses the start-troops fixture harness and its CLI arguments. Requires Unicorn in
addition to that harness's dependencies. This is not running-game acceptance.
"""
from pathlib import Path
import runpy
import struct

from unicorn import Uc, UC_ARCH_X86, UC_MODE_32
from unicorn.x86_const import UC_X86_REG_EAX, UC_X86_REG_ECX, UC_X86_REG_ESP

harness = runpy.run_path(str(Path(__file__).with_name('start-troops.test.py')))
Fixture = harness['Fixture']

for name in ('Stronghold Crusader.exe', 'Stronghold_Crusader_Extreme.exe'):
    fixture = Fixture(name)
    fixture.set({'startTroops': {'normal': {'Tunneler': 3}}})
    defense, argc, convention = fixture.exposed[1]
    assert (argc, convention) == (2, 1)
    units = fixture.read(defense + 18) - 0x6AA
    players = fixture.read(defense + 32) - 0x2300
    tribes = fixture.read(defense + 139)
    find_group = defense + 158 + 5 + fixture.read(defense + 159)
    stride = fixture.read(find_group + 47)
    assert stride in (0x334, 0x688)
    capacity = 2500 if stride == 0x334 else 10000
    reassign = fixture.scan('53 57 BF 01 00 00 00 39 3D ? ? ? ? 8B D9 7E 68 56 BE ? ? ? ? 66 83 7E F6 02')
    assert reassign is not None
    uc = Uc(UC_ARCH_X86, UC_MODE_32)
    uc.mem_map(fixture.base, (fixture.pe.OPTIONAL_HEADER.SizeOfImage + 4095) & ~4095)
    for section in fixture.pe.sections:
        uc.mem_write(fixture.base + section.VirtualAddress, section.get_data())
    scratch = 0x70000000
    uc.mem_map(scratch, 0x20000)
    aic = scratch + 0x1000

    def put(address, value): uc.mem_write(address, struct.pack('<i', value))
    def half(address, value): uc.mem_write(address, struct.pack('<h', value))
    def get(address): return struct.unpack('<i', uc.mem_read(address, 4))[0]
    def short(address): return struct.unpack('<h', uc.mem_read(address, 2))[0]

    def call(function, *args):
        sp = scratch + 0x10000
        put(sp, scratch)
        for index, value in enumerate(args): put(sp + 4 + index * 4, value)
        uc.reg_write(UC_X86_REG_ESP, sp)
        uc.reg_write(UC_X86_REG_ECX, aic)
        uc.emu_start(function, scratch, count=1000000)
        assert uc.reg_read(UC_X86_REG_ESP) == sp + 4 + 4 * len(args)
        return uc.reg_read(UC_X86_REG_EAX)

    cases = 0
    for personality in range(1, 17):
        for player in (2, 7):
            for unit in (1, capacity - 1):
                for kind in (5, 22, 30):
                    uc.mem_write(tribes, bytes(0x28 + 1250 * stride))
                    uc.mem_write(players, bytes(9 * 0x39F4))
                    uc.mem_write(aic, bytes(17 * 676))
                    put(players + player * 0x39F4 + 0x2300, personality + 1)
                    record = units + 0x614 + unit * 0x490
                    uc.mem_write(record, bytes(0x490))
                    half(record + 0x8C, 2)
                    half(record + 0x8E, kind)
                    half(record + 0x96, player)
                    put(record + 0x98, 56789)
                    put(record + 0x3C8, 2853)
                    put(units, unit + 1)
                    call(defense, unit)
                    assert short(record + 0x42A) == 1
                    group = short(record + 0x2D8)
                    assert 0 < group < 1250
                    group_record = tribes + group * stride
                    assert get(group_record + 0x2C) == player
                    assert get(record + 0x2E4) == get(group_record + 0x34)
                    assert short(group_record + 0x5C) == 1
                    bits = short(group_record + 0x60 + (unit // 16) * 2) & 0xFFFF
                    assert bits & (1 << (unit % 16))
                    # No AIV positions: native ranged/melee keep group, not
                    # the dedicated tunneling group. Both preserve identity.
                    slot = 0 if kind == 22 else 1
                    assert short(players + player * 0x39F4 + 0x310C + slot * 2) == group
                    before = bytes(uc.mem_read(record, 0x490))
                    call(reassign, player)
                    assert bytes(uc.mem_read(record, 0x490)) == before
                    assert get(record + 0x98) == 56789 and get(record + 0x3C8) == 2853
                    half(record + 0x8C, 0)
                    cases += 1
    print(f'{name}: {cases} original defense/keep membership and tunneler-reassignment cases passed; no callee stubs')
