extends Node
class_name CampaignDialogue

## =============================================================================
## CampaignDialogue - 战役剧情旁支：首次清房、章节教学与第四章终局
## =============================================================================
## 唯一公共入口：`await CampaignDialogue.play_once(room, story_id)`，返回 bool。
##   story_id 列表以 STORY_PATHS 与 STORY_SLICES 为准，包含第四章 Boss 前后与米莎结尾；
##   BATTLE_VARIANTS 登记战斗模式改播的台词版本（看过记录仍记在原 story_id）。
##   true  = 本次完整播完（此刻才写入 GameState.campaign_dialogue_seen）；
##   false = 本局已看过 / 参数无效 / 中途换房或宿主被移除而取消。
##   结果总是延迟到帧末发出：换房取消时调用方恢复执行时旧房间已离树，
##   继续操作房间前请先检查 is_instance_valid(room) 与 room.is_inside_tree()。
## 临场单句：`await CampaignDialogue.play_line(room, speaker, text)`，每次触发都播放，不写 seen。
## 本模块不写任何集成点：什么时候 await 调用由主线决定。
##
## 冻结口径（不用 SceneTree.paused，否则对白本身也会停住）：
##   1. 房间根切到 PROCESS_MODE_DISABLED，INHERIT 的玩家/敌人/弹丸/Timer/AI 随之停住；
##   2. 显式 PAUSABLE 的后代（如主线自己的 SquadDialogue）单独切 DISABLED，可见面板先收起；
##   3. ALWAYS / WHEN_PAUSED 的节点（UI 暂停菜单、搜刮界面）不动，菜单照常可用；
##   4. 将被停住的碰撞体临时改 DISABLE_MODE_MAKE_STATIC：不移出物理空间，
##      恢复时不会让出口、拾取重复触发 body_entered；
##   5. MainlineSquad.cinematic 期间置 true（挡住切人、出门与救援），
##      结束后只在主线没有自己开新剧情（phase 未变）时还原原值。
## 宿主自身 ALWAYS、对白面板 PAUSABLE：暂停菜单打开时对白停在原句并隐藏，关闭后继续。
## 还原只认 instance_from_id 仍有效且未排队释放的节点，绝不复活已释放对象。
## =============================================================================

signal done(completed: bool) ## 本段对白结算：true = 完整播完，false = 取消。

