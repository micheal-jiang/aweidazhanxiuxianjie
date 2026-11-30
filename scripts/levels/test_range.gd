extends "res://scripts/levels/arena.gd"
## 武器测试场：不动的靶子 + 两把武器同时装备 + 逐把掷骰升级 + 实时数值。
##
## 不走选角、不走抽卡 —— 升级直接掷骰后应用，方便连续点。
## 靶子血量 1e6（float32 下 1e12 会让 12 点伤害体现不出来），EnemyManager.frozen 冻住移动。

const DUMMY_HP: float = 1e6
const DUMMY_DIST: float = 8.0

## 变速档位：0.25 起步，最高 4 倍
const SPEED_STEPS: Array = [0.25, 0.5, 0.75, 1.0, 1.5, 2.0, 3.0, 4.0]

## 可实时编辑的武器字段：[标签, 字段名, 步长, 最小, 最大]
const NUM_FIELDS: Array = [
	["伤害", "damage", 0.5, 0.0, 999.0],
	["冷却（秒）", "cooldown", 0.05, 0.05, 10.0],
	["弹速", "speed", 0.5, 1.0, 80.0],
	["爆炸半径", "blast_radius", 0.1, 0.0, 20.0],
	["射程", "max_range", 1.0, 1.0, 60.0],
	["弹体数", "projectile_count", 1.0, 1.0, 10.0],
]

## 两个武器槽。空 StringName = 空槽。A 固定装，B 可选。
var _weapon_ids: Array = [&"firestaff", &""]
## 右侧数值面板当前编辑哪一把（0 = A，1 = B）
var _edit_slot: int = 0

var _ui: Control = null
var _pick_a: OptionButton = null
var _pick_b: OptionButton = null
var _info: Label = null
var _log: Label = null
var _speed_label: Label = null
var _pause_btn: Button = null
var _slot_btns: Array = []
var _spins: Dictionary = {}


func _ready() -> void:
	await super._ready()

	# ⚠️ 必须先彻底关掉刷怪，再开局。
	# set_process(false) 挡不住 start_match() 之后的刷怪（实测剩 12 只），
	# 用 process_mode = DISABLED 才真的停。
	$SpawnDirector.process_mode = Node.PROCESS_MODE_DISABLED
	$EnemyManager.frozen = true
	$EnemyManager.visible = false

	# 走选角的正常入口：_on_pick 会先 hide_ui() 再 emit picked，
	# 直接调 _on_character_picked 会绕过隐藏，选角界面一直盖在屏幕上。
	select_ui._on_pick("sir_oofie")
	hud.announce("")
	get_tree().paused = false

	$EnemyManager.clear_all()

	var fwd := Vector3(-sin(_yaw_of_player()), 0.0, -cos(_yaw_of_player()))
	$EnemyManager.spawn(player.global_position + fwd * DUMMY_DIST, DUMMY_HP)
	$EnemyManager.visible = true

	_rebuild_weapons()
	_build_ui()


func _yaw_of_player() -> float:
	return float(player.get("_yaw"))


# ================================================================
#  武器槽
# ================================================================

## slot 越界或空槽返回 null
func _weapon_at(slot: int) -> WeaponBase:
	var arr: Array = weapons.slots()
	if slot < 0 or slot >= arr.size():
		return null
	return arr[slot] as WeaponBase


## 按 _weapon_ids 重建全部武器（等级和词条一起归零）
func _rebuild_weapons() -> void:
	weapons.clear_all()
	for id in _weapon_ids:
		if id == &"":
			continue
		var src: WeaponDef = progression.weapon_def(id)
		if src == null:
			push_error("[武器测试场] 武器不存在: %s" % id)
			continue
		# ⚠️ 必须复制一份。progression.weapon_def() 返回的是共享资源，
		# 右侧面板改字段改的就是它 —— 不复制的话「重置」恢复不了原始数值。
		weapons.equip(src.duplicate() as WeaponDef)


