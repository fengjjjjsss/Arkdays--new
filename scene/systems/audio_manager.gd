## =============================================================================
## audio_manager.gd - 全局音频管理（autoload: AudioManager）
## =============================================================================
## 职责：按层与房间身份播放战役 BGM，操作窗口暂停时保持音乐，
##       SFX 一次性音效播放（对象池复用，不阻塞）。
## 用法：AudioManager.play_bgm("boss") / play_sfx(AudioManager.SFX_SHOOT)
## =============================================================================
extends Node

## 旧调用在无战役房间身份时保留原曲。
const BGM_MAIN: AudioStream = preload("res://resources/audio/bgm_prairie_king_overworld.mp3")
const BGM_ALT: AudioStream = preload("res://resources/audio/bgm_prairie_king_outlaw.mp3")
const BGM_BOSS: AudioStream = preload("res://resources/audio/bgm_prairie_king_final_boss.mp3")

## 各层去鼓悬疑配乐；商店与安全房使用独立现成轻松曲，来源见清单。
const BGM_FLOOR1_NORMAL: AudioStream = preload("res://resources/audio/campaign/floor1_normal.ogg")
const BGM_FLOOR2_NORMAL: AudioStream = preload("res://resources/audio/campaign/floor2_normal.ogg")
const BGM_FLOOR3_NORMAL: AudioStream = preload("res://resources/audio/campaign/floor3_normal.ogg")
const BGM_FLOOR4_NORMAL: AudioStream = preload("res://resources/audio/campaign/floor4_normal.ogg")
const BGM_FLOOR4_HIDDEN: AudioStream = preload("res://resources/audio/campaign/floor4_hidden.ogg")
const BGM_FLOOR4_BOSS: AudioStream = preload("res://resources/audio/campaign/floor4_boss.ogg")

## 第五层完整录音：普通战斗房与博士关底分别选曲，来源见音乐清单。
## 常规曲的前奏只留给结局演出，其余房间从循环起点（正文首拍）开播。
const BGM_FLOOR5_NORMAL: AudioStream = preload("res://resources/audio/campaign/chapter5_normal.ogg")
const BGM_FLOOR5_BOSS: AudioStream = preload("res://resources/audio/campaign/chapter5_boss.ogg")

const FLOOR5_INTRO_SCENE: String = "chapter5_finale" ## 保留常规曲前奏的唯一场景。

## 达成结局“不可原谅”的存档在结算页与开始界面使用的专曲，来源见音乐清单。
const BGM_TITLE_ENDING: AudioStream = preload("res://resources/audio/campaign/title_ending.ogg")
const MENU_SCENES: Array[String] = ["title_screen", "run_summary"] ## 使用该专曲、互相切换不中断音乐的界面。

const BGM_SHOP_RELAXED: AudioStream = preload("res://resources/audio/campaign/shop_relaxed.ogg")
const BGM_SAFE_RELAXED: AudioStream = preload("uid://c8sqxurpo52d5")

## SFX
const SFX_SHOOT: AudioStream = preload("res://resources/audio/Cowboy_gunshot.wav")
const SFX_HIT: AudioStream = preload("res://resources/audio/cowboy_monsterhit.wav")
const SFX_ENEMY_DEAD: AudioStream = preload("res://resources/audio/cowboy_monsterdie.wav")
const SFX_PLAYER_DEAD: AudioStream = preload("res://resources/audio/cowboy_dead.wav")
const SFX_POWERUP: AudioStream = preload("res://resources/audio/cowboy_powerup.wav")
const SFX_EXPLOSION: AudioStream = preload("res://resources/audio/cowboy_explosion.wav")
const SFX_SECRET: AudioStream = preload("res://resources/audio/Cowboy_Secret.wav")
## 精英击败音效（普通敌人死亡已静音，这个素材专供精英）
const SFX_ELITE_DEAD: AudioStream = preload("res://resources/audio/cowboy_monsterdie.wav")
## 特殊地板脚步声（素材原本就存在但从未被引用）
const SFX_FOOTSTEP: AudioStream = preload("res://resources/audio/Cowboy_Footstep.wav")

## 玩家射击音效开关：高射速下 0.125s 的瞬态会持续掩蔽 BGM 中高频，默认关闭。
## 想恢复只改这一个常量（玩家与敌人共用 SFX_SHOOT，所以不能按素材静音）。
const PLAYER_SHOOT_SFX_ENABLED: bool = false

## 限流表：素材资源路径 → 两次播放的最小间隔（秒）；未列出的素材不限流。
## 目的不是降噪而是通道保护：SFX_HIT 峰值可达 8.9 次/秒，SFX_EXPLOSION 单次
## 占用 1.45 秒，成群自爆虫会把 8 条通道全部锁死，挤掉玩家死亡/道具/阶段音。
const SFX_MIN_INTERVAL: Dictionary = {
	"res://resources/audio/cowboy_monsterhit.wav": 0.10,
	"res://resources/audio/cowboy_explosion.wav": 0.15,
	"res://resources/audio/cowboy_monsterdie.wav": 0.12,
	"res://resources/audio/Cowboy_Footstep.wav": 0.14,
}

