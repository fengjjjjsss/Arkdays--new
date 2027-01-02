## ===== 奖励房中央宝箱：靠近按 E / Enter 打开，打开后才生成并展开搜刮 =====
## 一到五层奖励房共用；箱体复用军用货架图集，沿用事件实物的像素采样与交互距离。
extends StaticBody2D

signal opened ## 首次打开时发出，房间据此生成清单并展示搜刮。

const PART: Script = preload("res://scene/events/event_texture_part.gd") ## 事件实物的像素家具采样部件。
const SHELF: Texture2D = preload("res://resources/texture/shop/shop_shelf.png") ## 军用货架图集。
const CASE_REGION: Rect2 = Rect2(1163, 490, 262, 122) ## 货架下层带提手的单只军用箱。
const INTERACTION_RADIUS: float = 30.0 ## 主控离箱子脚底的最大交互距离。
const FONT: Font = preload("res://resources/font/IPix.ttf") ## 世界内标签字体。
var is_open: bool = false ## 打开后只保留外观，不再响应交互。
var room: Node = null ## 所在房间，用于判断标题与剧情是否仍在播放。
var near: bool = false ## 主控在交互范围内，绘制脚标并显示提示。
var _case: Node2D = null ## 箱体贴图部件，打开后压暗。
var _label: Label = null ## 仅近身显示交互键。
var _glow_tick: float = 0.0 ## 未打开时的微光节拍。

## 在房间中央放置唯一宝箱；已打开过（清单已生成）的房间重进时保持打开外观。
static func place(target: Node2D, already_open: bool) -> Node2D:
	var existing: Node2D = target.get_node_or_null("RewardChest") as Node2D
	if existing != null:
		return existing
	var chest: Node2D = (load("res://scene/world/reward_chest.gd") as Script).new() as Node2D
	chest.name = "RewardChest"
	chest.set("is_open", already_open)
	chest.set("room", target)
	chest.position = center_of(target)
	target.add_child(chest)
	return chest

## 优先房间标注的中央陈列点，否则取出生点与出口连线中点；再就近挑一块完整的空地。
static func center_of(target: Node2D) -> Vector2:
	var desired: Vector2 = Vector2.ZERO
	var marker: Node2D = target.get_node_or_null("Checkpoints/counter") as Node2D
	var player: Node2D = target.get_node_or_null("Player") as Node2D
	var gate: Node2D = target.get_node_or_null("LevelGate") as Node2D
	if marker != null:
		desired = marker.position
	elif player != null and gate != null:
		desired = (player.position + gate.position) / 2.0
	var ground: TileMapLayer = target.get_node_or_null("GroundTileMapLayer") as TileMapLayer
	if ground == null:
		return desired
	var best: Vector2 = desired
	var score: float = INF
	var base: Vector2i = ground.local_to_map(ground.to_local(target.to_global(desired)))
	for y: int in range(base.y - 5, base.y + 6):
		for x: int in range(base.x - 5, base.x + 6):
			var clear: bool = true
			for dy: int in range(-1, 2):
				for dx: int in range(-1, 2):
					var data: TileData = ground.get_cell_tile_data(Vector2i(x + dx, y + dy))
					if data == null or data.get_collision_polygons_count(0) > 0:
						clear = false
					elif ground.tile_set.get_physics_layers_count() > 1 and data.get_collision_polygons_count(1) > 0:
						clear = false
			var candidate: Vector2 = target.to_local(ground.to_global(ground.map_to_local(Vector2i(x, y))))
			if clear and candidate.distance_squared_to(desired) < score:
				best = candidate
				score = candidate.distance_squared_to(desired)
	return best

## 脚部碰撞与事件实物一致，箱体与按键提示按脚底锚定。
func _ready() -> void:
	collision_layer = 1
	collision_mask = 0
	z_index = 3
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	var shape: CollisionShape2D = CollisionShape2D.new()
	var box: RectangleShape2D = RectangleShape2D.new()
	box.size = Vector2(30, 10)
	shape.shape = box
	add_child(shape)
	var atlas: AtlasTexture = AtlasTexture.new()
	atlas.atlas = SHELF
	atlas.region = CASE_REGION
	_case = PART.new() as Node2D
	_case.name = "SupplyChest"
	_case.call("setup", atlas, Rect2(-17, -15, 34, 16))
	add_child(_case)
	_label = Label.new()
	_label.position = Vector2(-27, -36)
	_label.size = Vector2(108, 24)
	_label.scale = Vector2(0.5, 0.5)
	_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_label.add_theme_font_override("font", FONT)
	_label.add_theme_font_size_override("font_size", 16)
	_label.add_theme_color_override("font_color", Color("d9d5c4"))
	_label.add_theme_color_override("font_outline_color", Color("15191c"))
	_label.add_theme_constant_override("outline_size", 3)
	_label.text = "E / Enter"
	_label.z_index = 4
	add_child(_label)
	_refresh()

