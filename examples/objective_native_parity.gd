extends Node

## The same seeded match through two managers, one ticked by GameSpice Sim and one in script: every wire row and every
## signal must be equal. Without the library both are script, and the last line says so.

const Native := preload("../addons/gs_objective/runtime/gs_objective_native.gd")
const TICKS := 6000
const PEOPLE := 12
const SAID: Array[StringName] = [
	&"objective_completed", &"objective_started", &"objective_interrupted", &"objective_blocked",
	&"objective_progressed", &"objective_event", &"all_captured", &"round_objective_met",
]

var _at := {}
var _alive := {}
var _logs: Array[PackedStringArray] = [PackedStringArray(), PackedStringArray()]
var _sides: Array[GSObjectiveManager] = []


func _ready() -> void:
	seed(20261223)
	for i in PEOPLE:
		_at[str(i)] = Vector3.ZERO
		_alive[str(i)] = true
	for side in 2:
		_sides.append(_manager(side))
	var wrong := 0
	for tick in range(1, TICKS + 1):
		_move(tick)
		for side in 2:
			Native.native_enabled = side == 0
			_sides[side].advance(tick)
		if var_to_str(_sides[0].to_wire()) != var_to_str(_sides[1].to_wire()) or _logs[0] != _logs[1]:
			wrong += 1
			if wrong <= 3:
				printerr("NATIVE PARITY tick %d\n native %s %s\n script %s %s" % [
					tick, _sides[0].to_wire(), _logs[0], _sides[1].to_wire(), _logs[1]])
			break
	print("NATIVE PARITY library=%s signals=%d wrong=%d" % [
		ClassDB.class_exists(Native.CLASS), _logs[1].size(), wrong])
	get_tree().quit(1 if wrong > 0 else 0)


func _manager(side: int) -> GSObjectiveManager:
	var m := GSObjectiveManager.new()
	m.presence = GSObjectivePresence.of(
		func() -> PackedStringArray: return PackedStringArray(_at.keys()),
		func(key: String) -> Vector3: return _at[key],
		func(key: String) -> int: return 1 + int(key) % 2,
		func(key: String) -> bool: return _alive[key])
	add_child(m)
	var res := m.setup(_defs())
	if not res.ok:
		printerr("NATIVE PARITY setup: ", res)
	m.set_live(true)
	for what in SAID:
		var log_to := _logs
		m.connect(what, func(a: Variant = null, b: Variant = null, c: Variant = null) -> void:
			log_to[side].append("%s %s %s %s" % [what, a, b, c]))
	return m


func _defs() -> Array[GSObjectiveDef]:
	var hill := GSObjectiveDef.capture(&"hill", GSObjectiveArea.cylinder(Vector3.ZERO, 4.0, 3.0), 128)
	var clock := GSObjectiveDef.holdout(&"clock", 640)
	clock.holdout_owner_of = &"hill"
	clock.area = hill.area
	var red := GSObjectiveDef.flag(&"red", GSObjectiveArea.sphere(Vector3(-12, 0, 0), 2.0), 1)
	red.flag_capture_area = GSObjectiveArea.sphere(Vector3(12, 0, 0), 3.0)
	red.flag_return_ticks = 200
	var blue := GSObjectiveDef.flag(&"blue", GSObjectiveArea.sphere(Vector3(12, 0, 0), 2.0), 2)
	blue.flag_capture_area = GSObjectiveArea.sphere(Vector3(-12, 0, 0), 3.0)
	blue.flag_return_ticks = 200
	return [hill, clock, red, blue]


## Everybody walks at random, some die and come back; both sides are told of a death and of a flag touched alike.
func _move(tick: int) -> void:
	for key: String in _at:
		var step := Vector3(randf_range(-1.0, 1.0), 0.0, randf_range(-1.0, 1.0))
		_at[key] = ((_at[key] as Vector3) + step).clamp(Vector3(-15, 0, -6), Vector3(15, 0, 6))
		if randf() < 0.002:
			_alive[key] = not _alive[key]
	for m in _sides:
		for flag in m.objectives.flags():
			if flag.carrier != "" and not _alive[flag.carrier]:
				var _dropped := flag.drop(_at[flag.carrier])
			for key: String in _at:
				if _alive[key] and (_at[key] as Vector3).distance_to(flag.at) < flag.def.flag_touch_radius:
					var _touched := flag.touch(key, m.presence)
		if tick % 3000 == 0:
			m.reset_round()
			m.set_live(true)
