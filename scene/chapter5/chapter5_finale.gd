## ===== 第五层终局房：全程自动演出，碎骨独自抱弹冲向博士，白屏接结算 =====
## 房间几何与站位都在 chapter5_finale.tscn（Cast 下的 Marker2D 决定每个人站在哪），这里只负责编排。
## 流程：黑边与入场 → 镜头移到博士一方、各人反应 → 通讯对白 → 冲刺（弹幕、中弹、星熊与陈拦截、撞开军警）
## → 慢动作与米莎喊话 → 引爆、全员剪影 → 白屏 → 胜利结算。冲刺全程穿插碎骨的内心独白。
## 不挂队伍、战场与暂停菜单；中断后继续会重新进入本房，从头播放。
extends Node2D

const RUNNER: Script = preload("res://scene/chapter5/chapter5_finale_runner.gd")
const PIXEL_FONT: Font = preload("res://resources/font/IPix.ttf")
const DOCTOR_TEXTURE: Texture2D = preload("res://resources/texture/floor5/doctor_standing.png")
const TINNITUS: AudioStreamWAV = preload("res://resources/audio/finale_tinnitus.wav")
const SQUAD_SCALE: float = 0.365625 ## 米莎的显示倍率。
const DOCTOR_HEIGHT: float = 36.0 ## 博士显示身高；贴图保持高清，与旁人一样运行时缩小。
const CAMERA_ZOOM: float = 2.25 ## 与第五层房间相同的镜头倍率。
const SLOW_ZOOM: float = 3.1 ## 慢动作时推近的镜头倍率。
const LETTERBOX_HEIGHT: float = 72.0 ## 上下黑边高度。
const ENTRY_DISTANCE: float = 80.0 ## 碎骨入场走过的距离。
const ENTRY_SECONDS: float = 1.2 ## 入场时长。
const PAN_SECONDS: float = 2.0 ## 镜头在碎骨与博士一方之间移动的时长。
const REACT_SECONDS: float = 1.7 ## 博士一方做出反应的停留时长。
const CAMERA_LEAD: float = 70.0 ## 冲刺时镜头领先碎骨的距离。
const SLOW_REACH: float = 110.0 ## 离博士多近时进入慢动作。
const BLAST_REACH: float = 44.0 ## 离博士多近时引爆。
const SLOW_SCALE: float = 0.16 ## 慢动作的时间倍率。
const SHOT_INTERVAL: float = 0.2 ## 弹幕间隔。
const SHOT_SPREAD: float = 18.0 ## 子弹擦过碎骨的偏移。
const SHOT_SPEED: float = 620.0 ## 子弹飞行速度。
const MAX_SHAKE: float = 2.6 ## 贴近博士时的常驻震动幅度。
const KICK_SHAKE: float = 5.0 ## 中弹与撞击时的瞬间震动。
const KICK_DECAY: float = 14.0 ## 瞬间震动的衰减速度。
const FLASH_SECONDS: float = 0.1 ## 引爆时背景闪白时长。
const SILHOUETTE_SECONDS: float = 0.55 ## 全员剪影停留时长。
const SWALLOW_SECONDS: float = 0.9 ## 白光吞没剪影的时长。
const WHITE_HOLD_SECONDS: float = 0.6 ## 全白后停留，再进入结算。
const WARNING_ALPHA: float = 0.4 ## 引爆前白光的最高不透明度。
const RING_MIN_DB: float = -44.0 ## 冲刺开始时的耳鸣音量。
const RING_NEAR_DB: float = -12.0 ## 贴近博士时的耳鸣音量。
const RING_PEAK_DB: float = -2.0 ## 全白时的耳鸣音量。
const SHOUT_TEXT: String = "米莎：快停下，不要！" ## 另一结局的接口，当前只作喊话。
const THOUGHT_COLOR: Color = Color("c9cdd6") ## 内心独白的字色，和喊话区分。
## 碎骨冲到这里时出现的内心独白；最后一句压在米莎喊话之后。
const THOUGHTS: Array[Array] = [
	[150.0, "（只要干掉博士，这一切就都结束了。）"],
	[470.0, "（那么，我愿意做最后一个牺牲者。）"],
	[828.0, "（我不会原谅他做的这些。）"],
]
const ENDING_KEY: String = "run:ending" ## 与 SaveManager.ENDING_KEY 相同的本局账本键。
const ENDING_ID: String = "skull_sacrifice" ## 结算页据此显示本结局。
const VOLLEY_X: float = 260.0 ## 碎骨到这里时开始弹幕。
const HIT_XS: Array[float] = [430.0, 640.0] ## 碎骨在这些位置中弹，身体一抖但不停。
const HOSHIGUMA_X: float = 520.0 ## 星熊开始上前拦截。
const HOSHIGUMA_POST: Vector2 = Vector2(772, 202) ## 星熊拦在通道南侧。
const HOSHIGUMA_STRIKE_X: float = 720.0 ## 星熊出手。
const CHEN_X: float = 660.0 ## 陈开始突进。
const CHEN_POST: Vector2 = Vector2(792, 146) ## 陈拦在通道北侧。
const CHEN_STRIKE_X: float = 736.0 ## 陈挥刀。
const RAM_X: float = 790.0 ## 碎骨撞开军警。
const RAM_OFFSET: Vector2 = Vector2(16, -46) ## 军警被撞开的位移。
const SHOOTERS: Array[String] = ["Exusiai", "Police2", "Rhodes2"] ## 开火的人。
## 站位名 -> [动作帧, 动作名, 目标身高（0沿用小队倍率）, 水平翻转]。
const CAST: Dictionary = {
	"Chen": ["res://resources/animation/floor4/boss_chen_frames.tres", "move_left", 30.0, false],
	"Hoshiguma": ["res://resources/animation/floor4/boss_hoshiguma_frames.tres", "move_left", 33.0, false],
	"Exusiai": ["res://resources/animation/operator_bosses/exusiai_frames.tres", "idle_left", 28.0, false],
	"Rhodes0": ["res://resources/animation/floor4/rhodes_reserve_melee_frames.tres", "move", 25.0, true],
	"Rhodes2": ["res://resources/animation/floor4/rhodes_reserve_sniper_frames.tres", "move", 25.0, true],
	"Rhodes3": ["res://resources/animation/floor4/rhodes_reserve_caster_frames.tres", "move", 25.0, true],
	"Police1": ["res://resources/animation/floor4/lungmen_police_melee_frames.tres", "move", 25.0, true],
	"Police2": ["res://resources/animation/floor4/lungmen_police_ranged_frames.tres", "move", 25.0, true],
}
const MISHA_FRAMES: String = "res://resources/animation/squad/misha_frames.tres"

