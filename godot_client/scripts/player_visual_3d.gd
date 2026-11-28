extends Node3D
class_name PlayerVisual3D

const KIT_SHADER: Shader = preload("res://shaders/player_kit.gdshader")
const CHARACTER_GLB_PATH: String = "res://assets/characters/footballer.glb"
const CHARACTER_FBX_PATH: String = "res://assets/models/player.fbx"
const ANIMATIONS_DIR: String = "res://assets/animations/"

const SKIN_PALETTE: Array[Color] = [
	Color(0.92, 0.77, 0.65, 1.0),
	Color(0.84, 0.66, 0.52, 1.0),
	Color(0.72, 0.52, 0.39, 1.0),
	Color(0.55, 0.37, 0.26, 1.0),
	Color(0.39, 0.25, 0.17, 1.0),
	Color(0.89, 0.72, 0.58, 1.0),
]

const ACTION_TIME_SCALES: Dictionary = {
	&"Pass": 2.2,
	&"Shoot": 2.2,
	&"Tackle": 1.9,
	&"GK_Dive_Left": 2.35,
	&"GK_Dive_Right": 2.35,
	&"Celebrate": 1.0,
}

const ACTION_DURATIONS: Dictionary = {
	&"Pass": 0.68,
	&"Shoot": 0.72,
	&"Tackle": 0.85,
	&"GK_Dive_Left": 1.25,
	&"GK_Dive_Right": 1.25,
	&"Celebrate": 1.85,
}

@export var model_yaw_offset_rad: float = PI

@onready var model_pivot: Node3D = $ModelPivot
@onready var fallback_rig: Node3D = $ModelPivot/FallbackRig
@onready var torso_mesh: MeshInstance3D = $ModelPivot/FallbackRig/TorsoMesh
@onready var shorts_mesh: MeshInstance3D = $ModelPivot/FallbackRig/ShortsMesh
@onready var head_mesh: MeshInstance3D = $ModelPivot/FallbackRig/HeadMesh
@onready var facing_cone: MeshInstance3D = $ModelPivot/FallbackRig/FacingCone
@onready var number_label: Label3D = $NumberLabel

var slot_index: int = 0
var is_home: bool = true
var is_gk: bool = false
var using_skinned_model: bool = false

var kit_primary: Color = Color("#1e88e5")
var kit_secondary: Color = Color("#ffffff")
var shorts_color: Color = Color("#f2f4f8")
var skin_tone: Color = Color(0.87, 0.71, 0.58, 1.0)

var smoothed_speed: float = 0.0
var stride_phase: float = 0.0
var playback_speed_mult: float = 1.0
var is_playback_active: bool = true
var has_prev_pos: bool = false
var prev_pos_3d: Vector3 = Vector3.ZERO

var skinned_root: Node3D = null
var anim_player: AnimationPlayer = null
var anim_tree: AnimationTree = null

var fallback_action: StringName = &""
var fallback_action_timer: float = 0.0
var fallback_action_duration: float = 0.5
var current_action_scale: float = 1.6

# Shared asset caches across all 22 players (cleared cleanly in _exit_tree)
static var _cache_initialized: bool = false
static var _active_instances: int = 0
static var _cached_char_scene: PackedScene = null
static var _cached_anim_lib: AnimationLibrary = null
static var _cached_skinned_mat: ShaderMaterial = null
static var _cached_fallback_mat: ShaderMaterial = null
static var _cached_hair_mat: StandardMaterial3D = null
static var _cached_eyelash_mat: StandardMaterial3D = null
static var _warned_missing_clips: bool = false

func _enter_tree() -> void:
	_active_instances += 1

func _exit_tree() -> void:
	_active_instances = maxi(0, _active_instances - 1)
	if _active_instances == 0:
		_clear_shared_cache()

static func _clear_shared_cache() -> void:
	_cache_initialized = false
	_cached_char_scene = null
	_cached_anim_lib = null
	_cached_skinned_mat = null
	_cached_fallback_mat = null
	_cached_hair_mat = null
	_cached_eyelash_mat = null