var _bgm: AudioStreamPlayer = null
var _sfx_pool: Array[AudioStreamPlayer] = []
## 脚步专用通道：不参与 8 通道池，避免高频氛围音挤占事件音效
var _footstep: AudioStreamPlayer = null
const BGM_VOLUME_DB: float = -6.0 ## 音乐播放器基准音量（音量设置走 Music 总线）。
var _bgm_fade: Tween = null ## 房间衔接时的音乐淡出。
## 上次播放时刻表：资源路径 → 累计秒数
var _last_played: Dictionary = {}


## 初始化独立音乐、音效池与脚步通道。
func _ready() -> void:
	_bgm = AudioStreamPlayer.new()
	_bgm.name = "BGM"
	# 操作窗口暂停战斗时，音乐继续；音效池仍遵循原来的暂停语义。
	_bgm.process_mode = Node.PROCESS_MODE_ALWAYS
	# 原 -8dB 让所有 SFX 高出音乐 4dB；提到 -6dB 相当于全局把 SFX 压低 2dB
	_bgm.volume_db = BGM_VOLUME_DB
	## 设置页的音乐/音效音量分别控制 Music / SFX 总线（由 GameSettings 运行时创建）。
	_bgm.bus = &"Music"
	add_child(_bgm)
	for i in 8:
		var p: AudioStreamPlayer = AudioStreamPlayer.new()
		p.name = "SFX%d" % i
		p.volume_db = -4.0
		p.bus = &"SFX"
		add_child(p)
		_sfx_pool.append(p)
	_footstep = AudioStreamPlayer.new()
	_footstep.name = "Footstep"
	_footstep.volume_db = -16.0
	_footstep.bus = &"SFX"
	add_child(_footstep)
	## 进入任何房间立即换成该房间的BGM（不等房间自己的 _ready 或首波），避免沿用上一房间音乐。
	get_tree().scene_changed.connect(_on_scene_changed)


## 新场景进入树：恢复音量并按房间身份选曲（同一首曲子不会重头播放）。
func _on_scene_changed() -> void:
	_restore_bgm_volume()
	var room: Node = get_tree().current_scene
	if room != null:
		play_campaign_bgm(room)


## 房间衔接渐黑时同步淡出音乐（RoomFade 调用），之后由 stop_bgm 静音。
func fade_out_bgm(seconds: float) -> void:
	if _bgm == null or not _bgm.playing:
		return
	if _bgm_fade != null and _bgm_fade.is_valid():
		_bgm_fade.kill()
	_bgm_fade = create_tween()
	_bgm_fade.set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
	_bgm_fade.tween_property(_bgm, "volume_db", -60.0, maxf(seconds, 0.01))


func _restore_bgm_volume() -> void:
	if _bgm_fade != null and _bgm_fade.is_valid():
		_bgm_fade.kill()
	_bgm_fade = null
	if _bgm != null:
		_bgm.volume_db = BGM_VOLUME_DB


## 房型优先于所属层：明确安全房用轻松曲，危险事件仍保留本层潜伏氛围。
func bgm_for_scene(scene_path: String, room_id: String = "", bgm_name: String = "main") -> AudioStream:
	scene_path = RunMode.content_scene(scene_path)
	var path_identity: String = scene_path.get_file().get_basename().trim_prefix("chapter4_")
	var identity: String = room_id if not room_id.is_empty() else path_identity
	var basename: String = scene_path.get_file().get_basename()
	var event_kind: String = identity if identity.begins_with("event_") else ""
	if event_kind.is_empty() and "_event_" in basename:
		event_kind = "event_" + basename.get_slice("_event_", 1)
	if identity == "shop" or identity.begins_with("shop_floor") or "_shop" in basename:
		return BGM_SHOP_RELAXED
	if basename in ["title_screen", "run_summary"] or basename == "tutorial" or basename.ends_with("_start") or "_reward" in basename or identity.begins_with("reward_"):
		return BGM_SAFE_RELAXED
	if event_kind in ["event_workshop", "event_wish", "event_exchange", "event_lottery"]:
		return BGM_SAFE_RELAXED
	var early_streams: Array[AudioStream] = [BGM_FLOOR1_NORMAL, BGM_FLOOR2_NORMAL, BGM_FLOOR3_NORMAL]
	for floor_index: int in range(1, 4):
		var prefix: String = "chapter3_" if floor_index == 3 else "floor%d_" % floor_index
		var shop_identity: String = "shop_floor%d" % floor_index
		if basename.begins_with(prefix) or identity == shop_identity or path_identity == shop_identity or (floor_index == 1 and basename == "tutorial"):
			return early_streams[floor_index - 1]
	if scene_path.begins_with("res://scene/chapter4/"):
		if identity == "hidden":
			return BGM_FLOOR4_HIDDEN
		if identity == "boss":
			return BGM_FLOOR4_BOSS
		return BGM_FLOOR4_NORMAL
	if scene_path.begins_with("res://scene/chapter5/"):
		if basename == "chapter5_boss" or identity == "c5_boss":
			return BGM_FLOOR5_BOSS
		return BGM_FLOOR5_NORMAL
	if bgm_name == "boss":
		return BGM_BOSS
	if bgm_name == "alt":
		return BGM_ALT
	return BGM_MAIN


