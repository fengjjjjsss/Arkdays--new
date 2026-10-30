## ===== 全局设置：音量总线、键位、特效质量与显示，持久化到 user://settings.cfg =====
## 开始界面与暂停菜单共用同一份设置；启动时自动读取并立即生效。
extends Node

signal settings_changed ## 任意设置写入后发出，菜单据此刷新显示。

var settings_path: String = "user://settings.cfg" ## 回归测试改到独立文件，避免碰玩家设置。
const MUSIC_BUS: StringName = &"Music"
const SFX_BUS: StringName = &"SFX"
## 特效质量档位：粒子数量倍率（高 / 中 / 低）。
const FX_QUALITY_SCALES: Array[float] = [1.0, 0.6, 0.3]
const FX_QUALITY_NAMES: Array[String] = ["高", "中", "低"]

## 可改键的动作与显示名（顺序即设置页顺序）；Esc / Enter 等菜单键保持固定。
const REBINDABLE_ACTIONS: Array[Array] = [
	["move_up", "向上移动"], ["move_down", "向下移动"],
	["move_left", "向左移动"], ["move_right", "向右移动"],
	["shoot_up", "向上射击"], ["shoot_down", "向下射击"],
	["shoot_left", "向左射击"], ["shoot_right", "向右射击"],
	["skill", "技能（小丑盒 / 碎骨斩击及榴弹 / 弑君者翻滚）"], ["recall", "回收／换形"],
	["platform", "上下高台 / 弑君者翻滚"], ["switch_member", "切换主控"],
	["cycle_formation", "切换阵型"], ["interact", "交互"],
	["character_panel", "角色面板（按住）"],
]

var music_volume: float = 0.8 ## 0~1 线性音量。
var sfx_volume: float = 0.8 ## 0~1 线性音量。
var fx_quality: int = 0 ## FX_QUALITY_SCALES 下标。
var fullscreen: bool = false
var vsync: bool = true
var _default_keys: Dictionary = {} ## action -> 启动时 project.godot 的第一个键盘物理键码。
var _custom_keys: Dictionary = {} ## action -> 玩家改过的物理键码。


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_ensure_buses()
	for pair: Array in REBINDABLE_ACTIONS:
		var action: String = str(pair[0])
		_default_keys[action] = key_of(action)
	_load()
	## WindowManager 排在本 autoload 之后，全屏等窗口设置延迟到全部 autoload 就绪再应用。
	apply_all.call_deferred()
	get_tree().node_added.connect(_route_audio_player)


## 运行时补建 Music / SFX 总线（项目没有 bus layout 资源，避免新增导入依赖）。
func _ensure_buses() -> void:
	for bus_name: StringName in [MUSIC_BUS, SFX_BUS]:
		if AudioServer.get_bus_index(bus_name) >= 0:
			continue
		AudioServer.add_bus()
		var index: int = AudioServer.bus_count - 1
		AudioServer.set_bus_name(index, bus_name)
		AudioServer.set_bus_send(index, &"Master")


## 场景里新出现的播放器默认归入音效总线；AudioManager 的 BGM 自己指定 Music。
func _route_audio_player(node: Node) -> void:
	if node is AudioStreamPlayer or node is AudioStreamPlayer2D:
		if str(node.get("bus")) == "Master" and node.name != &"BGM":
			node.set("bus", SFX_BUS)


## 一次性应用全部设置。
func apply_all() -> void:
	_apply_volume(MUSIC_BUS, music_volume)
	_apply_volume(SFX_BUS, sfx_volume)
	for action: Variant in _custom_keys.keys():
		_rebind(str(action), int(_custom_keys[action]))
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_ENABLED if vsync else DisplayServer.VSYNC_DISABLED)
	_apply_fullscreen()


func _apply_volume(bus_name: StringName, linear: float) -> void:
	var index: int = AudioServer.get_bus_index(bus_name)
	if index < 0:
		return
	AudioServer.set_bus_mute(index, linear <= 0.001)
	AudioServer.set_bus_volume_db(index, linear_to_db(maxf(linear, 0.001)))


## 全屏状态与 WindowManager 的 F11 切换共用，避免两处各自记录窗口尺寸。
func _apply_fullscreen() -> void:
	var window: Window = get_window()
	var is_full: bool = window.mode in [Window.MODE_FULLSCREEN, Window.MODE_EXCLUSIVE_FULLSCREEN]
	if is_full == fullscreen:
		return
	var manager: Node = get_node_or_null("/root/WindowManager")
	if manager != null and manager.has_method("toggle_fullscreen"):
		manager.call("toggle_fullscreen")


## 当前窗口是否全屏（F11 切换后设置页据此显示真实状态）。
func is_fullscreen() -> bool:
	return get_window().mode in [Window.MODE_FULLSCREEN, Window.MODE_EXCLUSIVE_FULLSCREEN]


## 粒子数量倍率，PixelFxEffect 生成粒子时读取。
func fx_particle_scale() -> float:
	return FX_QUALITY_SCALES[clampi(fx_quality, 0, FX_QUALITY_SCALES.size() - 1)]


