shader_type spatial;
// Map floor: one colour per square from a tiny terrain texture, with grid lines. With a map image
// (bg_tex) the image is the floor; painted terrain (walls, cover, difficult) tints it a little.
// Ground textures (map editor): ground_tex holds each square's texture number (0 = none), the
// textures come from ground_arr (a texture array, tiled every 2 squares).

uniform sampler2D terrain_tex : filter_nearest, source_color;
uniform sampler2D bg_tex : filter_linear, source_color;
uniform sampler2D ground_tex : filter_nearest;
uniform sampler2DArray ground_arr : filter_linear_mipmap, source_color, repeat_enable;
uniform bool has_bg = false;
uniform bool has_ground = false;
uniform vec2 map_size = vec2(20.0, 14.0);
uniform vec4 line_color : source_color = vec4(0.12, 0.11, 0.10, 1.0);
varying vec2 cellpos;

void vertex() {
	cellpos = VERTEX.xz + map_size * 0.5;
}

void fragment() {
	vec4 t = texture(terrain_tex, cellpos / map_size);
	vec3 col = t.rgb;
	if (has_bg) {
		col = mix(texture(bg_tex, cellpos / map_size).rgb, t.rgb, t.a * 0.45);   // a = 1 on painted terrain
	}
	float lw = has_bg ? 0.35 : 0.55;
	if (has_ground) {
		float g = floor(texture(ground_tex, cellpos / map_size).r * 255.0 + 0.5);
		if (g > 0.5) {
			vec3 gc = texture(ground_arr, vec3(cellpos * 0.5, g - 1.0)).rgb;
			col = mix(gc, t.rgb, t.a * 0.35);
			lw = 0.28;
		}
	}
	vec2 f = fract(cellpos);
	vec2 w = fwidth(cellpos) * 1.2;
	float line = max(1.0 - smoothstep(0.0, w.x, min(f.x, 1.0 - f.x)),
					 1.0 - smoothstep(0.0, w.y, min(f.y, 1.0 - f.y)));
	ALBEDO = mix(col, line_color.rgb, line * lw);
	ROUGHNESS = 0.92;
}
