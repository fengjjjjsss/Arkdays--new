## ===== 事件实物：复用现有角色、军用家具、箱柜和藏品图集 =====
extends StaticBody2D

var kind: String = "crate" ## 外观与碰撞，不承担交易。
var caption: String = "" ## 世界内简短标签。
var tint: Color = Color("7b6650") ## 保留旧接口。
var spinning: bool = false ## 抽奖机指示灯转动。
var reel_tick: float = 0.0 ## 私有视觉时间。
var active: bool = false ## 近身地面选中标记。
var has_npc_art: bool = false ## 已接入实际人物帧。
var icon: Texture2D = null ## 展示台附加图标。
var glow_tick: float = 0.0 ## 许愿架私有待机时间。
var label: Label = null ## 图案上方的短标签。
const PART: Script = preload("res://scene/events/event_texture_part.gd") ## 已有像素家具材质的轻量复用。
const COUNTER: Texture2D = preload("res://resources/texture/shop/shop_counter.png")
const SHELF: Texture2D = preload("res://resources/texture/shop/shop_shelf.png")

## 脚部保持原有碰撞；美术层不影响确认范围或交易身份。
func _ready() -> void:
	collision_layer = 1
	collision_mask = 0
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	var shape: CollisionShape2D = CollisionShape2D.new()
	var box: RectangleShape2D = RectangleShape2D.new()
	box.size = _foot_size()
	shape.shape = box
	add_child(shape)
	_build_art()
	label = Label.new()
	label.text = caption
	label.position = Vector2(-27,-60 if kind == "centurion" else (-53 if kind == "merchant" else -44))
	label.size = Vector2(108,48)
	label.scale = Vector2(0.5,0.5)
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.add_theme_font_override("font",preload("res://resources/font/IPix.ttf"))
	label.add_theme_font_size_override("font_size",16)
	label.add_theme_color_override("font_color",Color("d9d5c4"))
	label.add_theme_color_override("font_outline_color",Color("15191c"))
	label.add_theme_constant_override("outline_size",3)
	label.z_index = 4
	add_child(label)
	z_index = 3

## 每个实物使用真实素材部件，禁止再用矩形拼人物或家具替身。
func _build_art() -> void:
	if kind == "npc":
		var sprite: AnimatedSprite2D = AnimatedSprite2D.new()
		sprite.sprite_frames = preload("res://resources/animation/reunion/reunion_soldier_frames.tres")
		sprite.animation = "move" if sprite.sprite_frames.has_animation("move") else sprite.sprite_frames.get_animation_names()[0]
		sprite.position.y = -10
		sprite.flip_h = position.x > 144.0
		sprite.speed_scale = 0.45
		sprite.play()
		add_child(sprite)
		has_npc_art = true
	elif kind == "centurion":
		## 复用百夫长插剑呼吸帧，按首帧实际轮廓把脚底对齐实物原点。
		var idle: AnimatedSprite2D = AnimatedSprite2D.new()
		idle.sprite_frames = preload("res://resources/animation/sarkaz/enemy_sarkaz_centurion_frames.tres")
		idle.animation = &"idle"
		var bounds: Rect2i = idle.sprite_frames.get_frame_texture(&"idle",0).get_image().get_used_rect()
		idle.centered = false
		idle.offset = Vector2(-float(bounds.get_center().x),-float(bounds.end.y))
		idle.scale = Vector2.ONE * (38.0/maxf(1.0,float(bounds.size.y)))
		idle.speed_scale = 0.6
		idle.play()
		add_child(idle)
		has_npc_art = true
	elif kind == "sarkaz":
		## 来讨回断旗的萨卡兹们：复用萨卡兹刀兵行走帧，三人并排，脚底对齐实物原点。
		var frames: SpriteFrames = preload("res://resources/animation/sarkaz/enemy_sarkaz_blade_frames.tres")
		var bounds: Rect2i = frames.get_frame_texture(&"move",0).get_image().get_used_rect()
		for index: int in range(3):
			var soldier: AnimatedSprite2D = AnimatedSprite2D.new()
			soldier.sprite_frames = frames
			soldier.animation = &"move"
			soldier.centered = false
			soldier.offset = Vector2(-float(bounds.get_center().x),-float(bounds.end.y))
			soldier.scale = Vector2.ONE * (26.0/maxf(1.0,float(bounds.size.y)))
			soldier.position = Vector2(float(index-1)*14.0,-2.0 if index == 1 else 0.0)
			soldier.flip_h = index == 2
			soldier.speed_scale = 0.0
			add_child(soldier)
		has_npc_art = true
	elif kind == "girl":
		var frames: SpriteFrames = preload("res://resources/animation/floor4/rhodes_reserve_caster_hair_pink_frames.tres")
		var wounded: Texture2D = _trim(frames.get_frame_texture(&"down",1))
		var size: Vector2 = wounded.get_size()
		var scale_to_world: float = minf(34.0/size.x,24.0/size.y)
		var body_size: Vector2 = Vector2(roundf(size.x*scale_to_world),roundf(size.y*scale_to_world))
		var body: Node2D = _part("WoundedCaster",wounded,Rect2(Vector2(-body_size.x/2.0,-body_size.y+2),body_size))
		body.modulate = Color(0.88,0.86,0.85)
		has_npc_art = true
	elif kind == "merchant":
		var cloak: Texture2D = _crop(preload("res://resources/texture/floor3/sarkaz_caster.png"),Rect2(51,38,47,76))
		var trader: Node2D = _part("Trader",cloak,Rect2(-14,-49,28,45))
		var fabric: ShaderMaterial = trader.material as ShaderMaterial
		fabric.set_shader_parameter("concealed_cloak",true)
		has_npc_art = true
		_part("TradeCounter",_crop(COUNTER,Rect2(36,61,2033,621)),Rect2(-29,-17,58,22))
	elif kind == "bench":
		_part("Workbench",_crop(COUNTER,Rect2(580,91,565,585)),Rect2(-21,-24,42,29))
	elif kind == "machine":
		_part("ReconstructionTerminal",preload("res://resources/texture/shop/piggy_bank.tres"),Rect2(-15,-29,30,31))
	elif kind == "lottery":
		_part("LotteryTerminal",preload("res://resources/texture/shop/piggy_bank.tres"),Rect2(-17,-32,34,35))
		for index: int in range(3):
			_part("Reel%d" % index,preload("res://resources/texture/rewards/originium_ingot.png"),Rect2(-10+index*7,-19,6,6))
	elif kind == "wish":
		_part("AbandonedSupplies",_crop(SHELF,Rect2(541,160,713,457)),Rect2(-28,-28,56,31))
		_part("Keepsake",preload("res://resources/texture/collectibles/c001.tres"),Rect2(-6,-33,12,12))
	elif kind == "cage":
		_part("OpponentCase",_crop(SHELF,Rect2(147,420,465,250)),Rect2(-17,-12,34,17))
	else:
		_part("SupplyCase",_crop(SHELF,Rect2(644,428,278,215)),Rect2(-14,-13,28,18))

