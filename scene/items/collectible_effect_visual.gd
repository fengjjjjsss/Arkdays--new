## =============================================================================
## collectible_effect_visual.gd — C034–C036 Boss 藏品的程序化像素视觉
## =============================================================================
## 纯视觉：只读取宿主（scene/items/collectible_effect.gd）的 kind / left / launched / settled，
## 从不写回任何字段，不碰伤害、状态、声音或时间缩放，也不消耗全局随机数（用私有 RNG）。
## 用法一（常驻）：作为效果节点的子节点加入，_ready 时自动把父节点当作 host，
##   按 kind 绘制燃烧火舌与余烬 / 小榴弹与预警圈 / 紫黑魔剑与追击尾迹。
## 用法二（一次性）：CollectibleEffectVisual.spawn_burst(parent, 世界坐标, "burn"/"mine"/"sword", 半径)，
##   用于爆炸、命中、燃烧传播，播完自动释放；radius 只决定画多大，不参与任何判定。
## 全部用 draw_rect / draw_line 的整数像素绘制，没有贴图或新资源；计时走 _process，随暂停停止。
## =============================================================================
class_name CollectibleEffectVisual
extends Node2D

## ===== 调色板 =====
const FIRE_DARK: Color = Color(0.55, 0.08, 0.04) ## 余烬末端暗红。
const FIRE_RED: Color = Color(0.93, 0.25, 0.08) ## 火舌外焰。
const FIRE_ORANGE: Color = Color(1.0, 0.55, 0.12) ## 火舌中焰。
const FIRE_YELLOW: Color = Color(1.0, 0.88, 0.35) ## 火舌根部热芯。
const FIRE_WHITE: Color = Color(1.0, 0.97, 0.82) ## 爆闪与引信火花。
const MINE_OUTLINE: Color = Color(0.1, 0.08, 0.07) ## 榴弹描边。
const MINE_BODY: Color = Color(0.42, 0.36, 0.2) ## 榴弹弹体军绿。
const MINE_BAND: Color = Color(0.62, 0.27, 0.12) ## 榴弹警示箍。
const MINE_SHINE: Color = Color(0.78, 0.72, 0.5) ## 弹体高光。
const MINE_CAP: Color = Color(0.3, 0.3, 0.3) ## 引信帽。
const WARN_RED: Color = Color(1.0, 0.27, 0.15) ## 地面预警圈。
const SMOKE: Color = Color(0.22, 0.2, 0.2) ## 爆炸烟团。
const SWORD_CORE: Color = Color(0.07, 0.02, 0.1) ## 魔剑剑脊近黑。
const SWORD_EDGE: Color = Color(0.56, 0.24, 0.86) ## 魔剑紫色刃口。
const SWORD_GLOW: Color = Color(0.78, 0.45, 1.0) ## 魔剑辉光与符文。
const SWORD_TIP: Color = Color(0.96, 0.82, 1.0) ## 剑尖亮点。
const SWORD_GUARD: Color = Color(0.3, 0.12, 0.42) ## 护手。
const SWORD_GRIP: Color = Color(0.14, 0.07, 0.18) ## 剑柄。

## ===== 节奏与上限 =====
const FLICKER_FPS: float = 12.0 ## 火舌与闪烁按 12fps 步进，保持像素动画手感。
const EMBER_RATE: float = 14.0 ## 每秒生成的余烬数（随剩余时间减弱）。
const EMBER_CAP: int = 24 ## 单个燃烧同时存在的余烬上限。
const TRAIL_CAP: int = 10 ## 魔剑追击尾迹保留的历史点数。
const HOVER_POINT: Vector2 = Vector2(-14.0, 20.0) ## 悬浮时剑尖指向目标（宿主位于目标 +(14,-20)）。
const RADIUS_MIN: float = 6.0 ## 一次性特效与预警圈的最小视觉半径。
const RADIUS_MAX: float = 128.0 ## 最大视觉半径，防止异常参数铺满屏幕。
const BURST_LIFE: Dictionary = {"burn": 0.45, "mine": 0.6, "sword": 0.36} ## 一次性特效时长。
const FLAME_COLUMNS: Array = [-7, -3, 1, 5] ## 火舌列的横向位置（留 1px 缝，不整片遮敌）。
const FLAME_HEIGHTS: Array = [5, 9, 11, 7] ## 火舌列的基础高度。
const FLAME_ROOTS: Array = [1, -2, 0, -3] ## 火舌根部的纵向错位，四列不齐平。
const FLAME_ALPHA: float = 0.55 ## 燃烧火舌与余烬的整体透明系数，透出敌人本体。
const GRENADE_ROWS: Array = [
	"...##...",
	"..#cc#..",
	".##bb##.",
	"#bsbbbb#",
	"#rrrrrr#",
	"#bsbbbb#",
	"#bbbbbb#",
	".#bbbb#.",
	"..####..",
] ## 8×9 小榴弹像素图：# 描边、c 引信帽、b 弹体、s 高光、r 警示箍。

