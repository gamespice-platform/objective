extends Node

## The same seeded matches of capture the flag through two [GSObjectiveCtf]s, one with its quiet ticks in GameSpice Sim's
## [code]GSSimWorld.step_flags[/code] and one through the whole tick: every wire row, signal and score must be equal. The last line says
## how many ticks ran natively, 0 without the library.

const TICKS := 12000
const PEOPLE := 12
const TEAM_COLUMN := 0
const FIRST_ID := 700

var _at := {}
var _alive := {}
var _team := {}
var _logs: Array[PackedStringArray] = [PackedStringArray(), PackedStringArray()]
var _sides: Array[GSObjectiveCtf] = []
var _state: Object = null
var _world: Object = null
var _slots := {}
var _stepped := 0
var _asked := 0


func _ready() -> void:
	seed(20261224)
	for i in PEOPLE:
		var key := str(FIRST_ID + i)
		_at[key] = Vector3.ZERO
		_alive[key] = true
		_team[key] = 1 + i % 2
	_people()
	var wrong := 0
	for own_stand: bool in [true, false]:
		for side in 2:
			_sides.append(_match(side, own_stand))
		for tick in range(1, TICKS + 1):
			_move(tick)
			for ctf in _sides:
				ctf.advance(tick, tick % 1000 > 20)
			if _told(0) != _told(1):
				wrong += 1
				printerr("FLAGS PARITY own_stand=%s tick %d\n native %s\n script %s" % [own_stand, tick, _told(0), _told(1)])
				break
		for ctf in _sides:
			ctf.free()
		_sides.clear()
	print("FLAGS PARITY library=%s signals=%d stepped=%d of %d wrong=%d" % [
		_world != null, _logs[1].size(), _stepped, _asked, wrong])
	get_tree().quit(1 if wrong > 0 or (_world != null and _stepped == 0) else 0)


## The people as rows of the player table, with no bodies, so the world asks where each stands.
func _people() -> void:
	if not ClassDB.class_exists(&"GSSimWorld") or not ClassDB.class_has_method(&"GSSimWorld", &"step_flags"):
		return
	var server: Object = ClassDB.instantiate(&"GSSimServerTick")
	server.call(&"configure", 0, 0.4)
	_state = server.call(&"state")
	for key: String in _at:
		_slots[key] = _state.call(&"add", int(key))
	_world = ClassDB.instantiate(&"GSSimWorld")
	_world.call(&"bind_players", _state)


func _match(side: int, own_stand: bool) -> GSObjectiveCtf:
	var ctf := GSObjectiveCtf.new()
	ctf.presence = GSObjectivePresence.of(
		func() -> PackedStringArray: return PackedStringArray(_at.keys()),
		func(key: String) -> Vector3: return _at[key],
		func(key: String) -> int: return _team[key],
		func(key: String) -> bool: return _alive[key])
	ctf.rules = GSObjectiveCtfRules.new()
	ctf.rules.return_sec = 4
	ctf.rules.capture_limit = 0
	ctf.rules.time_limit_sec = 0
	add_child(ctf)
	var res := ctf.setup({1: Vector3(-12, 0, 0), 2: Vector3(12, 0, 0)})
	if not res.ok:
		printerr("FLAGS PARITY setup: ", res)
	if not own_stand:
		# A capture point apart from the stand, so a carrier has progress to tell.
		for flag in ctf.flags():
			flag.def.flag_capture_at_own_stand = false
			flag.def.flag_capture_area = GSObjectiveArea.sphere(-flag.def.area.centre, 3.0)
	for what: StringName in [&"captured", &"flag_event", &"ended"]:
		ctf.connect(what, func(a: Variant = null, b: Variant = null, c: Variant = null) -> void:
			_logs[side].append("%s %s %s %s" % [what, a, b, c]))
	ctf.manager.objective_progressed.connect(func(a: Variant = null, b: Variant = null, c: Variant = null) -> void:
		_logs[side].append("progressed %s %s %s" % [a, b, c]))
	if side == 0 and _world != null:
		var keys := PackedStringArray(_at.keys())
		var ids := PackedInt64Array()
		for key in keys:
			var _ok := ids.append(int(key))
		if not bool(_world.call(&"set_flags", ctf.flags(), ids, keys)):
			printerr("FLAGS PARITY the world took no flags")
		ctf.presence.flag_step_fn = _step
	return ctf


func _step(flags: Array, from: int, tick: int) -> int:
	var got := int(_world.call(&"step_flags", flags, from, tick, func(id: int) -> Vector3: return _at[str(id)]))
	if from == 0:
		_asked += 1
		_stepped += int(got >= 0)
	return got


func _told(side: int) -> String:
	return var_to_str([_sides[side].manager.to_wire(), _sides[side].scores, _logs[side]])


## Everybody walks at random with a pull to the far base and home again; some die, drop what they carry and come back.
func _move(tick: int) -> void:
	for key: String in _at:
		var pull := 0.15 if (tick / 200 + int(key)) % 2 == 0 else -0.15
		var step := Vector3(pull + randf_range(-0.4, 0.4), 0.0, randf_range(-0.4, 0.4))
		_at[key] = ((_at[key] as Vector3) + step).clamp(Vector3(-15, 0, -8), Vector3(15, 0, 8))
		if randf() < 0.003:
			_alive[key] = not _alive[key]
			if not _alive[key] and randf() < 0.8:
				for ctf in _sides:
					ctf.player_died(key)
		if randf() < 0.0005:
			_team[key] = 3 - int(_team[key])
		if _state != null:
			var slot: int = _slots[key]
			_state.call(&"write_vitals", slot, _alive[key], 100.0 if _alive[key] else 0.0, 100.0, 0.0, 1)
			_state.call(&"write_from", slot, TEAM_COLUMN, PackedFloat64Array([float(_team[key])]))
