shader_type spatial;
render_mode cull_back, diffuse_burley, specular_schlick_ggx;

instance uniform vec4 kit_primary : source_color = vec4(0.118, 0.533, 0.898, 1.0);
instance uniform vec4 kit_secondary : source_color = vec4(0.95, 0.95, 0.97, 1.0);
instance uniform vec4 shorts_color : source_color = vec4(0.95, 0.95, 0.97, 1.0);
instance uniform vec4 skin_tone : source_color = vec4(0.87, 0.71, 0.58, 1.0);
instance uniform int part_mode = 0; // 0=Shirt, 1=Shorts, 2=Socks, 3=Skin, 4=Shoes, 5=Generic

uniform bool use_textures = false;
uniform bool has_normal_tex = false;
uniform sampler2D albedo_tex : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap, repeat_enable;

void fragment() {
	vec3 base_col = kit_primary.rgb;
	float rough = 0.72;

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
		rough = 0.48;
	} else if (part_mode >= 5) {
		base_col = mix(vec3(0.75), kit_primary.rgb, 0.40);
		rough = 0.72;
	}

	if (use_textures) {
		vec3 tex_rgb = texture(albedo_tex, UV).rgb;
		float luma = dot(tex_rgb, vec3(0.299, 0.587, 0.114));

		if (part_mode == 0 || part_mode == 2) {
			float detail = clamp(luma / 0.80, 0.42, 1.18);
			ALBEDO = base_col * detail;
		} else if (part_mode == 1) {
			float detail = clamp(luma / 0.65, 0.42, 1.18);
			ALBEDO = base_col * detail;
		} else if (part_mode == 3) {
			vec3 target_ref = vec3(0.87, 0.71, 0.58);
			vec3 tone_ratio = clamp(skin_tone.rgb / max(target_ref, vec3(0.05)), vec3(0.45), vec3(1.28));
			ALBEDO = clamp(tex_rgb * tone_ratio, vec3(0.0), vec3(1.0));
		} else if (part_mode == 4) {
			ALBEDO = tex_rgb;
		} else {
			ALBEDO = mix(tex_rgb, tex_rgb * kit_primary.rgb, 0.25);
		}
	} else {
		ALBEDO = base_col;
	}

	if (has_normal_tex) {
		NORMAL_MAP = texture(normal_tex, UV).rgb;
		NORMAL_MAP_DEPTH = 0.85;
	}

	ROUGHNESS = rough;
	SPECULAR = (part_mode == 4) ? 0.45 : 0.25;
}

