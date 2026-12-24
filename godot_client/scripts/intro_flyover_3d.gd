extends Node
class_name IntroFlyover3D

signal flyover_started()
signal flyover_finished(was_skipped: bool)

const GraphicsSettingsScript = preload("res://scripts/graphics_settings_3d.gd")

const DURATION_SEC: float = 3.5

# Drone path safely inside bowl above NW roof edge (22.85m), clear of Jumbotron (-66, -46) & Spider-Cam pod (0, 19.6, -2.5)
const KEY_POS_0: Vector3 = Vector3(-46.0, 25.5, -23.0)
const KEY_POS_1: Vector3 = Vector3(-22.0, 15.2, 14.0)
const KEY_POS_2: Vector3 = Vector3(13.0, 17.5, 31.0)

const KEY_LOOK_0: Vector3 = Vector3(16.0, 4.5, 6.0)
const KEY_LOOK_1: Vector3 = Vector3(6.0, 1.4, -10.0)
const KEY_LOOK_2: Vector3 = Vector3(0.0, 0.9, -2.0)

const KEY_FOV_0: float = 50.0
const KEY_FOV_1: float = 44.0
const KEY_FOV_2: float = 40.0

var enabled: bool = true
var active: bool = false
var elapsed: float = 0.0
var camera_rig: Node = null
var skip_hint: Control = null
var end_pos: Vector3 = Vector3(0.0, 22.0, 38.0)
var end_look: Vector3 = Vector3(0.0, 0.5, 0.0)
var end_fov: float = 38.0

func setup(p_camera_rig: Node, p_skip_hint: Control = null) -> void:
	camera_rig = p_camera_rig
	skip_hint = p_skip_hint
	if skip_hint:
		skip_hint.visible = false

func set_enabled(p_enabled: bool) -> void:
	enabled = p_enabled
	if not enabled and active:
		skip()

func is_enabled() -> bool:
	return enabled

func is_active() -> bool:
	return active

func get_progress() -> float:
	if not active:
		return 1.0
	return clampf(elapsed / DURATION_SEC, 0.0, 1.0)

func start_if_allowed(force_allow_in_headless: bool = false) -> bool:
	if not enabled or camera_rig == null:
		return false
	if not force_allow_in_headless and GraphicsSettingsScript.is_headless():
		return false
	if camera_rig.has_method("get_broadcast_framing"):
		var frame: Dictionary = camera_rig.get_broadcast_framing()
		end_pos = frame.get("pos", end_pos)
		end_look = frame.get("look", end_look)
		end_fov = float(frame.get("fov", end_fov))
	active = true
	elapsed = 0.0
	if skip_hint:
		skip_hint.visible = true
	_apply_at_t(0.0)
	emit_signal("flyover_started")
	return true

func skip() -> void:
	if not active:
		return
	active = false
	elapsed = DURATION_SEC
	if skip_hint:
		skip_hint.visible = false
	if camera_rig and camera_rig.has_method("clear_flyover_override"):
		camera_rig.clear_flyover_override(true)
	emit_signal("flyover_finished", true)

func step(delta: float) -> void:
	if not active:
		return
	elapsed += maxf(0.0, delta)
	var raw_t := clampf(elapsed / DURATION_SEC, 0.0, 1.0)
	_apply_at_t(raw_t)
	if elapsed >= DURATION_SEC:
		active = false
		if skip_hint:
			skip_hint.visible = false
		if camera_rig and camera_rig.has_method("clear_flyover_override"):
			camera_rig.clear_flyover_override(true)
		emit_signal("flyover_finished", false)

func sample_pose(raw_t: float) -> Dictionary:
	var u := clampf(raw_t, 0.0, 1.0)
	# Smooth cinematic S-curve with gentle landing into exact Broadcast framing
	var eased := smoothstep(0.0, 1.0, u)
	var pos := _catmull_rom_vec3(
		KEY_POS_0 + (KEY_POS_0 - KEY_POS_1) * 0.45,
		KEY_POS_0,
		KEY_POS_1,
		KEY_POS_2,
		end_pos,
		eased
	)
	var look := _catmull_rom_vec3(
		KEY_LOOK_0 + (KEY_LOOK_0 - KEY_LOOK_1) * 0.45,
		KEY_LOOK_0,
		KEY_LOOK_1,
		KEY_LOOK_2,
		end_look,
		eased
	)
	var fov := _sample_fov(eased)
	return {"pos": pos, "look": look, "fov": fov}

func _apply_at_t(raw_t: float) -> void:
	if not camera_rig or not camera_rig.has_method("set_flyover_override"):
		return
	var pose := sample_pose(raw_t)
	camera_rig.set_flyover_override(pose["pos"], pose["look"], float(pose["fov"]))

func _sample_fov(t: float) -> float:
	if t < 0.3333:
		return lerpf(KEY_FOV_0, KEY_FOV_1, t / 0.3333)
	elif t < 0.6666:
		return lerpf(KEY_FOV_1, KEY_FOV_2, (t - 0.3333) / 0.3333)
	return lerpf(KEY_FOV_2, end_fov, (t - 0.6666) / 0.3334)

static func _catmull_rom_vec3(
	p_prev: Vector3,
	p0: Vector3,
	p1: Vector3,
	p2: Vector3,
	p3: Vector3,
	t: float
) -> Vector3:
	var seg_t := clampf(t, 0.0, 1.0) * 3.0
	if seg_t <= 1.0:
		return _eval_cr(p_prev, p0, p1, p2, seg_t)
	elif seg_t <= 2.0:
		return _eval_cr(p0, p1, p2, p3, seg_t - 1.0)
	var p_next := p3 + (p3 - p2) * 0.35
	return _eval_cr(p1, p2, p3, p_next, seg_t - 2.0)

static func _eval_cr(a: Vector3, b: Vector3, c: Vector3, d: Vector3, t: float) -> Vector3:
	var t2 := t * t
	var t3 := t2 * t
	return 0.5 * (
		(2.0 * b) +
		(-a + c) * t +
		(2.0 * a - 5.0 * b + 4.0 * c - d) * t2 +
		(-a + 3.0 * b - 3.0 * c + d) * t3
	)

