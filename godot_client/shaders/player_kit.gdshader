shader_type spatial;
render_mode cull_back, diffuse_burley, specular_schlick_ggx;

global uniform float surface_wetness;
global uniform float match_progress;

instance uniform vec4 kit_primary : source_color = vec4(0.118, 0.533, 0.898, 1.0);
instance uniform vec4 kit_secondary : source_color = vec4(0.05, 0.14, 0.30, 1.0);
instance uniform vec4 shorts_color : source_color = vec4(0.95, 0.95, 0.97, 1.0);
instance uniform vec4 skin_tone : source_color = vec4(0.87, 0.71, 0.58, 1.0);
instance uniform vec4 trim_color : source_color = vec4(0.96, 0.97, 0.99, 1.0);
instance uniform vec4 boot_color : source_color = vec4(0.10, 0.10, 0.12, 1.0);
instance uniform int part_mode = 0; // 0=Shirt, 1=Shorts, 2=Socks, 3=Skin, 4=Shoes, 5=Generic
instance uniform int kit_pattern = 0; // 0=solid, 1=vertical stripes, 2=hoops, 3=diagonal sash, 4=chest band, 5=GK chevron, 6=plain official/bib
instance uniform float armband_enabled = 0.0;
instance uniform float run_speed = 0.0;

uniform bool use_textures = false;
uniform bool has_normal_tex = false;
uniform bool use_rest_custom0 = false;
uniform sampler2D albedo_tex : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap, repeat_enable;
uniform vec3 rim_color : source_color = vec3(0.76, 0.85, 1.0);
uniform float rim_strength : hint_range(0.0, 0.6) = 0.16;
uniform float wind_strength : hint_range(0.0, 0.35) = 0.05;

varying float v_local_y;
varying vec3 v_local_pos;

float _hash21(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

float _value_noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	float a = _hash21(i);
	float b = _hash21(i + vec2(1.0, 0.0));
	float c = _hash21(i + vec2(0.0, 1.0));
	float d = _hash21(i + vec2(1.0, 1.0));
	return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}

void vertex() {
	vec3 rest_p = use_rest_custom0 ? CUSTOM0.xyz : VERTEX;
	v_local_y = rest_p.y;
	v_local_pos = rest_p;

	// Subtle speed/wind-driven vertex cloth flutter strictly on loose shirt hem & shorts cuffs
	if (part_mode == 0 || part_mode == 1) {
		float spd_n = clamp(run_speed / 8.0, 0.0, 1.0);
		float flutter_mask = 0.0;
		if (part_mode == 0) {
			// Shirt waist hem (exclude sleeves |x| > 0.22)
			flutter_mask = (1.0 - smoothstep(0.90, 1.06, rest_p.y)) * (1.0 - smoothstep(0.18, 0.23, abs(rest_p.x)));
		} else {
			// Shorts lower leg cuffs
			flutter_mask = 1.0 - smoothstep(0.57, 0.70, rest_p.y);
		}
		if (flutter_mask > 0.001) {
			float freq = 8.5 + spd_n * 6.5;
			float wave = sin(rest_p.x * 24.0 + rest_p.z * 18.0 + TIME * freq)
				* cos(rest_p.y * 28.0 - TIME * (freq * 0.72));
			float amp = clamp(spd_n * 0.0085 + wind_strength * 0.025, 0.0, 0.011);
			VERTEX += NORMAL * (wave * amp * flutter_mask);
		}
	}
}