func _set_weapon(slot: int, id: StringName) -> void:
	_weapon_ids[slot] = id
	_rebuild_weapons()
	# 编辑目标指向的槽空了就退回 A
	if _weapon_at(_edit_slot) == null:
		_edit_slot = 0
	_refresh()


## 掷一次骰并立刻应用到指定槽（不走三选一）
func _level_up(slot: int) -> void:
	var w: WeaponBase = _weapon_at(slot)
	if w == null:
		_log_text("槽 %s 是空的" % ("A" if slot == 0 else "B"))
		return
	if w.level >= w.def.max_level:
		_log_text("%s 已满级（%d/%d）" % [w.def.display_name, w.level, w.def.max_level])
		_refresh()
		return

	var r: Dictionary = w.roll_upgrade()
	var mult: float = float(r["mult"])
	var u: WeaponUpgrade = r["upgrade"]
	var tag := "白"
	if mult >= 3.0:
		tag = "红"
	elif mult >= 2.0:
		tag = "蓝"

	w.apply_roll(u, mult)

	var parts: Array = ["基础伤害 +%.1f" % (WeaponBase.BASE_DAMAGE_STEP * mult)]
	if u != null:
		if u.op == "add":
			parts.append("%s +%.2f" % [u.title, u.value * mult])
		else:
			parts.append("%s ×%.2f" % [u.title, 1.0 + u.value * mult])
	_log_text("[%s %s %.2f×] %s" % [
		"A" if slot == 0 else "B", tag, mult, " / ".join(parts)])
	_refresh()


## 重置：两把武器全部重建，等级和词条归零
func _reset() -> void:
	_rebuild_weapons()
	_edit_slot = 0
	_log_text("已重置：两把武器都回到 1 级，词条清零")
	_refresh()


func _refresh() -> void:
	if _info == null:
		return
	var lines: Array = []
	for slot in range(2):
		var w: WeaponBase = _weapon_at(slot)
		var tag: String = "A" if slot == 0 else "B"
		if w == null:
			lines.append("%s：（空）" % tag)
			lines.append("")
			continue
		lines.append("%s  %s  Lv%d/%d" % [tag, w.def.display_name, w.level, w.def.max_level])
		lines.append("   伤害 %.1f  冷却 %.2f 秒" % [w.damage(), w.cooldown()])
		lines.append("   弹体 %d  弹速 %.1f  爆炸 %.2f" % [
			w.count(), w.speed_value(), w.blast_value()])
		var ups: Array = []
		for u in w.def.upgrades:
			if w.upgrade_level(u.id) > 0:
				ups.append("%s%d" % [u.title, w.upgrade_level(u.id)])
		if not ups.is_empty():
			lines.append("   词条：" + " ".join(ups))
		lines.append("")
	_info.text = "\n".join(lines)
	_sync_spins()


func _log_text(s: String) -> void:
	if _log != null:
		_log.text = s


# ================================================================
#  暂停 / 变速
# ================================================================

func _toggle_pause() -> void:
	var now: bool = not get_tree().paused
	get_tree().paused = now
	_pause_btn.text = "继续" if now else "暂停"
	_sync_speed_label()


func _step_speed(dir: int) -> void:
	var cur: float = Engine.time_scale
	var idx := 0
	var best := 1e9
	for i in SPEED_STEPS.size():
		var d: float = absf(float(SPEED_STEPS[i]) - cur)
		if d < best:
			best = d
			idx = i
	idx = clampi(idx + dir, 0, SPEED_STEPS.size() - 1)
	Engine.time_scale = float(SPEED_STEPS[idx])
	_sync_speed_label()


func _sync_speed_label() -> void:
	if _speed_label == null:
		return
	var tail := "（已暂停）" if get_tree().paused else ""
	_speed_label.text = "速度 %.2f×%s" % [Engine.time_scale, tail]


## 退出测试场时把时间倍速还原，否则整套游戏都会变慢
func _exit_tree() -> void:
	Engine.time_scale = 1.0


