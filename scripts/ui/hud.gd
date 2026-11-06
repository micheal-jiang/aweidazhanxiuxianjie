extends CanvasLayer
## HUD：血条 / 经验条 / 等级与境界 / 神通 CD / 性能计数
## 依赖：Progression（autoload 或手动传入）

const BAR_W: float = 320.0
const BAR_H: float = 14.0

var _prog: Node = null
var _player: Node3D = null
var _skill: Node = null
var _hp_bar: ProgressBar = null
var _exp_bar: ProgressBar = null
var _lv_label: Label = null
var _cd_label: Label = null
var _perf_label: Label = null
var _t: float = 0.0


func setup(prog: Node, player: Node3D, skill: Node) -> void:
	_prog = prog
	_player = player
	_skill = skill
	_build()


func _build() -> void:
	# 血条（左下）
	_hp_bar = ProgressBar.new()
	_hp_bar.position = Vector2(20, 620)
	_hp_bar.size = Vector2(BAR_W, BAR_H)
	_hp_bar.max_value = 100.0
	_hp_bar.show_percentage = false
	add_child(_hp_bar)

	var hp_lb := Label.new()
	hp_lb.text = "气血"
	hp_lb.position = Vector2(20, 598)
	add_child(hp_lb)

	# 经验条（底部居中偏左）
	_exp_bar = ProgressBar.new()
	_exp_bar.position = Vector2(20, 650)
	_exp_bar.size = Vector2(BAR_W, BAR_H)
	_exp_bar.max_value = 100.0
	_exp_bar.show_percentage = false
	add_child(_exp_bar)

	var exp_lb := Label.new()
	exp_lb.text = "灵力"
	exp_lb.position = Vector2(20, 668)
	add_child(exp_lb)

	# 等级与境界（左上）
	_lv_label = Label.new()
	_lv_label.position = Vector2(20, 14)
	_lv_label.add_theme_font_size_override("font_size", 20)
	add_child(_lv_label)

	# 神通 CD（右下）
	_cd_label = Label.new()
	_cd_label.position = Vector2(1560, 620)
	_cd_label.add_theme_font_size_override("font_size", 18)
	add_child(_cd_label)

	# 性能（右上）
	_perf_label = Label.new()
	_perf_label.position = Vector2(1560, 14)
	_perf_label.add_theme_font_size_override("font_size", 16)
	add_child(_perf_label)


func _process(delta: float) -> void:
	if _prog == null or _player == null:
		return

	_hp_bar.max_value = float(_prog.max_hp)
	_hp_bar.value = float(_prog.hp)

	_exp_bar.max_value = float(_prog.exp_to_next)
	_exp_bar.value = float(_prog.exp_current)

	_lv_label.text = "%s · Lv%d" % [_prog.realm_name, _prog.level]

	var w = _player.weapon
	_cd_label.text = "御剑 %.1f   神通 %.1f" % [
		maxf(0.0, float(w._cd)), float(_skill.cooldown_left())]

	_t += delta
	if _t >= 0.25:
		_t = 0.0
		var fps := Engine.get_frames_per_second()
		var draws := RenderingServer.get_rendering_info(
			RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME
		)
		var alive := 0
		if _player._mgr != null and _player._mgr.has_method("alive_count"):
			alive = int(_player._mgr.alive_count())
		_perf_label.text = "FPS %.0f | Draws %d | 敌 %d" % [fps, draws, alive]