## 一发擦身而过的子弹：亮色短线，飞完自行释放。
class Tracer extends Line2D:
	## 从 from 飞到 to。
	func launch(from: Vector2, to: Vector2) -> void:
		var direction: Vector2 = (to - from).normalized()
		add_point(Vector2.ZERO)
		add_point(-direction * 12.0)
		width = 1.5
		default_color = Color("ffe6a3")
		z_index = 6
		global_position = from
		var tween: Tween = create_tween()
		tween.tween_property(self, "global_position", to, from.distance_to(to) / SHOT_SPEED)
		tween.tween_callback(queue_free)

## 陈的一刀：白色弧光，淡出后释放。
class SlashArc extends Node2D:
	var alpha: float = 1.0 ## 当前不透明度。

	## 开始淡出。
	func _ready() -> void:
		z_index = 6
		var tween: Tween = create_tween()
		tween.tween_method(_fade, 1.0, 0.0, 0.28)
		tween.tween_callback(queue_free)

	## 刷新透明度。
	func _fade(value: float) -> void:
		alpha = value
		queue_redraw()

	## 朝左下的半月形。
	func _draw() -> void:
		StrikeArt.blade(self, StrikeArt.Blade.FRENZY, 5, 22.0, PI * 0.85, Vector2.ZERO, Color(Color.WHITE, alpha))
		StrikeArt.blade(self, StrikeArt.Blade.STEEL, 6, 26.0, PI * 0.85, Vector2.ZERO, Color(Color.WHITE, alpha))

@export var map_size: Vector2i = Vector2i(64, 22) ## 房间格数，决定镜头边界。
@export var room_title: String = "中央蓝门之后" ## 结算页的抵达终点。

