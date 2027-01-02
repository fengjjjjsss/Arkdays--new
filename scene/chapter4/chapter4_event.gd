## ===== 第四章实体事件房：走近实物，用E/Enter交互与确认 =====
extends Node2D

const EVENTS: Script = preload("res://scene/chapter4/chapter4_events.gd") ## 交易与持久状态。
var room: Node2D = null ## 实际安全房根。
var kind: String = "" ## 房间事件身份。
var chapter: int = 4 ## 实际层级，不按共用控制器目录猜层。
var combat: Node = null ## 单波事件战斗拥有敌人和单人擂台。
var duel_tier: int = 0 ## 当前主控直接挑战所选对手。
var event_loot: Chapter4LootUI = null ## 复用现有搜刮面板。
var key: String = "" ## 同一房间跨重试身份。
var props: Array[Dictionary] = [] ## 实物、动作与关联效果。
var _objective: Control ## 擂台计时和场上目标，仅在战斗中绘制。
var prompt: Label = null ## 屏幕上方提示，不拦截移动或鼠标。
var pending_action: String = "" ## 二次确认动作，走开即取消。
var pending_left: float = 0.0 ## 保留提示计时，站在原处阅读不取消选择。
var display_mode: String = "main" ## 整备台展示模式，不暂停移动。
var page: int = 0 ## 每页三块实体效果牌。
var notice_left: float = 0.0 ## 交易结果优先短显，失败原因也能在原地看见。
var busy_left: float = 0.0 ## 抽奖短动画期间拒绝下一次投币。

## 在房间ready接线，所有选择节点真实存在于世界中。
func setup(target: Node2D) -> void:
	room = target
	key = str(room.get("loot_key"))
	## 第五层事件房ID带 c5_ 前缀，事件身份与其他层同名。
	kind = str(room.get("room_id")).trim_prefix("c5_").trim_prefix("l3_").trim_prefix("event_")
	chapter = int(room.get("event_floor")) if _room_has_property("event_floor") else CollectibleCatalog.current_chapter()
	combat = (load("res://scene/events/event_combat.gd") as Script).new() as Node
	combat.name = "EventCombat"
	add_child(combat)
	combat.call("setup",self)
	combat.connect("finished",_combat_finished)
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	prompt = Label.new()
	prompt.position = Vector2(210,18)
	prompt.size = Vector2(732,54)
	prompt.mouse_filter = Control.MOUSE_FILTER_IGNORE
	prompt.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	prompt.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	prompt.add_theme_font_override("font",preload("res://resources/font/IPix.ttf"))
	prompt.add_theme_font_size_override("font_size",16)
	prompt.z_index = 20
	var hints: CanvasLayer = CanvasLayer.new()
	hints.name = "EventHints"
	hints.layer = 12
	add_child(hints)
	hints.add_child(prompt)
	_objective = Control.new()
	_objective.name = "EventObjective"
	_objective.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_objective.draw.connect(_draw_objective)
	_objective.hide()
	hints.add_child(_objective)
	event_loot = room.get_node_or_null("Chapter4LootUI") as Chapter4LootUI
	if event_loot == null:
		event_loot = Chapter4LootUI.new()
		event_loot.name = "Chapter4LootUI"
		event_loot._room = room
		event_loot.room_key = key
		room.add_child(event_loot)
		var flow: Node = room.get_node_or_null("EarlyFloorFlow")
		if flow != null:
			flow.set("loot_ui",event_loot)
	if not (EVENTS.state(key)["pending"] as Array).is_empty():
		EVENTS.queue_reward(key,"effect",0,"",EVENTS.state(key)["pending"])
		EVENTS.state(key)["pending"] = []
	if bool(room.get_meta(&"event_ambush_battle",false)):
		if not EVENTS.state(key).has("return_scene"):
			EVENTS.state(key)["return_scene"] = "res://scene/chapter4/chapter4_event_ambush.tscn"
			EVENTS.state(key)["combat_started"] = true
		_resume_combat.call_deferred()
		return
	_separate_exits()
	preload("res://scene/events/field_stall_art.gd").stage(room, kind)
	_build()
	if bool(EVENTS.state(key)["resolved"]) or kind in ["workshop","lottery","exchange","duel"]:
		room.call_deferred("_on_room_completed","event")
	if ResourceLoader.exists("res://scene/events/event_barks.gd"):
		var barks: Node = (load("res://scene/events/event_barks.gd") as Script).new() as Node
		add_child(barks)
		barks.call("setup",self)
	_resume_combat.call_deferred()
	_present_rewards.call_deferred()