## story_id -> 台词资源；新增旁支剧情只在这里登记。
const STORY_PATHS: Dictionary = {
	"floor1_intro": "res://resources/dialogue/floor1_intro.tres",
	"first_loot_surprise": "res://resources/dialogue/first_loot_surprise.tres",
	"ch3_intro": "res://resources/dialogue/ch3_intro.tres",
	"floor2_intro": "res://resources/dialogue/floor2_intro.tres",
	"chapter3_outro": "res://resources/dialogue/chapter3_outro.tres",
	"ch3_sentinel_outro": "res://resources/dialogue/ch3_sentinel_outro.tres",
	"ch3_piercer_outro": "res://resources/dialogue/ch3_piercer_outro.tres",
	"chapter4_intro": "res://resources/dialogue/chapter4_intro.tres",
	"battle_layer3_intro": "res://resources/dialogue/battle_layer3_intro.tres",
	"battle_layer3_outro": "res://resources/dialogue/battle_layer3_outro.tres",
	"chapter4_boss_intro": "res://resources/dialogue/chapter4_boss_intro.tres",
	"chapter4_boss_outro": "res://resources/dialogue/chapter4_boss_outro.tres",
	"chapter4_ending": "res://resources/dialogue/chapter4_ending.tres",
	"chapter4_ambush": "res://resources/dialogue/chapter4_ambush.tres",
	"chapter5_doctor_intro": "res://resources/dialogue/chapter5_doctor_intro.tres",
	"chapter3_doctor": "res://resources/dialogue/chapter3_doctor.tres",
	"chapter4_doctor": "res://resources/dialogue/chapter4_doctor.tres",
	"chapter5_start": "res://resources/dialogue/chapter5_start.tres",
	"chapter5_misha_doubt": "res://resources/dialogue/chapter5_misha_doubt.tres",
	"chapter5_doctor_shadow": "res://resources/dialogue/chapter5_doctor_shadow.tres",
	"chapter5_misha_choice": "res://resources/dialogue/chapter5_misha_choice.tres",
	"chapter5_bomb": "res://resources/dialogue/chapter5_bomb.tres",
	"chapter5_taken": "res://resources/dialogue/chapter5_taken.tres",
	"chapter5_boss_outro": "res://resources/dialogue/chapter5_boss_outro.tres",
	"chapter5_boss_outro_taken": "res://resources/dialogue/chapter5_boss_outro_taken.tres",
	"chapter5_finale": "res://resources/dialogue/chapter5_finale.tres",
	"chapter5_finale_taken": "res://resources/dialogue/chapter5_finale_taken.tres",
	"guide_floor4_orders": "res://resources/dialogue/guide_floor4_orders.tres",
	"guide_floor5_route": "res://resources/dialogue/guide_floor5_route.tres",
	"guide_fortress": "res://resources/dialogue/guide_fortress.tres",
	"guide_misha_seize": "res://resources/dialogue/guide_misha_seize.tres",
	"guide_doctor_takeover": "res://resources/dialogue/guide_doctor_takeover.tres",
}
## 取其他剧情中一段台词组成的剧情：story_id -> [来源剧情, 起始行, 结束行（不含）]。
## 战斗模式第三层初始房先讲门战：沿用第4章开场的红蓝门、占领与夺回讲解。
const STORY_SLICES: Dictionary = {"battle_layer3_gates": ["chapter4_intro", 4, 10]}
## 战斗模式改播的台词版本：story_id -> 台词资源；看过记录仍记在原 story_id。
## 门战讲解与部下、钥匙的交代已移到第三层初始房，第四层开场只留合流后的三句；百夫长战后只认输并答应届时出手。
const BATTLE_VARIANTS: Dictionary = {"chapter4_intro": "res://resources/dialogue/battle_layer4_intro.tres", "chapter3_outro": "res://resources/dialogue/battle_centurion_outro.tres"}
const SKIP_HINT: String = "长按 Enter 跳过本段" ## 可跳过时显示在对白面板右上角。
const SKIP_HOLD_SECONDS: float = 0.6 ## 长按多久整段跳过；短按仍是加速当前句。
## 百夫长头像与 2-8 对峙同一来源：SquadDialogue 取 plant 帧上半身。
const CENTURION_FRAMES: SpriteFrames = preload("res://resources/animation/sarkaz/enemy_sarkaz_centurion_frames.tres")
## 不灭旗帜战后认输的萨卡兹们：用萨卡兹刀兵的行走首帧上半身。
const SARKAZ_FRAMES: SpriteFrames = preload("res://resources/animation/sarkaz/enemy_sarkaz_blade_frames.tres")
## 陈与星熊用各自现行动作帧的正面上半身，不借用队友头像。
const CHEN_FRAMES: SpriteFrames = preload("res://resources/animation/floor4/boss_chen_frames.tres")
const HOSHIGUMA_FRAMES: SpriteFrames = preload("res://resources/animation/floor4/boss_hoshiguma_frames.tres")
## 米莎用随队动作帧的正面站姿上半身。
const MISHA_FRAMES: SpriteFrames = preload("res://resources/animation/squad/misha_frames.tres")
## 台词显示名 -> squad_portraits 角色 id；无素材的新说话人隐藏头像。
const ROLE_IDS: Dictionary = {"W": "w", "弑君者": "kingslayer", "碎骨": "skullshatterer"}

## 头像代理：SquadDialogue 按 speaker.role_id 取现行头像，单人房没有队员节点也能显示。
class PortraitProxy extends Node2D:
	var role_id: String = "" ## squad_portraits.for_role 使用的角色 id。

## 结果中继：RefCounted 不随房间释放，由等待中的协程持有，保证延迟结果一定送达。
class DoneRelay extends RefCounted:
	signal finished(completed: bool)

	## 发出本段对白的播放结果。
	func emit_result(completed: bool) -> void:
		finished.emit(completed)