func setup_player(p_slot_index: int) -> void:
	slot_index = p_slot_index
	is_home = (slot_index < 11)
	is_gk = (slot_index == 0 or slot_index == 11)

	if is_home:
		if is_gk:
			kit_primary = Color("#f1c40f")
			kit_secondary = Color("#181a1f")
			shorts_color = Color("#181a1f")
		else:
			kit_primary = Color("#1e88e5")
			kit_secondary = Color("#ffffff")
			shorts_color = Color("#f2f4f8")
	else:
		if is_gk:
			kit_primary = Color("#26a69a")
			kit_secondary = Color("#181a1f")
			shorts_color = Color("#181a1f")
		else:
			kit_primary = Color("#e53935")
			kit_secondary = Color("#ffd54f")
			shorts_color = Color("#f2f4f8")

	skin_tone = SKIN_PALETTE[(slot_index * 7 + 3) % SKIN_PALETTE.size()]

	if number_label:
		var jersey_num := (slot_index + 1) if is_home else (slot_index - 10)
		number_label.text = str(jersey_num)
		number_label.modulate = Color("#ffd54f") if is_gk else Color(1.0, 1.0, 1.0, 0.96)

	_ensure_shared_assets()
	_setup_visual_rig()
	_apply_kit_uniforms()

func _ensure_shared_assets() -> void:
	if _cache_initialized:
		return
	_cache_initialized = true

	_cached_fallback_mat = ShaderMaterial.new()
	_cached_fallback_mat.shader = KIT_SHADER
	_cached_fallback_mat.set_shader_parameter("use_textures", false)

	var scene_path := ""
	if ResourceLoader.exists(CHARACTER_GLB_PATH):
		scene_path = CHARACTER_GLB_PATH
	elif ResourceLoader.exists(CHARACTER_FBX_PATH):
		scene_path = CHARACTER_FBX_PATH

	if scene_path == "":
		return

	var loaded := load(scene_path)
	if not (loaded is PackedScene):
		push_warning("[PlayerVisual3D] Character asset at %s is not a PackedScene; using fallback capsule." % scene_path)
		return

	_cached_char_scene = loaded as PackedScene
	var temp_inst := _cached_char_scene.instantiate()
	var sk := _find_first_of_type(temp_inst, "Skeleton3D") as Skeleton3D
	var base_ap := _find_first_of_type(temp_inst, "AnimationPlayer") as AnimationPlayer

	if sk:
		_extract_shared_materials(sk)
		_cached_anim_lib = _build_shared_animation_library(sk, base_ap)
	else:
		push_warning("[PlayerVisual3D] Character asset %s has no Skeleton3D; using fallback capsule." % scene_path)
		_cached_char_scene = null

	temp_inst.queue_free()

func _extract_shared_materials(sk: Skeleton3D) -> void:
	var shirt_node := sk.get_node_or_null("Ch38_Shirt") as MeshInstance3D
	var sample_mesh := shirt_node if shirt_node else (_find_first_of_type(sk, "MeshInstance3D") as MeshInstance3D)
	if sample_mesh:
		var m := sample_mesh.get_active_material(0)
		if m is StandardMaterial3D:
			var sm := m as StandardMaterial3D
			_cached_skinned_mat = ShaderMaterial.new()
			_cached_skinned_mat.shader = KIT_SHADER
			_cached_skinned_mat.set_shader_parameter("use_textures", sm.albedo_texture != null)
			if sm.albedo_texture:
				_cached_skinned_mat.set_shader_parameter("albedo_tex", sm.albedo_texture)
			if sm.normal_texture:
				_cached_skinned_mat.set_shader_parameter("normal_tex", sm.normal_texture)

	var hair_node := sk.get_node_or_null("Ch38_Hair") as MeshInstance3D
	if hair_node and hair_node.get_active_material(0) is StandardMaterial3D:
		var hm := (hair_node.get_active_material(0) as StandardMaterial3D).duplicate() as StandardMaterial3D
		hm.albedo_color = Color(0.14, 0.11, 0.09, 1.0)
		hm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
		hm.alpha_scissor_threshold = 0.42
		hm.roughness = 0.85
		_cached_hair_mat = hm

	var lash_node := sk.get_node_or_null("Ch38_Eyelashes") as MeshInstance3D
	if lash_node and lash_node.get_active_material(0) is StandardMaterial3D:
		var lm := (lash_node.get_active_material(0) as StandardMaterial3D).duplicate() as StandardMaterial3D
		lm.albedo_color = Color(0.08, 0.06, 0.05, 1.0)
		lm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
		lm.alpha_scissor_threshold = 0.42
		_cached_eyelash_mat = lm

