shader_type spatial;
render_mode cull_back, diffuse_burley, specular_schlick_ggx;

global uniform float surface_wetness;
global uniform float match_progress;
global uniform float cloud_cover;

uniform int detail_level = 1; // 0=Medium basic, 1=High/Ultra full anisotropy & ripples
uniform bool has_scuff_tex = false;
uniform sampler2D scuff_map_tex : filter_linear, repeat_disable;
uniform vec3 grass_dark : source_color = vec3(0.095, 0.31, 0.125);
uniform vec3 grass_light : source_color = vec3(0.155, 0.415, 0.165);
uniform vec3 apron_color : source_color = vec3(0.068, 0.23, 0.095);
uniform vec3 soil_color : source_color = vec3(0.24, 0.19, 0.11);
uniform vec3 line_color : source_color = vec3(0.93, 0.95, 0.93);

varying vec3 v_pos;
varying vec3 v_world_pos;

float hash21(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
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

// Smooth rain-drop ring wave gradient in world XZ
vec2 rain_ripples(vec2 p, float t) {
	vec2 cell = floor(p * 1.15);
	vec2 local = fract(p * 1.15) - 0.5;
	vec2 grad = vec2(0.0);
	float h = hash21(cell);
	float h2 = hash21(cell + 17.3);
	vec2 drop_offset = (vec2(h, h2) - 0.5) * 0.45;
	float cycle = fract(t * (0.95 + h * 0.55) + h2 * 6.0);
	vec2 rel = local - drop_offset;
	float d = length(rel);
	float ring_r = cycle * 0.44;
	float diff = d - ring_r;
	float env = exp(-abs(diff) * 28.0) * (1.0 - cycle) * smoothstep(0.0, 0.08, cycle);
	if (d > 0.001) {
		grad += normalize(rel) * sin(diff * 52.0) * env;
	}
	return grad;
}

void vertex() {
	v_pos = VERTEX;
	v_world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	float x = v_pos.x;
	float z = v_pos.z;
	vec2 p = vec2(x, z);
	vec2 p_sym = vec2(abs(x), abs(z));

	float wetness = clamp(surface_wetness, 0.0, 1.0);
	float progress = clamp(match_progress, 0.0, 1.0);
	float footprint = length(fwidth(v_pos.xz)) * 0.5;
	float fine_fade = 1.0 - smoothstep(0.09, 0.55, footprint);

	// 20 mowed grass stripes across 105m length (5.25m each)
	float stripe_idx = floor((x + 52.5) / 5.25);
	float stripe = mod(stripe_idx, 2.0);
	bool inside_field = (p_sym.x <= 52.5 && p_sym.y <= 34.0);
	vec3 turf = inside_field ? mix(grass_dark, grass_light, stripe) : apron_color;

	// Subtle secondary horizontal band variation inside field for stadium depth
	if (inside_field) {
		float cross_band = mod(floor((z + 34.0) / 8.5), 2.0);
		turf *= mix(0.985, 1.015, cross_band);
	}

	// Organic low-frequency blotches breaking up uniform solid turf
	float macro_n = value_noise(p * 0.14) * 0.65 + value_noise(p * 0.31 + 11.7) * 0.35;
	turf *= mix(0.91, 1.09, macro_n);

	// Anisotropic directional grass grain per alternating mowed stripe
	float blade_val = 0.5;
	vec2 world_n_offset = vec2(0.0);
	if (detail_level >= 1) {
		float blade_along_x = value_noise(p * vec2(18.0, 5.5)) * 0.62 + value_noise(p * vec2(40.0, 12.0)) * 0.38;
		float blade_along_z = value_noise(p * vec2(5.5, 18.0)) * 0.62 + value_noise(p * vec2(12.0, 40.0)) * 0.38;
		blade_val = inside_field ? mix(blade_along_x, blade_along_z, stripe) : blade_along_x;
		float blade_d = (blade_val - 0.5) * 0.055 * fine_fade;
		turf = clamp(turf + vec3(blade_d * 0.55, blade_d, blade_d * 0.40), vec3(0.0), vec3(1.0));

		// View-angle mowing sheen: alternating strips catch sky/floodlight differently
		vec3 cam_dir_w = normalize(CAMERA_POSITION_WORLD - v_world_pos);
		float mow_sign = inside_field ? mix(-1.0, 1.0, stripe) : 0.0;
		float sheen_align = dot(cam_dir_w.xz, vec2(mow_sign, 0.0));
		turf *= (1.0 + sheen_align * 0.065);

		// Subtle analytical normal tilt along mowing direction + fine blade normal perturbation
		float bx_grad = (blade_val - value_noise((p + vec2(0.14, 0.0)) * mix(vec2(18.0, 5.5), vec2(5.5, 18.0), stripe))) * 0.32 * fine_fade;
		float bz_grad = (blade_val - value_noise((p + vec2(0.0, 0.14)) * mix(vec2(18.0, 5.5), vec2(5.5, 18.0), stripe))) * 0.32 * fine_fade;
		world_n_offset += vec2(mow_sign * 0.10 + bx_grad, bz_grad);
	} else {
		float grain = (value_noise(p * 3.5) - 0.5) * 0.025;
		turf = clamp(turf + vec3(grain * 0.6, grain, grain * 0.45), vec3(0.0), vec3(1.0));
	}

	// Procedural pitch wear maps (goalmouths, penalty spots, center circle, touchlines)
	float wear_noise = value_noise(p * 0.85 + 4.2) * 0.6 + value_noise(p * 2.1 - 3.1) * 0.4;
	vec2 gm_rel = (p_sym - vec2(50.0, 0.0)) / vec2(4.1, 6.4);
	float gm_wear = (1.0 - smoothstep(0.25, 1.05, length(gm_rel))) * (0.14 + 0.11 * progress);
	float pen_wear = (1.0 - smoothstep(0.35, 2.3, length(p_sym - vec2(41.5, 0.0)))) * (0.10 + 0.07 * progress);
	float center_wear = (1.0 - smoothstep(2.0, 9.6, length(p))) * (0.04 + 0.05 * progress);
	float touch_wear = smoothstep(33.7, 34.5, p_sym.y) * (1.0 - smoothstep(34.9, 36.4, p_sym.y))
		* (1.0 - smoothstep(50.0, 53.5, p_sym.x)) * (0.09 + 0.06 * progress);
	float wear_mask = clamp((gm_wear + pen_wear + center_wear + touch_wear) * (0.65 + 0.7 * wear_noise), 0.0, 0.34);
	turf = mix(turf, soil_color, wear_mask);

	// Dynamic persistent turf-scuff canvas (slide tackles, sprint skids, GK dives, ball dents)
	vec3 scuff = vec3(0.0);
	if (has_scuff_tex && inside_field) {
		vec2 suv = vec2((x + 52.5) / 105.0, (z + 34.0) / 68.0);
		scuff = texture(scuff_map_tex, suv).rgb;
		float sg = value_noise(p * 11.5 + 2.3) * 0.6 + value_noise(p * 27.0 - 4.7) * 0.4;
		float edge_mod = mix(0.66, 1.34, sg);
		float soil_scuff = clamp(scuff.r * edge_mod * 0.92, 0.0, 0.88);
		float flat_scuff = clamp(scuff.g * edge_mod, 0.0, 1.0);
		vec3 gouge_col = mix(soil_color * 0.78, vec3(0.11, 0.08, 0.05), wetness * 0.65);
		gouge_col *= mix(0.82, 1.15, sg);
		turf *= (1.0 - flat_scuff * 0.10);
		turf = mix(turf, gouge_col, soil_scuff);
		world_n_offset *= (1.0 - flat_scuff * 0.78);
	}

	// Exact FIFA / fm_core pitch markings (width 0.12m -> half-width 0.06m)
	float dist = 1000.0;

	// Touchlines (|z| = 34.0, |x| <= 52.5) and Goal lines (|x| = 52.5, |z| <= 34.0)
	dist = min(dist, sd_segment(p_sym, vec2(0.0, 34.0), vec2(52.5, 34.0)));
	dist = min(dist, sd_segment(p_sym, vec2(52.5, 0.0), vec2(52.5, 34.0)));

	// Halfway line (x = 0.0, |z| <= 34.0)
	dist = min(dist, sd_segment(p_sym, vec2(0.0, 0.0), vec2(0.0, 34.0)));

	// Center circle (r = 9.15m)
	dist = min(dist, abs(length(p) - 9.15));

	// Penalty areas (|x| in [36.0, 52.5], |z| <= 20.16)
	dist = min(dist, sd_segment(p_sym, vec2(36.0, 0.0), vec2(36.0, 20.16)));
	dist = min(dist, sd_segment(p_sym, vec2(36.0, 20.16), vec2(52.5, 20.16)));

	// Goal areas / 6-yard boxes (|x| in [47.0, 52.5], |z| <= 9.16)
	dist = min(dist, sd_segment(p_sym, vec2(47.0, 0.0), vec2(47.0, 9.16)));
	dist = min(dist, sd_segment(p_sym, vec2(47.0, 9.16), vec2(52.5, 9.16)));

	// Penalty arcs (center (41.5, 0), r = 9.15m, constrained to |x| < 36.0)
	vec2 pen_rel = p_sym - vec2(41.5, 0.0);
	float pen_max_ang = acos(5.5 / 9.15);
	float pen_ang = (dot(pen_rel, pen_rel) < 0.000001) ? 0.0 : clamp(atan(pen_rel.y, -pen_rel.x), 0.0, pen_max_ang);
	vec2 pen_arc_pt = vec2(41.5, 0.0) + 9.15 * vec2(-cos(pen_ang), sin(pen_ang));
	dist = min(dist, length(p_sym - pen_arc_pt));

	// Corner arcs (center (52.5, 34.0), r = 1.0m, constrained inside pitch)
	vec2 corner_rel = vec2(52.5, 34.0) - p_sym;
	float corner_ang = (dot(corner_rel, corner_rel) < 0.000001) ? 0.0 : clamp(atan(corner_rel.y, corner_rel.x), 0.0, 1.57079633);
	vec2 corner_arc_pt = vec2(52.5, 34.0) - 1.0 * vec2(cos(corner_ang), sin(corner_ang));
	dist = min(dist, length(p_sym - corner_arc_pt));

	// Technical area boxes outside far (North, z < 0) touchline:
	// centered at x = -12.0 and x = +12.0, 10.0m x 2.25m (z = -35.5 .. -37.75, clear of NorthBoard at -38.0)
	if (z < -34.8 && z > -38.2 && abs(x) > 6.5 && abs(x) < 17.5) {
		vec2 tc = vec2(abs(x) - 12.0, z + 36.625);
		vec2 t_sym = abs(tc);
		float tech_front = sd_segment(t_sym, vec2(0.0, 1.125), vec2(5.0, 1.125));
		float tech_side = sd_segment(t_sym, vec2(5.0, 0.0), vec2(5.0, 1.125));
		dist = min(dist, min(tech_front, tech_side));
	}

	// Center spot & penalty spots (r = 0.22m)
	float d_center_spot = length(p);
	float d_pen_spot = length(p_sym - vec2(41.5, 0.0));
	float d_spot = min(d_center_spot, d_pen_spot);

	float half_w = 0.06;
	float aa_line = max(max(fwidth(dist), footprint), 0.015);
	float line_mask = 1.0 - smoothstep(half_w - aa_line, half_w + aa_line, dist);

	float aa_spot = max(max(fwidth(d_spot), footprint), 0.015);
	float spot_mask = 1.0 - smoothstep(0.22 - aa_spot, 0.22 + aa_spot, d_spot);

	float white_mask = max(line_mask, spot_mask);

	// Wetness darkening + standing-water puddles + animated raindrop ripples
	float puddle_noise = value_noise(p * 0.20 + 3.7) * 0.7 + value_noise(p * 0.44 - 1.9) * 0.3;
	float puddle_mask = smoothstep(0.71, 0.82, puddle_noise) * smoothstep(0.25, 0.85, wetness);
	if (!inside_field) {
		puddle_mask *= 1.10;
	}
	puddle_mask = clamp(puddle_mask * (1.0 - white_mask * 0.50), 0.0, 1.0);

	vec3 final_turf = turf * mix(1.0, 0.74, wetness);
	final_turf = mix(final_turf, final_turf * 0.80 + vec3(0.01, 0.018, 0.025), puddle_mask * 0.50);
	vec3 final_line = line_color * mix(1.0, 0.90, wetness);

	if (detail_level >= 1 && wetness > 0.5) {
		float ripple_str = smoothstep(0.5, 0.9, wetness) * (0.20 + 0.80 * puddle_mask) * fine_fade;
		vec2 rip = rain_ripples(p, TIME) + rain_ripples(p * 1.37 + 9.4, TIME + 1.7);
		world_n_offset *= mix(1.0, 0.55, wetness);
		world_n_offset = mix(world_n_offset, rip * 0.12, clamp(puddle_mask * 0.82, 0.0, 1.0));
		world_n_offset += rip * 0.03 * ripple_str;
	} else {
		world_n_offset *= (1.0 - puddle_mask * 0.92);
	}

	if (length(world_n_offset) > 0.0001) {
		vec3 view_offset = (VIEW_MATRIX * vec4(world_n_offset.x, 0.0, world_n_offset.y, 0.0)).xyz;
		NORMAL = normalize(NORMAL + view_offset);
	}

	float dry_rough = mix(0.84, 0.93, wear_mask * 2.2);
	float wet_rough = mix(dry_rough, 0.40, wetness);
	float turf_rough = mix(wet_rough, 0.10, puddle_mask);
	if (scuff.r > 0.02 || scuff.b > 0.02) {
		float scuff_rough = mix(0.94, 0.22, wetness);
		turf_rough = mix(turf_rough, scuff_rough, clamp(scuff.r * 0.82, 0.0, 0.85));
		turf_rough = mix(turf_rough, 0.16, clamp(scuff.b * wetness * 0.65, 0.0, 0.65));
	}
	float line_rough = mix(0.72, 0.34, wetness);

	// Chalk smear carried from lines by slide tackles / boot studs
	float chalk_smear = clamp(scuff.b * 0.38 * (1.0 - white_mask), 0.0, 0.38);
	final_turf = mix(final_turf, line_color * mix(0.88, 0.78, wetness), chalk_smear * (1.0 - wetness * 0.5));

	// Drifting cumulus cloud shadows (0.0 at night / floodlit)
	float cloud_f = cloud_shadow_factor(p, TIME, cloud_cover);
	vec3 out_albedo = mix(final_turf, final_line, white_mask) * cloud_f;

	ALBEDO = out_albedo;
	ROUGHNESS = mix(turf_rough, line_rough, white_mask);
	float turf_spec = mix(mix(0.15, 0.36, wetness), 0.62, puddle_mask);
	turf_spec = mix(turf_spec, 0.54, clamp(scuff.b * wetness * 0.55, 0.0, 0.55));
	SPECULAR = mix(turf_spec, mix(0.22, 0.40, wetness), white_mask);
}
