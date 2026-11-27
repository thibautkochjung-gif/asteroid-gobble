shader_type canvas_item;

// Colour-blindness filter over the whole screen (Settings.color_filter). Daltonization: the colours
// a viewer with this deficiency would confuse are worked out (simulation in LMS space), and the
// lost difference is pushed into channels they still see, so ores stay apart.
// mode: 0 off, 1 protanopia, 2 deuteranopia, 3 tritanopia.

uniform sampler2D screen_texture : hint_screen_texture, filter_nearest;
uniform int mode = 0;


void fragment() {
	vec3 color = texture(screen_texture, SCREEN_UV).rgb;

	float l = 17.8824 * color.r + 43.5161 * color.g + 4.11935 * color.b;
	float m = 3.45565 * color.r + 27.1554 * color.g + 3.86714 * color.b;
	float s = 0.0299566 * color.r + 0.184309 * color.g + 1.46709 * color.b;

	if (mode == 1) {
		l = 2.02344 * m - 2.52581 * s;
	} else if (mode == 2) {
		m = 0.494207 * l + 1.24827 * s;
	} else if (mode == 3) {
		s = -0.395913 * l + 0.801109 * m;
	}

	vec3 seen = vec3(
		0.0809444479 * l - 0.130504409 * m + 0.116721066 * s,
		-0.0102485335 * l + 0.0540193266 * m - 0.113614708 * s,
		-0.000365296938 * l - 0.00412161469 * m + 0.693511405 * s
	);
	vec3 lost = color - seen;
	vec3 shift = vec3(0.0, 0.7 * lost.r + lost.g, 0.7 * lost.r + lost.b);
	COLOR = vec4(clamp(color + shift, 0.0, 1.0), 1.0);
}
