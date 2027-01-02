// =============================================================================
// shop_furniture.gdshader — 商店家具按世界像素栅格重采样（现代军用补给风格）
// =============================================================================
// 载体：big_bob_merchant.gd 的 _draw()（draw_texture_rect 画三张 AtlasTexture 家具）。
// 商人普通贴图（big_bob.png）以完整原图为region，与家具共用像素化材质。
//
// 为什么不直接用内置 TEXTURE / UV（口径为实测，脚本见 _tools/tests/ui/test_shop_furniture_pixels.gd）：
//   Godot 4.7 的 canvas_item 里，画 AtlasTexture 时 UV 与 TEXTURE_PIXEL_SIZE 都在「整页」
//   空间 —— 实测左上角 UV = (region.x+0.5)/page.x、TEXTURE_PIXEL_SIZE = 1/page，不是
//   region 归一化；片元着色器又读不到 REGION_RECT（见 chapter4_actor.gdshader 注释）。
//   于是 clamp(UV, 0.0, 1.0) 这类写法对 AtlasTexture 是空操作，任何带偏移的采样
//   （描边核、足迹核、模糊）都可能越过 region 边界读到原图页上的邻区像素。
//   本着色器不依赖引擎的 UV 约定：把「原图页尺寸 + region + 绘制矩形」显式当 uniform
//   传进来，采样坐标全程在纹素空间算，并把每个采样点内缩半纹素夹在 region 内 ——
//   数学上不可能跨区；合成图谱（region 之外全洋红）实测 0 漏色。
//
// 像素化三步（全部在 GPU 上逐像素算，不生成替代位图、不改任何原始 PNG）：
//   1. 网格锚定世界坐标。商人、柜台和货架每格 1 世界单位，存钱罐每格 0.5。
//   2. 柜台与货架取格心最近邻，商人盔甲与罐身混入格内覆盖色，抑制碎高光。
//      alpha 则用整格足迹的 N×N 覆盖率（默认 4×4），轮廓不会抖成锯齿；覆盖率累积同时
//      按源 alpha 加权取色，格心若落在透明区就退回这个加权色 —— 透明像素常带渗色 RGB，
//      不加权平均会把轮廓拖亮或拖黑。
//   3. 收尾：硬边 alpha（step 到 0 / 1，没有半透明毛边）+ 有限色板吸附
//      （sqrt-luma 权重，与 pixel_fx_composite.gdshader 同一套权重；色板 28 色）。
//      色板取自 floor2/floor3 瓦片原色 + 家具自身的深灰/橄榄黄绿/冷蓝/暖白/医疗红/琥珀。
//
// uniform 由 big_bob_merchant.gd 按 visual_kind 设置；名字写错会静默失效，
// 因此 _tools/tests/ui/test_shop_furniture_pixels.gd 会读回 uniform 列表并做像素级比对。
// =============================================================================

shader_type canvas_item;
render_mode blend_mix;

// ---- 数据源（AtlasTexture 的显式映射，绕开引擎的 UV 约定）----
uniform sampler2D source_tex : filter_nearest, repeat_disable;
uniform vec2 atlas_size = vec2(1.0, 1.0);      // 原图页尺寸（纹素）
uniform vec4 region_uv = vec4(0.0, 0.0, 1.0, 1.0); // region 位置+大小（按原图页归一化）
uniform vec4 draw_rect = vec4(0.0, 0.0, 1.0, 1.0); // _draw() 里的本地绘制矩形

// ---- 像素化参数 ----
uniform float pixel_size = 1.0;      // 一个美术像素 = 多少世界单位（1.0 = 世界像素栅格）
uniform int sample_taps = 4;         // 每格足迹 N×N 个点计算覆盖率与加权色（最大 4）
uniform float alpha_cutoff = 0.5;    // 覆盖率阈值：>= 实心，< 全透明（硬边 alpha）
uniform bool armor = false; // 大鲍勃的重甲保留成片的亮暗面。
uniform bool bank_coin = false; // 只给罐顶的硬币上色，保留投币槽和外壳的钢色。
uniform bool field_ink = false; // 新事件图集在缩小时保留少量格内色彩，避免小灯和工具边缘断开。
uniform bool concealed_cloak = false; // 交换商：复用术士兜帽，深色布料与完全遮面的阴影。
uniform int palette_size = 28;       // 参与吸附的色板条目数（<= 28）