var phase: String = "intro" ## intro／talk／run／slow／blast／done。
var runner: Node2D = null ## 抱弹的碎骨。
var _camera: Camera2D = null ## 场景镜头。
var _cast: Node2D = null ## 站位根节点。
var _doctor: Node2D = null ## 博士站位，冲刺目标。
var _start: Vector2 = Vector2.ZERO ## 冲刺起点。
var _route: float = 1.0 ## 冲刺起点到引爆距离之间的路程。
var _fired: Dictionary = {} ## 已触发的冲刺节点。
var _firing: bool = false ## 弹幕进行中。
var _shot_left: float = 0.0 ## 距下一发子弹的时长。
var _shooter: int = 0 ## 下一个开火的人。
var _kick: float = 0.0 ## 瞬间震动幅度。
var _blast_elapsed: float = 0.0 ## 引爆后已过时长。
var _rng: RandomNumberGenerator = RandomNumberGenerator.new() ## 震动与弹幕偏移。
var _white: ColorRect = null ## 全屏白光。
var _flash: ColorRect = null ## 剪影背后的世界白底。
var _bars: Array[ColorRect] = [] ## 上下黑边。
var _ringing: AudioStreamPlayer = null ## 随距离变大的耳鸣。
var _shout: Label = null ## 米莎的喊话。

## 铺地面过渡、摆好全部人物，下一帧开始演出。
func _ready() -> void:
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	y_sort_enabled = true
	(get_node("Props") as Node2D).y_sort_enabled = true
	load("res://scene/chapter5/floor5_ground_blend.gd").call("build", self)
	load("res://scene/chapter5/floor5_wall_edges.gd").call("build", self)
	AudioManager.play_campaign_bgm(self, "boss")
	_build_cast()
	_build_overlay()
	_flash = ColorRect.new()
	_flash.name = "SilhouetteBack"
	_flash.color = Color(1, 1, 1, 0)
	_flash.size = Vector2(map_size) * 16.0
	_flash.z_index = 50
	_flash.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_flash)
	_camera = Camera2D.new()
	_camera.name = "Camera"
	_camera.zoom = Vector2.ONE * CAMERA_ZOOM
	_camera.limit_left = 0
	_camera.limit_top = 0
	_camera.limit_right = map_size.x * 16
	_camera.limit_bottom = map_size.y * 16
	add_child(_camera)
	_camera.make_current()
	_camera.global_position = _start
	_ringing = AudioStreamPlayer.new()
	_ringing.name = "Tinnitus"
	_ringing.bus = &"SFX"
	var tone: AudioStreamWAV = TINNITUS.duplicate() as AudioStreamWAV
	tone.loop_mode = AudioStreamWAV.LOOP_FORWARD
	tone.loop_begin = 0
	tone.loop_end = int(tone.get_length() * float(tone.mix_rate))
	_ringing.stream = tone
	_ringing.volume_db = RING_MIN_DB
	add_child(_ringing)
	_begin.call_deferred()

## 按站位摆放；米莎只在被夺时出现。碎骨从门口外侧入场。
func _build_cast() -> void:
	_cast = get_node("Cast") as Node2D
	_cast.y_sort_enabled = true
	for key: String in CAST:
		var row: Array = CAST[key] as Array
		_stand(_cast.get_node(key) as Node2D, load(str(row[0])) as SpriteFrames, str(row[1]), float(row[2]), bool(row[3]))
	if MishaState.taken():
		_stand(_cast.get_node("MishaTaken") as Node2D, load(MISHA_FRAMES) as SpriteFrames, "idle_left", 0.0, false)
	_doctor = _cast.get_node("Doctor") as Node2D
	var doctor_sprite: Sprite2D = Sprite2D.new()
	doctor_sprite.name = "Body"
	doctor_sprite.texture = DOCTOR_TEXTURE
	doctor_sprite.offset = Vector2(0.0, -float(DOCTOR_TEXTURE.get_height()) * 0.5)
	doctor_sprite.scale = Vector2.ONE * DOCTOR_HEIGHT / float(DOCTOR_TEXTURE.get_height())
	_doctor.add_child(doctor_sprite)
	_start = (_cast.get_node("Runner") as Node2D).global_position
	_route = maxf(1.0, _start.distance_to(_doctor.global_position) - BLAST_REACH)
	runner = RUNNER.new() as Node2D
	runner.name = "SkullRunner"
	_cast.add_child(runner)
	runner.global_position = _start - Vector2(ENTRY_DISTANCE, 0.0)

