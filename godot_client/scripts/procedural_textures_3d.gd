extends RefCounted
class_name ProceduralTextures3D

const TEX_SIZE: int = 512

var _cache: Dictionary = {}

func get_set(kind: String) -> Dictionary:
	if _cache.has(kind):
		return _cache[kind] as Dictionary
	var result: Dictionary = {}
	match kind:
		"concrete":
			result = _build_concrete()
		"concrete_dark":
			result = _build_concrete_dark()
		"steel":
			result = _build_steel()
		"glazing":
			result = _build_glazing()
		"skybox_glass":
			result = _build_skybox_glass()
		"tarmac":
			result = _build_tarmac()
		_:
			push_warning("[ProceduralTextures3D] Unknown texture set: %s" % kind)
			result = {}
	_cache[kind] = result
	return result

func clear_cache() -> void:
	_cache.clear()

func _make_noise_image(
	seed_val: int,
	freq: float,
	octaves: int,
	noise_type: int = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
) -> Image:
	var n := FastNoiseLite.new()
	n.seed = seed_val
	n.noise_type = noise_type
	n.frequency = freq
	n.fractal_type = FastNoiseLite.FRACTAL_FBM
	n.fractal_octaves = octaves
	var img := n.get_seamless_image(TEX_SIZE, TEX_SIZE, false, false, 0.1, false)
	img.convert(Image.FORMAT_RGBA8)
	return img

func _tint_blend(dst: Image, col: Color) -> void:
	var ov := Image.create(TEX_SIZE, TEX_SIZE, false, Image.FORMAT_RGBA8)
	ov.fill(col)
	dst.blend_rect(ov, Rect2i(0, 0, TEX_SIZE, TEX_SIZE), Vector2i.ZERO)

func _blend_box(dst: Image, x: int, y: int, w: int, h: int, col: Color) -> void:
	if w <= 0 or h <= 0:
		return
	var cx := clampi(x, 0, TEX_SIZE)
	var cy := clampi(y, 0, TEX_SIZE)
	var cw := clampi(x + w, 0, TEX_SIZE) - cx
	var ch := clampi(y + h, 0, TEX_SIZE) - cy
	if cw <= 0 or ch <= 0:
		return
	var box := Image.create(cw, ch, false, Image.FORMAT_RGBA8)
	box.fill(col)
	dst.blend_rect(box, Rect2i(0, 0, cw, ch), Vector2i(cx, cy))

func _make_normal_tex(height_img: Image, strength: float) -> ImageTexture:
	var h := height_img.duplicate() as Image
	h.bump_map_to_normal_map(strength)
	h.generate_mipmaps()
	return ImageTexture.create_from_image(h)

func _finalize_tex(img: Image) -> ImageTexture:
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)

func _build_concrete_triplet(seed_val: int, base_col: Color, seam_dark: float, rain_alpha: float) -> Dictionary:
	var albedo := _make_noise_image(seed_val, 0.022, 4)
	_tint_blend(albedo, Color(base_col.r, base_col.g, base_col.b, 0.72))

	var height := _make_noise_image(seed_val + 11, 0.045, 4)
	var rough := _make_noise_image(seed_val + 23, 0.032, 3)
	_tint_blend(rough, Color(0.88, 0.88, 0.88, 0.65))

	# Stamp board-formed concrete panel seams & tie-rod holes
	var seam_col := Color(seam_dark, seam_dark, seam_dark * 1.04, 0.58)
	var seam_h := Color(0.18, 0.18, 0.18, 0.80)
	var hi_col := Color(minf(base_col.r + 0.10, 1.0), minf(base_col.g + 0.10, 1.0), minf(base_col.b + 0.10, 1.0), 0.18)
	for py in range(0, TEX_SIZE, 64):
		_blend_box(albedo, 0, py, TEX_SIZE, 2, seam_col)
		_blend_box(albedo, 0, py + 2, TEX_SIZE, 2, hi_col)
		_blend_box(height, 0, py, TEX_SIZE, 3, seam_h)
		_blend_box(rough, 0, py, TEX_SIZE, 3, Color(0.96, 0.96, 0.96, 0.55))

	for px in range(0, TEX_SIZE, 128):
		_blend_box(albedo, px, 0, 2, TEX_SIZE, seam_col)
		_blend_box(height, px, 0, 3, TEX_SIZE, seam_h)
		for py in range(32, TEX_SIZE, 64):
			for tx in [px + 20, px + 104]:
				_blend_box(albedo, tx, py - 2, 5, 5, Color(seam_dark * 0.8, seam_dark * 0.8, seam_dark * 0.85, 0.65))
				_blend_box(height, tx, py - 2, 5, 5, Color(0.10, 0.10, 0.10, 0.85))

	# Subtle vertical rain weathering streaks
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_val + 91
	for i in range(44):
		var sx := rng.randi_range(0, TEX_SIZE - 8)
		var sy := rng.randi_range(0, TEX_SIZE - 120)
		var sw := rng.randi_range(2, 10)
		var sh := rng.randi_range(50, 220)
		var a := rng.randf_range(0.04, rain_alpha)
		_blend_box(albedo, sx, sy, sw, sh, Color(0.22, 0.24, 0.23, a))
		_blend_box(rough, sx, sy, sw, sh, Color(0.72, 0.72, 0.72, a * 1.4))

	return {
		"albedo": _finalize_tex(albedo),
		"normal": _make_normal_tex(height, 2.2),
		"roughness": _finalize_tex(rough),
	}

