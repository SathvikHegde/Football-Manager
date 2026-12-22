extends Node3D
class_name PlayerVisual3D

const KIT_SHADER: Shader = preload("res://shaders/player_kit.gdshader")
const JERSEY_NUMBER_SHADER: Shader = preload("res://shaders/jersey_number.gdshader")
const GraphicsSettingsScript = preload("res://scripts/graphics_settings_3d.gd")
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
	&"GK_Catch": 1.5,
	&"GK_Miss": 1.6,
	&"GK_DropKick": 2.5,
	&"GK_Pass": 2.3,
	&"GK_Throw": 2.4,
	&"Receive": 3.4,
	&"Header": 2.2,
	&"Trip": 1.6,
	&"StandingUp": 1.6,
	&"Celebrate": 1.0,
}

const ACTION_DURATIONS: Dictionary = {
	&"Pass": 0.68,
	&"Shoot": 0.72,
	&"Tackle": 0.85,
	&"GK_Dive_Left": 1.25,
	&"GK_Dive_Right": 1.25,
	&"GK_Catch": 0.82,
	&"GK_Miss": 1.40,
	&"GK_DropKick": 1.15,
	&"GK_Pass": 0.90,
	&"GK_Throw": 1.10,
	&"Receive": 0.62,
	&"Header": 0.78,
	&"Trip": 0.92,
	&"StandingUp": 0.95,
	&"Celebrate": 1.85,
}

const ACTION_PRIORITY: Dictionary = {
	&"Receive": 1,
	&"Pass": 2,
	&"GK_Pass": 2,
	&"GK_Throw": 2,
	&"GK_DropKick": 3,
	&"Tackle": 3,
	&"StandingUp": 3,
	&"Trip": 3,
	&"Header": 4,
	&"Shoot": 4,
	&"GK_Catch": 5,
	&"GK_Dive_Left": 5,
	&"GK_Dive_Right": 5,
	&"GK_Miss": 5,
	&"Celebrate": 6,
}

const JERSEY_CELL_SIZE: int = 128
const JERSEY_ATLAS_COUNT: int = 11

@export var model_yaw_offset_rad: float = PI

@onready var model_pivot: Node3D = $ModelPivot
@onready var contact_shadow: MeshInstance3D = get_node_or_null("ContactShadow") as MeshInstance3D
@onready var fallback_rig: Node3D = $ModelPivot/FallbackRig
@onready var torso_mesh: MeshInstance3D = $ModelPivot/FallbackRig/TorsoMesh
@onready var shorts_mesh: MeshInstance3D = $ModelPivot/FallbackRig/ShortsMesh
@onready var head_mesh: MeshInstance3D = $ModelPivot/FallbackRig/HeadMesh
@onready var facing_cone: MeshInstance3D = $ModelPivot/FallbackRig/FacingCone
@onready var number_label: Label3D = $NumberLabel

var slot_index: int = 0
var jersey_number: int = 1
var is_home: bool = true
var is_gk: bool = false
var using_skinned_model: bool = false

var kit_primary: Color = Color("#1e88e5")
var kit_secondary: Color = Color("#ffffff")
var shorts_color: Color = Color("#f2f4f8")
var skin_tone: Color = Color(0.87, 0.71, 0.58, 1.0)
var number_ink_color: Color = Color(0.97, 0.98, 1.0, 0.96)

var smoothed_speed: float = 0.0
var smoothed_loco_vec: Vector2 = Vector2.ZERO
var stride_phase: float = 0.0
var contact_shadow_base_opacity: float = 0.48
var playback_speed_mult: float = 1.0
var is_playback_active: bool = true
var has_prev_pos: bool = false
var prev_pos_3d: Vector3 = Vector3.ZERO

var skinned_root: Node3D = null
var anim_player: AnimationPlayer = null
var anim_tree: AnimationTree = null
var back_number_mesh: MeshInstance3D = null
var spine2_attachment: BoneAttachment3D = null

var active_action: StringName = &""
var active_action_timer: float = 0.0
var pending_followup_action: StringName = &""
var followup_countdown: float = 0.0

var fallback_action: StringName = &""
var fallback_action_timer: float = 0.0
var fallback_action_duration: float = 0.5
var current_action_scale: float = 1.6

const PART_GENERIC: int = 5
const PART_HAIR: int = 6
const PART_EYELASH: int = 7

# Shared asset caches across all 22 players (cleared cleanly in _exit_tree)
static var _cache_initialized: bool = false
static var _active_instances: int = 0
static var _cached_char_scene: PackedScene = null
static var _cached_anim_lib: AnimationLibrary = null
static var _cached_skinned_mats: Dictionary = {}
static var _cached_fallback_mat: ShaderMaterial = null
static var _cached_hair_mat: BaseMaterial3D = null
static var _cached_eyelash_mat: BaseMaterial3D = null
static var _cached_jersey_mat: ShaderMaterial = null
static var _cached_jersey_mesh: ArrayMesh = null
static var _cached_jersey_vp: SubViewport = null
static var _logged_fallback_info: bool = false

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
	if _cached_jersey_mat:
		_cached_jersey_mat.set_shader_parameter("atlas_tex", null)
		_cached_jersey_mat.set_shader_parameter("has_atlas", false)
	for sm in _cached_skinned_mats.values():
		if sm is ShaderMaterial:
			(sm as ShaderMaterial).set_shader_parameter("albedo_tex", null)
			(sm as ShaderMaterial).set_shader_parameter("normal_tex", null)
	_cached_skinned_mats.clear()
	_cached_fallback_mat = null
	_cached_hair_mat = null
	_cached_eyelash_mat = null
	_cached_jersey_mat = null
	_cached_jersey_mesh = null
	if _cached_jersey_vp and is_instance_valid(_cached_jersey_vp) and not _cached_jersey_vp.is_queued_for_deletion():
		_cached_jersey_vp.queue_free()
	_cached_jersey_vp = null