## 给站位挂一张静止的动作帧，脚底落在站位上。
func _stand(marker: Node2D, frames: SpriteFrames, animation: String, height: float, flip: bool) -> void:
	var sprite: AnimatedSprite2D = AnimatedSprite2D.new()
	sprite.name = "Body"
	sprite.sprite_frames = frames
	sprite.animation = animation
	sprite.flip_h = flip
	sprite.set_meta(&"rest", animation)
	marker.add_child(sprite)
	var ratio: float = SQUAD_SCALE
	var texture: Texture2D = frames.get_frame_texture(animation, 0)
	var image: Image = texture.get_image()
	if image == null or image.is_empty():
		sprite.scale = Vector2.ONE * ratio
		return
	var used: Rect2i = image.get_used_rect()
	if height > 0.0 and used.size.y > 0:
		ratio = height / float(used.size.y)
	sprite.scale = Vector2.ONE * ratio
	sprite.position.y = -(float(used.end.y) - float(image.get_height()) * 0.5) * ratio

## 黑边、白光与喊话；放在换场覆盖层之下，RoomFade 的白色渐变接在它上面。
func _build_overlay() -> void:
	var overlay: CanvasLayer = CanvasLayer.new()
	overlay.name = "Overlay"
	overlay.layer = 110
	add_child(overlay)
	_white = ColorRect.new()
	_white.name = "White"
	_white.color = Color(1, 1, 1, 0)
	_white.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_white.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	overlay.add_child(_white)
	for top: bool in [true, false]:
		var bar: ColorRect = ColorRect.new()
		bar.name = "TopBar" if top else "BottomBar"
		bar.color = Color.BLACK
		bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
		bar.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE if top else Control.PRESET_BOTTOM_WIDE)
		overlay.add_child(bar)
		_bars.append(bar)
	_shout = Label.new()
	_shout.name = "MishaShout"
	_shout.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_shout.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_shout.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_shout.add_theme_font_override("font", PIXEL_FONT)
	_shout.add_theme_font_size_override("font_size", 26)
	_shout.add_theme_color_override("font_color", Color.WHITE)
	_shout.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	_shout.offset_top = -LETTERBOX_HEIGHT
	overlay.add_child(_shout)

## 开场：黑边落下、碎骨入场、镜头移到博士一方、众人反应、对白，再移回碎骨开始冲刺。
func _begin() -> void:
	var tween: Tween = create_tween().set_parallel(true)
	tween.tween_property(_bars[0], "offset_bottom", LETTERBOX_HEIGHT, 0.6)
	tween.tween_property(_bars[1], "offset_top", -LETTERBOX_HEIGHT, 0.6)
	tween.tween_property(runner, "global_position", _start, ENTRY_SECONDS)
	runner.call("set_moving", true)
	await tween.finished
	if phase != "intro":
		return
	runner.call("set_moving", false)
	await _pan(_doctor.global_position - Vector2(70.0, 0.0))
	if phase != "intro":
		return
	_react()
	await get_tree().create_timer(REACT_SECONDS, false).timeout
	if phase != "intro":
		return
	phase = "talk"
	var story: String = "chapter5_finale_taken" if MishaState.taken() else "chapter5_finale"
	await (load("res://scene/systems/campaign_dialogue.gd") as Script).call("play_once", self, story)
	if not is_inside_tree() or phase != "talk":
		return
	await _pan(_start)
	if phase == "talk":
		begin_run()

## 镜头平移。
func _pan(target: Vector2) -> void:
	var tween: Tween = create_tween()
	tween.tween_property(_camera, "global_position", target, PAN_SECONDS).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	await tween.finished

## 博士一方依次拔刀、举盾、上膛，博士本人不动。
func _react() -> void:
	_act("Chen", "attack_left")
	_act("Hoshiguma", "attack_left", 0.25)
	_act("Exusiai", "attack_left", 0.5)
	_act("Police1", "attack", 0.7)
	_act("Rhodes0", "attack", 0.85)
	_act("Rhodes2", "attack", 1.0)

## 让某人做一次动作，做完回到站姿。
func _act(key: String, animation: String, delay: float = 0.0) -> void:
	if delay > 0.0:
		await get_tree().create_timer(delay, false).timeout
	var body: AnimatedSprite2D = _cast.get_node(key).get_node("Body") as AnimatedSprite2D
	if not body.sprite_frames.has_animation(animation):
		return
	body.play(animation)
	if not body.animation_finished.is_connected(_rest):
		body.animation_finished.connect(_rest.bind(body), CONNECT_ONE_SHOT)