## 根据房间身份摆放小兵、工作台和机器，各自有脚部碰撞。
func _build() -> void:
	for entry: Dictionary in props:
		var old: Node = entry["node"]
		remove_child(old)
		old.queue_free()
	props.clear()
	if _build_expansion():
		return
	if kind == "dispute":
		_prop("npc",Vector2(76,67),"谨慎的小兵","blood")
		_prop("npc",Vector2(212,67),"急躁的小兵","danger")
		if str(EVENTS.state(key)["last_notice"]).is_empty():
			EVENTS.state(key)["last_notice"] = "走近小兵，按 E / Enter 交互"
		_prop("cargo",Vector2(113,72),"物资箱","")
		_prop("plans",Vector2(175,72),"战术地图","")
	elif kind == "workshop":
		_prop("bench",Vector2(76,66),"工匠的工作台 · %d锭" % int(EVENTS.config()["workshop"]["wash_price"]),"wash_open")
		_prop("machine",Vector2(212,66),"旧式校准仪","restructure")
		if display_mode == "wash":
			var owned: Array[Dictionary] = EVENTS.cleansable_series()
			page = mini(page,maxi(0,int(floor(float(owned.size()-1)/3.0))))
			for slot: int in range(3):
				var ordinal: int = page*3 + slot
				if ordinal < owned.size():
					var row: Dictionary = owned[ordinal]
					_prop("crate",Vector2(88+slot*56,119),Chapter4Rewards.effect_label(str(row["id"])),"wash:"+str(row["role"])+":"+str(row["series"]))
			if owned.size() > 3:
				_prop("crate",Vector2(245,119),"下一页","page")
	elif kind == "lottery":
		_prop("lottery",Vector2(144,65),"碰碰运气 · %d锭" % int(EVENTS.config()["lottery"]["price"]),"draw")

## 创建可被角色靠近的实体，不使用鼠标按钮承担选择。
func _prop(style: String, at: Vector2, text: String, action: String) -> void:
	var object: Node2D = (load("res://scene/chapter4/chapter4_event_prop.gd") as Script).new() as Node2D
	object.position = at
	object.set("kind",style)
	object.set("caption",text)
	object.set("choice",action)
	if style == "machine":
		object.set("spent",bool(EVENTS.state(key)["restructured"]))
	elif style in ["drink","wish"]:
		object.set("spent",bool(EVENTS.state(key)["resolved"]))
	add_child(object)
	_decorate_choice(object,action)
	props.append({"node":object,"action":action,"text":text})

## 只响应实际站立主控，AI队友靠近不会交易。
func controlled_actor() -> Node2D:
	for actor: Node in get_tree().get_nodes_in_group(&"player"):
		if GameState.role_of(actor) == GameState.normalize_role(GameState.squad_controlled_role) and actor.get("is_downed") != true and float(actor.get("current_hp")) > 0.0:
			return actor as Node2D
	return null

## 最近的实物决定交互对象；离开范围取消二次确认。
func interaction_target() -> Dictionary:
	var actor: Node2D = controlled_actor()
	var result: Dictionary = {}
	var distance: float = float(EVENTS.config()["interaction_radius"])
	if actor == null:
		return result
	for entry: Dictionary in props:
		if str(entry["action"]).is_empty():
			continue
		var candidate: float = actor.global_position.distance_to((entry["node"] as Node2D).global_position)
		if candidate <= distance:
			distance = candidate
			result = entry
	return result

## 擂台表盘每五秒留刻度，最后五秒收紧变色。伏击和内讧按真实存活人数逐个熄灭准星。
func _draw_objective() -> void:
	var ink: Color = Color("#121b26ec")
	var gold: Color = Color("#ffd685")
	if str(combat.get("mode")) == "duel":
		var limit: float = maxf(1.0, float(combat.get("time_limit")))
		var left: float = float(combat.get("seconds_left"))
		var hand: float = -PI * 0.5 + TAU * clampf(left / limit, 0.0, 1.0)
		var tint: Color = Color("#ff7257") if left <= 5.0 else gold
		_objective.draw_circle(Vector2.ZERO, 20.0, ink)
		_objective.draw_arc(Vector2.ZERO, 15.0, -PI * 0.5, hand, 48, tint, 3.0)
		for i: int in range(0, int(limit), 5):
			var ray: Vector2 = Vector2.UP.rotated(TAU * i / limit)
			_objective.draw_line(ray * 13.0, ray * 18.0, Color.WHITE, 2.0)
		_objective.draw_line(Vector2.ZERO, Vector2.from_angle(hand) * 11.0, tint, 2.0)
		_objective.draw_circle(Vector2.ZERO, 2.0, Color.WHITE)
		return
	var count: int = (combat.get("enemies") as Array).size()
	for i: int in range(count):
		var at: Vector2 = Vector2(18.0 * (i - (count - 1) * 0.5), 0)
		var live: bool = i < int(combat.get("remaining"))
		_objective.draw_circle(at, 9.0, ink)
		_objective.draw_arc(at, 6.0, 0, TAU, 12, Color("#ff7755") if live else Color("#485463"), 2.0)
		if live:
			_objective.draw_circle(at, 2.0, gold)