var host: Node2D = null ## 被表现的效果节点；只读。
var kind_hint: String = "burn" ## 无宿主（预览）时使用的种类。
var warn_radius: float = 40.0 ## 地雷预警圈视觉半径，集成方可设为实际爆炸半径；不参与判定。
var burst_kind: String = "" ## 非空表示一次性爆发特效。
var burst_radius: float = 32.0 ## 一次性特效的视觉半径。
var burst_life: float = 0.45 ## 一次性特效总时长。
var age: float = 0.0 ## 本节点自身累计时间（随暂停停止）。
var fuse_total: float = 0.0 ## 观测到的最大引信时长，用来算倒计时进度。
var heading: Vector2 = HOVER_POINT.normalized() ## 魔剑剑尖朝向。
var embers: Array[Dictionary] = [] ## 燃烧余烬：世界坐标 p、速度 v、已活 t、寿命 life。
var trail: Array[Vector2] = [] ## 魔剑追击尾迹的世界坐标。
var shards: Array[Dictionary] = [] ## 一次性特效碎片：局部坐标 p、速度 v、颜色 c。
var ember_budget: float = 0.0 ## 余烬生成的小数累积。
var last_global: Vector2 = Vector2.ZERO ## 上一帧世界坐标，用于推算魔剑运动方向。
var rng: RandomNumberGenerator = RandomNumberGenerator.new() ## 私有随机源，不扰动全局 randf。

## 一次性特效：在 parent 下生成，world_position 为世界坐标，播完自动释放；radius 只影响画面。
static func spawn_burst(parent: Node, world_position: Vector2, kind: String, radius: float = 32.0) -> void:
	if parent == null or not is_instance_valid(parent) or parent.is_queued_for_deletion():
		return
	var burst: CollectibleEffectVisual = CollectibleEffectVisual.new()
	burst.burst_kind = kind if BURST_LIFE.has(kind) else "burn"
	burst.burst_radius = radius
	burst.z_index = 8
	parent.add_child(burst)
	if parent is CanvasItem and parent.is_inside_tree():
		burst.global_position = world_position
	else:
		burst.position = world_position

## 绑定宿主或初始化一次性特效；私有随机源按实例种子化。
func _ready() -> void:
	rng.seed = hash(get_instance_id())
	if not burst_kind.is_empty():
		host = null
		_setup_burst()
	elif host == null:
		host = get_parent() as Node2D
	last_global = global_position
	queue_redraw()

## 自身计时；暂停时随场景树停止。
func _process(delta: float) -> void:
	advance(delta)

## 推进视觉状态一步（测试与截图可直接调用以获得确定画面）。
func advance(delta: float) -> void:
	age += delta
	if not burst_kind.is_empty():
		_advance_burst(delta)
		if age >= burst_life:
			queue_free()
		queue_redraw()
		return
	var current: String = effect_kind()
	if current == "burn":
		_advance_embers(delta)
	elif current == "mine":
		fuse_total = maxf(fuse_total, effect_left())
	else:
		_advance_sword()
	queue_redraw()

## ===== 宿主只读访问 =====

## 宿主当前种类；没有宿主时用 kind_hint。
func effect_kind() -> String:
	if host != null and is_instance_valid(host):
		var value: Variant = host.get("kind")
		if value is String:
			return String(value)
	return kind_hint

## 宿主剩余秒数；没有宿主时视为 1 秒。
func effect_left() -> float:
	if host != null and is_instance_valid(host):
		var value: Variant = host.get("left")
		if value is float or value is int:
			return float(value)
	return 1.0

## 魔剑是否已被队友触发追击。
func is_launched() -> bool:
	return host != null and is_instance_valid(host) and host.get("launched") == true

## 宿主已结算（爆炸/传播/命中）时不再绘制常驻表现。
func is_settled() -> bool:
	return host != null and is_instance_valid(host) and host.get("settled") == true

