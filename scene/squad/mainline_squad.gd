extends Node

## ===== 正式主线双人：剧情、主控、队形、救援、HUD与跨房状态 =====
const COMBAT_FEEDBACK: Script = preload("res://scene/effects/combat_feedback.gd")
const MAINLINE_CAMERA_ZOOM: Vector2 = Vector2(2.25, 2.25) ## 从1-1起统一拉近，镜头跟随当前主控。
const RESCUE_DURATION: float = 3.5
const RESCUE_DECAY_DELAY: float = 2.0
const RESCUE_DECAY_RATE: float = 0.2
const RESCUE_SEGMENTS: int = 2 ## 救援条分段数；已完成的段不受离开衰减影响。
const INTRO_LINES: DialogueScript = preload("res://resources/dialogue/intro.tres")
const OUTRO_LINES: DialogueScript = preload("res://resources/dialogue/outro.tres")
const TUTORIAL_LINES: DialogueScript = preload("res://resources/dialogue/tutorial.tres")
const PORTRAITS: Script = preload("res://scene/ui/squad_portraits.gd")
const HUD_ICONS: Script = preload("res://scene/ui/squad_hud_icons.gd")
const SKULL_FRAMES: SpriteFrames = preload("res://resources/animation/reunion/reunion_skullshatterer_frames.tres")
const CANAL_W_REPLY: DialogueScript = preload("res://resources/dialogue/canal_w_reply.tres")
## 打庞贝之前的备战房：**只有 W 一个人在场**（弑君者是在庞贝那场才遇到 W 的），
## 由她介绍这间房（效果 = 本局全局增益）并引导玩家拿第三个「小丑盒子」。
const POMPEII_REWARD: DialogueScript = preload("res://resources/dialogue/pompeii_reward.tres")
const SKULL_OUTRO: DialogueScript = preload("res://resources/dialogue/skull_outro.tres")
## 百夫长（末关Boss）对白头像：用其正式 anim 首帧，不入队故不挂 speaker。
const CENTURION_FRAMES: SpriteFrames = preload("res://resources/animation/sarkaz/enemy_sarkaz_centurion_frames.tres")
## 2-1 开场：交代目标与招募缘由（碎骨/弑君者/W 三人多说话人）。
const CH3_INTRO: DialogueScript = preload("res://resources/dialogue/ch3_intro.tres")
## 2-8 开场：W 与百夫长的三句对峙。
const CH3_BOSS_INTRO: DialogueScript = preload("res://resources/dialogue/ch3_boss_intro.tres")
## 战斗模式 2-8 不灭旗帜开场：W 与哨兵的两句对峙。
const CH3_SENTINEL_INTRO: DialogueScript = preload("res://resources/dialogue/ch3_sentinel_intro.tres")
## 哨兵对白头像：持旗者正面行走首帧上半身。
const SENTINEL_FRAMES: SpriteFrames = preload("res://resources/animation/sarkaz/enemy_sarkaz_sentinel_frames.tres")
## 战斗模式 2-8 马拉松大赛开场：W 与“冠军”穿刺手的两句对白。
const CH3_PIERCER_INTRO: DialogueScript = preload("res://resources/dialogue/ch3_piercer_intro.tres")
## 穿刺手对白头像：侧面行走首帧上半身。
const PIERCER_FRAMES: SpriteFrames = preload("res://resources/animation/sarkaz/enemy_sarkaz_piercer_frames.tres")
## 2-1/2-2 的三人作战技巧提示（弑君者带操作为主，碎骨补高台与架枪）。
const CH3_HINT_SANDRIDGE: DialogueScript = preload("res://resources/dialogue/ch3_hint_sandridge.tres")
const CH3_HINT_QUARRY: DialogueScript = preload("res://resources/dialogue/ch3_hint_quarry.tres")
## 1-7 之后补给房：碎骨自我介绍双形态与高台操作（选完道具后播）。
const SKULL_TUTORIAL: DialogueScript = preload("res://resources/dialogue/skull_tutorial.tres")
const HINT_FLOOR2_STREET: DialogueScript = preload("res://resources/dialogue/hint_floor2_street.tres")
const HINT_FLOOR2_CANAL: DialogueScript = preload("res://resources/dialogue/hint_floor2_canal.tres")
var _half_heart: Texture2D = null
var active: bool = false
var members: Array[Node2D] = []
var controlled_index: int = 0
var formation: String = "spread"
var support_order: String = "attack" ## 我方小兵号令：attack 进攻 / defend 防守（长按F切换）。
const ORDER_HOLD_SECONDS: float = 0.45 ## 长按F达到此时长切换号令；未达到时松开才切换阵型。
var _order_hold: float = -1.0 ## F已按住秒数；-1 表示未按住。
var _order_hold_fired: bool = false ## 本次按住已切换过号令，松开不再切阵型。
var player_autoplay: bool = false ## F1沿用各角色策略托管，避免另挂重复控制器。
var failed: bool = false
var cinematic: bool = true
var phase: String = "intro"
var _room: Node2D = null
var _map_name: String = ""
var _spawner: Node = null
var _gate: Node = null
var _ui: Node = null
var _ais: Array[Node] = []
var _dialogue: Node = null
var _barks: Node = null
var _camera: Camera2D = null
var _control_marker: Node2D = null
var _overlay: Node2D = null
var _hud: CanvasLayer = null
var _markers: Array[TextureRect] = [] ## 主控标记（代码绘制的三角，字体里没有 ▶ 字形）。
var _downed_overlays: Array[ColorRect] = [] ## 倒地时盖在头像上的半透明红，逐帧闪烁。
var _skill_cells: Array = [] ## 每个角色一行的储能格（Array[TextureRect]）。
var _skill_infinity: Array[TextureRect] = [] ## 每行的无限符号，与储能格互斥显示。
var _marker_texture: Texture2D = null
var _cell_on_texture: Texture2D = null
var _cell_off_texture: Texture2D = null
var _infinity_texture: Texture2D = null ## 无限符号（字体没有 ∞ 字形，用代码画）
var _hud_time: float = 0.0 ## 只会用于倒地红闪的相位。
var _heart_rows: Array = []
var _shield_rows: Array = []
var _shield_full_texture: Texture2D = null ## 满格盾图（护盾是伤害池，HUD 需要满/半两种）
var _shield_half_atlas: AtlasTexture = null ## 半格盾图（同图左半，懒建一次）
var _orders: Control = null
var _order_pulse: Tween
var _order_key: String = "" ## 阵型与行军状态变化时重绘。
var _rescue_states: Dictionary = {}
var _downed_bounds: Dictionary = {}
var rescue_progress: float = 0.0
var _frozen: Dictionary = {}
var _hint_lines: Array[String] = []
var _hint_pending: bool = false
var _hint_exchange: Array[Dictionary] = [] ## 章三多说话人技巧提示；非空时优先于 _hint_lines。
var _reward_pending: bool = false
var _combat_cleared: bool = false
var _pocket_watch_left: float = 0.0 ## C040全队共用窗口；切换仅转交剩余保护，不续时。
var _away_members: Array[Node2D] = [] ## 先行一步暂离的队员节点：不在members、不受控也不参战，仅供对白取头像。
var misha: Node2D = null ## 第五层随队的米莎；不在场时为空。
const MISHA_SEIZED_LINE: String = "米莎！！" ## 米莎被掳走时碎骨的示警。
const MISHA_SEIZED_NOTICE: String = "米莎被掳走了，拦住他们！" ## 同时显示的提示，碎骨倒地时也能看到。

## 在父房间_enter_tree调用，替换尚未_ready的W，控制原波次首次启动。
func prepare_room(room: Node2D) -> void:
	_room = room
	_map_name = RunMode.content_scene(room.scene_file_path).get_file().get_basename()
	if _map_name.begins_with("chapter4_shop_floor") and not _map_name.ends_with("floor4"):
		_map_name = "chapter3_shop" if _map_name.ends_with("floor3") else "floor2_shop" if _map_name.ends_with("floor2") else "floor1_shop"
	if _map_name.begins_with("floor2_") or _map_name.begins_with("chapter3_") or _map_name.begins_with("chapter4_") or _map_name.begins_with("chapter5_") or _map_name.begins_with("layer3_"):
		var room_camera: Camera2D = room.get_node_or_null("Player/Camera2D") as Camera2D
		if room_camera != null:
			room_camera.zoom = MAINLINE_CAMERA_ZOOM
			## 第五层战斗图与Boss场地出生点靠近地图边缘，保持主控处于画面中心；初始房、商店、奖励与事件房是小型安全房，保留边界。
			var small_room: bool = _map_name == "chapter5_start" or _map_name.begins_with("chapter5_shop_") or _map_name.begins_with("chapter5_reward_") or _map_name.begins_with("chapter5_event_")
			if _map_name.begins_with("chapter5_") and not small_room:
				room_camera.limit_enabled = false
	var supported: bool = _map_name == "floor1_reward" or _map_name.begins_with("floor1_event_") or _map_name == "pompeii_reward" \
		or _map_name.begins_with("floor2_") or _map_name.begins_with("chapter3_") or _map_name.begins_with("chapter4_") \
		or _map_name.begins_with("chapter5_") or _map_name.begins_with("layer3_") ## 第五层与战斗模式第三层门战图同样是三人小队。
	## 战斗模式三人组出发：第一层各房同样安装正式队伍。
	if RunMode.is_battle() and _map_name.begins_with("floor1_"):
		supported = true
	if RunMode.is_battle() or _map_name.begins_with("chapter3_") or _map_name.begins_with("chapter4_") or _map_name.begins_with("chapter5_"):
		GameState.kingslayer_unlocked = true
		GameState.skullshatterer_unlocked = true
	elif _map_name.begins_with("floor2_"):
		## W 的小丑盒子不再靠"进入第二章"解锁：奖励房拿到 惊喜I 才有（用户口径）
		pass
	## 庞贝前的备战房在"弑君者还没入队"时也要有队伍节点：不然 W 的剧情引导没人播
	## （这和 map4 同期，同样是"剧情先演、入队在后"）。
	active = _map_name == "floor1_4" or _map_name == "pompeii_reward" \
		or supported and GameState.kingslayer_unlocked
	if not active:
		return
	var player: Node = room.get_node_or_null("Player")
	if player == null:
		active = false
		return
	player.set_script(load("res://scene/actors/squad_actor.gd"))
	player.set("role_id", "w")
	player.set("squad_manager", self)
	player.set_physics_process(false)
	_spawner = room.get_node_or_null("WaveSpawner")
	if _spawner != null:
		_spawner.set("enabled", false)
		_spawner.set_process(false)
	formation = GameState.squad_formation
	support_order = GameState.squad_support_order

