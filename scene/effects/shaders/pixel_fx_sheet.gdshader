// 共享特效按世界像素取样。爆口和晶体直接显示当格原画，气浪与剑气另有移动前缘。
shader_type canvas_item;
render_mode blend_mix, unshaded;

uniform sampler2D sheet : filter_nearest, repeat_disable;
uniform sampler2D ramp : filter_nearest, repeat_disable;
uniform vec2 cell = vec2(0.0);
uniform int mode = 0;
uniform float radius = 16.0;
uniform float progress = 0.0;
uniform float detail_progress = 0.0;
uniform float grow = 0.25;
uniform float rise = 0.25;
uniform float ring_power = 2.2;
uniform float arc_degrees = 110.0;

varying vec2 local_pos;

void vertex() {
	local_pos = VERTEX;
}

void fragment() {
	vec2 p = floor(local_pos) + 0.5;
	float t = clamp(progress, 0.0, 1.0);
	float r = max(radius, 1.0);
	vec2 pose = cell;
	vec2 size = vec2(80.0);
	// 烟团的大小变化画在帧内。抬升跟随原时钟，第一拍的爆口与伤害同时出现。
	vec2 uv = (p + vec2(0.0, floor(rise * r * t + 0.5))) / (2.0 * r) + 0.5;
	if (mode == 1) {
		// 基准半径 13 时一格 20×20，根部位于 (10,15)。
		uv = p / (r * (20.0 / 13.0)) + vec2(0.5, 0.75);
	} else if (mode == 2) {
		float front = max(1.0, r * (1.0 - pow(1.0 - t, ring_power)));
		uv = p / (2.0 * front) + 0.5;
	} else if (mode == 5) {
		// 蓝色剑气仍用原预设的双层时钟和蓝白色阶。
		size = vec2(64.0, 128.0);
		float last = arc_degrees > 110.0 ? 6.0 : 4.0;
		float phase = min(floor(detail_progress * 12.0) + 1.0, last);
		pose = vec2(t > 0.77 ? 7.0 : phase, 3.0);
		float reach = max(1.0, r * (1.0 - pow(1.0 - min(t / max(grow, 0.001), 1.0), 3.0)));
		uv = p / vec2(reach, 2.0 * reach) + vec2(0.0, 0.5);
	}
	if (any(lessThan(uv, vec2(0.0))) || any(greaterThanEqual(uv, vec2(1.0)))) {
		discard;
	}
	vec4 ink = texture(sheet, (pose + uv) * size / vec2(textureSize(sheet, 0)));
	if (mode == 1) {
		// 碎晶的深蓝侧面透出受击者轮廓，白色断面留到末拍。
		ink.a *= 0.58 + 0.18 * step(0.35, ink.g) + 0.24 * step(0.87, ink.g);
	} else if (mode == 5) {
		ink.rgb = texture(ramp, vec2(ink.g, 0.5)).rgb;
	}
	ink.a *= 1.0 - smoothstep(mode == 5 ? 0.68 : 0.80, 1.0, t);
	COLOR = ink;
}
