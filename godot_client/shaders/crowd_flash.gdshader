shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled;

uniform float night_factor : hint_range(0.0, 1.0) = 0.0;
uniform float flash_surge : hint_range(0.0, 1.0) = 0.0;

varying float v_seed;
varying float v_seed2;

float hash21(vec2 p) {
	p = fract(p * vec2(127.1, 311.7));
	p += dot(p, p + 34.5);
	return fract(p.x * p.y);
}

void vertex() {
	vec3 inst_pos = MODEL_MATRIX[3].xyz;
	v_seed = hash21(inst_pos.xz + inst_pos.y * 0.37);
	v_seed2 = hash21(inst_pos.zx + vec2(13.7, 9.2));

	float sx = length(MODEL_MATRIX[0].xyz);
	float sy = length(MODEL_MATRIX[1].xyz);
	float sz = length(MODEL_MATRIX[2].xyz);
	mat4 bb = mat4(
		vec4(INV_VIEW_MATRIX[0].xyz * sx, 0.0),
		vec4(INV_VIEW_MATRIX[1].xyz * sy, 0.0),
		vec4(INV_VIEW_MATRIX[2].xyz * sz, 0.0),
		MODEL_MATRIX[3]
	);
	MODELVIEW_MATRIX = VIEW_MATRIX * bb;
}

void fragment() {
	if (night_factor <= 0.01) {
		discard;
	}
	vec2 p = UV * 2.0 - 1.0;
	float r = length(p);
	float core = exp(-r * r * 14.0);
	float halo = exp(-r * r * 3.8) * 0.45;
	// Subtle camera-flash 4-point star flare
	float star = exp(-abs(p.x) * 14.0) * exp(-abs(p.y) * 3.5)
		+ exp(-abs(p.y) * 14.0) * exp(-abs(p.x) * 3.5);
	float shape = core + halo + star * 0.30;

	// Sparse twinkling baseline at night; rapid dense pop during surge (shots/saves/goals)
	float rate = mix(0.32, 1.55, flash_surge) + v_seed * 0.38;
	float cyc = fract(TIME * rate + v_seed2 * 11.7);
	float thresh = mix(0.048, 0.34, flash_surge);
	float pop = smoothstep(0.0, 0.008, cyc) * (1.0 - smoothstep(0.015, thresh, cyc));

	float intensity = shape * pop * night_factor * mix(0.95, 1.95, flash_surge);
	if (intensity < 0.01) {
		discard;
	}
	vec3 tint = mix(vec3(0.92, 0.96, 1.0), vec3(1.0, 0.97, 0.90), v_seed);
	ALBEDO = tint * intensity * 2.05;
	ALPHA = clamp(intensity, 0.0, 1.0);
}