## 时钟不暂停角色移动；抽奖动作短暂上锁，不吃长按输入。
func _process(delta: float) -> void:
	if room == null:
		return
	_objective.visible = combat_is_active()
	if _objective.visible:
		prompt.text = ""
		_objective.position = Vector2(roundf(get_viewport_rect().size.x * 0.5), 38)
		_objective.queue_redraw()
		return
	prompt.size.x = maxf(300.0,get_viewport_rect().size.x-420.0)
	notice_left = maxf(0.0,notice_left-delta)
	busy_left = maxf(0.0,busy_left-delta)
	pending_left = maxf(0.0,pending_left-delta)
	var target: Dictionary = interaction_target()
	if target.is_empty() or str(target["action"]) != pending_action :
		pending_action = ""
	for entry: Dictionary in props:
		var object: Node2D = entry["node"] as Node2D
		object.set("spinning",busy_left > 0.0)
		object.set("active",not target.is_empty() and object == target["node"])
		object.queue_redraw()
	if busy_left > 0.0:
		prompt.text = ""
	elif notice_left > 0.0:
		prompt.text = str(EVENTS.state(key)["last_notice"])
	elif target.is_empty():
		var notice: String = str(EVENTS.state(key).get("last_notice",""))
		prompt.text = notice if not notice.is_empty() else "走近人物或物件，按 E / Enter 交互"
	elif pending_action.is_empty():
		prompt.text = _description(str(target["action"])) + "
E / Enter 交互"
	else:
		prompt.text = _description(pending_action) + "
再按 E / Enter 确认 · Esc取消"

## 费用与后果在交互提示中明示，危险路线不会悄悄推进下一房。
func _description(action: String) -> String:
	var expanded: String = _expansion_description(action)
	if not expanded.is_empty():
		return expanded
	if action == "blood":
		return "替他们挡下这一遭。（全队各失去%.1f生命，获得%d源石锭）" % [float(EVENTS.config()["dispute"]["health_cost"]),int(EVENTS.config()["dispute"]["ingots_by_chapter"]["4"])]
	if action == "danger":
		return "从封锁最严的那条巷子杀出去。（进入高难战场）"
	if action == "restructure":
		if bool(EVENTS.state(key)["restructured"]):
			return "校准仪的线圈已经烧坏了。"
		return "拿两份本事赌一把：一项升级，一项降级。（免费一次）"
	if action == "draw":
		if EVENTS.has_unclaimed(key):
			return "打开搜刮，取走上一回的奖品。"
		return "再押一回，也许这次能捞点好东西。（每次%d锭）" % int(EVENTS.config()["lottery"]["price"])
	if action.begins_with("wash:"):
		return "付%d锭，移除该系列的负面部分，保留等级与正面能力。" % int(EVENTS.config()["workshop"]["wash_price"])
	if action.begins_with("claim:"):
		return Chapter4Rewards.effect_description(action.trim_prefix("claim:"))
	return "选择一个已有效果系列，移除它的负面部分。" if action == "wash_open" else "翻看下一批物件。"

## 原始输入先消费E，避免同一次确认同时释放角色技能。
func _input(event: InputEvent) -> void:
	if room == null or get_tree().paused or not event is InputEventKey or not event.is_pressed() or event.is_echo():
		return
	var manager: Node = room.get_node_or_null("MainlineSquad")
	var ui: Node = room.get_node_or_null("UI")
	if manager != null and bool(manager.get("cinematic")) or ui != null and bool(ui.get("level_intro_playing")):
		return
	var key_event: InputEventKey = event as InputEventKey
	if key_event.keycode == KEY_ESCAPE and not pending_action.is_empty():
		pending_action = ""
		get_viewport().set_input_as_handled()
		return
	if not InputActions.pressed(key_event, &"interact"):
		return
	var viewport: Viewport = get_viewport()
	if try_interact() and is_instance_valid(viewport):
		viewport.set_input_as_handled()

## 真实按键入口也供测试驱动，保留位置、主控与二次确认校验。
func try_interact() -> bool:
	if combat_is_active():
		return false
	var target: Dictionary = interaction_target()
	if target.is_empty():
		return false
	if busy_left > 0.0:
		return true
	var action: String = str(target["action"])
	if action == "wash_open" and display_mode == "wash":
		EVENTS.state(key)["last_notice"] = "东西已经摆上箱子了，走近挑一件吧。"
		notice_left = 2.5
		return true
	if action in ["wash_open","page"]:
		display_mode = "wash"
		if action == "page":
			page = (page+1) % maxi(1,int(ceil(float(EVENTS.owned_series().size())/3.0)))
		_build()
		return true
	if pending_action != action:
		pending_action = action
		pending_left = float(EVENTS.config()["confirmation_seconds"])
		return true
	pending_action = ""
	_execute(action)
	return true

