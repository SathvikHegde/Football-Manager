shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled;

uniform vec3 trail_color : source_color = vec3(0.92, 0.96, 1.0);
uniform float trail_opacity : hint_range(0.0, 1.0) = 0.55;

void fragment() {
	// UV.x = 1.0 at ball head, 0.0 at tail; UV.y = 0..1 across ribbon width
	float along = pow(clamp(UV.x, 0.0, 1.0), 1.55);
	float across = 1.0 - abs(UV.y * 2.0 - 1.0);
	across = smoothstep(0.0, 0.75, across);
	float alpha = along * across * trail_opacity;
	ALBEDO = trail_color * alpha * 1.15;
	ALPHA = alpha;
}

