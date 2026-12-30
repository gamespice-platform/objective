<p align="right"><a href="../README.md">← Back to README</a></p>

# API levels

What each `GSObjectiveApi.LEVEL` added; the rule for bumping is on `GSAddonApi`.

1: everything before `gs_objective_api.gd` existed (an absent file reads as 1).

2: `GSObjectivePresence.living_fn` (optional, `() -> [PackedStringArray keys, PackedVector3Array positions]` of the living) and `living()`; the CTF flag poll and `counts_in` ask it once a tick instead of per player per flag, and fall back to the per-player callables when it is unset or returns a bad shape. `GSObjectiveSet.flags()` returns one shared, read-only array per rebuild (duplicate it before changing it).

3: `GSObjectiveSet.revision` (rises with every `rebuild`) and `gates_are_own()`; `runtime/gs_objective_native.gd`. `GSObjectiveManager.advance` runs the kinds in GameSpice Sim's `GSSimObjectives`, always: there is no script tick to fall back to, and without the library nothing ticks (logged once). An objective's signals fire after its whole step is written, not midway. An objective whose script overrides `advance`, `touch`, `capture` or the team gate is asked for that step only; an override native cannot ask is an error in the log.

4: `GSObjectivePresence.feed_fn` (optional, `(sim, objectives) -> PackedInt32Array` or null): a game that keeps its players in GameSpice Sim's `GSSimWorld` answers with `begin_objectives` (GameSpice Sim API 65), so the native tick no longer asks for the living and passes them over. Null, or no `feed_fn`, is the old way.

5: `GSObjectivePresence.flag_step_fn` (optional, `(flags, from, tick) -> int`) and `GSObjectiveManager.advance_flags(tick) -> bool`: a game that keeps its players in `GSSimWorld` answers with `step_flags` (GameSpice Sim API 73), and `GSObjectiveCtf` runs a tick in which nobody takes, drops, returns or scores a flag in that one call. Every other tick is `GSSimObjectives.run_tick`'s.

6: `GSObjectiveManager` and `GSObjectiveCtf` tick in GameSpice Sim's `GSSimObjectiveTick` (its API 365), signals included; `runtime/gs_objective_native.gd` is gone. A manager without that class stands still and the log says so once.
