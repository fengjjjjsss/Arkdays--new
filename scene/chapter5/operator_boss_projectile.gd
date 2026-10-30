## ===== 干员Boss弹体：沿用第四章实体弹的扫掠碰撞与阵营过滤，只换外观 =====
## sniper = 罗德岛狙击弹原轮廓 + 程序化尾迹；fire = 燃烧火球；wind = 旋转风纹圆球。
## 伤害与类型由发射方写入 damage / damage_kind，外观不影响结算。
extends "res://scene/chapter4/chapter4_projectile.gd"

const SNIPER_ART: Texture2D = preload("res://resources/texture/floor4/projectiles/sniper.png")
const FX: Script = preload("res://scene/chapter5/operator_boss_fx.gd")

var style: StringName = &"sniper"
var _age: float = 0.0 ## 外观动画相位。
## 火球球体与风球外圈不随时间变化：按风格与半径各预绘一张小纹理，所有弹体共用，每帧一次贴图代替逐像素绘制。
static var _body_textures: Dictionary = {}

## 发射方在入树前调用：外观、射程与真实碰撞半径一次确定。
func configure(visual_style: StringName, radius: float, flight_range: float) -> void:
	style = visual_style
	size_multiplier = 1.0
	hit_radius = radius
	art_scale = 1.0
	max_lifetime = flight_range / maxf(speed, 1.0)
	artwork = SNIPER_ART if style == &"sniper" else null

func _physics_process(delta: float) -> void:
	_age += delta
	super._physics_process(delta)

## 命中/撞墙亮点：各自风格的程序化短闪，不再套用源石星芒。
func _show_impact(point: Vector2) -> void:
	if _impact_shown or not is_inside_tree():
		return
	_impact_shown = true
	var kind: StringName = &"hit_fire" if style == &"fire" else &"hit_wind" if style == &"wind" else &"hit_sniper"
	FX.burst(get_parent(), kind, point, direction, 0.12)

func _draw() -> void:
	match style:
		&"fire":
			_draw_fireball()
		&"wind":
			_draw_windball()
		_:
			## 尾迹先画（不受原图旋转变换影响），再画原狙击弹轮廓。
			for step: int in range(1, 4):
				var tail: Vector2 = (-direction * float(step * 2 + 2)).round()
				draw_rect(Rect2(tail, Vector2.ONE), Color(1.0, 0.92, 0.6, 0.7 - 0.2 * float(step)))
			super._draw()

## 燃烧火球：亮芯 + 橙色球体 + 身后闪烁火舌 + 零星火星；球体半径即判定半径。
func _draw_fireball() -> void:
	var r: int = int(ceilf(hit_radius))
	draw_texture(_body_texture(&"fire", hit_radius), Vector2(-r, -r))
	var back: Vector2 = -direction
	var side: Vector2 = direction.orthogonal()
	for tongue: int in range(4):
		var flicker: float = sin(_age * 30.0 + float(tongue) * 1.7)
		var length: float = hit_radius + 2.0 + float(tongue % 2) * 2.0 + flicker
		var point: Vector2 = back * length + side * (float(tongue) - 1.5) * 1.6
		draw_rect(Rect2(point.round(), Vector2.ONE), Color(1.0, 0.6, 0.16) if tongue % 2 == 0 else Color(0.82, 0.2, 0.08))
	if int(_age * 20.0) % 3 == 0:
		draw_rect(Rect2((back * (hit_radius + 6.0) + side * sin(_age * 17.0) * 3.0).round(), Vector2.ONE), Color(1.0, 0.95, 0.65))

## 风球：淡色圆形核心 + 两道旋转弧线 + 向心聚拢点。
func _draw_windball() -> void:
	var r: int = int(ceilf(hit_radius))
	draw_texture(_body_texture(&"wind", hit_radius), Vector2(-r, -r))
	draw_rect(Rect2(Vector2(-1, -1), Vector2(2, 2)), Color(0.92, 1.0, 0.96))
	for arc: int in range(2):
		for step: int in range(4):
			var angle: float = _age * 12.0 + float(arc) * PI + float(step) * 0.35
			var point: Vector2 = Vector2(cos(angle), sin(angle)) * (hit_radius - 1.0 - float(step) * 0.5)
			draw_rect(Rect2(point.floor(), Vector2.ONE), Color(0.92, 1.0, 0.96) if step == 0 else Color(0.36, 0.72, 0.7))
	var pull: float = 1.0 - fmod(_age * 3.0, 1.0)
	for dot: int in range(4):
		var angle: float = float(dot) * TAU / 4.0 + PI * 0.25
		draw_rect(Rect2((Vector2(cos(angle), sin(angle)) * (1.5 + pull * (hit_radius - 2.0))).floor(), Vector2.ONE), Color(0.92, 1.0, 0.96, 0.8))

## 取得（必要时预绘）静态球体纹理：像素(x, y)对应原逐像素绘制的格(x - r, y - r)，配色与判定半径不变。
static func _body_texture(body_style: StringName, radius: float) -> ImageTexture:
	var key: String = "%s_%s" % [String(body_style), str(radius)]
	if _body_textures.has(key):
		return _body_textures[key] as ImageTexture
	var r: int = int(ceilf(radius))
	var image: Image = Image.create(r * 2 + 1, r * 2 + 1, false, Image.FORMAT_RGBA8)
	image.fill(Color(0, 0, 0, 0))
	for y: int in range(-r, r + 1):
		for x: int in range(-r, r + 1):
			var d: float = Vector2(float(x) + 0.5, float(y) + 0.5).length()
			if body_style == &"fire" and d <= radius:
				image.set_pixel(x + r, y + r, Color(1.0, 0.95, 0.65) if d < radius * 0.4 else Color(1.0, 0.6, 0.16) if d < radius * 0.8 else Color(0.82, 0.2, 0.08))
			elif body_style == &"wind" and d <= radius and d > radius - 1.2:
				image.set_pixel(x + r, y + r, Color(0.62, 0.95, 0.84, 0.85))
	var texture: ImageTexture = ImageTexture.create_from_image(image)
	_body_textures[key] = texture
	return texture