## 只读主控位置刷新提示，不改变奖励状态。
func _process(delta: float) -> void:
	_glow_tick += delta
	var reach: bool = not is_open and in_reach()
	if reach != near:
		near = reach
		_refresh()
	queue_redraw()

## 原始输入先消费交互键，避免同一次按键同时释放角色技能。
func _input(event: InputEvent) -> void:
	if is_open or get_tree().paused or not InputActions.pressed(event, &"interact"):
		return
	if try_open():
		get_viewport().set_input_as_handled()

## 真实按键入口也供测试驱动：标题、剧情播放中或主控不在范围内时不打开。
func try_open() -> bool:
	if is_open or _presentation_playing() or not in_reach():
		return false
	is_open = true
	near = false
	_refresh()
	opened.emit()
	return true

## 只响应实际站立主控，AI队友靠近不会开箱。
func in_reach() -> bool:
	for actor: Node in get_tree().get_nodes_in_group(&"player"):
		if GameState.role_of(actor) != GameState.normalize_role(GameState.squad_controlled_role):
			continue
		if actor.get("is_downed") == true or float(actor.get("current_hp")) <= 0.0:
			continue
		return (actor as Node2D).global_position.distance_to(global_position) <= INTERACTION_RADIUS
	return false

## 房间标题与队伍剧情期间不接受开箱。
func _presentation_playing() -> bool:
	if room == null:
		return false
	var squad: Node = room.get_node_or_null("MainlineSquad")
	var ui: Node = room.get_node_or_null("UI")
	return (squad != null and bool(squad.get("cinematic"))) or (ui != null and bool(ui.get("level_intro_playing")))

## 翻开后保留原图集的箱身下半部，露出内衬；重进房间复用同一静态外观。
func _refresh() -> void:
	_label.visible = near and not is_open
	if is_open:
		var base: AtlasTexture = AtlasTexture.new()
		base.atlas = SHELF
		base.region = Rect2(CASE_REGION.position + Vector2(0, 46), CASE_REGION.size - Vector2(0, 46))
		_case.call("setup", base, Rect2(-17, -9, 34, 10))
		_case.modulate = Color(0.72, 0.73, 0.76)
		set_process(false)
		set_process_input(false)
	queue_redraw()

## 掀起的军绿色箱盖、铰链、空槽与锁扣，维持原箱宽及脚底锚点。
func _draw_lid() -> void:
	var rim: Color = Color("14191b")
	draw_rect(Rect2(-16, -23, 32, 11), rim)
	draw_rect(Rect2(-15, -22, 30, 9), Color("575c43"))
	draw_rect(Rect2(-13, -21, 26, 7), Color("272d2a"))
	draw_rect(Rect2(-12, -20, 24, 5), Color("343a32"))
	draw_rect(Rect2(-17, -13, 34, 4), rim)
	draw_rect(Rect2(-16, -12, 32, 3), Color("6d7254"))
	draw_rect(Rect2(-14, -12, 28, 2), Color("101518"))
	for x: int in [-12, 8]:
		draw_rect(Rect2(x, -24, 4, 3), rim)
		draw_rect(Rect2(x + 1, -23, 2, 1), Color("989980"))
		draw_rect(Rect2(x, -14, 4, 2), Color("81806c"))

## 阴影、未开时的微光与近身脚标；箱身取现有贴图。
func _draw() -> void:
	draw_rect(Rect2(-16, -1, 32, 4), Color(0.03, 0.04, 0.05, 0.45))
	if is_open:
		_draw_lid()
	else:
		var alpha: float = 0.45 + 0.35 * sin(_glow_tick * 3.0)
		var lift: float = floorf(fmod(_glow_tick * 6.0, 6.0))
		draw_rect(Rect2(-13, -16, 26, 1), Color(1.0, 0.84, 0.41, alpha))
		draw_rect(Rect2(-11, -19 - lift, 1, 1), Color(1.0, 0.86, 0.42, alpha))
		draw_rect(Rect2(9, -21 - fmod(lift + 3.0, 6.0), 1, 1), Color(1.0, 0.86, 0.42, alpha))
	if near:
		draw_line(Vector2(-20, 3), Vector2(-14, 3), Color("a3c5ac"), 1)
		draw_line(Vector2(14, 3), Vector2(20, 3), Color("a3c5ac"), 1)
