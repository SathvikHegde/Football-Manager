shader_type spatial;
render_mode cull_disabled, diffuse_burley, specular_schlick_ggx;

global uniform float crowd_excitement;
global uniform float surface_wetness;

uniform float wind_strength = 0.06;
uniform bool is_corner_flag = false;
uniform vec3 flag_color : source_color = vec3(1.0, 0.78, 0.12);

varying float v_u;
varying float v_v;
varying float v_phase;

float hash21(vec2 p) {
	p = fract(p * vec2(127.1, 311.7));
	p += dot(p, p + 34.5);
	return fract(p.x * p.y);
}

void vertex() {
	v_u = UV.x;
	v_v = UV.y;
	vec2 world_xz = MODEL_MATRIX[3].xz;
	v_phase = hash21(world_xz) * 6.2831853;

	float cheer = clamp(crowd_excitement, 0.0, 1.0);
	float pin = smoothstep(0.0, 1.0, v_u);
	float w_speed = (is_corner_flag ? 5.0 : 3.2) + wind_strength * 28.0 + (is_corner_flag ? 0.0 : cheer * 6.5);
	float w_amp = (is_corner_flag ? 0.055 : 0.14) + wind_strength * (is_corner_flag ? 0.65 : 0.85) + (is_corner_flag ? 0.0 : cheer * 0.22);

	float wave1 = sin(v_u * 6.8 - TIME * w_speed + v_phase + v_v * 1.4);
	float wave2 = sin(v_u * 13.0 - TIME * w_speed * 1.45 + v_phase * 0.7) * 0.35;
	float disp = (wave1 + wave2) * w_amp * pin;

	VERTEX.z += disp;
	if (!is_corner_flag) {
		// Enthusiastic flag waving rotation during crowd excitement
		float lift = sin(TIME * (4.5 + cheer * 4.5) + v_phase) * 0.16 * (0.35 + cheer * 0.65);
		VERTEX.y += lift * pin;
	}
	float dz_du = cos(v_u * 6.8 - TIME * w_speed + v_phase + v_v * 1.4) * 6.8 * w_amp * pin;
	NORMAL = normalize(vec3(-dz_du, 0.0, 1.0));
}

void fragment() {
	float wetness = clamp(surface_wetness, 0.0, 1.0);
	vec3 base_col = is_corner_flag ? flag_color : COLOR.rgb;

	if (!is_corner_flag) {
		// Crisp bold horizontal / diagonal stadium ultras stripe pattern
		float band = step(0.36, v_v) * step(v_v, 0.64);
		float border = 1.0 - step(0.08, v_v) * step(v_v, 0.92);
		vec3 stripe_col = vec3(0.95, 0.96, 0.98);
		float use_diag = step(0.5, fract(v_phase * 1.7));
		float diag = step(0.42, abs(v_u - v_v));
		float pat = mix(band, 1.0 - diag, use_diag * 0.6);
		base_col = mix(base_col, stripe_col, max(pat * 0.85, border * 0.25));
	}

	float cloth_grain = 0.94 + 0.06 * sin(v_u * 42.0) * sin(v_v * 26.0);
	ALBEDO = base_col * cloth_grain * mix(1.0, 0.80, wetness);
	ROUGHNESS = mix(0.76, 0.42, wetness);
	SPECULAR = mix(0.14, 0.30, wetness);
}