var _story_id: String = "" ## 当前播放的剧情 id。
var _relay: DoneRelay = DoneRelay.new() ## play_once 与同房排队者 await 的结果中继。
var _dialogue: SquadDialogue = null ## 复用的打字机对白面板。
var _closed: bool = false ## 结算锁：完成与取消只结算一次。
var _restored: bool = true ## 冻结快照是否已还原；未冻结视为已还原。
var _room_id: int = 0 ## 被冻结的房间根实例 id。
var _room_mode: int = Node.PROCESS_MODE_INHERIT ## 房间根原 process_mode。
var _paused_nodes: Dictionary = {} ## 实例 id -> 原 process_mode（被单独停住的显式 PAUSABLE 后代）。
var _bodies: Dictionary = {} ## 实例 id -> 原 disable_mode（将被停住的碰撞体）。
var _hidden_panels: Array[int] = [] ## 被本模块收起的其他 SquadDialogue 实例 id。
var _squad_id: int = 0 ## MainlineSquad 实例 id；0 = 本房没有主线队伍（如 W 单人房）。
var _squad_cinematic: bool = false ## 主线原 cinematic。
var _squad_phase: String = "" ## 主线原 phase，用来判断播放期间主线是否自己开了新剧情。
var _skippable: bool = false ## 本段可长按 Enter 整段跳过；所有剧情一律可跳。
var _skip_held: float = 0.0 ## Enter 已连续按住的秒数。

## 公共入口：本局未看过才冻结房间完整播放一次；完整播完写入 seen 并返回 true，其余返回 false。
static func play_once(room: Node, story_id: String) -> bool:
	if not _room_alive(room) or not has_story(story_id) or has_seen(story_id):
		return false
	## 同一房间同时只放一段：前一段（含同 id 的重复调用）结算后再判定，避免双重冻结。
	var busy: CampaignDialogue = _active_host(room)
	while busy != null:
		var busy_relay: DoneRelay = busy._relay
		await busy_relay.finished
		if not is_instance_valid(room) or not _room_alive(room):
			return false
		busy = _active_host(room)
	if has_seen(story_id):
		return false
	var resource: DialogueScript = story_lines(story_id)
	if resource == null or resource.lines.is_empty():
		push_warning("CampaignDialogue: 台词资源缺失或为空 %s" % story_id)
		return false
	var host: CampaignDialogue = CampaignDialogue.new()
	host.name = "CampaignDialogue"
	var relay: DoneRelay = host._relay
	room.add_child(host)
	host._begin(room, story_id, resource)
	var result: Variant = await relay.finished
	return bool(result)

## 临场单句：战斗中可反复触发的一句剧情，同样冻结房间、自动播完，同房正在播放时排队，不记入 seen。
static func play_line(room: Node, speaker: String, text: String) -> bool:
	if not _room_alive(room) or text.is_empty():
		return false
	var busy: CampaignDialogue = _active_host(room)
	while busy != null:
		var busy_relay: DoneRelay = busy._relay
		await busy_relay.finished
		if not is_instance_valid(room) or not _room_alive(room):
			return false
		busy = _active_host(room)
	var line: DialogueLine = DialogueLine.new()
	line.speaker = speaker
	line.text = text
	var resource: DialogueScript = DialogueScript.new()
	resource.lines.append(line)
	var host: CampaignDialogue = CampaignDialogue.new()
	host.name = "CampaignDialogue"
	var relay: DoneRelay = host._relay
	room.add_child(host)
	host._begin(room, "", resource)
	var result: Variant = await relay.finished
	return bool(result)

## 是否登记了该剧情（整段台词资源或其他剧情中的一段）。
static func has_story(story_id: String) -> bool:
	return STORY_PATHS.has(story_id) or STORY_SLICES.has(story_id)

## 本次实际播放的台词：整段资源、其他剧情中的一段，或战斗模式下改播的版本。
static func story_lines(story_id: String) -> DialogueScript:
	if STORY_SLICES.has(story_id):
		var slice: Array = STORY_SLICES[story_id] as Array
		return _slice(load(str(STORY_PATHS[str(slice[0])])) as DialogueScript, int(slice[1]), int(slice[2]))
	if not STORY_PATHS.has(story_id):
		return null
	if BATTLE_VARIANTS.has(story_id) and RunMode.is_battle():
		return load(str(BATTLE_VARIANTS[story_id])) as DialogueScript
	return load(str(STORY_PATHS[story_id])) as DialogueScript

## 复制来源台词中 [from, to) 的几句；共用台词行对象，不改来源资源。
static func _slice(source: DialogueScript, from: int, to: int) -> DialogueScript:
	if source == null:
		return null
	var result: DialogueScript = DialogueScript.new()
	for index: int in range(maxi(from, 0), mini(to, source.lines.size())):
		result.lines.append(source.lines[index])
	return result