func _build_shared_animation_library(sk: Skeleton3D, base_ap: AnimationPlayer) -> AnimationLibrary:
	var lib := AnimationLibrary.new()
	var missing_spec_clips: Array[String] = []

	# 1. Check if character asset already embeds any standardized clips
	if base_ap:
		for std_name in ["Idle", "Walk", "Jog", "Sprint", "Pass", "Shoot", "Tackle", "GK_Idle", "GK_Dive_Left", "GK_Dive_Right", "Celebrate"]:
			if base_ap.has_animation(std_name):
				var embedded := base_ap.get_animation(std_name).duplicate() as Animation
				lib.add_animation(std_name, embedded)

	# 2. Load external FBX clips if present
	var clip_sources := {
		"Idle": {"files": ["Offensive Idle.fbx", "Idle.fbx"], "loop": Animation.LOOP_LINEAR, "strip_xz": false, "max_xz": 0.18},
		"Walk": {"files": ["Walk.fbx", "Walking.fbx"], "loop": Animation.LOOP_LINEAR, "strip_xz": true, "max_xz": 0.0},
		"Jog": {"files": ["Jog Forward.fbx", "Jog.fbx"], "loop": Animation.LOOP_LINEAR, "strip_xz": true, "max_xz": 0.0},
		"Sprint": {"files": ["Sprint.fbx", "Fast Run.fbx", "Run with ball.fbx"], "loop": Animation.LOOP_LINEAR, "strip_xz": true, "max_xz": 0.0},
		"Pass": {"files": ["Soccer Pass.fbx", "Pass.fbx"], "loop": Animation.LOOP_NONE, "strip_xz": true, "max_xz": 0.0},
		"Shoot": {"files": ["Shoot.fbx", "Soccer Shot.fbx", "Chip.fbx"], "loop": Animation.LOOP_NONE, "strip_xz": true, "max_xz": 0.0},
		"Tackle": {"files": ["Soccer Tackle.fbx", "Tackle.fbx"], "loop": Animation.LOOP_NONE, "strip_xz": true, "max_xz": 0.0},
		"GK_Idle": {"files": ["Goalkeeper Idle.fbx", "GK_Idle.fbx"], "loop": Animation.LOOP_LINEAR, "strip_xz": false, "max_xz": 0.16},
		"GK_Dive_Right": {"files": ["Goalkeeper Diving Save.fbx", "GK_Dive_Right.fbx"], "loop": Animation.LOOP_NONE, "strip_xz": false, "dive_clamp": 0.65},
		"GK_Dive_Left": {"files": ["GK_Dive_Left.fbx", "Goalkeeper Diving Save Left.fbx"], "loop": Animation.LOOP_NONE, "strip_xz": false, "dive_clamp": 0.65},
		"Celebrate": {"files": ["Celebrate.fbx", "Victory.fbx"], "loop": Animation.LOOP_NONE, "strip_xz": true, "max_xz": 0.0},
		"GK_Catch": {"files": ["Goalkeeper Catch.fbx"], "loop": Animation.LOOP_NONE, "strip_xz": true, "max_xz": 0.0},
		"GK_DropKick": {"files": ["Goalkeeper Drop Kick.fbx"], "loop": Animation.LOOP_NONE, "strip_xz": true, "max_xz": 0.0},
		"GK_Throw": {"files": ["Goalie Throw.fbx"], "loop": Animation.LOOP_NONE, "strip_xz": true, "max_xz": 0.0},
		"Receive": {"files": ["Receive Soccerball.fbx"], "loop": Animation.LOOP_NONE, "strip_xz": true, "max_xz": 0.0},
		"Header": {"files": ["Soccer Header.fbx"], "loop": Animation.LOOP_NONE, "strip_xz": true, "max_xz": 0.0},
	}

	for clip_name in clip_sources.keys():
		if lib.has_animation(clip_name):
			continue
		var cfg: Dictionary = clip_sources[clip_name]
		var found_anim: Animation = null
		var used_file := ""
		for fname in cfg["files"]:
			var full_path: String = ANIMATIONS_DIR + str(fname)
			if ResourceLoader.exists(full_path):
				var anim := _extract_animation_from_scene(full_path)
				if anim:
					found_anim = anim
					used_file = fname
					break

		if found_anim:
			if clip_name == "Walk" and used_file != "Walk.fbx" and used_file != "Walking.fbx":
				pass
			if clip_name == "Shoot" and used_file == "Chip.fbx":
				missing_spec_clips.append("Shoot (using Chip.fbx fallback)")
			var processed := _sanitize_animation(found_anim, cfg)
			lib.add_animation(clip_name, processed)

	# 3. Synthesize fallbacks for any missing standardized clips
	if not lib.has_animation("Idle") and base_ap and base_ap.get_animation_list().size() > 0:
		var first_anim := base_ap.get_animation(base_ap.get_animation_list()[0]).duplicate() as Animation
		first_anim.loop_mode = Animation.LOOP_LINEAR
		lib.add_animation("Idle", first_anim)

	if not lib.has_animation("Jog") and lib.has_animation("Idle"):
		missing_spec_clips.append("Jog (using Idle fallback)")
		lib.add_animation("Jog", lib.get_animation("Idle").duplicate())

	if not lib.has_animation("Walk"):
		missing_spec_clips.append("Walk (using Jog fallback)")
		if lib.has_animation("Jog"):
			lib.add_animation("Walk", lib.get_animation("Jog").duplicate())
		elif lib.has_animation("Idle"):
			lib.add_animation("Walk", lib.get_animation("Idle").duplicate())

	if not lib.has_animation("Sprint"):
		missing_spec_clips.append("Sprint (using Jog fallback)")
		if lib.has_animation("Jog"):
			lib.add_animation("Sprint", lib.get_animation("Jog").duplicate())

	if not lib.has_animation("GK_Idle") and lib.has_animation("Idle"):
		missing_spec_clips.append("GK_Idle (using Idle fallback)")
		lib.add_animation("GK_Idle", lib.get_animation("Idle").duplicate())

	if not lib.has_animation("GK_Dive_Left") and lib.has_animation("GK_Dive_Right"):
		var mirrored := _mirror_animation_x(lib.get_animation("GK_Dive_Right"))
		lib.add_animation("GK_Dive_Left", mirrored)
	elif not lib.has_animation("GK_Dive_Right") and lib.has_animation("GK_Dive_Left"):
		var mirrored_r := _mirror_animation_x(lib.get_animation("GK_Dive_Left"))
		lib.add_animation("GK_Dive_Right", mirrored_r)

	if not lib.has_animation("Celebrate"):
		missing_spec_clips.append("Celebrate (using procedural victory raise)")
		lib.add_animation("Celebrate", _build_procedural_celebrate(sk))

	for req in ["Pass", "Shoot", "Tackle", "GK_Dive_Left", "GK_Dive_Right"]:
		if not lib.has_animation(req):
			missing_spec_clips.append("%s (using Idle fallback)" % req)
			if lib.has_animation("Idle"):
				var fb := lib.get_animation("Idle").duplicate() as Animation
				fb.loop_mode = Animation.LOOP_NONE
				lib.add_animation(req, fb)

	if not _warned_missing_clips and not missing_spec_clips.is_empty():
		_warned_missing_clips = true
		push_warning("[PlayerVisual3D] Using fallbacks for missing standard clips: %s" % ", ".join(missing_spec_clips))

	return lib