## 完成实际交易后同步跨房与检查点，失败只显示明确原因。
func _execute(action: String) -> void:
	if _execute_expansion(action):
		return
	var success: bool = false
	if action == "blood":
		var members: Array = get_tree().get_nodes_in_group(&"player")
		success = EVENTS.exchange_health(key,members,chapter)
		if success:
			room.call("_on_room_completed","event")
	elif action == "danger":
		_enter_danger()
		return
	elif action == "restructure":
		success = not (EVENTS.restructure(key) as Dictionary).is_empty()
		if success:
			for entry: Dictionary in props:
				if entry["action"] == "restructure":
					(entry["node"] as Node).set("spent",true)
	elif action.begins_with("wash:"):
		var parts: PackedStringArray = action.split(":")
		success = EVENTS.wash(key,parts[1],parts[2])
		if success:
			_build()
	elif action == "draw":
		if EVENTS.has_unclaimed(key):
			_present_rewards.call_deferred()
			return
		success = not (EVENTS.draw(key,controlled_actor(),"",chapter) as Dictionary).is_empty()
		if success:
			busy_left = 0.6
			_build()
	elif action.begins_with("claim:"):
		success = EVENTS.claim_jackpot(key,action.trim_prefix("claim:"))
		if success:
			_build()
	notice_left = 2.5
	if success:
		_sync_party()
		_present_rewards.call_deferred()
	else:
		EVENTS.state(key)["last_notice"] = "没有回应。源石锭、伤势，或手头的东西还不合适。"

## 原位提交高难地图身份；切场景失败时回滚交易与路线，不吞掉当前房。
func _enter_danger() -> void:
	if bool(EVENTS.state(key)["resolved"]):
		EVENTS.state(key)["last_notice"] = "这里没有通往封锁线的路。"
		return
	var route: RefCounted = room.get("route") as RefCounted
	var before: Dictionary = route.call("capture")
	var destination: Dictionary = {}
	var preview: bool = bool(room.get("standalone_preview"))
	if preview:
		var registry: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(Chapter4Route.REGISTRY_PATH))
		for entry: Dictionary in registry["rooms"]:
			if str(entry.get("tier","")) == "extreme":
				destination = entry
				break
	else:
		destination = route.call("replace_current_event_with_extreme")
	if destination.is_empty():
		EVENTS.state(key)["last_notice"] = "那条路已经走不通了。"
		return
	EVENTS.state(key)["resolved"] = true
	_sync_party()
	if not preview:
		GameState.chapter4_route_state = route.call("capture")
		GameState.room_checkpoint["chapter4_route"] = GameState.chapter4_route_state.duplicate(true)
	var error: Error = preload("res://scene/world/room_transition.gd").go(str(destination["scene_path"]))
	if error != OK:
		route.call("restore",before)
		GameState.chapter4_route_state = before
		EVENTS.state(key)["resolved"] = false

## 将代价后的队伍状态保存为检查点，重进不返还付血与效果降级。
func _sync_party() -> void:
	var members: Array[Node2D] = []
	for actor: Node in get_tree().get_nodes_in_group(&"player"):
		if actor is Node2D:
			members.append(actor as Node2D)
			var timer: Timer = actor.get("shooting_timer") as Timer
			if timer != null and actor.has_method("_get_effective_fire_interval"):
				timer.wait_time = float(actor.call("_get_effective_fire_interval"))
	GameState.capture_squad_checkpoint(members,GameState.squad_controlled_role)

## 早层适配器显式声明event_floor，旧第四层场景维持原接口。
func _room_has_property(field: String) -> bool:
	for property: Dictionary in room.get_property_list():
		if str(property["name"]) == field:
			return true
	return false

## W技能与键盘交互共用按键，仅在实际战斗中开放技能。
func combat_is_active() -> bool:
	return combat != null and bool(combat.get("active"))

