shader_type spatial;
render_mode cull_back, blend_mix, depth_draw_opaque, diffuse_burley, specular_schlick_ggx;

global uniform float surface_wetness;

uniform bool has_atlas = false;
uniform sampler2D atlas_tex : source_color, filter_linear_mipmap, repeat_disable;

instance uniform int jersey_idx = 0; // 0..10 mapping to "1".."11"
instance uniform vec4 ink_color : source_color = vec4(0.97, 0.98, 1.0, 1.0);

void fragment() {
	if (!has_atlas) {
		discard;
	}
	float idx_f = float(clamp(jersey_idx, 0, 10));
	// Inset slightly inside each 1/11th horizontal cell to prevent bleeding
	float u = (idx_f + mix(0.02, 0.98, UV.x)) / 11.0;
	float v = mix(0.02, 0.98, UV.y);
	vec4 samp = texture(atlas_tex, vec2(u, v));
	float mask = samp.a;
	if (mask < 0.25) {
		discard;
	}
	float wet = clamp(surface_wetness, 0.0, 1.0);
	ALBEDO = ink_color.rgb;
	ALPHA = smoothstep(0.25, 0.62, mask) * ink_color.a;
	ROUGHNESS = mix(0.68, 0.30, wet * 0.72);
	SPECULAR = mix(0.28, 0.55, wet);
}
