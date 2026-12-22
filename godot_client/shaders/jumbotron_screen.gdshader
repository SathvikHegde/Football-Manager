shader_type spatial;
render_mode cull_back, diffuse_burley, specular_schlick_ggx;

global uniform int goal_flash_team;
global uniform float goal_flash_strength;

uniform sampler2D screen_tex : source_color, filter_linear;
uniform float brightness = 1.15;
uniform float pixel_density_x = 128.0;
uniform float pixel_density_y = 48.0;
uniform float scanline_strength = 0.22;

void fragment() {
	vec3 tex_col = texture(screen_tex, UV).rgb;

	// Subtle LED diode grid and scanlines for authentic stadium jumbotron look
	float cell_x = abs(sin(UV.x * pixel_density_x * 3.14159265));
	float cell_y = abs(sin(UV.y * pixel_density_y * 3.14159265));
	float grid = mix(1.0, 0.65 + 0.35 * cell_x * cell_y, scanline_strength);

	// Slight edge bezel vignette
	vec2 edge = min(UV, 1.0 - UV);
	float bezel = smoothstep(0.0, 0.018, min(edge.x, edge.y));
	vec3 col = tex_col * grid * bezel;

	// Subtle goal flash border glow around screen perimeter
	float flash_s = clamp(goal_flash_strength, 0.0, 1.0);
	if (flash_s > 0.01 && goal_flash_team >= 0) {
		float border = 1.0 - smoothstep(0.02, 0.09, min(edge.x, edge.y));
		vec3 g_col = (goal_flash_team == 0) ? vec3(0.20, 0.65, 1.0) : vec3(1.0, 0.28, 0.22);
		col += g_col * border * flash_s * 0.9;
	}

	ALBEDO = col * 0.12;
	EMISSION = col * brightness;
	ROUGHNESS = 0.24;
	SPECULAR = 0.55;
}