// 色板：深灰 → 暖白 → 橄榄黄绿 → 沙金 → 冷蓝 → 医疗红/琥珀。
// sqrt-luma 权重（0.547, 0.766, 0.338）下的最近色吸附，与特效层锁定色板同口径。
const vec3 PALETTE[28] = vec3[28](
	vec3(0.054902, 0.062745, 0.074510), // near-black outline / deep shadow (tiles_basic #212327 family) #0e1013
	vec3(0.105882, 0.121569, 0.137255), // charcoal shadow #1b1f23
	vec3(0.168627, 0.188235, 0.211765), // gunmetal body (counter cabinet #2b2c2c) #2b3036
	vec3(0.239216, 0.262745, 0.290196), // gunmetal mid (counter #353638 / shelf frame #45474c) #3d434a
	vec3(0.321569, 0.352941, 0.384314), // gunmetal light #525a62
	vec3(0.419608, 0.454902, 0.486275), // steel highlight (lungmen #63717a) #6b747c
	vec3(0.541176, 0.576471, 0.607843), // steel top light (lungmen #84939b) #8a939b
	vec3(0.654902, 0.611765, 0.545098), // concrete warm (floor2 tile #a3988c) #a79c8b
	vec3(0.764706, 0.733333, 0.666667), // concrete light #c3bbaa
	vec3(0.862745, 0.835294, 0.768627), // warm white crate (furniture cluster #d9d0b7) #dcd5c4
	vec3(0.941176, 0.921569, 0.866667), // warm white highlight (platform tile #f4ecc8) #f0ebdd
	vec3(0.164706, 0.184314, 0.086275), // olive shadow #2a2f16
	vec3(0.239216, 0.270588, 0.125490), // olive body (counter crate #3f3828) #3d4520
	vec3(0.325490, 0.368627, 0.160784), // olive mid #535e29
	vec3(0.427451, 0.478431, 0.200000), // olive light (shelf crate #484637) #6d7a33
	vec3(0.552941, 0.603922, 0.274510), // olive highlight #8d9a46
	vec3(0.615686, 0.513725, 0.286275), // sand dark (floor3 exact #9d8349) #9d8349
	vec3(0.741176, 0.654902, 0.400000), // sand (floor3 exact #bda766) #bda766
	vec3(0.847059, 0.764706, 0.486275), // sand light (floor3 exact #d8c37c) #d8c37c
	vec3(0.909804, 0.760784, 0.352941), // hazard gold (floor3 exact #e8c25a) #e8c25a
	vec3(0.200000, 0.270588, 0.309804), // cool blue shadow #33454f
	vec3(0.290196, 0.392157, 0.439216), // cool blue (lungmen #4a555b) #4a6470
	vec3(0.180392, 0.650980, 0.768627), // LED cyan (piggy screen #057a95 lifted) #2ea6c4
	vec3(0.560784, 0.847059, 0.917647), // LED cyan highlight #8fd8ea
	vec3(0.560784, 0.164706, 0.133333), // medical red dark (shelf #830d0d) #8f2a22
	vec3(0.784314, 0.270588, 0.227451), // medical red (counter cross #a34422) #c8453a
	vec3(0.941176, 0.650980, 0.235294), // amber LED strip / hazard light #f0a63c
	vec3(0.372549, 0.352941, 0.321569) // warm dark gray-brown (floor2 #635c52) #5f5a52
);

varying vec2 v_local;     // CanvasItem 本地坐标（与 draw_rect 同一空间）
varying vec2 v_world;     // 世界（画布全局）坐标，像素栅格以它为锚
varying vec4 v_modulate;  // 节点调制色（顶点色），用于保留 modulate 着色

// 顶点阶段记录本地坐标、世界坐标与调制色。
void vertex() {
	v_local = VERTEX;
	v_world = (MODEL_MATRIX * vec4(VERTEX, 0.0, 1.0)).xy;
	v_modulate = COLOR;
}

// 最近色吸附：返回色板里与 rgb 加权距离最小的一色（并列取靠前条目）。
vec3 snap_to_palette(vec3 rgb) {
	vec3 best = rgb;
	float best_distance = 1e9;
	int limit = min(max(palette_size, 1), 28);
	for (int i = 0; i < 28; i++) {
		if (i >= limit) {
			break;
		}
		vec3 candidate = PALETTE[i];
		vec3 delta = (candidate - rgb) * vec3(0.547, 0.766, 0.338);
		float distance_sq = dot(delta, delta);
		if (distance_sq < best_distance) {
			best_distance = distance_sq;
			best = candidate;
		}
	}
	return best;
}

