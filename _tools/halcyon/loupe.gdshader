shader_type canvas_item;

// MOCKUP. Halcyon proposal B · Loupe: a round magnifier of the screen around target_uv.

uniform sampler2D screen_texture : hint_screen_texture, filter_nearest;
uniform vec2 target_uv = vec2(0.5);
uniform float zoom = 3.0;
uniform vec2 rect_pixels = vec2(240.0); // The loupe's size on screen, in px
uniform vec3 tint = vec3(0.93, 0.88, 1.06);


void fragment() {
	vec2 offset = UV - 0.5;
	float radius = length(offset);

	if (radius > 0.5) {
		discard;
	}

	vec2 uv = target_uv + offset * rect_pixels / zoom * SCREEN_PIXEL_SIZE;
	vec3 color = texture(screen_texture, uv).rgb * tint;
	color *= mix(1.0, 0.55, smoothstep(0.36, 0.5, radius));
	COLOR = vec4(color, 1.0);
}
