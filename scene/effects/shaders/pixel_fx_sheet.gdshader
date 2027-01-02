// 通用预设的逐帧画稿。形状在世界像素中心取样，原时钟负责抬升、扩散和消散。
shader_type canvas_item;
render_mode blend_mix, unshaded;

uniform sampler2D sheet : filter_nearest, repeat_disable;
uniform sampler2D ramp : filter_nearest, repeat_disable;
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
	float r = max(1.0, radius * (1.0 - pow(1.0 - min(t / max(grow, 0.001), 1.0), 3.0)));
	// 爆心先亮一帧再破开，不能等到冲击波走远才出现主火团。
	float pose = min(floor(detail_progress * 5.0), 3.0);
	if (mode == 0 && detail_progress > 0.0) {
		pose = detail_progress < 0.36 ? 1.0 : (detail_progress < 0.62 ? 2.0 : 3.0);
	}
	vec2 grid = vec2(4.0, 3.0);
	vec2 cell = vec2(pose, 2.0);
	vec2 uv = (p + vec2(0.0, rise * radius * t)) / (2.0 * r) + 0.5;
	if (mode == 1) {
		// 碎晶从受击点向来弹方向溅开，原点在结晶根部。
		cell.y = 1.0;
		uv = p / (1.45 * r) + vec2(0.5, 0.8);
	} else if (mode == 2) {
		cell.y = 0.0;
		float front = max(1.0, radius * (1.0 - pow(1.0 - t, ring_power)));
		uv = p / (2.0 * front) + 0.5;
	} else if (mode == 5) {
		// 剑气读取冷钢行的明度，再查原预设的蓝白色阶。
		grid = vec2(8.0, 6.0);
		float last = arc_degrees > 110.0 ? 6.0 : 4.0;
		cell = vec2(t > 0.77 ? 7.0 : min(floor(detail_progress * 12.0) + 1.0, last), 3.0);
		uv = p / vec2(r, 2.0 * r) + vec2(0.0, 0.5);
	}
	if (any(lessThan(uv, vec2(0.0))) || any(greaterThanEqual(uv, vec2(1.0)))) {
		discard;
	}
	vec4 ink = texture(sheet, (cell + uv) / grid);
	if (mode == 5 || mode == 2) {
		ink.rgb = texture(ramp, vec2(ink.g, 0.5)).rgb;
	}
	ink.a *= 1.0 - smoothstep(0.68, 1.0, t);
	COLOR = ink;
}
