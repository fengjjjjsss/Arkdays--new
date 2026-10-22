extends "res://_tools/tests/support/test_harness.gd"

## =============================================================================
## test_campaign_dialogue - 独立剧情旁支 CampaignDialogue.play_once 回归
## =============================================================================
## 运行：godot --headless --path <项目根> --script res://_tools/tests/ui/test_campaign_dialogue.gd
## 覆盖：三段台词内容与说话人/头像、冻结与还原、显式 PAUSABLE 面板、ALWAYS 菜单不动、
##       主线 cinematic 保存还原、树暂停时不推进且不被解开、完整播放才写 seen、
##       重复调用不重播、同房并发排队、中途换房取消不死锁不写 seen、已释放节点不复活、
##       重试保留 / reset_run 清零，以及真实 floor1_0 单人房与 chapter3_heart 队伍房烟测。
## =============================================================================

var CAMPAIGN: Script = null ## autoload就绪后加载，避免SceneTree脚本预载时GameState尚未注册。
const PORTRAITS: Script = preload("res://scene/ui/squad_portraits.gd")
const SPEAKERS: Array[String] = ["W", "弑君者", "碎骨", "百夫长"]

## 主线队伍替身：只提供 play_once 读写的 cinematic 与 phase。
class FakeSquad extends Node:
	var cinematic: bool = false ## 模拟主线剧情锁。
	var phase: String = "playing" ## 模拟主线阶段。

var results: Dictionary = {} ## 标签 -> play_once 返回值（尚未返回时不存在）。

## autoload 初始化后再开跑。
func _initialize() -> void:
	call_deferred("_run")

## 记录一次断言。
## 以独立协程调用 play_once，结果按标签记下，便于在播放中途检查现场。
func _launch(tag: String, room: Node, story_id: String) -> void:
	var value: Variant = await CAMPAIGN.play_once(room, story_id)
	results[tag] = bool(value)

## 等待若干渲染帧。
func _frames(count: int) -> void:
	for index: int in range(count):
		await process_frame

## 等某个标签返回，最多 limit 帧；超时视为死锁。
func _wait_result(tag: String, limit: int = 60) -> bool:
	for index: int in range(limit):
		if results.has(tag):
			return true
		await process_frame
	return results.has(tag)

## 取房间里仍在播放的宿主节点（直接子节点）。
func _host(room: Node) -> Node:
	for child: Node in room.get_children():
		if child.get_script() == CAMPAIGN and not bool(child.get("_closed")):
			return child
	return null

## 统计房间里的宿主数量（含已结算待释放的）。
func _host_count(room: Node) -> int:
	var count: int = 0
	for child: Node in room.get_children():
		if child.get_script() == CAMPAIGN:
			count += 1
	return count

## 把宿主当前的对白逐句推完（关闭面板自身 _process，手动推进）。
func _finish_lines(host: Node) -> void:
	var panel: Node = host.get("_dialogue")
	panel.set_process(false)
	var total: int = (panel.get("_lines") as Array).size()
	for index: int in range(total):
		panel.call("_process", 30.0)

## 当前头像像素，用来比对头像来源。
func _portrait_bytes(panel: Node) -> PackedByteArray:
	var rect: TextureRect = panel.get("_portrait") as TextureRect
	if rect == null or rect.texture == null:
		return PackedByteArray()
	return rect.texture.get_image().get_data()

## 搭最小房间：玩家刚体 + Timer + 主线替身(内含显式 PAUSABLE 面板) + ALWAYS 菜单 + 待释放节点。
func _make_room() -> Node2D:
	var room: Node2D = Node2D.new()
	room.name = "FakeRoom"
	var body: CharacterBody2D = CharacterBody2D.new()
	body.name = "Player"
	var shape: CollisionShape2D = CollisionShape2D.new()
	shape.shape = CircleShape2D.new()
	body.add_child(shape)
	room.add_child(body)
	var timer: Timer = Timer.new()
	timer.name = "Timer"
	timer.wait_time = 100.0
	timer.autostart = true
	room.add_child(timer)
	var squad: FakeSquad = FakeSquad.new()
	squad.name = "MainlineSquad"
	room.add_child(squad)
	var panel: SquadDialogue = SquadDialogue.new()
	panel.name = "MainPanel"
	squad.add_child(panel)
	var menu: Node = Node.new()
	menu.name = "Menu"
	menu.process_mode = Node.PROCESS_MODE_ALWAYS
	room.add_child(menu)
	var doomed: Node = Node.new()
	doomed.name = "Doomed"
	doomed.process_mode = Node.PROCESS_MODE_PAUSABLE
	room.add_child(doomed)
	root.add_child(room)
	return room

