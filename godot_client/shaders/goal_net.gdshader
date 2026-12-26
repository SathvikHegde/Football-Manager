shader_type spatial;
render_mode cull_disabled, blend_mix, depth_draw_never, diffuse_burley, specular_schlick_ggx;

uniform vec3 net_color : source_color = vec3(0.95, 0.96, 0.98);
uniform float cell_size = 0.14;
uniform float line_thickness = 0.013;
uniform float net_alpha = 0.44;
uniform float ambient_sheen = 0.36;

uniform vec3 impact_pos_world = vec3(0.0, 1.2, 0.0);
uniform vec3 impact_dir_world = vec3(1.0, 0.0, 0.0);
uniform float impact_age = 10.0;
uniform float impact_strength = 0.0;
uniform float net_wind = 0.06;

varying vec2 v_net_uv;
varying float v_ripple_energy;

void vertex() {
	// Capture rest local coordinates BEFORE displacement so the net grid stretches cleanly
	v_net_uv = VERTEX.xy;

	vec3 world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;

	// Pin ground edge (y <= 0.05) and front posts/crossbar (|x| <= 52.56) strictly to zero.
	// Using identical world-space evaluation keeps shared Back/Top/Side net corners watertight.
	float pin_ground = smoothstep(0.04, 0.30, world_pos.y);
	float pin_posts = smoothstep(52.56, 52.90, abs(world_pos.x));
	float pin_mask = pin_ground * pin_posts;

	vec3 world_disp = vec3(0.0);
	float ripple_e = 0.0;

	if (impact_strength > 0.001 && impact_age >= 0.0 && impact_age < 4.0) {
		float r = length(world_pos - impact_pos_world);
		float decay_t = exp(-impact_age * 2.15);
		float falloff_r = exp(-r * 0.44);
		float wave = sin(impact_age * 20.0 - r * 4.8) * 0.72 + exp(-impact_age * 3.8) * 0.58;
		float mag = impact_strength * wave * decay_t * falloff_r * pin_mask;
		vec3 dir_n = (length(impact_dir_world) > 0.001) ? normalize(impact_dir_world) : vec3(sign(world_pos.x), 0.0, 0.0);
		world_disp += dir_n * mag;
		ripple_e = abs(mag);
	}

	// Subtle ambient breeze flutter across loose interior twine
	if (net_wind > 0.001) {
		float flutter = sin(TIME * 2.8 + world_pos.z * 1.1 + world_pos.y * 1.4) * 0.65
			+ sin(TIME * 4.3 - world_pos.z * 1.9 + world_pos.x * 0.8) * 0.35;
		world_disp.x += sign(world_pos.x) * flutter * net_wind * 0.25 * pin_mask;
		world_disp.z += flutter * net_wind * 0.14 * pin_mask;
	}

	if (dot(world_disp, world_disp) > 0.000001) {
		vec3 local_disp = (inverse(MODEL_MATRIX) * vec4(world_disp, 0.0)).xyz;
		VERTEX += local_disp;
	}
	v_ripple_energy = ripple_e;
}

void fragment() {
	// Diamond grid rotated 45 degrees in exact local meters
	vec2 rotated = vec2(v_net_uv.x + v_net_uv.y, v_net_uv.x - v_net_uv.y) * 0.70710678;
	vec2 grid = abs(fract(rotated / cell_size + 0.5) - 0.5) * cell_size;
	float d = min(grid.x, grid.y);
	float aa = max(fwidth(d), 0.003);
	// Energy-conserving anti-aliasing prevents sub-pixel moire while keeping distant nets translucent
	float eff_thick = max(line_thickness, aa * 0.85);
	float energy_scale = clamp(line_thickness / eff_thick, 0.32, 1.0);
	float strand = (1.0 - smoothstep(eff_thick - aa * 0.85, eff_thick + aa * 0.85, d)) * energy_scale;

	// Subtle grazing Fresnel sheen so floodlights highlight the white twine against night crowds
	float fresnel = pow(1.0 - clamp(abs(dot(normalize(NORMAL), normalize(VIEW))), 0.0, 1.0), 2.2);
	vec3 col = net_color * (0.92 + 0.25 * fresnel + clamp(v_ripple_energy, 0.0, 0.4) * 0.28);

	ALBEDO = col;
	EMISSION = col * strand * (ambient_sheen * 0.42 + fresnel * 0.24);
	ROUGHNESS = 0.62;
	SPECULAR = 0.35;
	ALPHA = clamp(strand * (net_alpha + fresnel * 0.14) + 0.025 * (1.0 - strand), 0.0, 0.88);
}