## 新事件的实物选择，交换三个选项样式相同，不显示稀有度提示。
func _build_expansion() -> bool:
	if kind not in ["exchange","wish","duel","infighting","ambush","drink","scout","centurion","standard"]:
		return false
	var record: Dictionary = EVENTS.state(key)
	var resolved: bool = bool(record["resolved"])
	if kind == "exchange":
		_prop("merchant",Vector2(144,64),"藏品交换商","")
		if not resolved:
			var offers: Array = EventTransactions.offers(key,chapter)
			for index: int in range(offers.size()):
				## 三个提议外观与标签一致，交出/换得的藏品只在按E交互后显示。
				_prop("crate",Vector2(72+index*72,119),"交换 · %s" % ["一","二","三"][index % 3],"exchange:%d" % index)
			if offers.is_empty():
				record["last_notice"] = "没有可交换的藏品"
	elif kind == "wish":
		_prop("wish",Vector2(144,56),"得偿所愿","")
		if not resolved:
			var names: Array[String] = ["活下去","更锋利的手段","ALL！"]
			for index: int in range(3):
				_prop("crate",Vector2(72+index*72,119),names[index],"wish:%d" % index)
	elif kind == "duel":
		if not resolved:
			var rows: Array = combat.get("rules")["duel"]["tiers"]
			for index: int in range(3):
				_prop("cage",Vector2(72+index*72,88),str(rows[index]["label"]),"opponent:%d" % index)
				_opponent_art(props.back()["node"] as Node2D,str(rows[index]["enemy"]))
	elif kind == "infighting":
		if not resolved:
			combat.call("prepare_infighting")
			_prop("crate",Vector2(82,135),"忍下这一下","infight_leave")
			_prop("crate",Vector2(207,135),"趁他们没缓过来","infight_fight")
	elif kind == "ambush":
		## 伏击战打响后少女不再出现：战场与返回原房都只剩空地与出口。
		if not bool(record.get("combat_started",false)):
			_prop("girl",Vector2(144,67),"受伤少女","")
		if not resolved:
			_prop("crate",Vector2(82,127),"扶她起来","rescue")
			_prop("crate",Vector2(207,127),"转身离开","decline")
	elif kind == "drink":
		_prop("drink",Vector2(144,60),"饮料机","")
		if not resolved:
			var drinks: Array[String] = ["加量特饮","温热汤罐","护盾气泡水"]
			for index: int in range(3):
				_prop("crate",Vector2(72+index*72,119),drinks[index],"drink:%d" % index)
	elif kind == "scout":
		_prop("map",Vector2(144,62),"侦察路线图","")
		if not resolved:
			var roles: Array[String] = _scout_roles()
			var slots: float = float(roles.size()+1)
			for index: int in range(roles.size()):
				## 牌面只放队员头像与名字，按E后才说明先行与归队规则。
				_prop("crate",Vector2(144.0+(float(index)-(slots-1.0)/2.0)*64.0,119),EffectCatalog.character_name(GameState.normalize_role(roles[index])),"scout:"+roles[index])
			_prop("crate",Vector2(144.0+(slots-1.0)/2.0*64.0,119),"一起走","scout_stay")
	elif kind == "centurion":
		_prop("centurion",Vector2(144,62),"萨卡兹百夫长","")
		if not resolved:
			if EventTransactions.centurion_sword_held():
				_prop("crate",Vector2(96,119),"交出魔剑","centurion:pledge")
				_prop("crate",Vector2(192,119),"留下魔剑","centurion:keep")
			else:
				## 进房前魔剑已经换走：百夫长无话可说，房间直接结案开门。
				record["resolved"] = true
				record["last_notice"] = "你们手里已没有那把剑，百夫长不再理会你们"
	elif kind == "standard":
		_prop("sarkaz",Vector2(144,62),"萨卡兹们","")
		if not resolved:
			if EventTransactions.standard_held():
				_prop("crate",Vector2(96,119),"交还断旗","standard:return")
				_prop("crate",Vector2(192,119),"留下断旗","standard:keep")
			else:
				## 进房前断旗已经换走：萨卡兹们无旗可取，房间直接结案开门。
				record["resolved"] = true
				record["last_notice"] = "你们手里已没有那面旗，萨卡兹们不再理会你们"
	return true

## 已入队且仍在队中的角色都能先行，本章排除的队员不出牌（第四层不派碎骨）；实际站立校验在队伍确认时进行。
func _scout_roles() -> Array[String]:
	var result: Array[String] = []
	var away: String = GameState.normalize_role(GameState.scout_away_role())
	for role: String in ["w","kingslayer","skullshatterer"]:
		var joined: bool = role == "w" or (role == "kingslayer" and GameState.kingslayer_unlocked) or (role == "skullshatterer" and GameState.skullshatterer_unlocked)
		if joined and GameState.normalize_role(role) != away and EventTransactions.scout_role_allowed(role, chapter):
			result.append(role)
	return result

## 只显示目录名称，稀有交换不附加额外说明或不同颜色。
func _collectible_name(id: String) -> String:
	return str(CollectibleCatalog.row(id).get("display_name",id))