static func _extract_animation_from_scene(path: String) -> Animation:
	var loaded := load(path)
	if not (loaded is PackedScene):
		return null
	var inst := (loaded as PackedScene).instantiate()
	var ap := _find_first_of_type(inst, "AnimationPlayer") as AnimationPlayer
	var res: Animation = null
	if ap:
		var names := ap.get_animation_list()
		if names.size() > 0:
			var chosen := names[0]
			if ap.has_animation("mixamo_com"):
				chosen = "mixamo_com"
			res = ap.get_animation(chosen).duplicate() as Animation
	inst.queue_free()
	return res

static func _sanitize_animation(anim: Animation, cfg: Dictionary) -> Animation:
	var out := anim.duplicate() as Animation
	out.loop_mode = int(cfg.get("loop", Animation.LOOP_NONE))
	var strip_xz: bool = bool(cfg.get("strip_xz", true))
	var max_xz: float = float(cfg.get("max_xz", 0.0))
	var dive_clamp: float = float(cfg.get("dive_clamp", 0.0))

	for ti in range(out.get_track_count()):
		if out.track_get_type(ti) != Animation.TYPE_POSITION_3D:
			continue
		var path_str := String(out.track_get_path(ti))
		if not ("Hips" in path_str):
			continue
		var kcount := out.track_get_key_count(ti)
		if kcount <= 0:
			continue
		var v0 := out.track_get_key_value(ti, 0) as Vector3
		var total_len := maxf(out.length, 0.001)
		for k in range(kcount):
			var kt := out.track_get_key_time(ti, k)
			var kv := out.track_get_key_value(ti, k) as Vector3
			if dive_clamp > 0.0:
				# Keep a bounded lateral dive lunge and ease smoothly back to 0 by clip end
				var norm_t := clampf(kt / total_len, 0.0, 1.0)
				var return_fade := 1.0 - smoothstep(0.62, 0.96, norm_t)
				var dx := clampf((kv.x - v0.x) * 0.24, -dive_clamp, dive_clamp) * return_fade
				var dz := clampf((kv.z - v0.z) * 0.15, -0.25, 0.25) * return_fade
				out.track_set_key_value(ti, k, Vector3(v0.x + dx, kv.y, v0.z + dz))
			elif strip_xz:
				out.track_set_key_value(ti, k, Vector3(v0.x, kv.y, v0.z))
			elif max_xz > 0.0:
				var dx_c := clampf(kv.x - v0.x, -max_xz, max_xz)
				var dz_c := clampf(kv.z - v0.z, -max_xz, max_xz)
				out.track_set_key_value(ti, k, Vector3(v0.x + dx_c, kv.y, v0.z + dz_c))
	return out