## 设置选择牌的真实物品或角色头像，交换双方始终用同一摆放样式。
func set_display_items(textures: Array[Texture2D]) -> void:
	for index: int in range(textures.size()):
		if textures[index] == null:
			continue
		var width: float = 13.0 if textures.size() == 1 else 10.0
		var x: float = -width/2.0 if textures.size() == 1 else -12.0+index*14.0
		_part("DisplayItem%d" % index,_trim(textures[index]),Rect2(x,-22,width,width))

## 贴图部件独立持有材质，人物、标签不会被家具材质混合。
func _part(part_name: String, texture: Texture2D, rect: Rect2) -> Node2D:
	var part: Node2D = PART.new() as Node2D
	part.name = part_name
	part.call("setup",texture,rect)
	add_child(part)
	return part

## 按原图图集区域复用道具，不另写裁切位图。
func _crop(page: Texture2D, region: Rect2) -> Texture2D:
	var atlas: AtlasTexture = AtlasTexture.new()
	atlas.atlas = page
	atlas.region = region
	return atlas

## 移除旧帧透明留白，只改Atlas采样区域，像素本体仍来自现行素材。
func _trim(texture: Texture2D) -> Texture2D:
	var bounds: Rect2i = texture.get_image().get_used_rect()
	return _crop(texture,Rect2(bounds)) if bounds.has_area() else texture

## 脚部碰撞与已有交互距离保持一致。
func _foot_size() -> Vector2:
	if kind in ["npc","girl"]:
		return Vector2(10,8)
	if kind == "centurion":
		return Vector2(16,10)
	if kind == "sarkaz":
		return Vector2(36,10)
	if kind == "merchant":
		return Vector2(30,10)
	if kind == "cage":
		return Vector2(24,10)
	if kind == "wish":
		return Vector2(16,10)
	return Vector2(18,10)

## 只推进局部显示时钟，不读取输入或改变确认状态。
func _process(delta: float) -> void:
	if spinning:
		reel_tick += delta
		for index: int in range(3):
			var reel: Node2D = get_node_or_null("Reel%d" % index) as Node2D
			if reel != null:
				reel.position.y = float((int(reel_tick*10.0)+index)%3-1)
	if kind in ["wish","cage"]:
		glow_tick += delta
	queue_redraw()

## 阴影、血迹与选中脚标为低调像素细节，主体全部取现有贴图。
func _draw() -> void:
	draw_rect(Rect2(-9,-1,18,4),Color(0.03,0.04,0.05,0.45))
	if kind == "girl":
		draw_rect(Rect2(-10,0,7,2),Color("542e32"))
		draw_rect(Rect2(-7,2,4,1),Color("542e32"))
	if active:
		draw_line(Vector2(-12,3),Vector2(-6,3),Color("a3c5ac"),1)
		draw_line(Vector2(6,3),Vector2(12,3),Color("a3c5ac"),1)