## 正式切场景并等待房间与队伍安装完成。
func _enter(path: String) -> void:
	paused = false
	change_scene_to_file(path)
	await scene_changed
	await _frames(8)
	for index: int in range(4):
		await physics_frame
	var ui: Node = current_scene.get_node_or_null("UI")
	if ui != null and bool(ui.get("level_intro_playing")):
		_check(current_scene.process_mode == Node.PROCESS_MODE_DISABLED, "Title presentation keeps the real room frozen before dialogue")
		var deadline: int = Time.get_ticks_msec() + 6000
		while bool(ui.get("level_intro_playing")) and Time.get_ticks_msec() < deadline:
			await process_frame
		_check(not bool(ui.get("level_intro_playing")), "Actual title completes before real-room dialogue smoke test")
		await _frames(2)

## 三段台词资源：存在、说话人合法、关键情报与教学点齐全。
func _check_resources() -> void:
	for story_id: String in ["first_loot_surprise", "chapter3_outro", "chapter4_intro"]:
		var path: String = str(CAMPAIGN.STORY_PATHS[story_id])
		var resource: DialogueScript = load(path) as DialogueScript
		_check(resource != null and not resource.lines.is_empty(), "台词资源可加载且非空 %s" % story_id)
		if resource == null:
			continue
		var joined: String = ""
		var names: Array[String] = []
		for line: DialogueLine in resource.lines:
			_check(SPEAKERS.has(line.speaker), "说话人在现有角色内 %s: %s" % [story_id, line.speaker])
			_check(not line.text.is_empty() and line.text.length() <= 24, "台词为短分句 %s: %s" % [story_id, line.text])
			names.append(line.speaker)
			joined += line.text
		match story_id:
			"first_loot_surprise":
				_check(names.all(func(n: String) -> bool: return n == "W"), "首次清房只有 W 说话（单人房可播）")
				_check(joined.contains("惊喜") and joined.contains("E") and joined.contains("三秒"), "惊喜引导含选择、E 键与三秒")
			"chapter3_outro":
				_check(names[0] == "百夫长" and joined.contains("认输"), "第三章结尾百夫长先认输")
				_check(joined.contains("罗德岛") and joined.contains("龙门"), "百夫长给出罗德岛在龙门的情报")
			"chapter4_intro":
				for word: String in ["罗德岛", "龙门", "整合运动", "红门", "蓝门", "支援", "占下", "夺回", "全占下"]:
					_check(joined.contains(word), "第四章开场教学含 %s" % word)

## Expected Boss portrait bytes come directly from each character's real front frames.
func _boss_portrait(frames: SpriteFrames) -> PackedByteArray:
	var image: Image = frames.get_frame_texture(&"move_front", 0).get_image()
	var bounds: Rect2i = image.get_used_rect()
	bounds.size.y = maxi(1, int(ceil(float(bounds.size.y) * 0.55)))
	return image.get_region(bounds).get_data()