static func _mirror_animation_x(src: Animation) -> Animation:
	var dst := Animation.new()
	dst.length = src.length
	dst.loop_mode = src.loop_mode
	for ti in range(src.get_track_count()):
		var ttype := src.track_get_type(ti)
		var path := String(src.track_get_path(ti))
		var mirrored_path := path
		if "Left" in path:
			mirrored_path = path.replace("Left", "Right")
		elif "Right" in path:
			mirrored_path = path.replace("Right", "Left")
		var new_t := dst.add_track(ttype)
		dst.track_set_path(new_t, NodePath(mirrored_path))
		for k in range(src.track_get_key_count(ti)):
			var kt := src.track_get_key_time(ti, k)
			var kv = src.track_get_key_value(ti, k)
			if ttype == Animation.TYPE_POSITION_3D:
				var v := kv as Vector3
				dst.position_track_insert_key(new_t, kt, Vector3(-v.x, v.y, v.z))
			elif ttype == Animation.TYPE_ROTATION_3D:
				var q := kv as Quaternion
				dst.rotation_track_insert_key(new_t, kt, Quaternion(q.x, -q.y, -q.z, q.w))
			elif ttype == Animation.TYPE_SCALE_3D:
				dst.scale_track_insert_key(new_t, kt, kv)
	return dst

static func _build_procedural_celebrate(sk: Skeleton3D) -> Animation:
	var anim := Animation.new()
	anim.length = 1.8
	anim.loop_mode = Animation.LOOP_NONE

	var add_rot := func(bone_name: String, keys: Array) -> void:
		var idx := sk.find_bone(bone_name)
		if idx < 0:
			return
		var rest_q := sk.get_bone_rest(idx).basis.get_rotation_quaternion()
		var t := anim.add_track(Animation.TYPE_ROTATION_3D)
		anim.track_set_path(t, NodePath("Skeleton3D:" + bone_name))
		for pair in keys:
			var kt: float = float(pair[0])
			var euler_deg: Vector3 = pair[1]
			var delta_q := Quaternion.from_euler(Vector3(
				deg_to_rad(euler_deg.x), deg_to_rad(euler_deg.y), deg_to_rad(euler_deg.z)
			))
			anim.rotation_track_insert_key(t, kt, (rest_q * delta_q).normalized())

	var hips_idx := sk.find_bone("mixamorig5_Hips")
	if hips_idx >= 0:
		var h0 := sk.get_bone_rest(hips_idx).origin
		var ht := anim.add_track(Animation.TYPE_POSITION_3D)
		anim.track_set_path(ht, NodePath("Skeleton3D:mixamorig5_Hips"))
		anim.position_track_insert_key(ht, 0.0, h0)
		anim.position_track_insert_key(ht, 0.25, h0 + Vector3(0.0, 0.28, 0.0))
		anim.position_track_insert_key(ht, 0.50, h0)
		anim.position_track_insert_key(ht, 0.80, h0 + Vector3(0.0, 0.24, 0.0))
		anim.position_track_insert_key(ht, 1.05, h0)
		anim.position_track_insert_key(ht, 1.80, h0)

	add_rot.call("mixamorig5_Spine2", [[0.0, Vector3.ZERO], [0.3, Vector3(-12.0, 0.0, 0.0)], [1.1, Vector3(-10.0, 0.0, 0.0)], [1.8, Vector3.ZERO]])
	add_rot.call("mixamorig5_LeftArm", [[0.0, Vector3.ZERO], [0.25, Vector3(-135.0, 0.0, -25.0)], [1.15, Vector3(-130.0, 0.0, -20.0)], [1.8, Vector3.ZERO]])
	add_rot.call("mixamorig5_RightArm", [[0.0, Vector3.ZERO], [0.25, Vector3(-135.0, 0.0, 25.0)], [1.15, Vector3(-130.0, 0.0, 20.0)], [1.8, Vector3.ZERO]])
	add_rot.call("mixamorig5_LeftForeArm", [[0.0, Vector3.ZERO], [0.25, Vector3(0.0, 0.0, -18.0)], [1.8, Vector3.ZERO]])
	add_rot.call("mixamorig5_RightForeArm", [[0.0, Vector3.ZERO], [0.25, Vector3(0.0, 0.0, 18.0)], [1.8, Vector3.ZERO]])
	return anim

