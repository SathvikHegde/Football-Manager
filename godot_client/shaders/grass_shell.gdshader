shader_type spatial;
render_mode cull_back, depth_draw_opaque, diffuse_burley, specular_schlick_ggx;

global uniform float surface_wetness;
global uniform float match_progress;
global uniform float cloud_cover;

uniform float layer_t : hint_range(0.0, 1.0) = 0.5;
uniform float wind_strength : hint_range(0.0, 0.35) = 0.05;
uniform bool has_scuff_tex = false;
uniform sampler2D scuff_map_tex : filter_linear, repeat_disable;

// Ball (slot 0) + nearest 7 players to active camera: xy=pos.xz, z=radius, w=strength
uniform vec4 entity_pos[8];

uniform vec3 grass_dark : source_color = vec3(0.095, 0.31, 0.125);
uniform vec3 grass_light : source_color = vec3(0.155, 0.415, 0.165);
uniform vec3 apron_color : source_color = vec3(0.068, 0.23, 0.095);
uniform vec3 soil_color : source_color = vec3(0.24, 0.19, 0.11);
uniform vec3 line_color : source_color = vec3(0.93, 0.95, 0.93);

varying vec3 v_world_pos;

float hash21(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

vec2 hash22(vec2 p) {
	p = vec2(dot(p, vec2(127.1, 311.7)), dot(p, vec2(269.5, 183.3)));
	return fract(sin(p) * 43758.5453123);
}

float value_noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	float a = hash21(i);
	float b = hash21(i + vec2(1.0, 0.0));
	float c = hash21(i + vec2(0.0, 1.0));
	float d = hash21(i + vec2(1.0, 1.0));
	return mix(mix(a, b, f.x), mix(c, d, f.x), f.y);
}

float cloud_shadow_factor(vec2 p, float t, float cover) {
	if (cover <= 0.005) {
		return 1.0;
	}
	vec2 cp = p * 0.018 + vec2(t * 0.016, t * 0.007);
	float n = value_noise(cp) * 0.56 + value_noise(cp * 2.13 + 7.4) * 0.29 + value_noise(cp * 4.21 - 3.2) * 0.15;
	float cloud = smoothstep(0.46, 0.78, n);
	return 1.0 - cloud * clamp(cover, 0.0, 0.65);
}

float sd_segment(vec2 p, vec2 a, vec2 b) {
	vec2 pa = p - a;
	vec2 ba = b - a;
	float denom = max(dot(ba, ba), 0.0001);
	float h = clamp(dot(pa, ba) / denom, 0.0, 1.0);
	return length(pa - ba * h);
}

float pitch_line_mask(vec2 p) {
	vec2 p_sym = abs(p);
	float dist = 1000.0;
	dist = min(dist, sd_segment(p_sym, vec2(0.0, 34.0), vec2(52.5, 34.0)));
	dist = min(dist, sd_segment(p_sym, vec2(52.5, 0.0), vec2(52.5, 34.0)));
	dist = min(dist, sd_segment(p_sym, vec2(0.0, 0.0), vec2(0.0, 34.0)));
	dist = min(dist, abs(length(p) - 9.15));
	dist = min(dist, sd_segment(p_sym, vec2(36.0, 0.0), vec2(36.0, 20.16)));
	dist = min(dist, sd_segment(p_sym, vec2(36.0, 20.16), vec2(52.5, 20.16)));
	dist = min(dist, sd_segment(p_sym, vec2(47.0, 0.0), vec2(47.0, 9.16)));
	dist = min(dist, sd_segment(p_sym, vec2(47.0, 9.16), vec2(52.5, 9.16)));

	vec2 pen_rel = p_sym - vec2(41.5, 0.0);
	float pen_max_ang = acos(5.5 / 9.15);
	float pen_ang = (dot(pen_rel, pen_rel) < 0.000001) ? 0.0 : clamp(atan(pen_rel.y, -pen_rel.x), 0.0, pen_max_ang);
	vec2 pen_arc_pt = vec2(41.5, 0.0) + 9.15 * vec2(-cos(pen_ang), sin(pen_ang));
	dist = min(dist, length(p_sym - pen_arc_pt));

	vec2 corner_rel = vec2(52.5, 34.0) - p_sym;
	float corner_ang = (dot(corner_rel, corner_rel) < 0.000001) ? 0.0 : clamp(atan(corner_rel.y, corner_rel.x), 0.0, 1.57079633);
	vec2 corner_arc_pt = vec2(52.5, 34.0) - 1.0 * vec2(cos(corner_ang), sin(corner_ang));
	dist = min(dist, length(p_sym - corner_arc_pt));

	float d_spot = min(length(p), length(p_sym - vec2(41.5, 0.0)));
	float half_w = 0.06;
	float line_m = 1.0 - smoothstep(half_w - 0.015, half_w + 0.015, dist);
	float spot_m = 1.0 - smoothstep(0.205, 0.235, d_spot);
	return max(line_m, spot_m);
}