## 等房间子节点全部就绪后安装队友与共享UI。
func _ready() -> void:
	process_physics_priority = -20
	_initialize.call_deferred()

## 初始化实际角色与导航；出生位置只选择真实可走地板。
func _initialize() -> void:
	## 换房时旧房可能在延迟初始化前就已离树，不能再创建队员或连接HUD。
	if not is_inside_tree() or not is_instance_valid(_room) or _room.is_queued_for_deletion():
		return
	var w: Node2D = _room.get_node("Player") as Node2D
	members.append(w)
	## 庞贝前的备战房：**弑君者还没登场**——她是在庞贝（map4）那场才遇到 W 的，
	## 所以这一房只有 W 一人（队伍节点仍然存在，只为承载 W 的剧情对话）。
	var king: Node2D = null
	if _map_name != "pompeii_reward" or GameState.kingslayer_unlocked:
		king = load("res://scene/player.tscn").instantiate() as Node2D
		king.set_script(load("res://scene/actors/squad_actor.gd"))
		king.name = "Kingslayer"
		king.set("role_id", "kingslayer")
		king.set("squad_manager", self)
		_room.add_child(king)
		members.append(king)
	if GameState.skullshatterer_unlocked:
		_create_skull()
	## 先行一步：在外的队员留在场景但完全离场；到达归队点时结清账目并正常入场。
	var away_role: String = GameState.scout_away_role()
	if not away_role.is_empty() and EventTransactions.scout_returns_here(_room.scene_file_path):
		EventTransactions.scout_return(_room.scene_file_path)
		away_role = ""
	for member: Node2D in members.duplicate():
		if not away_role.is_empty() and members.size() > 1 and GameState.normalize_role(str(member.get("role_id"))) == GameState.normalize_role(away_role):
			members.erase(member)
			_park_member(member)
	for member: Node2D in members:
		GameState.restore_squad_member(member)
		member.set("squad_manager", self)
		member.set_physics_process(false)
		member.connect("member_downed", _on_member_downed)
		member.connect("member_revived", _on_member_revived)
		member.connect("pickup_received", _show_notice)
		var path: String = "res://scene/squad/squad_ai.gd" if member.get("role_id") == "w" else "res://scene/squad/skull_ai.gd" if member.get("role_id") == "skullshatterer" else "res://scene/squad/kingslayer_ai.gd"
		var ai: Node = load(path).new()
		ai.set("target_body", member)
		ai.set("squad_manager", self)
		ai.set("enabled", false)
		add_child(ai)
		_ais.append(ai)
	w.call("apply_collectible_room_shields", members)
	_gate = _room.get_node_or_null("LevelGate")
	_ui = _room.get_node_or_null("UI")
	_dialogue = load("res://scene/squad/squad_dialogue.gd").new()
	_dialogue.set("hold_to_skip", true)
	add_child(_dialogue)
	_dialogue.connect("finished", _finish_story)
	_barks = load("res://scene/squad/squad_barks.gd").new()
	add_child(_barks)
	_barks.call("bind_members", members)
	_control_marker = load("res://scene/ui/squad_control_marker.gd").new() as Node2D
	_control_marker.name = "ControlFootMarker"
	_control_marker.set("squad_manager", self)
	_room.add_child(_control_marker)
	_room.move_child(_control_marker, w.get_index())
	if _map_name == "floor1_reward" and RunMode.is_story():
		_build_floor_hints()
	_overlay = Node2D.new()
	_overlay.z_index = 10
	_room.add_child(_overlay)
	_overlay.draw.connect(_draw_markers)
	_camera = w.get_node_or_null("Camera2D") as Camera2D
	if _camera != null:
		_camera.reparent(_room)
	_build_hud()
	if _spawner != null:
		_spawner.connect("all_waves_cleared", _on_all_waves_cleared)
		_spawner.connect("wave_started", _on_wave_started)
	controlled_index = 0
	if _map_name != "floor1_4":
		for index: int in range(members.size()):
			if GameState.normalize_role(str(members[index].get("role_id"))) == GameState.normalize_role(GameState.squad_controlled_role):
				controlled_index = index
	_select_member(controlled_index)
	for index: int in range(2):
		await get_tree().physics_frame
		if not is_inside_tree() or _room.is_queued_for_deletion():
			return
	w.global_position = _safe_spawn(w.global_position)
	var desired: Vector2 = w.global_position + Vector2(32, 0)
	if _map_name == "floor1_4":
		var ground: TileMapLayer = _room.get_node_or_null("GroundTileMapLayer") as TileMapLayer
		if ground != null:
			var used: Rect2i = ground.get_used_rect()
			desired = ground.to_global(ground.map_to_local(used.position + used.size / 2))
	## W以外的在场队员依次落在右侧与左侧；备战房弑君者为null，先行一步的队员不占落点。
	var partners: Array[Node2D] = []
	for member: Node2D in members:
		if member != w:
			partners.append(member)
	if not partners.is_empty():
		partners[0].global_position = _safe_spawn(desired)
	if partners.size() > 1:
		partners[1].global_position = _safe_spawn(w.global_position + Vector2(-32, 0))
	_install_misha()
	if king != null and _map_name == "floor1_4" and w.global_position.distance_to(king.global_position) < 24.0:
		w.global_position = _safe_spawn(king.global_position + Vector2(-48, 0))
	if _camera != null:
		_camera.global_position = members[controlled_index].global_position
		## 入场安全落点确定后立即对齐，不从旧位置滑入；标题期间房间停止处理，镜头必须此刻落在主控身上。
		_camera.reset_smoothing()
		_camera.force_update_scroll()
	GameState.capture_squad_checkpoint(members, str(members[controlled_index].get("role_id")))
	await _present_scout_boss_loot()
	if not is_inside_tree() or failed:
		return
	if _map_name == "floor1_4":
		phase = "title"
		if _ui != null and bool(_ui.get("level_intro_playing")):
			await _ui.level_intro_finished
		if not is_inside_tree() or failed:
			return
		## 战斗模式庞贝房暂不播招募对白，直接开战（新版本庞贝另行设计）。
		if RunMode.is_battle():
			_start_combat()
		else:
			_begin_story(_texts_of(INTRO_LINES), "intro")
	elif _map_name == "floor1_reward":
		## 双人操作教学剧情模式每局播放；战斗模式跳过，直接进入补给房的正常流程。
		if _guide_seen("tutorial"):
			_start_combat()
		else:
			_begin_story(_texts_of(TUTORIAL_LINES), "tutorial")
	elif _map_name == "pompeii_reward":
		## 备战房：W 先介绍房间并引导选小丑盒子，剧情结束后由 _finish_story 去开池子。
		if _ui != null and bool(_ui.get("level_intro_playing")):
			await _ui.level_intro_finished
			if not is_inside_tree() or failed:
				return
		_begin_story([], "pompeii_reward")
	else:
		if _ui != null and bool(_ui.get("level_intro_playing")):
			await _ui.level_intro_finished
			if not is_inside_tree() or failed:
				return
		if _map_name == "chapter3_sandridge" and not (load("res://scene/systems/campaign_dialogue.gd") as Script).call("has_seen", "ch3_intro"):
			_begin_story([], "ch3_intro")
			return
		if _map_name == "chapter3_heart":
			_begin_story([], "ch3_boss_intro")
			return
		if _map_name == "chapter3_sentinel":
			_begin_story([], "ch3_sentinel_intro")
			return
		if _map_name == "chapter3_piercer":
			_begin_story([], "ch3_piercer_intro")
			return
		_start_combat()
		if _map_name == "floor2_street":
			_hint_lines.assign(_texts_of(HINT_FLOOR2_STREET))
		elif _map_name == "floor2_canal":
			_hint_lines.assign(_texts_of(HINT_FLOOR2_CANAL))
		elif _map_name == "chapter3_sandridge":
			_hint_exchange.assign(_table_of(CH3_HINT_SANDRIDGE))
		elif _map_name == "chapter3_quarry":
			_hint_exchange.assign(_table_of(CH3_HINT_QUARRY))
		_hint_pending = (not _hint_lines.is_empty() or not _hint_exchange.is_empty()) and not _guide_seen(_hint_guide_id())
		if _hint_pending:
			_show_entry_hint()

## 先行队员已恢复原状态，标题结束后先展示带回奖励；关闭前不启动Boss波次或战前对白。
func _present_scout_boss_loot() -> void:
	var loot_key: String = EventTransactions.scout_boss_loot_here(_room.scene_file_path)
	if loot_key.is_empty() or not Chapter4Events.has_unclaimed(loot_key):
		return
	while is_inside_tree() and _ui != null and bool(_ui.get("level_intro_playing")):
		await get_tree().process_frame
	if not is_inside_tree():
		return
	var loot_ui: Chapter4LootUI = Chapter4LootUI.new()
	loot_ui.name = "ScoutLootUI"
	loot_ui.room_key = loot_key
	loot_ui._room = _room
	_room.add_child(loot_ui)
	_show_notice(EventTransactions.scout_return_notice())
	loot_ui.present_after_clear("", false)
	while is_inside_tree() and is_instance_valid(loot_ui) and (loot_ui.presentation_busy or loot_ui.phase != "closed"):
		await get_tree().process_frame