func set_music_volume(value: float) -> void:
	music_volume = clampf(value, 0.0, 1.0)
	_apply_volume(MUSIC_BUS, music_volume)
	_save()


func set_sfx_volume(value: float) -> void:
	sfx_volume = clampf(value, 0.0, 1.0)
	_apply_volume(SFX_BUS, sfx_volume)
	_save()


func set_fx_quality(value: int) -> void:
	fx_quality = clampi(value, 0, FX_QUALITY_SCALES.size() - 1)
	_save()


func set_fullscreen(value: bool) -> void:
	fullscreen = value
	_apply_fullscreen()
	_save()


func set_vsync(value: bool) -> void:
	vsync = value
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_ENABLED if vsync else DisplayServer.VSYNC_DISABLED)
	_save()


## ===== 键位 =====

## 设置页列出的可改键动作 [action, 显示名]。
func rebindable_actions() -> Array[Array]:
	return REBINDABLE_ACTIONS


## 动作的第一个键盘键（物理键码）；没有时返回 0。
func key_of(action: String) -> int:
	if not InputMap.has_action(action):
		return 0
	for event: InputEvent in InputMap.action_get_events(action):
		if event is InputEventKey:
			var key: InputEventKey = event as InputEventKey
			return int(key.physical_keycode) if key.physical_keycode != KEY_NONE else int(key.keycode)
	return 0


## 设置页显示用的按键名。
func key_label(action: String) -> String:
	var code: int = key_of(action)
	if code == 0:
		return "未绑定"
	return OS.get_keycode_string(code as Key)


## 把动作的第一个键盘键换成新物理键；手柄与第二个键（如交互的 Enter）保留。
func set_action_key(action: String, physical_keycode: int) -> void:
	_rebind(action, physical_keycode)
	if int(_default_keys.get(action, 0)) == physical_keycode:
		_custom_keys.erase(action)
	else:
		_custom_keys[action] = physical_keycode
	_save()
	settings_changed.emit()


func _rebind(action: String, physical_keycode: int) -> void:
	if not InputMap.has_action(action):
		return
	var key: InputEventKey = InputEventKey.new()
	key.physical_keycode = physical_keycode as Key
	## 新键放到最前（key_of 读第一个键盘键），其余事件按原顺序保留。
	var kept: Array[InputEvent] = []
	var replaced: bool = false
	for event: InputEvent in InputMap.action_get_events(action):
		if event is InputEventKey and not replaced:
			replaced = true
			continue
		kept.append(event)
	InputMap.action_erase_events(action)
	InputMap.action_add_event(action, key)
	for event: InputEvent in kept:
		InputMap.action_add_event(action, event)


## 恢复全部默认键位。
func reset_keys() -> void:
	for action: Variant in _default_keys.keys():
		if int(_default_keys[action]) != 0:
			_rebind(str(action), int(_default_keys[action]))
	_custom_keys.clear()
	_save()
	settings_changed.emit()


## 与新键冲突的其他动作（只提示，不强制解绑）。
func conflicts_of(action: String) -> Array[String]:
	var result: Array[String] = []
	var code: int = key_of(action)
	if code == 0:
		return result
	for pair: Array in REBINDABLE_ACTIONS:
		var other: String = str(pair[0])
		if other == action or key_of(other) != code:
			continue
		## 技能与交互默认共用 E：靠近人物/物件时交互先消费按键，不算冲突。
		if [action, other].has("skill") and [action, other].has("interact"):
			continue
		result.append(str(pair[1]))
	return result


## ===== 持久化 =====

func _load() -> void:
	var config: ConfigFile = ConfigFile.new()
	if config.load(settings_path) != OK:
		return
	music_volume = clampf(float(config.get_value("audio", "music", music_volume)), 0.0, 1.0)
	sfx_volume = clampf(float(config.get_value("audio", "sfx", sfx_volume)), 0.0, 1.0)
	fx_quality = clampi(int(config.get_value("video", "fx_quality", fx_quality)), 0, FX_QUALITY_SCALES.size() - 1)
	fullscreen = bool(config.get_value("video", "fullscreen", fullscreen))
	vsync = bool(config.get_value("video", "vsync", vsync))
	_custom_keys.clear()
	if config.has_section("keys"):
		for action: String in config.get_section_keys("keys"):
			if _default_keys.has(action):
				_custom_keys[action] = int(config.get_value("keys", action, 0))


func _save() -> void:
	var config: ConfigFile = ConfigFile.new()
	config.set_value("audio", "music", music_volume)
	config.set_value("audio", "sfx", sfx_volume)
	config.set_value("video", "fx_quality", fx_quality)
	config.set_value("video", "fullscreen", fullscreen)
	config.set_value("video", "vsync", vsync)
	for action: Variant in _custom_keys.keys():
		config.set_value("keys", str(action), int(_custom_keys[action]))
	config.save(settings_path)
	settings_changed.emit()
