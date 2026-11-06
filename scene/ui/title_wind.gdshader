// 开始界面黄昏立绘：按风力遮罩逐源像素位移，发梢与衣摆随风摆动，脸和身体不动。
shader_type canvas_item;

uniform sampler2D wind_mask : filter_nearest; // 0为不动，1为全幅摆动。
uniform float canvas_size = 128.0; // 立绘画布的源像素尺寸。
uniform float amplitude = 1.5; // 最大位移（源像素），保持轻微风动。
uniform float speed = 2.2; // 摆动速度。
uniform float seed = 0.0; // 错开不同角色的相位。

void fragment() {
	vec2 pixel = floor(UV * canvas_size);
	float weight = texture(wind_mask, UV).r;
	// 左侧额前刘海额外减弱，过渡区避免生硬分界；后发与衣摆沿用整体幅度。
	float forelock = (1.0 - smoothstep(62.0, 72.0, pixel.x))
		* smoothstep(34.0, 40.0, pixel.y) * (1.0 - smoothstep(54.0, 61.0, pixel.y));
	weight *= mix(1.0, 0.35, forelock);
	float gust = 0.65 + 0.35 * sin(TIME * 0.7 + seed);
	float phase = TIME * speed + seed + pixel.y * 0.24 + pixel.x * 0.09;
	vec2 offset = vec2(0.45 + 0.55 * sin(phase), 0.45 * sin(phase * 1.4 + 1.3));
	vec2 source = pixel + round(offset * amplitude * weight * gust);
	COLOR = texture(TEXTURE, (source + 0.5) / canvas_size);
}
