shader_type canvas_item;

// =============================================================================
// exit_beacon.gdshader — 出口信标（弱引导，替代文字强引导）
// =============================================================================
// 载体：level_gate.gd 里一个以出口为中心的正方形 Polygon2D（UV 显式设为 0..1）。
// 内容全部程序化：阶梯式呼吸光晕 + 三圈错相位扩散能量环。
//
// 像素风要点：光晕用 4 级阶梯色带而不是平滑渐变，避免 1.5 倍非整数缩放下糊成
// 一团；全部用 UV（美术空间）而不是 FRAGCOORD（视口空间），图案才不会随相机游动。
// 零 Tween：动效全由 TIME 驱动，从设计上消除"循环 Tween 目标被释放"的死循环坑。
// =============================================================================

uniform vec4 beacon_color : source_color = vec4(0.35, 1.0, 0.85, 1.0);
uniform float beacon_radius : hint_range(8.0, 128.0) = 20.0;
uniform float beacon_strength : hint_range(0.0, 1.0) = 0.85;
uniform float pulse_period : hint_range(0.4, 6.0) = 1.6;
uniform float ring_count : hint_range(0.0, 3.0, 1.0) = 1.0;
uniform float ring_thickness : hint_range(1.0, 6.0) = 2.0;
uniform float glow_steps : hint_range(1.0, 8.0, 1.0) = 4.0;
// 中心留空半径（px）：站在出口上的玩家不会被光斑糊住（着色器注释必须用 //，不能用 ##）
uniform float hollow_radius : hint_range(0.0, 32.0) = 8.0;

void fragment() {
	vec2 centered = UV - vec2(0.5);
	float dist = length(centered) * 2.0;   // 0 = 中心，1 = 贴片边缘
	float radius_px = dist * beacon_radius;

	// 阶梯式呼吸光晕（像素风格：离散色带，不做大面积线性柔光）
	float glow = clamp(1.0 - dist, 0.0, 1.0);
	float stepped = floor(glow * glow_steps + 0.5) / glow_steps;
	float breath = 0.5 + 0.5 * sin(TIME * 6.2831853 / pulse_period);
	float alpha = stepped * stepped * beacon_strength * (0.7 + 0.3 * breath);

	// 中心留空：紧贴出口的玩家不会被糊住（硬边，避免 1.5 倍缩放下出现半透明毛边）
	alpha *= step(hollow_radius, radius_px);

	// 三圈错相位向外扩散的能量环（固定 3 次循环，用 step 掩码控制启用数量）
	for (int i = 0; i < 3; i++) {
		float enabled = step(float(i) + 0.5, ring_count);
		float phase = fract(TIME / pulse_period + float(i) / 3.0);
		float ring_radius = phase * beacon_radius;
		float ring_alpha = (1.0 - phase) * 0.55 * enabled;
		if (abs(radius_px - ring_radius) < ring_thickness) {
			alpha = max(alpha, ring_alpha);
		}
	}

	// 贴片之外不画任何东西
	alpha *= step(dist, 1.0);
	COLOR = vec4(beacon_color.rgb, alpha * beacon_color.a);
}
