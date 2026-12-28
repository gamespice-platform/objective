extends RefCounted

## The objectives' tick, in GameSpice Sim ([code]GSSimObjectives.run_tick[/code]). The script objects stay the state: one
## call reads them, the rules and the people, runs flag touches, every kind's own rules and flag captures, and writes
## back what changed. An objective's signals fire once its step is written, and the next step sees what a handler did.
##
## A script of the game's own is asked where it overrides one of the hooks below, and the rest of the tick stays native.
## There is no script version: without the library the objectives stand still, and the log says so once.

const CLASS := &"GSSimObjectives"
const WITHOUT := "objectives do not progress"
## [code]GSSimWorld.step_flags[/code]'s bit for "the flag before this place has progress to tell".
const FLAG_PROGRESSED := 1 << 16
## What a script has of its own for one objective, as [code]run_tick[/code] reads it.
const OWN_TOUCH := 1
const OWN_TICK := 2
const OWN_CAPTURE := 4
const OWN_TEAMS := 8
const TOUCH_HOOKS: PackedStringArray = ["touch"]
const TICK_HOOKS: PackedStringArray = ["advance", "_advance", "_on_not_live"]
const CAPTURE_HOOKS: PackedStringArray = ["capture", "may_capture", "capture_area_for"]
const TEAM_HOOKS: PackedStringArray = ["team_allowed"]
const DEF_HOOKS: PackedStringArray = ["may_be_taken_by"]
## Methods the native tick has its own version of and cannot ask: an override of one is an error, never ignored in silence.
const CLOSED_KIND: PackedStringArray = [
	"_announce", "_maybe_start", "_total_for", "_handle_contest", "_break", "_actor_still_valid", "_arm", "_burn",
	"_defused", "_defended", "_latch", "_teams_running", "rate_for",
]
const CLOSED_DEF: PackedStringArray = ["gradient_at", "path_length", "point_at"]
const CLOSED_AREA: PackedStringArray = ["contains", "moved_to"]
const CLOSED_RULES: PackedStringArray = ["decay_per_tick", "payload_fraction"]

static var _kinds: Array[Script] = [
	GSObjectiveCapture, GSObjectiveBomb, GSObjectivePayload, GSObjectiveFlag, GSObjectiveRescue, GSObjectiveHoldout,
]

## The scripts [method _complain] has looked at.
static var _told: Dictionary[Script, bool] = {}

var _sim: RefCounted = null
var _set: GSObjectiveSet = null
var _revision := -1
var _own := PackedByteArray()
## The set [member _flags_run] was answered for: whether [method step_flags] may move it.
var _flags_set: GSObjectiveSet = null
var _flags_presence: GSObjectivePresence = null
var _flags_rules: GSObjectiveRules = null
var _flags_revision := -1
var _flags_run := false
## Whether the last [method step_flags] stopped short: the flags after its answer, and the captures, are [method run]'s.
var flags_left := false


## One tick of [param objectives]: flag touches where [param touches], then every objective from [param first] on, then
## flag captures.
func run(
	objectives: GSObjectiveSet, tick: int, presence: GSObjectivePresence, rules: GSObjectiveRules, touches := false, first := 0
) -> void:
	if objectives != _set or objectives.revision != _revision:
		_attach(objectives)
	var all := objectives.objectives
	if _sim == null or all.is_empty():
		return
	var made: Array[Callable] = []
	if objectives.get_script() == GSObjectiveSet:
		made = objectives._gates  # A set with a script of its own may answer owns_all itself, so its gates are asked.
	_complain(rules, GSObjectiveRules, CLOSED_RULES)
	var count := all.size()
	var step := 0 if touches else count + first
	while step < count * 3:
		var next := _step(_sim, all, presence, rules, _own, made, step, tick)
		if next == -1:
			return
		if next < -1:
			step = -2 - next
			_script_step(all[step % count], 0 if step < count else (1 if step < count * 2 else 2), tick, presence, rules, objectives)
			next = step + 1
		if objectives.revision != _revision:
			return  # A handler rebuilt the set.
		step = next


## One objective's own tick, for a caller of [method GSObjective.advance] and an override that calls [code]super[/code].
static func run_alone(obj: GSObjective, tick: int, presence: GSObjectivePresence, rules: GSObjectiveRules) -> void:
	var sim := GSNativeHooks.make(CLASS, WITHOUT)
	if sim == null:
		return
	var all: Array[GSObjective] = [obj]
	if obj is GSObjectiveHoldout and (obj as GSObjectiveHoldout).linked != null:
		all.push_front((obj as GSObjectiveHoldout).linked)
	var own := PackedByteArray()
	for each in all:
		own.append((_own_of(each) & OWN_TEAMS) | OWN_CAPTURE)
	if _define(sim, all):
		var _next := _step(sim, all, presence, rules, own, [], all.size() * 2 - 1, tick)


