## ===== 四名干员Boss的程序化像素特效（docs/assets.md） =====
## 全部画进房间的低分辨率 PixelFxLayer（1纹素=1世界像素），与角色像素对齐；
## 不使用新的特效精灵图集。本节点只负责"显示状态"：伤害、领域判定与弹体碰撞
## 由 operator_boss.gd / operator_boss_field.gd 结算，粒子数量不决定伤害次数。
##
## 两种用法：
##   OperatorBossFx.attach(host, &"wings")   持续状态，跟随 host，finish() 收拢后释放
##   OperatorBossFx.burst(ctx, &"muzzle_fire", point, direction)  一次性短闪
extends Node2D
class_name OperatorBossFx

## 统一色板：锁色板合成会把画面吸附到这些颜色上。
const GOLD_CORE: Color = Color(1.0, 0.98, 0.86)
const GOLD_LIGHT: Color = Color(1.0, 0.9, 0.52)
const GOLD_DEEP: Color = Color(0.96, 0.66, 0.2)
const FIRE_CORE: Color = Color(1.0, 0.95, 0.65)
const FIRE_MID: Color = Color(1.0, 0.6, 0.16)
const FIRE_DEEP: Color = Color(0.82, 0.2, 0.08)
const WIND_CORE: Color = Color(0.92, 1.0, 0.96)
const WIND_MID: Color = Color(0.62, 0.95, 0.84)
const WIND_DEEP: Color = Color(0.36, 0.72, 0.7)
const SWORD_CORE: Color = Color(1.0, 0.98, 0.72)
const SWORD_MID: Color = Color(1.0, 0.86, 0.3)
const SWORD_DEEP: Color = Color(0.86, 0.62, 0.12)
const PALETTE: Array[Color] = [GOLD_CORE, GOLD_LIGHT, GOLD_DEEP, FIRE_CORE, FIRE_MID, FIRE_DEEP, WIND_CORE, WIND_MID, WIND_DEEP, SWORD_CORE, SWORD_MID, SWORD_DEEP]

const WING_ALPHA: float = 0.6 ## 光翼不透明度（分级半透明层，不遮人物）。
const OPEN_SECONDS: float = 0.3 ## 光翼/旋风展开时长。
const CLOSE_SECONDS: float = 0.25 ## 收拢时长；与技能结束同一时刻开始。
const MAX_BURSTS: int = 48 ## 同时存在的一次性短闪上限；超出时不再新建，只影响画面，不影响伤害与命中。

static var _live_bursts: int = 0 ## 当前仍在场的一次性短闪数量。
static var _blade_texture: ImageTexture = null ## 剑雨下落光剑剑身，预绘一次后共用。

var kind: StringName = &"" ## wings / whirlwind / sword_field / wind_field / sword_fill / wind_fill / fire_fill / muzzle_* / hit_*
var host_ref: WeakRef = null ## 持续型跟随的宿主（Boss）。
var source_ref: WeakRef = null ## 领域型读取的判定节点（落剑列表、受影响单位）。
var host_offset: Vector2 = Vector2.ZERO
var direction: Vector2 = Vector2.RIGHT ## 一次性特效朝向。
var duration: float = 0.1 ## 一次性特效时长。
var elapsed: float = 0.0
var closing_left: float = -1.0 ## >=0 时正在收拢，到0释放。
var _counted: bool = false ## 本节点是否计入短闪数量，离场时只扣一次。

## 持续状态特效：挂进宿主所在房间的特效层并逐帧跟随。
static func attach(host: Node2D, effect_kind: StringName, offset: Vector2 = Vector2.ZERO, layer_variant: StringName = &"", source: Node = null) -> OperatorBossFx:
	if host == null or not is_instance_valid(host) or not host.is_inside_tree():
		return null
	var fx: OperatorBossFx = OperatorBossFx.new()
	fx.kind = effect_kind
	fx.host_ref = weakref(host)
	fx.host_offset = offset
	fx.source_ref = weakref(source) if source != null else null
	fx.name = "OperatorFx_%s" % String(effect_kind)
	_adopt(host, fx, (host.global_position + offset).round(), layer_variant)
	return fx