## 燃烧强度：最后 0.6 秒逐渐变弱，到期为 0。
func burn_intensity() -> float:
	var left: float = effect_left()
	if left <= 0.0:
		return 0.0
	return clampf(left / 0.6, 0.3, 1.0)

## 地雷倒计时进度 0→1。
func fuse_progress() -> float:
	var total: float = maxf(fuse_total, effect_left())
	if total <= 0.0:
		return 1.0
	return clampf(1.0 - maxf(effect_left(), 0.0) / total, 0.0, 1.0)

## 引信闪烁周期：越接近引爆越快（0.5 秒 → 0.08 秒）。
func fuse_period() -> float:
	return lerpf(0.5, 0.08, fuse_progress())

## 引信当前是否处于亮相位。
func fuse_lit() -> bool:
	var period: float = fuse_period()
	return fmod(age, period) < period * 0.5

## ===== 状态推进 =====

## 生成并推进上升余烬（世界坐标，敌人移动时余烬留在原地飘散）。
func _advance_embers(delta: float) -> void:
	ember_budget += EMBER_RATE * burn_intensity() * delta
	while ember_budget >= 1.0:
		ember_budget -= 1.0
		if embers.size() < EMBER_CAP:
			embers.append({
				"p": global_position + Vector2(rng.randf_range(-7.0, 7.0), rng.randf_range(-12.0, -3.0)),
				"v": Vector2(rng.randf_range(-6.0, 6.0), rng.randf_range(-30.0, -16.0)),
				"t": 0.0,
				"life": rng.randf_range(0.45, 0.9),
			})
	var kept: Array[Dictionary] = []
	for ember: Dictionary in embers:
		var velocity: Vector2 = ember["v"]
		ember["t"] = float(ember["t"]) + delta
		ember["p"] = (ember["p"] as Vector2) + velocity * delta
		velocity.x *= 0.97
		ember["v"] = velocity
		if float(ember["t"]) < float(ember["life"]):
			kept.append(ember)
	embers = kept

## 魔剑朝向与尾迹：追击时剑尖跟随实际移动方向，悬浮时指向目标。
func _advance_sword() -> void:
	var now: Vector2 = global_position
	var moved: Vector2 = now - last_global
	if is_launched():
		if moved.length() > 0.05:
			heading = moved.normalized()
		if trail.is_empty() or trail[trail.size() - 1].distance_to(now) >= 2.0:
			trail.append(now)
			while trail.size() > TRAIL_CAP:
				trail.remove_at(0)
	else:
		heading = HOVER_POINT.normalized()
		trail.clear()
	last_global = now

## 一次性特效初始化：限制视觉半径并按种类撒出碎片。
func _setup_burst() -> void:
	burst_radius = clampf(burst_radius, RADIUS_MIN, RADIUS_MAX)
	burst_life = float(BURST_LIFE.get(burst_kind, 0.45))
	var count: int = 10 if burst_kind == "mine" else 8
	for i: int in range(count):
		var angle: float = TAU * (float(i) + rng.randf_range(-0.3, 0.3)) / float(count)
		var velocity: Vector2 = Vector2.from_angle(angle) * burst_radius * rng.randf_range(1.6, 2.6)
		var tint: Color = FIRE_ORANGE if i % 2 == 0 else FIRE_YELLOW
		if burst_kind == "mine":
			tint = MINE_OUTLINE if i % 2 == 0 else FIRE_ORANGE
			velocity.y -= burst_radius * 0.8
		elif burst_kind == "sword":
			tint = SWORD_EDGE if i % 2 == 0 else SWORD_CORE
		else:
			velocity.y -= burst_radius
		shards.append({"p": Vector2.ZERO, "v": velocity, "c": tint})

## 一次性特效碎片运动：强阻尼，榴弹碎片下坠、火星上飘。
func _advance_burst(delta: float) -> void:
	var drag: float = pow(0.04, delta)
	for shard: Dictionary in shards:
		var velocity: Vector2 = shard["v"]
		shard["p"] = (shard["p"] as Vector2) + velocity * delta
		velocity *= drag
		if burst_kind == "mine":
			velocity.y += 160.0 * delta
		elif burst_kind == "burn":
			velocity.y -= 40.0 * delta
		shard["v"] = velocity

## ===== 绘制 =====

## 按模式分派绘制；宿主结算后不再画常驻表现。
func _draw() -> void:
	if not burst_kind.is_empty():
		_draw_burst()
		return
	if is_settled():
		return
	var current: String = effect_kind()
	if current == "burn":
		_draw_burn()
	elif current == "mine":
		_draw_mine()
	else:
		_draw_sword()