## 第五层正式路线且碎骨在场时，米莎落在碎骨身边入场。
func _install_misha() -> void:
	var skull: Node2D = _speaker_for("skullshatterer")
	if skull == null or not members.has(skull) or not MishaState.present():
		return
	misha = load("res://scene/squad/misha_actor.gd").new() as Node2D
	misha.set("squad_manager", self)
	_room.add_child(misha)
	misha.global_position = _safe_spawn(skull.global_position + Vector2(-16, 12))
	_barks.call("bind_misha", misha)

## 米莎被掳走：碎骨喊话示警，提示条同步显示。
func alert_misha_seized() -> void:
	var skull: Node2D = _speaker_for("skullshatterer")
	if skull != null:
		_barks.call("shout", skull, MISHA_SEIZED_LINE)
	_show_notice(MISHA_SEIZED_NOTICE)

## 圆形World碰撞与地板双校验，队友不在墙体或缺失地板出生。
func _safe_spawn(desired: Vector2) -> Vector2:
	var ground: TileMapLayer = _room.get_node_or_null("GroundTileMapLayer") as TileMapLayer
	var circle: CircleShape2D = CircleShape2D.new()
	circle.radius = 6.0
	var query: PhysicsShapeQueryParameters2D = PhysicsShapeQueryParameters2D.new()
	query.shape = circle
	query.collision_mask = 17
	query.collide_with_areas = false
	for radius: int in range(0, 13):
		for y: int in range(-radius, radius + 1):
			for x: int in range(-radius, radius + 1):
				if maxi(absi(x), absi(y)) != radius:
					continue
				var point: Vector2 = desired + Vector2(x, y) * 8.0
				if ground != null and ground.get_cell_source_id(ground.local_to_map(ground.to_local(point))) < 0:
					continue
				query.transform = Transform2D(0.0, point)
				if _room.get_world_2d().direct_space_state.intersect_shape(query, 1).is_empty():
					return point
	return members[0].global_position

## DialogueScript -> 单人台词数组。speaker 留空即用默认说话人，这里只取文本。
func _texts_of(script: DialogueScript) -> Array[String]:
	var out: Array[String] = []
	if script != null:
		for line: DialogueLine in script.lines:
			out.append(line.text)
	return out

## DialogueScript -> 多说话人台词表（{"name","text"}），交给 _exchange_from() 解析头像。
func _table_of(script: DialogueScript) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if script != null:
		for line: DialogueLine in script.lines:
			out.append({"name": line.speaker, "text": line.text})
	return out

## 开始剧情时冻结战斗节点，不暂停整个树，UI暂停菜单仍可用。
func _begin_story(lines: Array[String], story_phase: String) -> void:
	phase = story_phase
	cinematic = true
	_barks.call("set_enabled", false)
	_freeze_combat()
	var exchange: Array[Dictionary] = []
	## 单人队伍（如庞贝前的备战房）时默认说话人回退到 W，避免 members[1] 越界。
	var default_speaker: Node2D = members[1] if members.size() > 1 else members[0]
	var default_name: String = "弑君者" if members.size() > 1 else "W"
	for text: String in lines:
		exchange.append({"text": text, "speaker": default_speaker, "name": default_name})
	if story_phase == "hint" and _map_name == "floor2_canal":
		var canal_reply: Array[Dictionary] = _exchange_from(_table_of(CANAL_W_REPLY))
		if not canal_reply.is_empty():
			exchange.append(canal_reply[0])
	elif story_phase == "skull_outro":
		exchange.clear()
		for entry: Dictionary in _table_of(SKULL_OUTRO):
			var line: Dictionary = entry.duplicate()
			if line["name"] == "碎骨":
				line["frames"] = SKULL_FRAMES
			elif members.size() > 1:
				line["speaker"] = members[0] if line["name"] == "W" else members[1]
			else:
				line["speaker"] = members[0]
				line["name"] = "W"
			exchange.append(line)
	elif story_phase == "ch3_intro":
		exchange = _exchange_from(_table_of(CH3_INTRO))
	elif story_phase == "ch3_boss_intro":
		exchange = _exchange_from(_table_of(CH3_BOSS_INTRO))
	elif story_phase == "ch3_sentinel_intro":
		exchange = _exchange_from(_table_of(CH3_SENTINEL_INTRO))
	elif story_phase == "ch3_piercer_intro":
		exchange = _exchange_from(_table_of(CH3_PIERCER_INTRO))
	elif story_phase == "hint_exchange":
		exchange = _exchange_from(_hint_exchange)
	elif story_phase == "pompeii_reward":
		exchange = _exchange_from(_table_of(POMPEII_REWARD))
	elif story_phase == "skull_tutorial":
		exchange = _exchange_from(_table_of(SKULL_TUTORIAL))
	_dialogue.call("play_exchange", exchange)
	if story_phase == "tutorial":
		var panel: Node = _ui.get_node_or_null("RewardChoices") if _ui != null else null
		if panel is Control:
			(panel as Control).hide()

## 多说话人台词表 → 对话交换表：W/弑君者/碎骨用现有队员节点，百夫长用其动作帧头像。
## 队员还没入队/人数不足时（如庞贝前的备战房只有 W 可控）**回退到 W**，不留下空说话人，
## 否则 `members[1]` 会直接索引越界。
func _exchange_from(table: Array[Dictionary]) -> Array[Dictionary]:
	var exchange: Array[Dictionary] = []
	for entry: Dictionary in table:
		var line: Dictionary = entry.duplicate()
		match str(line.get("name", "")):
			"W":
				line["speaker"] = _speaker_for("w")
				line["name"] = "W"
			"弑君者":
				var king_speaker: Node2D = _speaker_for("kingslayer")
				if king_speaker != null:
					line["speaker"] = king_speaker
					line["name"] = "弑君者"
				else:
					line["speaker"] = members[0]
					line["name"] = "W"
			"碎骨":
				var skull_speaker: Node2D = _speaker_for("skullshatterer")
				if skull_speaker != null:
					line["speaker"] = skull_speaker
					line["name"] = "碎骨"
				else:
					line["frames"] = SKULL_FRAMES
			"百夫长":
				line["frames"] = CENTURION_FRAMES
			"哨兵":
				line["frames"] = SENTINEL_FRAMES
			"穿刺手":
				line["frames"] = PIERCER_FRAMES
		exchange.append(line)
	return exchange

## 对白按角色取说话人：在场队员优先，其次是先行一步的暂离节点；尚未入队返回null。
func _speaker_for(role: String) -> Node2D:
	for member: Node2D in members + _away_members:
		if GameState.normalize_role(str(member.get("role_id"))) == GameState.normalize_role(role):
			return member
	return null

## 离场：保留节点与携带状态，但隐藏、停处理并退出队伍分组和碰撞，敌人、拾取与藏品都不再看到它。
func _park_member(member: Node2D) -> void:
	member.set("is_controlled", false)
	member.set("velocity", Vector2.ZERO)
	member.hide()
	member.process_mode = Node.PROCESS_MODE_DISABLED
	for group: StringName in [&"player", &"squad_member", &"kill_listener"]:
		member.remove_from_group(group)
	member.set("collision_layer", 0)
	member.set("collision_mask", 0)
	_away_members.append(member)

## 事件中能否让该角色先行：须在场且站立，离队后仍至少留一名站立队员。
func can_send_ahead(role: String) -> bool:
	if cinematic or failed or has_meta(&"event_duel"):
		return false
	var standing: int = 0
	var found: bool = false
	for member: Node2D in members:
		var downed: bool = bool(member.get("is_downed"))
		if not downed:
			standing += 1
		if GameState.normalize_role(str(member.get("role_id"))) == GameState.normalize_role(role):
			found = not downed
	return found and standing >= 2

## 先行一步：队员当场离队；若是主控，像倒地一样把主控交给下一名站立队员。
func send_ahead(role: String) -> bool:
	if not can_send_ahead(role):
		return false
	var index: int = -1
	for candidate: int in range(members.size()):
		if GameState.normalize_role(str(members[candidate].get("role_id"))) == GameState.normalize_role(role):
			index = candidate
	var member: Node2D = members[index]
	var was_controlled: bool = index == controlled_index
	members.remove_at(index)
	var ai: Node = _ais[index]
	_ais.remove_at(index)
	ai.queue_free()
	_rescue_states.erase(member.get_instance_id())
	_park_member(member)
	var next: int = controlled_index
	if was_controlled:
		next = 0
		for step: int in range(members.size()):
			var candidate_index: int = (index + step) % members.size()
			if not bool(members[candidate_index].get("is_downed")):
				next = candidate_index
				break
	elif index < controlled_index:
		next = controlled_index - 1
	_select_member(next)
	_barks.call("bind_members", members)
	_rebuild_hud()
	if was_controlled:
		_show_notice("%s 先行一步，已切换到 %s" % [member.get("display_name"), members[next].get("display_name")])
	else:
		_show_notice("%s 先行一步" % member.get("display_name"))
	return true