## 一次性短闪：枪焰、命中亮点等。
static func burst(context: Node, effect_kind: StringName, point: Vector2, facing: Vector2 = Vector2.RIGHT, seconds: float = 0.1) -> OperatorBossFx:
	if context == null or not is_instance_valid(context) or not context.is_inside_tree() or _live_bursts >= MAX_BURSTS:
		return null
	var fx: OperatorBossFx = OperatorBossFx.new()
	fx.kind = effect_kind
	fx.direction = facing.normalized() if facing.length_squared() > 0.0001 else Vector2.RIGHT
	fx.duration = seconds
	fx.name = "OperatorFx_%s" % String(effect_kind)
	fx._counted = true
	_live_bursts += 1
	_adopt(context, fx, point.round())
	return fx

## 短闪离场（自然结束或随房间释放）时归还名额。
func _exit_tree() -> void:
	if _counted:
		_counted = false
		_live_bursts = maxi(0, _live_bursts - 1)

## 进特效层；测试夹具等拿不到层时退回挂在上下文旁。
static func _adopt(context: Node, fx: OperatorBossFx, point: Vector2, layer_variant: StringName = &"") -> void:
	fx.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	var layer: PixelFxLayer = PixelFxLayer.for_context(context, layer_variant)
	if layer != null:
		layer.register_palette(PackedColorArray(PALETTE))
		layer.adopt(fx, point)
		return
	var parent: Node = context if context is Node2D else context.get_parent()
	parent.add_child(fx)
	fx.global_position = point
	fx.z_index = PixelFxLayer.FX_Z_INDEX

## 状态结束：开始收拢，收拢完自行释放（宿主死亡/离场时由宿主直接调用）。
func finish(seconds: float = CLOSE_SECONDS) -> void:
	if closing_left < 0.0:
		closing_left = maxf(seconds, 0.0)

## 推进时间、跟随宿主；宿主失效立即释放，不留无主特效。
func _process(delta: float) -> void:
	elapsed += delta
	if host_ref != null:
		var host: Node2D = host_ref.get_ref() as Node2D
		if host == null or not is_instance_valid(host) or not host.is_inside_tree():
			queue_free()
			return
		global_position = (host.global_position + host_offset).round()
		if closing_left >= 0.0:
			closing_left -= delta
			if closing_left <= 0.0:
				queue_free()
				return
	elif elapsed >= duration:
		queue_free()
		return
	queue_redraw()

## 展开/收拢进度0..1。
func _open_amount() -> float:
	var opened: float = clampf(elapsed / OPEN_SECONDS, 0.0, 1.0)
	if closing_left >= 0.0:
		opened = minf(opened, clampf(closing_left / CLOSE_SECONDS, 0.0, 1.0))
	return opened

func _draw() -> void:
	match kind:
		&"wings":
			_draw_wings()
		&"whirlwind":
			_draw_whirlwind()
		&"sword_field":
			_draw_sword_field()
		&"wind_field":
			_draw_wind_field()
		&"sword_fill":
			_draw_field_fill(SWORD_MID)
		&"wind_fill":
			_draw_field_fill(WIND_MID)
		&"fire_fill":
			_draw_field_fill(FIRE_MID)
		&"muzzle_sniper", &"hit_sniper":
			_draw_spark(GOLD_CORE, GOLD_LIGHT, 3 if kind == &"muzzle_sniper" else 4)
		&"muzzle_fire", &"hit_fire":
			_draw_spark(FIRE_CORE, FIRE_MID, 4 if kind == &"muzzle_fire" else 5)
		&"muzzle_wind", &"hit_wind":
			_draw_ring_puff()

## 单像素点（世界整数格）。
func _px(point: Vector2, color: Color) -> void:
	draw_rect(Rect2(point.floor(), Vector2.ONE), color)