## 本局是否已完整看过该剧情（重试保留，新局 reset_run 清零）；
## 操作指引类（SaveManager.OPERATION_GUIDES）在战斗模式一律视为已看过，剧情模式每局完整播放。
static func has_seen(story_id: String) -> bool:
	if bool(GameState.campaign_dialogue_seen.get(story_id, false)):
		return true
	var saves: Node = GameState.get_node_or_null("/root/SaveManager")
	return saves != null and bool(saves.call("guide_seen", story_id))

## 房间仍可用于播放：存在、在树中且没有排队释放。
static func _room_alive(room: Node) -> bool:
	return is_instance_valid(room) and room.is_inside_tree() and not room.is_queued_for_deletion()

## 找到本房仍在播放（未结算）的宿主；已结算待释放的不算。
static func _active_host(room: Node) -> CampaignDialogue:
	for child: Node in room.get_children():
		var host: CampaignDialogue = child as CampaignDialogue
		if host != null and not host._closed and not host.is_queued_for_deletion():
			return host
	return null

## 按实例 id 取仍存活的节点；已释放或已排队释放返回 null（不对旧引用做 as 转换）。
static func _live_node(id: int) -> Node:
	if id == 0:
		return null
	var object: Object = instance_from_id(id)
	if object == null or not is_instance_valid(object) or not (object is Node):
		return null
	var node: Node = object as Node
	return null if node.is_queued_for_deletion() else node

## 宿主自身 ALWAYS：房间根被停住、或暂停菜单打开时仍能同步面板显隐。
func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS

## 冻结房间、建对白面板并从首句开始播放。
func _begin(room: Node, story_id: String, resource: DialogueScript) -> void:
	_story_id = story_id
	_room_id = room.get_instance_id()
	_freeze_room(room)
	_capture_squad(room)
	_dialogue = SquadDialogue.new()
	_dialogue.name = "CampaignDialoguePanel"
	add_child(_dialogue)
	if story_id == "chapter4_ending":
		_dialogue.layer = 131
	_dialogue.finished.connect(_on_dialogue_finished)
	_dialogue.play_exchange(_build_exchange(resource))
	_skippable = true
	_dialogue.set_link_text(SKIP_HINT)
	_sync_visibility()

## 长按 Enter 整段跳过，按播完结算；暂停菜单打开时不响应。
func _update_skip(delta: float) -> void:
	if not _skippable or _closed or get_tree().paused:
		return
	_skip_held = _skip_held + delta if Input.is_key_pressed(KEY_ENTER) or Input.is_key_pressed(KEY_KP_ENTER) else 0.0
	if _skip_held >= SKIP_HOLD_SECONDS:
		_on_dialogue_finished()

## 台词资源 -> 交换表：队员代理、Boss与米莎的真实帧；其他无素材说话人隐藏头像。
func _build_exchange(resource: DialogueScript) -> Array[Dictionary]:
	var exchange: Array[Dictionary] = []
	var proxies: Dictionary = {}
	for line: DialogueLine in resource.lines:
		var speaker_name: String = line.speaker if not line.speaker.is_empty() else "W"
		var entry: Dictionary = {"text": line.text, "name": speaker_name}
		if speaker_name == "百夫长":
			entry["frames"] = CENTURION_FRAMES
		elif speaker_name == "萨卡兹们":
			entry["frames"] = SARKAZ_FRAMES
		elif speaker_name == "陈":
			entry["frames"] = CHEN_FRAMES
		elif speaker_name == "星熊":
			entry["frames"] = HOSHIGUMA_FRAMES
		elif speaker_name == "米莎":
			entry["frames"] = MISHA_FRAMES
		elif ROLE_IDS.has(speaker_name):
			var role: String = str(ROLE_IDS[speaker_name])
			if not proxies.has(role):
				var proxy: PortraitProxy = PortraitProxy.new()
				proxy.name = "Portrait_" + role
				proxy.role_id = role
				proxy.visible = false
				add_child(proxy)
				proxies[role] = proxy
			entry["speaker"] = proxies[role]
		else:
			entry["hide_portrait"] = true
		exchange.append(entry)
	return exchange

## 冻结房间：先登记将停住的碰撞体与显式 PAUSABLE 后代，再把房间根切到 DISABLED。
func _freeze_room(room: Node) -> void:
	_restored = false
	_room_mode = room.process_mode
	_scan(room, true)
	room.process_mode = Node.PROCESS_MODE_DISABLED

