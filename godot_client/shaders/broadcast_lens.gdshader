shader_type canvas_item;

uniform int quality_level = 2; // 0=off, 1=High basic, 2=Ultra/Extreme full
uniform float night_factor : hint_range(0.0, 1.0) = 0.0;
uniform float golden_factor : hint_range(0.0, 1.0) = 0.0;
uniform float rain_factor : hint_range(0.0, 1.0) = 0.0;
uniform float cinema_factor : hint_range(0.0, 1.0) = 0.0;
uniform vec3 flare_tint : source_color = vec3(0.74, 0.88, 1.0);
uniform float ca_strength = 0.00045;
uniform float vignette_strength = 0.14;

// xy = screen UV (0..1), z = edge fade visibility (0..1), w = flare intensity (0..1)
uniform vec4 tower_uv[4];

uniform sampler2D screen_tex : hint_screen_texture, filter_linear_mipmap;

float hash21(vec2 p) {
	p = fract(p * vec2(127.1, 311.7));
	p += dot(p, p + 34.23);
	return fract(p.x * p.y);
}

// Single layer of refracting water beads slowly sliding down screen UV
vec3 rain_drop_layer(vec2 uv, float scale_x, float scale_y, float speed, float seed_off) {
	vec2 aspect_uv = vec2(uv.x * scale_x, uv.y * scale_y);
	vec2 id = floor(aspect_uv + vec2(seed_off, 0.0));
	float h = hash21(id);
	float h2 = hash21(id + 19.7);
	float t = TIME * speed * (0.65 + h * 0.55) + h2 * 12.0;

	// Slide downward softly with organic stop-go drip motion
	float y_shift = floor(t) + smoothstep(0.0, 0.85, fract(t));
	vec2 cell_uv = aspect_uv + vec2(seed_off, -y_shift);
	vec2 cid = floor(cell_uv);
	vec2 f = fract(cell_uv) - 0.5;
	float ch = hash21(cid + seed_off * 3.1);
	if (ch < 0.56) {
		return vec3(0.0);
	}

	float x_wobble = sin(TIME * 1.1 + ch * 25.0 + uv.y * 8.0) * 0.18;
	vec2 drop_pos = vec2(x_wobble, 0.16);
	vec2 rel = (f - drop_pos) * vec2(1.0, 1.35);
	float d = length(rel);
	float r = mix(0.11, 0.21, ch);
	float drop_mask = smoothstep(r, r * 0.25, d);

	// Soft vertical wipe trail left behind sliding bead
	float trail_x = exp(-abs(f.x - x_wobble) * 18.0);
	float trail_y = smoothstep(-0.46, 0.14, f.y) * (1.0 - smoothstep(0.12, 0.26, f.y));
	float trail = trail_x * trail_y * 0.35;

	vec2 refract_off = rel * drop_mask * -0.14;
	float spec = smoothstep(r * 0.92, r * 0.35, length(rel - vec2(-0.04, -0.05))) * drop_mask * 0.65;
	return vec3(refract_off, clamp(spec + trail * 0.12, 0.0, 0.55));
}

void fragment() {
	vec2 uv = SCREEN_UV;
	vec2 centered = uv - 0.5;
	float r2 = dot(centered, centered);

	vec2 sample_uv = uv;
	float drop_highlight = 0.0;
	if (quality_level >= 2 && rain_factor > 0.015) {
		vec3 d1 = rain_drop_layer(uv, 14.0, 7.5, 0.22, 1.3);
		vec3 d2 = rain_drop_layer(uv, 24.0, 13.0, 0.14, 7.9);
		vec2 off = (d1.xy + d2.xy * 0.65) * 0.095 * rain_factor;
		sample_uv = clamp(uv + off, vec2(0.001), vec2(0.999));
		drop_highlight = (d1.z + d2.z * 0.7) * rain_factor;
	}

	vec3 col;
	if (quality_level >= 2 && ca_strength > 0.00001) {
		// Edge-only whisper-light chromatic aberration (zero center blur!)
		float edge_k = r2 * 4.0 * ca_strength;
		vec2 ca_dir = centered * edge_k;
		float cr = texture(screen_tex, clamp(sample_uv + ca_dir, vec2(0.0), vec2(1.0))).r;
		float cg = texture(screen_tex, sample_uv).g;
		float cb = texture(screen_tex, clamp(sample_uv - ca_dir, vec2(0.0), vec2(1.0))).b;
		col = vec3(cr, cg, cb);
	} else {
		col = texture(screen_tex, sample_uv).rgb;
	}

	if (drop_highlight > 0.001) {
		col += mix(vec3(0.76, 0.85, 0.96), flare_tint, 0.35) * drop_highlight * 0.26;
	}

	// Anamorphic floodlight lens streaks & delicate star halos
	float flare_active = max(night_factor, golden_factor * 0.65);
	if (flare_active > 0.02) {
		vec2 aspect = vec2(16.0 / 9.0, 1.0);
		vec3 flare_accum = vec3(0.0);
		for (int i = 0; i < 4; i++) {
			vec4 tv = tower_uv[i];
			float power = tv.z * tv.w;
			if (power <= 0.005) {
				continue;
			}
			vec2 delta = (uv - tv.xy);
			// Long silky horizontal anamorphic streak
			float streak_main = exp(-abs(delta.y) * 145.0) * exp(-abs(delta.x) * 3.2);
			float streak_soft = exp(-abs(delta.y) * 42.0) * exp(-abs(delta.x) * 6.5) * 0.28;
			// Tight central starburst halo
			float d_star = length(delta * aspect);
			float halo = exp(-d_star * 26.0) * 0.55 + exp(-d_star * 9.5) * 0.14;
			// Subtle opposite-center ghost reflection disc
			vec2 ghost_uv = vec2(1.0) - tv.xy;
			float d_ghost = length((uv - ghost_uv * 0.65 - vec2(0.175)) * aspect);
			float ghost = exp(-d_ghost * 18.0) * 0.045;

			flare_accum += flare_tint * (streak_main * 0.28 + streak_soft + halo * 0.22 + ghost) * power;
		}
		col += min(flare_accum, vec3(0.42)) * flare_active;
	}

	// Subtle TV broadcast vignette (stronger in Night & Cinema Mode)
	float vig_k = vignette_strength * mix(0.65, 1.25, max(night_factor, cinema_factor * 0.85));
	float vig = 1.0 - smoothstep(0.28, 0.92, r2 * 2.8) * vig_k;
	col *= clamp(vig, 0.72, 1.0);

	COLOR = vec4(col, 1.0);
}