## 动作做完回到站姿首帧。
func _rest(body: AnimatedSprite2D) -> void:
	body.animation = StringName(str(body.get_meta(&"rest")))
	body.stop()
	body.frame = 0

## 开始冲刺，此后全部自动。
func begin_run() -> void:
	if phase in ["run", "slow", "blast", "done"]:
		return
	phase = "run"
	runner.call("start_run")
	_ringing.play()

## 靠近程度：起点为0，到引爆距离为1。
func run_progress() -> float:
	var distance: float = runner.global_position.distance_to(_doctor.global_position) - BLAST_REACH
	return clampf(1.0 - distance / _route, 0.0, 1.0)

## 演出主循环；对白期间房间根被冻结，这里自然停住。
func _physics_process(delta: float) -> void:
	if phase == "run" or phase == "slow":
		_update_run(delta)
	elif phase == "blast":
		_update_blast(delta)
	if phase in ["run", "slow", "blast"]:
		_camera.global_position = runner.global_position + Vector2(CAMERA_LEAD if phase == "run" else 0.0, 0.0)
	_kick = maxf(0.0, _kick - KICK_DECAY * delta)
	var shake: float = _kick + (MAX_SHAKE * run_progress() if phase in ["run", "slow"] else 0.0)
	_camera.offset = Vector2(_rng.randf_range(-shake, shake), _rng.randf_range(-shake, shake))

## 推进碎骨，按位置触发拦截，刷新炸弹与白光，够近时引爆。
func _update_run(delta: float) -> void:
	var scaled: float = delta * (SLOW_SCALE if phase == "slow" else 1.0)
	runner.call("advance", scaled)
	var x: float = runner.global_position.x
	_trigger_beats(x)
	if _firing and phase == "run":
		_shot_left -= delta
		if _shot_left <= 0.0:
			_shot_left = SHOT_INTERVAL
			_shoot()
	var progress: float = run_progress()
	runner.call("set_bomb", progress)
	_white.color.a = WARNING_ALPHA * progress * progress
	_ringing.volume_db = lerpf(RING_MIN_DB, RING_NEAR_DB, progress)
	var distance: float = runner.global_position.distance_to(_doctor.global_position)
	if phase == "run" and distance <= SLOW_REACH:
		_enter_slow()
	elif distance <= BLAST_REACH:
		detonate()

## 每个节点只触发一次。
func _once(key: String) -> bool:
	if _fired.has(key):
		return false
	_fired[key] = true
	return true

## 冲刺途中的节点。
func _trigger_beats(x: float) -> void:
	for thought: Array in THOUGHTS:
		if x >= float(thought[0]) and _once("thought:%d" % int(thought[0])):
			_shout.text = str(thought[1])
			_shout.modulate = THOUGHT_COLOR
	if x >= VOLLEY_X and _once("volley"):
		_firing = true
	for hit: float in HIT_XS:
		if x >= hit and _once("hit:%d" % int(hit)):
			runner.call("flash")
			_kick = KICK_SHAKE
			_sfx("SFX_HIT", -6.0)
	if x >= HOSHIGUMA_X and _once("hoshiguma"):
		_rush("Hoshiguma", HOSHIGUMA_POST, 0.9)
	if x >= CHEN_X and _once("chen"):
		_rush("Chen", CHEN_POST, 0.3)
	if x >= HOSHIGUMA_STRIKE_X and _once("hoshiguma_strike"):
		_act("Hoshiguma", "attack_left")
	if x >= CHEN_STRIKE_X and _once("chen_strike"):
		_act("Chen", "attack_left")
		var slash: Node2D = SlashArc.new()
		add_child(slash)
		slash.global_position = (_cast.get_node("Chen") as Node2D).global_position + Vector2(-14.0, 6.0)
		_sfx("SFX_HIT", -8.0)
	if x >= RAM_X and _once("ram"):
		_ram()

## 上前拦截：边走边播放移动动作。
func _rush(key: String, target: Vector2, seconds: float) -> void:
	var marker: Node2D = _cast.get_node(key) as Node2D
	var body: AnimatedSprite2D = marker.get_node("Body") as AnimatedSprite2D
	body.play(&"move_left")
	var tween: Tween = create_tween()
	tween.tween_property(marker, "global_position", target, seconds)
	await tween.finished
	if body.animation == &"move_left":
		body.stop()