## 逐像素直线（Bresenham式步进），避免抗锯齿细线。
func _line(from: Vector2, to: Vector2, color_from: Color, color_to: Color) -> void:
	var steps: int = maxi(1, int(ceilf(from.distance_to(to))))
	for index: int in range(steps + 1):
		var t: float = float(index) / float(steps)
		_px(from.lerp(to, t), color_from.lerp(color_to, t))

## 能天使光翼：背部两侧分层羽片光带 + 明亮核心 + 少量外飘光点。
func _draw_wings() -> void:
	var open: float = _open_amount()
	if open <= 0.0:
		return
	## 挂在背部偏下（肩胛），羽根离身体中线6px起，身体列内不画，避免遮脸；整体60%不透明。
	var shimmer: float = 0.5 + 0.5 * sin(elapsed * 9.0)
	var core: Color = Color(GOLD_CORE, WING_ALPHA)
	var light: Color = Color(GOLD_LIGHT, WING_ALPHA)
	var deep: Color = Color(GOLD_DEEP, WING_ALPHA)
	var angles: Array[float] = [-26.0, -9.0, 9.0, 26.0] ## 自上而下四层羽片（相对水平，负=向上）。
	var lengths: Array[float] = [15.0, 19.0, 16.0, 11.0]
	for side: float in [-1.0, 1.0]:
		var root: Vector2 = Vector2(side * 6.0, 0.0)
		for layer: int in range(angles.size()):
			var flap: float = sin(elapsed * 3.2 + float(layer) * 0.6) * 3.0
			var angle: float = deg_to_rad(angles[layer] + flap)
			var reach: Vector2 = Vector2(side * cos(angle), sin(angle)) * lengths[layer] * open
			_line(root, root + reach, core, deep if layer % 2 == 0 else light)
			## 每片下沿一条较暗的平行羽缘，形成分层光带。
			_line(root + Vector2(0, 1), root + reach * 0.82 + Vector2(0, 1), light, deep)
		for mote: int in range(3):
			var phase: float = fmod(elapsed * 0.8 + float(mote) * 0.33, 1.0)
			var drift: Vector2 = Vector2(side * (10.0 + phase * 14.0), -4.0 + float(mote) * 5.0 - phase * 6.0) * open
			if phase < 0.85:
				_px(drift, core if shimmer > 0.5 else light)

## 艾雅法拉随身火焰旋风：三条绕体旋转的分层火带 + 上升火星。
func _draw_whirlwind() -> void:
	var open: float = _open_amount()
	if open <= 0.0:
		return
	var bands: Array[Vector3] = [Vector3(6.0, 11.0, 6.5), Vector3(-3.0, 13.0, -8.0), Vector3(-12.0, 10.0, 7.0)] ## (高度, 横半径, 角速度)
	for band: Vector3 in bands:
		for index: int in range(14):
			var phi: float = float(index) * TAU / 14.0 + elapsed * band.z
			var front: bool = sin(phi) > -0.2
			if not front and index % 2 == 1:
				continue ## 身后一半更稀疏，避免盖住人物。
			var point: Vector2 = Vector2(cos(phi) * band.y, sin(phi) * 3.5 + band.x) * open
			var tangent: Vector2 = Vector2(-sin(phi) * band.y, cos(phi) * 3.5).normalized() * signf(band.z)
			var color: Color = FIRE_CORE if front and sin(phi) > 0.6 else FIRE_MID if front else FIRE_DEEP
			_px(point, color)
			_px(point - tangent * 1.5, FIRE_DEEP if front else FIRE_MID)
	for ember: int in range(9):
		var seed_value: float = float(ember) * 1.913
		var rise: float = fmod(elapsed * 22.0 + seed_value * 11.0, 30.0)
		var point: Vector2 = Vector2(sin(seed_value * 3.1) * 11.0 + sin(elapsed * 4.0 + seed_value) * 1.5, 8.0 - rise) * open
		_px(point, FIRE_CORE if rise < 12.0 else FIRE_MID)

