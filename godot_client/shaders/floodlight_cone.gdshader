shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled;

uniform vec3 cone_color : source_color = vec3(0.86, 0.92, 1.0);
uniform float beam_intensity : hint_range(0.0, 2.0) = 0.14;
uniform float edge_power : hint_range(0.5, 8.0) = 4.4;
uniform float noise_strength : hint_range(0.0, 0.5) = 0.12;

varying float v_height_t;

float hash21(vec2 p) {
	p = fract(p * vec2(127.1, 311.7));
	p += dot(p, p + 34.23);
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

void vertex() {
	// CylinderMesh UV.y = 0 at top (+Y, lamp head) and 1 at bottom (-Y, pitch end)
	v_height_t = clamp(UV.y, 0.0, 1.0);
}

void fragment() {
	// Smoothly fade in just below fixture and dissolve naturally in mid-air before hitting grass
	float axial_in = smoothstep(0.0, 0.10, v_height_t);
	float axial_out = pow(1.0 - smoothstep(0.04, 0.72, v_height_t), 2.4);
	float axial = axial_in * axial_out;

	// Strong Gaussian-like Fresnel edge softening eliminates hard cone silhouettes
	float ndv = abs(dot(normalize(NORMAL), normalize(VIEW)));
	float fresnel = pow(clamp(ndv, 0.0, 1.0), edge_power);

	float haze_n = value_noise(vec2(UV.x * 6.0 + TIME * 0.025, v_height_t * 4.0 - TIME * 0.04));
	float haze = 1.0 - noise_strength + noise_strength * haze_n * 2.0;

	float lamp_core = exp(-v_height_t * 6.5) * 0.55 * fresnel;

	float intensity = (axial * fresnel * haze + lamp_core) * beam_intensity;
	ALBEDO = cone_color * intensity;
	ALPHA = clamp(intensity, 0.0, 1.0);
}