func _build_concrete() -> Dictionary:
	return _build_concrete_triplet(1047, Color(0.58, 0.60, 0.63), 0.28, 0.12)

func _build_concrete_dark() -> Dictionary:
	return _build_concrete_triplet(2083, Color(0.30, 0.33, 0.37), 0.14, 0.16)

func _build_steel() -> Dictionary:
	var n_base := FastNoiseLite.new()
	n_base.seed = 3191
	n_base.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	n_base.frequency = 0.05
	var albedo := n_base.get_seamless_image(TEX_SIZE, TEX_SIZE, false, false, 0.1, false)
	albedo.convert(Image.FORMAT_RGBA8)
	_tint_blend(albedo, Color(0.20, 0.23, 0.27, 0.76))

	var height := Image.create(TEX_SIZE, TEX_SIZE, false, Image.FORMAT_RGBA8)
	height.fill(Color(0.5, 0.5, 0.5, 1.0))
	var rough := Image.create(TEX_SIZE, TEX_SIZE, false, Image.FORMAT_RGBA8)
	rough.fill(Color(0.42, 0.42, 0.42, 1.0))

	# Directional brushed micro-scratches + riveted structural panel seams
	var rng := RandomNumberGenerator.new()
	rng.seed = 3209
	for i in range(180):
		var sy := rng.randi_range(0, TEX_SIZE - 2)
		var sx := rng.randi_range(0, TEX_SIZE - 60)
		var sw := rng.randi_range(40, 220)
		var tone := rng.randf_range(0.16, 0.38)
		_blend_box(albedo, sx, sy, sw, 1, Color(tone, tone * 1.04, tone * 1.12, 0.18))
		_blend_box(height, sx, sy, sw, 1, Color(tone + 0.25, tone + 0.25, tone + 0.25, 0.32))
		_blend_box(rough, sx, sy, sw, 1, Color(0.32 + tone * 0.45, 0.32 + tone * 0.45, 0.32 + tone * 0.45, 0.28))

	for py in range(0, TEX_SIZE, 128):
		_blend_box(albedo, 0, py, TEX_SIZE, 2, Color(0.08, 0.10, 0.12, 0.70))
		_blend_box(height, 0, py, TEX_SIZE, 2, Color(0.18, 0.18, 0.18, 0.85))
	for px in range(0, TEX_SIZE, 128):
		_blend_box(albedo, px, 0, 2, TEX_SIZE, Color(0.08, 0.10, 0.12, 0.70))
		_blend_box(height, px, 0, 2, TEX_SIZE, Color(0.18, 0.18, 0.18, 0.85))
		for py in range(12, TEX_SIZE, 32):
			_blend_box(height, px + 6, py, 4, 4, Color(0.82, 0.82, 0.82, 0.70))
			_blend_box(height, px - 10, py, 4, 4, Color(0.82, 0.82, 0.82, 0.70))

	return {
		"albedo": _finalize_tex(albedo),
		"normal": _make_normal_tex(height, 1.8),
		"roughness": _finalize_tex(rough),
	}