static func ensure_jersey_atlas(host_node: Node) -> void:
	if _cached_jersey_mat != null and _cached_jersey_mesh != null:
		return
	if _cached_jersey_mesh == null:
		_cached_jersey_mesh = _build_curved_number_quad(0.26, 0.28, 6, 0.015)

	var is_headless := GraphicsSettingsScript.is_headless()
	if _cached_jersey_mat == null:
		_cached_jersey_mat = ShaderMaterial.new()
		_cached_jersey_mat.shader = JERSEY_NUMBER_SHADER
		_cached_jersey_mat.set_shader_parameter("has_atlas", false)

	if host_node == null or not is_instance_valid(host_node):
		return
	if _cached_jersey_vp != null and is_instance_valid(_cached_jersey_vp):
		return

	var vp := SubViewport.new()
	vp.name = "JerseyNumberAtlasViewport"
	vp.size = Vector2i(JERSEY_CELL_SIZE * JERSEY_ATLAS_COUNT, JERSEY_CELL_SIZE)
	vp.disable_3d = true
	vp.transparent_bg = true
	vp.render_target_clear_mode = SubViewport.CLEAR_MODE_ONCE
	vp.render_target_update_mode = SubViewport.UPDATE_DISABLED if is_headless else SubViewport.UPDATE_ONCE
	host_node.add_child(vp)

	var sys_font := SystemFont.new()
	sys_font.font_names = PackedStringArray([
		"Arial Black", "Impact", "Segoe UI Black", "Bahnschrift", "Liberation Sans", "DejaVu Sans"
	])
	sys_font.font_weight = 900
	sys_font.antialiasing = TextServer.FONT_ANTIALIASING_GRAY

	for i in range(JERSEY_ATLAS_COUNT):
		var lbl := Label.new()
		lbl.text = str(i + 1)
		lbl.position = Vector2(float(i * JERSEY_CELL_SIZE), 0.0)
		lbl.size = Vector2(float(JERSEY_CELL_SIZE), float(JERSEY_CELL_SIZE))
		lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		lbl.add_theme_font_override("font", sys_font)
		lbl.add_theme_font_size_override("font_size", 90)
		lbl.add_theme_color_override("font_color", Color(1.0, 1.0, 1.0, 1.0))
		vp.add_child(lbl)

	_cached_jersey_vp = vp
	if not is_headless:
		_cached_jersey_mat.set_shader_parameter("atlas_tex", vp.get_texture())
		_cached_jersey_mat.set_shader_parameter("has_atlas", true)

static func _build_curved_number_quad(width: float, height: float, segs: int, curve_depth: float) -> ArrayMesh:
	# Faces -Z (outward from Mixamo Spine2 back) with u=0 at +X (viewer's left from behind) and u=1 at -X (viewer's right)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var hw := width * 0.5
	var hh := height * 0.5
	for i in range(segs):
		var u0 := float(i) / float(segs)
		var u1 := float(i + 1) / float(segs)
		var t0 := u0 * 2.0 - 1.0
		var t1 := u1 * 2.0 - 1.0
		var x0 := -t0 * hw
		var x1 := -t1 * hw
		var z0 := curve_depth * (t0 * t0)
		var z1 := curve_depth * (t1 * t1)
		var tl := Vector3(x0,  hh, z0)
		var tr := Vector3(x1,  hh, z1)
		var bl := Vector3(x0, -hh, z0)
		var br := Vector3(x1, -hh, z1)
		var n0 := Vector3(-t0 * 0.25, 0.0, -1.0).normalized()
		var n1 := Vector3(-t1 * 0.25, 0.0, -1.0).normalized()
		# Clockwise order when viewed from -Z facing +Z: TL -> TR -> BR, TL -> BR -> BL
		st.set_normal(n0); st.set_uv(Vector2(u0, 0.0)); st.add_vertex(tl)
		st.set_normal(n1); st.set_uv(Vector2(u1, 0.0)); st.add_vertex(tr)
		st.set_normal(n1); st.set_uv(Vector2(u1, 1.0)); st.add_vertex(br)
		st.set_normal(n0); st.set_uv(Vector2(u0, 0.0)); st.add_vertex(tl)
		st.set_normal(n1); st.set_uv(Vector2(u1, 1.0)); st.add_vertex(br)
		st.set_normal(n0); st.set_uv(Vector2(u0, 1.0)); st.add_vertex(bl)
	return st.commit()

func setup_player(p_slot_index: int) -> void:
	slot_index = p_slot_index
	is_home = (slot_index < 11)
	is_gk = (slot_index == 0 or slot_index == 11)
	jersey_number = (slot_index + 1) if is_home else (slot_index - 10)

	if is_home:
		if is_gk:
			kit_primary = Color("#f1c40f")
			kit_secondary = Color("#181a1f")
			shorts_color = Color("#181a1f")
			number_ink_color = Color(0.11, 0.12, 0.14, 0.96)
		else:
			kit_primary = Color("#1e88e5")
			kit_secondary = Color("#ffffff")
			shorts_color = Color("#f2f4f8")
			number_ink_color = Color(0.97, 0.98, 1.0, 0.96)
	else:
		if is_gk:
			kit_primary = Color("#26a69a")
			kit_secondary = Color("#181a1f")
			shorts_color = Color("#181a1f")
			number_ink_color = Color(0.97, 0.98, 1.0, 0.96)
		else:
			kit_primary = Color("#e53935")
			kit_secondary = Color("#ffd54f")
			shorts_color = Color("#f2f4f8")
			number_ink_color = Color(0.97, 0.98, 1.0, 0.96)

	skin_tone = SKIN_PALETTE[(slot_index * 7 + 3) % SKIN_PALETTE.size()]

	if number_label:
		number_label.text = str(jersey_number)
		number_label.modulate = Color("#ffd54f") if is_gk else Color(1.0, 1.0, 1.0, 0.96)

	ensure_jersey_atlas(get_parent())
	_ensure_shared_assets()
	_setup_visual_rig()
	_setup_back_number()
	_apply_kit_uniforms()

func has_back_number() -> bool:
	return back_number_mesh != null and is_instance_valid(back_number_mesh)

func get_loaded_clip_names() -> PackedStringArray:
	if _cached_anim_lib:
		return PackedStringArray(_cached_anim_lib.get_animation_list())
	return PackedStringArray()

func get_locomotion_blend_pos() -> Vector2:
	return smoothed_loco_vec

func set_label_visible(p_visible: bool) -> void:
	if number_label:
		number_label.visible = p_visible

func set_contact_shadow_opacity(opacity: float) -> void:
	contact_shadow_base_opacity = clampf(opacity, 0.0, 0.85)
	if contact_shadow:
		contact_shadow.set_instance_shader_parameter("shadow_opacity", contact_shadow_base_opacity)

