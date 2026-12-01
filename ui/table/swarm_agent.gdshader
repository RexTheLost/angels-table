shader_type spatial;
render_mode cull_disabled;
// One swarm agent (MultiMesh instance). kind: 0 nanite, 1 fairy, 2 small slime, 3 glitter grain,
// 4 jelly lump. INSTANCE_CUSTOM.r = phase (0..1). UV2.x marks parts: nanite part ids (from
// nanite_mesh.gd: 2 eye, 10 glow, 11 flame), or 1 = fairy wing.

uniform int kind = 0;
uniform vec4 tint : source_color = vec4(0.7, 0.75, 0.8, 1.0);
uniform vec4 glow_color : source_color = vec4(0.3, 0.9, 1.0, 1.0);
uniform float metallic_v = 0.8;
uniform float roughness_v = 0.35;
uniform float emission_v = 0.0;
uniform float dim = 1.0;          // 1 normal, lower when the swarm is down

varying float v_phase;
varying float v_part;

void vertex() {
	v_phase = INSTANCE_CUSTOM.r;
	v_part = UV2.x;
	if (kind == 0) {
		int part = int(UV2.x + 0.5);
		if (part == 11) {
			VERTEX = vec3(0.0);             // no thruster flames on the table
		}
	} else if (kind == 1) {
		if (UV2.x > 0.5) {
			float a = sin(TIME * 34.0 + v_phase * 6.283) * 0.85;
			float s = sign(VERTEX.x);
			float x = VERTEX.x;
			float y = VERTEX.y - 0.2;
			VERTEX.x = x * cos(a * s) - y * sin(a * s) * s;
			VERTEX.y = 0.2 + x * sin(a * s) * s + y * cos(a * s);
		}
	} else if (kind == 2) {
		float b = abs(sin(TIME * 4.5 + v_phase * 6.283));
		VERTEX.y = (VERTEX.y + 0.4) * (0.65 + 0.55 * b) - 0.4;
		VERTEX.xz *= 1.15 - 0.25 * b;
	} else if (kind == 4) {
		float w = sin(TIME * 2.0 + v_phase * 6.283 + VERTEX.y * 4.0) * 0.06;
		VERTEX += NORMAL * w;
	}
}

void fragment() {
	vec3 col = tint.rgb;
	float em = emission_v;
	if (kind == 0) {
		int part = int(v_part + 0.5);
		if (part == 2 || part == 10) {
			col = glow_color.rgb;
			em = max(em, 2.0);
		}
	} else if (kind == 1 && v_part > 0.5) {
		col = mix(tint.rgb, vec3(1.0), 0.55);
		em = max(em, 0.6);
	} else if (kind == 3) {
		em = max(em, 1.2 + 1.2 * sin(TIME * 9.0 + v_phase * 40.0));
	} else if (kind == 4) {
		float f = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 2.5);
		col = mix(col, vec3(1.0), f * 0.45);
	}
	ALBEDO = col * dim;
	METALLIC = metallic_v;
	ROUGHNESS = roughness_v;
	EMISSION = col * em * dim;
	if (kind == 4) {
		CLEARCOAT = 1.0;
		CLEARCOAT_ROUGHNESS = 0.05;
	}
}