## 以整数像素画一个以 at 为中心的方块。
func _px(at: Vector2, size: float, color: Color) -> void:
	var corner: Vector2 = (at - Vector2.ONE * floorf(size * 0.5)).floor()
	draw_rect(Rect2(corner, Vector2(size, size)), color)

## 按像素步进画一条有宽度的笔画。
func _stroke(from: Vector2, to: Vector2, width: float, color: Color) -> void:
	var steps: int = maxi(1, int(ceilf(from.distance_to(to))))
	for i: int in range(steps + 1):
		_px(from.lerp(to, float(i) / float(steps)), width, color)

## 以 step 像素格填充的圆盘（像素风圆，仅用于小而短的爆闪/烟团）。
func _pixel_disc(center: Vector2, radius: float, color: Color, step: float) -> void:
	var reach: int = int(ceilf(radius / step))
	for gy: int in range(-reach, reach + 1):
		for gx: int in range(-reach, reach + 1):
			var cell: Vector2 = Vector2(float(gx), float(gy)) * step
			if cell.length() <= radius:
				draw_rect(Rect2((center + cell - Vector2.ONE * step * 0.5).round(), Vector2(step, step)), color)

## 整数哈希：逐帧确定性的火舌抖动，不消耗任何随机源。
static func _hash(a: int, b: int) -> int:
	return absi((a * 73856093) ^ (b * 19349663) ^ 0x5bd1e995) % 9973

## 燃烧：四列分开、根部高低错落的半透明像素火舌（外红、中橙、根黄）+ 各列焦痕 + 上升余烬。
func _draw_burn() -> void:
	var power: float = burn_intensity()
	var frame: int = int(age * FLICKER_FPS)
	for i: int in range(FLAME_COLUMNS.size()):
		var x: float = float(FLAME_COLUMNS[i])
		## 本列火舌底边的纵坐标。
		var base: float = -1.0 + float(FLAME_ROOTS[i])
		draw_rect(Rect2(x - 1.0, base, 3.0, 1.0), Color(FIRE_DARK, 0.35 * power))
		var height: float = roundf(float(int(FLAME_HEIGHTS[i]) + _hash(frame, i) % 4) * power)
		if height < 2.0:
			continue
		var lean: float = float(_hash(frame, i + 11) % 3 - 1)
		draw_rect(Rect2(x - 1.0, base - height, 3.0, height), Color(FIRE_RED, 0.72 * FLAME_ALPHA))
		_px(Vector2(x + lean, base - 1.0 - height), 1.0, Color(FIRE_RED, 0.6 * FLAME_ALPHA))
		var mid: float = roundf(height * 0.65)
		draw_rect(Rect2(x, base - mid, 1.0, mid), Color(FIRE_ORANGE, 0.85 * FLAME_ALPHA))
		var core: float = maxf(1.0, roundf(height * 0.3))
		draw_rect(Rect2(x, base - core, 1.0, core), Color(FIRE_YELLOW, 0.9 * FLAME_ALPHA))
	for ember: Dictionary in embers:
		var ratio: float = float(ember["t"]) / maxf(float(ember["life"]), 0.01)
		var tint: Color = FIRE_YELLOW if ratio < 0.35 else (FIRE_ORANGE if ratio < 0.7 else FIRE_DARK)
		_px(to_local(ember["p"] as Vector2), 2.0 if ratio < 0.25 else 1.0, Color(tint, (1.0 - ratio * 0.6) * FLAME_ALPHA))

