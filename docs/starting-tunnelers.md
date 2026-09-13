# Starting tunnelers

AI Swapper 1.5.0 adds `Tunneler` to the selected AI's `character.json` starting
troops. The original 20 native starting-troop fields keep their layout and
meaning. `Engineer` already works; `Unknown` is preserved for compatibility and
is not the tunneler field.

```json
{
  "startTroops": {
    "normal": { "EuropArcher": 3, "Engineer": 3, "Tunneler": 3 },
    "crusader": { "Tunneler": 1 },
    "deathmatch": { "Tunneler": 5 }
  }
}
```

An AI pack using this field must declare `aiSwapper: ">= 1.5.0"` in its
existing `definition.yml` dependencies and expose `startTroops` in the AI's
existing metadata. Older AI Swapper versions ignore the field. The example is
a fragment: retain the pack's other character fields and desired ordinary
troops. A supplied mode replaces its ordinary starting counts, as before.

Counts must be integers from 0 through 2499. An omitted tunneler field means
zero; an omitted mode retains the existing mode, as with ordinary starting
troops. Native AI advantage scaling applies and rounds down. Acquisition uses
the native unit pool and placement service; a full pool stops acquisition.

In **Customizations → AI Swapper**, select an AI slot and enable its Starting
troops component. The three Starting tunnelers fields override that component's
Normal, Crusader and Deathmatch counts. Empty uses the AI pack's value; zero
disables extra tunnelers for that mode. Required plugin selections stay locked.
Save commits the changes through the existing menu/configuration system. Reset
removes user overrides and restores the selected pack's settings.

The capability is available without an extra enable switch. Unmodified packs
receive no free tunnelers. New matches and restarts acquire their configured
units once; loading a save retains the saved units and does not add a batch.

Starting tunnelers use the ordinary native defense assignment and stay with the
keep-defense group instead of being forced into the tunneling attack group.
The current AI: AIV Troop Behaviour module has no tunneler position row or
tunneler-specific Hold/Patrol controls; no row is invented for them. Existing
defense mapper/group hooks remain active. Start a new match or restart to use
this correction: loading an older preview save preserves its existing roles.

This change does not change engineer/tunneler recruitment quotas or AIC Tactics
reserve, moat, raid or attack policies. Those policies retain their existing
owner. Multiplayer testing is player-owned; the worker acceptance scope is
single-player.