vec3 _eval_shirt_pattern(vec3 p, float back_number_mask, out float is_trim_overlay) {
	is_trim_overlay = 0.0;
	vec3 col = kit_primary.rgb;
	// Strictly apply body patterns inside torso width (|x| < 0.225), keep sleeves clean!
	float torso_mask = 1.0 - smoothstep(0.205, 0.240, abs(p.x));
	float front_mask = smoothstep(-0.02, 0.05, p.z);
	// Suppress bold pattern behind dynamic back-of-shirt numeral for broadcast legibility
	float pattern_keep = torso_mask * (1.0 - back_number_mask * 0.90);

	if (kit_pattern == 1) {
		// Vertical stripes (Home: Royal Blue / Deep Navy)
		float ph = p.x * 13.8 + 0.5;
		float aa = max(fwidth(ph), 0.025);
		float s_val = sin(ph * TAU) * 0.5 + 0.5;
		float stripe = smoothstep(0.50 - aa * 2.0, 0.50 + aa * 2.0, s_val);
		// Fine subtle pinstripe right at transition on close-up
		float edge_fade = 1.0 - smoothstep(0.25, 0.85, fwidth(ph));
		float pin = (1.0 - smoothstep(0.02, 0.09, abs(s_val - 0.50))) * 0.22 * edge_fade;
		col = mix(col, kit_secondary.rgb, stripe * pattern_keep * 0.88);
		col = mix(col, trim_color.rgb, pin * pattern_keep);
	} else if (kit_pattern == 2) {
		// Horizontal hoops
		float ph = p.y * 8.2;
		float aa = max(fwidth(ph), 0.025);
		float h_val = sin(ph * TAU) * 0.5 + 0.5;
		float hoop = smoothstep(0.50 - aa * 2.0, 0.50 + aa * 2.0, h_val);
		col = mix(col, kit_secondary.rgb, hoop * pattern_keep * 0.90);
	} else if (kit_pattern == 3) {
		// Diagonal sash (Away: Crimson with crisp Gold/White sash from player's right shoulder to left hip)
		float s_coord = (p.y - 1.21) + (p.x * 1.45);
		float s_dist = abs(s_coord);
		float aa = max(fwidth(s_dist), 0.008);
		float band = 1.0 - smoothstep(0.068 - aa, 0.068 + aa, s_dist);
		float border = (1.0 - smoothstep(0.009, 0.009 + aa, abs(s_dist - 0.080))) * front_mask;
		float sash_keep = torso_mask * front_mask;
		col = mix(col, kit_secondary.rgb, band * sash_keep * 0.96);
		col = mix(col, trim_color.rgb, border * torso_mask * 0.90);
		// Subtle tonal side flank shadow on torso back so away kit reads deep & rich from rear too
		float back_tonal = (1.0 - front_mask) * smoothstep(0.11, 0.21, abs(p.x));
		col = mix(col, col * 0.78, back_tonal * torso_mask);
	} else if (kit_pattern == 4) {
		// Bold chest band with thin trim borders
		float d_y = abs(p.y - 1.275);
		float aa = max(fwidth(d_y), 0.008);
		float band = 1.0 - smoothstep(0.058 - aa, 0.058 + aa, d_y);
		float border = 1.0 - smoothstep(0.008, 0.008 + aa, abs(d_y - 0.068));
		col = mix(col, kit_secondary.rgb, band * pattern_keep * 0.92);
		col = mix(col, trim_color.rgb, border * pattern_keep * 0.85);
	} else if (kit_pattern == 5) {
		// Modern GK chevron V-band across upper chest
		float chev_y = 1.29 + abs(p.x) * 0.58;
		float d_c = abs(p.y - chev_y);
		float aa = max(fwidth(d_c), 0.008);
		float chev1 = 1.0 - smoothstep(0.028 - aa, 0.028 + aa, d_c);
		float chev2 = 1.0 - smoothstep(0.014 - aa, 0.014 + aa, abs(p.y - (chev_y - 0.056)));
		float mask_c = torso_mask * front_mask;
		col = mix(col, kit_secondary.rgb, chev1 * mask_c * 0.72);
		col = mix(col, mix(kit_primary.rgb, kit_secondary.rgb, 0.48), chev2 * mask_c * 0.55);
	}

	// Clean crew-neck collar trim (rest_p.y > 1.494, around neck opening only)
	float neck_dist = length(vec2(p.x, (p.z + 0.016) * 0.95));
	float collar_ring = smoothstep(1.492, 1.503, p.y) * (1.0 - smoothstep(0.112, 0.138, abs(p.x)));
	float collar_mask = clamp(collar_ring * smoothstep(0.055, 0.082, neck_dist), 0.0, 1.0);
	float collar_seam = smoothstep(1.506, 1.515, p.y) * (1.0 - smoothstep(0.102, 0.122, abs(p.x)));
	col = mix(col, trim_color.rgb, collar_mask * 0.96);
	col = mix(col, kit_secondary.rgb * 0.45, collar_seam * 0.45);
	is_trim_overlay = max(is_trim_overlay, collar_mask);

	// Long-sleeve wrist cuffs (probe: sleeve |x| extends to 0.715..0.733)
	float ax = abs(p.x);
	float aa_x = max(fwidth(ax), 0.004);
	float cuff_outer = smoothstep(0.668 - aa_x, 0.668 + aa_x, ax);
	float cuff_stripe = (1.0 - smoothstep(0.007, 0.007 + aa_x, abs(ax - 0.654)));
	col = mix(col, trim_color.rgb, cuff_outer * 0.96);
	col = mix(col, kit_secondary.rgb, cuff_stripe * 0.90);
	is_trim_overlay = max(is_trim_overlay, cuff_outer);

	// Subtle bottom shirt hem welt
	float hem_band = (1.0 - smoothstep(0.912, 0.922, p.y)) * torso_mask;
	col = mix(col, kit_secondary.rgb, hem_band * 0.55);

	// Shoulder piping subtly framing raglan sleeve seam
	float rag_dist = abs(ax - (0.205 + (1.46 - p.y) * 0.28));
	float rag_line = (1.0 - smoothstep(0.004, 0.010, rag_dist))
		* smoothstep(1.36, 1.38, p.y) * (1.0 - smoothstep(1.48, 1.50, p.y));
	col = mix(col, trim_color.rgb, rag_line * 0.50);

	// Procedural left-chest heraldic shield crest (front torso, player's left = +X)
	if (kit_pattern != 6 && p.z > 0.055 && p.x > 0.045 && p.x < 0.132 && p.y > 1.305 && p.y < 1.400) {
		vec2 cp = vec2(p.x - 0.088, p.y - 1.352);
		float taper = mix(0.28, 1.0, smoothstep(-0.032, 0.006, cp.y));
		float hw = 0.025 * taper;
		float edge_x = abs(cp.x) - hw;
		float edge_y = max(-0.032 - cp.y, cp.y - 0.028);
		float sd = max(edge_x, edge_y);
		float aa_c = max(fwidth(sd), 0.0025);
		float shield_outer = 1.0 - smoothstep(-aa_c, aa_c, sd);
		float shield_inner = 1.0 - smoothstep(-aa_c, aa_c, sd + 0.0045);
		vec3 crest_bg = mix(kit_secondary.rgb, vec3(0.06, 0.10, 0.20), 0.65);
		// Gold star / diagonal emblem inside shield
		float crest_bar = 1.0 - smoothstep(0.003, 0.007, abs(cp.x * 0.8 + cp.y * 0.6));
		vec3 crest_accent = vec3(1.0, 0.84, 0.22);
		vec3 crest_col = mix(crest_bg, crest_accent, crest_bar * 0.90);
		col = mix(col, trim_color.rgb, shield_outer);
		col = mix(col, crest_col, shield_inner);
		is_trim_overlay = max(is_trim_overlay, shield_outer);
	}

	// Clean geometric sponsor bar across mid chest (zero real trademarks)
	if (kit_pattern != 6 && p.z > 0.065 && abs(p.x) < 0.122 && p.y > 1.175 && p.y < 1.260) {
		vec2 sp = vec2(p.x, p.y - 1.218);
		float aa_s = max(fwidth(sp.x), 0.002);
		float bar_w = 0.104;
		float bar_h = 0.028;
		float pill = (1.0 - smoothstep(bar_w - aa_s, bar_w + aa_s, abs(sp.x)))
			* (1.0 - smoothstep(bar_h - aa_s, bar_h + aa_s, abs(sp.y)));
		vec2 dp = sp - vec2(-0.068, 0.0);
		float diamond = 1.0 - smoothstep(0.017 - aa_s, 0.017 + aa_s, abs(dp.x) + abs(dp.y));
		float g_phase = (sp.x + 0.042) * 26.0;
		float g_fw = clamp(fwidth(g_phase), 0.02, 0.50);
		float g_frac = fract(g_phase);
		float g_bar = smoothstep(0.24 - g_fw, 0.24 + g_fw, g_frac) * (1.0 - smoothstep(1.0 - g_fw, 1.0, g_frac));
		float g_fade = 1.0 - smoothstep(0.28, 0.65, fwidth(g_phase));
		float g_mask = mix(0.72, g_bar, g_fade);
		float glyph_line = (1.0 - smoothstep(0.0095 - aa_s, 0.0095 + aa_s, abs(sp.y - 0.002)))
			* smoothstep(-0.042, -0.038, sp.x) * (1.0 - smoothstep(0.082, 0.086, sp.x))
			* g_mask;
		float glyph_sub = (1.0 - smoothstep(0.0035 - aa_s, 0.0035 + aa_s, abs(sp.y + 0.015)))
			* smoothstep(-0.042, -0.038, sp.x) * (1.0 - smoothstep(0.064, 0.067, sp.x));
		float mark = clamp(max(diamond, max(glyph_line, glyph_sub)), 0.0, 1.0);
		vec3 sponsor_fg = (kit_pattern == 3) ? vec3(0.08, 0.09, 0.12) : trim_color.rgb;
		vec3 sponsor_bg = (kit_pattern == 3) ? vec3(0.98, 0.96, 0.90) : vec3(0.05, 0.08, 0.16);
		col = mix(col, sponsor_bg, pill * (kit_pattern == 3 ? 0.25 : 0.42));
		col = mix(col, sponsor_fg, mark * 0.98);
		is_trim_overlay = max(is_trim_overlay, mark);
	}

	// Subtle official chest pocket badge on plain referee/linesman shirts (kit_pattern == 6)
	if (kit_pattern == 6 && p.z > 0.055 && abs(p.x - 0.088) < 0.026 && abs(p.y - 1.345) < 0.032) {
		col = mix(col, kit_secondary.rgb * 0.90, 0.38);
	}

	// Captain's armband strictly around upper left bicep in rest T-pose (+X in [0.278, 0.356], sleeve y > 1.33)
	if (armband_enabled > 0.5 && p.x > 0.255 && p.x < 0.382 && p.y > 1.33) {
		float aa_a = max(fwidth(p.x), 0.003);
		float band = smoothstep(0.278 - aa_a, 0.278 + aa_a, p.x)
			* (1.0 - smoothstep(0.356 - aa_a, 0.356 + aa_a, p.x));
		float c_stripe = 1.0 - smoothstep(0.008, 0.013, abs(p.x - 0.317));
		vec3 arm_col = mix(vec3(1.0, 0.85, 0.12), vec3(0.10, 0.11, 0.14), c_stripe * 0.88);
		col = mix(col, arm_col, band);
		is_trim_overlay = max(is_trim_overlay, band);
	}

	return col;
}

