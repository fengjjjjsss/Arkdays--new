## ===== 第四章门状态：蓝门排队出敌、红门支援、占领与夺回 =====
extends Node2D
class_name Chapter4Door

signal ownership_changed(door: Chapter4Door, captured: bool)

@export_range(1, 16, 1) var door_columns: int = 3 ## Visual leaves share one ownership/capture counter.
@export_range(1, 16, 1) var door_rows: int = 1 ## 门叶行数，与编辑器门阵一致。
@export var gate_id: String = "" ## 本房唯一门组编号。
@export var spawn_offset: Vector2 = Vector2(0, 20) ## Authored formation staging point relative to this door.
@export var initial_blue: bool = true ## 初始红门永久作为我方起点。
@export var capture_required: int = 10 ## Support soldiers required for an ordinary gate.
@export var recapture_seconds: float = 4.0 ## 敌人在占领门旁无争夺驻留的夺回时间。
@export var spawn_interval: float = 12.0 ## 单位之间的出场间隔。
@export var support_interval: float = 20.0 ## 红门补充支援间隔。
@export var protect_radius: float = 0.0 ## 部署保护区半径的显式钉死值；0 表示按门阵几何自动推断（见 deployment_protect_radius）。
var captured: bool = false ## 初始蓝门当前是否已占领。
var support_progress: float = 0.0 ## 本轮占领进度：每名进门支援 +1（C031 降速时 +0.75）。
var recapture_progress: float = 0.0 ## 敌方连续夺回进度。
var pending_units: Array[String] = [] ## 已占领时保留待出单位。
var spawn_left: float = 3.0 ## 被占领期间冻结出敌计时。
var support_left: float = 1.0 ## 初始红门首批支援很快出场。
var _entered_support: Dictionary = {} ## 同一士兵不能被重复计数。
var _capture_locks: Array[Dictionary] = [] ## 来源独立，重复施放仅延长。
var _boss_warnings: Array[Dictionary] = [] ## 延迟夺门可见倒计时。
var _sprite: AnimatedSprite2D = null ## 沿用原红门四帧，着色器只交换红蓝。
var exit_open: bool = false ## 终局开启时只保留入口信标。
var _gate_fx: Node2D = null ## 技能标记独立叠在门叶上方。
const GATE_FX: Script = preload("res://scene/chapter4/chapter4_gate_fx.gd")
const ATLAS: Texture2D = preload("res://resources/texture/tiles_dynamic.png")
const DOOR_SHADER: Shader = preload("res://scene/effects/shaders/chapter4_door.gdshader")

## 为门组绘制配置数量的原样动态门，所有门叶共用占领状态。
func _ready() -> void:
	var editor_preview: CanvasItem = get_node_or_null("EditorPreview") as CanvasItem
	if editor_preview != null:
		editor_preview.hide()
	_clear_preview_tiles()
	add_to_group(&"chapter4_door")
	z_index = 4
	for leaf_index: int in range(door_columns * door_rows):
		var column: int = leaf_index % door_columns
		var row: int = leaf_index / door_columns
		var frames: SpriteFrames = SpriteFrames.new()
		frames.add_animation(&"door")
		frames.set_animation_speed(&"door", 4.0)
		for frame: int in range(4):
			var texture: AtlasTexture = AtlasTexture.new()
			texture.atlas = ATLAS
			texture.region = Rect2(frame * 16, 0, 16, 32)
			frames.add_frame(&"door", texture)
		var sprite: AnimatedSprite2D = AnimatedSprite2D.new()
		sprite.sprite_frames = frames
		sprite.position = Vector2((float(column) - float(door_columns - 1) * 0.5) * 16.0, (float(row) - float(door_rows - 1) * 0.5) * 16.0 - 8.0)
		var material: ShaderMaterial = ShaderMaterial.new()
		material.shader = DOOR_SHADER
		sprite.material = material
		add_child(sprite)
		sprite.play(&"door")
		if leaf_index == floori(float(door_columns * door_rows) * 0.5):
			_sprite = sprite
	_gate_fx = GATE_FX.new() as Node2D
	_gate_fx.name = "BossGateFX"
	add_child(_gate_fx)
	refresh_visual()

