extends CanvasLayer
## HUD：气血 / 护盾 / 经验 / 等级境界 / 武器栏 / 性能计数

const BAR_W: float = 320.0
const BAR_H: float = 14.0

var _prog: Node = null
var _player: Node3D = null
var _weapons: Node = null
var _hp_bar: ProgressBar = null
var _shield_bar: ProgressBar = null
var _exp_bar: ProgressBar = null
var _lv_label: Label = null
var _stage_label: Label = null
var _hp_text: Label = null
var _gold_label: Label = null
var _weapon_label: Label = null
var _perf_label: Label = null
var _announce: Label = null
var _announce_t: float = 0.0
var _t: float = 0.0


func setup(prog: Node, player: Node3D, weapons: Node) -> void:
	_prog = prog
	_player = player
	_weapons = weapons
	_build()


func _build() -> void:
	_hp_bar = _bar(Vector2(20, 620), Color(0.72, 0.16, 0.14))
	# 护盾条窄一点，压在血条上方 —— 和血条同宽同高会互相盖住
	_shield_bar = _bar(Vector2(20, 606), Color(0.28, 0.55, 0.92))
	_shield_bar.size = Vector2(BAR_W, 6.0)
	_exp_bar = _bar(Vector2(20, 650), Color(0.35, 0.70, 0.42))

	_label("气血", Vector2(20, 598), 16)
	_hp_text = _label("", Vector2(348, 616), 16)
	_label("灵力", Vector2(20, 668), 16)
	_lv_label = _label("", Vector2(20, 14), 20)
	_stage_label = _label("", Vector2(20, 44), 18)
	_weapon_label = _label("", Vector2(20, 690), 15)
	_gold_label = _label("", Vector2(20, 716), 17)
	_perf_label = _label("", Vector2(1500, 14), 16)

	# 屏幕中上方的播报（Boss 来袭 / 神龛完成）
	_announce = _label("", Vector2(760, 150), 40)
	_announce.add_theme_color_override("font_color", Color(1.0, 0.82, 0.35))
	_announce.modulate.a = 0.0


## 屏幕中上方播报，3 秒淡出
func announce(text: String) -> void:
	_announce.text = text
	_announce_t = 3.0
	_announce.modulate.a = 1.0


func _bar(pos: Vector2, color: Color) -> ProgressBar:
	var b := ProgressBar.new()
	b.position = pos
	b.size = Vector2(BAR_W, BAR_H)
	b.max_value = 100.0
	b.show_percentage = false
	var sb := StyleBoxFlat.new()
	sb.bg_color = color
	b.add_theme_stylebox_override("fill", sb)
	add_child(b)
	return b


func _label(text: String, pos: Vector2, size: int) -> Label:
	var l := Label.new()
	l.text = text
	l.position = pos
	l.add_theme_font_size_override("font_size", size)
	add_child(l)
	return l


func _process(delta: float) -> void:
	if _prog == null or _player == null:
		return

	if _announce_t > 0.0:
		_announce_t -= delta
		_announce.modulate.a = clampf(_announce_t, 0.0, 1.0)

	var max_hp: float = float(_prog.stat(&"max_hp"))
	var max_shield: float = float(_prog.stat(&"shield"))
	_hp_bar.max_value = max_hp
	_hp_bar.value = float(_prog.hp)
	# 护盾条：按护盾上限（不是血上限）算比例
	_shield_bar.max_value = maxf(max_shield, 1.0)
	_shield_bar.value = float(_prog.shield)
	_shield_bar.visible = max_shield > 0.0
	_hp_text.text = "%d / %d   盾 %d" % [
		int(round(float(_prog.hp))), int(round(max_hp)), int(round(float(_prog.shield)))]

	_exp_bar.max_value = float(_prog.exp_to_next)
	_exp_bar.value = float(_prog.exp_current)
	_lv_label.text = "%s · Lv%d" % [_prog.realm_name, _prog.level]

	var st: float = float(_prog.stage_time)
	_stage_label.text = "第 %d 关 · %02d:%02d" % [
		int(_prog.stage), int(st / 60.0), int(fmod(st, 60.0))]

	if _weapons != null:
		var parts: Array = []
		for w in _weapons.owned():
			parts.append("%s Lv%d" % [w["name"], int(w["level"])])
		_weapon_label.text = " · ".join(parts)

	_gold_label.text = "金币 %d" % int(_prog.gold)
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
		# 地形高度：换地形之后靠这一行确认到底加载的是哪一份数据
		_perf_label.text = "FPS %.0f | Draws %d | 敌 %d | 地 %.1f" % [
			fps, draws, alive, _player.global_position.y]