func _setup_visual_rig() -> void:
	if _cached_char_scene == null or _cached_anim_lib == null:
		using_skinned_model = false
		if fallback_rig:
			fallback_rig.visible = true
		if model_pivot:
			model_pivot.rotation.y = 0.0
		return

	using_skinned_model = true
	if fallback_rig:
		fallback_rig.visible = false
	if model_pivot:
		model_pivot.rotation.y = model_yaw_offset_rad

	if skinned_root == null:
		skinned_root = _cached_char_scene.instantiate() as Node3D
		skinned_root.name = "SkinnedRig"
		model_pivot.add_child(skinned_root)

		var sk := _find_first_of_type(skinned_root, "Skeleton3D") as Skeleton3D
		if sk:
			_configure_skinned_meshes(sk)

		anim_player = _find_first_of_type(skinned_root, "AnimationPlayer") as AnimationPlayer
		if anim_player == null:
			anim_player = AnimationPlayer.new()
			skinned_root.add_child(anim_player)

		for existing_lib in anim_player.get_animation_library_list():
			anim_player.remove_animation_library(existing_lib)
		anim_player.add_animation_library("", _cached_anim_lib)

		_build_animation_tree()

func _configure_skinned_meshes(sk: Skeleton3D) -> void:
	var mode_map := {
		"Ch38_Shirt": 0,
		"Ch38_Shorts": 1,
		"Ch38_Socks": 2,
		"Ch38_Body": 3,
		"Ch38_Shoes": 4,
	}
	for child in sk.get_children():
		if not (child is MeshInstance3D):
			continue
		var mi := child as MeshInstance3D
		if mi.name == "Ch38_Hair" and _cached_hair_mat:
			mi.material_override = _cached_hair_mat
		elif mi.name == "Ch38_Eyelashes" and _cached_eyelash_mat:
			mi.material_override = _cached_eyelash_mat
		elif _cached_skinned_mat:
			mi.material_override = _cached_skinned_mat
			var pmode: int = int(mode_map.get(mi.name, 0))
			mi.set_instance_shader_parameter("part_mode", pmode)