func _build_glazing() -> Dictionary:
	# Translucent ribbed polycarbonate roof skylight banding
	var albedo := Image.create(TEX_SIZE, TEX_SIZE, false, Image.FORMAT_RGBA8)
	albedo.fill(Color(0.76, 0.84, 0.90, 0.56))
	var height := Image.create(TEX_SIZE, TEX_SIZE, false, Image.FORMAT_RGBA8)
	height.fill(Color(0.50, 0.50, 0.50, 1.0))
	var rough := Image.create(TEX_SIZE, TEX_SIZE, false, Image.FORMAT_RGBA8)
	rough.fill(Color(0.26, 0.26, 0.26, 1.0))

	for px in range(0, TEX_SIZE, 16):
		_blend_box(albedo, px, 0, 3, TEX_SIZE, Color(0.92, 0.96, 1.0, 0.42))
		_blend_box(albedo, px + 3, 0, 2, TEX_SIZE, Color(0.45, 0.55, 0.66, 0.35))
		_blend_box(height, px, 0, 4, TEX_SIZE, Color(0.78, 0.78, 0.78, 0.72))
		_blend_box(height, px + 4, 0, 4, TEX_SIZE, Color(0.32, 0.32, 0.32, 0.65))
		_blend_box(rough, px, 0, 4, TEX_SIZE, Color(0.18, 0.18, 0.18, 0.55))

	# Structural cross purlins
	for py in range(0, TEX_SIZE, 128):
		_blend_box(albedo, 0, py, TEX_SIZE, 6, Color(0.26, 0.30, 0.36, 0.82))
		_blend_box(height, 0, py, TEX_SIZE, 6, Color(0.15, 0.15, 0.15, 0.85))
		_blend_box(rough, 0, py, TEX_SIZE, 6, Color(0.52, 0.52, 0.52, 0.80))

	return {
		"albedo": _finalize_tex(albedo),
		"normal": _make_normal_tex(height, 2.0),
		"roughness": _finalize_tex(rough),
	}