func _ensure_shared_assets() -> void:
	if _cache_initialized:
		return
	_cache_initialized = true

	_cached_fallback_mat = ShaderMaterial.new()
	_cached_fallback_mat.shader = KIT_SHADER
	_cached_fallback_mat.set_shader_parameter("use_textures", false)
	_cached_fallback_mat.set_shader_parameter("has_normal_tex", false)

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
		_extract_shared_materials(temp_inst)
		var sk_rel_path := _relative_node_path(temp_inst, sk)
		_cached_anim_lib = _build_shared_animation_library(sk, base_ap, sk_rel_path)
	else:
		push_warning("[PlayerVisual3D] Character asset %s has no Skeleton3D; using fallback capsule." % scene_path)
		_cached_char_scene = null

	temp_inst.queue_free()

static func _classify_mesh_part(mesh_name: String) -> int:
	var lower := mesh_name.to_lower()
	if "lash" in lower:
		return PART_EYELASH
	if "hair" in lower:
		return PART_HAIR
	if "shirt" in lower or "jersey" in lower or "torso" in lower:
		return 0
	if "short" in lower:
		return 1
	if "sock" in lower:
		return 2
	if "body" in lower or "skin" in lower or "head" in lower or "arm" in lower or "leg" in lower:
		return 3
	if "shoe" in lower or "boot" in lower or "cleat" in lower:
		return 4
	return PART_GENERIC

static func _get_or_create_skinned_mat(albedo_tex: Texture2D, normal_tex: Texture2D) -> ShaderMaterial:
	var a_id: int = albedo_tex.get_instance_id() if albedo_tex else 0
	var n_id: int = normal_tex.get_instance_id() if normal_tex else 0
	var key := "%d:%d" % [a_id, n_id]
	if _cached_skinned_mats.has(key):
		return _cached_skinned_mats[key] as ShaderMaterial

	var mat := ShaderMaterial.new()
	mat.shader = KIT_SHADER
	mat.set_shader_parameter("use_textures", albedo_tex != null)
	mat.set_shader_parameter("has_normal_tex", normal_tex != null)
	if albedo_tex:
		mat.set_shader_parameter("albedo_tex", albedo_tex)
	if normal_tex:
		mat.set_shader_parameter("normal_tex", normal_tex)
	_cached_skinned_mats[key] = mat
	return mat

static func _collect_mesh_instances(node: Node, out: Array[MeshInstance3D]) -> void:
	if node is MeshInstance3D:
		out.append(node as MeshInstance3D)
	for child in node.get_children():
		_collect_mesh_instances(child, out)

func _extract_shared_materials(root_node: Node) -> void:
	var meshes: Array[MeshInstance3D] = []
	_collect_mesh_instances(root_node, meshes)
	for mi in meshes:
		var part_cls := _classify_mesh_part(mi.name)
		var surf_cnt := mi.mesh.get_surface_count() if mi.mesh else 0
		if part_cls == PART_HAIR:
			if _cached_hair_mat == null and surf_cnt > 0 and mi.get_active_material(0) is BaseMaterial3D:
				var hm := (mi.get_active_material(0) as BaseMaterial3D).duplicate() as BaseMaterial3D
				hm.albedo_color = Color(0.14, 0.11, 0.09, 1.0)
				hm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
				hm.alpha_scissor_threshold = 0.42
				hm.roughness = 0.85
				_cached_hair_mat = hm
			continue
		if part_cls == PART_EYELASH:
			if _cached_eyelash_mat == null and surf_cnt > 0 and mi.get_active_material(0) is BaseMaterial3D:
				var lm := (mi.get_active_material(0) as BaseMaterial3D).duplicate() as BaseMaterial3D
				lm.albedo_color = Color(0.08, 0.06, 0.05, 1.0)
				lm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
				lm.alpha_scissor_threshold = 0.42
				_cached_eyelash_mat = lm
			continue

		for s in range(maxi(1, surf_cnt)):
			var src_mat := mi.get_active_material(s) if surf_cnt > 0 else null
			var a_tex: Texture2D = (src_mat as BaseMaterial3D).albedo_texture if src_mat is BaseMaterial3D else null
			var n_tex: Texture2D = (src_mat as BaseMaterial3D).normal_texture if src_mat is BaseMaterial3D else null
			_get_or_create_skinned_mat(a_tex, n_tex)

