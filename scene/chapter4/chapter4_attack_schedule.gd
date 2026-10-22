## ===== 第四层编队内攻击日程：交叉火力两组交替齐射与威龙首轮错峰 =====
## 只决定“此刻是否允许起手”，不改单位攻速、不压缩编队delta；真正的前摇、发射、
## 目标失效与截击仍由各自 Chapter4Weapon 负责（截击只取消首次释放前的准备，已飞的子弹不受影响）。
extends RefCounted
class_name Chapter4AttackSchedule

var mode: String = "" ## "crossfire" 交替齐射，"stagger" 首轮错峰。
var role: String = "" ## 受控职业键：交叉火力=police_ranged，错峰=weilong。
var prepare: float = 1.0 ## 交叉火力：可见准备时长。
var group_gap: float = 0.35 ## 交叉火力：两组起手间隔（也是每组的起手窗口）。
var ceasefire: float = 2.0 ## 交叉火力：第二组窗口结束后的停火时长。
var roles: Array[String] = [] ## 第五层插曲：多职业受控（如精英机+威龙）；空=只认 role，第四层行为不变。
var offsets: Array[float] = [] ## 错峰：按槽位顺序的首次起手偏移。
var phase: String = "cease" ## cease → prepare → fire_a → fire_b → cease。
var phase_left: float = 0.5 ## 当前阶段剩余秒数（首轮先短暂停火，等编队成型）。
var cycles: int = 0 ## 已完成的完整齐射轮数（测试/统计）。
var shots_released: int = 0 ## 受控成员实际发射的子弹数（来自武器 shot_released）。
var round_begun: int = 0 ## 本轮实际起手人数（有限：不超过受控人数）。
var _group_a: Array[int] = [] ## 第一组成员 instance_id（按槽位交替分组）。
var _group_b: Array[int] = [] ## 第二组成员 instance_id。
var _fired: Dictionary = {} ## 本轮已起手的成员，同一窗口不重复放行。
var _elapsed: float = 0.0 ## 日程累计时间。
var _stagger_start: float = -1.0 ## 错峰：第一名威龙真实起手的时刻；其后第k名须晚于 offsets[k]。
var _stagger_done: Dictionary = {} ## 错峰：已完成首次起手的成员 -> 相对首名的延迟，之后走各自正常周期。
var _slot_of: Dictionary = {} ## 错峰：受控成员 instance_id -> 槽位序号（成员身份）。
var bind_slots: bool = false ## 第五层空中护送/爆破纵队：按成员槽位身份错峰（首个受控成员接敌时开钟，第k槽最早 offsets[k] 后起手）；假=第四层旧口径。

## 交叉火力参数；成员在每轮开始按存活槽位重新交替分组。
func setup_crossfire(prepare_seconds: float, gap_seconds: float, cease_seconds: float) -> void:
	mode = "crossfire"
	role = "police_ranged"
	prepare = maxf(0.05, prepare_seconds)
	group_gap = maxf(0.05, gap_seconds)
	ceasefire = maxf(0.0, cease_seconds)
	phase = "cease"
	phase_left = 0.5

## 威龙错峰参数；members 为编队槽位顺序下的受控成员。
func setup_stagger(offset_list: Array, members: Array[Enemy]) -> void:
	mode = "stagger"
	role = "weilong"
	offsets.clear()
	for value: Variant in offset_list:
		offsets.append(float(value))
	_slot_of.clear()
	for index: int in range(members.size()):
		_slot_of[members[index].get_instance_id()] = index

## 某职业键是否受本日程控制。
func controls(actor_id: String) -> bool:
	return roles.has(actor_id) if not roles.is_empty() else actor_id == role

## 每物理帧由编队推进；living 为当前存活的受控成员（槽位顺序）。
func advance(delta: float, living: Array[Enemy]) -> void:
	_elapsed += delta
	if mode != "crossfire":
		return
	phase_left -= delta
	if phase_left > 0.0:
		return
	if phase == "cease":
		_regroup(living)
		phase = "prepare"
		phase_left = prepare
	elif phase == "prepare":
		_fired.clear()
		round_begun = 0
		phase = "fire_a"
		phase_left = group_gap
	elif phase == "fire_a":
		phase = "fire_b"
		phase_left = group_gap
	else:
		phase = "cease"
		phase_left = ceasefire
		cycles += 1

## 死亡后按剩余槽位交替重排，不补人，也不让缺员让整队永久等待。
func _regroup(living: Array[Enemy]) -> void:
	_group_a.clear()
	_group_b.clear()
	for index: int in range(living.size()):
		if index % 2 == 0:
			_group_a.append(living[index].get_instance_id())
		else:
			_group_b.append(living[index].get_instance_id())

## -1=不受日程管理（走原冷却），0=本帧不许起手，1=日程放行（忽略原冷却，仍需武器空闲与射程）。
func gate(actor: Enemy) -> int:
	var id: int = actor.get_instance_id()
	if mode == "crossfire":
		var data: Resource = actor.get("actor_data") as Resource
		if data == null or str(data.get("actor_id")) != role:
			return -1
		if _fired.has(id):
			return 0
		if phase == "fire_a" and _group_a.has(id):
			return 1
		if phase == "fire_b" and _group_b.has(id):
			return 1
		return 0
	if mode == "stagger":
		if _stagger_done.has(id) or not _slot_of.has(id):
			return -1
		if bind_slots:
			## 首次有受控成员在射程内请求起手即开钟；领机迟接敌或阵亡不改变其余槽位的最早时刻。
			if _stagger_start < 0.0:
				_stagger_start = _elapsed
			var slot: int = int(_slot_of[id])
			var slot_offset: float = offsets[slot] if slot < offsets.size() else (offsets.back() if not offsets.is_empty() else 0.0)
			return -1 if _elapsed - _stagger_start >= slot_offset - 0.0001 else 0
		if _stagger_done.is_empty():
			return -1 ## 第一名按自身冷却正常起手，错峰从它真实起手时刻算起。
		var order: int = _stagger_done.size()
		var offset: float = offsets[order] if order < offsets.size() else (offsets.back() if not offsets.is_empty() else 0.0)
		return -1 if _elapsed - _stagger_start >= offset - 0.0001 else 0
	return -1

## 武器实际起手后登记：交叉火力每窗口一人一次；错峰只管第一次。
func note_begun(actor: Enemy) -> void:
	var id: int = actor.get_instance_id()
	if mode == "crossfire" and (_group_a.has(id) or _group_b.has(id)):
		_fired[id] = true
		round_begun += 1
	elif mode == "stagger" and _slot_of.has(id) and not _stagger_done.has(id):
		if _stagger_start < 0.0 or (_stagger_done.is_empty() and not bind_slots):
			_stagger_start = _elapsed
		_stagger_done[id] = _elapsed - _stagger_start

## 错峰：受控成员的槽位序号（成员身份；不受控为-1），测试读取。
func slot_index(actor: Enemy) -> int:
	return int(_slot_of.get(actor.get_instance_id(), -1))

## 错峰：返回某槽位成员首次起手相对开钟时刻的延迟（未起手为-1；旧口径以首名起手开钟），测试读取。
func first_attack_delay(actor: Enemy) -> float:
	return float(_stagger_done.get(actor.get_instance_id(), -1.0))

## 武器真实发射回调（含已起手后的发射；被截击取消的不会到这里）。
func note_released() -> void:
	shots_released += 1

## 当前是否处于可见准备阶段（编队绘制准备提示）。
func preparing() -> bool:
	return mode == "crossfire" and phase == "prepare"