## 递归登记：freezing 表示该节点在房间根停住后是否也会停住（INHERIT 沿用父级，PAUSABLE 单独停）。
func _scan(node: Node, freezing: bool) -> void:
	for child: Node in node.get_children():
		if child == self:
			continue
		var child_freezing: bool = freezing
		match child.process_mode:
			Node.PROCESS_MODE_PAUSABLE:
				child_freezing = true
			Node.PROCESS_MODE_DISABLED, Node.PROCESS_MODE_ALWAYS, Node.PROCESS_MODE_WHEN_PAUSED:
				child_freezing = false
		if child_freezing and child is CollisionObject2D:
			var body: CollisionObject2D = child as CollisionObject2D
			_bodies[child.get_instance_id()] = body.disable_mode
			body.disable_mode = CollisionObject2D.DISABLE_MODE_MAKE_STATIC
		if child is SquadDialogue and (child as CanvasLayer).visible:
			_hidden_panels.append(child.get_instance_id())
			(child as CanvasLayer).visible = false
		if child.process_mode == Node.PROCESS_MODE_PAUSABLE:
			_paused_nodes[child.get_instance_id()] = child.process_mode
			child.process_mode = Node.PROCESS_MODE_DISABLED
		_scan(child, child_freezing)

## 主线队伍：记录并接管 cinematic；没有主线队伍的单人房直接跳过。
func _capture_squad(room: Node) -> void:
	var squad: Node = room.get_node_or_null("MainlineSquad")
	if squad == null or squad.get("cinematic") == null:
		return
	_squad_id = squad.get_instance_id()
	_squad_cinematic = bool(squad.get("cinematic"))
	_squad_phase = str(squad.get("phase"))
	squad.set("cinematic", true)

## 还原冻结快照；只处理仍有效且未排队释放的节点，绝不复活已释放对象。
func _restore() -> void:
	if _restored:
		return
	_restored = true
	var room: Node = _live_node(_room_id)
	if room != null:
		room.process_mode = _room_mode as Node.ProcessMode
	for id: int in _paused_nodes.keys():
		var node: Node = _live_node(id)
		if node != null and node.process_mode == Node.PROCESS_MODE_DISABLED:
			node.process_mode = int(_paused_nodes[id]) as Node.ProcessMode
	for id: int in _bodies.keys():
		var body: CollisionObject2D = _live_node(id) as CollisionObject2D
		if body != null:
			body.disable_mode = int(_bodies[id]) as CollisionObject2D.DisableMode
	var tree_paused: bool = is_inside_tree() and get_tree().paused
	for id: int in _hidden_panels:
		var panel: CanvasLayer = _live_node(id) as CanvasLayer
		if panel != null:
			panel.visible = not tree_paused
	var squad: Node = _live_node(_squad_id)
	if squad != null and str(squad.get("phase")) == _squad_phase and bool(squad.get("cinematic")):
		squad.set("cinematic", _squad_cinematic)
	_paused_nodes.clear()
	_bodies.clear()
	_hidden_panels.clear()

## 宿主每帧（含暂停）同步显隐：暂停菜单打开时收起对白，与主线 set_pause_presentation 口径一致。
func _process(delta: float) -> void:
	_sync_visibility()
	_update_skip(delta)

## 对白随树暂停显隐；被收起的其他对白面板在播放期间保持隐藏（主线退出暂停时会把它重新显示）。
func _sync_visibility() -> void:
	if _closed or _dialogue == null or not is_inside_tree():
		return
	_dialogue.visible = not get_tree().paused
	for id: int in _hidden_panels:
		var panel: CanvasLayer = _live_node(id) as CanvasLayer
		if panel != null and panel.visible:
			panel.visible = false

## 最后一句播完：先写入本局 seen，再还原现场并结算为完成。
func _on_dialogue_finished() -> void:
	if _closed:
		return
	if not _story_id.is_empty():
		GameState.campaign_dialogue_seen[_story_id] = true
	_close(true)

## 换房、重试重载或宿主被移除：按取消结算，不写 seen。
func _exit_tree() -> void:
	_close(false)

## 唯一结算入口：还原冻结、收起面板、帧末发出结果并释放宿主；完成与取消只走一次。
func _close(completed: bool) -> void:
	if _closed:
		return
	_closed = true
	_restore()
	if is_instance_valid(_dialogue):
		_dialogue.cancel()
		_dialogue.visible = false
	done.emit(completed)
	_relay.emit_result.call_deferred(completed)
	if not is_queued_for_deletion():
		queue_free()
