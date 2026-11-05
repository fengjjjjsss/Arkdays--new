extends "res://_tools/tests/support/test_harness.gd"
## autoload初始化后加载正式场景。
func _initialize() -> void:
	call_deferred("_run")
## 验证实际顺序，不把流程模拟称为实战。
## 正式切场景，等待角色安装。
func _enter(path: String) -> void:
	paused = false
	change_scene_to_file(path)
	await scene_changed
	for frame: int in range(8):
		await process_frame
	for frame: int in range(4):
		await physics_frame
## 读取当前对应的头像像素。
func _portrait(dialogue: Node) -> PackedByteArray:
	return (dialogue.get("_portrait") as TextureRect).texture.get_image().get_data()
## 验证标题、多人回应、结算锁与逐句头像。
func _run() -> void:
	## 操作指引按存档只播一次；脱离槽位，结果不随本机存档变化，也不写入玩家存档。
	root.get_node("SaveManager").set("active_slot", -1)
	root.get_node("GameState").call("reset_run")
	await _enter("res://scene/floor1/floor1_4.tscn")
	var room: Node = current_scene
	var manager: Node = room.get_node("MainlineSquad")
	var dialogue: Node = manager.get("_dialogue")
	var ui: Node = room.get_node("UI")
	var spawner: Node = room.get_node("WaveSpawner")
	_check(bool(ui.get("level_intro_playing")) and manager.get("phase") == "title", "0-4先显示原关卡标题")
	_check(not bool(dialogue.call("is_playing")), "标题期间尚未显示对话")
	_check(int(spawner.get("_current_wave_index")) == -1 and not bool(spawner.get("enabled")), "标题期间波次不开始")
	_check((ui.get_node("LevelIntro").get_child(0) as Label).text == "乐此不疲", "0-4标题去掉编号后文字准确")
	paused = true
	await create_timer(0.4).timeout
	_check(bool(ui.get("level_intro_playing")) and not bool(dialogue.call("is_playing")), "暂停不会跨过标题开始剧情")
	paused = false
	await ui.level_intro_finished
	await process_frame
	dialogue.set_process(false)
	_check(bool(dialogue.call("is_playing")) and manager.get("phase") == "intro", "标题结束后开始两句对白")
	_check(int(spawner.get("_current_wave_index")) == -1, "第一句播出前无波次")
	dialogue.call("_process",30.0)
	_check(int(spawner.get("_current_wave_index")) == -1 and bool(manager.get("cinematic")), "第二句完成前依然锁战斗")
	dialogue.call("_process",30.0)
	_check(int(spawner.get("_current_wave_index")) == 0 and not bool(manager.get("cinematic")), "最后一句结束才启动首波")
	root.get_node("GameState").set("kingslayer_unlocked",true)
	await _enter("res://scene/floor2/floor2_canal.tscn")
	room = current_scene
	manager = room.get_node("MainlineSquad")
	## 进场提示在标题播完后再等3.5秒，等到对白真正开始。
	for step: int in range(150):
		dialogue = manager.get("_dialogue")
		if dialogue != null and bool(dialogue.call("is_playing")):
			break
		await create_timer(0.1,false).timeout
	dialogue.set_process(false)
	_check((dialogue.get("_lines") as Array).size() == 3, "1-2弑君者两句后追加W一句")
	_check((dialogue.get("_name_label") as Label).text == "弑君者", "教学前两句为弑君者")
	var king_portrait: PackedByteArray = _portrait(dialogue)
	dialogue.call("_process",30.0)
	dialogue.call("_process",30.0)
	_check((dialogue.get("_name_label") as Label).text == "W", "W回应切换说话人")
	_check((dialogue.get("_text_label") as Label).text == "好了好了这些我都知道，倒是你，别太早死了。", "W回应原文准确")
	var w_portrait: PackedByteArray = _portrait(dialogue)
	var w_icon: Image = ((load("res://scene/ui/squad_portraits.gd") as Script).call("for_role", "w") as Texture2D).get_image()
	_check(w_portrait == w_icon.get_data() or w_portrait == w_icon.get_region(w_icon.get_used_rect()).get_data(), "W对白使用现行W头像像素")
	_check(w_portrait != king_portrait, "W回应使用不同于弑君者的实际头像")
	dialogue.call("_process",30.0)
	_check(not bool(manager.get("cinematic")), "W回应结束才恢复现场")
	await _enter("res://scene/floor2/floor2_arena.tscn")
	room = current_scene
	manager = room.get_node("MainlineSquad")
	room.get_node("WaveSpawner").emit_signal("all_waves_cleared")
	dialogue = manager.get("_dialogue")
	dialogue.set_process(false)
	ui = room.get_node("UI")
	_check(manager.get("phase") == "skull_outro" and not paused and int(ui.get("_game_state")) == 1, "1-7清场后先对白而非立即胜利")
	_check((manager.get("members") as Array).size() == 2, "战后对白不提前加入第三成员")
	var names: Array[String] = ["碎骨","碎骨","弑君者","W","W","W","碎骨"]
	var texts: Array[String] = ["我输了，随你们处置","米莎......对不起......","要做掉吗？","别那么着急嘛","你在找你姐姐对吧？","我需要一个帮手，跟我走，你们会团聚的","......多谢手下留情"]
	var skull_portrait: PackedByteArray = _portrait(dialogue)
	var skull_frames: SpriteFrames = load("res://resources/animation/reunion/reunion_skullshatterer_frames.tres") as SpriteFrames
	var living_image: Image = skull_frames.get_frame_texture(&"move",0).get_image()
	var head_bounds: Rect2i = living_image.get_used_rect()
	head_bounds.size.y = maxi(1,int(ceil(float(head_bounds.size.y)*0.65)))
	_check(skull_portrait == living_image.get_region(head_bounds).get_data(), "碎骨头像取正常动作头部而非倒地帧")
	_check(skull_portrait != king_portrait and skull_portrait != w_portrait, "碎骨使用自身原动画素材的头像")
	for index: int in range(texts.size()):
		_check((dialogue.get("_name_label") as Label).text == names[index], "逐句说话人正确 %d" % index)
		_check((dialogue.get("_text_label") as Label).text == texts[index], "逐句文本正确 %d" % index)
		_check(not paused and int(ui.get("_game_state")) == 1, "句尾完成前不显示结算 %d" % index)
		_check(_portrait(dialogue) == (skull_portrait if names[index] == "碎骨" else king_portrait if names[index] == "弑君者" else w_portrait), "逐句对应同一角色头像 %d" % index)
		dialogue.call("_process",30.0)
	## 1-7 之后新增章首补给房，战后对白结束时不再直接结算胜利，而是招募碎骨并开门。
	var gate: Node = room.get_node("LevelGate")
	_check(not paused and int(ui.get("_game_state")) == 1, "最后一句完成后不结算胜利，转为开门")
	_check((manager.get("members") as Array).size() == 3, "战后对白结束招募碎骨成三人")
	_check(bool(gate.get("gate_active")) and str(gate.get("next_level_path")) == "res://scene/chapter3/chapter3_reward0.tscn",
			"开门指向章首补给房 chapter3_reward0")
	paused = false
	current_scene.queue_free()
	await process_frame
	for channel: Node in root.find_children("*","AudioStreamPlayer",true,false):
		channel.call("stop")
		channel.set("stream",null)
	await create_timer(0.3).timeout
	print("STORY_SEQUENCE_%s checks=%d failures=%d" % ["PASS" if failures == 0 else "FAIL",checks,failures])
	quit(0 if failures == 0 else 1)