## 确认前给出操作含义、挑战时限与奖励类型。
func _expansion_description(action: String) -> String:
	if action.begins_with("exchange:"):
		if pending_action != action:
			return "一份交换提议，内容要凑近了才看得清。"
		var offer: Dictionary = EventTransactions.offers(key,chapter)[int(action.get_slice(":",1))]
		var receive_id: String = str(offer["receive_id"])
		return "交出 %s，换得 %s\n%s：%s" % [_collectible_name(str(offer["give_id"])),_collectible_name(receive_id),_collectible_name(receive_id),Chapter4Rewards.collectible_description(receive_id)]
	if action.begins_with("wish:"):
		return ["给队伍留一条活路。","让挡路的人先倒下。","ALL！"][int(action.get_slice(":",1))]
	if action.begins_with("opponent:"):
		var row: Dictionary = combat.get("rules")["duel"]["tiers"][int(action.get_slice(":",1))]
		return str(row["label"]) + "：这场由我来。"
	if action.begins_with("fighter:"):
		return "这场由我来。输赢之外，不再追究。"
	if action == "infight_leave":
		return "忍下这一遭，趁乱撤走。（各失去少量生命，不会倒地）"
	if action == "infight_fight":
		return "他们已经两败俱伤——正好拿走留在这里的补给。"
	if action == "rescue":
		return "扶她起来，看看伤势。"
	if action in ["decline"]:
		return "冷血在战场上是必要的。"
	if action.begins_with("drink:"):
		var rules: Dictionary = EventTransactions.config()["drink"]
		var choices: Array[String] = ["当前主控喝下它：生命上限+%d，并回满生命。" % int(rules["max_health"]),"分给全队：每人恢复%d点生命。" % int(rules["heal"]),"分给全队：每人恢复%d点护盾。" % int(rules["shield"])]
		return choices[int(action.get_slice(":",1))]
	if action.begins_with("scout:"):
		var role: String = action.get_slice(":",1)
		var text: String = "%s先行一步，探明前路。本层Boss战前归队，带回一件藏品与一次效果选择。" % EffectCatalog.character_name(GameState.normalize_role(role))
		if GameState.normalize_role(role) == GameState.normalize_role(GameState.squad_controlled_role):
			text += "（离队后主控交给其他队员）"
		return text
	if action == "scout_stay":
		return "大家一起走，谁也不落下。"
	if action == "centurion:pledge":
		return "把萨卡兹魔剑交给他。（失去该藏品；博士战中百夫长率部驰援）"
	if action == "centurion:keep":
		return "握紧魔剑，不交给他。（全队生命回满；博士战中百夫长不参战）"
	if action == "standard:return":
		return "萨卡兹们要拿回破损的旗帜。（失去断旗；W获得同胞III；博士战开场立起战旗，持续%d秒）" % int(EventTransactions.standard_banner_seconds())
	if action == "standard:keep":
		return "握紧断旗，不还给他们。（全队生命回满）"
	return ""

## 选择原子提交，参与战斗后不再保留其他选项。
func _execute_expansion(action: String) -> bool:
	var record: Dictionary = EVENTS.state(key)
	var success: bool = false
	if action.begins_with("exchange:"):
		success = EventTransactions.exchange(key,int(action.get_slice(":",1)),chapter)
	elif action.begins_with("wish:"):
		success = EventTransactions.choose_wish(key,int(action.get_slice(":",1)),chapter)
	elif action.begins_with("opponent:"):
		duel_tier = int(action.get_slice(":",1))
		_start_combat("duel",GameState.squad_controlled_role)
		return true
	elif action.begins_with("fighter:"):
		_start_combat("duel",action.get_slice(":",1))
		return true
	elif action == "rescue":
		_enter_ambush()
		return true
	elif action == "infight_fight":
		_start_combat("infighting")
		return true
	elif action == "infight_leave":
		var cost: float = float(combat.get("rules")["infighting"]["leave_health_cost"])
		for actor: Node in get_tree().get_nodes_in_group(&"player"):
			if actor.get("is_downed") != true:
				actor.set("current_hp",maxf(minf(float(actor.get("current_hp")),0.5),float(actor.get("current_hp"))-cost))
				actor.emit_signal("hp_changed",float(actor.get("current_hp")))
		record["resolved"] = true
		record["last_notice"] = "离开争斗"
		success = true
	elif action == "decline":
		record["resolved"] = true
		record["last_notice"] = "你们离开了这里"
		success = true
	elif action.begins_with("drink:"):
		success = EventTransactions.choose_drink(key,int(action.get_slice(":",1)),get_tree().get_nodes_in_group(&"player"),controlled_actor(),chapter)
	elif action.begins_with("scout:"):
		success = _send_scout(action.get_slice(":",1))
	elif action == "scout_stay":
		record["resolved"] = true
		record["last_notice"] = "全队一同前进"
		success = true
	elif action.begins_with("centurion:"):
		success = EventTransactions.centurion_choose(key,action == "centurion:pledge",get_tree().get_nodes_in_group(&"player"),chapter)
	elif action.begins_with("standard:"):
		success = EventTransactions.standard_choose(key,action == "standard:return",get_tree().get_nodes_in_group(&"player"),chapter)
	else:
		return false
	notice_left = 2.5
	if success:
		_sync_party()
		room.call("_on_room_completed","event")
		_build()
		_present_rewards.call_deferred()
	else:
		record["last_notice"] = "眼下做不成这笔交易。"
	return true

## 先存在场状态并记账，再让队员离场；队伍拒绝（倒地或只剩一人）时不记账。
func _send_scout(role: String) -> bool:
	var squad: Node = room.get_node_or_null("MainlineSquad")
	if squad == null or not bool(squad.call("can_send_ahead",role)):
		return false
	squad.call("save_party")
	if not EventTransactions.scout_depart(key,role,chapter):
		return false
	squad.call("send_ahead",role)
	return true

