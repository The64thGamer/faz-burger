shader_type canvas_item;

uniform sampler2D SCREEN_TEXTURE : hint_screen_texture, filter_linear_mipmap;

// Control the vertical stretching at the edges
// 0.0 = completely flat screen
// 0.5 - 1.0 = classic FNAF cylindrical perspective
uniform float edge_stretch : hint_range(0.0, 3.0) = 0.8;

void fragment() {
    // Center X coordinate around zero [-0.5 to 0.5]
    float x_dist = abs(SCREEN_UV.x - 0.5);

    // Calculate vertical scale factor (1.0 at center, larger near edges)
    // Clickteam's Perspective object uses a parabolic curve for vertical expansion
    float v_scale = 1.0 + (x_dist * x_dist * edge_stretch * 4.0);

    // Scale vertical UVs relative to the middle horizontal axis (Y = 0.5)
    vec2 distorted_uv;
    distorted_uv.x = SCREEN_UV.x; // Keep X mapping 1:1 so 3D camera pan is unaffected
    distorted_uv.y = (SCREEN_UV.y - 0.5) / v_scale + 0.5;

    // Out-of-bounds check (renders black bars top/bottom near edges if stretched past frame)
    if (distorted_uv.y < 0.0 || distorted_uv.y > 1.0) {
        COLOR = vec4(0.0, 0.0, 0.0, 1.0);
    } else {
        COLOR = texture(SCREEN_TEXTURE, distorted_uv);
    }
}