## 德克萨斯剑雨领域：边界虚线环 + 每把剑的预警影、下落光剑与落点闪光。
## 位置读取判定节点的同一份落剑表，显示范围与命中范围一致。
func _draw_sword_field() -> void:
	var field: Node = source_ref.get_ref() as Node if source_ref != null else null
	if field == null or not is_instance_valid(field):
		return
	var open: float = _open_amount()
	var radius: float = float(field.get("radius")) * open
	var dots: int = maxi(12, int(radius * TAU / 5.0))
	for index: int in range(dots):
		if index % 3 == 2:
			continue
		var angle: float = float(index) * TAU / float(dots) + elapsed * 0.4
		_px(Vector2(cos(angle), sin(angle)) * radius, SWORD_DEEP)
	var warning: float = float(field.get("warning"))
	var fall: float = float(field.get("fall"))
	var hit_radius: float = float(field.get("hit_radius"))
	for sword: Dictionary in field.get("swords") as Array:
		var land: Vector2 = (sword["offset"] as Vector2).round()
		var age: float = float(sword["age"])
		if age < warning + fall:
			## 预警：落点椭圆影随时间收拢变实，半径即真实命中半径。
			var k: float = clampf(age / maxf(warning + fall, 0.01), 0.0, 1.0)
			var rx: float = hit_radius * (1.25 - 0.25 * k)
			for step: int in range(16):
				if step % 2 == 0 and k < 0.5:
					continue
				var angle: float = float(step) * TAU / 16.0
				_px(land + Vector2(cos(angle) * rx, sin(angle) * rx * 0.45), SWORD_DEEP if k < 0.7 else SWORD_MID)
		if age >= warning and age < warning + fall:
			## 下落：无柄光剑从56px高处落到落点。剑身长18px、宽5px（亮芯+两侧半透明光边），
			## 剑尖逐行收窄；上方长拖尾。整片画在分级半透明层，不走抖动网点，颗粒更细。
			var t: float = (age - warning) / maxf(fall, 0.01)
			var tip: Vector2 = land + Vector2(0.0, -56.0 * (1.0 - t * t)).round()
			_line(tip + Vector2(0, -34), tip + Vector2(0, -19), Color(SWORD_MID, 0.0), Color(SWORD_MID, 0.45))
			draw_texture(_sword_blade(), tip.floor() + Vector2(-2, -17))
		elif age >= warning + fall:
			## 落点闪光：十字星芒外扩后熄灭。
			var flash: float = clampf((age - warning - fall) / 0.15, 0.0, 1.0)
			var arm: float = 3.0 + flash * 8.0
			_line(land + Vector2(-arm, 0), land + Vector2(arm, 0), SWORD_CORE, SWORD_MID)
			_line(land + Vector2(0, -arm * 0.6), land + Vector2(0, arm * 0.6), SWORD_CORE, SWORD_MID)
			if flash > 0.4:
				_px(land + Vector2(-arm, -2), SWORD_DEEP)
				_px(land + Vector2(arm, -2), SWORD_DEEP)

## 领域地面底色：整圈实心像素圆，由 ground 特效层统一压到30%不透明，范围与判定半径一致。
func _draw_field_fill(color: Color) -> void:
	var field: Node = source_ref.get_ref() as Node if source_ref != null else null
	if field == null or not is_instance_valid(field):
		return
	var radius: float = float(field.get("radius")) * _open_amount()
	var rows: int = int(floorf(radius))
	for y: int in range(-rows, rows + 1):
		## 每行按圆方程取半宽，逐行实心矩形，边缘是整像素台阶。
		var half: int = int(floorf(sqrt(maxf(radius * radius - float(y * y), 0.0))))
		draw_rect(Rect2(float(-half), float(y), float(half * 2 + 1), 1.0), color)

## 剑身纹理：5×18，像素(x + 2, 17 - row)对应原逐像素绘制的(tip.x + x, tip.y - row)。
static func _sword_blade() -> ImageTexture:
	if _blade_texture != null:
		return _blade_texture
	var image: Image = Image.create(5, 18, false, Image.FORMAT_RGBA8)
	image.fill(Color(0, 0, 0, 0))
	for row: int in range(18):
		## 剑尖0、1行1px宽，向上到5px。
		var half: int = mini(2, row / 2)
		for x: int in range(-half, half + 1):
			var edge: bool = absi(x) == half and half > 0
			var color: Color = Color(SWORD_MID, 0.55) if edge else (SWORD_CORE if x == 0 else Color(SWORD_MID, 0.85))
			image.set_pixel(x + 2, 17 - row, color)
	_blade_texture = ImageTexture.create_from_image(image)
	return _blade_texture