## 从房间本体读取身份；在房间_ready中也能调用，不依赖current_scene就绪。
func play_campaign_bgm(room: Node, bgm_name: String = "main") -> void:
	if room == null:
		return
	var room_id: String = ""
	if room.scene_file_path.begins_with("res://scene/chapter4/") or room.scene_file_path.begins_with("res://scene/chapter5/"):
		# 只有已知的第四／五层房间才读取属性，旧房间没有room_id也不会报警。
		for property: Dictionary in room.get_property_list():
			if str(property["name"]) == "room_id":
				room_id = str(room.get("room_id"))
				break
	var stream: AudioStream = _menu_theme(room.scene_file_path, bgm_for_scene(room.scene_file_path, room_id, bgm_name))
	_play_bgm_stream(stream, _start_position(stream, room.scene_file_path))


## 界面场景按当前存档换用专曲，其余场景沿用原选曲。
func _menu_theme(scene_path: String, stream: AudioStream) -> AudioStream:
	if scene_path.get_file().get_basename() in MENU_SCENES and _title_theme_unlocked():
		return BGM_TITLE_ENDING
	return stream


## 结算页与开始界面之间若是同一首曲子，换场时继续播放，不淡出。
func continues_into(scene_path: String) -> bool:
	if _bgm == null or not _bgm.playing or not scene_path.get_file().get_basename() in MENU_SCENES:
		return false
	return _bgm.stream == _menu_theme(scene_path, bgm_for_scene(scene_path))


## 存档层判定开始界面是否换曲；没有存档系统时保持原曲。
func _title_theme_unlocked() -> bool:
	var saves: Node = get_node_or_null("/root/SaveManager")
	return saves != null and bool(saves.call("title_theme_unlocked"))


## 第五层常规曲除结局外跳过前奏；其余曲目从头播放。
func _start_position(stream: AudioStream, scene_path: String) -> float:
	if stream != BGM_FLOOR5_NORMAL or scene_path.get_file().get_basename() == FLOOR5_INTRO_SCENE:
		return 0.0
	return (stream as AudioStreamOggVorbis).loop_offset


## 兼容旧调用参数，战役场景始终按所属层与房间身份选曲。
func play_bgm(bgm_name: String = "main") -> void:
	var room: Node = get_tree().current_scene
	if room != null:
		play_campaign_bgm(room, bgm_name)
	else:
		_play_bgm_stream(bgm_for_scene("", "", bgm_name))


## 相同音乐流持续播放；跨同类房、切波或Boss阶段不重复起头。
func _play_bgm_stream(stream: AudioStream, from_position: float = 0.0) -> void:
	if _bgm == null:
		return
	if _bgm.stream == stream and _bgm.playing:
		return
	_bgm.stream = stream
	_bgm.play(from_position)


## 播放一次性音效（先查限流，再找空闲通道；全忙或限流时返回 false）
func play_sfx(sfx: AudioStream, volume_db: float = -4.0) -> bool:
	if sfx == null:
		return false
	var key: String = sfx.resource_path
	var min_interval: float = float(SFX_MIN_INTERVAL.get(key, 0.0))
	var now: float = float(Time.get_ticks_msec()) / 1000.0
	if min_interval > 0.0 and now - float(_last_played.get(key, -1000.0)) < min_interval:
		return false
	for p in _sfx_pool:
		if not p.playing:
			p.stream = sfx
			## 爆炸声统一按线性振幅减半（约 -6.02 dB），包括像素预设入口。
			p.volume_db = volume_db + (linear_to_db(0.5) if key == SFX_EXPLOSION.resource_path else 0.0)
			p.play()
			# 限流时间戳必须在真正拿到通道之后才写：否则 8 通道全忙时音效被丢弃，
			# 却仍消耗掉限流窗口，把随后的同类有效音效一起吞掉。
			if min_interval > 0.0:
				_last_played[key] = now
			return true
	return false


## 播放脚步：走专用通道并覆盖式播放（脚步不该排队，也不该占用事件通道）
func play_footstep(volume_db: float = -16.0, pitch_scale: float = 1.0) -> void:
	if _footstep == null or SFX_FOOTSTEP == null:
		return
	_footstep.stop()
	_footstep.stream = SFX_FOOTSTEP
	_footstep.volume_db = volume_db
	_footstep.pitch_scale = clampf(pitch_scale, 0.5, 2.0)
	_footstep.play()


## 停止 BGM（如死亡/结算时）
func stop_bgm() -> void:
	_bgm.stop()
