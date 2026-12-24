extends RefCounted

## The objectives' tick in GameSpice Sim ([code]GSSimObjectives[/code]) when its library is installed. The script
## objects stay the state: each tick reads them, runs the kinds' own rules natively and writes back what changed, so a
## touch, a drop, a wire or a reset needs no telling and the switch may move mid-round. Same results, to the bit.
##
## An objective's signals fire once its whole tick is written, where the script fires them midway; the next objective
## still sees what a handler did. A set, kind, def, area, rules or presence with a script of its own, or a
## [member GSObjective.team_gate] the set did not make, runs the script tick, and the log says which.

const CLASS := &"GSSimObjectives"
const API := 2
## [code]GSSimWorld.step_flags[/code]'s bit for "the flag before this place has progress to tell".
const FLAG_PROGRESSED := 1 << 16
static var _kinds: Array[Script] = [
	GSObjectiveCapture, GSObjectiveBomb, GSObjectivePayload, GSObjectiveFlag, GSObjectiveRescue, GSObjectiveHoldout,
]

## Off, the default: the script tick, from the next one. The results are the same, but reading and writing the script
## objects every tick costs more than it saves: with 12 bots, 112 us against 68 in capture the flag and 357 against 288
## in king of the hill. With `GSObjectivePresence.feed_fn` and 32 players: 155 us against 244 with all of them on the hill, 39
## against 29 with nobody there, 45 against 21 in capture the flag. So a game turns it on where it counts people in areas;
## for flags it sets `GSObjectivePresence.flag_step_fn` instead, which needs no copying and does not depend on this.
static var native_enabled: bool = false

var _sim: Object = null
var _set: GSObjectiveSet = null
var _presence: GSObjectivePresence = null
var _rules: GSObjectiveRules = null
var _revision := -1
## The set [member _flags_run] was answered for: whether [method step_flags] may move it.
var _flags_set: GSObjectiveSet = null
var _flags_presence: GSObjectivePresence = null
var _flags_rules: GSObjectiveRules = null
var _flags_revision := -1
var _flags_run := false
## Whether the last [method step_flags] stopped short: the flags after its answer, and the captures, are the script's.
var flags_left := false


## Advances every objective of [param objectives]. Returns how many are done: fewer than all of them when the rest are the
## script's to do.
func run(objectives: GSObjectiveSet, tick: int, presence: GSObjectivePresence, rules: GSObjectiveRules) -> int:
	if objectives != _set or objectives.revision != _revision or presence != _presence or rules != _rules:
		_attach(objectives, presence, rules)
	if _sim == null:
		return 0
	if not objectives.gates_are_own():
		_leave("an objective has a team_gate of the game's own")
		return 0

	var all := objectives.objectives
	var sim := _sim
	var i := 0
	while i < all.size():
		if not _feed(sim, all, presence, rules):
			_leave("GameSpice Sim could not read the objectives")
			return i
		var next := int(sim.call(&"run_from", i, tick))  # perf-lint: allow dynamic_call GameSpice Sim is optional, so its class is not typed
		if next < 0:
			_leave("GameSpice Sim did not run the objectives")
			return i
		i = next
		for e: Dictionary in sim.call(&"take_events"):  # perf-lint: allow dynamic_call GameSpice Sim is optional, so its class is not typed
			_say(all[int(e["objective"])], e, presence)
			if objectives.revision != _revision:
				return all.size()  # A handler rebuilt the set.
	return all.size()


## A tick of flags alone through [member GSObjectivePresence.flag_step_fn], touches and captures looked for. Returns how many
## flags have had it, or -1 for none, with the whole tick, touches included, the script's to do. [member flags_left] when a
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
	for obj in objectives.objectives:
		if obj.def == null or obj.def.kind != GSObjectiveDef.Kind.FLAG or obj.def.wins_round:
			return false
	var why := _own_script(objectives, presence, rules)
	if why != "":
		GSLog.warn("objective", "the flags run in script: %s" % why)  # perf-lint: allow string_build once a set
	return why == "" and not objectives.objectives.is_empty()


func _attach(objectives: GSObjectiveSet, presence: GSObjectivePresence, rules: GSObjectiveRules) -> void:
	_set = objectives
	_revision = objectives.revision
	_presence = presence
	_rules = rules
	_sim = null
	var why := _own_script(objectives, presence, rules)
	if why != "":
		_leave(why)
		return
	if not ClassDB.class_exists(CLASS) or not ClassDB.can_instantiate(CLASS):
		return
	var sim: Object = ClassDB.instantiate(CLASS)
	if int(sim.call(&"api_level")) < API:
		_leave("the GameSpice Sim library is older than this addon needs")
		return
	var defs: Array[GSObjectiveDef] = []
	for obj in objectives.objectives:
		defs.append(obj.def)
	if not bool(sim.call(&"set_defs", defs)):
		_leave("GameSpice Sim could not read the definitions")
		return
	_sim = sim
	GSLog.info("objective", "the objectives run in GameSpice Sim", {"count": defs.size()})


