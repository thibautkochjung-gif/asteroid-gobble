shader_type canvas_item;

// Draws an asteroid from two textures that Asteroid keeps up to date:
// - look: one pixel per texel (a cell is 2x2 texels). RGB = the texel's colour.
//   A = crater shade (1 = no crater), applied only in the core.
// - cells: one pixel per cell, with a one-cell empty margin around the rock.
//   R = the cell is filled. G = the cell is in the core (deeper than the visible layers).
// - shine: one pixel per cell. R = 0.5 metal, 1.0 gem, 0 nothing (AsteroidLook.SHINE_VALUES),
//   0.25 a buried gem glowing through the rock (AsteroidLook.SHINE_GLOW).
// Asteroid draws a single rectangle over the whole grid; this shader decides every texel:
// rock, outline, or nothing.
//
// Shine: a light band fixed in world space (so it lines up across rocks) that drifts slowly and
// shifts as a rock turns, so spinning metal flashes. Posterised to keep the pixel-art look.
// Metal also gets brushed streaks: diagonal lines of lighter and darker texels, fixed to the rock,
// so platinum reads as metal even between two passes of the band (and doesn't pass for ice).
// Gems get a softer band and twinkling glints on a few of their texels.

uniform sampler2D look : filter_nearest;
uniform sampler2D cells : filter_nearest;
uniform sampler2D shine : filter_nearest;
uniform vec4 draw_rect = vec4(0.0, 0.0, 1.0, 1.0); // Where the grid is drawn, body space: position, size
uniform vec4 outline_color : source_color = vec4(0.06, 0.055, 0.07, 1.0);
uniform float core_shade = 0.6;
uniform float edge_shade = 0.72;
uniform float metal_sheen = 0.6; // How white the band turns metal
uniform float metal_grain = 0.16; // Brushed streaks: how much lighter or darker a streak is
uniform float gem_sheen = 0.35;
uniform float gem_glint = 0.95;
uniform vec4 glow_color : source_color = vec4(0.95, 0.12, 0.2, 1.0); // Ruby red
uniform float glow_strength = 0.3; // Average pull toward glow_color
uniform float glow_pulse = 0.14; // Up and down around it

const int TEXELS_PER_CELL = 2;
const vec2 SHINE_DIRECTION = vec2(0.6, -0.8); // World space
const float BAND_SPACING = 70.0; // px between two bands
const float BAND_SPEED = 0.6; // Drift, radians of the wave per second
const float TURN_SHIFT = 2.0; // Waves the band moves by per radian the rock turns

varying vec2 world_origin;
varying vec2 world_x; // The body's x axis, in world space
varying vec2 world_y;


void vertex() {
	world_origin = (MODEL_MATRIX * vec4(0.0, 0.0, 0.0, 1.0)).xy;
	world_x = (MODEL_MATRIX * vec4(1.0, 0.0, 0.0, 0.0)).xy;
	world_y = (MODEL_MATRIX * vec4(0.0, 1.0, 0.0, 0.0)).xy;
}


float hash(vec2 p) {
	return fract(sin(dot(p, vec2(12.9898, 78.233))) * 43758.5453);
}


// 0 to 1, in 3 steps: the light band at this texel.
float get_band(vec2 world, float width) {
	float angle = atan(world_x.y, world_x.x);
	float wave = dot(world, SHINE_DIRECTION) / BAND_SPACING * TAU + angle * TURN_SHIFT * TAU - TIME * BAND_SPEED;
	float band = smoothstep(1.0 - width, 1.0, sin(wave));
	return floor(band * 3.0 + 0.5) / 3.0;
}


bool is_filled(ivec2 cell) {
	ivec2 grid_size = textureSize(cells, 0);

	if (cell.x < 0 || cell.y < 0 || cell.x >= grid_size.x || cell.y >= grid_size.y) {
		return false;
	}

	return texelFetch(cells, cell, 0).r > 0.5;
}


void fragment() {
	ivec2 look_size = textureSize(look, 0);
	ivec2 texel = clamp(ivec2(floor(UV * vec2(look_size))), ivec2(0), look_size - 1);
	ivec2 cell = texel / TEXELS_PER_CELL;

	// Which side of its cell this texel sits on: -1 or +1 on each axis.
	ivec2 side = (texel - cell * TEXELS_PER_CELL) * 2 - 1;
	bool is_side_x_filled = is_filled(cell + ivec2(side.x, 0));
	bool is_side_y_filled = is_filled(cell + ivec2(0, side.y));

	if (!is_filled(cell)) {
		// Empty cell: outline where this texel touches rock, nothing elsewhere.
		if (!is_side_x_filled && !is_side_y_filled) {
			discard;
		}

		COLOR = outline_color;
	} else {
		vec4 texel_look = texelFetch(look, texel, 0);
		vec3 color = texel_look.rgb;

		if (texelFetch(cells, cell, 0).g > 0.5) {
			color *= core_shade * texel_look.a;
		}

		// Inner edge: texels next to open space are a little darker.
		if (!is_side_x_filled || !is_side_y_filled) {
			color *= edge_shade;
		}

		float shine_kind = texelFetch(cells, cell, 0).r > 0.5 ? texelFetch(shine, cell, 0).r : 0.0;

		if (shine_kind > 0.125 && shine_kind < 0.375) {
			// A buried gem glowing through the rock: a slow pulse, in 3 steps like the sheen.
			float pulse = 0.5 + 0.5 * sin(TIME * 2.2);
			float glow = glow_strength + glow_pulse * (floor(pulse * 3.0 + 0.5) / 3.0 * 2.0 - 1.0);
			color = mix(color, glow_color.rgb, glow);
		} else if (shine_kind >= 0.375) {
			// The texel's centre in body space (same in a chunk and its parent), then in world space.
			vec2 texel_size = draw_rect.zw / vec2(look_size);
			vec2 body = draw_rect.xy + (vec2(texel) + 0.5) * texel_size;
			vec2 world = world_origin + world_x * body.x + world_y * body.y;
			vec2 body_texel = floor(body / texel_size);

			if (shine_kind < 0.75) {
				// Diagonal streaks, a texel wide, in 3 tones. Fixed to the body: they turn with it.
				float streak = hash(vec2(body_texel.x - body_texel.y, 7.0));
				float tone = streak < 0.35 ? 1.0 - metal_grain : streak > 0.75 ? 1.0 + metal_grain : 1.0;
				color = clamp(color * tone, 0.0, 1.0);
				color = mix(color, vec3(1.0), get_band(world, 0.35) * metal_sheen);
			} else {
				float glint = 0.0;

				if (hash(body_texel) > 0.8) {
					float phase = hash(body_texel + 17.0);
					glint = pow(max(sin(TIME * (1.2 + phase * 2.0) + phase * 40.0), 0.0), 30.0);
					glint = step(0.3, glint); // On or off: a pixel flash, not a glow
				}

				color = mix(color, vec3(1.0), max(get_band(world, 0.2) * gem_sheen, glint * gem_glint));
			}
		}

		COLOR = vec4(color, 1.0);
	}
}
