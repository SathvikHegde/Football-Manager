shader_type spatial;
render_mode cull_back, diffuse_burley, specular_schlick_ggx;

global uniform float surface_wetness;

varying vec3 v_local;

float hash31(vec3 p) {
	p = fract(p * 0.1031);
	p += dot(p, p.yzx + 33.33);
	return fract((p.x + p.y) * p.z);
}

float noise3(vec3 p) {
	vec3 i = floor(p);
	vec3 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);

	float n000 = hash31(i + vec3(0.0, 0.0, 0.0));
	float n100 = hash31(i + vec3(1.0, 0.0, 0.0));
	float n010 = hash31(i + vec3(0.0, 1.0, 0.0));
	float n110 = hash31(i + vec3(1.0, 1.0, 0.0));
	float n001 = hash31(i + vec3(0.0, 0.0, 1.0));
	float n101 = hash31(i + vec3(1.0, 0.0, 1.0));
	float n011 = hash31(i + vec3(0.0, 1.0, 1.0));
	float n111 = hash31(i + vec3(1.0, 1.0, 1.0));

	float nx00 = mix(n000, n100, f.x);
	float nx10 = mix(n010, n110, f.x);
	float nx01 = mix(n001, n101, f.x);
	float nx11 = mix(n011, n111, f.x);
	float nxy0 = mix(nx00, nx10, f.y);
	float nxy1 = mix(nx01, nx11, f.y);
	return mix(nxy0, nxy1, f.z);
}

void vertex() {
	v_local = normalize(VERTEX);
}

void fragment() {
	vec3 p = normalize(v_local);
	float phi = 1.61803399;
	float inv_len = inversesqrt(1.0 + phi * phi);
	float a = inv_len;
	float b = phi * inv_len;

	// Track top two icosahedral vertex dot products for exact pentagon + hex seam borders
	float d1 = -1.0;
	float d2 = -1.0;
	vec3 dirs[12] = vec3[](
		vec3(0.0,  a,  b), vec3(0.0, -a,  b),
		vec3(0.0,  a, -b), vec3(0.0, -a, -b),
		vec3( a,  b, 0.0), vec3(-a,  b, 0.0),
		vec3( a, -b, 0.0), vec3(-a, -b, 0.0),
		vec3( b, 0.0,  a), vec3(-b, 0.0,  a),
		vec3( b, 0.0, -a), vec3(-b, 0.0, -a)
	);
	for (int i = 0; i < 12; i++) {
		float d = dot(p, dirs[i]);
		if (d > d1) {
			d2 = d1;
			d1 = d;
		} else if (d > d2) {
			d2 = d;
		}
	}

	float fw = max(fwidth(d1), 0.005);
	float pentagon = smoothstep(0.915 - fw, 0.915 + fw, d1);

	// Stitched seams: pentagon border + faint hexagon-to-hexagon border
	float pent_edge = abs(d1 - 0.915);
	float hex_edge = abs(d1 - d2);
	float seam_p = 1.0 - smoothstep(0.004, 0.015, pent_edge);
	float seam_h = (1.0 - smoothstep(0.005, 0.018, hex_edge)) * (1.0 - pentagon);
	float seam = clamp(max(seam_p, seam_h * 0.8), 0.0, 1.0);

	// Subtle pebbled leather micro-grain in 3D local ball space
	float grain = noise3(p * 34.0) * 0.65 + noise3(p * 72.0) * 0.35;
	float gx = noise3(p * 34.0 + vec3(0.18, 0.0, 0.0)) - grain;
	float gy = noise3(p * 34.0 + vec3(0.0, 0.18, 0.0)) - grain;

	// Perturb normal cleanly along seam groove and leather grain
	vec3 tangent_n = normalize(vec3(
		(gx * 0.18) + dFdx(seam) * 0.65,
		(gy * 0.18) + dFdy(seam) * 0.65,
		1.0
	));
	NORMAL = normalize(NORMAL + (TANGENT * tangent_n.x + BINORMAL * tangent_n.y) * 0.32);

	vec3 white_panel = vec3(0.93, 0.93, 0.90) * (0.94 + 0.08 * grain);
	vec3 black_panel = vec3(0.028, 0.028, 0.036) * (0.88 + 0.20 * grain);
	vec3 seam_col = vec3(0.24, 0.24, 0.23);

	vec3 col = mix(white_panel, black_panel, pentagon);
	col = mix(col, seam_col, seam * 0.58);

	float wetness = clamp(surface_wetness, 0.0, 1.0);
	col *= mix(1.0, 0.82, wetness);

	float dry_rough = mix(0.32, 0.42, pentagon);
	dry_rough = mix(dry_rough, 0.82, seam);
	float rough = mix(dry_rough, 0.13 + seam * 0.18, wetness);

	ALBEDO = col;
	ROUGHNESS = rough;
	SPECULAR = mix(0.42, 0.78, wetness);
	CLEARCOAT = wetness * 0.65;
	CLEARCOAT_ROUGHNESS = 0.09;
}

