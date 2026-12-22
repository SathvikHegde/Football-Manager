shader_type spatial;
render_mode cull_back, diffuse_burley, specular_schlick_ggx;

global uniform float surface_wetness;
global uniform float match_progress;

instance uniform vec4 kit_primary : source_color = vec4(0.118, 0.533, 0.898, 1.0);
instance uniform vec4 kit_secondary : source_color = vec4(0.95, 0.95, 0.97, 1.0);
instance uniform vec4 shorts_color : source_color = vec4(0.95, 0.95, 0.97, 1.0);
instance uniform vec4 skin_tone : source_color = vec4(0.87, 0.71, 0.58, 1.0);
instance uniform int part_mode = 0; // 0=Shirt, 1=Shorts, 2=Socks, 3=Skin, 4=Shoes, 5=Generic

uniform bool use_textures = false;
uniform bool has_normal_tex = false;
uniform sampler2D albedo_tex : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap, repeat_enable;
uniform vec3 rim_color : source_color = vec3(0.76, 0.85, 1.0);
uniform float rim_strength : hint_range(0.0, 0.6) = 0.16;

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
	v_local_y = VERTEX.y;
	v_local_pos = VERTEX;
}

void fragment() {
	vec3 base_col = kit_primary.rgb;
	float rough = 0.74;
	float spec = 0.25;
	float wet = clamp(surface_wetness, 0.0, 1.0);
	float prog = clamp(match_progress, 0.0, 1.0);

	if (part_mode == 1) {
		base_col = shorts_color.rgb;
		rough = 0.78;
	} else if (part_mode == 2) {
		base_col = mix(kit_primary.rgb, kit_secondary.rgb, 0.30);
		rough = 0.76;
	} else if (part_mode == 3) {
		base_col = skin_tone.rgb;
		rough = 0.62;
	} else if (part_mode == 4) {
		base_col = vec3(0.11, 0.11, 0.13);
		rough = 0.46;
		spec = 0.46;
	} else if (part_mode >= 5) {
		base_col = mix(vec3(0.75), kit_primary.rgb, 0.40);
		rough = 0.72;
	}

	vec3 final_albedo = base_col;
	if (use_textures) {
		vec3 tex_rgb = texture(albedo_tex, UV).rgb;
		float luma = dot(tex_rgb, vec3(0.299, 0.587, 0.114));

		if (part_mode == 0 || part_mode == 2) {
			float detail = clamp(luma / 0.80, 0.42, 1.18);
			// Suppress Mixamo's faint baked rear jersey numeral ("7") behind dynamic back-of-shirt numbers
			if (part_mode == 0) {
				float bx = 1.0 - smoothstep(0.11, 0.17, abs(v_local_pos.x));
				float by = smoothstep(1.06, 1.13, v_local_pos.y) * (1.0 - smoothstep(1.44, 1.50, v_local_pos.y));
				float bz = 1.0 - smoothstep(-0.07, -0.02, v_local_pos.z);
				float back_patch = bx * by * bz;
				detail = mix(detail, 1.0, back_patch * 0.96);
			}
			final_albedo = base_col * detail;
		} else if (part_mode == 1) {
			float detail = clamp(luma / 0.65, 0.42, 1.18);
			final_albedo = base_col * detail;
		} else if (part_mode == 3) {
			vec3 target_ref = vec3(0.87, 0.71, 0.58);
			vec3 tone_ratio = clamp(skin_tone.rgb / max(target_ref, vec3(0.05)), vec3(0.45), vec3(1.28));
			final_albedo = clamp(tex_rgb * tone_ratio, vec3(0.0), vec3(1.0));
		} else if (part_mode == 4) {
			final_albedo = tex_rgb;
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
			// Socks pick up turf/mud smudges toward ankles & calves
			h_mask = (1.0 - smoothstep(0.08, 0.39, v_local_y)) * 0.95;
		} else if (part_mode == 1) {
			// Shorts pick up slide-tackle streaks along hips & lower thighs
			h_mask = (1.0 - smoothstep(0.56, 0.89, v_local_y)) * 0.72;
		} else if (part_mode == 0) {
			// Subtle lower-hem turf wear late in match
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
			rough = mix(rough, 0.22, wet * 0.80);
			spec = mix(spec, 0.68, wet * 0.80);
			CLEARCOAT = 0.24 * wet;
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