# ================================================================
#  UI
# ================================================================

func _build_ui() -> void:
	var layer := CanvasLayer.new()
	layer.layer = 20
	# 暂停时 UI 必须还能点，否则按了暂停就再也恢复不了
	layer.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(layer)

	_ui = Control.new()
	_ui.set_anchors_preset(Control.PRESET_FULL_RECT)
	_ui.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(_ui)

	var panel := ColorRect.new()
	panel.position = Vector2(24, 24)
	panel.size = Vector2(400, 640)
	panel.color = Color(0.04, 0.05, 0.07, 0.88)
	_ui.add_child(panel)

	var title := Label.new()
	title.text = "武器测试场"
	title.position = Vector2(24, 12)
	title.size = Vector2(340, 34)
	title.add_theme_font_size_override("font_size", 24)
	title.add_theme_color_override("font_color", Color(1.0, 0.86, 0.45))
	panel.add_child(title)

	_pick_a = _make_weapon_pick(panel, "武器 A", 52,
		func(id: StringName) -> void: _set_weapon(0, id))
	_pick_b = _make_weapon_pick(panel, "武器 B", 94,
		func(id: StringName) -> void: _set_weapon(1, id))

	_make_btn(panel, "升级 A（掷骰）", Vector2(16, 140), Vector2(176, 40),
		func() -> void: _level_up(0))
	_make_btn(panel, "升级 B（掷骰）", Vector2(200, 140), Vector2(176, 40),
		func() -> void: _level_up(1))
	_make_btn(panel, "重置", Vector2(16, 190), Vector2(360, 38), _reset)

	_pause_btn = _make_btn(panel, "暂停", Vector2(16, 238), Vector2(360, 38), _toggle_pause)
	_make_btn(panel, "减速 −", Vector2(16, 286), Vector2(176, 38),
		func() -> void: _step_speed(-1))
	_make_btn(panel, "加速 ＋", Vector2(200, 286), Vector2(176, 38),
		func() -> void: _step_speed(1))

	_speed_label = Label.new()
	_speed_label.position = Vector2(16, 334)
	_speed_label.size = Vector2(360, 26)
	_speed_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_speed_label.add_theme_font_size_override("font_size", 17)
	_speed_label.add_theme_color_override("font_color", Color(0.75, 0.90, 0.75))
	panel.add_child(_speed_label)
	_sync_speed_label()

	_info = Label.new()
	_info.position = Vector2(16, 368)
	_info.size = Vector2(368, 180)
	_info.add_theme_font_size_override("font_size", 15)
	_info.add_theme_color_override("font_color", Color(0.88, 0.92, 1.0))
	panel.add_child(_info)

	_log = Label.new()
	_log.position = Vector2(16, 556)
	_log.size = Vector2(368, 70)
	_log.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_log.add_theme_font_size_override("font_size", 14)
	_log.add_theme_color_override("font_color", Color(0.72, 0.86, 0.72))
	panel.add_child(_log)

	_build_number_panel(_ui)
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE

	_sync_pick(_pick_a, _weapon_ids[0])
	_sync_pick(_pick_b, _weapon_ids[1])
	_refresh()


