// 每个地面格的 RGBA 存放翻转方向、四邻投影、明度变化、是否为地面。
shader_type canvas_item;

uniform sampler2D cell_mask : filter_nearest, repeat_disable;
uniform vec2 origin;
uniform bool lit = false;
uniform vec2 lamp;
varying vec2 world;
varying vec4 tint;

void vertex() {
	world = (MODEL_MATRIX * vec4(VERTEX, 0.0, 1.0)).xy;
	tint = COLOR;
}

// 墙格复用 RG 存放立面类型和外露边。北、西受光，南面保留一条压在亮沿下的阴影。
vec3 parapet(vec3 base, vec2 p, int edges, bool masonry, float seed) {
	bool left = (edges & 2) != 0;
	bool right = (edges & 8) != 0;
	if (masonry && p.x >= 2.0 && p.x <= 13.0 && p.y >= 2.0 && p.y <= 9.0) {
		if (p.y == 2.0 || p.x == 2.0) base *= 1.10;
		else if (p.x == 13.0) base *= 0.88;
		if (seed < 0.25 && p.y == 3.0 && p.x > 8.0 && p.x <= 11.0) base *= 0.82;
	}
	if ((edges & 1) != 0) {
		if (p.y == 0.0) base *= 0.53;
		if (p.y == 1.0) base = mix(base, vec3(1.0, 0.94, 0.82), 0.34);
	}
	if ((edges & 4) != 0) {
		if (masonry && p.y >= 10.0) {
			// 砌块保留各自色调与接缝。露出的厚度向下渐暗。
			if (p.y == 10.0) base = mix(base, vec3(1.0, 0.94, 0.83), 0.23);
			if (p.y == 11.0) base *= 0.52;
			if (p.y >= 12.0) {
				float joint = p.x == 0.0 ? 0.60 : (p.x == 1.0 ? 1.18 : 1.0);
				base *= vec3(0.70, 0.72, 0.76) * joint;
			}
		} else if (!masonry && p.y >= 11.0) {
			base *= p.y == 11.0 ? 1.13 : 0.79;
		}
		if (p.y == 15.0) base *= 0.48;
	}
	if (left && p.x == 1.0) base = mix(base, vec3(1.0, 0.96, 0.86), 0.22);
	if (right && p.x >= 13.0) base *= 0.75;
	if ((left && p.x == 0.0) || (right && p.x == 15.0)) base *= 0.53;
	return base * (0.95 + seed * 0.09);
}

// 少量成组的亮暗像素，硬地是斜向刮擦，沙面是较长的风纹。
float scuff(vec2 p, float seed, bool sand) {
	vec2 start = vec2(2.0 + floor(fract(seed * 21.0) * 5.0), 5.0 + floor(fract(seed * 47.0) * 7.0));
	vec2 d = p - start;
	float slope = sand ? 0.25 : (seed < 0.06 ? -0.6 : (seed < 0.12 ? 0.16 : 0.65));
	float v = d.y + floor(d.x * slope);
	float span = sand ? 8.0 : 3.0 + floor(fract(seed * 65.0) * 4.0);
	if (d.x < 0.0 || d.x > span) return 0.0;
	if (v == 0.0) return sand ? -0.068 : -0.13;
	if (v == 1.0 && d.x < span - 1.0) return 0.084;
	if (seed > 0.08 && v == 3.0 && d.x >= 2.0 && d.x <= 4.0) return -0.095;
	return 0.0;
}

void fragment() {
	vec2 pixel = floor(world - origin);
	vec2 local = mod(pixel, 16.0);
	ivec2 at = ivec2(floor(pixel / 16.0));
	vec4 cell = vec4(0.0);
	if (all(greaterThanEqual(at, ivec2(0))) && all(lessThan(at, textureSize(cell_mask, 0)))) {
		cell = texelFetch(cell_mask, at, 0);
	}
	int edges = int(round(cell.g * 255.0));
	if (cell.a < 0.5 && cell.r > 0.0) {
		COLOR.rgb = parapet(COLOR.rgb, local, edges, cell.r < 1.5 / 255.0, cell.b);
	} else if (cell.a > 0.5) {
		// 只在本砖内部取样，保留外圈一像素的砖缝。
		int flip = int(round(cell.r * 255.0));
		if ((flip & 15) != 0 && min(local.x, local.y) > 0.0 && max(local.x, local.y) < 15.0) {
			vec2 axes = vec2(float(flip & 1), float((flip >> 1) & 1));
			vec2 sample_at = local + axes * (15.0 - 2.0 * local);
			if ((flip & 4) != 0) {
				sample_at = sample_at.yx;
			}
			COLOR = tint * texture(TEXTURE, UV + (sample_at - local) * TEXTURE_PIXEL_SIZE);
			if ((flip & 8) != 0) {
				// 两张裂纹砖的 (3,7) 都是原生底色，按格弱化裂纹，保留不同长度的断面。
				vec3 base = tint.rgb * texture(TEXTURE, UV + (vec2(3.0, 7.0) - local) * TEXTURE_PIXEL_SIZE).rgb;
				float fade = smoothstep(0.19, 0.94, fract(cell.b * 5.0) + (sample_at.y - 7.0) * 0.042);
				COLOR.rgb = mix(COLOR.rgb, base, fade * 0.94);
			}
		}
		// 大片斑驳跨过砖缝，细碎磨损锁在世界像素上。
		vec2 patch = floor((pixel + vec2(pixel.y * 0.54, pixel.x * 0.09)) * vec2(0.114, 0.32));
		float grit = fract(dot(fract(patch * vec2(0.137, 0.279)), patch.yx + 2.31));
		COLOR.rgb *= 0.921 + 0.102 * cell.b + 0.056 * grit;
		if ((flip & 48) != 0 && cell.b < 0.19) {
			COLOR.rgb *= 1.0 + scuff(local, cell.b, (flip & 32) != 0);
		}
		if (lit) {
			vec2 d = (floor(world) - lamp) / vec2(83.0, 48.0);
			float pool = floor(max(0.0, 1.0 - dot(d, d)) * 9.0) / 9.0;
			COLOR.rgb += vec3(1.0, 0.68, 0.30) * pool * pool * (0.144 + 0.023 * sin(TIME * 1.57));
		}
		// 接触边一像素最深，向南、东分级衰减，内角取较深的一侧。
		float shade = 0.0;
		if ((edges & 1) != 0) {
			shade = local.y < 1.0 ? 0.39 : (local.y < 3.0 ? 0.24 : (local.y < 5.0 ? 0.12 : 0.0));
		}
		if ((edges & 2) != 0) {
			shade = max(shade, local.x < 1.0 ? 0.27 : (local.x < 3.0 ? 0.13 : 0.0));
		}
		if (((edges & 4) != 0 && local.y == 15.0) || ((edges & 8) != 0 && local.x == 15.0)) {
			shade = max(shade, 0.20);
		}
		COLOR.rgb *= 1.0 - vec3(1.0, 0.94, 0.83) * shade;
	}
}