## 剧情结束唯一入口：战前启动原波次，战后解锁并开放原出口。
func _finish_story() -> void:
	if failed:
		return
	_dialogue.call("cancel")
	var finished_phase: String = phase
	phase = "playing"
	cinematic = false
	_thaw_combat()
	## 操作指引完整播完即记入档案（只留记录，是否播放由模式决定）。
	if finished_phase in ["hint", "hint_exchange"]:
		_mark_guide(_hint_guide_id())
	elif finished_phase in ["tutorial", "skull_tutorial"]:
		_mark_guide(finished_phase)
	if finished_phase == "intro":
		_start_combat()
	elif finished_phase == "ch3_intro":
		_hint_pending = not _hint_exchange.is_empty() and not _guide_seen(_hint_guide_id())
		_start_combat()
		if _hint_pending:
			_show_entry_hint()
	elif finished_phase in ["ch3_boss_intro", "ch3_sentinel_intro", "ch3_piercer_intro"]:
		_start_combat()
	elif finished_phase == "skull_tutorial":
		if _room.has_method("begin_platform_practice"):
			_room.call("begin_platform_practice")
			_update_ai_control()
			return
		if _reward_pending and _gate != null:
			_gate.call("activate")
	elif finished_phase == "outro":
		GameState.kingslayer_unlocked = true
		save_party()
		if _gate != null:
			_gate.call("activate")
	elif finished_phase == "skull_outro":
		GameState.skullshatterer_unlocked = true
		_recruit_skull()
		save_party()
		_update_ai_control()
		if _gate != null and not str(_gate.get("next_level_path")).is_empty():
			_gate.call("activate")
		elif _ui != null:
			_ui.call("_show_victory")
		return
	elif finished_phase == "pompeii_reward":
		## 剧情说完再开池子：W 的引导正好接上三选一（房间自己也有兜底开池路径）。
		if _room != null and _room.has_method("open_pool_panel"):
			_room.call("open_pool_panel")
		_show_notice("遗物已收入队伍 · 按住 B 查看藏品")
	elif finished_phase == "tutorial":
		var panel: Node = _ui.get_node_or_null("RewardChoices") if _ui != null else null
		if panel is Control:
			(panel as Control).show()
		if _reward_pending and _gate != null:
			_gate.call("activate")
		_show_notice("Q 切换主控 · F 切换阵型 · 靠近并停留救援")
	_update_ai_control()
	_barks.call("set_enabled", not _combat_cleared and not bool(_room.get("reward_room")) if _room.get("reward_room") != null else not _combat_cleared)

## 恢复角色与AI，且仅在首次战前完成后启动原六波。
func _start_combat() -> void:
	phase = "playing"
	cinematic = false
	for member: Node2D in members:
		member.set_physics_process(true)
	_update_ai_control()
	var reward: bool = bool(_room.get("reward_room")) if _room.get("reward_room") != null else false
	if _spawner != null and not reward:
		_spawner.set("enabled", true)
		_spawner.set_process(true)
		if int(_spawner.get("_current_wave_index")) < 0:
			_spawner.call("_start_next_wave")
	_barks.call("set_enabled", not reward)
	## 安全房可能在标题等待期间先发完遗物；初始化结束后补开已请求的出口。
	if reward and _reward_pending and _gate != null:
		_gate.call("activate")

## 操作指引是否视为已看过（SaveManager 统一判定：剧情模式总是播放，战斗模式一律跳过）。
func _guide_seen(guide_id: String) -> bool:
	var saves: Node = get_node_or_null("/root/SaveManager")
	return saves != null and not guide_id.is_empty() and bool(saves.call("guide_seen", guide_id))


## 把操作指引记入当前档案（只留记录）。
func _mark_guide(guide_id: String) -> void:
	var saves: Node = get_node_or_null("/root/SaveManager")
	if saves != null and not guide_id.is_empty():
		saves.call("mark_guide_seen", guide_id)


## 本房入场技巧提示对应的指引 id；没有提示的房间返回空。
func _hint_guide_id() -> String:
	match _map_name:
		"floor2_street":
			return "hint_floor2_street"
		"floor2_canal":
			return "hint_floor2_canal"
		"chapter3_sandridge":
			return "ch3_hint_sandridge"
		"chapter3_quarry":
			return "ch3_hint_quarry"
	return ""


## 初始关卡名淡出后再显示两关技巧，暂停危险现场以便读完。
func _show_entry_hint() -> void:
	await get_tree().create_timer(3.5, false).timeout
	if not is_inside_tree() or failed or _combat_cleared or not _hint_pending:
		return
	_hint_pending = false
	if _hint_exchange.is_empty():
		_begin_story(_hint_lines, "hint")
	else:
		_begin_story([], "hint_exchange")

## 冻结树中的实际敌人/弹丸/预警/道具，保留原处理开关供恢复。
func _freeze_combat() -> void:
	_frozen.clear()
	for member: Node2D in members:
		member.set_physics_process(false)
		member.set("ai_move_input", Vector2.ZERO)
		member.set("ai_shoot_input", Vector2.ZERO)
	for ai: Node in _ais:
		ai.set("enabled", false)
	_freeze_node(_room)

## 对所有带生命/弹丸/危险/拾取节点及其Timer保存暂停状态。
func _freeze_node(node: Node) -> void:
	if node == _spawner or node is Enemy or node is Bullet or node is BossBullet or node is RangedBullet or node is BombMarker or node is Floor2Telegraph or node is Pickup or node is Timer or node.is_in_group(&"w_time_bomb") or node.is_in_group(&"skull_grenade") or node.is_in_group(&"slow_field") or node.is_in_group(&"skull_burning_ground") or node.is_in_group(&"skull_dud") or node.is_in_group(&"hunt_ground") or node.is_in_group(&"sneak_blast"):
		_frozen[node.get_instance_id()] = {"node": node, "process": node.is_processing(), "physics": node.is_physics_processing(), "mode": node.process_mode}
		node.process_mode = Node.PROCESS_MODE_DISABLED
	for child: Node in node.get_children():
		_freeze_node(child)

## 仅恢复仍在树中的节点；退出或清场后的旧危险对象不复活。
## 用 instance_from_id 解析（不要对保存的引用做 as 转换：对象已释放时会抛 "Trying to cast a freed object"）。
func _thaw_combat() -> void:
	for id: int in _frozen.keys():
		var state: Dictionary = _frozen[id]
		var object: Object = instance_from_id(id)
		if object == null or not is_instance_valid(object) or not (object is Node):
			continue
		var node: Node = object as Node
		node.process_mode = int(state["mode"])
		node.set_process(bool(state["process"]))
		node.set_physics_process(bool(state["physics"]))
	_frozen.clear()
	for member: Node2D in members:
		member.set_physics_process(true)

## 全关清空后自动一血复活，0-4先播结尾再解锁出口。
func _on_all_waves_cleared() -> void:
	if failed or _combat_cleared:
		return
	_combat_cleared = true
	for member: Node2D in members:
		if member.get("is_downed"):
			member.call("revive")
	_rescue_states.clear()
	_barks.call("set_enabled", false)
	if _map_name == "floor1_4" and RunMode.is_story():
		_begin_story(_texts_of(OUTRO_LINES), "outro")
	elif _map_name == "floor2_arena":
		_begin_story([], "skull_outro")
	else:
		save_party()
		if _room.has_node("Chapter4Finale"):
			return
		if _gate != null and str(_gate.get("next_level_path")) != "":
			_gate.call("activate")
		elif _ui != null:
			_ui.call("_show_victory")

## 与奖励房统一控制出口时序，教学期间不能提前离开。
func request_reward_exit() -> void:
	_reward_pending = true
	if _map_name == "chapter3_reward0":
		# 1-7 之后的补给房：选完道具先由碎骨讲解双形态与高台操作，讲完再开门。
		# 战斗模式跳过讲解，直接进入高台练习判定（同样跳过）或开门。
		if not _guide_seen("skull_tutorial"):
			_begin_story([], "skull_tutorial")
			return
		if _room.has_method("begin_platform_practice"):
			_room.call("begin_platform_practice")
			return
	if not cinematic and _gate != null:
		_gate.call("activate")

## 保留原波次HUD；教学与剧情不推进或跳过任何波次。
func _on_wave_started(_index: int) -> void:
	_update_hud()

## 仅主控可触发传送，AI与倒地身体不能拖走玩家。
## 常规房间仍要求满员（≥2）。但备战房（庞贝前）按剧情**只有 W 一人** —— 弑君者到庞贝才登场，
## 「必须两人」会把出口锁死：实测玩家选完道具后 LevelGate 已激活、走进去却毫无反应（去不了下一关）。
## 奖励房是安全房，出口只在领完奖励后才开，所以单人放行；其余房间的满员守卫保持不变。
func can_exit(body: Node) -> bool:
	if cinematic or failed:
		return false
	if members.is_empty() or controlled_index >= members.size():
		return false
	if body != members[controlled_index] or body.get("is_downed"):
		return false
	if members.size() >= 2:
		return true
	## 单人时也允许离开安全房：奖励房与章首练习房（有 practice_stage）。
	return _room != null and (_room.get("reward_room") == true or _room.get("practice_stage") != null)

## 保存两名队员，旧单人HP始终由W提供。
func save_party() -> void:
	if members.size() >= 2:
		GameState.save_squad(members, str(members[controlled_index].get("role_id")))

## 查找另一名队员，沿用角色AI的独立支援策略。
func get_partner(member: Node) -> Node:
	var best: Node2D = null
	var best_score: float = INF
	for candidate: Node in members:
		if candidate == member:
			continue
		var body: Node2D = candidate as Node2D
		var score: float = (member as Node2D).global_position.distance_to(body.global_position)
		if bool(candidate.get("is_downed")):
			score -= 10000.0
		elif candidate == members[controlled_index]:
			score -= 1000.0
		if score < best_score:
			best = body
			best_score = score
	return best

