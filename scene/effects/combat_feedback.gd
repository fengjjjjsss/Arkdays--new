## ===== 战斗短特效：实挥、出膛、受伤、护盾，均不参与判定 =====
extends RefCounted

enum Cue { SHOT, SWING, HIT, SHIELD, RESTORE }
enum Weapon { STANDARD, CANNON, SUPPORT, CASTER, BITE, CONTACT }
const ART: Script = preload("res://scene/effects/strike_art.gd")
## 限定合成层中的硬边色阶，留出其他预设的色板槽。
const INK: Array[Color] = [
	Color("231a29"), Color("533d54"), Color("957883"), Color("525e75"), Color("adc2d9"),
	Color("790f28"), Color("ca1126"), Color("ff3c3f"), Color("ed6514"), Color("ffb439"),
	Color("ffec98"), Color("fffaf2"), Color("07516a"), Color("149eae"), Color("82e4ee"),
	Color("24594a"), Color("68c994"), Color("cfffe9"), Color("1d2a5c"), Color("416bd0"), Color("96b3df")
]
const MAX_CUES: int = 32
const RESERVED: int = 8

## 保留出手点的世界坐标；收招、转身、击退和移除演员都不会拖着火花跑。
class Pulse:
	extends RefCounted
	var actor_id: int
	var kind: int
	var rank: int
	var at: Vector2
	var axis: Vector2
	var weapon: Weapon = Weapon.STANDARD
	var friendly: bool
	var reach: float
	var age: float = 0.0
	var duration: float
	var priority: int = 0
	var broken: bool = false
	var armored: bool = false
	var heavy: bool = false

	## 105 毫秒的出手在首个 25 毫秒采样仍为出膛，下一拍保留双叉焰。
	func pose() -> int:
		var t: float = age / duration
		if kind == Cue.SHOT:
			return 0 if t < 0.26 else (1 if t < 0.57 else (2 if t < 0.78 else 3))
		return 0 if t < 0.20 else (1 if t < 0.46 else (2 if t < 0.72 else 3))