void fragment() {
	vec3 base_col = kit_primary.rgb;
	float rough = 0.74;
	float spec = 0.25;
	float wet = clamp(surface_wetness, 0.0, 1.0);
	float prog = clamp(match_progress, 0.0, 1.0);
	float trim_overlay = 0.0;

	// Shared back-number patch mask (suppresses Mixamo baked "7" AND softens stripes behind dynamic jersey numeral)
	float bx = 1.0 - smoothstep(0.115, 0.165, abs(v_local_pos.x));
	float by = smoothstep(1.06, 1.13, v_local_pos.y) * (1.0 - smoothstep(1.44, 1.50, v_local_pos.y));
	float bz = 1.0 - smoothstep(-0.06, -0.015, v_local_pos.z);
	float back_patch = bx * by * bz;

	if (part_mode == 0) {
		base_col = _eval_shirt_pattern(v_local_pos, back_patch, trim_overlay);
		rough = mix(0.74, 0.56, trim_overlay * 0.45);
	} else if (part_mode == 1) {
		// Shorts with crisp outer side stripe & lower cuff trim
		base_col = shorts_color.rgb;
		float side_s = smoothstep(0.145, 0.158, abs(v_local_pos.x))
			* (1.0 - smoothstep(0.022, 0.036, abs(v_local_pos.z - 0.012)));
		float cuff_s = 1.0 - smoothstep(0.592, 0.606, v_local_pos.y);
		vec3 stripe_col = kit_primary.rgb;
		base_col = mix(base_col, stripe_col, max(side_s * 0.92, cuff_s * 0.88));
		rough = 0.78;
	} else if (part_mode == 2) {
		// Socks with crisp turned-over top cuff & accent ring (probe: y=[0.051..0.377])
		if (kit_pattern == 6) {
			// Officials & bibbed subs: dark socks with subtle primary turnover trim
			base_col = shorts_color.rgb;
		} else {
			base_col = (kit_pattern == 5) ? kit_primary.rgb : mix(kit_primary.rgb, kit_secondary.rgb, 0.22);
		}
		float aa_k = max(fwidth(v_local_pos.y), 0.004);
		float turnover = smoothstep(0.326 - aa_k, 0.326 + aa_k, v_local_pos.y);
		float hoop_ring = (1.0 - smoothstep(0.012 - aa_k, 0.012 + aa_k, abs(v_local_pos.y - 0.300)));
		base_col = mix(base_col, trim_color.rgb, turnover * 0.94);
		base_col = mix(base_col, kit_secondary.rgb, hoop_ring * 0.90);
		rough = 0.76;
	} else if (part_mode == 3) {
		base_col = skin_tone.rgb;
		rough = 0.62;
	} else if (part_mode == 4) {
		// Boots tinted per-slot while preserving dark rubber outsole/studs (y <= 0.024)
		float upper_mask = smoothstep(0.018, 0.034, v_local_pos.y);
		vec3 sole_col = vec3(0.08, 0.08, 0.10);
		base_col = mix(sole_col, boot_color.rgb, upper_mask);
		rough = mix(0.70, 0.42, upper_mask);
		spec = mix(0.28, 0.50, upper_mask);
	} else if (part_mode >= 5) {
		base_col = mix(vec3(0.75), kit_primary.rgb, 0.40);
		rough = 0.72;
	}

	vec3 final_albedo = base_col;
	if (use_textures) {
		vec3 tex_rgb = texture(albedo_tex, UV).rgb;
		float luma = dot(tex_rgb, vec3(0.299, 0.587, 0.114));

		if (part_mode == 0) {
			// Suppress all Mixamo baked shirt markings (front shield, rear "7", sleeve "V"s, collar lines);
			// fabric folds still come from NORMAL_MAP + procedural knit-weave below.
			final_albedo = base_col;
		} else if (part_mode == 2) {
			float detail = clamp(luma / 0.80, 0.44, 1.18);
			final_albedo = base_col * detail;
		} else if (part_mode == 1) {
			float detail = clamp(luma / 0.65, 0.62, 1.16);
			final_albedo = base_col * detail;
		} else if (part_mode == 3) {
			vec3 target_ref = vec3(0.87, 0.71, 0.58);
			vec3 tone_ratio = clamp(skin_tone.rgb / max(target_ref, vec3(0.05)), vec3(0.45), vec3(1.28));
			final_albedo = clamp(tex_rgb * tone_ratio, vec3(0.0), vec3(1.0));
		} else if (part_mode == 4) {
			// Retain leather crease/lace micro-shading while driving boot color variety
			float detail = clamp(luma / 0.34, 0.62, 1.24);
			final_albedo = clamp(base_col * detail, vec3(0.0), vec3(1.0));
		} else {
			final_albedo = mix(tex_rgb, tex_rgb * kit_primary.rgb, 0.25);
		}
	}

	// Procedural athletic knit-fabric micro-weave (derivative-faded to prevent far moire)
	if (part_mode <= 2) {
		vec2 wuv = UV * 52.0;
		float deriv = max(fwidth(wuv.x), fwidth(wuv.y));
		float weave_fade = 1.0 - smoothstep(0.25, 0.95, deriv);
		float warp = sin(wuv.x * TAU) * 0.5 + 0.5;
		float weft = sin(wuv.y * TAU + 1.57079) * 0.5 + 0.5;
		float checker = mix(warp, weft, 0.5) - 0.5;
		float knit_grain = (_value_noise(wuv * 0.5) - 0.5) * 0.35;
		final_albedo *= (1.0 + (checker * 0.08 + knit_grain * 0.04) * weave_fade);
		rough = clamp(rough + checker * 0.07 * weave_fade, 0.22, 0.95);
	}

	// Subtle late-match grass/soil staining on socks, lower shorts, and shirt hem
	if (prog > 0.05 && part_mode <= 2) {
		float stain_n = _value_noise(v_local_pos.xz * 14.0 + vec2(v_local_y * 10.0, 3.1));
		float stain_n2 = _value_noise(v_local_pos.xz * 29.0 + vec2(1.7, v_local_y * 16.0));
		float n_mask = smoothstep(0.30, 0.72, stain_n * 0.62 + stain_n2 * 0.38);
		float h_mask = 0.0;
		if (part_mode == 2) {
			h_mask = (1.0 - smoothstep(0.08, 0.39, v_local_y)) * 0.95;
		} else if (part_mode == 1) {
			h_mask = (1.0 - smoothstep(0.56, 0.89, v_local_y)) * 0.72;
		} else if (part_mode == 0) {
			h_mask = (1.0 - smoothstep(0.90, 1.12, v_local_y)) * 0.32;
		}
		float stain_amt = clamp(prog * h_mask * n_mask * 0.72, 0.0, 0.56);
		vec3 turf_stain = mix(vec3(0.18, 0.30, 0.10), vec3(0.24, 0.18, 0.10), stain_n2);
		final_albedo = mix(final_albedo, final_albedo * 0.34 + turf_stain * 0.66, stain_amt);
		rough = mix(rough, 0.92, stain_amt * 0.55);
	}

	// Sweat / rain wetness sheen (subtle matte-satin on fabric, dewier on skin, glossy on leather boots)
	if (wet > 0.001) {
		if (part_mode <= 2) {
			final_albedo *= mix(1.0, 0.83, wet);
			rough = mix(rough, 0.54, wet * 0.72);
			spec = mix(spec, 0.35, wet * 0.75);
			CLEARCOAT = 0.05 * wet;
		} else if (part_mode == 3) {
			final_albedo *= mix(1.0, 0.95, wet);
			rough = mix(rough, 0.34, wet * 0.72);
			spec = mix(spec, 0.50, wet * 0.75);
			CLEARCOAT = 0.11 * wet;
		} else if (part_mode == 4) {
			rough = mix(rough, 0.20, wet * 0.82);
			spec = mix(spec, 0.70, wet * 0.82);
			CLEARCOAT = 0.26 * wet;
		}
		CLEARCOAT_ROUGHNESS = 0.30;
	}

	ALBEDO = clamp(final_albedo, vec3(0.0), vec3(1.0));

	if (has_normal_tex) {
		NORMAL_MAP = texture(normal_tex, UV).rgb;
		NORMAL_MAP_DEPTH = 0.85;
	}

	// Soft Fresnel rim light separating player silhouettes cleanly off dark turf
	if (part_mode <= 3) {
		float ndotv = clamp(dot(normalize(NORMAL), normalize(VIEW)), 0.0, 1.0);
		float fresnel = pow(1.0 - ndotv, 3.0);
		float rim_k = rim_strength * (1.0 + 0.45 * wet);
		EMISSION = rim_color * fresnel * rim_k;
	}

	ROUGHNESS = rough;
	SPECULAR = spec;
}

