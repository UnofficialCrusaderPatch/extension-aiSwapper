# Native starting-troop integration

The owner is AI Swapper. The character/config/menu consumers remain in
`init.lua`, `scripts/troops.lua` and `menu-src/core.js`; there is no new loader,
configuration store, recruitment census or role dispatcher.

The target runtime is UCP 3.0.7 (`77c6acc`), with RPS 1.5.1 and Lua 5.4.6.
`core.exposeCode` supplies cdecl/thiscall acquisition and registration, and
`core.hookCode` supplies the native match initializer wrapper. The actual RPS
`CodeFunctions.cpp` implementation and callers were inspected: argument counts
fit its bridge, and the six copied initializer bytes are complete instructions
with no relative operand. Original initialization is called exactly once before
extra acquisition. Framework `afterInit` is only the configuration phase.

Discovery uses AI Swapper's existing `util.getAddress`, unbounded cached
`core.AOBScan`, and the installed `utils.AOBExtract`. Relative captures start at
offset zero because the installed extractor does not support a preceding
capture offset correctly; upstream already fixes that issue. Native call
contexts, target instructions, singleton operands and capacity are checked
before installing the initializer hook. Discovery uses the restart caller of
that initializer: the new-skirmish caller contains Recorder's post-launch
observer and cannot be used as an unmodified signature when Recorder is active.
A regression reproduces the old discovery failure with that observer patched
and verifies the independent restart context. Reference addresses are test evidence,
not runtime bindings.

## Startup cost and resolver ownership

Native positive-count testing measured 19.764 seconds between AIC loader and
AI Swapper initialization on Extreme, versus 0.059 seconds in the older baseline.
This is a startup measurement, not per-frame overhead or a controlled benchmark.
Inspection traced six ambiguity scans to RPS's default upper bound `0x7fffffff`,
which searches other process allocations after the game executable.

Inspected `core.lua`, `data/cache.lua`, the SDK 3.0.7 `ucp3.h`, RPS 1.5.1/1.5.2
exports, AI Swapper's helper exports/callers and AIC's `native-context.lua`.
None exposes the executable's code-region bounds. AIC uses the same unbounded
second scan. Recorder's private Win32 stdcall adapter is not a public API and
does not supply these bounds. Copying it or adding a second scanner is unwarranted.

No private Windows adapter, region walker or scanner is added. The measured
cost is currently paid once, only when a positive count installs the capability;
there are no scans or censuses on the match hot path. A bounded-scanner
improvement belongs to the framework/RPS owner: its current `AOB.cpp` also does
not strictly clip an individual VirtualQuery region to the supplied maximum.
Simply supplying a guessed upper bound or copying a scanner would not correct
that owner behavior. Keep the startup cost explicit in the release evidence.

## Ownership and acceptance

Native unit acquisition retains placement, capacity and RNG handling. Successful
units enter the original role15 registration service exactly once. No AIC
reassignment/recruitment/group hook is changed. Coordination is tracked in
AIC Tactics PR17; recruitment accounting remains a separate investigation.

Local SHC and Extreme gameplay evidence includes configured count3 for two
Wolves, save/load and restart. Extreme additionally verifies reciprocal group
membership and unit/group identity preservation, and loading an older save adds
no batch. The installed build4 ZIP also passes GUI import, edit, Save/Apply and
reopen with Normal7/Crusader1/Deathmatch0, including German and Persian layout.
The resulting configuration was consumed by both official Firefly EFIGS
executables: loading the earlier count3 save retained three per Wolf, and
restart produced seven per Wolf with reciprocal seven-member native groups.
Ordinary archer and engineer counts remained three per Wolf.
The Polish executable pair also passes native load/count7 restart and reciprocal
membership checks. A Polish SHC mixed-personality match (two Wolves and Saladin)
gives Crusader1/1/3 and Deathmatch0/0/3, with ordinary starting troops preserved.
Normal minor-computer advantage gives8/8/3, matching125-percent floor scaling.
Both official Firefly EFIGS and Polish patch pairs have identical code sections
to the corresponding local fixtures and pass the Lua/PE tests, whose native
calls are stubbed. These gameplay records used build4; the corrected restart
discovery still requires an installed artifact run.
All remaining gameplay, GUI, variant, composition and performance gaps stay open
until recorded as performed. Multiplayer tests are player-owned.

## Binding and reuse inventory

All six discovery contexts reside in `scripts/troop-startup.lua` and are checked
once, before the first positive configuration is committed. The existing
`scripts/util.lua:getAddress` delegates to the framework cache and scanner;
there is no extension-private executable whitelist or scanner.

| Responsibility | Existing owner and integration | Verified context |
|---|---|---|
| AI configuration | AI Swapper `init.lua:transformConfigData`, `applyAIOptions`, `setAI` and `scripts/troops.lua:setStartTroops` | Existing component priority, original packed mode writes and reset remain the consumers. Only the selected starting-troop resource carries overrides. |
| GUI configuration | AI Swapper `AiSetting`, `AiSlot`, `receiveCurrentConfig`, `createResultConfig`; GUI1.0.17 `createGetCurrentConfigFunction` | Resource selections and optional menu layout use the existing host exchange. Import tests exercise actual production model code, required qualifiers and immutable input. |
| Match initialization | Original new-match initializer through RPS `core.hookCode` | Decoded relative call in the restart caller, independently verified to reach the same initializer as new-game/trail callers; cdecl one argument, six complete displaced prologue bytes; original called once first. Framework `afterInit` is configuration time, not match creation. Recorder retains its separate post-launch observer. |
| Unit acquisition | Original `spawnUnit` through RPS `core.exposeCode` | Decoded call from the native bulk start service, seven bridge arguments (this plus six stack arguments), verified singleton operand and capacity. Native service retains pool, placement and RNG handling. |
| Initial role registration | Original `addUnitToItsTribe` through RPS `core.exposeCode` | Decoded call and AI singleton from original spawn/group caller, three bridge arguments (this plus two stack arguments); role15 for each newly acquired nonzero ID. No recruitment/group hook. |
| Player and character mapping | Original start-wave copy consumer | Matched loop instructions supply player1 character root and human-slot table; existing player stride and character enum conversion follow those instructions. |
| Mode and advantage | Original start-wave scaling consumer | Matched instructions supply mode, advantage index and native percentage table. Counts use the original floor convention. |
| Admission and location | Original start-wave acquisition caller | Matched instructions supply player1 coordinate root and AI-slot table; original nonzero-location guard and coordinate units retained. |

The original bulk spawn helper assigns roles17/20 and does not accept the
required role15 registration policy. Its underlying acquisition and registration
services provide the needed capability directly. OpenSHC declarations are
research evidence, not a shipped runtime service. AIC Tactics retains reserve,
moat, recruitment and reassignment ownership; the coordination requests are in
its PR17. No active owner branch is modified.