func _build_shared_animation_library(sk: Skeleton3D, base_ap: AnimationPlayer, sk_rel_path: String = "Skeleton3D") -> AnimationLibrary:
	var lib := AnimationLibrary.new()
	var missing_spec_clips: Array[String] = []

	# 1. Check if character asset already embeds any standardized clips
	if base_ap:
		for std_name in ["Idle", "Walk", "Jog", "Sprint", "Pass", "Shoot", "Tackle", "GK_Idle", "GK_Dive_Left", "GK_Dive_Right", "Celebrate"]:
			if base_ap.has_animation(std_name):
				var embedded := base_ap.get_animation(std_name).duplicate() as Animation
				lib.add_animation(std_name, embedded)

	# 2. Load all local Mixamo FBX clips (23 clips total: 9 core + 14 Stage 4.6C)
	var clip_sources := {
		"Idle": {"files": ["Offensive Idle.fbx", "Idle.fbx"], "loop": Animation.LOOP_LINEAR, "strip_xz": false, "max_xz": 0.18},
		"Jog_Forward": {"files": ["Jog Forward.fbx", "Jog.fbx"], "loop": Animation.LOOP_LINEAR, "strip_xz": true, "max_xz": 0.0},
		"Jog_Backward": {"files": ["Jog Backward.fbx"], "loop": Animation.LOOP_LINEAR, "strip_xz": true, "max_xz": 0.0},
		"Jog_Fwd_Left": {"files": ["Jog Forward Diagonal.fbx"], "loop": Animation.LOOP_LINEAR, "strip_xz": true, "max_xz": 0.0},
		"Jog_Back_Right": {"files": ["Jog Backward Diagonal.fbx"], "loop": Animation.LOOP_LINEAR, "strip_xz": true, "max_xz": 0.0},
		"Jog_Strafe_Left": {"files": ["Jog Strafe Left.fbx"], "loop": Animation.LOOP_LINEAR, "strip_xz": true, "max_xz": 0.0},
		"Jog_Strafe_Right": {"files": ["Jog Strafe Right.fbx"], "loop": Animation.LOOP_LINEAR, "strip_xz": true, "max_xz": 0.0},
		"Sprint": {"files": ["Sprint.fbx", "Fast Run.fbx", "Run with ball.fbx"], "loop": Animation.LOOP_LINEAR, "strip_xz": true, "max_xz": 0.0},
		"Pass": {"files": ["Soccer Pass.fbx", "Pass.fbx"], "loop": Animation.LOOP_NONE, "strip_xz": true, "max_xz": 0.0},
		"Shoot": {"files": ["Shoot.fbx", "Soccer Shot.fbx", "Chip.fbx"], "loop": Animation.LOOP_NONE, "strip_xz": true, "max_xz": 0.0},
		"Tackle": {"files": ["Soccer Tackle.fbx", "Tackle.fbx"], "loop": Animation.LOOP_NONE, "strip_xz": true, "max_xz": 0.0},
		"GK_Idle": {"files": ["Goalkeeper Idle.fbx", "GK_Idle.fbx"], "loop": Animation.LOOP_LINEAR, "strip_xz": false, "max_xz": 0.16},
		"GK_Sidestep_Right": {"files": ["Goalkeeper Sidestep.fbx"], "loop": Animation.LOOP_LINEAR, "strip_xz": true, "max_xz": 0.0},
		"GK_Dive_Right": {"files": ["Goalkeeper Diving Save.fbx", "GK_Dive_Right.fbx"], "loop": Animation.LOOP_NONE, "strip_xz": false, "dive_clamp": 0.65},
		"GK_Dive_Left": {"files": ["GK_Dive_Left.fbx", "Goalkeeper Diving Save Left.fbx"], "loop": Animation.LOOP_NONE, "strip_xz": false, "dive_clamp": 0.65},
		"Celebrate": {"files": ["Celebrate.fbx", "Victory.fbx"], "loop": Animation.LOOP_NONE, "strip_xz": true, "max_xz": 0.0},
		"GK_Catch": {"files": ["Goalkeeper Catch.fbx"], "loop": Animation.LOOP_NONE, "strip_xz": true, "max_xz": 0.0},
		"GK_Miss": {"files": ["Goalkeeper Miss.fbx"], "loop": Animation.LOOP_NONE, "strip_xz": true, "max_xz": 0.0},
		"GK_DropKick": {"files": ["Goalkeeper Drop Kick.fbx"], "loop": Animation.LOOP_NONE, "strip_xz": true, "max_xz": 0.0},
		"GK_Pass": {"files": ["Goalkeeper Pass.fbx"], "loop": Animation.LOOP_NONE, "strip_xz": true, "max_xz": 0.0},
		"GK_Throw": {"files": ["Goalie Throw.fbx"], "loop": Animation.LOOP_NONE, "strip_xz": true, "max_xz": 0.0},
		"Receive": {"files": ["Receive Soccerball.fbx"], "loop": Animation.LOOP_NONE, "strip_xz": true, "max_xz": 0.0},
		"Header": {"files": ["Soccer Header.fbx"], "loop": Animation.LOOP_NONE, "strip_xz": true, "max_xz": 0.0},
		"Trip": {"files": ["Soccer Trip.fbx"], "loop": Animation.LOOP_NONE, "strip_xz": true, "max_xz": 0.0},
		"StandingUp": {"files": ["Standing Up.fbx"], "loop": Animation.LOOP_NONE, "strip_xz": true, "max_xz": 0.0},
	}

	var fallback_notes: Array[String] = []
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
			if clip_name == "Shoot" and used_file == "Chip.fbx":
				fallback_notes.append("Shoot<-Chip.fbx")
			var processed := _sanitize_animation(found_anim, cfg)
			lib.add_animation(clip_name, processed)

	# 3. Synthesize mirrored variants & procedural fallbacks
	if not lib.has_animation("Idle") and base_ap and base_ap.get_animation_list().size() > 0:
		var first_anim := base_ap.get_animation(base_ap.get_animation_list()[0]).duplicate() as Animation
		first_anim.loop_mode = Animation.LOOP_LINEAR
		lib.add_animation("Idle", first_anim)

	if not lib.has_animation("Jog_Forward") and lib.has_animation("Idle"):
		missing_spec_clips.append("Jog_Forward")
		lib.add_animation("Jog_Forward", lib.get_animation("Idle").duplicate())

	if not lib.has_animation("Jog_Backward") and lib.has_animation("Jog_Forward"):
		lib.add_animation("Jog_Backward", lib.get_animation("Jog_Forward").duplicate())
	if not lib.has_animation("Jog_Strafe_Left") and lib.has_animation("Jog_Forward"):
		lib.add_animation("Jog_Strafe_Left", lib.get_animation("Jog_Forward").duplicate())
	if not lib.has_animation("Jog_Strafe_Right") and lib.has_animation("Jog_Strafe_Left"):
		lib.add_animation("Jog_Strafe_Right", _mirror_animation_x(lib.get_animation("Jog_Strafe_Left"), sk))

	# Mirror diagonal clips (probe confirmed: Jog Forward Diagonal = +X/+Z = Fwd-Left; Jog Backward Diagonal = -X/-Z = Back-Right)
	if lib.has_animation("Jog_Fwd_Left") and not lib.has_animation("Jog_Fwd_Right"):
		lib.add_animation("Jog_Fwd_Right", _mirror_animation_x(lib.get_animation("Jog_Fwd_Left"), sk))
	elif not lib.has_animation("Jog_Fwd_Left") and lib.has_animation("Jog_Forward"):
		lib.add_animation("Jog_Fwd_Left", lib.get_animation("Jog_Forward").duplicate())
		lib.add_animation("Jog_Fwd_Right", lib.get_animation("Jog_Forward").duplicate())

	if lib.has_animation("Jog_Back_Right") and not lib.has_animation("Jog_Back_Left"):
		lib.add_animation("Jog_Back_Left", _mirror_animation_x(lib.get_animation("Jog_Back_Right"), sk))
	elif not lib.has_animation("Jog_Back_Right") and lib.has_animation("Jog_Backward"):
		lib.add_animation("Jog_Back_Right", lib.get_animation("Jog_Backward").duplicate())
		lib.add_animation("Jog_Back_Left", lib.get_animation("Jog_Backward").duplicate())

	if not lib.has_animation("Sprint") and lib.has_animation("Jog_Forward"):
		fallback_notes.append("Sprint<-Jog_Forward")
		lib.add_animation("Sprint", lib.get_animation("Jog_Forward").duplicate())

	if not lib.has_animation("GK_Idle") and lib.has_animation("Idle"):
		lib.add_animation("GK_Idle", lib.get_animation("Idle").duplicate())

	# Probe confirmed Goalkeeper Sidestep.fbx moves along -X (player's Right) -> mirror for Left
	if lib.has_animation("GK_Sidestep_Right") and not lib.has_animation("GK_Sidestep_Left"):
		lib.add_animation("GK_Sidestep_Left", _mirror_animation_x(lib.get_animation("GK_Sidestep_Right"), sk))
	elif not lib.has_animation("GK_Sidestep_Right"):
		lib.add_animation("GK_Sidestep_Right", lib.get_animation("Jog_Strafe_Right").duplicate())
		lib.add_animation("GK_Sidestep_Left", lib.get_animation("Jog_Strafe_Left").duplicate())

	if not lib.has_animation("GK_Dive_Left") and lib.has_animation("GK_Dive_Right"):
		lib.add_animation("GK_Dive_Left", _mirror_animation_x(lib.get_animation("GK_Dive_Right"), sk))
	elif not lib.has_animation("GK_Dive_Right") and lib.has_animation("GK_Dive_Left"):
		lib.add_animation("GK_Dive_Right", _mirror_animation_x(lib.get_animation("GK_Dive_Left"), sk))

	if not lib.has_animation("Celebrate"):
		fallback_notes.append("Celebrate<-procedural")
		lib.add_animation("Celebrate", _build_procedural_celebrate(sk, sk_rel_path))

	for req in ["Pass", "Shoot", "Tackle", "GK_Dive_Left", "GK_Dive_Right"]:
		if not lib.has_animation(req):
			missing_spec_clips.append("%s (using Idle fallback)" % req)
			if lib.has_animation("Idle"):
				var fb := lib.get_animation("Idle").duplicate() as Animation
				fb.loop_mode = Animation.LOOP_NONE
				lib.add_animation(req, fb)

	if not _logged_fallback_info and not fallback_notes.is_empty():
		_logged_fallback_info = true
		print("[PlayerVisual3D] Local clip mapping: %s (%d clips loaded)" % [", ".join(fallback_notes), lib.get_animation_list().size()])

	if not missing_spec_clips.is_empty():
		push_warning("[PlayerVisual3D] Missing required clips: %s" % ", ".join(missing_spec_clips))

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
		var lower_path := path_str.to_lower()
		if not ("hips" in lower_path or "pelvis" in lower_path):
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