## 地雷：点线地面预警圈 + 内圈倒计时弧 + 四角刻度 + 小榴弹与闪烁引信。
func _draw_mine() -> void:
	var progress: float = fuse_progress()
	var lit: bool = fuse_lit()
	var radius: float = clampf(warn_radius, RADIUS_MIN, RADIUS_MAX)
	var dots: int = maxi(12, int(radius * TAU / 5.0))
	var ring_alpha: float = 0.2 + 0.2 * progress + (0.25 if lit else 0.0)
	for i: int in range(dots):
		_px(Vector2.from_angle(TAU * float(i) / float(dots)) * radius, 2.0, Color(WARN_RED, ring_alpha))
	var filled: int = int(roundf(float(dots) * progress))
	for i: int in range(filled):
		var angle: float = -PI * 0.5 + TAU * float(i) / float(dots)
		_px(Vector2.from_angle(angle) * (radius - 3.0), 1.0, Color(FIRE_ORANGE, 0.55))
	for k: int in range(4):
		var direction: Vector2 = Vector2.from_angle(PI * 0.5 * float(k))
		_stroke(direction * (radius + 2.0), direction * (radius + 4.0), 1.0, Color(WARN_RED, ring_alpha + 0.15))
	var origin: Vector2 = Vector2(-4.0, -9.0)
	for row: int in range(GRENADE_ROWS.size()):
		var line: String = String(GRENADE_ROWS[row])
		for col: int in range(line.length()):
			var tint: Color = _grenade_color(line[col])
			if tint.a > 0.0:
				draw_rect(Rect2(origin + Vector2(float(col), float(row)), Vector2.ONE), tint)
	if lit:
		_px(Vector2(0.0, -11.0), 2.0, FIRE_WHITE)
		for k: int in range(4):
			var ray: Vector2 = Vector2.from_angle(PI * 0.25 + PI * 0.5 * float(k + _hash(int(age * FLICKER_FPS), k) % 2))
			_px(Vector2(0.0, -11.0) + ray * 2.5, 1.0, FIRE_YELLOW)
	else:
		_px(Vector2(0.0, -10.0), 1.0, FIRE_DARK)

## 榴弹像素图字符到颜色的映射；"." 为透明。
func _grenade_color(code: String) -> Color:
	match code:
		"#":
			return MINE_OUTLINE
		"c":
			return MINE_CAP
		"b":
			return MINE_BODY
		"s":
			return MINE_SHINE
		"r":
			return MINE_BAND
	return Color(0.0, 0.0, 0.0, 0.0)

## 魔剑：悬浮上下浮动并环绕暗紫微粒；追击时剑尖朝运动方向并拖出紫黑尾迹。
func _draw_sword() -> void:
	var launched: bool = is_launched()
	var center: Vector2 = Vector2(0.0, 0.0 if launched else roundf(sin(age * 4.0) * 1.5))
	if launched:
		_draw_sword_trail()
	else:
		for k: int in range(3):
			var angle: float = age * 3.0 + TAU * float(k) / 3.0
			_px(center + Vector2(cos(angle) * 7.0, sin(angle) * 3.0), 1.0, Color(SWORD_GLOW, 0.55))
	_draw_blade(center, heading)

## 剑身：辉光外缘、紫色刃口、近黑剑脊、亮剑尖、流动符文、护手、剑柄与发光剑首。
func _draw_blade(center: Vector2, direction: Vector2) -> void:
	var side: Vector2 = Vector2(-direction.y, direction.x)
	var pulse: bool = int(age * FLICKER_FPS) % 4 < 2
	for i: int in range(0, 10):
		_px(center + direction * float(i), 4.0, Color(SWORD_GLOW, 0.16 if pulse else 0.08))
	for i: int in range(0, 10):
		_px(center + direction * float(i), 3.0 if i < 8 else 2.0, SWORD_EDGE)
	for i: int in range(0, 9):
		_px(center + direction * float(i), 1.0, SWORD_CORE)
	_px(center + direction * 10.0, 1.0, SWORD_TIP)
	_px(center + direction * float(1 + int(age * FLICKER_FPS) % 7), 1.0, SWORD_GLOW)
	for j: int in range(-3, 4):
		_px(center - direction + side * float(j), 1.0, SWORD_GUARD)
	for i: int in range(2, 6):
		_px(center - direction * float(i), 1.0, SWORD_GRIP)
	_px(center - direction * 7.0, 2.0, SWORD_GLOW if pulse else SWORD_EDGE)

## 追击尾迹：由旧到新渐粗渐亮的紫色方块，中间用近黑细线串联。
func _draw_sword_trail() -> void:
	var count: int = trail.size()
	for i: int in range(count):
		var ratio: float = float(i + 1) / float(count)
		var at: Vector2 = to_local(trail[i])
		if i > 0:
			draw_line(to_local(trail[i - 1]), at, Color(SWORD_CORE, 0.4 * ratio), 1.0)
		_px(at, 1.0 + roundf(ratio * 2.0), Color(SWORD_EDGE, 0.12 + 0.45 * ratio))
		if i % 3 == 1:
			_px(at + Vector2(0.0, 2.0), 1.0, Color(SWORD_GLOW, 0.5 * ratio))

