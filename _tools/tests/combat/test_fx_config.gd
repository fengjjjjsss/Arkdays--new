## =============================================================================
## test_fx_config.gd — 特效数值外置（resources/fx/*.tres）的无漂移守护
## =============================================================================
## 为什么需要它：ShockwaveFx 的 9 个旋钮从脚本内的 const 搬到了
## resources/fx/shockwave.tres，前提是「逐帧表现不变」。但两份数值此后可以
## 各自被改（脚本里的默认值 vs 资源里的值），一旦不等，「挂了配置」与
## 「没挂配置」两条路径就会画出不同的帧 —— 这种漂移没有任何编译期检查能
## 发现，只能靠测试锁住。
##
## 四条不变量：
##   1. 无漂移：资源里每个值 == 脚本内默认值
##   2. 生效：挂了配置时 _apply_config() 把资源值读进成员变量
##   3. 回退：没挂配置时 _apply_config() 是空操作（保持脚本默认值）
##   4. 自动：_ready() 自己会套用配置（Player 只 set 不手动调）
## =============================================================================
extends SceneTree

const FX_SCRIPT: Script = preload("res://scene/effects/shockwave_fx.gd")
const FX_CONFIG: FxConfig = preload("res://resources/fx/shockwave.tres")

var _checks: int = 0
var _failures: int = 0


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	# ---- 1. 无漂移：资源值 == 脚本内默认值 ----
	var defaults: Node2D = FX_SCRIPT.new() as Node2D
	_expect(defaults != null, "shockwave_fx.gd 可实例化")
	if defaults == null:
		_finish()
		return

	_expect(FX_CONFIG is FxConfig, "shockwave.tres 的脚本是 FxConfig")
	_expect(defaults.get("config") == null, "未挂配置时 config 为空（回退路径的前提）")

	var d_duration: float = float(defaults.get("duration"))
	var d_pop: float = float(defaults.get("pop_ratio"))
	var d_rw: int = int(defaults.get("ring_width"))
	var d_rwp: int = int(defaults.get("ring_width_pop"))
	var d_sl: int = int(defaults.get("spoke_length"))
	var d_sw: int = int(defaults.get("spoke_width"))
	var d_ring: Color = defaults.get("ring_color") as Color
	var d_hi: Color = defaults.get("ring_highlight") as Color
	var d_core: Color = defaults.get("core_color") as Color

	_expect(is_equal_approx(FX_CONFIG.duration, d_duration),
		"duration 资源=%.4f 默认=%.4f" % [FX_CONFIG.duration, d_duration])
	_expect(is_equal_approx(FX_CONFIG.pop_ratio, d_pop),
		"pop_ratio 资源=%.4f 默认=%.4f" % [FX_CONFIG.pop_ratio, d_pop])
	_expect(FX_CONFIG.ring_width == d_rw,
		"ring_width 资源=%d 默认=%d" % [FX_CONFIG.ring_width, d_rw])
	_expect(FX_CONFIG.ring_width_pop == d_rwp,
		"ring_width_pop 资源=%d 默认=%d" % [FX_CONFIG.ring_width_pop, d_rwp])
	_expect(FX_CONFIG.spoke_length == d_sl,
		"spoke_length 资源=%d 默认=%d" % [FX_CONFIG.spoke_length, d_sl])
	_expect(FX_CONFIG.spoke_width == d_sw,
		"spoke_width 资源=%d 默认=%d" % [FX_CONFIG.spoke_width, d_sw])
	_expect(FX_CONFIG.ring_color.is_equal_approx(d_ring),
		"ring_color 资源=%s 默认=%s" % [FX_CONFIG.ring_color, d_ring])
	_expect(FX_CONFIG.ring_highlight.is_equal_approx(d_hi),
		"ring_highlight 资源=%s 默认=%s" % [FX_CONFIG.ring_highlight, d_hi])
	_expect(FX_CONFIG.core_color.is_equal_approx(d_core),
		"core_color 资源=%s 默认=%s" % [FX_CONFIG.core_color, d_core])
	defaults.free()

	# ---- 2. 生效：挂上配置后 _apply_config() 把资源值读进成员 ----
	var wired: Node2D = FX_SCRIPT.new() as Node2D
	wired.set("config", FX_CONFIG)
	wired.call("_apply_config")
	_expect(is_equal_approx(float(wired.get("duration")), FX_CONFIG.duration), "挂配置后 duration 来自资源")
	_expect(is_equal_approx(float(wired.get("pop_ratio")), FX_CONFIG.pop_ratio), "挂配置后 pop_ratio 来自资源")
	_expect(int(wired.get("ring_width")) == FX_CONFIG.ring_width, "挂配置后 ring_width 来自资源")
	_expect(int(wired.get("ring_width_pop")) == FX_CONFIG.ring_width_pop, "挂配置后 ring_width_pop 来自资源")
	_expect(int(wired.get("spoke_length")) == FX_CONFIG.spoke_length, "挂配置后 spoke_length 来自资源")
	_expect(int(wired.get("spoke_width")) == FX_CONFIG.spoke_width, "挂配置后 spoke_width 来自资源")
	_expect((wired.get("ring_color") as Color).is_equal_approx(FX_CONFIG.ring_color),
		"挂配置后 ring_color 来自资源")
	_expect((wired.get("ring_highlight") as Color).is_equal_approx(FX_CONFIG.ring_highlight),
		"挂配置后 ring_highlight 来自资源")
	_expect((wired.get("core_color") as Color).is_equal_approx(FX_CONFIG.core_color),
		"挂配置后 core_color 来自资源")

	# ---- 2b. 换一个"和默认值不同"的配置，证明上面查的不是巧合 ----
	var altered: FxConfig = FxConfig.new()
	altered.duration = 0.9
	altered.ring_width = 7
	wired.set("config", altered)
	wired.call("_apply_config")
	_expect(is_equal_approx(float(wired.get("duration")), 0.9), "改了资源值后 duration 跟着变（不是停在默认）")
	_expect(int(wired.get("ring_width")) == 7, "改了资源值后 ring_width 跟着变")

	# ---- 3. 回退：拿掉配置后 _apply_config() 不改动任何成员 ----
	wired.set("config", null)
	var before: float = float(wired.get("duration"))
	wired.call("_apply_config")
	_expect(is_equal_approx(float(wired.get("duration")), before), "没挂配置时 _apply_config 不覆盖默认值")
	wired.free()

	# ---- 4. _ready() 自动套用（Player 只 set，不手动调 _apply_config） ----
	var in_tree: Node2D = FX_SCRIPT.new() as Node2D
	in_tree.set("config", FX_CONFIG)
	root.add_child(in_tree)
	await process_frame
	_expect(is_equal_approx(float(in_tree.get("duration")), FX_CONFIG.duration), "_ready() 自动套用配置")
	_expect(in_tree.is_in_group(&"shockwave_fx"), "_ready() 仍加入 shockwave_fx 分组")
	_expect(in_tree.z_index == 1, "_ready() 仍设 z_index=1（高于地面/力场，低于爆炸）")
	in_tree.queue_free()
	await process_frame

	_finish()


func _finish() -> void:
	print("FX_CONFIG_%s: %d checks, %d failures"
		% ["PASS" if _failures == 0 else "FAIL", _checks, _failures])
	quit(0 if _failures == 0 else 1)


func _expect(condition: bool, message: String) -> void:
	_checks += 1
	if not condition:
		_failures += 1
		push_error("FAIL: " + message)