static func _relative_node_path(from_node: Node, to_node: Node) -> String:
	if not to_node:
		return "Skeleton3D"
	var parts: PackedStringArray = []
	var cur: Node = to_node
	while cur and cur != from_node:
		parts.append(String(cur.name))
		cur = cur.get_parent()
	parts.reverse()
	return "/".join(parts) if not parts.is_empty() else String(to_node.name)

static func _find_bone_by_suffix(sk: Skeleton3D, suffix: String) -> int:
	if not sk:
		return -1
	var exact := sk.find_bone(suffix)
	if exact >= 0:
		return exact
	var suffix_lower := suffix.to_lower()
	var best_partial := -1
	for b in range(sk.get_bone_count()):
		var blower := sk.get_bone_name(b).to_lower()
		if blower.ends_with(suffix_lower):
			return b
		if best_partial < 0 and (suffix_lower in blower):
			best_partial = b
	return best_partial

static func _mirror_bone_name(bone_name: String) -> String:
	if "Left" in bone_name:
		return bone_name.replace("Left", "Right")
	if "Right" in bone_name:
		return bone_name.replace("Right", "Left")
	if "left" in bone_name:
		return bone_name.replace("left", "right")
	if "right" in bone_name:
		return bone_name.replace("right", "left")
	if bone_name.ends_with("_L"):
		return bone_name.left(bone_name.length() - 2) + "_R"
	if bone_name.ends_with("_R"):
		return bone_name.left(bone_name.length() - 2) + "_L"
	if bone_name.ends_with(".L"):
		return bone_name.left(bone_name.length() - 2) + ".R"
	if bone_name.ends_with(".R"):
		return bone_name.left(bone_name.length() - 2) + ".L"
	return bone_name

static func _mirror_animation_x(src: Animation, sk: Skeleton3D = null) -> Animation:
	var dst := Animation.new()
	dst.length = src.length
	dst.loop_mode = src.loop_mode
	for ti in range(src.get_track_count()):
		var ttype := src.track_get_type(ti)
		var path := String(src.track_get_path(ti))
		var colon_idx := path.find(":")
		var prefix := path.substr(0, colon_idx + 1) if colon_idx >= 0 else ""
		var bone_name := path.substr(colon_idx + 1) if colon_idx >= 0 else path
		var mirrored_bone := _mirror_bone_name(bone_name)
		var mirrored_path := prefix + mirrored_bone

		var new_t := dst.add_track(ttype)
		dst.track_set_path(new_t, NodePath(mirrored_path))

		var use_rest_mirror := false
		var l_i_rest_inv := Basis.IDENTITY
		var g_i_rest := Basis.IDENTITY
		var g_i_rest_inv := Basis.IDENTITY
		var l_j_rest := Basis.IDENTITY
		var g_j_rest := Basis.IDENTITY
		var g_j_rest_inv := Basis.IDENTITY

		if ttype == Animation.TYPE_ROTATION_3D and sk != null:
			var src_idx := sk.find_bone(bone_name)
			var dst_idx := sk.find_bone(mirrored_bone)
			if src_idx >= 0 and dst_idx >= 0:
				var l_i_rest := sk.get_bone_rest(src_idx).basis.orthonormalized()
				g_i_rest = sk.get_bone_global_rest(src_idx).basis.orthonormalized()
				l_j_rest = sk.get_bone_rest(dst_idx).basis.orthonormalized()
				g_j_rest = sk.get_bone_global_rest(dst_idx).basis.orthonormalized()
				l_i_rest_inv = l_i_rest.inverse()
				g_i_rest_inv = g_i_rest.inverse()
				g_j_rest_inv = g_j_rest.inverse()
				use_rest_mirror = true

		for k in range(src.track_get_key_count(ti)):
			var kt := src.track_get_key_time(ti, k)
			var kv = src.track_get_key_value(ti, k)
			if ttype == Animation.TYPE_POSITION_3D:
				var v := kv as Vector3
				dst.position_track_insert_key(new_t, kt, Vector3(-v.x, v.y, v.z))
			elif ttype == Animation.TYPE_ROTATION_3D:
				var q_pose := (kv as Quaternion).normalized()
				if use_rest_mirror:
					var l_i_pose := Basis(q_pose)
					var dl_i := l_i_rest_inv * l_i_pose
					var d_global := g_i_rest * dl_i * g_i_rest_inv
					var q_g := d_global.get_rotation_quaternion()
					var d_mir := Basis(Quaternion(q_g.x, -q_g.y, -q_g.z, q_g.w).normalized())
					var dl_j := g_j_rest_inv * d_mir * g_j_rest
					var l_j_pose := (l_j_rest * dl_j).orthonormalized()
					dst.rotation_track_insert_key(new_t, kt, l_j_pose.get_rotation_quaternion())
				else:
					dst.rotation_track_insert_key(new_t, kt, Quaternion(q_pose.x, -q_pose.y, -q_pose.z, q_pose.w))
			elif ttype == Animation.TYPE_SCALE_3D:
				dst.scale_track_insert_key(new_t, kt, kv)
	return dst

