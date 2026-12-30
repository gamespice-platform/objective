extends RefCounted

## GameSpice Objective's API level. The rule for bumping it is on [GSAddonApi].
##
## LEVEL rises by one for anything a game could call that did not exist before. OLDEST is
## raised to LEVEL when something a game could have called is removed or changes meaning,
## because every pack built before that no longer compiles against this addon.

# 1: everything before this file existed (an absent file reads as 1).
# 2: GSObjectivePresence.living_fn (optional, `() -> [PackedStringArray keys, PackedVector3Array positions]` of the
#    living) and living(); the CTF flag poll and counts_in ask it once a tick instead of per player per flag.
# 3: GSObjectiveSet.revision and gates_are_own(); runtime/gs_objective_native.gd (GSSimObjectives; since 2026-12 the only tick, with no script twin).
# 4: GSObjectivePresence.feed_fn (optional): the native tick's living, from the game's own native rows.
# 5: GSObjectivePresence.flag_step_fn (optional) and GSObjectiveManager.advance_flags: quiet flag ticks run natively.
# 6: the tick is GameSpice Sim's GSSimObjectiveTick (its API 365); runtime/gs_objective_native.gd is gone.
const LEVEL := 6
const OLDEST := 1