## Exact new dialogue, real Chen/Hoshiguma portraits, portraitless Misha and seen lifecycle.
func _check_boss_stories() -> void:
	var expected: Dictionary = {
		"chapter4_boss_intro": [["陈", "不法分子接近，全体警戒！"], ["W", "喂喂陈sir，我们是来救人的，你才是绑匪吧"], ["W", "还有那位······博士~"], ["碎骨", "那是，米莎！"]],
		"chapter4_boss_outro": [["星熊", "晖洁！"], ["陈", "嘁，我没事，不许撤······呃啊！"], ["星熊", "全体撤退！"]],
		"chapter4_ending": [["米莎", "你到底是······"], ["米莎", "亚，亚历克斯！"]]
	}
	var room: Node2D = _make_room()
	await _frames(2)
	for story_id: String in expected:
		_check(CAMPAIGN.STORY_PATHS.has(story_id), "New story registered " + story_id)
		var resource: DialogueScript = load(str(CAMPAIGN.STORY_PATHS[story_id])) as DialogueScript
		var lines: Array = expected[story_id]
		_check(resource != null and resource.lines.size() == lines.size(), "Exact line count " + story_id)
		if resource == null or resource.lines.size() != lines.size():
			continue
		_launch(story_id, room, story_id)
		await _frames(1)
		var host: Node = _host(room)
		_check(host != null, "Registered story plays " + story_id)
		if host == null:
			continue
		var panel: Node = host.get("_dialogue")
		panel.set_process(false)
		for index: int in range(lines.size()):
			var name: String = str(lines[index][0])
			var text: String = str(lines[index][1])
			_check(resource.lines[index].speaker == name and resource.lines[index].text == text, "Exact authored line " + story_id + str(index))
			_check((panel.get("_name_label") as Label).text == name and (panel.get("_text_label") as Label).text == text, "Displayed speaker and line " + story_id + str(index))
			var rect: TextureRect = panel.get("_portrait") as TextureRect
			if name == "米莎":
				_check(not rect.visible and rect.texture == null, "Misha hides portrait without borrowing another speaker")
			elif name in ["陈", "星熊"]:
				var frames: SpriteFrames = CAMPAIGN.CHEN_FRAMES if name == "陈" else CAMPAIGN.HOSHIGUMA_FRAMES
				_check(rect.visible and _portrait_bytes(panel) == _boss_portrait(frames), "Real front upper-body portrait " + name)
				_check(_portrait_bytes(panel) != PORTRAITS.for_role("w").get_image().get_data(), "Boss portrait is not W " + name)
			else:
				var role: String = str(CAMPAIGN.ROLE_IDS[name])
				_check(rect.visible and _portrait_bytes(panel) == PORTRAITS.for_role(role).get_image().get_data(), "Existing teammate portrait retained " + name)
			panel.call("_process", 30.0)
		_check(await _wait_result(story_id) and bool(results[story_id]), "Story completes through real callback " + story_id)
		_check(bool(CAMPAIGN.has_seen(story_id)), "New story records seen only after completion " + story_id)
		await _frames(2)
	var panel: SquadDialogue = SquadDialogue.new()
	room.add_child(panel)
	var exchange: Array[Dictionary] = [{"text": "米莎", "name": "米莎", "hide_portrait": true}, {"text": "陈", "name": "陈", "frames": CAMPAIGN.CHEN_FRAMES}]
	panel.play_exchange(exchange)
	_check(not (panel.get("_portrait") as TextureRect).visible, "Portraitless entry hides an existing portrait column")
	panel.call("_process", 30.0)
	_check((panel.get("_portrait") as TextureRect).visible and _portrait_bytes(panel) == _boss_portrait(CAMPAIGN.CHEN_FRAMES), "Next speaker restores the real portrait")
	panel.cancel()
	room.queue_free()
	await _frames(2)

