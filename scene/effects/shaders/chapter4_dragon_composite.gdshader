// Composite the snake mesh once; turning strips cannot accumulate opacity.
// CanvasGroup backbuffer reconstruction follows the Godot CanvasGroup shader.
shader_type canvas_item;
render_mode unshaded;
uniform sampler2D screen_texture : hint_screen_texture, repeat_disable, filter_nearest;
uniform float center_alpha = 0.7;
uniform float edge_alpha = 0.25;
void fragment() {
    vec4 c = textureLod(screen_texture, SCREEN_UV, 0.0);
    if (c.a > 0.0001) {
        c.rgb /= c.a;
        float neighbor = min(min(textureLod(screen_texture, SCREEN_UV + vec2(SCREEN_PIXEL_SIZE.x, 0.0), 0.0).a,
                                 textureLod(screen_texture, SCREEN_UV - vec2(SCREEN_PIXEL_SIZE.x, 0.0), 0.0).a),
                             min(textureLod(screen_texture, SCREEN_UV + vec2(0.0, SCREEN_PIXEL_SIZE.y), 0.0).a,
                                 textureLod(screen_texture, SCREEN_UV - vec2(0.0, SCREEN_PIXEL_SIZE.y), 0.0).a));
        c.a = min(c.a, neighbor < 0.001 ? edge_alpha : center_alpha);
    }
    COLOR *= c;
}
