// =============================================================================
// pixel_fx_shape.gdshader — 程序化像素特效的热度场
// =============================================================================
// 本着色器只在 PixelFxLayer 的低分辨率 SubViewport 里运行：1 个片元 = 1 个
// 世界像素，所以无需在这里做像素化。每个片元算出 0~1 的“热度”，再去查
// 恒定插值的色阶贴图，得到固定的几种颜色（暗描边→主色→高光→白芯）。
// mode: 0 火球 / 1 源石星芒 / 2 冲击波环 / 3 起爆白闪 / 4 激光束（沿 +X）/ 5 月牙剑气（沿 +X）
//       6 火焰柱（自原点向 -Y 延伸，宽度恒定的龙卷：暗芯 + 双螺旋火带 + 上卷火舌 + 火星）
//       7 地火喷发（自地面裂口向 -Y 窜起的一簇火舌：猛窜到顶 → 撕成几条火舌 → 塌缩成余烬，地面留焦痕）
// =============================================================================
shader_type canvas_item;
render_mode blend_mix, unshaded;

uniform int mode = 0;
uniform float radius = 16.0;
uniform float progress = 0.0;
// 只让噪声按帧跳变，保留连续的半径、亮度与抬升。
uniform float detail_progress = 0.0;
uniform float grow = 0.25;
uniform sampler2D ramp : filter_nearest, repeat_disable;
uniform float noise_scale = 5.0;
uniform float noise_amount = 0.6;
uniform float noise_speed = 1.5;
uniform float rise = 0.25;
uniform int spikes = 4;
uniform float ring_width = 3.0;
uniform float arc_degrees = 110.0;
uniform float ring_power = 2.2;
uniform float height_px = 0.0;
uniform float cool_power = 1.4;
uniform float seed = 0.0;
uniform float length_px = 0.0;
uniform float clock = 0.0;

varying vec2 local_pos;

void vertex() {
	local_pos = VERTEX;
}

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

float value_noise(vec2 p) {
	vec2 cell = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	float a = hash(cell);
	float b = hash(cell + vec2(1.0, 0.0));
	float c = hash(cell + vec2(0.0, 1.0));
	float d = hash(cell + vec2(1.0, 1.0));
	return mix(mix(a, b, f.x), mix(c, d, f.x), f.y);
}

float fbm(vec2 p) {
	float total = 0.0;
	float amp = 0.5;
	for (int octave = 0; octave < 3; octave++) {
		total += amp * value_noise(p);
		p *= 2.03;
		amp *= 0.5;
	}
	return total / 0.875;
}

// 扩张曲线：起爆极快，随后减速（ease-out cubic）。
float expand(float t) {
	float g = clamp(t / max(grow, 0.001), 0.0, 1.0);
	return 1.0 - pow(1.0 - g, 3.0);
}

