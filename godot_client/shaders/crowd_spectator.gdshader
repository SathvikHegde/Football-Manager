shader_type spatial;
render_mode cull_back, diffuse_burley, specular_schlick_ggx;

global uniform float crowd_excitement;

varying float v_local_y;
varying float v_phase;

float hash21(vec2 p) {
	p = fract(p * vec2(127.1, 311.7));
	p += dot(p, p + 34.5);
	return fract(p.x * p.y);
}

void vertex() {
	v_local_y = VERTEX.y;
	vec2 world_xz = MODEL_MATRIX[3].xz;
	v_phase = hash21(world_xz) * 6.2831853;

	float cheer = clamp(crowd_excitement, 0.0, 1.0);
	float idle_bob = sin(TIME * 1.4 + v_phase) * 0.015;
	float cheer_speed = 9.0 + hash21(world_xz + 17.3) * 4.0;
	float wave = sin(TIME * cheer_speed + v_phase + world_xz.x * 0.14);
	float jump = max(0.0, wave) * 0.24 * cheer;
	float lean = sin(TIME * 4.5 + v_phase) * 0.04 * cheer;

	VERTEX.y += idle_bob + jump;
	VERTEX.z += lean;
}

void fragment() {
	// Head sits above y=0.72 in local spectator mesh space
	if (v_local_y >= 0.72) {
		float tone = fract(v_phase * 0.3183099);
		vec3 skin = mix(vec3(0.42, 0.27, 0.19), vec3(0.89, 0.73, 0.59), tone);
		vec3 hair = vec3(0.14, 0.11, 0.09);
		ALBEDO = (v_local_y >= 0.90) ? mix(skin, hair, step(0.35, fract(v_phase * 1.73))) : skin;
		ROUGHNESS = 0.75;
	} else {
		float shade = 0.88 + 0.14 * smoothstep(0.0, 0.65, v_local_y);
		ALBEDO = COLOR.rgb * shade;
		ROUGHNESS = 0.88;
	}
	SPECULAR = 0.15;
}