static func _build_procedural_celebrate(sk: Skeleton3D, sk_rel_path: String = "Skeleton3D") -> Animation:
	var anim := Animation.new()
	anim.length = 1.8
	anim.loop_mode = Animation.LOOP_NONE
	if not sk:
		return anim

	var add_rot := func(bone_suffix: String, keys: Array) -> void:
		var idx := _find_bone_by_suffix(sk, bone_suffix)
		if idx < 0:
			return
		var actual_name := sk.get_bone_name(idx)
		var rest_q := sk.get_bone_rest(idx).basis.get_rotation_quaternion()
		var t := anim.add_track(Animation.TYPE_ROTATION_3D)
		anim.track_set_path(t, NodePath(sk_rel_path + ":" + actual_name))
		for pair in keys:
			var kt: float = float(pair[0])
			var euler_deg: Vector3 = pair[1]
			var delta_q := Quaternion.from_euler(Vector3(
				deg_to_rad(euler_deg.x), deg_to_rad(euler_deg.y), deg_to_rad(euler_deg.z)
			))
			anim.rotation_track_insert_key(t, kt, (rest_q * delta_q).normalized())

	var hips_idx := _find_bone_by_suffix(sk, "Hips")
	if hips_idx >= 0:
		var hips_name := sk.get_bone_name(hips_idx)
		var h0 := sk.get_bone_rest(hips_idx).origin
		var ht := anim.add_track(Animation.TYPE_POSITION_3D)
		anim.track_set_path(ht, NodePath(sk_rel_path + ":" + hips_name))
		anim.position_track_insert_key(ht, 0.0, h0)
		anim.position_track_insert_key(ht, 0.25, h0 + Vector3(0.0, 0.28, 0.0))
		anim.position_track_insert_key(ht, 0.50, h0)
		anim.position_track_insert_key(ht, 0.80, h0 + Vector3(0.0, 0.24, 0.0))
		anim.position_track_insert_key(ht, 1.05, h0)
		anim.position_track_insert_key(ht, 1.80, h0)

	add_rot.call("Spine2", [[0.0, Vector3.ZERO], [0.3, Vector3(-12.0, 0.0, 0.0)], [1.1, Vector3(-10.0, 0.0, 0.0)], [1.8, Vector3.ZERO]])
	add_rot.call("LeftArm", [[0.0, Vector3.ZERO], [0.25, Vector3(-135.0, 0.0, -25.0)], [1.15, Vector3(-130.0, 0.0, -20.0)], [1.8, Vector3.ZERO]])
	add_rot.call("RightArm", [[0.0, Vector3.ZERO], [0.25, Vector3(-135.0, 0.0, 25.0)], [1.15, Vector3(-130.0, 0.0, 20.0)], [1.8, Vector3.ZERO]])
	add_rot.call("LeftForeArm", [[0.0, Vector3.ZERO], [0.25, Vector3(0.0, 0.0, -18.0)], [1.8, Vector3.ZERO]])
	add_rot.call("RightForeArm", [[0.0, Vector3.ZERO], [0.25, Vector3(0.0, 0.0, 18.0)], [1.8, Vector3.ZERO]])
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

		_configure_skinned_meshes(skinned_root)

		anim_player = _find_first_of_type(skinned_root, "AnimationPlayer") as AnimationPlayer
		if anim_player == null:
			anim_player = AnimationPlayer.new()
			skinned_root.add_child(anim_player)

		for existing_lib in anim_player.get_animation_library_list():
			anim_player.remove_animation_library(existing_lib)
		anim_player.add_animation_library("", _cached_anim_lib)

		_build_animation_tree()

func _configure_skinned_meshes(root_node: Node) -> void:
	var meshes: Array[MeshInstance3D] = []
	_collect_mesh_instances(root_node, meshes)
	for mi in meshes:
		var part_cls := _classify_mesh_part(mi.name)
		if part_cls == PART_HAIR and _cached_hair_mat:
			mi.material_override = _cached_hair_mat
			continue
		if part_cls == PART_EYELASH and _cached_eyelash_mat:
			mi.material_override = _cached_eyelash_mat
			continue

		var surf_cnt := mi.mesh.get_surface_count() if mi.mesh else 0
		if surf_cnt <= 1:
			var src_mat := mi.get_active_material(0) if surf_cnt > 0 else null
			var a_tex: Texture2D = (src_mat as BaseMaterial3D).albedo_texture if src_mat is BaseMaterial3D else null
			var n_tex: Texture2D = (src_mat as BaseMaterial3D).normal_texture if src_mat is BaseMaterial3D else null
			mi.material_override = _get_or_create_skinned_mat(a_tex, n_tex)
		else:
			for s in range(surf_cnt):
				var src_mat := mi.get_active_material(s)
				var a_tex: Texture2D = (src_mat as BaseMaterial3D).albedo_texture if src_mat is BaseMaterial3D else null
				var n_tex: Texture2D = (src_mat as BaseMaterial3D).normal_texture if src_mat is BaseMaterial3D else null
				mi.set_surface_override_material(s, _get_or_create_skinned_mat(a_tex, n_tex))
		mi.set_instance_shader_parameter("part_mode", part_cls)