## 一次性特效分派，最后统一画碎片。
func _draw_burst() -> void:
	var progress: float = clampf(age / maxf(burst_life, 0.01), 0.0, 1.0)
	if burst_kind == "mine":
		_draw_burst_mine(progress)
	elif burst_kind == "sword":
		_draw_burst_sword(progress)
	else:
		_draw_burst_burn(progress)
	for shard: Dictionary in shards:
		_px(shard["p"] as Vector2, 2.0 if progress < 0.5 else 1.0, Color(shard["c"] as Color, 1.0 - progress))

## 二次爆炸：短暂小爆闪 → 橙色火团收缩，外扩点线冲击环与升起的烟团。
func _draw_burst_mine(progress: float) -> void:
	var core: float = minf(burst_radius * 0.3, 10.0)
	if progress < 0.16:
		_pixel_disc(Vector2.ZERO, core, Color(FIRE_WHITE, 0.85), 2.0)
	elif progress < 0.45:
		var shrink: float = 1.0 - (progress - 0.16) / 0.29
		_pixel_disc(Vector2.ZERO, core * shrink, Color(FIRE_ORANGE, 0.7), 2.0)
		_pixel_disc(Vector2.ZERO, core * shrink * 0.5, Color(FIRE_YELLOW, 0.8), 2.0)
	var ring: float = burst_radius * (1.0 - pow(1.0 - progress, 3.0))
	var dots: int = maxi(16, int(ring * TAU / 3.0))
	var ring_color: Color = FIRE_YELLOW.lerp(FIRE_DARK, progress)
	for i: int in range(dots):
		var direction: Vector2 = Vector2.from_angle(TAU * float(i) / float(dots))
		_px(direction * ring, 2.0, Color(ring_color, 0.85 * (1.0 - progress)))
		if i % 2 == 0:
			_px(direction * ring * 0.8, 1.0, Color(FIRE_RED, 0.5 * (1.0 - progress)))
	if progress > 0.2:
		for k: int in range(5):
			var drift: Vector2 = Vector2.from_angle(TAU * float(k) / 5.0 + 0.4) * burst_radius * 0.35 * progress
			_pixel_disc(drift + Vector2(0.0, -12.0 * progress), 2.0 + 3.0 * progress, Color(SMOKE, 0.35 * (1.0 - progress)), 2.0)

## 燃烧传播/命中：一圈向外扩散的小火舌与中央火团。
func _draw_burst_burn(progress: float) -> void:
	var fade: float = 1.0 - progress
	_pixel_disc(Vector2.ZERO, minf(burst_radius * 0.2, 6.0) * fade, Color(FIRE_ORANGE, 0.6 * fade * FLAME_ALPHA), 2.0)
	var spread: float = burst_radius * (0.25 + 0.6 * progress)
	var frame: int = int(age * FLICKER_FPS)
	for k: int in range(8):
		var at: Vector2 = (Vector2.from_angle(TAU * float(k) / 8.0) * spread).round()
		var height: float = roundf((7.0 + float(_hash(frame, k) % 3)) * fade)
		if height < 1.0:
			continue
		draw_rect(Rect2(at.x - 1.0, at.y - height, 3.0, height), Color(FIRE_RED, 0.75 * fade * FLAME_ALPHA))
		draw_rect(Rect2(at.x, at.y - roundf(height * 0.5), 1.0, roundf(height * 0.5)), Color(FIRE_YELLOW, 0.9 * fade * FLAME_ALPHA))

## 魔剑命中：交叉紫黑斩痕快速展开后变细，外圈紫色点环。
func _draw_burst_sword(progress: float) -> void:
	var fade: float = 1.0 - progress
	var reach: float = burst_radius * 0.8 * minf(1.0, progress / 0.25)
	var width: float = 3.0 if progress < 0.5 else 1.0
	for direction: Vector2 in [Vector2(1.0, -1.0).normalized(), Vector2(1.0, 1.0).normalized()]:
		_stroke(-direction * reach * 0.5, direction * reach * 0.5, width, Color(SWORD_EDGE, 0.9 * fade))
		_stroke(-direction * reach * 0.45, direction * reach * 0.45, 1.0, Color(SWORD_CORE, fade))
	var ring: float = burst_radius * 0.5 * (0.5 + progress)
	var dots: int = maxi(12, int(ring * TAU / 4.0))
	for i: int in range(dots):
		_px(Vector2.from_angle(TAU * float(i) / float(dots)) * ring, 1.0, Color(SWORD_GLOW, 0.6 * fade))