## 编辑器预览用的门叶瓦片（兄弟 DynamicMapDetails 上用途为 gate_* 的格子）交给真门接管：入场即擦掉本门组门叶所在格。
func _clear_preview_tiles() -> void:
	var parent: Node = get_parent()
	var details: TileMapLayer = parent.get_node_or_null("DynamicMapDetails") as TileMapLayer if parent != null else null
	if details == null or details.tile_set == null or details.tile_set.get_custom_data_layers_count() == 0:
		return
	for leaf_index: int in range(door_columns * door_rows):
		var column: int = leaf_index % door_columns
		var row: int = leaf_index / door_columns
		## 门叶中心比门组原点高 8 px，取门叶上半格内一点，避开格线取整歧义。
		var leaf: Vector2 = Vector2((float(column) - float(door_columns - 1) * 0.5) * 16.0, (float(row) - float(door_rows - 1) * 0.5) * 16.0 - 7.0)
		var cell: Vector2i = details.local_to_map(details.to_local(to_global(leaf)))
		var data: TileData = details.get_cell_tile_data(cell)
		if data != null and str(data.get_custom_data_by_layer_id(0)).begins_with("gate_"):
			details.erase_cell(cell)

## 蓝门出怪计时仅在敌方拥有时推进，占领不会丢掉队列。
func pop_due_unit(delta: float) -> String:
	if not initial_blue or captured or pending_units.is_empty():
		return ""
	spawn_left -= delta
	if spawn_left > 0.0:
		return ""
	spawn_left = maxf(spawn_interval, 0.1)
	return pending_units.pop_front()

## 初始红门与被占领蓝门都补充支援，夺回后马上停止补充。
func support_due(delta: float) -> bool:
	if initial_blue and not captured:
		return false
	support_left -= delta
	if support_left > 0.0:
		return false
	support_left = maxf(support_interval, 0.1)
	return true

## All visible leaves are entrances; a wide door is not a point at its center.
func contains_support_entrance(point: Vector2) -> bool:
	var half_width: float = float(door_columns) * 8.0
	var extra_height: float = float(door_rows - 1) * 8.0
	return Rect2(-half_width, -23.0 - extra_height, half_width * 2.0, 46.0 + extra_height * 2.0).has_point(to_local(point))

## Test the nearest actual leaf, retaining walls between the soldier and entrance.
func support_entrance_point(point: Vector2) -> Vector2:
	var half_width: float = maxf(0.0, float(door_columns - 1) * 8.0)
	var half_height: float = maxf(0.0, float(door_rows - 1) * 8.0)
	return to_global(Vector2(clampf(to_local(point).x, -half_width, half_width), clampf(to_local(point).y, -half_height, half_height)))

## 大门判定只看门阵真实跨度：竖向 2 列×10 行与横向 4 列×1 行同等算大门。
## 不能用单边列数推断——中央两扇红门正是 2 列×10 行，按“列数大于 3”判会得到恒假。
func wide_entrance() -> bool:
	return door_rows >= 2 or door_columns >= 4

## 入门矩形的外接圆半径（含节点缩放）：与 contains_support_entrance 同一矩形，只做支援入门预筛。
## 3 列×1 行 ≈ 33.2px；2 列×10 行 ≈ 96.3px。
func entrance_half_extent() -> float:
	var half_width: float = float(door_columns) * 8.0
	var half_height: float = 23.0 + float(door_rows - 1) * 8.0
	var scale: float = maxf(absf(global_scale.x), absf(global_scale.y))
	return sqrt(half_width * half_width + half_height * half_height) * scale