void vertex() {
	v_world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec3 cam_vec = CAMERA_POSITION_WORLD - v_world_pos;
	float cam_dist = length(cam_vec);
	if (cam_dist > 44.5) {
		discard;
	}
	float dist_fade = 1.0 - smoothstep(20.0, 44.0, cam_dist);
	if (dist_fade <= 0.01) {
		discard;
	}

	vec2 p = v_world_pos.xz;
	vec2 p_sym = abs(p);
	float wetness = clamp(surface_wetness, 0.0, 1.0);
	float progress = clamp(match_progress, 0.0, 1.0);

	// Travelling breeze wave + dynamic radial flattening from ball + nearest 7 players
	float wind_amp = (0.03 + wind_strength * 0.36) * layer_t * layer_t;
	float gust = sin(p.x * 0.24 + p.y * 0.14 + TIME * 2.15) * 0.62
		+ sin(p.x * 0.51 - p.y * 0.37 + TIME * 3.10) * 0.38;
	vec2 bend = vec2(gust, gust * 0.55) * wind_amp;

	float flat_amt = 0.0;
	float entity_ao = 0.0;
	for (int i = 0; i < 8; i++) {
		vec4 ep = entity_pos[i];
		float r = ep.z;
		if (r <= 0.001) {
			continue;
		}
		vec2 dvec = p - ep.xy;
		float d2 = dot(dvec, dvec);
		float r_ao = r * 1.45;
		if (d2 < r_ao * r_ao) {
			float d = sqrt(max(d2, 0.00001));
			float inf = 1.0 - smoothstep(r * 0.22, r, d);
			bend += (dvec / d) * inf * ep.w * 0.12 * layer_t;
			flat_amt = max(flat_amt, inf * ep.w * 0.78);
			entity_ao = max(entity_ao, (1.0 - smoothstep(r * 0.10, r_ao, d)) * ep.w * 0.44);
		}
	}

	// Sample dynamic scuff canvas (flattened grass + mud gouge) with organic rough noise edge
	vec3 scuff = vec3(0.0);
	float scuff_grain = value_noise(p * 11.5 + 2.3) * 0.6 + value_noise(p * 27.0 - 4.7) * 0.4;
	if (has_scuff_tex && p_sym.x <= 52.5 && p_sym.y <= 34.0) {
		vec2 suv = vec2((p.x + 52.5) / 105.0, (p.y + 34.0) / 68.0);
		scuff = texture(scuff_map_tex, suv).rgb;
		float edge_mod = mix(0.68, 1.32, scuff_grain);
		scuff.r = clamp(scuff.r * edge_mod, 0.0, 1.0);
		scuff.g = clamp(scuff.g * edge_mod, 0.0, 1.0);
	}
	float scuff_flat = clamp(scuff.g * 0.88 + scuff.r * 0.82, 0.0, 0.94);

	// Procedural mowing stripes + lean bias
	float stripe_idx = floor((p.x + 52.5) / 5.25);
	float stripe = mod(stripe_idx, 2.0);
	bool inside_field = (p_sym.x <= 52.5 && p_sym.y <= 34.0);
	float mow_sign = inside_field ? mix(-1.0, 1.0, stripe) : 0.0;
	bend.x += mow_sign * 0.028 * layer_t;

	// Pitch wear thinning inside goalmouths, penalty spots, center circle
	float wear_noise = value_noise(p * 0.85 + 4.2) * 0.6 + value_noise(p * 2.1 - 3.1) * 0.4;
	vec2 gm_rel = (p_sym - vec2(50.0, 0.0)) / vec2(4.1, 6.4);
	float gm_wear = (1.0 - smoothstep(0.25, 1.05, length(gm_rel))) * (0.14 + 0.11 * progress);
	float pen_wear = (1.0 - smoothstep(0.35, 2.3, length(p_sym - vec2(41.5, 0.0)))) * (0.10 + 0.07 * progress);
	float center_wear = (1.0 - smoothstep(2.0, 9.6, length(p))) * (0.04 + 0.05 * progress);
	float wear_mask = clamp((gm_wear + pen_wear + center_wear) * (0.65 + 0.7 * wear_noise), 0.0, 0.34);

	// Fine individual blade-tip shell sampling (~24 cells/m = dense manicured Premier League carpet)
	vec2 sample_p = p - bend;
	vec2 cell_uv = sample_p * 24.0;
	vec2 cell_id = floor(cell_uv);
	vec2 cell_f = fract(cell_uv);
	float h_cell = hash21(cell_id);
	vec2 jitter = mix(vec2(0.16), vec2(0.84), hash22(cell_id + vec2(3.7, 11.3)));

	// Secondary offset layer doubles perceived blade fineness without blocky blobs
	vec2 cell2_uv = sample_p * 33.0 + vec2(19.4, 7.2);
	vec2 cell2_id = floor(cell2_uv);
	vec2 cell2_f = fract(cell2_uv);
	float h_cell2 = hash21(cell2_id + vec2(5.1, 2.9));
	vec2 jitter2 = mix(vec2(0.16), vec2(0.84), hash22(cell2_id + vec2(27.1, 14.8)));

	float blade_h = max(h_cell, h_cell2 * 0.92);
	float max_h = (0.48 + 0.56 * blade_h) * dist_fade * (1.0 - wear_mask * 0.78) * (1.0 - scuff_flat * 0.88) * (1.0 - flat_amt * 0.68);
	if (layer_t > max_h) {
		discard;
	}

	// Derivative-aware distance fade prevents moire shimmering & softens blades into turf
	float blade_fw = max(fwidth(sample_p.x), fwidth(sample_p.y));
	float micro_fade = 1.0 - smoothstep(0.016, 0.055, blade_fw);
	float edge_soft = mix(0.14, 0.04, micro_fade);

	float taper1 = pow(clamp(1.0 - layer_t / max(max_h, 0.06), 0.0, 1.0), 0.72);
	float r1 = mix(0.095, 0.44, taper1);
	float d1 = length(cell_f - jitter);
	float m1 = 1.0 - smoothstep(r1 - 0.11 - edge_soft * 0.4, r1 + edge_soft, d1);

	float h2_max = (0.42 + 0.60 * h_cell2) * dist_fade * (1.0 - wear_mask * 0.78) * (1.0 - scuff_flat * 0.88) * (1.0 - flat_amt * 0.68);
	float m2 = 0.0;
	if (layer_t <= h2_max) {
		float taper2 = pow(clamp(1.0 - layer_t / max(h2_max, 0.06), 0.0, 1.0), 0.72);
		float r2 = mix(0.085, 0.40, taper2);
		float d2 = length(cell2_f - jitter2);
		m2 = 1.0 - smoothstep(r2 - 0.10 - edge_soft * 0.4, r2 + edge_soft, d2);
	}

	float blade_density = max(m1, m2) * mix(0.50, 1.0, micro_fade);
	float alpha = blade_density * dist_fade;

	if (alpha < 0.36) {
		discard;
	}

	// Color seamlessly matches pitch_surface.gdshader (stripes + macro blotches + sheen + clouds + wear + lines)
	vec3 turf = inside_field ? mix(grass_dark, grass_light, stripe) : apron_color;
	if (inside_field) {
		float cross_band = mod(floor((p.y + 34.0) / 8.5), 2.0);
		turf *= mix(0.985, 1.015, cross_band);
	}
	float macro_n = value_noise(p * 0.14) * 0.65 + value_noise(p * 0.31 + 11.7) * 0.35;
	turf *= mix(0.91, 1.09, macro_n);

	vec3 cam_dir_w = cam_vec / max(cam_dist, 0.001);
	turf *= (1.0 + dot(cam_dir_w.xz, vec2(mow_sign, 0.0)) * 0.065);
	turf = mix(turf, soil_color, wear_mask * 0.70);
	if (scuff.r > 0.02) {
		vec3 mud_col = mix(soil_color * 0.85, vec3(0.11, 0.08, 0.05), wetness * 0.65);
		turf = mix(turf, mud_col, clamp(scuff.r * 0.72, 0.0, 0.74));
	}

	// Balanced root-to-tip self-shadowing AO that converges to 1.0 with distance so shells melt seamlessly
	float shell_vis = smoothstep(0.0, 0.65, dist_fade) * mix(0.42, 1.0, micro_fade);
	float blade_ao = mix(1.0, mix(0.66, 1.16, layer_t), shell_vis) * (1.0 - entity_ao * (1.0 - layer_t * 0.45));
	turf *= blade_ao;
	turf *= mix(1.0, mix(0.92, 1.08, h_cell * 0.6 + h_cell2 * 0.4), shell_vis);
	turf += vec3(0.014, 0.030, 0.005) * layer_t * (0.5 + 0.5 * h_cell) * (1.0 - wear_mask) * shell_vis;

	// Paint crisp FIFA white lines directly onto grass blades
	float white_mask = inside_field ? pitch_line_mask(p) : 0.0;
	vec3 final_line = line_color * mix(0.90, 1.06, layer_t) * mix(1.0, 0.90, wetness);
	if (scuff.b > 0.02) {
		white_mask = max(white_mask, scuff.b * 0.25);
	}

	float cloud_f = cloud_shadow_factor(p, TIME, cloud_cover);
	vec3 final_col = mix(turf, final_line, white_mask);
	final_col *= mix(1.0, 0.74, wetness);
	final_col *= cloud_f;

	ALBEDO = clamp(final_col, vec3(0.0), vec3(1.0));
	ROUGHNESS = mix(mix(0.80, 0.34, wetness), 0.72, white_mask);
	SPECULAR = mix(mix(0.18, 0.44, wetness), 0.22, white_mask);
	ALPHA = alpha;
	ALPHA_SCISSOR_THRESHOLD = 0.40;
	ALPHA_ANTIALIASING_EDGE = 0.28;
}
