shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled;

instance uniform float shadow_opacity : hint_range(0.0, 1.0) = 0.48;
uniform vec3 shadow_tint : source_color = vec3(0.02, 0.04, 0.03);

void fragment() {
	vec2 c = (UV * 2.0 - 1.0);
	float r = length(c);
	float inner = 1.0 - smoothstep(0.08, 0.56, r);
	float outer = (1.0 - smoothstep(0.32, 1.0, r)) * 0.48;
	float ao = clamp(inner * 0.72 + outer, 0.0, 1.0);
	ALBEDO = shadow_tint;
	ALPHA = ao * shadow_opacity;
}

