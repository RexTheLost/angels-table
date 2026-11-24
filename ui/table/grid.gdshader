shader_type spatial;
// Map floor: one colour per square from a tiny terrain texture, with grid lines.

uniform sampler2D terrain_tex : filter_nearest, source_color;
uniform vec2 map_size = vec2(20.0, 14.0);
uniform vec4 line_color : source_color = vec4(0.12, 0.11, 0.10, 1.0);
varying vec2 cellpos;

void vertex() {
	cellpos = VERTEX.xz + map_size * 0.5;
}

void fragment() {
	vec3 col = texture(terrain_tex, cellpos / map_size).rgb;
	vec2 f = fract(cellpos);
	vec2 w = fwidth(cellpos) * 1.2;
	float line = max(1.0 - smoothstep(0.0, w.x, min(f.x, 1.0 - f.x)),
					 1.0 - smoothstep(0.0, w.y, min(f.y, 1.0 - f.y)));
	ALBEDO = mix(col, line_color.rgb, line * 0.55);
	ROUGHNESS = 0.92;
}