## 支援进门预筛半径：与 contains_support_entrance 同一矩形外接圆 × global_scale。
## 预筛只是加速，几何必须与最终入口同源，否则站在竖向门外侧门叶上的士兵会被提前筛掉。
func support_prefilter_reach() -> float:
	return entrance_half_extent()

## 部署保护区半径：显式 protect_radius 优先，否则大门取 wide、小门取 small。
## 默认半径由调用方配置提供；宽门分类独立于支援入口的几何预筛半径。
func deployment_protect_radius(small: float, wide: float) -> float:
	if protect_radius > 0.0:
		return protect_radius
	return wide if wide_entrance() else small

## 士兵真正进入蓝门时计数并由调用方移除，返回是否接受此士兵。
func accept_support(instance_id: int) -> bool:
	if not initial_blue or captured or _entered_support.has(instance_id):
		return false
	_entered_support[instance_id] = true
	if capture_is_locked():
		refresh_visual()
		return true
	support_progress += CollectibleCatalog.capture_progress_per_support()
	if support_progress + 0.0001 >= float(maxi(capture_required, 1)):
		captured = true
		recapture_progress = 0.0
		support_left = support_interval
		refresh_visual()
		ownership_changed.emit(self, true)
	else:
		refresh_visual()
	return true

## 已占领门只有敌方驻留且没有我方争夺时累计夺回；中断即重置。
func advance_recapture(delta: float, hostile_present: bool, friendly_present: bool) -> void:
	if not initial_blue or not captured:
		return
	recapture_progress = recapture_progress + delta if hostile_present and not friendly_present else 0.0
	if recapture_progress >= maxf(recapture_seconds, 0.1):
		captured = false
		support_progress = 0.0
		recapture_progress = 0.0
		_entered_support.clear()
		refresh_visual()
		ownership_changed.emit(self, false)
	else:
		refresh_visual()

## 重试创建新门；本方法只用于同一房状态验证及未来存档接口。
func capture_state() -> Dictionary:
	return {"captured": captured, "progress": support_progress, "recapture": recapture_progress,
		"pending": pending_units.duplicate(), "spawn_left": spawn_left, "support_left": support_left}

## 更新动态门颜色与人数，初始红门不用占领显示。
func refresh_visual() -> void:
	queue_redraw()
	if is_instance_valid(_gate_fx):
		var state: Dictionary = gate_fx_state()
		_gate_fx.call("set_gate_state", door_columns, state["warnings"], state["locks"])
	for child: Node in get_children():
		if child is AnimatedSprite2D:
			var sprite: AnimatedSprite2D = child as AnimatedSprite2D
			(sprite.material as ShaderMaterial).set_shader_parameter(&"blue", initial_blue and not captured)

## 支援入门按实际占领量显示，保留小数进度；夺回则反向侵蚀红条。
func control_ratio() -> float:
	if captured:
		return 1.0 - clampf(recapture_progress / maxf(0.1, recapture_seconds), 0.0, 1.0)
	return clampf(support_progress / float(maxi(capture_required, 1)), 0.0, 1.0)

## 蓝门分格表示占领，红门双箭头指示支援。封锁和夺门由上层护盾与倒计时弧表示。
func _draw() -> void:
	if exit_open:
		return
	var y: float = -32.0 - 8.0 * (door_rows - 1)
	if not initial_blue or (captured and recapture_progress <= 0.0):
		for x: float in [-4.0, 4.0]:
			var tip: Vector2 = Vector2(x, y + 3)
			draw_polyline(PackedVector2Array([tip + Vector2(-3, -3), tip, tip + Vector2(3, -3)]), Color("#ffad8a"), 2.0)
		return
	var width: float = clampf(door_columns * 16.0, 32.0, 80.0)
	var corner: Vector2 = Vector2(-width * 0.5, y)
	var edge: Color = Color("#18202c")
	draw_rect(Rect2(corner - Vector2.ONE, Vector2(width + 2, 5)), edge)
	draw_rect(Rect2(corner, Vector2(width, 3)), Color("#689fd5") if captured else Color("#355177"))
	draw_rect(Rect2(corner, Vector2(width * control_ratio(), 3)), Color("#ff9070"))
	if not captured and capture_required <= width / 3.0:
		for index: int in range(1, capture_required):
			draw_rect(Rect2(corner + Vector2(roundf(width * index / capture_required), 0), Vector2(1, 3)), edge)

