shader_type canvas_item;

// =============================================================================
// chapter4_actor.gdshader — 第四章专属受击闪烁 + 精英描边脉冲
// =============================================================================
// 只由 Chapter4Actor 引用，保留 Enemy 所用的全部 uniform。
// fragment COLOR 已含默认纹理采样，再乘纹理会使深色角色变成黑影。
// 在 vertex 保存未乘纹理的节点调制色，使每个像素只采样纹理一次。
//
// 为什么合并而不是叠第二层材质：AnimatedSprite2D 只有一个 material，加第二层
// 就得再建一个子节点并每帧同步 sprite_frames/animation/frame/flip_h —— 20+ 敌人
// 时是纯负债。合并后精英仍是 1 个 draw call。
//
// 闪烁放在最后一步，因此描边会跟着一起闪（正是想要的整体一闪）。
// =============================================================================

// W待机衣发局部摆动：默认关闭，只采样128px帧内的衣角与发丝。
uniform bool idle_sway_enabled = false;
uniform float idle_sway_phase = 0.0;

// ===== 原有：受击 / 无敌闪烁 =====
uniform bool blink_enabled = false;
// 负数保留非敌人材质的无敌闪烁；受击时只提亮，避免轮廓丢失。
uniform float hit_strength = -1.0;
uniform bool bright_hit = false;
uniform float blink_speed : hint_range(1.0, 30.0) = 12.0;
uniform float hidden_radio : hint_range(0.0, 1.0) = 0.5;

// ===== 新增：精英描边（默认关）=====
uniform bool outline_enabled = false;
uniform vec4 outline_color : source_color = vec4(1.0, 0.25, 0.15, 1.0);
uniform float outline_alpha : hint_range(0.0, 1.0) = 1.0;
uniform float outline_width : hint_range(1.0, 3.0, 1.0) = 1.0; // 单位：源纹理像素
uniform bool outline_diagonal = true;                          // 8 向 / 4 向

// ===== 新增：精英脉冲（只调制描边，不碰本体 alpha）=====
uniform bool pulse_enabled = false;
uniform float pulse_speed : hint_range(0.0, 6.0) = 1.6;
uniform float pulse_min : hint_range(0.0, 1.0) = 0.35;
uniform float pulse_max : hint_range(0.0, 1.0) = 1.0;

// 采样邻居 alpha。两个坑都在本机实测过：
//   1. Godot 4.7 的 canvas_item 片元着色器没有 REGION_RECT 内置量
//   2. TEXTURE / UV / TIME 这类内置量只在 fragment() 里可见，**不能**写进自定义函数
// 所以用宏展开而不是函数，并把 UV 夹到 [0,1]。代价是帧边缘 1px 可能读到相邻帧
// 像素；敌人帧四周留白 ≥1px，最坏情况只是轮廓少一格，不会串色。
#define SAMPLE_ALPHA(sample_uv) texture(TEXTURE, clamp((sample_uv), vec2(0.0), vec2(1.0))).a

// Vertex COLOR contains node modulation before Godot applies the texture sample.
varying vec4 actor_modulate;
void vertex() {
	actor_modulate = COLOR;
}

void fragment() {
	vec2 sample_uv = UV;
	if (idle_sway_enabled) {
		vec2 local_px = mod(floor(UV / TEXTURE_PIXEL_SIZE), vec2(128.0));
		// 头部侧边发丝与衣角，各偏移一个源像素；脸、躯干中央和脚部固定。
		float edge = step(7.0, abs(local_px.x - 64.0));
		float hair = step(33.0, local_px.y) * (1.0 - step(59.0, local_px.y));
		float coat = step(65.0, local_px.y) * (1.0 - step(84.0, local_px.y));
		float phase = idle_sway_phase + coat * 1.5707963;
		float shift = round(sin(phase)) * edge * max(hair, coat);
		sample_uv.x += shift * TEXTURE_PIXEL_SIZE.x;
	}
	vec4 tex = texture(TEXTURE, sample_uv);
	vec4 color = tex * actor_modulate;

	// ---------- 精英描边：alpha 四/八方向偏移采样取最大 ----------
	if (outline_enabled) {
		vec2 o = TEXTURE_PIXEL_SIZE * max(outline_width, 1.0);
		float n = 0.0;
		n = max(n, SAMPLE_ALPHA(UV + vec2(o.x, 0.0)));
		n = max(n, SAMPLE_ALPHA(UV + vec2(-o.x, 0.0)));
		n = max(n, SAMPLE_ALPHA(UV + vec2(0.0, o.y)));
		n = max(n, SAMPLE_ALPHA(UV + vec2(0.0, -o.y)));
		if (outline_diagonal) {
			n = max(n, SAMPLE_ALPHA(UV + vec2(o.x, o.y)));
			n = max(n, SAMPLE_ALPHA(UV + vec2(-o.x, o.y)));
			n = max(n, SAMPLE_ALPHA(UV + vec2(o.x, -o.y)));
			n = max(n, SAMPLE_ALPHA(UV + vec2(-o.x, -o.y)));
		}
		// 只在"邻居有实体、自己透明"处画；用 tex.a（未乘 COLOR）算掩码
		float mask = clamp(n - tex.a, 0.0, 1.0);
		float a = mask * outline_color.a * outline_alpha;
		if (pulse_enabled) {
			float breathe = 0.5 + 0.5 * sin(TIME * pulse_speed * 6.2831853);
			a = a * mix(pulse_min, pulse_max, breathe);
		}
		color.rgb = mix(color.rgb, outline_color.rgb, a);
		color.a = max(color.a, a * actor_modulate.a);
	}

	// ---------- 原有闪烁：放最后 → 描边一起闪 ----------
	if (blink_enabled && hit_strength >= 0.0) {
		color.rgb = mix(color.rgb, vec3(1.0, 0.94, 0.83), hit_strength * 0.78);
	} else if (blink_enabled && color.a > 0.0) {
		float blink_phase = fract(TIME * blink_speed);
		if (bright_hit) {
			color.rgb = mix(color.rgb, vec3(1.0, 0.9, 0.72), 0.58 + 0.36 * blink_phase);
		} else if (blink_phase < hidden_radio) {
			color.a = 0.0;
		}
	}

	COLOR = color;
}