func _build_animation_tree() -> void:
	if anim_tree:
		anim_tree.queue_free()

	anim_tree = AnimationTree.new()
	anim_tree.name = "AnimationTree"
	skinned_root.add_child(anim_tree)

	var blend_tree := AnimationNodeBlendTree.new()

	var bs := AnimationNodeBlendSpace1D.new()
	bs.min_space = 0.0
	bs.max_space = 8.5
	bs.blend_mode = AnimationNodeBlendSpace1D.BLEND_MODE_INTERPOLATED

	var idle_clip := "GK_Idle" if is_gk else "Idle"
	var add_bs_pt := func(pos_v: float, clip: String) -> void:
		var node := AnimationNodeAnimation.new()
		node.animation = clip
		bs.add_blend_point(node, pos_v, -1, StringName(clip))

	add_bs_pt.call(0.0, idle_clip)
	add_bs_pt.call(1.8, "Walk")
	add_bs_pt.call(4.2, "Jog")
	add_bs_pt.call(7.5, "Sprint")

	var loco_scale := AnimationNodeTimeScale.new()
	var action_anim := AnimationNodeAnimation.new()
	action_anim.animation = &"Pass"
	var action_scale := AnimationNodeTimeScale.new()
	var one_shot := AnimationNodeOneShot.new()
	one_shot.fadein_time = 0.08
	one_shot.fadeout_time = 0.16
	one_shot.mix_mode = AnimationNodeOneShot.MIX_MODE_BLEND
	one_shot.autorestart = false

	blend_tree.add_node(&"Locomotion", bs, Vector2(-420, 0))
	blend_tree.add_node(&"LocoTimeScale", loco_scale, Vector2(-180, 0))
	blend_tree.add_node(&"ActionAnim", action_anim, Vector2(-420, 200))
	blend_tree.add_node(&"ActionTimeScale", action_scale, Vector2(-180, 200))
	blend_tree.add_node(&"ActionOneShot", one_shot, Vector2(60, 60))

	blend_tree.connect_node(&"LocoTimeScale", 0, &"Locomotion")
	blend_tree.connect_node(&"ActionTimeScale", 0, &"ActionAnim")
	blend_tree.connect_node(&"ActionOneShot", 0, &"LocoTimeScale")
	blend_tree.connect_node(&"ActionOneShot", 1, &"ActionTimeScale")
	blend_tree.connect_node(&"output", 0, &"ActionOneShot")

	anim_tree.tree_root = blend_tree
	anim_tree.anim_player = anim_tree.get_path_to(anim_player)
	anim_tree.active = true
	anim_tree.set(&"parameters/Locomotion/blend_position", 0.0)
	anim_tree.set(&"parameters/LocoTimeScale/scale", 1.0)
	anim_tree.set(&"parameters/ActionTimeScale/scale", 1.0)

func _apply_kit_uniforms() -> void:
	var apply_to := func(mi: MeshInstance3D, pmode: int = -1) -> void:
		if not mi:
			return
		mi.set_instance_shader_parameter("kit_primary", kit_primary)
		mi.set_instance_shader_parameter("kit_secondary", kit_secondary)
		mi.set_instance_shader_parameter("shorts_color", shorts_color)
		mi.set_instance_shader_parameter("skin_tone", skin_tone)
		if pmode >= 0:
			mi.set_instance_shader_parameter("part_mode", pmode)

	if using_skinned_model and skinned_root:
		var sk := _find_first_of_type(skinned_root, "Skeleton3D") as Skeleton3D
		if sk:
			for child in sk.get_children():
				if child is MeshInstance3D:
					apply_to.call(child as MeshInstance3D, -1)
	elif _cached_fallback_mat:
		if torso_mesh:
			torso_mesh.material_override = _cached_fallback_mat
			apply_to.call(torso_mesh, 0)
		if shorts_mesh:
			shorts_mesh.material_override = _cached_fallback_mat
			apply_to.call(shorts_mesh, 1)
		if head_mesh:
			head_mesh.material_override = _cached_fallback_mat
			apply_to.call(head_mesh, 3)
		if facing_cone:
			facing_cone.material_override = _cached_fallback_mat
			apply_to.call(facing_cone, 2)

func update_motion(
	delta: float,
	p_pos_3d: Vector3,
	p_facing_rad: float,
	p_inst_speed: float,
	p_playback_speed: float,
	p_is_playing: bool,
	p_discontinuous: bool
) -> void:
	position = p_pos_3d
	rotation.y = p_facing_rad - PI * 0.5
	playback_speed_mult = maxf(0.25, p_playback_speed)
	is_playback_active = p_is_playing

	var target_speed := p_inst_speed
	if target_speed < 0.0:
		if has_prev_pos and not p_discontinuous and delta > 0.0001:
			var disp := p_pos_3d - prev_pos_3d
			disp.y = 0.0
			target_speed = disp.length() / maxf(delta * playback_speed_mult, 0.001)
		else:
			target_speed = 0.0

	prev_pos_3d = p_pos_3d
	has_prev_pos = true

	if p_discontinuous:
		smoothed_speed = clampf(target_speed, 0.0, 9.5)
	else:
		var alpha := 1.0 - exp(-12.0 * clampf(delta, 0.001, 0.1))
		smoothed_speed = lerpf(smoothed_speed, clampf(target_speed, 0.0, 9.5), alpha)

	if using_skinned_model and anim_tree:
		anim_tree.set(&"parameters/Locomotion/blend_position", smoothed_speed)
		if is_playback_active:
			var loco_mult := 1.0
			if smoothed_speed >= 0.45:
				var ref_speed := lerpf(2.2, 6.2, clampf((smoothed_speed - 1.5) / 6.0, 0.0, 1.0))
				loco_mult = clampf(smoothed_speed / ref_speed, 0.7, 1.4)
			anim_tree.set(&"parameters/LocoTimeScale/scale", loco_mult * playback_speed_mult)
			anim_tree.set(&"parameters/ActionTimeScale/scale", current_action_scale * playback_speed_mult)
		else:
			anim_tree.set(&"parameters/LocoTimeScale/scale", 0.0)
			anim_tree.set(&"parameters/ActionTimeScale/scale", 0.0)
	else:
		_update_fallback_pose(delta)

