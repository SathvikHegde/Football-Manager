extends Node3D
class_name GrassShells3D

const SHELL_SHADER: Shader = preload("res://shaders/grass_shell.gdshader")
const GraphicsSettingsScript = preload("res://scripts/graphics_settings_3d.gd")

const MAX_SHELLS: int = 9
const Y_MIN: float = 0.007
const Y_MAX: float = 0.044
const PLANE_SIZE: Vector2 = Vector2(109.0, 72.0)

var shell_meshes: Array[MeshInstance3D] = []
var shell_mats: Array[ShaderMaterial] = []
var shared_plane: PlaneMesh = null
var active_count: int = 0
var is_headless: bool = false
var current_wind: float = 0.05
var entity_buf: Array[Vector4] = []

func _init() -> void:
	entity_buf.resize(8)
	for i in range(8):
		entity_buf[i] = Vector4(0.0, 0.0, 0.0, 0.0)

func _exit_tree() -> void:
	for mat in shell_mats:
		if mat:
			mat.set_shader_parameter("scuff_map_tex", null)
			mat.set_shader_parameter("has_scuff_tex", false)
	shell_mats.clear()
	shell_meshes.clear()
	shared_plane = null

func setup() -> void:
	is_headless = GraphicsSettingsScript.is_headless()
	if not shell_meshes.is_empty():
		return

	shared_plane = PlaneMesh.new()
	shared_plane.size = PLANE_SIZE
	shared_plane.subdivide_width = 1
	shared_plane.subdivide_depth = 1

	for i in range(MAX_SHELLS):
		var mat := ShaderMaterial.new()
		mat.shader = SHELL_SHADER
		mat.set_shader_parameter("layer_t", float(i + 1) / float(MAX_SHELLS))
		mat.set_shader_parameter("wind_strength", current_wind)
		mat.set_shader_parameter("has_scuff_tex", false)
		mat.set_shader_parameter("entity_pos", entity_buf)
		# Render highest shell first for early-Z fillrate wins with opaque alpha-scissor blades
		mat.render_priority = 0

		var mi := MeshInstance3D.new()
		mi.name = "GrassShell_%d" % i
		mi.mesh = shared_plane
		mi.material_override = mat
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.visible = false
		add_child(mi)

		shell_meshes.append(mi)
		shell_mats.append(mat)

func set_shell_count(count: int) -> void:
	active_count = clampi(count, 0, MAX_SHELLS)
	var show_any := (active_count > 0) and (not is_headless)
	for i in range(shell_meshes.size()):
		var mi := shell_meshes[i]
		var mat := shell_mats[i]
		if show_any and i < active_count:
			# Stack active layers evenly from Y_MIN to Y_MAX
			var t := float(i + 1) / float(active_count)
			mi.position.y = lerpf(Y_MIN, Y_MAX, float(i) / maxf(1.0, float(active_count - 1))) if active_count > 1 else (Y_MIN + 0.012)
			mi.visible = true
			mat.set_shader_parameter("layer_t", t)
		else:
			mi.visible = false

func get_shell_count() -> int:
	return active_count

func get_visible_shell_count() -> int:
	var c := 0
	for mi in shell_meshes:
		if mi and mi.visible:
			c += 1
	return c

func set_weather_wind(wind: float) -> void:
	current_wind = clampf(wind, 0.0, 0.35)
	for mat in shell_mats:
		mat.set_shader_parameter("wind_strength", current_wind)

func set_scuff_texture(tex: Texture2D, has_tex: bool) -> void:
	var active := has_tex and (tex != null) and (not is_headless)
	for mat in shell_mats:
		mat.set_shader_parameter("has_scuff_tex", active)
		mat.set_shader_parameter("scuff_map_tex", tex if active else null)

func update_entities(ball_xz: Vector3, ball_height: float, player_nodes: Array, camera: Camera3D) -> void:
	if active_count <= 0 or is_headless:
		return
	var cam_pos := camera.global_position if camera else Vector3(0.0, 22.0, 38.0)

	# Slot 0: ball (flattens gently when near ground)
	var b_str := 1.0 - clampf(ball_height / 0.45, 0.0, 1.0)
	entity_buf[0] = Vector4(ball_xz.x, ball_xz.z, 0.38 if b_str > 0.05 else 0.0, b_str * 0.90)

	# Pick nearest 7 players to camera (simple O(22) partial selection)
	var dists: Array[Dictionary] = []
	for i in range(player_nodes.size()):
		var pn := player_nodes[i] as Node3D
		if not pn or not pn.visible:
			continue
		var d2 := pn.position.distance_squared_to(cam_pos)
		dists.append({"d2": d2, "p": pn.position})
	dists.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return float(a["d2"]) < float(b["d2"]))

	for slot in range(1, 8):
		if slot - 1 < dists.size():
			var p: Vector3 = dists[slot - 1]["p"]
			entity_buf[slot] = Vector4(p.x, p.z, 0.62, 1.0)
		else:
			entity_buf[slot] = Vector4(0.0, 0.0, 0.0, 0.0)

	for i in range(active_count):
		shell_mats[i].set_shader_parameter("entity_pos", entity_buf)