## 同房短特效共用一次重画。最后一枚消散时释放画布，让像素层恢复休眠。
class Bursts:
	extends Node2D
	var active: Array[Pulse] = []

	## 同一轮散射只亮一次。破盾、致命或重击可以接替刚出现的轻击。
	func accept(pulse: Pulse) -> void:
		var weakest: int = -1
		for i: int in range(active.size()):
			var prev: Pulse = active[i]
			if prev.actor_id == pulse.actor_id and prev.kind == pulse.kind and prev.age < 0.065:
				if pulse.kind != Cue.SHOT or prev.axis.dot(pulse.axis) > 0.5:
					if pulse.priority > prev.priority or (pulse.heavy and not prev.heavy and pulse.priority == prev.priority):
						active[i] = pulse
						queue_redraw()
					return
			if weakest < 0 or prev.priority < active[weakest].priority:
				weakest = i
		if active.size() >= MAX_CUES - RESERVED and pulse.priority == 0:
			return
		if active.size() >= MAX_CUES:
			if active[weakest].priority > pulse.priority:
				return
			active.remove_at(weakest)
		active.append(pulse)
		queue_redraw()

	## 使用暂停感知的播放时间，低帧率下也保留首个亮帧。
	func _process(delta: float) -> void:
		for i: int in range(active.size() - 1, -1, -1):
			var pulse: Pulse = active[i]
			pulse.age += minf(delta, 0.025) if pulse.age == 0.0 else delta
			if pulse.age >= pulse.duration:
				active.remove_at(i)
		if active.is_empty():
			name = &"SpentFeedback"
			queue_free()
		queue_redraw()

	## 先画有方向的出手，再画落在受击点的短碎光。
	func _draw() -> void:
		for pulse: Pulse in active:
			if pulse.kind < Cue.HIT:
				_draw_release(pulse)
		for pulse: Pulse in active:
			if pulse.kind >= Cue.HIT:
				_draw_hit(pulse)

	## 小兵刀光按射程贴到武器前，炮焰以枪口为锚。专属近战由角色的动作层绘制。
	func _draw_release(p: Pulse) -> void:
		var t: float = p.age / p.duration
		var phase: int = p.pose()
		var angle: float = p.axis.angle()
		## 出膛短闪保留首拍，后两拍薄下来。挥砍的钢面弱于命中碎光。
		var opacity: float = 0.84 if p.kind == Cue.SWING else 1.0
		var fade: Color = Color(Color.WHITE, opacity * (1.0 - smoothstep(0.54, 1.0, t)))
		if p.kind == Cue.SWING:
			var reach: float = p.reach if p.reach > 0.0 else 15.0 + 3.0 * p.rank
			if p.weapon == Weapon.BITE or p.weapon == Weapon.CONTACT:
				var chip: int = ART.Impact.BITE if p.weapon == Weapon.BITE else ART.Impact.CONTACT
				var size: Vector2 = Vector2(18, 16) if p.weapon == Weapon.BITE else Vector2(14, 13)
				ART.impact(self, chip, phase, p.at + p.axis * (reach * 0.55), size * (1.0 + 0.15 * p.rank), angle, fade)
				return
			var tint: Color = Color("90ebff") if p.friendly else (Color("ff9653") if p.rank > 0 else Color.WHITE)
			ART.cel(self, ART.IMPACTS, Vector2(48, 48), phase, ART.Impact.STEEL, p.at,
				Vector2(reach * 1.05, reach * 1.75), angle, Vector2(0, 0.5), tint * fade, p.axis.x < 0.0)
			return
		var power: float = 1.0 + 0.24 * p.rank
		match p.weapon:
			Weapon.CASTER:
				ART.pulse(self, ART.Pulse.CAST, phase, p.at, Vector2(17, 17) * power, angle, fade)
			Weapon.CANNON, Weapon.SUPPORT:
				var side: float = 21.0 if p.weapon == Weapon.CANNON else 15.0
				ART.pulse(self, ART.Pulse.CANNON, phase, p.at, Vector2(side, side * 0.74) * power, angle, fade)
				if p.weapon == Weapon.SUPPORT and phase >= 1:
					ART.impact(self, ART.Impact.SMOKE, phase, p.at - p.axis * 4.0 + Vector2.UP * 2.0, Vector2(14, 12), 0, Color(fade, fade.a * 0.46))
			_:
				ART.pulse(self, ART.Pulse.RIFLE, phase, p.at, Vector2(16, 11) * power, angle, fade)

	## 白芯停留在着弹点。实伤切痕、弹开金属和护盾破裂有各自的收尾。
	func _draw_hit(p: Pulse) -> void:
		var t: float = p.age / p.duration
		var phase: int = p.pose()
		var angle: float = p.axis.angle()
		var fade: Color = Color(Color.WHITE, 1.0 - smoothstep(0.7, 1.0, t))
		if p.kind == Cue.RESTORE:
			ART.impact(self, ART.Impact.LEAVES, phase, p.at, Vector2(23, 24), 0, fade)
			return
		if p.broken or p.kind == Cue.SHIELD:
			var shield: int = ART.Pulse.SHIELD if p.broken else ART.Pulse.BLOCK
			ART.pulse(self, shield, phase, p.at + p.axis * 9.0, Vector2(19, 27), angle, fade)
			if p.kind == Cue.SHIELD:
				return
		if p.armored:
			var scale_value: float = 1.45 if p.heavy else 1.0
			ART.pulse(self, ART.Pulse.RICOCHET, phase, p.at, Vector2(19, 16) * scale_value, angle, fade)
			return
		var cut: int = ART.Impact.HEAVY if p.heavy else ART.Impact.CUT
		var cut_size: float = 18.0 if p.heavy else 15.0
		var ink: Color = Color.WHITE if p.friendly else Color(1.0, 1.75, 0.75)
		ART.impact(self, cut, phase, p.at, Vector2.ONE * cut_size, angle, ink * fade)