## 安洁莉娜减速易伤领域：边界环 + 缓慢流动风纹 + 受影响单位头顶减速/易伤提示。
func _draw_wind_field() -> void:
	var field: Node = source_ref.get_ref() as Node if source_ref != null else null
	if field == null or not is_instance_valid(field):
		return
	var open: float = _open_amount()
	var radius: float = float(field.get("radius")) * open
	var dots: int = maxi(12, int(radius * TAU / 4.0))
	for index: int in range(dots):
		var angle: float = float(index) * TAU / float(dots) - elapsed * 0.25
		_px(Vector2(cos(angle), sin(angle)) * radius, WIND_MID if index % 4 != 0 else WIND_CORE)
	for stream: int in range(10):
		var seed_value: float = float(stream) * 2.399
		var ring: float = radius * (0.3 + 0.6 * fmod(seed_value * 0.37, 1.0))
		var head: float = seed_value + elapsed * (0.6 + 0.25 * float(stream % 3))
		for step: int in range(7):
			var angle: float = head - float(step) * 0.09
			_px(Vector2(cos(angle), sin(angle)) * ring, WIND_CORE if step == 0 else WIND_MID if step < 4 else WIND_DEEP)
	## 列表由判定节点逐帧重建，其间单位可能已被释放；先用 Variant 接住再校验，不能直接赋给带类型的循环变量。
	for raw_unit: Variant in field.get("affected_units") as Array:
		if not is_instance_valid(raw_unit) or not raw_unit is Node2D:
			continue
		var unit: Node2D = raw_unit as Node2D
		var head_point: Vector2 = (unit.global_position - global_position).round() + Vector2(0, -27)
		## 旋转小风纹 + 下指箭头：减速与受伤增加的同一提示。
		for swirl: int in range(3):
			var angle: float = elapsed * 6.0 + float(swirl) * TAU / 3.0
			_px(head_point + Vector2(cos(angle) * 3.0, sin(angle) * 1.5), WIND_CORE)
		_px(head_point + Vector2(0, 3), WIND_MID)
		_px(head_point + Vector2(-1, 2), WIND_MID)
		_px(head_point + Vector2(1, 2), WIND_MID)
		var foot: Vector2 = (unit.global_position - global_position).round()
		for step: int in range(10):
			var angle: float = float(step) * TAU / 10.0 + elapsed * 2.0
			if step % 2 == 0:
				_px(foot + Vector2(cos(angle) * 6.0, sin(angle) * 2.5), WIND_DEEP)

## 枪焰/命中亮点：朝向方向的短十字星，外圈两点迸散。
func _draw_spark(core: Color, outer: Color, arm: int) -> void:
	var t: float = clampf(elapsed / maxf(duration, 0.01), 0.0, 1.0)
	var length: float = float(arm) * (1.0 - t * 0.5)
	var side: Vector2 = direction.orthogonal()
	_line(-direction * 1.0, direction * length, core, outer)
	_line(-side * length * 0.5, side * length * 0.5, core, outer)
	_px(direction * (length + 2.0) + side * 2.0, outer)
	_px(direction * (length + 2.0) - side * 2.0, outer)

## 风球出射/命中：扩散的淡色气流小环。
func _draw_ring_puff() -> void:
	var t: float = clampf(elapsed / maxf(duration, 0.01), 0.0, 1.0)
	var radius: float = 2.0 + t * 5.0
	for step: int in range(12):
		if (step + int(t * 6.0)) % 3 == 0:
			continue
		var angle: float = float(step) * TAU / 12.0
		_px(Vector2(cos(angle), sin(angle)) * radius, WIND_CORE if t < 0.5 else WIND_MID)