## 队友序号排除主控，左右槽保持分离；停步后沿用最后行军方向。
## 全托管（F1）时主控本人也走这条通道：领导者没有自己的跟随位，应停在原地由任务驱动，
## 否则会一直追"自己身后 40/80px"的落点，在空房里来回折返（C04）。
func get_follow_goal(member: Node2D) -> Vector2:
	if members.is_empty():
		return member.global_position
	var leader: Node2D = members[controlled_index] as Node2D
	if member == leader:
		return leader.global_position
	var direction: Vector2 = leader.get("velocity") as Vector2
	if direction.length() >= 1.0:
		direction = direction.normalized()
		set_meta(&"follow_heading", direction)
	else:
		direction = get_meta(&"follow_heading", Vector2.DOWN) as Vector2
	var slot: int = 0
	for candidate: Node in members:
		if candidate == leader:
			continue
		if candidate == member:
			break
		slot += 1
	var back: float = 40.0 if formation == "compact" else 80.0
	var lateral: float = (24.0 if formation == "compact" else 40.0) if members.size() > 2 else 0.0
	var side: float = -1.0 if slot % 2 == 0 else 1.0
	return leader.global_position - direction * back + direction.orthogonal() * side * lateral

## 战斗队距供W/弑君者策略使用，不覆盖各自攻击与危险判断。
func get_cohesion_limit(role: String) -> float:
	return (180.0 if role == "w" else 170.0) + (60.0 if formation == "spread" else 0.0)

## 招募后可切换到站立队友，倒地身体不再阻止切人。
func switch_control() -> void:
	if has_meta(&"event_duel"):
		return
	if cinematic or failed or _pompeii_locked() or not GameState.kingslayer_unlocked or members.size() < 2:
		return
	for step: int in range(1, members.size()):
		var next: int = (controlled_index + step) % members.size()
		if not members[next].get("is_downed"):
			_select_member(next)
			return

## F在双人正式教学后切换紧密/散开；门战中同时指挥我方小兵：紧密跟随最近的队员行动，散开各自行动。
func cycle_formation() -> void:
	if not _can_command():
		return
	formation = "spread" if formation == "compact" else "compact"
	GameState.squad_formation = formation

## 长按F切换小兵进攻/防守号令（第四层起门战援军执行，见 Chapter4Tactics.command_goal）。
func cycle_support_order() -> void:
	if not _can_command():
		return
	support_order = "defend" if support_order == "attack" else "attack"
	GameState.squad_support_order = support_order

## 阵型与号令共用的可操作条件：剧情、失败、决斗与双人教学前都不响应。
func _can_command() -> bool:
	if has_meta(&"event_duel"):
		return false
	return not (cinematic or failed or _pompeii_locked() or not GameState.kingslayer_unlocked)

## 剧情模式庞贝战中弑君者尚未入队，清场前不能切人或改阵型；战斗模式三人组不受限。
func _pompeii_locked() -> bool:
	return _map_name == "floor1_4" and not _combat_cleared and RunMode.is_story()

## F按住计时：达到长按时长立即切换号令，不必等松开。
func _process(delta: float) -> void:
	if _order_hold < 0.0:
		return
	if cinematic or failed:
		_order_hold = -1.0
		return
	_order_hold += delta
	if not _order_hold_fired and _order_hold >= ORDER_HOLD_SECONDS:
		_order_hold_fired = true
		cycle_support_order()

var _last_selected_member: Node = null ## C021/C023 只认真实换人；初次就位与重选同一人不算。

## 明确控制归属并即时移动镜头，复活不抢回当前主控。
## 真实换人（含主控倒地自动转交）发出一次藏品切换事件。
func _select_member(index: int) -> void:
	var previous: Node = _last_selected_member
	controlled_index = index
	GameState.squad_controlled_role = GameState.normalize_role(str(members[index].get("role_id")))
	for member_index: int in range(members.size()):
		members[member_index].set("is_controlled", member_index == controlled_index and not player_autoplay)
		members[member_index].set("ai_move_input", Vector2.ZERO)
		members[member_index].set("ai_shoot_input", Vector2.ZERO)
	_update_ai_control()
	if _camera != null:
		_camera.global_position = members[controlled_index].global_position
	_last_selected_member = members[index]
	if previous == null:
		CollectibleCombat.reset_transient()
	elif is_instance_valid(previous) and previous != members[index]:
		PermanentUnlocks.on_control_switch()
		_apply_pocket_watch_switch()
		CollectibleCombat.on_control_switch(previous, members[index])

## 由独立AI操控非主控成员；初次0-4固定W主控。
func _update_ai_control() -> void:
	for index: int in range(_ais.size()):
		_ais[index].set("enabled", not cinematic and not failed and (index != controlled_index or player_autoplay))

## 主控倒地自动转交下一名站立队员，所有队员倒地才失败。
func _on_member_downed(member: Node) -> void:
	_sync_effect_suspension()
	if has_meta(&"event_duel"):
		var arena: Node = get_meta(&"event_duel") as Node
		if is_instance_valid(arena):
			arena.call_deferred("finish",false)
		return
	_rescue_states[member.get_instance_id()] = {"progress": 0.0, "away": 0.0, "contributors": {}}
	CollectibleCombat.on_party_downed(get_tree())
	if members.all(func(actor: Node2D) -> bool: return bool(actor.get("is_downed"))):
		if _try_team_revive():
			return
		failed = true
		_barks.call("set_enabled", false)
		_update_ai_control()
		if _ui != null:
			_ui.call("_show_game_over")
	elif member == members[controlled_index]:
		for step: int in range(1, members.size()):
			var next: int = (controlled_index + step) % members.size()
			if not members[next].get("is_downed"):
				_select_member(next)
				break

## C058：正式全员倒地结束本局之前结算一次全队复起；只复活本队成员，1血并获得无敌，不补护盾与技能储能。
func _try_team_revive() -> bool:
	if not CollectibleCatalog.consume_team_revive():
		return false
	var hp: float = float(CollectibleCatalog.parameter("C058", "team_revive_hp", 1.0))
	var seconds: float = float(CollectibleCatalog.parameter("C058", "team_revive_invulnerability", 3.0))
	for member: Node2D in members:
		member.call("revive", hp)
		member.set("invincible_time_left", maxf(float(member.get("invincible_time_left")), seconds))
	_rescue_states.clear()
	return true

## 复活角色恢复队友AI，当前主控保持不变。
func _on_member_revived(member: Node) -> void:
	_sync_effect_suspension()
	_rescue_states.erase(member.get_instance_id())
	_update_ai_control()
	COMBAT_FEEDBACK.restore(member as Node2D)

## 倒地队员的效果暂时失效、救起恢复（强化支援轮次随之暂停，救起后从下一轮恢复）；逐帧同步覆盖恢复、重置等不发信号的路径。
func _sync_effect_suspension() -> void:
	for member: Node2D in members:
		if is_instance_valid(member):
			GameState.set_role_effects_suspended(GameState.role_of(member), bool(member.get("is_downed")))

## 离房释放暂停表，下一房由新队伍按实际倒地状态重建。
func _exit_tree() -> void:
	GameState.suspended_effect_roles.clear()

## 救援、镜头与紧凑HUD只在真实游戏物理帧更新。
func _physics_process(delta: float) -> void:
	_sync_effect_suspension()
	if not cinematic and not failed:
		_update_pocket_watch(delta)
		CollectibleCombat.advance_party(delta)
	if not active or members.size() < 2:
		return
	for member: Node2D in members:
		member.set("is_rescuing", false)
	if not cinematic and not failed and not has_meta(&"event_duel"):
		_update_rescue(delta)
	if _camera != null:
		_camera.global_position = _camera_focus()
	_hud_time += delta
	_update_hud()
	if _overlay != null:
		_overlay.queue_redraw()

## 镜头跟随主控；主控碎骨在高台上时改为跟随榴弹准心。
func _camera_focus() -> Vector2:
	var member: Node2D = members[controlled_index]
	if bool(member.get("is_controlled")) and bool(member.get("is_elevated")) and member.get("grenade_aim") is Vector2:
		return member.get("grenade_aim") as Vector2
	return member.global_position

## 救援3.5秒（C046减1秒，见rescue_duration_for）；站立队员在倒地者24px内即推进，移动、攻击、闪避等操作都不打断。
## 离开2秒后按基础3.5秒的20%每秒衰减；读条分两段，衰减最多退到已完成段的末端。
## 归因按分段贡献（C03）：在场者每帧累加自己的救援秒数，完成时按贡献决定"谁的手动救援"，不再用第一名的瞬时快照。
func _update_rescue(delta: float) -> void:
	rescue_progress = 0.0
	for member: Node2D in members:
		var key: int = member.get_instance_id()
		if not member.get("is_downed"):
			_rescue_states.erase(key)
			continue
		var helpers: Array[Node2D] = _rescue_helpers(member)
		var helper: Node2D = helpers[0] if not helpers.is_empty() else null
		var misha_helping: bool = helper == null and is_instance_valid(misha) and bool(misha.call("can_rescue", member))
		var rescue_duration: float = rescue_duration_for(member)
		var state: Dictionary = _rescue_states.get(key, {"progress": 0.0, "away": 0.0, "contributors": {}})
		if not state.has("contributors"):
			state["contributors"] = {}
		## 每个在场队员都累计自己的贡献秒数；米莎是半速后备，不进贡献表也就不会拉低队员的占比。
		for contributor: Node2D in helpers:
			var contributor_id: int = contributor.get_instance_id()
			state["contributors"][contributor_id] = float(state["contributors"].get(contributor_id, 0.0)) + delta
		if helper != null:
			helper.set("is_rescuing", true)
		if helper != null or misha_helping:
			state["away"] = 0.0
			state["progress"] = minf(rescue_duration, float(state["progress"]) + delta * (MishaActor.RESCUE_RATE if misha_helping else 1.0))
			if float(state["progress"]) >= rescue_duration:
				member.call("revive", CollectibleCatalog.rescue_revive_health())
				_credit_manual_rescue(state)
				_rescue_states.erase(key)
				continue
		else:
			var previous: float = float(state["away"])
			var away: float = previous + delta
			state["away"] = away
			## 已填满的段锁定，衰减只扣当前未满的一段。
			var kept: float = rescue_segment_floor(float(state["progress"]), rescue_duration)
			state["progress"] = maxf(kept, float(state["progress"]) - RESCUE_DURATION * RESCUE_DECAY_RATE * (maxf(away - RESCUE_DECAY_DELAY, 0.0) - maxf(previous - RESCUE_DECAY_DELAY, 0.0)))
		_rescue_states[key] = state
		rescue_progress = maxf(rescue_progress, float(state["progress"]))

