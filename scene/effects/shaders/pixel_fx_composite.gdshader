// =============================================================================
// pixel_fx_composite.gdshader — 低分辨率特效层贴回世界时的统一像素化合成
// =============================================================================
// 1. 还原预乘：SubViewport 透明背景上的混合结果是预乘 RGB，先除回 alpha。
// 2. 透明度按用途分档，或用 4×4 Bayer 抖动的 0/1 覆盖，抖动格以世界坐标
//    为锚，镜头移动时图案不“爬行”。淡出就变成像素溶解，而不是糊成半透明。
// 3. 锁定调色板：每个像素吸附到已登记的特效色板上最近的颜色，叠加/混合后
//    也不会冒出色板外的过渡色。
// =============================================================================
shader_type canvas_item;
render_mode blend_mix, unshaded;

uniform sampler2D palette : filter_nearest, repeat_disable;
uniform int palette_size = 0;
uniform bool dither = true;
uniform vec2 origin = vec2(0.0);
// alpha 低于 alpha_floor 视为全透明，高于 alpha_full 视为实心，中间按 Bayer 抖动。
// 这样 0.88 这类“几乎不透明”的刀身不会被抖出孔洞。
uniform float alpha_floor = 0.08;
uniform float alpha_full = 0.75;
// 整层不透明度：层内先按硬边合成，再整体淡化（叠加处不会越叠越实）。
uniform float layer_opacity = 1.0;
// 0 = Bayer 抖动（默认）；>0 = 改为分级半透明，档数即此值。
uniform int alpha_levels = 0;
// 0 沿用普通合成，1 是单位背后的烟火，2 是同一张纹理透到身前的火芯。
uniform int fire_pass = 0;

const float BAYER[16] = float[16](
	0.0, 8.0, 2.0, 10.0,
	12.0, 4.0, 14.0, 6.0,
	3.0, 11.0, 1.0, 9.0,
	15.0, 7.0, 13.0, 5.0);

void fragment() {
	vec4 src = texture(TEXTURE, UV);
	if (src.a < 0.004) {
		COLOR = vec4(0.0);
	} else {
		vec3 rgb = clamp(src.rgb / src.a, 0.0, 1.0);
		float keep;
		if (alpha_levels > 0) {
			float levels = float(alpha_levels);
			keep = src.a < alpha_floor ? 0.0 : clamp(floor(src.a * levels + 0.5) / levels, 1.0 / levels, 1.0);
		} else {
			vec2 texel = floor(UV / TEXTURE_PIXEL_SIZE) + origin;
			int cell_x = int(mod(texel.x, 4.0));
			int cell_y = int(mod(texel.y, 4.0));
			float threshold = (BAYER[cell_y * 4 + cell_x] + 0.5) / 16.0;
			float coverage = clamp((src.a - alpha_floor) / max(alpha_full - alpha_floor, 0.001), 0.0, 1.0);
			keep = dither ? step(threshold, coverage) : step(0.5, coverage);
		}
		if (palette_size > 0) {
			float best = 1e9;
			vec3 chosen = rgb;
			for (int i = 0; i < 64; i++) {
				if (i >= palette_size) {
					break;
				}
				vec3 candidate = texelFetch(palette, ivec2(i, 0), 0).rgb;
				vec3 delta = (candidate - rgb) * vec3(0.55, 0.77, 0.33);
				float distance_sq = dot(delta, delta);
				if (distance_sq < best) {
					best = distance_sq;
					chosen = candidate;
				}
			}
			rgb = chosen;
		}
		// 硬边分色。烟尘和暗边没有前景覆盖，橘焰、金焰和白芯逐档提亮。
		if (fire_pass == 1) {
			if (rgb.r - rgb.b < 0.08 && rgb.g < 0.95) {
				keep *= 0.68;
			}
		} else if (fire_pass == 2) {
			float warmth = rgb.r - rgb.b;
			float flame = step(0.45, warmth) * (0.32 + 0.30 * step(0.56, rgb.g));
			keep *= max(flame, step(0.86, rgb.g) * step(0.96, rgb.r));
		}
		COLOR = vec4(rgb, keep * layer_opacity);
	}
}