## 账本先记已开始，战斗重试不重新抽取已落定的奖励。
func _start_combat(mode: String, role: String = "") -> void:
	var record: Dictionary = EVENTS.state(key)
	if bool(record["resolved"]) or combat_is_active():
		return
	if bool(combat.call("start",mode,duel_tier,role)):
		record["combat_started"] = true
		record["duel_tier"] = duel_tier
		for entry: Dictionary in props:
			(entry["node"] as Node2D).hide()
			(entry["node"] as Node2D).set("collision_layer",0)
		pending_action = ""

## 单人擂台主动重试按本次失败结案；正常事件战斗可以重试原有一波。
func _resume_combat() -> void:
	var record: Dictionary = EVENTS.state(key)
	if not bool(record.get("combat_started",false)) or bool(record["resolved"]):
		return
	if kind == "ambush" and not bool(room.get_meta(&"event_ambush_battle",false)):
		preload("res://scene/world/room_transition.gd").go("res://scene/chapter4/chapter4_event_ambush_battle.tscn")
		return
	if kind == "duel":
		record["resolved"] = true
		record["last_notice"] = "挑战结束，未获得奖励"
		room.call("_on_room_completed","event")
		_build()
		return
	var squad: Node = room.get_node_or_null("MainlineSquad")
	while is_inside_tree() and (squad == null or (squad.get("members") as Array).is_empty() or bool(squad.get("cinematic"))):
		await get_tree().process_frame
		if is_inside_tree():
			squad = room.get_node_or_null("MainlineSquad")
	if is_inside_tree():
		_start_combat(kind)

## 只有胜利生成一次对应档奖励，失败打开出口但不扣除任何物品。
func _combat_finished(won: bool) -> void:
	var record: Dictionary = EVENTS.state(key)
	if bool(record["resolved"]):
		return
	record["won"] = won
	record["last_notice"] = "挑战结束，未获得奖励"
	if won:
		var reward: Dictionary = combat.get("rules")["duel"]["tiers"][duel_tier] if kind == "duel" else combat.get("rules")[kind]
		if kind == "duel" and str(reward["reward"]) == "collectible":
			EventTransactions.freeze_collectible(key,chapter,true)
			if not EventTransactions.claim_collectible(key,chapter):
				record["last_notice"] = "挑战获胜，藏品池已空"
		else:
			var coins: int = int(reward.get("ingots",0)) if kind != "infighting" else int(reward["ingots_by_chapter"][str(chapter)])
			if coins > 0:
				EVENTS.queue_reward(key,"currency",coins)
			record["last_notice"] = "挑战获胜"
			var size: int = int(reward.get("choices",0))
			if size > 0:
				var request: Dictionary = {"chapter":RunMode.rule_floor(chapter),"stage":"final","pool_type":"build","size":size,"lv4_enabled":false,"role_effects":GameState.effect_table(),"unlocked":GameState.unlocked_roles()}
				var generated: Dictionary = EVENTS.generate_effect_pool(request,EVENTS.random_for(key,772))
				record["pending"] = generated.get("effect_ids",[]).duplicate()
				if (record["pending"] as Array).is_empty():
					record["pending"] = [Chapter4Rewards.FALLBACK_PREFIX+GameState.squad_controlled_role]
	if not (record["pending"] as Array).is_empty():
		EVENTS.queue_reward(key,"effect",0,"",record["pending"])
		record["pending"] = []
	record["resolved"] = true
	notice_left = 2.5
	_sync_party()
	if bool(room.get_meta(&"event_ambush_battle",false)):
		preload("res://scene/world/room_transition.gd").go(str(record["return_scene"]))
		return
	room.call("_on_room_completed","event")
	_build()
	_present_rewards.call_deferred()

## 对手台展示实际敌人帧，不通过文字替代三档敌人的外观。
func _opponent_art(object: Node2D, enemy_key: String) -> void:
	var data: Resource = load("res://resources/enemies/common/chapter4_helicopter.tres") if enemy_key == "helicopter" else load(EnemyPaths.config_path(enemy_key))
	var frames: SpriteFrames = data.get("enemy_frames") as SpriteFrames
	if frames == null or frames.get_animation_names().is_empty():
		return
	var animation: StringName = &"move" if frames.has_animation(&"move") else frames.get_animation_names()[0]
	var texture: Texture2D = frames.get_frame_texture(animation,0)
	var used: Rect2i = texture.get_image().get_used_rect()
	var atlas: AtlasTexture = AtlasTexture.new()
	atlas.atlas = texture
	atlas.region = Rect2(used)
	object.set("icon",atlas)
	var sprite: Sprite2D = Sprite2D.new()
	sprite.texture = atlas
	sprite.position = Vector2(0,-21)
	sprite.scale = Vector2.ONE * minf(38.0/maxf(1.0,float(used.size.x)),30.0/maxf(1.0,float(used.size.y)))
	object.add_child(sprite)