func _leave(why: String) -> void:
	_sim = null
	GSLog.warn("objective", "the objectives run in script: %s" % why, {})


## What has a script of its own, which the native tick would not run. Empty for none.
static func _own_script(objectives: GSObjectiveSet, presence: GSObjectivePresence, rules: GSObjectiveRules) -> String:
	if objectives.get_script() != GSObjectiveSet:
		return "the set has its own script"
	if presence.get_script() != GSObjectivePresence:
		return "the presence has its own script"
	if rules.get_script() != GSObjectiveRules:
		return "the rules have their own script"
	for obj in objectives.objectives:
		var def := obj.def
		if def == null or def.get_script() != GSObjectiveDef or obj.get_script() != _kinds[def.kind]:
			return "objective '%s' has its own script" % obj.id()
		for area: GSObjectiveArea in [def.area, def.flag_capture_area, def.rescue_area]:
			if area != null and area.get_script() != GSObjectiveArea:
				return "an area of objective '%s' has its own script" % obj.id()
		if obj is GSObjectiveHoldout and (obj as GSObjectiveHoldout).linked != objectives.objective(def.holdout_owner_of):
			return "holdout '%s' is linked to another objective" % obj.id()
	return ""


## The objects, the living, and the team and values of those the tick counts or follows.
static func _feed(sim: Object, all: Array[GSObjective], presence: GSObjectivePresence, rules: GSObjectiveRules) -> bool:
	if not bool(sim.call(&"set_rules", rules)):  # perf-lint: allow dynamic_call GameSpice Sim is optional, so its class is not typed
		return false
	var keys := PackedStringArray()
	var places := PackedInt32Array()
	var fed: Variant = presence.feed_fn.call(sim, all) if presence.feed_fn.is_valid() else null  # perf-lint: allow dynamic_call one callable a tick, in place of a pass over every player
	if fed is PackedInt32Array and bool(sim.call(&"ready")):  # perf-lint: allow dynamic_call GameSpice Sim is optional, so its class is not typed
		places = fed
		if not places.is_empty():
			keys = sim.call(&"keys_at", places)  # perf-lint: allow dynamic_call GameSpice Sim is optional, so its class is not typed
	else:
		var living := presence.living()
		var all_keys: PackedStringArray = living[0]
		places = sim.call(&"begin", all, all_keys, living[1])  # perf-lint: allow dynamic_call GameSpice Sim is optional, so its class is not typed
		for place in places:
			keys.append(all_keys[place])
	if not bool(sim.call(&"ready")):  # perf-lint: allow dynamic_call GameSpice Sim is optional, so its class is not typed
		return false
	if not places.is_empty():
		var rows := PackedInt32Array()
		for key in keys:
			var team := presence.team_of(key)
			var captures := team > 0 and presence.may_capture(key)
			var blocks := team > 0 and not captures and presence.may_block(key)
			rows.append(team)
			rows.append(presence.value_of(key) if captures or blocks else 0)
			rows.append(int(captures))
			rows.append(int(blocks))
		sim.call(&"set_rows", places, rows)  # perf-lint: allow dynamic_call GameSpice Sim is optional, so its class is not typed
	for key: String in sim.call(&"absent"):  # perf-lint: allow dynamic_call GameSpice Sim is optional, so its class is not typed
		if presence.is_alive(key):
			sim.call(&"add_person", key, presence.position_of(key), presence.team_of(key))  # perf-lint: allow dynamic_call GameSpice Sim is optional, so its class is not typed
	return true


## One native event as the objective's own signal.
static func _say(obj: GSObjective, e: Dictionary, presence: GSObjectivePresence) -> void:  # perf-lint: allow untyped_array GameSpice Sim hands its events over as plain dictionaries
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
			obj.event.emit(what, _data(obj, what, team, by, e))


static func _data(obj: GSObjective, what: StringName, team: int, by: String, e: Dictionary) -> Dictionary:  # perf-lint: allow untyped_array GameSpice Sim hands its events over as plain dictionaries
	var value := float(e["value"])
	var follower := str(e["follower"])
	match what:
		&"dropped":
			if obj is GSObjectiveFlag:
				return {"by": by, "at": e["at"], "returns_in": (obj as GSObjectiveFlag).return_left}
			return {"by": by, "at": e["at"]}
		&"returned":
			return {"by": by, "from": ""}  # Only a dropped flag comes home by itself, and nobody carries that.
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