func _setup_back_number() -> void:
	if back_number_mesh and is_instance_valid(back_number_mesh):
		return
	if _cached_jersey_mesh == null or _cached_jersey_mat == null:
		return

	back_number_mesh = MeshInstance3D.new()
	back_number_mesh.name = "BackJerseyNumber"
	back_number_mesh.mesh = _cached_jersey_mesh
	back_number_mesh.material_override = _cached_jersey_mat
	back_number_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	back_number_mesh.set_instance_shader_parameter("jersey_idx", clampi(jersey_number - 1, 0, 10))
	back_number_mesh.set_instance_shader_parameter("ink_color", number_ink_color)

	if using_skinned_model and skinned_root:
		var sk := _find_first_of_type(skinned_root, "Skeleton3D") as Skeleton3D
		var spine2_idx := _find_bone_by_suffix(sk, "Spine2")
		if sk and spine2_idx >= 0:
			spine2_attachment = BoneAttachment3D.new()
			spine2_attachment.name = "Spine2NumberAttachment"
			spine2_attachment.bone_name = sk.get_bone_name(spine2_idx)
			sk.add_child(spine2_attachment)
			# Mixamo Spine2 rest origin sits at (0, 1.3317, 0.0038), shirt back at z ~= -0.1213
			back_number_mesh.position = Vector3(0.0, 0.025, -0.138)
			spine2_attachment.add_child(back_number_mesh)
			return

	# Fallback capsule rig: -Z is forward, +Z is back
	if torso_mesh:
		back_number_mesh.position = Vector3(0.0, 0.14, 0.218)
		back_number_mesh.rotation = Vector3(0.0, PI, 0.0)
		torso_mesh.add_child(back_number_mesh)

func _build_animation_tree() -> void:
	if anim_tree:
		anim_tree.queue_free()

	anim_tree = AnimationTree.new()
	anim_tree.name = "AnimationTree"
	skinned_root.add_child(anim_tree)

	var blend_tree := AnimationNodeBlendTree.new()

	var bs := AnimationNodeBlendSpace2D.new()
	bs.min_space = Vector2(-5.0, -4.5)
	bs.max_space = Vector2(5.0, 8.5)
	bs.auto_triangles = true
	bs.blend_mode = AnimationNodeBlendSpace2D.BLEND_MODE_INTERPOLATED

	var add_bs_pt := func(pos_v: Vector2, clip: String) -> void:
		var node := AnimationNodeAnimation.new()
		node.animation = clip
		bs.add_blend_point(node, pos_v, -1, StringName(clip))

	var idle_clip := "GK_Idle" if is_gk else "Idle"
	var strafe_l_clip := "GK_Sidestep_Left" if is_gk else "Jog_Strafe_Left"
	var strafe_r_clip := "GK_Sidestep_Right" if is_gk else "Jog_Strafe_Right"

	add_bs_pt.call(Vector2(0.0, 0.0), idle_clip)
	add_bs_pt.call(Vector2(0.0, 4.2), "Jog_Forward")
	add_bs_pt.call(Vector2(0.0, -3.5), "Jog_Backward")
	add_bs_pt.call(Vector2(-3.2, 3.0), "Jog_Fwd_Left")
	add_bs_pt.call(Vector2(3.2, 3.0), "Jog_Fwd_Right")
	add_bs_pt.call(Vector2(-3.2, -2.5), "Jog_Back_Left")
	add_bs_pt.call(Vector2(3.2, -2.5), "Jog_Back_Right")
	add_bs_pt.call(Vector2(-4.0, 0.0), strafe_l_clip)
	add_bs_pt.call(Vector2(4.0, 0.0), strafe_r_clip)
	add_bs_pt.call(Vector2(0.0, 7.2), "Sprint")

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
	anim_tree.set(&"parameters/Locomotion/blend_position", Vector2.ZERO)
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
		var meshes: Array[MeshInstance3D] = []
		_collect_mesh_instances(skinned_root, meshes)
		for mi in meshes:
			var part_cls := _classify_mesh_part(mi.name)
			if part_cls != PART_HAIR and part_cls != PART_EYELASH:
				apply_to.call(mi, -1)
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
	p_discontinuous: bool,
	p_vel_3d: Vector3 = Vector3.INF
) -> void:
	position = p_pos_3d
	rotation.y = p_facing_rad - PI * 0.5
	playback_speed_mult = maxf(0.25, p_playback_speed)
	is_playback_active = p_is_playing

	var world_vel := Vector3.ZERO
	if p_vel_3d.is_finite():
		world_vel = Vector3(p_vel_3d.x, 0.0, p_vel_3d.z)
	elif has_prev_pos and not p_discontinuous and delta > 0.0001:
		var disp := p_pos_3d - prev_pos_3d
		disp.y = 0.0
		world_vel = disp / maxf(delta * playback_speed_mult, 0.001)
	elif p_inst_speed > 0.0:
		world_vel = -basis.z * p_inst_speed

	var target_speed := p_inst_speed if p_inst_speed >= 0.0 else world_vel.length()
	if world_vel.length_squared() < 0.0001 and target_speed > 0.01:
		world_vel = -basis.z * target_speed

	# Project world velocity into Player3D local frame (-Z forward, +X right)
	var local_vel := basis.inverse() * world_vel
	var target_loco := Vector2(
		clampf(local_vel.x, -5.0, 5.0),
		clampf(-local_vel.z, -4.5, 8.5)
	)

	prev_pos_3d = p_pos_3d
	has_prev_pos = true

	if p_discontinuous:
		smoothed_loco_vec = target_loco
		smoothed_speed = clampf(target_speed, 0.0, 9.5)
	else:
		var alpha := 1.0 - exp(-12.0 * clampf(delta, 0.001, 0.1))
		smoothed_loco_vec = smoothed_loco_vec.lerp(target_loco, alpha)
		smoothed_speed = lerpf(smoothed_speed, clampf(target_speed, 0.0, 9.5), alpha)

	# Drive active one-shot countdown & Trip -> StandingUp follow-up chaining
	if is_playback_active:
		var scaled_dt := delta * playback_speed_mult
		if active_action_timer > 0.0:
			active_action_timer = maxf(0.0, active_action_timer - scaled_dt)
			if active_action_timer <= 0.0:
				active_action = &""
		if followup_countdown > 0.0 and pending_followup_action != &"":
			followup_countdown = maxf(0.0, followup_countdown - scaled_dt)
			if followup_countdown <= 0.0:
				var next_act := pending_followup_action
				pending_followup_action = &""
				_fire_action_immediate(next_act)

	if using_skinned_model and anim_tree:
		anim_tree.set(&"parameters/Locomotion/blend_position", smoothed_loco_vec)
		if is_playback_active:
			var loco_mult := 1.0
			var mag := smoothed_loco_vec.length()
			if mag >= 0.45:
				var ref_speed := lerpf(3.1, 6.2, clampf((mag - 1.5) / 6.0, 0.0, 1.0))
				loco_mult = clampf(mag / ref_speed, 0.68, 1.45)
			anim_tree.set(&"parameters/LocoTimeScale/scale", loco_mult * playback_speed_mult)
			anim_tree.set(&"parameters/ActionTimeScale/scale", current_action_scale * playback_speed_mult)
		else:
			anim_tree.set(&"parameters/LocoTimeScale/scale", 0.0)
			anim_tree.set(&"parameters/ActionTimeScale/scale", 0.0)
	else:
		_update_fallback_pose(delta)

	if contact_shadow:
		var lift := 0.0
		if not using_skinned_model and model_pivot:
			lift = maxf(0.0, model_pivot.position.y)
		elif active_action == &"GK_Dive_Left" or active_action == &"GK_Dive_Right" or fallback_action == &"GK_Dive_Left" or fallback_action == &"GK_Dive_Right":
			lift = 0.16
		elif active_action == &"Header" or fallback_action == &"Header":
			lift = 0.24
		var fade := 1.0 - clampf(lift / 0.65, 0.0, 0.55)
		contact_shadow.set_instance_shader_parameter("shadow_opacity", contact_shadow_base_opacity * fade)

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
			&"Pass", &"Shoot", &"GK_Pass", &"GK_DropKick":
				lean_x += pulse * 0.32
				bob_y += pulse * 0.06
			&"Receive":
				lean_x -= pulse * 0.12
				bob_y -= pulse * 0.05
			&"Header":
				bob_y += pulse * 0.32
				lean_x += pulse * 0.22
			&"Tackle":
				bob_y -= pulse * 0.34
				lean_x += pulse * 0.48
			&"Trip":
				bob_y -= clampf(prog * 1.2, 0.0, 1.0) * 0.36
				lean_x += clampf(prog * 1.2, 0.0, 1.0) * 0.85
			&"StandingUp":
				bob_y -= (1.0 - prog) * 0.34
				lean_x += (1.0 - prog) * 0.65
			&"GK_Catch":
				bob_y += pulse * 0.10
				lean_x += pulse * 0.18
			&"GK_Miss":
				bob_y += absf(sin(prog * PI * 2.0)) * 0.16
				lean_x -= 0.15 * pulse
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
	# Do not interrupt higher-priority active action (e.g., Receive cancelling Shoot or GK_Dive)
	if active_action != &"" and active_action_timer > 0.0:
		var cur_pri := int(ACTION_PRIORITY.get(active_action, 2))
		var new_pri := int(ACTION_PRIORITY.get(action_name, 2))
		if new_pri < cur_pri:
			return
	pending_followup_action = &""
	followup_countdown = 0.0
	_fire_action_immediate(action_name)