func _make_btn(parent: Control, text: String, pos: Vector2, size: Vector2, cb: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.position = pos
	b.size = size
	b.add_theme_font_size_override("font_size", 17)
	b.pressed.connect(cb)
	parent.add_child(b)
	return b


## 武器下拉。第一项是「（无）」，B 槽用来清空。
func _make_weapon_pick(parent: Control, label_text: String, y: float, cb: Callable) -> OptionButton:
	var lab := Label.new()
	lab.text = label_text
	lab.position = Vector2(16, y + 4)
	lab.size = Vector2(70, 28)
	lab.add_theme_font_size_override("font_size", 16)
	parent.add_child(lab)

	var pick := OptionButton.new()
	pick.position = Vector2(88, y)
	pick.size = Vector2(288, 34)
	pick.add_theme_font_size_override("font_size", 15)
	pick.add_item("（无）", 0)
	pick.set_item_metadata(0, &"")
	var dir := DirAccess.open("res://config/weapons")
	var names: Array = []
	for f in dir.get_files():
		if f.ends_with(".tres"):
			names.append(f)
	names.sort()
	var idx := 1
	for f in names:
		var wd: WeaponDef = load("res://config/weapons/" + f)
		if wd == null:
			continue
		pick.add_item("%s (%s)" % [wd.display_name, wd.id], idx)
		pick.set_item_metadata(idx, wd.id)
		idx += 1
	pick.item_selected.connect(func(i: int) -> void: cb.call(pick.get_item_metadata(i)))
	parent.add_child(pick)
	return pick


func _sync_pick(pick: OptionButton, id: StringName) -> void:
	if pick == null:
		return
	for i in pick.item_count:
		if pick.get_item_metadata(i) == id:
			pick.select(i)
			return


## 右侧数值面板：顶部 A / B 切换编辑对象
func _build_number_panel(parent: Control) -> void:
	var panel := ColorRect.new()
	panel.position = Vector2(444, 24)
	panel.size = Vector2(300, 340)
	panel.color = Color(0.04, 0.05, 0.07, 0.88)
	parent.add_child(panel)

	var title := Label.new()
	title.text = "武器数值（实时）"
	title.position = Vector2(16, 12)
	title.size = Vector2(180, 30)
	title.add_theme_font_size_override("font_size", 19)
	title.add_theme_color_override("font_color", Color(1.0, 0.86, 0.45))
	panel.add_child(title)

	for slot in range(2):
		var b := Button.new()
		b.text = "A" if slot == 0 else "B"
		b.position = Vector2(196 + slot * 48, 8)
		b.size = Vector2(44, 32)
		b.toggle_mode = true
		b.add_theme_font_size_override("font_size", 17)
		b.pressed.connect(func() -> void: _set_edit_slot(slot))
		panel.add_child(b)
		_slot_btns.append(b)

	var y := 52
	for row in NUM_FIELDS:
		var lab := Label.new()
		lab.text = String(row[0])
		lab.position = Vector2(16, y + 5)
		lab.size = Vector2(120, 26)
		lab.add_theme_font_size_override("font_size", 15)
		panel.add_child(lab)

		var sb := SpinBox.new()
		sb.position = Vector2(140, y)
		sb.size = Vector2(144, 32)
		sb.step = float(row[2])
		sb.min_value = float(row[3])
		sb.max_value = float(row[4])
		sb.add_theme_font_size_override("font_size", 15)
		var field := String(row[1])
		sb.value_changed.connect(func(v: float) -> void:
			var w: WeaponBase = _weapon_at(_edit_slot)
			if w == null:
				return
			w.def.set(field, v)
			_refresh())
		panel.add_child(sb)
		_spins[field] = sb
		y += 40

	_sync_slot_buttons()


func _set_edit_slot(slot: int) -> void:
	if _weapon_at(slot) == null:
		_log_text("槽 %s 是空的，没有可编辑的武器" % ("A" if slot == 0 else "B"))
		_sync_slot_buttons()
		return
	_edit_slot = slot
	_sync_slot_buttons()
	_sync_spins()


func _sync_slot_buttons() -> void:
	for i in _slot_btns.size():
		(_slot_btns[i] as Button).button_pressed = (i == _edit_slot)


## 把面板上的数字刷成当前编辑武器的值（不触发 value_changed）
func _sync_spins() -> void:
	var w: WeaponBase = _weapon_at(_edit_slot)
	if w == null:
		return
	for row in NUM_FIELDS:
		var field := String(row[1])
		var sb: SpinBox = _spins.get(field)
		if sb != null:
			sb.set_value_no_signal(float(w.def.get(field)))
	_sync_slot_buttons()
