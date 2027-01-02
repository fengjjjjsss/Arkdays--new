## ===== 事件实物：复用现有角色、军用家具、箱柜和藏品图集 =====
extends StaticBody2D

var choice: String = "" ## 只用作外观索引，确认仍由控制器负责。
var kind: String = "crate" ## 外观与碰撞，不承担交易。
var caption: String = "" ## 世界内简短标签。
var tint: Color = Color("7b6650") ## 保留旧接口。
var spinning: bool = false ## 抽奖机指示灯转动。
var reel_tick: float = 0.0 ## 私有视觉时间。
var active: bool = false ## 近身地面选中标记。
var has_npc_art: bool = false ## 已接入实际人物帧。
var icon: Texture2D = null ## 展示台附加图标。
var glow_tick: float = 0.0 ## 只有视觉使用的待机时间。
var spent: bool = false ## 一次性装置的使用状态由事件记录同步。
var _light: Sprite2D
var _face: Node2D
var _focus: float = 0.0
var _presentation: Node2D ## 当前可抬起的单件展品。
const ART: Script = preload("res://scene/events/field_stall_art.gd")
const SHADOW_WIDTH: Dictionary = {"bench":54, "machine":43, "lottery":40, "drink":36, "map":56, "plans":36, "merchant":64, "wish":54, "sarkaz":50, "cargo":32, "cage":40, "crate":35, "girl":30}
var label: Label = null ## 图案上方的短标签。
const PART: Script = preload("res://scene/events/event_texture_part.gd") ## 已有像素家具材质的轻量复用。
const COUNTER: Texture2D = preload("res://resources/texture/shop/shop_counter.png")
const DRINKS: Array[String] = ["tonic", "soup", "soda"]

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
	var top: float = -60.0 if kind in ["centurion","merchant","lottery","bench","machine","drink","wish"] else -44.0
	label.position = Vector2(-27,top)
	label.size = Vector2(108,48)
	if kind in ["lottery","bench","machine"]:
		label.position.x = -48
		label.size.x = 192
	# 装置外形已经表达用途，保留操作价格、人物和分支名称。
	label.visible = kind not in ["drink","map","plans","cargo"]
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
		# 哨兵原地停步，避免反复播放走路帧。
		sprite.speed_scale = 0.0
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
		fabric.set_shader_parameter("concealed_cloak", true)
		fabric.set_shader_parameter("pixel_size", preload("res://scene/ui/big_bob_merchant.gd").DETAIL_PIXEL_SIZE)
		has_npc_art = true
		_part("TradeCounter",_crop(COUNTER,Rect2(36,61,2033,621)),Rect2(-29,-17,58,22))
		ART.piece(self,"TraderLamp","lamp",Rect2(-43,-42,27,45))
		_light = ART.halo(self,Vector2(-38,-28),Vector2(28,30),ART.AMBER,0.42)
	elif kind == "bench":
		_face = ART.piece(self,"Workbench","bench",Rect2(-25,-41,50,45))
		_light = ART.halo(self,Vector2(-8,-31),Vector2(26,22),ART.AMBER,0.32)
	elif kind == "machine":
		_face = ART.piece(self,"ReconstructionTerminal","machine",Rect2(-20,-39,40,42))
		_light = ART.halo(self,Vector2(1,-28),Vector2(27,27),ART.ICE,0.32)
	elif kind == "drink":
		_face = ART.piece(self,"VendingMachine","drink",Rect2(-16,-43,32,46))
		_light = ART.halo(self,Vector2(-1,-26),Vector2(31,34),ART.ICE,0.22)
	elif kind == "lottery":
		_face = ART.piece(self,"LotteryTerminal","lottery",Rect2(-17,-44,36,47))
		_light = ART.halo(self,Vector2(-2,-37),Vector2(40,18),ART.AMBER,0.36)
		for index: int in range(3):
			var reel: Node2D = _part("Reel%d" % index,preload("res://resources/texture/rewards/originium_ingot.png"),Rect2(-11+index*6,-24,5,5))
			reel.hide()
	elif kind in ["map","plans"]:
		var large: bool = kind == "map"
		_face = ART.piece(self,"RouteMap","map",Rect2(-26,-35,52,39) if large else Rect2(-17,-21,34,25))
		if large:
			_light = ART.halo(self,Vector2(16,-23),Vector2(11,11),ART.ICE,0.56)
	elif kind == "cargo":
		ART.piece(self,"FieldStock","cargo",Rect2(-15,-22,30,26))
	elif kind == "wish":
		_face = ART.piece(self,"AbandonedSupplies","wish",Rect2(-23,-41,46,45))
		_light = ART.halo(self,Vector2(0,-34),Vector2(41,39),ART.AMBER,0.38)
	elif kind == "cage":
		ART.piece(self,"OpponentCase","projector",Rect2(-19,-11,38,16))
		_light = ART.halo(self,Vector2(0,-6),Vector2(42,20),ART.ICE,0.32)
	elif choice.begins_with("drink:"):
		var slot: int = clampi(int(choice.get_slice(":",1)),0,2)
		var width: int = [13,16,12][slot]
		_presentation = ART.piece(self,"Beverage",DRINKS[slot],Rect2(-floorf(width * 0.5),-12,width,20))
	elif choice in ["decline","page","scout_stay"]:
		_presentation = ART.piece(self,"RouteSign","sign",Rect2(-11,-21,22,25))
	elif choice.begins_with("scout:"):
		ART.piece(self,"ScoutPad","projector",Rect2(-15,-8,30,13))
	else:
		ART.piece(self,"SupplyCase","case",Rect2(-16,-16,32,21))