## 碎骨撞开挡路的军警。
func _ram() -> void:
	var marker: Node2D = _cast.get_node("Police1") as Node2D
	(marker.get_node("Body") as AnimatedSprite2D).play(&"down")
	var tween: Tween = create_tween()
	tween.tween_property(marker, "global_position", marker.global_position + RAM_OFFSET, 0.5).set_ease(Tween.EASE_OUT)
	_kick = KICK_SHAKE
	runner.call("flash")
	_sfx("SFX_HIT", -4.0)

## 一发子弹从开火的人飞向碎骨身边。
func _shoot() -> void:
	var key: String = SHOOTERS[_shooter % SHOOTERS.size()]
	_shooter += 1
	var from: Vector2 = (_cast.get_node(key) as Node2D).global_position + Vector2(-8.0, -12.0)
	_act(key, "attack_left" if key == "Exusiai" else "attack")
	var near: Vector2 = runner.global_position + Vector2(0.0, _rng.randf_range(-SHOT_SPREAD, SHOT_SPREAD))
	var tracer: Tracer = Tracer.new()
	add_child(tracer)
	tracer.launch(from, near + (near - from).normalized() * 180.0)
	_sfx("SFX_SHOOT", -14.0)

## 播放一个现成音效。
func _sfx(constant: String, volume_db: float) -> void:
	AudioManager.play_sfx(AudioManager.get(constant) as AudioStream, volume_db)

## 慢动作：枪声停下，音乐抽走，镜头推近，米莎喊话；所有动作一同放慢。
func _enter_slow() -> void:
	phase = "slow"
	_firing = false
	_shout.text = SHOUT_TEXT
	_shout.modulate = Color.WHITE
	AudioManager.call("fade_out_bgm", 1.2)
	runner.call("set_time_scale", SLOW_SCALE)
	for child: Node in _cast.get_children():
		var body: AnimatedSprite2D = child.get_node_or_null("Body") as AnimatedSprite2D
		if body != null and child != runner:
			body.speed_scale = SLOW_SCALE
	var tween: Tween = create_tween()
	tween.tween_property(_camera, "zoom", Vector2.ONE * SLOW_ZOOM, 0.9).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)

## 引爆：闪白，全员变成剪影，再被白光吞没。
func detonate() -> void:
	if phase in ["blast", "done"]:
		return
	phase = "blast"
	_blast_elapsed = 0.0
	_white.color.a = 0.0
	for bar: ColorRect in _bars:
		bar.visible = false
	_shout.text = ""
	_firing = false
	runner.call("stop_run")
	_kick = KICK_SHAKE * 2.0
	_sfx("SFX_EXPLOSION", 0.0)
	_cast.z_index = 51
	for child: Node in _cast.get_children():
		var body: CanvasItem = child.get_node_or_null("Body") as CanvasItem
		if child == runner:
			(child.get_node("Visual") as CanvasItem).modulate = Color.BLACK
		elif body != null:
			body.modulate = Color.BLACK

## 闪白、剪影停留、白光吞没，全白后进入结算。
func _update_blast(delta: float) -> void:
	_blast_elapsed += delta
	_flash.color.a = clampf(_blast_elapsed / FLASH_SECONDS, 0.0, 1.0)
	var total: float = SILHOUETTE_SECONDS + SWALLOW_SECONDS
	var growth: float = clampf(_blast_elapsed / total, 0.0, 1.0)
	runner.call("set_blast", growth)
	_ringing.volume_db = lerpf(RING_NEAR_DB, RING_PEAK_DB, growth)
	var swallow: float = clampf((_blast_elapsed - SILHOUETTE_SECONDS) / SWALLOW_SECONDS, 0.0, 1.0)
	_white.color.a = maxf(_white.color.a, swallow)
	if _blast_elapsed >= total + WHITE_HOLD_SECONDS:
		_finish()

## 记下结局并结算胜利；换场沿用白色覆盖，白屏里直接出现结算页。
func _finish() -> void:
	phase = "done"
	GameState.chapter4_events[ENDING_KEY] = ENDING_ID
	var fade: Node = get_node_or_null("/root/RoomFade")
	if fade != null:
		fade.set("white_once", true)
	get_node("/root/SaveManager").call("end_run", true)