## 冻结、还原、暂停、seen、重复调用、头像与已释放节点。
func _check_fake_room() -> void:
	var game_state: Node = root.get_node("GameState")
	game_state.call("reset_run")
	var room: Node2D = _make_room()
	await _frames(2)
	var body: CharacterBody2D = room.get_node("Player") as CharacterBody2D
	var timer: Timer = room.get_node("Timer") as Timer
	var squad: Node = room.get_node("MainlineSquad")
	var main_panel: CanvasLayer = room.get_node("MainlineSquad/MainPanel") as CanvasLayer
	var menu: Node = room.get_node("Menu")
	var doomed: Node = room.get_node("Doomed")
	var original_body_mode: int = body.disable_mode
	_launch("first", room, "first_loot_surprise")
	await _frames(1)
	var host: Node = _host(room)
	_check(host != null, "play_once 在房间下创建宿主")
	if host == null:
		return
	var panel: Node = host.get("_dialogue")
	_check(bool(panel.call("is_playing")) and (panel as CanvasLayer).visible, "对白开始播放并可见")
	_check(room.process_mode == Node.PROCESS_MODE_DISABLED, "房间根被切到 DISABLED")
	_check(not body.can_process() and not timer.can_process(), "玩家与 Timer 随房间停住")
	_check(body.disable_mode == CollisionObject2D.DISABLE_MODE_MAKE_STATIC, "碰撞体冻结期改为 MAKE_STATIC，不移出物理空间")
	_check(main_panel.process_mode == Node.PROCESS_MODE_DISABLED and not main_panel.visible, "主线显式 PAUSABLE 面板被单独停住并收起")
	_check(menu.process_mode == Node.PROCESS_MODE_ALWAYS and menu.can_process(), "ALWAYS 菜单不受影响")
	_check(bool(squad.get("cinematic")), "主线 cinematic 期间置 true")
	_check(host.can_process() and panel.can_process(), "对白宿主与面板自身保持运行")
	_check(not paused, "不使用 SceneTree.paused")
	var time_left: float = timer.time_left
	await _frames(3)
	_check(is_equal_approx(time_left, timer.time_left), "冻结期间 Timer 不走时")
	var elapsed: float = float(panel.get("_elapsed"))
	_check(elapsed > 0.0, "未暂停时对白自身在推进")
	paused = true
	await _frames(3)
	_check(is_equal_approx(elapsed, float(panel.get("_elapsed"))), "树暂停时对白不再推进")
	_check(not (panel as CanvasLayer).visible, "暂停菜单打开时对白隐藏")
	_check(paused, "模块不会解开外部暂停")
	paused = false
	await _frames(2)
	_check((panel as CanvasLayer).visible, "退出暂停后对白重新显示")
	_check((panel.get("_name_label") as Label).text == "W", "首次清房首句说话人为 W")
	var w_portrait: Texture2D = PORTRAITS.for_role("w")
	_check(w_portrait != null and _portrait_bytes(panel) == w_portrait.get_image().get_data(), "W 头像复用 squad_portraits 现行头像")
	doomed.queue_free()
	await _frames(1)
	_finish_lines(host)
	_check(await _wait_result("first"), "完整播放后 play_once 返回")
	_check(bool(results.get("first", false)), "完整播放返回 true")
	_check(bool((game_state.get("campaign_dialogue_seen") as Dictionary).get("first_loot_surprise", false)), "完整播放后写入 seen")
	_check(room.process_mode == Node.PROCESS_MODE_INHERIT, "房间根 process_mode 还原")
	_check(body.can_process() and timer.can_process(), "玩家与 Timer 恢复运行")
	_check(body.disable_mode == original_body_mode, "碰撞体 disable_mode 还原")
	_check(main_panel.process_mode == Node.PROCESS_MODE_PAUSABLE and main_panel.visible, "主线面板模式与显示还原")
	_check(not bool(squad.get("cinematic")), "主线 cinematic 还原为原值 false")
	_check(not is_instance_valid(doomed), "播放中释放的节点没有被复活")
	await _frames(2)
	_check(_host_count(room) == 0, "结算后宿主已释放")
	_launch("again", room, "first_loot_surprise")
	await _frames(1)
	_check(results.has("again") and not bool(results["again"]) and _host_count(room) == 0, "同一局重复调用不重播")
	_check(room.process_mode == Node.PROCESS_MODE_INHERIT, "跳过时不冻结房间")
	## 第三章结尾：百夫长头像 + 同房并发排队 + 主线播放中自己开新剧情时不抢还原。
	_launch("c1", room, "chapter3_outro")
	_launch("c2", room, "chapter3_outro")
	await _frames(1)
	_check(_host_count(room) == 1, "同房并发只建一个宿主")
	host = _host(room)
	panel = host.get("_dialogue")
	_check((panel.get("_name_label") as Label).text == "百夫长", "第三章结尾首句为百夫长")
	var centurion: PackedByteArray = _portrait_bytes(panel)
	_check(not centurion.is_empty() and centurion != w_portrait.get_image().get_data(), "百夫长使用动作帧头像")
	squad.set("phase", "outro")
	_finish_lines(host)
	_check(await _wait_result("c1") and bool(results["c1"]), "排队首个调用完整播放")
	_check(await _wait_result("c2") and not bool(results["c2"]), "排队第二个调用因已看过而跳过")
	_check(bool(squad.get("cinematic")), "主线播放期间自己换了 phase 时不还原 cinematic")
	squad.set("cinematic", false)
	squad.set("phase", "playing")
	await _frames(2)
	_check(_host_count(room) == 0, "排队结束后没有残留宿主")
	room.queue_free()
	await _frames(2)