## Runs from [param step] on until something is said, and says it. Returns the step to go on at, -1 for a tick that could
## not be run, or [code]-2 - step[/code] for a step the script has its own version of.
static func _step(
	sim: RefCounted, all: Array[GSObjective], presence: GSObjectivePresence, rules: GSObjectiveRules, own: PackedByteArray,
	made: Array[Callable], step: int, tick: int
) -> int:
	var presence_own: bool = presence.get_script() != GSObjectivePresence
	var next := int(sim.call(&"run_tick", all, presence, presence_own, rules, own, made, step, tick))  # perf-lint: allow dynamic_call one call a tick, and one more after each step that said something
	if next == -1:
		GSLog.error("objective", "GameSpice Sim could not read the objectives", {"count": all.size()})
		return next
	if next < 0:
		return next
	var captured := false
	for e: Dictionary in sim.call(&"take_events"):  # perf-lint: allow dynamic_call GameSpice Sim's classes are not typed
		captured = captured or e["what"] == &"captured"
		_say(all[int(e["objective"])], e, presence, captured)
	return next


## The step of a tick a game's script overrides.
static func _script_step(
	obj: GSObjective, phase: int, tick: int, presence: GSObjectivePresence, rules: GSObjectiveRules, objectives: GSObjectiveSet
) -> void:
	if phase == 1:
		obj.advance(tick, presence, rules)
		return
	var flag := obj as GSObjectiveFlag
	if flag == null:
		return
	if phase == 0:
		_touch(flag, presence, objectives.flags())
	elif flag.state == GSObjectiveFlag.State.CARRIED:
		var target := flag.capture_area_for(flag.progressing_team(), objectives.flags())
		if target != null and target.contains(presence.position_of(flag.carrier)) and flag.may_capture(objectives.flags()).ok:
			var _res := flag.capture(flag.carrier)


## Offers a flag whose script has its own [method GSObjectiveFlag.touch] to everybody in reach who carries none.
static func _touch(flag: GSObjectiveFlag, presence: GSObjectivePresence, flags: Array[GSObjectiveFlag]) -> void:
	var living := presence.living()
	var keys: PackedStringArray = living[0]
	var at: PackedVector3Array = living[1]
	var carriers := PackedStringArray()
	for other in flags:
		if other.state == GSObjectiveFlag.State.CARRIED:
			carriers.append(other.carrier)
	for i in keys.size():
		if at[i].distance_to(flag.at) > flag.def.flag_touch_radius or carriers.has(keys[i]):
			continue
		if flag.touch(keys[i], presence).ok:
			return


## A tick of flags alone through [member GSObjectivePresence.flag_step_fn], touches and captures looked for. Returns how many
## flags have had it, or -1 for none, with the whole tick, touches included, [method run]'s to do. [member flags_left] when a
## handler of [signal GSObjective.progressed] gave the rest of the tick something to do.
func step_flags(objectives: GSObjectiveSet, tick: int, presence: GSObjectivePresence, rules: GSObjectiveRules) -> int:
	if objectives != _flags_set or objectives.revision != _flags_revision or presence != _flags_presence or rules != _flags_rules:
		_flags_set = objectives
		_flags_revision = objectives.revision
		_flags_presence = presence
		_flags_rules = rules
		_flags_run = _steps_flags(objectives, presence, rules)
	if not _flags_run:
		return -1
	var all := objectives.objectives
	flags_left = false
	var next := 0
	while true:
		var got := int(presence.flag_step_fn.call(all, next, tick))  # perf-lint: allow dynamic_call one callable a tick, in place of a pass over every player and flag
		if got < 0:
			flags_left = next > 0
			return next if flags_left else -1
		next = got & 0xFFFF
		if got & FLAG_PROGRESSED == 0:
			return next
		var flag := all[next - 1] as GSObjectiveFlag
		flag.progressed.emit(flag._last_fraction, flag._carrier_team)  # perf-lint: allow emit_in_loop only for a flag whose progress moved half a percent
		if objectives.revision != _flags_revision:
			flags_left = true
			return objectives.objectives.size()  # A handler rebuilt the set.
	return next


static func _steps_flags(objectives: GSObjectiveSet, presence: GSObjectivePresence, rules: GSObjectiveRules) -> bool:
	if objectives.objectives.is_empty() or presence.get_script() != GSObjectivePresence or not objectives.gates_are_own():
		return false
	_complain(rules, GSObjectiveRules, CLOSED_RULES)
	for obj in objectives.objectives:
		if obj.def == null or obj.def.kind != GSObjectiveDef.Kind.FLAG or obj.def.wins_round or _own_of(obj) != 0:
			return false
	return objectives.get_script() == GSObjectiveSet


func _attach(objectives: GSObjectiveSet) -> void:
	_set = objectives
	_revision = objectives.revision
	_own.clear()
	_sim = GSNativeHooks.make(CLASS, WITHOUT)
	if _sim == null:
		return
	for obj in objectives.objectives:
		_own.append(_own_of(obj))
	if not _define(_sim, objectives.objectives):
		_sim = null