## 星熊锁门保留占领进度，重复同来源只延长持续时间。
func lock_capture(source: Node, duration: float) -> void:
	for lock: Dictionary in _capture_locks:
		if (lock["source"] as WeakRef).get_ref() == source:
			lock["left"] = maxf(float(lock["left"]), duration)
			lock["visual_duration"] = maxf(float(lock.get("visual_duration", lock["left"])), duration)
			refresh_visual()
			return
	_capture_locks.append({"source":weakref(source), "left":duration, "visual_duration":duration})
	refresh_visual()

## 锁定期间进门仍返回接受，调用方移除士兵但不会增长人数。
func capture_is_locked() -> bool:
	for lock: Dictionary in _capture_locks:
		var source: Node = (lock["source"] as WeakRef).get_ref() as Node
		if is_instance_valid(source) and source.get("is_dead") != true and float(lock["left"]) > 0.0:
			return true
	return false

## 所有门技能随房间暂停，不建立无法撤销的异步计时器。
func advance_capture_locks(delta: float) -> void:
	for entries: Array in [_capture_locks, _boss_warnings]:
		for index: int in range(entries.size()-1, -1, -1):
			var source: Node = (entries[index]["source"] as WeakRef).get_ref() as Node
			entries[index]["left"] = float(entries[index]["left"]) - delta
			if not is_instance_valid(source) or source.get("is_dead") == true or float(entries[index]["left"]) <= 0.0:
				entries.remove_at(index)
	refresh_visual()

## 夺门技能统一恢复一整组门叶；未被占领的门保留已有占领进度。
func restore_enemy_control() -> void:
	if not initial_blue or not captured:
		return
	captured = false
	support_progress = 0.0
	recapture_progress = 0.0
	_entered_support.clear()
	refresh_visual()
	ownership_changed.emit(self, false)

## 显示来源的夺门读条；同来源只有一个倒计时。
func set_boss_warning(source: Node, duration: float) -> void:
	cancel_boss_warning(source)
	_boss_warnings.append({"source":weakref(source), "left":duration, "visual_duration":duration})
	refresh_visual()

## 施法完成或取消只移除对应来源的夺门警示。
func cancel_boss_warning(source: Node) -> void:
	for index: int in range(_boss_warnings.size()-1, -1, -1):
		if (_boss_warnings[index]["source"] as WeakRef).get_ref() == source:
			_boss_warnings.remove_at(index)
	refresh_visual()

## Boss死亡立即撤销其锁门和读条，其他Boss的锁不受影响。
func cancel_boss_effects(source: Node) -> void:
	cancel_boss_warning(source)
	for index: int in range(_capture_locks.size()-1, -1, -1):
		if (_capture_locks[index]["source"] as WeakRef).get_ref() == source:
			_capture_locks.remove_at(index)
	refresh_visual()

## 只读技能视觉快照，来源独立；死亡来源即使尚未清理也不绘制。
func gate_fx_state() -> Dictionary:
	var warnings: Array[Dictionary] = []
	var locks: Array[Dictionary] = []
	for pair: Array in [[_boss_warnings, warnings], [_capture_locks, locks]]:
		for entry: Dictionary in pair[0]:
			var source: Node = (entry["source"] as WeakRef).get_ref() as Node
			if not is_instance_valid(source) or source.get("is_dead") == true or float(entry["left"]) <= 0.0:
				continue
			(pair[1] as Array).append({"source_id":source.get_instance_id(), "left":float(entry["left"]), "duration":float(entry.get("visual_duration", entry["left"]))})
	return {"warnings":warnings, "locks":locks}
