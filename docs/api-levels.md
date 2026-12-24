# API levels

What each `GSObjectiveApi.LEVEL` added; the rule for bumping is on `GSAddonApi`.

1: everything before `gs_objective_api.gd` existed (an absent file reads as 1).

2: `GSObjectivePresence.living_fn` (optional, `() -> [PackedStringArray keys, PackedVector3Array positions]` of the living) and `living()`; the CTF flag poll and `counts_in` ask it once a tick instead of per player per flag, and fall back to the per-player callables when it is unset or returns a bad shape. `GSObjectiveSet.flags()` returns one shared, read-only array per rebuild (duplicate it before changing it).

3: `GSObjectiveSet.revision` (rises with every `rebuild`) and `gates_are_own()`; `runtime/gs_objective_native.gd` with the static `native_enabled`. `GSObjectiveManager.advance` runs the kinds in GameSpice Sim's `GSSimObjectives` when that library is installed and `native_enabled` is on. It is off by default, as it measured slower than the script tick. An objective's signals then fire after its whole tick is written, not midway. A kind, def, area, rules, presence or set with its own script, or a `team_gate` the set did not make, runs the script tick for the whole set, and the log says which.

4: `GSObjectivePresence.feed_fn` (optional, `(sim, objectives) -> PackedInt32Array` or null): a game that keeps its players in GameSpice Sim's `GSSimWorld` answers with `begin_objectives` (GameSpice Sim API 65), so the native tick no longer asks for the living and passes them over. Null, or no `feed_fn`, is the old way. It only matters with `native_enabled` on.

5: `GSObjectivePresence.flag_step_fn` (optional, `(flags, from, tick) -> int`) and `GSObjectiveManager.advance_flags(tick) -> bool`: a game that keeps its players in `GSSimWorld` answers with `step_flags` (GameSpice Sim API 73), and `GSObjectiveCtf` runs a tick in which nobody takes, drops, returns or scores a flag in that one call. Every other tick is the script's, as before. Independent of `native_enabled`.