## 24px内可参与救援读条的全部站立队员（台上队员不算），顺序即 members 顺序。
func _rescue_helpers(member: Node2D) -> Array[Node2D]:
	var helpers: Array[Node2D] = []
	for candidate: Node2D in members:
		if candidate == member or candidate.get("is_downed") or candidate.get("is_elevated") == true:
			continue
		if candidate.global_position.distance_to(member.global_position) <= 24.0:
			helpers.append(candidate)
	return helpers

## 24px内可接手救援的站立队员（台上队员不算）；有人在场时米莎不读条，由队员按正常速度救。
## 语义保持不变：只决定"读条是否推进"，归因由 _credit_manual_rescue 按贡献结算。
func rescue_helper(member: Node2D) -> Node2D:
	var helpers: Array[Node2D] = _rescue_helpers(member)
	return helpers[0] if not helpers.is_empty() else null

## 救援完成时的归因（C03）：主控累计贡献 ≥ 总贡献的 20% → 归给主控；否则归给贡献最大者。
## 只有"主控真的干了活"才归因，避免主控在最后一帧跳进来抢走 AI 整段读条的奖励（被修 bug 的镜像）。
## on_manual_rescue 内部只奖励 is_controlled，重复调用无副作用。
func _credit_manual_rescue(state: Dictionary) -> void:
	var contributors: Dictionary = state.get("contributors", {})
	if contributors.is_empty():
		return
	var total: float = 0.0
	var top_id: int = 0
	var top_seconds: float = -1.0
	for contributor_id: Variant in contributors.keys():
		var seconds: float = float(contributors[contributor_id])
		total += seconds
		if seconds > top_seconds:
			top_seconds = seconds
			top_id = int(contributor_id)
	var credited: bool = false
	for candidate: Node2D in members:
		if not is_instance_valid(candidate) or candidate.get("is_controlled") != true:
			continue
		var key: int = candidate.get_instance_id()
		if not contributors.has(key):
			continue
		## 20% 门限：既保证"主控整段读条不会被补位的 AI 抢走"，也不让"最后一帧露脸"白拿护盾。
		if float(contributors[key]) < total * 0.2:
			continue
		CollectibleCombat.on_manual_rescue(candidate as Player)
		credited = true
	if credited:
		return
	for candidate: Node2D in members:
		if is_instance_valid(candidate) and candidate.get_instance_id() == top_id:
			CollectibleCombat.on_manual_rescue(candidate as Player)
			return

## 某名倒地成员的实际救援时长：先减C046，再乘孤注等既有倍率；完成判定与读条分母共用。
func rescue_duration_for(member: Node2D) -> float:
	var base: float = maxf(0.5, RESCUE_DURATION - CollectibleCatalog.stat("rescue_duration_reduction"))
	var duration_scale: float = float(member.call("get_rescue_duration_multiplier")) if member != null and member.has_method("get_rescue_duration_multiplier") else 1.0
	return base * duration_scale

## 已完成段对应的进度下限：救援时长等分为RESCUE_SEGMENTS段，满段向下取整（留浮点余量，且不超过当前进度）。
static func rescue_segment_floor(progress: float, duration: float) -> float:
	var segment: float = duration / float(RESCUE_SEGMENTS)
	return minf(progress, floorf(progress / segment + 0.0001) * segment)

## 正式键位只开放Q切主控与F（短按切阵型、长按切小兵号令），训练作弊操作不进入主线。
func _unhandled_input(event: InputEvent) -> void:
	if not event is InputEventKey or event.is_echo():
		return
	if not event.is_pressed():
		if _order_hold >= 0.0 and InputActions.released(event, &"cycle_formation"):
			if not _order_hold_fired:
				cycle_formation()
			_order_hold = -1.0
		return
	if InputActions.pressed(event, &"switch_member"):
		switch_control()
	elif InputActions.pressed(event, &"cycle_formation"):
		_order_hold = 0.0
		_order_hold_fired = false

## 队伍提示复用原拾取反馈，不新增遮挡画面的常驻说明框。
func _show_notice(text: String) -> void:
	if _ui != null:
		_ui.call("show_pickup_notice", text)

## 每人头像旁先显示血盾，下一行独立显示技能储能；原单人HUD隐藏生命部分。
func _build_hud() -> void:
	_half_heart = _make_half_heart()
	_marker_texture = HUD_ICONS.marker()
	_cell_on_texture = HUD_ICONS.cell(true)
	_cell_off_texture = HUD_ICONS.cell(false)
	_infinity_texture = HUD_ICONS.infinity()
	if _ui != null:
		var old: Control = _ui.get("_hud") as Control
		if old != null:
			old.get_node("Hearts").hide()
			old.get_node("Shields").hide()
		var wave: Label = _ui.get("_wave_label") as Label
		if wave != null:
			wave.position.y = 150.0 if members.size() > 2 else 110.0
	_hud = CanvasLayer.new()
	_hud.layer = 5
	add_child(_hud)
	## 视野外敌人与已开启出口：屏幕边缘扁三角箭头，画在队伍面板之下。
	var indicators: Control = load("res://scene/ui/offscreen_indicators.gd").new() as Control
	indicators.name = "OffscreenIndicators"
	indicators.set("squad_manager", self)
	_hud.add_child(indicators)
	var panel: PanelContainer = PanelContainer.new()
	panel.name = "PartyHUD"
	panel.position = Vector2(12, 12)
	panel.theme = load("res://resources/ui/floor2_shared_theme.tres") as Theme
	## 用户反馈：面板的黑色底板太遮视野，去掉底板只保留原来的内边距，HUD 直接浮在画面上。
	panel.add_theme_stylebox_override("panel", _make_borderless_panel())
	_hud.add_child(panel)
	var box: VBoxContainer = VBoxContainer.new()
	box.add_theme_constant_override("separation", 6)
	panel.add_child(box)
	for member: Node2D in members:
		var row: HBoxContainer = HBoxContainer.new()
		row.add_theme_constant_override("separation", 5)
		box.add_child(row)
		var marker: TextureRect = TextureRect.new()
		marker.texture = _marker_texture
		marker.custom_minimum_size = HUD_ICONS.MARKER_SIZE
		marker.size_flags_vertical = Control.SIZE_SHRINK_CENTER ## 不被行高拉伸，保持贴图原尺寸
		marker.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		marker.stretch_mode = TextureRect.STRETCH_KEEP_CENTERED ## 1:1 像素，不做小数缩放
		marker.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		marker.modulate = Color(1, 1, 1, 0) ## 用透明而不是隐藏：容器会跳过隐藏子节点，头像就会错位
		row.add_child(marker)
		_markers.append(marker)
		var portrait_box: Control = Control.new()
		portrait_box.custom_minimum_size = Vector2(PORTRAITS.HUD_PORTRAIT_SIZE, PORTRAITS.HUD_PORTRAIT_SIZE)
		portrait_box.clip_contents = true
		portrait_box.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		row.add_child(portrait_box)
		var portrait: TextureRect = TextureRect.new()
		portrait.texture = PORTRAITS.hud_portrait(str(member.get("role_id")))
		portrait.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		portrait.stretch_mode = TextureRect.STRETCH_KEEP_CENTERED ## 贴图已按框缩好，1:1绘制
		portrait.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		portrait.size = Vector2(PORTRAITS.HUD_PORTRAIT_SIZE, PORTRAITS.HUD_PORTRAIT_SIZE)
		portrait_box.add_child(portrait)
		if RunMode.is_battle():
			var lock_mark: Control = preload("res://scene/ui/battle_lock_mark.gd").new()
			lock_mark.set("member_id", member.get_instance_id())
			portrait_box.add_child(lock_mark)
			lock_mark.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		var downed_overlay: ColorRect = ColorRect.new()
		downed_overlay.color = Color(0.85, 0.1, 0.08, 0.5)
		downed_overlay.size = Vector2(PORTRAITS.HUD_PORTRAIT_SIZE, PORTRAITS.HUD_PORTRAIT_SIZE)
		downed_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
		downed_overlay.visible = false
		portrait_box.add_child(downed_overlay)
		_downed_overlays.append(downed_overlay)
		var stats: VBoxContainer = VBoxContainer.new()
		stats.name = "MemberStats_" + str(member.get("role_id"))
		stats.add_theme_constant_override("separation", 3)
		stats.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		row.add_child(stats)
		var vitals: HBoxContainer = HBoxContainer.new()
		vitals.name = "HealthAndShield"
		vitals.custom_minimum_size.y = 18
		vitals.add_theme_constant_override("separation", 4)
		stats.add_child(vitals)
		var health: BoxContainer = VBoxContainer.new() if _map_name.begins_with("chapter3_") else HBoxContainer.new()
		health.add_theme_constant_override("separation", 2 if health is VBoxContainer else 8)
		vitals.add_child(health)
		var heart_parent: HBoxContainer = HBoxContainer.new()
		var shield_parent: HBoxContainer = HBoxContainer.new()
		for line: HBoxContainer in [heart_parent, shield_parent]:
			line.custom_minimum_size.y = 18
			line.add_theme_constant_override("separation", 2)
			health.add_child(line)
		heart_parent.name = "Health"
		shield_parent.name = "Shield"
		var hearts: Array[TextureRect] = []
		var shields: Array[TextureRect] = []
		for index: int in range(int(member.call("get_max_health"))):
			hearts.append(_health_icon(heart_parent, load("res://resources/texture/heart.png") as Texture2D))
		for index: int in range(4):
			shields.append(_health_icon(shield_parent, _ensure_shield_texture()))
		_heart_rows.append(hearts)
		_shield_rows.append(shields)
		_skill_cells.append(_build_skill_cells(stats))
	_orders = Control.new()
	_orders.name = "FormationOrders"
	_orders.custom_minimum_size = Vector2(68, 22)
	_orders.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_orders.draw.connect(_draw_orders)
	_orders.item_rect_changed.connect(_layout_party_hud)
	box.add_child(_orders)
	if _map_name.begins_with("chapter3_") and _ui != null:
		var wave_label: Label = _ui.get("_wave_label") as Label
		if wave_label != null:
			wave_label.position = Vector2(12, 232)

	## 标题期间房间禁用物理处理，创建后立即同步已恢复的生命、护盾与储能。
	_update_hud()