## 出口移至后侧两角，实际碰撞圈避开所有选择牌的靠近区域。
func _separate_exits() -> void:
	## 第五层事件房另有居中的第三出口。
	var gate_names: Array[String] = ["LevelGate","LevelGateRight","LevelGateMid"]
	var gate_x: Array[float] = [40.0,248.0,144.0]
	for index: int in range(gate_names.size()):
		var gate: Node2D = room.get_node_or_null(gate_names[index]) as Node2D
		if gate == null:
			continue
		gate.position = Vector2(gate_x[index],168)
		gate.set("gate_radius",9.0)
		var collision: CollisionShape2D = gate.get("_collision_shape") as CollisionShape2D
		if collision != null and collision.shape is CircleShape2D:
			var circle: CircleShape2D = collision.shape.duplicate() as CircleShape2D
			circle.radius = 9.0
			collision.set_deferred("shape",circle)

## 玩家在物件旁阅读或确认时不提交出门，离开物件区后可正常走出口。
func blocks_exit() -> bool:
	return combat_is_active() or not pending_action.is_empty() or not interaction_target().is_empty()

## 牌面摆出已有物件或队员头像，交换的两个物件始终同样式。
func _decorate_choice(object: Node2D, action: String) -> void:
	var textures: Array[Texture2D] = []
	if action.begins_with("exchange:"):
		var pair: Dictionary = EventTransactions.offers(key,chapter)[int(action.get_slice(":",1))]
		for field: String in ["give_id","receive_id"]:
			textures.append(load(Chapter4Rewards.collectible_icon(str(pair[field]))) as Texture2D)
	elif action.begins_with("wish:"):
		var index: int = int(action.get_slice(":",1))
		if index != 1:
			textures.append(preload("res://resources/texture/collectibles/c001.tres"))
		if index != 0:
			textures.append(preload("res://resources/texture/collectibles/c002.tres"))
	elif action.begins_with("fighter:"):
		textures.append((preload("res://scene/ui/squad_portraits.gd") as Script).call("for_role",action.get_slice(":",1)) as Texture2D)
	elif action in ["rescue","infight_leave"]:
		var medical: PickupConfig = preload("res://resources/pickups/pickup_medkit.tres")
		textures.append(medical.icon_texture)
	elif action == "blood":
		textures.append(preload("res://resources/texture/rewards/originium_ingot.png"))
	elif action == "infight_fight":
		textures.append(preload("res://resources/texture/collectibles/c002.tres"))
	elif action.begins_with("scout:"):
		textures.append((preload("res://scene/ui/squad_portraits.gd") as Script).call("for_role",action.get_slice(":",1)) as Texture2D)
	elif action == "centurion:pledge":
		textures.append(preload("res://resources/texture/collectibles/c036.tres"))
	elif action == "centurion:keep":
		textures.append(preload("res://resources/texture/heart.png"))
	elif action == "standard:return":
		textures.append(preload("res://resources/texture/collectibles/c037.tres"))
	elif action == "standard:keep":
		textures.append(preload("res://resources/texture/heart.png"))
	if not textures.is_empty():
		object.call("set_display_items",textures)

## 事件结果使用同一搜刮面板，重进保持冻结清单和领取标记。
func _present_rewards() -> void:
	while is_inside_tree():
		var ui: Node = room.get_node_or_null("UI")
		var squad: Node = room.get_node_or_null("MainlineSquad")
		if (ui == null or not bool(ui.get("level_intro_playing"))) and (squad == null or not bool(squad.get("cinematic"))):
			break
		await get_tree().process_frame
	if is_inside_tree() and EVENTS.has_unclaimed(key):
		event_loot.show_loot()

## 救助保存原房身份，独立战场不消费路线槽；少女喊出圈套后再切场，失败切场时允许重新选择。
func _enter_ambush() -> void:
	var record: Dictionary = EVENTS.state(key)
	if bool(record["resolved"]) or bool(record.get("combat_started",false)):
		return
	record["return_scene"] = room.scene_file_path
	record["combat_started"] = true
	pending_action = ""
	_sync_party()
	for entry: Dictionary in props:
		if str(entry["action"]) in ["rescue","decline"]:
			(entry["node"] as Node2D).hide()
	await (load("res://scene/systems/campaign_dialogue.gd") as Script).call("play_once",room,"chapter4_ambush")
	if not is_inside_tree():
		return
	var error: Error = preload("res://scene/world/room_transition.gd").go("res://scene/chapter4/chapter4_event_ambush_battle.tscn")
	if error != OK:
		record["combat_started"] = false
		record["last_notice"] = "无法进入战场，请重试。"