func _build_skybox_glass() -> Dictionary:
	# Executive suite vertical mullion grid + warm interior emissive lounge glow
	var albedo := Image.create(TEX_SIZE, TEX_SIZE, false, Image.FORMAT_RGBA8)
	albedo.fill(Color(0.08, 0.12, 0.17, 1.0))
	var height := Image.create(TEX_SIZE, TEX_SIZE, false, Image.FORMAT_RGBA8)
	height.fill(Color(0.50, 0.50, 0.50, 1.0))
	var rough := Image.create(TEX_SIZE, TEX_SIZE, false, Image.FORMAT_RGBA8)
	rough.fill(Color(0.10, 0.10, 0.10, 1.0))
	var emission := Image.create(TEX_SIZE, TEX_SIZE, false, Image.FORMAT_RGBA8)
	emission.fill(Color(0.0, 0.0, 0.0, 1.0))

	var rng := RandomNumberGenerator.new()
	rng.seed = 4421
	var suite_w := 128
	var suite_h := 256
	for sy in range(0, TEX_SIZE, suite_h):
		for sx in range(0, TEX_SIZE, suite_w):
			var lit := rng.randf() < 0.82
			if lit:
				var warmth := rng.randf()
				var glow := Color(1.0, 0.78 + warmth * 0.14, 0.44 + warmth * 0.24, 1.0)
				var dim := rng.randf_range(0.55, 1.0)
				# Warm ceiling wash inside suite (brighter near top/center, table silhouette near bottom)
				_blend_box(emission, sx + 8, sy + 24, suite_w - 16, suite_h - 48, Color(glow.r * dim, glow.g * dim, glow.b * dim, 0.90))
				_blend_box(emission, sx + 14, sy + 32, suite_w - 28, 34, Color(minf(glow.r * 1.15, 1.0), minf(glow.g * 1.10, 1.0), minf(glow.b * 1.05, 1.0), 0.75))
				# Dark silhouette hints (bar / seated guests)
				_blend_box(emission, sx + 16, sy + suite_h - 76, suite_w - 32, 40, Color(0.12, 0.08, 0.05, 0.65))
				_blend_box(albedo, sx + 8, sy + 24, suite_w - 16, suite_h - 48, Color(0.28, 0.25, 0.20, 0.55))
			else:
				_blend_box(albedo, sx + 8, sy + 24, suite_w - 16, suite_h - 48, Color(0.10, 0.15, 0.22, 0.75))

			# Suite divider pillars (dark steel/concrete)
			_blend_box(albedo, sx, sy, 8, suite_h, Color(0.16, 0.19, 0.23, 1.0))
			_blend_box(height, sx, sy, 8, suite_h, Color(0.88, 0.88, 0.88, 1.0))
			_blend_box(rough, sx, sy, 8, suite_h, Color(0.55, 0.55, 0.55, 1.0))
			_blend_box(emission, sx, sy, 8, suite_h, Color(0.0, 0.0, 0.0, 1.0))

			# Thin window mullions inside each suite
			for mx in [sx + 42, sx + 84]:
				_blend_box(albedo, mx, sy, 4, suite_h, Color(0.12, 0.15, 0.19, 1.0))
				_blend_box(height, mx, sy, 4, suite_h, Color(0.76, 0.76, 0.76, 1.0))
				_blend_box(rough, mx, sy, 4, suite_h, Color(0.45, 0.45, 0.45, 1.0))
				_blend_box(emission, mx, sy, 4, suite_h, Color(0.0, 0.0, 0.0, 1.0))

		# Horizontal slab spandrels top/bottom of suite band
		_blend_box(albedo, 0, sy, TEX_SIZE, 22, Color(0.16, 0.19, 0.23, 1.0))
		_blend_box(height, 0, sy, TEX_SIZE, 22, Color(0.90, 0.90, 0.90, 1.0))
		_blend_box(rough, 0, sy, TEX_SIZE, 22, Color(0.65, 0.65, 0.65, 1.0))
		_blend_box(emission, 0, sy, TEX_SIZE, 22, Color(0.0, 0.0, 0.0, 1.0))
		_blend_box(albedo, 0, sy + suite_h - 24, TEX_SIZE, 24, Color(0.15, 0.18, 0.22, 1.0))
		_blend_box(height, 0, sy + suite_h - 24, TEX_SIZE, 24, Color(0.90, 0.90, 0.90, 1.0))
		_blend_box(rough, 0, sy + suite_h - 24, TEX_SIZE, 24, Color(0.65, 0.65, 0.65, 1.0))
		_blend_box(emission, 0, sy + suite_h - 24, TEX_SIZE, 24, Color(0.0, 0.0, 0.0, 1.0))

	return {
		"albedo": _finalize_tex(albedo),
		"normal": _make_normal_tex(height, 2.4),
		"roughness": _finalize_tex(rough),
		"emission": _finalize_tex(emission),
	}

func _build_tarmac() -> Dictionary:
	var albedo := _make_noise_image(5501, 0.09, 5)
	_tint_blend(albedo, Color(0.13, 0.15, 0.18, 0.72))
	var height := _make_noise_image(5519, 0.14, 4)
	var rough := _make_noise_image(5527, 0.05, 3)
	_tint_blend(rough, Color(0.84, 0.84, 0.84, 0.65))

	# Subtle interlocking concourse paving joints
	var joint := Color(0.07, 0.08, 0.10, 0.35)
	var joint_h := Color(0.28, 0.28, 0.28, 0.55)
	for py in range(0, TEX_SIZE, 64):
		_blend_box(albedo, 0, py, TEX_SIZE, 2, joint)
		_blend_box(height, 0, py, TEX_SIZE, 2, joint_h)
		var x_off := 32 if ((py / 64) % 2 == 1) else 0
		for px in range(x_off, TEX_SIZE, 64):
			_blend_box(albedo, px, py, 2, 64, joint)
			_blend_box(height, px, py, 2, 64, joint_h)

	return {
		"albedo": _finalize_tex(albedo),
		"normal": _make_normal_tex(height, 2.0),
		"roughness": _finalize_tex(rough),
	}