## 设置选择牌的真实物品或角色头像，交换双方始终用同一摆放样式。
func set_display_items(textures: Array[Texture2D]) -> void:
	for index: int in range(textures.size()):
		if textures[index] == null:
			continue
		var width: float = 14.0 if textures.size() == 1 else 11.0
		var x: float = -width/2.0 if textures.size() == 1 else -13.0+index*15.0
		var display: Node2D = _part("DisplayItem%d" % index,_trim(textures[index]),Rect2(x,-15,width,width))
		if textures.size() == 1:
			_presentation = display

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

## 只推进灯光与转轮，不改变交易时序。角色离开时脚边光标回落。
func _process(delta: float) -> void:
	glow_tick += delta
	_focus = move_toward(_focus, 1.0 if active else 0.0, delta * 8.0)
	if _presentation != null:
		_presentation.position.y = -roundf(2.0 * _focus)
	if _light != null:
		_light.visible = not spent
		_light.modulate.a = (0.15 if kind == "drink" else 0.34) + 0.08 * sin(glow_tick * 2.8) + 0.14 * _focus
	if _face != null:
		_face.modulate = Color(0.52,0.56,0.63) if spent else Color.WHITE * (1.0 + _focus * 0.11)
	if kind == "lottery":
		if spinning:
			reel_tick += delta
			_light.modulate.a = 0.45 + 0.32 * sin(reel_tick * 32.0)
		for index: int in range(3):
			var reel: Node2D = get_node("Reel%d" % index) as Node2D
			reel.visible = spinning
			reel.position.y = float((int(reel_tick * 18.0) + index) % 3 - 1)
	queue_redraw()

## 实物接地，距离最近的交互目标两侧显示收拢的青色角标。
func _draw() -> void:
	var bottle: bool = choice.begins_with("drink:")
	var width: float = 24.0 if bottle else float(SHADOW_WIDTH.get(kind, 22))
	var base: float = 8.0 if bottle else 4.0
	ART.shade(self, Vector2(0, base), width, 9.0)
	if kind == "girl":
		draw_rect(Rect2(-10,0,7,2),Color("542e32"))
		draw_rect(Rect2(-7,2,4,1),Color("542e32"))
	if _focus > 0.0:
		for side: int in [-1,1]:
			var x: float = roundf(width * 0.5 + 5.0 - _focus * 4.0) * side
			var accent: Color = Color(0.55,1.0,0.86,_focus)
			draw_rect(Rect2(x,base-1,2,6),accent)
			draw_rect(Rect2(x - 5 if side == 1 else x,base+4,7,1),accent)