func _fire_action_immediate(action_name: StringName) -> void:
	var clip_str := String(action_name)
	active_action = action_name
	var act_scale := float(ACTION_TIME_SCALES.get(action_name, 1.6))

	if using_skinned_model and anim_tree and _cached_anim_lib and _cached_anim_lib.has_animation(clip_str):
		var clip_anim := _cached_anim_lib.get_animation(clip_str)
		var play_len := (clip_anim.length / maxf(act_scale, 0.1)) if clip_anim else float(ACTION_DURATIONS.get(action_name, 0.7))
		active_action_timer = clampf(play_len, 0.25, 2.2)

		var blend_tree := anim_tree.tree_root as AnimationNodeBlendTree
		if blend_tree:
			var action_node := blend_tree.get_node(&"ActionAnim") as AnimationNodeAnimation
			if action_node:
				action_node.animation = action_name
		current_action_scale = act_scale
		anim_tree.set(&"parameters/ActionTimeScale/scale", current_action_scale * playback_speed_mult if is_playback_active else 0.0)
		anim_tree.set(&"parameters/ActionOneShot/request", AnimationNodeOneShot.ONE_SHOT_REQUEST_FIRE)

		if action_name == &"Trip" and _cached_anim_lib.has_animation("StandingUp"):
			pending_followup_action = &"StandingUp"
			followup_countdown = maxf(0.18, play_len - 0.12)
	else:
		fallback_action = action_name
		fallback_action_duration = float(ACTION_DURATIONS.get(action_name, 0.7))
		fallback_action_timer = fallback_action_duration
		active_action_timer = fallback_action_duration
		if action_name == &"Trip":
			pending_followup_action = &"StandingUp"
			followup_countdown = maxf(0.18, fallback_action_duration - 0.10)

func clear_one_shots() -> void:
	if using_skinned_model and anim_tree:
		anim_tree.set(&"parameters/ActionOneShot/request", AnimationNodeOneShot.ONE_SHOT_REQUEST_ABORT)
	active_action = &""
	active_action_timer = 0.0
	pending_followup_action = &""
	followup_countdown = 0.0
	fallback_action = &""
	fallback_action_timer = 0.0
	if model_pivot and not using_skinned_model:
		model_pivot.position = Vector3.ZERO
		model_pivot.rotation = Vector3.ZERO

func reset_motion() -> void:
	has_prev_pos = false
	smoothed_speed = 0.0
	smoothed_loco_vec = Vector2.ZERO
	stride_phase = 0.0
	clear_one_shots()
	if using_skinned_model and anim_tree:
		anim_tree.set(&"parameters/Locomotion/blend_position", Vector2.ZERO)
		anim_tree.set(&"parameters/LocoTimeScale/scale", 1.0)

static func _find_first_of_type(node: Node, type_name: String) -> Node:
	if node.get_class() == type_name:
		return node
	for child in node.get_children():
		var found := _find_first_of_type(child, type_name)
		if found:
			return found
	return null