static func _define(sim: RefCounted, all: Array[GSObjective]) -> bool:
	if not sim.has_method(&"run_tick"):
		GSLog.error("objective", "GameSpice Sim is older than this addon needs: %s" % WITHOUT, {})
		return false
	var defs: Array[GSObjectiveDef] = []
	for obj in all:
		defs.append(obj.def)
	if bool(sim.call(&"set_defs", defs)):
		return true
	GSLog.error("objective", "GameSpice Sim could not read the definitions: %s" % WITHOUT, {"count": defs.size()})
	return false


## Which steps of [param obj] its script, or its definition's, overrides.
static func _own_of(obj: GSObjective) -> int:
	var own := 0
	var stock: Script = GSObjective
	for kind in _kinds:
		if is_instance_of(obj, kind):
			stock = kind
	var script: Script = obj.get_script()
	if script != stock:
		_complain(obj, stock, CLOSED_KIND)
		if not GSNativeHooks.overrides(script, stock, TICK_HOOKS).is_empty():
			own |= OWN_TICK
		if not GSNativeHooks.overrides(script, stock, TEAM_HOOKS).is_empty():
			own |= OWN_TEAMS
		if stock == GSObjectiveFlag:
			if not GSNativeHooks.overrides(script, stock, TOUCH_HOOKS).is_empty():
				own |= OWN_TOUCH
			if not GSNativeHooks.overrides(script, stock, CAPTURE_HOOKS).is_empty():
				own |= OWN_CAPTURE
	var def := obj.def
	if def == null:
		return own
	if def.get_script() != GSObjectiveDef:
		_complain(def, GSObjectiveDef, CLOSED_DEF)
		if not GSNativeHooks.overrides(def.get_script(), GSObjectiveDef, DEF_HOOKS).is_empty():
			own |= OWN_TEAMS
	for area: GSObjectiveArea in [def.area, def.flag_capture_area, def.rescue_area]:
		if area != null:
			_complain(area, GSObjectiveArea, CLOSED_AREA)
	return own


static func _complain(object: Object, stock: Script, closed: PackedStringArray) -> void:
	var script: Script = object.get_script()
	if script == stock or _told.has(script):
		return
	_told[script] = true
	var lost := GSNativeHooks.overrides(script, stock, closed)
	if not lost.is_empty():
		GSLog.error("objective", "the native objective tick does not call these overrides: override advance or _advance", {
			"script": script.resource_path, "methods": ", ".join(lost)})


## One native event as the objective's own signal.
static func _say(obj: GSObjective, e: Dictionary, presence: GSObjectivePresence, captured: bool) -> void:  # perf-lint: allow untyped_array GameSpice Sim hands its events over as plain dictionaries
	var what: StringName = e["what"]
	var team := int(e["team"])
	var by := str(e["by"])
	match what:
		&"completed":
			if obj is GSObjectiveHoldout and obj.def.area != null:
				by = presence.nearest(obj.def.area.centre, 0.0, team)
			obj.completed.emit(team, by)
		&"started":
			obj.started.emit(team, by)
		&"interrupted":
			obj.interrupted.emit(team, StringName(str(e["reason"])))
		&"blocked":
			obj.blocked.emit(by, team)
		&"progressed":
			obj.progressed.emit(float(e["value"]), team)
		&"round_met", &"all_captured":
			pass  # The manager says these itself, on `completed`.
		_:
			obj.event.emit(what, _data(obj, what, team, by, e, captured))


static func _data(obj: GSObjective, what: StringName, team: int, by: String, e: Dictionary, captured: bool) -> Dictionary:  # perf-lint: allow untyped_array GameSpice Sim hands its events over as plain dictionaries
	var value := float(e["value"])
	var follower := str(e["follower"])
	match what:
		&"dropped":
			if obj is GSObjectiveFlag:
				return {"by": by, "at": e["at"], "returns_in": (obj as GSObjectiveFlag).return_left}
			return {"by": by, "at": e["at"]}
		&"returned":
			return {"by": by, "from": by if captured else ""}  # A captured flag comes home from its carrier, any other from the ground.
		&"taken":
			return {"by": by, "team": team}
		&"captured":
			return {"by": by, "team": team, "total": int(value)}
		&"planted":
			return {"by": by, "at": e["at"], "site": String(obj.def.id)}
		&"exploded":
			return {"at": e["at"], "by": by}
		&"defused":
			return {"by": by, "kit": value > 0.0}
		&"plant_cancelled", &"defuse_cancelled":
			return {"by": by, "reason": str(e["reason"])}
		&"checkpoint":
			return {"at": value, "fraction": value / maxf(obj.def.path_length(), 0.0001), "team": team}
		&"released":
			return {"follower": follower, "reason": str(e["reason"])}
		&"rescued":
			return {"follower": follower, "by": by, "total": int(value)}
	return {"by": by}