## 满格盾图：整个 HUD 共用一张；纹理缺失时返回 null（不崩）。
func _ensure_shield_texture() -> Texture2D:
	if _shield_full_texture == null:
		_shield_full_texture = load("res://resources/texture/def.png") as Texture2D
	return _shield_full_texture


## 半格盾图：同一张图裁剪左半（护盾池残余可能只有 0.5 点）。
func _shield_half_texture() -> Texture2D:
	if _shield_half_atlas != null:
		return _shield_half_atlas
	if _ensure_shield_texture() == null:
		return null
	var atlas: AtlasTexture = AtlasTexture.new()
	atlas.atlas = _shield_full_texture
	atlas.region = Rect2(0.0, 0.0, float(_shield_full_texture.get_width()) * 0.5,
		float(_shield_full_texture.get_height()))
	## 右半透明占位保留整盾画布，避免半盾被容器二次放大。
	atlas.margin = Rect2(0, 0, float(_shield_full_texture.get_width()) * 0.5, 0)
	_shield_half_atlas = atlas
	return atlas


## 生命与护盾使用原图案，单格18px保持像素边缘。
func _health_icon(parent: Control, texture: Texture2D) -> TextureRect:
	var icon: TextureRect = TextureRect.new()
	icon.texture = texture
	icon.custom_minimum_size = Vector2(18, 18)
	icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	icon.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	parent.add_child(icon)
	return icon

## 创建统一尺寸的储能格，容量增加时沿用同一外观。
func _skill_cell() -> TextureRect:
	var cell: TextureRect = TextureRect.new()
	cell.texture = _cell_off_texture
	cell.custom_minimum_size = Vector2(HUD_ICONS.CELL_SIZE, HUD_ICONS.CELL_SIZE)
	cell.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	cell.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	cell.stretch_mode = TextureRect.STRETCH_KEEP_CENTERED ## 贴图=控件框，1:1 像素
	cell.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	cell.visible = false
	return cell

## 血盾下方独立一行先建基础储能格，容量提升后补足；无限符号互斥显示。
func _build_skill_cells(parent: Control) -> Array[TextureRect]:
	var cells_box: HBoxContainer = HBoxContainer.new()
	cells_box.name = "SkillCharges"
	cells_box.add_theme_constant_override("separation", 2)
	parent.add_child(cells_box)
	var cells: Array[TextureRect] = []
	for index: int in range(3):
		var cell: TextureRect = _skill_cell()
		cells_box.add_child(cell)
		cells.append(cell)
	var symbol: TextureRect = TextureRect.new()
	symbol.texture = _infinity_texture
	symbol.custom_minimum_size = HUD_ICONS.INFINITY_SIZE
	symbol.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	symbol.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	symbol.stretch_mode = TextureRect.STRETCH_KEEP_CENTERED
	symbol.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	symbol.visible = false
	cells_box.add_child(symbol)
	_skill_infinity.append(symbol)
	return cells

## HUD只表达状态：主控标记、生命/盾、每行储能格、倒地红闪；不再有名字与次数文字。
func _update_hud() -> void:
	if _markers.size() != members.size():
		return
	var health_width: float = 0.0
	for actor: Node2D in members:
		health_width = maxf(health_width, float(actor.call("get_max_health")) * 20.0 - 2.0)
	var blink: float = 0.28 + 0.42 * (0.5 + 0.5 * sin(_hud_time * TAU / 0.7))
	for index: int in range(members.size()):
		var member: Node2D = members[index]
		## 技能储存是每角色的效果（扩容），HUD 按每个成员的系列等级算
		var capacity: int = GameState.get_skill_capacity(GameState.role_of(member))
		_markers[index].modulate = Color.WHITE if index == controlled_index else Color(1, 1, 1, 0)
		var max_health: int = int(member.call("get_max_health"))
		var max_shield: int = GameState.get_max_shield_cells(GameState.role_of(member))
		_expand_health_row(_heart_rows[index], max_health, load("res://resources/texture/heart.png") as Texture2D)
		_expand_health_row(_shield_rows[index], max_shield, _ensure_shield_texture())
		var health_line: Control = _heart_rows[index][0].get_parent() as Control
		health_line.custom_minimum_size.x = health_width
		for cell: int in range(_heart_rows[index].size()):
			var heart: TextureRect = _heart_rows[index][cell] as TextureRect
			heart.visible = cell < max_health
			_update_heart(heart, float(member.get("current_hp")) - float(cell))
		# 护盾是伤害池：1 格 = 1 点，残余不足一格时画半格
		var shield_points: float = float(member.get("shield_cells"))
		for cell: int in range(_shield_rows[index].size()):
			var shield_icon: TextureRect = _shield_rows[index][cell] as TextureRect
			var remaining: float = shield_points - float(cell)
			shield_icon.visible = remaining > 0.0 and cell < max_shield
			shield_icon.texture = _shield_full_texture if remaining >= 1.0 else _shield_half_texture()
		var downed: bool = bool(member.get("is_downed"))
		var overlay: ColorRect = _downed_overlays[index]
		overlay.visible = downed
		overlay.color = Color(0.85, 0.1, 0.08, blink)
		_update_skill_cells(index, capacity)
	var key: String = formation + ":" + support_order
	if _order_key != key:
		if not _order_key.is_empty():
			if _order_pulse != null and _order_pulse.is_valid():
				_order_pulse.kill()
			_orders.modulate = Color(1.7, 1.7, 1.7)
			_order_pulse = _orders.create_tween()
			_order_pulse.tween_property(_orders, "modulate", Color.WHITE, 0.24)
		_order_key = key
		_orders.queue_redraw()
	_layout_party_hud()

## 三枚队员标记以实际间距区分紧密与散开，援军指令分别用盾牌和前进箭头。
func _draw_orders() -> void:
	_orders.draw_rect(Rect2(0, 0, 68 if _shows_march_order() else 39, 22), Color("#111b28bd"))
	var gap: float = 7.0 if formation == "compact" else 15.0
	_orders.draw_polyline(PackedVector2Array([Vector2(19 - gap, 14), Vector2(19, 6), Vector2(19 + gap, 14)]), Color("#739eac"), 1.0)
	for index: int in range(-1, 2):
		var at: Vector2 = Vector2(19 + index * gap, 6 if index == 0 else 14)
		_orders.draw_rect(Rect2(at - Vector2(4, 4), Vector2(8, 8)), Color("#17242f"))
		_orders.draw_rect(Rect2(at - Vector2(2, 2), Vector2(4, 4)), Color("#f9da86") if index == 0 else Color("#aff2ff"))
	if not _shows_march_order():
		return
	if support_order == "defend":
		var shield: PackedVector2Array = PackedVector2Array([Vector2(46, 3), Vector2(62, 3), Vector2(61, 14), Vector2(54, 20), Vector2(47, 14)])
		_orders.draw_colored_polygon(shield, Color("#153541"))
		shield.append(shield[0])
		_orders.draw_polyline(shield, Color("#91eccc"), 2.0)
	else:
		for x: float in [46.0, 54.0]:
			var points: PackedVector2Array = PackedVector2Array([Vector2(x, 4), Vector2(x + 7, 11), Vector2(x, 18)])
			_orders.draw_polyline(points, Color("#422520"), 5.0)
			_orders.draw_polyline(points, Color("#ffba71"), 2.0)

## 战斗模式第三层已有门战援军，剧情从第四章起显示号令。
func _shows_march_order() -> bool:
	return _map_name.begins_with("layer3_") or _map_name.begins_with("chapter4_") or _map_name.begins_with("chapter5_")

## 队伍尺寸随生命、护盾与储能变化；波次始终排在阵型说明下方。
func _layout_party_hud() -> void:
	if _ui == null:
		return
	var wave: Label = _ui.get("_wave_label") as Label
	if wave != null:
		if _orders.size.y > 0.0:
			wave.position = Vector2(_orders.global_position.x + 3.0, _orders.get_global_rect().end.y + 6.0)

## 其他常驻HUD读取实际队伍面板边界，扩容后也不侵入队伍信息。
func party_hud_rect() -> Rect2:
	var panel: Control = _hud.get_node_or_null("PartyHUD") as Control if _hud != null else null
	return panel.get_global_rect() if panel != null else Rect2()