## 中途换房（房间被删）：结果为 false、不写 seen、不死锁。
func _check_cancel() -> void:
	var room: Node2D = _make_room()
	await _frames(2)
	_launch("cancel", room, "chapter4_intro")
	await _frames(2)
	_check(_host(room) != null, "取消测试：对白已开始")
	room.queue_free()
	_check(await _wait_result("cancel"), "房间释放后 play_once 及时返回（不死锁）")
	_check(not bool(results.get("cancel", true)), "中途取消返回 false")
	var seen: Dictionary = root.get_node("GameState").get("campaign_dialogue_seen")
	_check(not seen.has("chapter4_intro"), "中途取消不写 seen")

## 重试保留、新局清零。
func _check_run_lifecycle() -> void:
	var game_state: Node = root.get_node("GameState")
	game_state.call("capture_room_checkpoint", 3.0, 0.0)
	game_state.call("restore_room_checkpoint")
	var seen: Dictionary = game_state.get("campaign_dialogue_seen")
	_check(seen.has("first_loot_surprise") and seen.has("chapter3_outro"), "重试(restore_room_checkpoint)保留 seen")
	game_state.call("reset_run")
	seen = game_state.get("campaign_dialogue_seen")
	_check(seen.is_empty(), "reset_run 新局清零 seen")

## 真实房间烟测：floor1_0 W 单人房与 chapter3_heart 三人队伍房。
func _check_real_rooms() -> void:
	var game_state: Node = root.get_node("GameState")
	game_state.call("reset_run")
	await _enter("res://scene/floor1/floor1_0.tscn")
	var room: Node = current_scene
	var player: Node = room.get_node_or_null("Player")
	_launch("real_floor1", room, "first_loot_surprise")
	await _frames(1)
	var host: Node = _host(room)
	_check(host != null and player != null, "floor1_0 单人房可播放")
	if host != null and player != null:
		_check(not player.can_process() and not paused, "floor1_0 玩家被冻结且树未暂停")
		_finish_lines(host)
		_check(await _wait_result("real_floor1") and bool(results["real_floor1"]), "floor1_0 完整播放返回 true")
		_check(player.can_process(), "floor1_0 玩家恢复运行")
	await _enter("res://scene/chapter3/chapter3_heart.tscn")
	room = current_scene
	var squad: Node = room.get_node_or_null("MainlineSquad")
	var spawner: Node = room.get_node_or_null("WaveSpawner")
	var before_cinematic: bool = bool(squad.get("cinematic")) if squad != null else false
	var before_phase: String = str(squad.get("phase")) if squad != null else ""
	_launch("real_heart", room, "chapter3_outro")
	await _frames(1)
	host = _host(room)
	_check(host != null and squad != null, "chapter3_heart 队伍房可播放")
	if host != null and squad != null:
		_check(bool(squad.get("cinematic")), "chapter3_heart 播放期间主线 cinematic 为 true")
		_check(spawner == null or not spawner.can_process(), "chapter3_heart 波次刷怪器被冻结")
		_finish_lines(host)
		_check(await _wait_result("real_heart") and bool(results["real_heart"]), "chapter3_heart 完整播放返回 true")
		var expected: bool = before_cinematic if str(squad.get("phase")) == before_phase else true
		_check(bool(squad.get("cinematic")) == expected, "chapter3_heart 主线 cinematic 按规则还原")
		_check(room.process_mode == Node.PROCESS_MODE_INHERIT, "chapter3_heart 房间根还原")
	_launch("real_switch", room, "chapter4_intro")
	await _frames(1)
	await _enter("res://scene/floor1/floor1_0.tscn")
	_check(await _wait_result("real_switch") and not bool(results["real_switch"]), "真实换房取消返回 false 且不死锁")
	_check(not bool((game_state.get("campaign_dialogue_seen") as Dictionary).get("chapter4_intro", false)), "真实换房取消不写 seen")

## 依次跑全部用例并输出汇总。
func _run() -> void:
	CAMPAIGN = load("res://scene/systems/campaign_dialogue.gd") as Script
	_check_resources()
	await _check_fake_room()
	await _check_cancel()
	_check_run_lifecycle()
	await _check_boss_stories()
	await _check_real_rooms()
	paused = false
	if current_scene != null:
		current_scene.queue_free()
	await process_frame
	for channel: Node in root.find_children("*", "AudioStreamPlayer", true, false):
		channel.call("stop")
		channel.set("stream", null)
	await create_timer(0.3).timeout
	print("CAMPAIGN_DIALOGUE_%s checks=%d failures=%d" % ["PASS" if failures == 0 else "FAIL", checks, failures])
	quit(0 if failures == 0 else 1)
