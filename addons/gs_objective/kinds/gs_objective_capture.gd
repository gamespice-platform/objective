class_name GSObjectiveCapture
extends GSObjective

## A control point. [member GSObjective.progress] is how far the current capture is.
##
## This is the long-standing capture-area think rewritten in ticks — the shape of it,
## and every one of its decisions, because between the class-based objective shooters,
## the wartime ones and the domination modes there are twenty years of play behind
## them:
##
## - [b]More cappers capture faster, with diminishing returns.[/b] The nth player adds
##   [code]1/n[/code] of a player's worth, so the rate for n is the harmonic number
##   H(n) = 1 + 1/2 + 1/3 … A second player is worth half a player, and a fifth is
##   worth a fifth, which is what stops a point being a headcount.
## - [b]Two teams at once pauses it[/b] (or breaks it — see
##   [member GSObjectiveRules.block_style]), and the defender who did it gets credit
##   only if the capture was at least half done.
## - [b]An abandoned capture decays[/b] rather than snapping back, over
##   [member GSObjectiveRules.deteriorate_ticks], six times faster in overtime.
## - [b]A neutral point being taken by the wrong team runs backwards[/b], which is what
##   makes a contested neutral point a tug of war rather than a coin flip.
##
## [b]One deliberate departure from the original, and it is the exported field.[/b] Its
## total capture time is [code]capTime * 2 * requiredPlayers[/code], so a point whose
## map file says ten seconds takes twenty with one player and twenty-seven with two
## required. That is a trap in a field a mapper reads: the number in the document is
## not the number on the clock. Here [member GSObjectiveDef.capture_ticks] means what
## it says — the time with [member GSObjectiveDef.capture_required] cappers on it —
## and the total is scaled by H(required) so the curve above is unchanged. The suite
## checks both halves of that: the quoted count takes the quoted time, and each extra
## capper is worth 1/n.

## Ticks of capture still to do. Counted down, so 0 is captured.
var _remaining: float = 0.0

## Total for this attempt. Depends on the capping team's required count.
var _total: float = 1.0

var _capturing_team: int = 0

## Bumped every time a capture starts, so a blocker cannot be credited twice for one
## attempt. The original keeps the same counter for the same reason.
var _attempt: int = 0

var _blocked: bool = false

## key -> the attempt number they were last credited a block for.
var _block_credit: Dictionary = {}

## No capture may start before this tick. Zero when there is no recovery period.
var _recovery_until: int = 0

var _last_fraction: float = -1.0


func _init(p_def: GSObjectiveDef = null) -> void:
	super(p_def)
	_total = float(maxi(p_def.capture_ticks, 1)) if p_def != null else 1.0
	_remaining = _total


## The harmonic number H(n) — the rate n cappers make progress at, in players.
##
## Static and public because it is the whole curve: a game that wants to show "this
## point will take 12 seconds with the three of you" asks here rather than guessing.
static func rate_for(cappers: int) -> float:
	if cappers <= 0:
		return 0.0
	var sum := 0.0
	for i in range(1, cappers + 1):
		sum += 1.0 / float(i)
	return sum


func progress() -> float:
	if _capturing_team <= 0:
		return 0.0
	return clampf(1.0 - (_remaining / maxf(_total, 1.0)), 0.0, 1.0)


func progressing_team() -> int:
	return _capturing_team


func is_blocked() -> bool:
	return _blocked


func capturing_team() -> int:
	return _capturing_team


## Ticks this capture would take from scratch, for a given number of cappers.
func ticks_for(cappers: int, team: int = 0) -> float:
	var required := def.capture_required if def != null else 1
	var quoted := float(maxi(def.capture_ticks, 1)) if def != null else 1.0
	if def != null and not def.capture_scales_with_players:
		return quoted
	var total := quoted * rate_for(required)
	var rate := rate_for(cappers)
	if rate <= 0.0:
		return INF
	var _unused := team
	return total / rate


func _reset() -> void:
	_capturing_team = 0
	_remaining = _total
	_blocked = false
	_block_credit.clear()
	_recovery_until = 0
	_last_fraction = -1.0


func _to_wire(out: Dictionary) -> void:
	out["c"] = _capturing_team
	out["b"] = _blocked
	out["r"] = _remaining
	out["tt"] = _total


func _apply_wire(w: Dictionary) -> void:
	_capturing_team = int(w.get("c", _capturing_team))
	_blocked = bool(w.get("b", _blocked))
	_remaining = float(w.get("r", _remaining))
	_total = float(w.get("tt", _total))


func describe_lines() -> PackedStringArray:
	var out := super()
	if _capturing_team > 0:
		out.append(
			"    capturing by team %d, %.0f%%%s, %d ticks left of %d"
				% [
					_capturing_team,
					progress() * 100.0,
					" (BLOCKED)" if _blocked else "",
					int(_remaining),
					int(_total),
				]
		)
	return out