// 逐像素：世界像素格 → 原图纹素足迹 → N×N nearest 采样 → 硬边 alpha → 色板吸附。
void fragment() {
	float grid = max(pixel_size, 0.05);
	// 世界锚定的方格中心，再写回本地空间（平移/旋转/等比缩放下精确）
	vec2 cell_world = (floor(v_world / grid) + 0.5) * grid;
	vec2 cell_local = v_local + (cell_world - v_world);

	vec2 region_min = region_uv.xy * atlas_size;
	vec2 region_span = max(region_uv.zw * atlas_size, vec2(1.0));
	vec2 rect_span = max(abs(draw_rect.zw), vec2(0.001));
	// 格心映射到原图页纹素坐标
	vec2 cell_texel = region_min + (cell_local - draw_rect.xy) / rect_span * region_span;
	vec2 footprint = grid * region_span / rect_span; // 一格覆盖的源图纹素

	int taps = min(max(sample_taps, 1), 4);
	float tap_count = float(taps * taps);
	vec2 tap_step = footprint / float(taps);
	// 颜色锚点：格心的单点最近邻（内缩半纹素，保证落在 region 内）
	vec2 center_texel = clamp(cell_texel, region_min + 0.5, region_min + region_span - 0.5);
	// 缩小后的格心恰好落在整数纹素时，避免归一化往返让同一列左右跳动。
	vec4 center_sample = texelFetch(source_tex, ivec2(center_texel + 0.0005), 0);
	vec4 accum = vec4(0.0);
	for (int i = 0; i < 16; i++) {
		if (i >= taps * taps) {
			break;
		}
		vec2 offset = vec2(float(i % taps), float(i / taps)) + 0.5 - float(taps) * 0.5;
		// 内缩半纹素：nearest 取到的纹素一定落在 region 内，绝不读邻区
		vec2 sample_texel = clamp(cell_texel + offset * tap_step,
			region_min + 0.5, region_min + region_span - 0.5);
		vec4 sample_color = texelFetch(source_tex, ivec2(sample_texel + 0.0005), 0);
		accum.rgb += sample_color.rgb * sample_color.a;
		accum.a += sample_color.a;
	}
	vec4 average = vec4(accum.rgb / max(accum.a, 0.0001), accum.a / tap_count);
	// 格心是实心就用它的原色（保留暗描边与高光）；格心落在透明渗色区则退回足迹加权色
	vec3 rgb = average.rgb;
	if (center_sample.a >= alpha_cutoff) {
		rgb = center_sample.rgb;
	}

	// 硬边 alpha：覆盖率过阈值 = 1，否则 = 0（modulate 的 alpha 同样量化，保持 0/1）
	float visible = step(alpha_cutoff, average.a) * step(0.5, v_modulate.a);
	if (concealed_cloak) {
		// 原帧的杖饰与右侧角不属于商人，裁掉它们，只保留已有兜帽与披风。
		float hood_edge = clamp(80.0 + (center_texel.y - 44.0) * 0.32, 80.0, 85.0);
		if ((center_texel.x < 52.0 && center_texel.y < 101.0) || (center_texel.x > hood_edge && center_texel.y < 62.0)) {
			visible = 0.0;
		}
		float shade = dot(rgb, vec3(0.299, 0.587, 0.114));
		rgb = shade > 0.48 ? PALETTE[4] : (shade > 0.25 ? PALETTE[3] : (shade > 0.12 ? PALETTE[2] : PALETTE[1]));
		// 左侧营灯照亮兜帽和衣褶，脸部仍完全遮住。
		if (center_texel.x < 67.0 && shade > 0.32) {
			rgb = shade > 0.55 ? PALETTE[17] : PALETTE[7];
		}
		// 顺着原兜帽斜向椭圆开口遮脸，保留完整右帽缘和布褶。
		vec2 hood = center_texel - vec2(73.0, 60.0);
		hood.x -= hood.y * 0.13;
		float opening = length(hood / vec2(7.0, 10.5));
		if (opening < 1.0) {
			rgb = opening > 0.78 ? PALETTE[1] : PALETTE[0];
		}
	}
	if (visible > 0.5) {
		if (field_ink) {
			vec3 ink = mix(rgb, average.rgb, 0.38);
			rgb = mix(snap_to_palette(ink), ink, 0.44);
		} else {
			// 压低盔甲上的单点反光，保留格心少量描线后再吸回同一套色板。
			if (armor) {
				rgb = mix(rgb, average.rgb, 0.65);
			} else if (grid < 1.0 && !concealed_cloak) {
				rgb = mix(rgb, average.rgb, 0.38);
			}
			if (bank_coin) {
				// 坐标相对存钱罐裁区。币缘下沿与投币口平行，深色轮廓不染色。
				vec2 coin = center_texel - region_min - vec2(375.0, 0.0);
				if (coin.x > 0.0 && coin.x < 193.0 && coin.y < 115.0 + coin.x * 0.31 && rgb.g > 0.30) {
					rgb = vec3(rgb.g * 1.45, rgb.g * 1.12, rgb.g * 0.36);
				}
			}
			rgb = snap_to_palette(rgb);
		}
	} else {
		rgb = vec3(0.0);
	}
	COLOR = vec4(rgb * v_modulate.rgb, visible);
}
