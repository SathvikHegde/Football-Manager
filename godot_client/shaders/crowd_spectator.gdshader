shader_type spatial;
render_mode cull_back, diffuse_burley, specular_schlick_ggx;

global uniform float crowd_excitement;
global uniform float surface_wetness;

varying float v_local_y;
varying float v_phase;
varying float v_part;
varying float v_arm_t;
varying float v_seed2;

float hash21(vec2 p) {
	p = fract(p * vec2(127.1, 311.7));
	p += dot(p, p + 34.5);
	return fract(p.x * p.y);
}

void vertex() {
	v_local_y = VERTEX.y;
	v_part = UV.x;
	v_arm_t = UV.y;

	vec2 world_xz = MODEL_MATRIX[3].xz;
	v_phase = hash21(world_xz) * 6.2831853;
	v_seed2 = hash21(world_xz + vec2(17.3, 41.9));

	float cheer = clamp(crowd_excitement, 0.0, 1.0);
	float fan_thresh = v_seed2 * 0.35;
	float local_cheer = clamp((cheer - fan_thresh) / max(1.0 - fan_thresh, 0.25), 0.0, 1.0);

	float cheer_speed = 8.2 + v_seed2 * 4.5;
	float wave = sin(TIME * cheer_speed + v_phase + world_xz.x * 0.11 + world_xz.y * 0.05);

	// Articulated arm raising around shoulder pivots encoded in UV.x
	bool is_left_arm = (v_part > 0.20 && v_part < 0.45);
	bool is_right_arm = (v_part >= 0.55 && v_part < 0.80);
	if (is_left_arm || is_right_arm) {
		float side = is_left_arm ? -1.0 : 1.0;
		vec3 pivot = vec3(side * 0.245, 0.61, 0.01);
		// Subtle idle rest sway + full V-shaped celebratory raise when excited
		float idle_sway = sin(TIME * 1.6 + v_phase + side) * 0.04;
		float raise_base = smoothstep(0.10, 0.88, local_cheer);
		float arm_wave = sin(TIME * (cheer_speed * 0.92) + v_phase + side * 0.9) * 0.26 * raise_base;
		float angle = side * (idle_sway + (2.34 + arm_wave) * raise_base);

		float c = cos(angle);
		float s = sin(angle);
		vec3 rel = VERTEX - pivot;
		float rx = rel.x * c - rel.y * s;
		float ry = rel.x * s + rel.y * c;
		VERTEX = pivot + vec3(rx, ry, rel.z + 0.05 * raise_base);

		float nrx = NORMAL.x * c - NORMAL.y * s;
		float nry = NORMAL.x * s + NORMAL.y * c;
		NORMAL = normalize(vec3(nrx, nry, NORMAL.z));
	}

	float idle_bob = sin(TIME * 1.35 + v_phase) * 0.014;
	float stand_lift = smoothstep(0.18, 0.85, local_cheer) * 0.14;
	float jump = max(0.0, wave) * 0.21 * local_cheer;
	float lean = sin(TIME * 4.2 + v_phase) * 0.038 * local_cheer;

	VERTEX.y += idle_bob + stand_lift + jump;
	VERTEX.z += lean;
}

void fragment() {
	float wetness = clamp(surface_wetness, 0.0, 1.0);
	float tone = fract(v_phase * 0.3183099);
	vec3 skin = mix(vec3(0.40, 0.25, 0.17), vec3(0.90, 0.74, 0.60), tone);
	vec3 hair = mix(vec3(0.10, 0.08, 0.06), vec3(0.32, 0.22, 0.13), fract(v_seed2 * 3.1));

	vec3 base_col;
	float rough = 0.86;
	if (v_part >= 0.80) {
		// Head: smooth derivative-antialiased hair cap above upper portion
		float hair_edge = 0.58 + 0.10 * fract(v_seed2 * 5.7);
		float hair_aa = max(fwidth(v_arm_t) * 0.75, 0.04);
		float hair_mask = smoothstep(hair_edge - hair_aa, hair_edge + hair_aa, v_arm_t);
		float bald_chance = step(0.88, fract(v_phase * 2.13));
		base_col = mix(skin, hair, hair_mask * (1.0 - bald_chance));
		rough = 0.72;
	} else if (v_part > 0.20 && v_part < 0.80) {
		// Arms: jersey sleeve upper portion, skin forearm/hand lower tip
		float skin_tip = smoothstep(0.60, 0.74, v_arm_t);
		vec3 sleeve = COLOR.rgb * (0.90 + 0.12 * (1.0 - v_arm_t));
		base_col = mix(sleeve, skin, skin_tip);
		rough = mix(0.84, 0.72, skin_tip);
	} else {
		// Torso, collar accent, and lower trousers/lap
		float torso_shade = 0.78 + 0.26 * smoothstep(0.05, 0.68, v_local_y);
		float is_pants = 1.0 - smoothstep(0.22, 0.29, v_local_y);
		vec3 pants_col = mix(vec3(0.10, 0.12, 0.15), vec3(0.22, 0.24, 0.28), fract(v_seed2 * 2.3));
		base_col = mix(COLOR.rgb * torso_shade, pants_col, is_pants);
		rough = mix(0.88, 0.92, is_pants);
	}

	// Subtle stadium rim lighting separates fans from shaded bowl steps
	float ndv = clamp(dot(normalize(NORMAL), normalize(VIEW)), 0.0, 1.0);
	float rim = pow(1.0 - ndv, 3.2) * 0.16;

	ALBEDO = base_col * mix(1.0, 0.84, wetness) + vec3(rim * 0.78, rim * 0.86, rim);
	ROUGHNESS = mix(rough, max(0.32, rough * 0.56), wetness);
	SPECULAR = mix(0.16, 0.34, wetness);
}