void fragment() {
	// 纹素中心坐标（相对特效原点，单位：世界像素）
	vec2 p = floor(local_pos) + 0.5;
	float t = clamp(progress, 0.0, 1.0);
	float heat = 0.0;
	if (mode == 0) {
		float r = max(radius * expand(t), 1.0);
		vec2 q = p + vec2(0.0, rise * radius * t);
		float n = fbm(q / max(noise_scale, 0.5) + vec2(seed, seed * 1.7) + vec2(0.0, detail_progress * noise_speed));
		heat = (1.0 - length(q) / r) * 1.35 + (n - 0.5) * noise_amount;
		heat *= pow(1.0 - t, cool_power);
		// 后段由噪声镂空，火团碎成烟块而不是整体缩小
		heat -= smoothstep(0.4, 1.0, t) * (1.0 - n) * 0.7;
	} else if (mode == 1) {
		// 星芒轴对齐（不随种子旋转），像素画里横竖斜线最干净
		float angle = atan(p.y, p.x);
		float star = pow(abs(cos(angle * float(spikes) * 0.5)), 5.0);
		float r = max(radius * (0.3 + 0.7 * star) * expand(t), 1.0);
		float flicker = value_noise(vec2(angle * 3.0, detail_progress * 9.0 + seed)) * 0.25;
		heat = ((1.0 - length(p) / r) * 1.25 + flicker) * pow(1.0 - t, cool_power);
		// 菱形实芯（L1 距离），源石结晶的硬朗轮廓
		float core_size = max(radius * 0.42 * (1.0 - t), 0.5);
		float core = 1.0 - (abs(p.x) * 1.15 + abs(p.y)) / core_size;
		heat = max(heat, core * 1.1);
	} else if (mode == 2) {
		float r = radius * (1.0 - pow(1.0 - t, ring_power));
		float w = max(ring_width * (1.0 - t * 0.6), 0.75);
		float around = atan(p.y, p.x) * max(radius, 4.0) * 0.25 / max(noise_scale, 0.5);
		float n = fbm(vec2(around + seed, detail_progress * noise_speed + seed));
		// 冷却按 cool_power 曲线：值越大环越晚变暗（台波需要扩到最后一刻仍清晰可读）
		heat = (1.0 - abs(length(p) - r) / w) * (1.0 - pow(t, cool_power) * 0.85) + (n - 0.5) * noise_amount;
	} else if (mode == 3) {
		float r = max(radius * (1.0 - t * 0.6), 0.5);
		heat = (1.0 - length(p) / r) * 2.2 * (1.0 - t);
	} else if (mode == 5) {
		float r = radius * expand(t);
		float angle = abs(atan(p.y, p.x));
		float along = 1.0 - angle / max(radians(arc_degrees) * 0.5, 0.01);
		if (along > 0.0) {
			// 刃中段最厚、两端收尖；外缘略亮，像向前推出的刀压
			float w = max(ring_width * pow(along, 0.7) * (1.0 - t * 0.5), 0.5);
			float n = fbm(vec2(angle * 5.0 + seed, detail_progress * noise_speed + seed));
			float edge = length(p) - r;
			heat = (1.0 - abs(edge) / w + clamp(edge / w, 0.0, 0.4)) * (1.0 - t * 0.75) + (n - 0.5) * noise_amount;
		}
	} else if (mode == 6) {
		// 柱体坐标：level 为离地高度（向上为正），x 为横向偏移
		float level = -p.y;
		float h = max(height_px, 1.0);
		float w = max(radius, 1.0);
		float drift = sin(level * 0.045 - clock * 3.0) * 2.0;
		float x = p.x - drift;
		float rise_t = clock * noise_speed;
		// 火舌：沿柱向上滚动的噪声决定轮廓起伏，顶端 12% 收拢成火冠
		float n = fbm(vec2(x / max(noise_scale, 0.5), (level - rise_t * 30.0) / (max(noise_scale, 0.5) * 1.6)) + vec2(seed));
		float crown = smoothstep(h, h * 0.86, level);
		float edge = w * (0.78 + 0.32 * n) * crown;
		float inside = 1.0 - abs(x) / max(edge, 0.5);
		if (level >= -2.0 && level <= h && inside > 0.0) {
			// 柱芯：与原手绘龙卷一致的近黑深红实芯，只有轻微明暗流动（不加亮条纹，
			// 否则整层 60% 不透明叠在黄沙上会发粉）
			heat = 0.21 + 0.09 * n;
			// 双螺旋火带：前侧饱和亮红、后侧暗红，带宽约 8px；前侧带的前缘一像素高光
			for (int strand = 0; strand < 2; strand++) {
				float turn = level * 0.11 - clock * 10.0 + float(strand) * 3.14159;
				float sx = w * 0.7 * sin(turn);
				float depth = cos(turn);
				float band = 1.0 - abs(x - sx) / 4.0;
				if (band > 0.0) {
					if (depth >= 0.0) {
						float flick = value_noise(vec2(level * 0.35 - clock * 14.0, float(strand) * 7.0 + seed));
						heat = max(heat, band > 0.8 && flick > 0.45 ? 0.76 : 0.6);
					} else {
						heat = max(heat, 0.36);
					}
				}
			}
			// 外缘一像素近黑描边，柱体轮廓在黄沙上清楚
			if (inside < 0.1) {
				heat = 0.1;
			}
		}
		// 火星：按格子随机分布、随时间上升，只出现在柱体附近
		vec2 cell = floor(vec2(p.x / 4.0, (level + clock * 40.0) / 7.0));
		float pick = hash(cell + vec2(seed * 3.1, 11.0));
		vec2 inner = fract(vec2(p.x / 4.0, (level + clock * 40.0) / 7.0));
		if (pick > 0.93 && abs(p.x) < w + 4.0 && level < h + 6.0 && level > 2.0 && inner.x < 0.3 && inner.y < 0.18) {
			heat = max(heat, 0.76);
		}
		// 地面红晕：椭圆，标出真实接触伤害圈
		float ground = 1.0 - length(vec2(p.x, p.y * 2.2)) / w;
		heat = max(heat, ground > 0.0 ? 0.2 + ground * 0.15 : 0.0);
		heat *= clamp(1.0 - pow(t, 6.0), 0.0, 1.0);
	} else if (mode == 7) {
		float level = -p.y;
		float w = max(radius, 1.0);
		float ns = max(noise_scale, 0.5);
		float ck = floor(clock * 15.0) / 15.0; // 火舌按 15fps 一拍二跳动
		// 火高：grow 段内 ease-out 猛窜到顶，后半段塌缩到 1/4
		float h = max(height_px * expand(t) * (1.0 - smoothstep(0.4, 1.0, t) * 0.75), 1.0);
		// 每一列有自己的火舌顶：细噪声快跳 + 粗噪声慢摆，中间高两边低，顶端参差成几条火舌
		float env = clamp(1.0 - pow(abs(p.x) / w, 2.0), 0.0, 1.0);
		float tn = value_noise(vec2(p.x / 2.5 + seed, ck * 7.0));
		float tn2 = value_noise(vec2(p.x / 6.0 + seed * 1.3, ck * 3.0));
		float top = h * env * (0.3 + 0.5 * tn + 0.35 * tn2);
		if (env > 0.0 && level >= -1.0 && level < top) {
			float lv = level / max(top, 1.0);
			float n = fbm(vec2(p.x / ns, (level - ck * noise_speed * 40.0) / (ns * 1.8)) + vec2(seed));
			float core = pow(1.0 - abs(p.x) / w, 2.0) * (1.0 - lv);
			heat = 0.3 + (1.0 - lv) * 0.3 + env * 0.15 + core * 0.3 + (n - 0.5) * noise_amount;
			// 一像素近黑外描边（火舌顶与两侧），和角色/瓦片的暗轮廓一致
			if (top - level < 1.5 || env < 0.14) {
				heat = 0.12;
			}
		}
		// 冷却：后段整体变暗并被噪声镂空成零散火团
		float m = fbm(p / ns + vec2(seed, ck * 2.0));
		heat *= 1.0 - pow(t, cool_power) * 0.45;
		heat -= smoothstep(0.55, 1.0, t) * (1.0 - m) * 0.7;
		// 地面焦痕：扁椭圆，中心裂口暗红、外圈近黑，标出真实伤害圈
		float ground = 1.0 - length(vec2(p.x, p.y * 2.4)) / w;
		if (ground > 0.0) {
			heat = max(heat, (0.15 + ground * 0.3 * (1.0 - t)) * clamp(1.0 - pow(t, 5.0), 0.0, 1.0));
		}
	} else {
		float along = p.x / max(length_px, 1.0);
		float n = fbm(vec2(p.x / max(noise_scale, 0.5) - clock * noise_speed, seed));
		float w = radius * (0.55 + 0.45 * n) * (1.0 - pow(t, 3.0));
		float taper = smoothstep(0.0, 0.05, along) * (1.0 - smoothstep(0.95, 1.0, along));
		heat = (1.0 - abs(p.y) / max(w * taper, 0.5)) * 1.3;
		if (along < 0.0 || along > 1.0) {
			heat = 0.0;
		}
	}
	COLOR = texture(ramp, vec2(clamp(heat, 0.0, 0.999), 0.5));
}
