shader_type spatial;
render_mode cull_back, diffuse_burley, specular_schlick_ggx;

global uniform int goal_flash_team;
global uniform float goal_flash_strength;

uniform float emission_strength = 0.22;
uniform float scroll_speed = 1.8;
uniform bool is_ribbon = false;
uniform float panel_length = 12.0;

varying vec3 v_world_pos;

float hash11(float p) {
	p = fract(p * 0.1031);
	p *= p + 33.33;
	p *= p + p;
	return fract(p);
}

void vertex() {
	v_world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	float along = abs(v_world_pos.x) > 54.5 ? v_world_pos.z : v_world_pos.x;
	if (is_ribbon) {
		along = atan(v_world_pos.z, v_world_pos.x) * 62.0;
	}

	float scroll = TIME * scroll_speed * (is_ribbon ? 1.15 : 1.0);
	float s_along = along + scroll;

	// Segment sponsor-style LED blocks with animated diagonal accents
	float panel_id = floor((s_along + 128.0) / panel_length);
	float u_local = fract((s_along + 128.0) / panel_length);
	float m = mod(panel_id, 5.0);

	vec3 bg_col = vec3(0.04, 0.14, 0.42);
	vec3 fg_col = vec3(0.90, 0.95, 1.0);
	if (m < 0.5) {
		bg_col = vec3(0.03, 0.18, 0.50);
		fg_col = vec3(0.90, 0.96, 1.0);
	} else if (m < 1.5) {
		bg_col = vec3(0.05, 0.07, 0.11);
		fg_col = vec3(0.14, 0.72, 0.98);
	} else if (m < 2.5) {
		bg_col = vec3(0.72, 0.78, 0.86);
		fg_col = vec3(0.05, 0.16, 0.44);
	} else if (m < 3.5) {
		bg_col = vec3(0.06, 0.08, 0.12);
		fg_col = vec3(0.96, 0.68, 0.10);
	} else {
		bg_col = vec3(0.48, 0.06, 0.10);
		fg_col = vec3(1.0, 0.90, 0.84);
	}

	float v = UV.y;
	float border = step(0.10, v) * step(v, 0.90);
	float diag = step(0.45, fract((u_local * 3.5 + v * 0.45) - TIME * 0.16));
	float bar_band = step(0.32, v) * step(v, 0.68);
	float glyphs = step(0.26, fract(u_local * 9.0 + hash11(panel_id) * 3.0))
		* step(0.12, u_local) * step(u_local, 0.88)
		* bar_band;
	float runner_line = smoothstep(0.0, 0.08, abs(u_local - fract(TIME * 0.35 + hash11(panel_id))));
	vec3 ad_col = mix(bg_col, fg_col, clamp(glyphs * 0.92 + (1.0 - border) * 0.25 + (1.0 - diag) * 0.18 * step(0.76, u_local), 0.0, 1.0));
	ad_col *= mix(1.08, 0.94, runner_line);

	// Sweeping team-color GOAL flash across perimeter & ribbon LEDs
	float flash_s = clamp(goal_flash_strength, 0.0, 1.0);
	if (flash_s > 0.01 && goal_flash_team >= 0) {
		vec3 team_a = (goal_flash_team == 0) ? vec3(0.10, 0.50, 1.0) : vec3(0.96, 0.16, 0.16);
		vec3 team_b = (goal_flash_team == 0) ? vec3(0.94, 0.98, 1.0) : vec3(1.0, 0.84, 0.18);
		float wipe = 0.5 + 0.5 * sin(along * 0.38 - TIME * 16.0);
		vec3 flash_col = mix(team_a, team_b, smoothstep(0.55, 0.95, wipe));
		float chevron = step(0.5, fract((along * 0.22 + v * 1.1) - TIME * 4.5));
		flash_col = mix(flash_col, team_b, chevron * 0.35);
		ad_col = mix(ad_col, flash_col, clamp(flash_s * 0.92, 0.0, 1.0));
	}

	// Subtle dark LED pixel bezel & diode matrix
	float px_u = 0.88 + 0.12 * sin(along * 26.0);
	float px_v = 0.84 + 0.16 * sin(v * (is_ribbon ? 48.0 : 54.0));
	float mask_frame = step(0.06, v) * step(v, 0.94);
	vec3 final_col = mix(vec3(0.04, 0.05, 0.07), ad_col * px_u * px_v, mask_frame);

	float dynamic_emit = emission_strength + flash_s * 1.85;
	ALBEDO = final_col;
	EMISSION = final_col * dynamic_emit;
	ROUGHNESS = 0.34;
	SPECULAR = 0.45;
}