## 返回当前队员的实际控件，扩容、退队或重建后无须缓存屏幕坐标。
func pickup_target(member: Node2D, kind: int) -> Control:
	var index: int = members.find(member)
	if index < 0 or index >= _downed_overlays.size():
		return null
	match kind:
		PickupConfig.PickupType.MEDKIT, PickupConfig.PickupType.ALLY_HEAL:
			return _heart_rows[index][0].get_parent() as Control
		PickupConfig.PickupType.SHIELD, PickupConfig.PickupType.ALLY_SHIELD:
			return _shield_rows[index][0].get_parent() as Control
		PickupConfig.PickupType.TACTICAL_BATTERY:
			return _skill_infinity[index].get_parent() as Control
	return _downed_overlays[index].get_parent() as Control

## 获得容量藏品后补足HUD格子，插在同类格子之后，不挤入技能图标。
func _expand_health_row(icons: Array, required: int, texture: Texture2D) -> void:
	if icons.is_empty():
		return
	while icons.size() < required:
		var previous: Control = icons.back() as Control
		var container: Control = previous.get_parent() as Control
		var icon: TextureRect = _health_icon(container, texture)
		container.move_child(icon, previous.get_index() + 1)
		icons.append(icon)

## 储能格：实心=可用、空心=已用；碎骨台上强化改显示无限符号；W未解锁炸弹时不显示。
func _update_skill_cells(index: int, capacity: int) -> void:
	var member: Node2D = members[index]
	var cells: Array = _skill_cells[index]
	var symbol: TextureRect = _skill_infinity[index]
	var usable: bool = true
	var current: int = 0
	var infinite: bool = false
	match str(member.get("role_id")):
		"w":
			usable = GameState.w_bomb_unlocked
			current = int(member.get("bomb_cells"))
		"kingslayer":
			current = int(member.get("dodge_charges"))
		"skullshatterer":
			current = int(member.get("grenade_charges"))
			infinite = bool(member.get("_infinite_grenades"))
		_:
			usable = false
	while cells.size() < capacity:
		var extra: TextureRect = _skill_cell()
		var container: Control = symbol.get_parent() as Control
		container.add_child(extra)
		container.move_child(extra, symbol.get_index())
		cells.append(extra)
	symbol.visible = usable and infinite
	for cell: int in range(cells.size()):
		var icon: TextureRect = cells[cell] as TextureRect
		icon.visible = usable and not infinite and cell < capacity
		icon.texture = _cell_on_texture if cell < current else _cell_off_texture

## 尸体实际像素边界决定读条尺寸，左右各多2px。
func _rescue_bar_rect(member: Node2D) -> Rect2:
	var key: int = member.get_instance_id()
	var sprite: AnimatedSprite2D = member.get("body_sprite") as AnimatedSprite2D
	if not _downed_bounds.has(key):
		var texture: Texture2D = sprite.sprite_frames.get_frame_texture(&"downed", 0)
		var bounds: Rect2i = texture.get_image().get_used_rect()
		_downed_bounds[key] = Rect2(Vector2(bounds.position) - texture.get_size() * 0.5, Vector2(bounds.size))
	var visible: Rect2 = _downed_bounds[key]
	return Rect2(member.position + sprite.position + visible.position * sprite.scale + Vector2(-2, visible.size.y * sprite.scale.y + 3), Vector2(visible.size.x * sprite.scale.x + 4, 2))

## 独立世界标记层维持主控标识及救援读条。
func _draw_markers() -> void:
	if members.size() < 2:
		return
	for member: Node2D in members:
		if not member.get("is_downed"):
			continue
		var bar: Rect2 = _rescue_bar_rect(member)
		var state: Dictionary = _rescue_states.get(member.get_instance_id(), {"progress": 0.0})
		_overlay.draw_rect(bar.grow(1), Color(0.04, 0.04, 0.06))
		_overlay.draw_rect(bar, Color(0.19, 0.19, 0.24))
		_overlay.draw_rect(Rect2(bar.position, Vector2(bar.size.x * clampf(float(state["progress"]) / rescue_duration_for(member), 0.0, 1.0), bar.size.y)), Color(0.3, 0.9, 0.6))
		## 段间1px深色分隔线，标出已完成后不再衰减的段。
		for cut: int in range(1, RESCUE_SEGMENTS):
			_overlay.draw_rect(Rect2(Vector2(roundf(bar.position.x + bar.size.x * float(cut) / float(RESCUE_SEGMENTS)), bar.position.y), Vector2(1, bar.size.y)), Color(0.04, 0.04, 0.06))

## 正式F1托管使用当前角色独立策略，关闭后恢复真人输入。
func set_player_autoplay(value: bool) -> void:
	player_autoplay = value
	_select_member(controlled_index)

## 暂停菜单覆盖剧情与字幕，恢复时继续原句，不提前结束剧情。
func set_pause_presentation(paused: bool) -> void:
	if _dialogue != null:
		_dialogue.set("visible", not paused)
	if _hud != null:
		_hud.visible = not paused
	if _barks != null:
		var canvas: CanvasLayer = _barks.get("_canvas") as CanvasLayer
		if canvas != null:
			canvas.visible = not paused
	var panel: Control = _ui.get_node_or_null("RewardChoices") as Control if _ui != null else null
	if panel != null:
		panel.visible = not paused and not cinematic

## 行军补给地板常驻操作谏言，沿用初始房像素字体和描边。
func _build_floor_hints() -> void:
	for index: int in range(2):
		var label: Label = Label.new()
		label.name = "SquadFloorHint" + str(index)
		label.text = "Q  切换主控" if index == 0 else "F  切换阵型"
		label.position = Vector2(184, 284 + index * 22)
		label.add_theme_font_override("font", preload("res://resources/font/IPix.ttf"))
		label.add_theme_font_size_override("font_size", 14)
		label.add_theme_color_override("font_color", Color(0.8, 0.92, 0.86))
		label.add_theme_color_override("font_outline_color", Color(0.1, 0.1, 0.2))
		label.add_theme_constant_override("outline_size", 5)
		label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		label.z_index = 3
		_room.add_child(label)

## 复用Boss身体素材创建碎骨，入场保持地面形态。
func _create_skull() -> Node2D:
	var skull: Node2D = load("res://scene/player.tscn").instantiate() as Node2D
	skull.set_script(load("res://scene/actors/skull_actor.gd"))
	skull.name = "Skullshatterer"
	skull.set("role_id", "skullshatterer")
	skull.set("squad_manager", self)
	_room.add_child(skull)
	members.append(skull)
	return skull

## 1-7战后对白完成才加入队伍，更新三人HUD与独立策略。
func _recruit_skull() -> void:
	if members.size() > 2:
		return
	var skull: Node2D = _create_skull()
	skull.global_position = _safe_spawn(members[0].global_position + Vector2(-32, 0))
	skull.connect("member_downed", _on_member_downed)
	skull.connect("member_revived", _on_member_revived)
	skull.connect("pickup_received", _show_notice)
	var ai: Node = load("res://scene/squad/skull_ai.gd").new()
	ai.set("target_body", skull)
	ai.set("squad_manager", self)
	ai.set("enabled", false)
	add_child(ai)
	_ais.append(ai)
	_barks.call("bind_members", members)
	_rebuild_hud()

## 队伍人数变化后按当前members重建头像、心盾与储能行。
func _rebuild_hud() -> void:
	if _hud != null:
		_hud.queue_free()
	_markers.clear()
	_downed_overlays.clear()
	_skill_cells.clear()
	_skill_infinity.clear()
	_heart_rows.clear()
	_shield_rows.clear()
	_build_hud()

## 去掉黑色底板：透明、无描边，但保留共享主题原本的 16/12 内边距，所以布局与旧版逐像素一致。
func _make_borderless_panel() -> StyleBoxFlat:
	var style: StyleBoxFlat = StyleBoxFlat.new()
	style.bg_color = Color(0, 0, 0, 0)
	style.draw_center = false
	style.border_width_left = 0
	style.border_width_top = 0
	style.border_width_right = 0
	style.border_width_bottom = 0
	style.content_margin_left = 16.0
	style.content_margin_top = 12.0
	style.content_margin_right = 16.0
	style.content_margin_bottom = 12.0
	return style

## 半颗心保留完整心形轮廓，右半侧显示暗色空槽。
func _make_half_heart() -> Texture2D:
	var image: Image = preload("res://resources/texture/heart.png").get_image()
	for y: int in range(image.get_height()):
		for x: int in range(image.get_width() / 2, image.get_width()):
			var color: Color = image.get_pixel(x, y)
			image.set_pixel(x, y, Color(color.r * 0.3, color.g * 0.3, color.b * 0.3, color.a * 0.5))
	return ImageTexture.create_from_image(image)

## 每格根据浮点生命显示满心、半心或空心。
func _update_heart(icon: TextureRect, amount: float) -> void:
	icon.texture = _half_heart if amount > 0.0 and amount < 1.0 else preload("res://resources/texture/heart.png")
	icon.modulate = Color.WHITE if amount > 0.0 else Color(0.3, 0.3, 0.3, 0.5)


## C040真实切人时开启窗口；尚未结束时新主控只承接剩余时间，旧主控即时失去保护。
func _apply_pocket_watch_switch() -> void:
	if _pocket_watch_left <= 0.0:
		_pocket_watch_left = CollectibleCatalog.owned_parameter("C040", "invulnerability_duration")
	_sync_pocket_watch_protection()


## 用战斗时间递减共享窗口；受击无敌由各角色原有逻辑独立维护。
func _update_pocket_watch(delta: float) -> void:
	_pocket_watch_left = maxf(0.0, _pocket_watch_left - delta)
	_sync_pocket_watch_protection()


## 只保护当前站立主控，切换、倒地与窗口结束均不会留下旧角色无敌。
func _sync_pocket_watch_protection() -> void:
	for index: int in range(members.size()):
		members[index].set("collectible_switch_protected", _pocket_watch_left > 0.0 and index == controlled_index and members[index].get("is_downed") != true)
