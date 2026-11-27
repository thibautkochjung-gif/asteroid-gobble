shader_type canvas_item;

// Behind the pause menu: the frozen game, blurred, darkened and drained of colour, pulled a little
// toward the panels' green-black. amount fades it in (0: the game as it is, 1: fully faded).

uniform sampler2D screen_texture : hint_screen_texture, filter_linear;
uniform float amount : hint_range(0.0, 1.0) = 1.0;
uniform float blur_radius = 2.5; // Screen px between two taps, at full amount
uniform float saturation : hint_range(0.0, 1.0) = 0.15; // Share of the colour left
uniform float brightness : hint_range(0.0, 1.0) = 0.45;
uniform vec3 tint : source_color = vec3(0.03, 0.07, 0.045);
uniform float tint_strength : hint_range(0.0, 1.0) = 0.25;


void fragment() {
	vec2 tap = SCREEN_PIXEL_SIZE * blur_radius * amount;
	vec3 sum = vec3(0.0);
	float weight_sum = 0.0;

	for (int x = -2; x <= 2; x++) {
		for (int y = -2; y <= 2; y++) {
			float weight = exp(-float(x * x + y * y) / 4.0);
			sum += texture(screen_texture, SCREEN_UV + vec2(float(x), float(y)) * tap).rgb * weight;
			weight_sum += weight;
		}
	}

	vec3 blurred = sum / weight_sum;
	float grey = dot(blurred, vec3(0.299, 0.587, 0.114));
	vec3 faded = mix(vec3(grey), blurred, saturation) * brightness;
	faded = mix(faded, tint, tint_strength);
	vec3 original = texture(screen_texture, SCREEN_UV).rgb;
	COLOR = vec4(mix(original, faded, amount), 1.0);
}