## 仅在攻击实际释放时调用。显式枪口优先；无专用挂点时用角色前方。
static func release(actor: Node2D, direction: Vector2, rank: int, friendly: bool, melee: bool,
		muzzle: Vector2 = Vector2.INF, weapon: Weapon = Weapon.STANDARD, reach: float = 0.0) -> void:
	if direction.is_zero_approx() or not direction.is_finite():
		return
	var pulse: Pulse = Pulse.new()
	pulse.kind = Cue.SWING if melee else Cue.SHOT
	pulse.rank = clampi(rank, 0, 2)
	pulse.axis = direction.normalized()
	pulse.weapon = weapon
	pulse.friendly = friendly
	pulse.reach = reach
	pulse.duration = (0.15 if melee else 0.105) + 0.035 * pulse.rank
	## 有判定长度的近战从角色原点量起，体型修正只用于缺省出手点。
	if muzzle.is_finite():
		pulse.at = muzzle
	elif melee and reach > 0.0:
		pulse.at = actor.global_position
	else:
		pulse.at = _center(actor) + pulse.axis * (3.0 * pulse.rank + (0.0 if melee else 8.0))
	var priority: int = 3 if pulse.rank == 2 else (2 if actor.is_in_group(&"player") else pulse.rank)
	_enqueue(actor, pulse, priority)

## 仅真实扣血或护盾吸收时调用，朝向为从受击者指向来源的向量。
static func hit(actor: Node2D, incoming: Vector2, friendly: bool, shielded: bool = false,
		broken: bool = false, lethal: bool = false, armored: bool = false, heavy: bool = false) -> void:
	var pulse: Pulse = Pulse.new()
	pulse.kind = Cue.SHIELD if shielded else Cue.HIT
	pulse.broken = broken
	pulse.armored = armored
	pulse.heavy = heavy or lethal
	pulse.friendly = friendly
	pulse.axis = incoming.normalized() if incoming.is_finite() else Vector2.ZERO
	pulse.duration = 0.26 if broken else (0.22 if shielded or pulse.heavy else 0.145)
	pulse.at = _center(actor) + pulse.axis * (0.0 if shielded else (7.0 if armored else 4.0))
	var priority: int = 2 if actor.is_in_group(&"player") else (1 if heavy else 0)
	if lethal:
		priority = 3
	if broken or (lethal and actor.is_in_group(&"player")):
		priority = 4
	_enqueue(actor, pulse, priority)

## 治疗实际生效、队员起身时向上提亮，和向外碎开的受伤效果分开。
static func restore(actor: Node2D) -> void:
	var pulse: Pulse = Pulse.new()
	pulse.kind = Cue.RESTORE
	pulse.duration = 0.32
	pulse.at = _center(actor)
	_enqueue(actor, pulse, 1 if actor.is_in_group(&"player") else 0)

## 载具使用拟合的受击体积，普通角色跟随浮空和飞行偏移。
static func _center(actor: Node2D) -> Vector2:
	if actor.has_meta(&"damage_volume_center"):
		return (actor.get_node("ToachDamageArea") as Node2D).global_position
	var sprite: Node2D = actor.get_node_or_null("AnimatedSprite2D") as Node2D
	if sprite == null:
		sprite = actor.get_node_or_null("BodySprite") as Node2D
	return sprite.global_position if sprite != null else actor.global_position

## 仅绘制镜头附近的短反馈。独立于爆炸预算与预警层，退出房间自动一并释放。
static func _enqueue(actor: Node2D, pulse: Pulse, priority: int) -> void:
	if not actor.is_inside_tree() or not actor.is_visible_in_tree():
		return
	var screen_point: Vector2 = actor.get_canvas_transform() * pulse.at
	if not actor.get_viewport_rect().grow(80.0).has_point(screen_point):
		return
	var layer: PixelFxLayer = PixelFxLayer.for_context(actor, &"strike")
	if layer == null:
		return
	var batch: Bursts = layer.canvas.get_node_or_null("CombatFeedback") as Bursts
	if batch == null:
		batch = Bursts.new()
		batch.name = "CombatFeedback"
		## 在同一画布内压住大幅刀身和碎晶，避免出招顺序抹去命中点。
		batch.z_index = 4
		layer.register_palette(PackedColorArray(INK))
		layer.adopt(batch, Vector2.ZERO)
	pulse.actor_id = actor.get_instance_id()
	pulse.at = pulse.at.round()
	pulse.priority = priority
	batch.accept(pulse)