func _update_fallback_pose(delta: float) -> void:
	if not model_pivot:
		return
	var speed_norm := clampf(smoothed_speed / 8.0, 0.0, 1.0)
	if is_playback_active and smoothed_speed > 0.35:
		stride_phase += delta * (4.0 + smoothed_speed * 1.4) * playback_speed_mult

	var bob_y := absf(sin(stride_phase)) * 0.055 * speed_norm
	var lean_x := -speed_norm * 0.18
	var offset_xz := Vector3.ZERO
	var roll_z := 0.0

	if fallback_action != &"" and fallback_action_timer > 0.0:
		if is_playback_active:
			fallback_action_timer = maxf(0.0, fallback_action_timer - delta * playback_speed_mult)
		var prog := 1.0 - (fallback_action_timer / maxf(fallback_action_duration, 0.01))
		var pulse := sin(clampf(prog, 0.0, 1.0) * PI)
		match fallback_action:
			&"Pass", &"Shoot":
				lean_x += pulse * 0.32
				bob_y += pulse * 0.06
			&"Tackle":
				bob_y -= pulse * 0.34
				lean_x += pulse * 0.48
			&"GK_Dive_Left":
				roll_z = pulse * 1.05
				offset_xz.x = -pulse * 0.58
				bob_y -= pulse * 0.25
			&"GK_Dive_Right":
				roll_z = -pulse * 1.05
				offset_xz.x = pulse * 0.58
				bob_y -= pulse * 0.25
			&"Celebrate":
				bob_y += absf(sin(prog * TAU * 2.0)) * 0.26
				lean_x -= 0.12 * pulse
		if fallback_action_timer <= 0.0:
			fallback_action = &""

	model_pivot.position = Vector3(offset_xz.x, maxf(-0.38, bob_y), offset_xz.z)
	model_pivot.rotation.x = lean_x
	model_pivot.rotation.z = roll_z

func trigger_action(action_name: StringName) -> void:
	var clip_str := String(action_name)
	if using_skinned_model and anim_tree and _cached_anim_lib and _cached_anim_lib.has_animation(clip_str):
		var blend_tree := anim_tree.tree_root as AnimationNodeBlendTree
		if blend_tree:
			var action_node := blend_tree.get_node(&"ActionAnim") as AnimationNodeAnimation
			if action_node:
				action_node.animation = action_name
		current_action_scale = float(ACTION_TIME_SCALES.get(action_name, 1.6))
		anim_tree.set(&"parameters/ActionTimeScale/scale", current_action_scale * playback_speed_mult if is_playback_active else 0.0)
		anim_tree.set(&"parameters/ActionOneShot/request", AnimationNodeOneShot.ONE_SHOT_REQUEST_FIRE)
	else:
		fallback_action = action_name
		fallback_action_duration = float(ACTION_DURATIONS.get(action_name, 0.7))
		fallback_action_timer = fallback_action_duration

func clear_one_shots() -> void:
	if using_skinned_model and anim_tree:
		anim_tree.set(&"parameters/ActionOneShot/request", AnimationNodeOneShot.ONE_SHOT_REQUEST_ABORT)
	fallback_action = &""
	fallback_action_timer = 0.0
	if model_pivot and not using_skinned_model:
		model_pivot.position = Vector3.ZERO
		model_pivot.rotation = Vector3.ZERO

func reset_motion() -> void:
	has_prev_pos = false
	smoothed_speed = 0.0
	stride_phase = 0.0
	clear_one_shots()
	if using_skinned_model and anim_tree:
		anim_tree.set(&"parameters/Locomotion/blend_position", 0.0)
		anim_tree.set(&"parameters/LocoTimeScale/scale", 1.0)

static func _find_first_of_type(node: Node, type_name: String) -> Node:
	if node.get_class() == type_name:
		return node
	for child in node.get_children():
		var found := _find_first_of_type(child, type_name)
		if found:
			return found
	return null
