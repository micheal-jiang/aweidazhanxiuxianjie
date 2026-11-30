extends CanvasLayer
## 升级 N 选 1 卡牌 UI
##
## 关键：本节点 process_mode = PROCESS_MODE_ALWAYS，
##      因此在 get_tree().paused = true 时仍能接收输入与渲染。
##
## 操作：鼠标点击卡牌，或按 1 / 2 / 3 / 4
##
## 牌数由 Progression.roll_choices() 决定（「凝神」会给到 4 张），
## 所以按钮固定建 MAX_CARDS 个，显示时按实际数量重新居中排布。

signal picked(idx: int)

const CARD_W: float = 300.0
const CARD_H: float = 380.0
const GAP: float = 28.0
const MAX_CARDS: int = 4

var _root: Control = null
var _bg: ColorRect = null
var _cards: Array = []
var _choices: Array = []
var _visible_now: bool = false
var _prog: Node = null


## 由 arena 注入 Progression，用于读取已有牌等级
func setup(prog: Node) -> void:
	_prog = prog


## 稀有度配色。整张牌（背景 + 边框）按这个上色。
const RARITY_BG := {
	"common": Color(0.90, 0.90, 0.86),
	"rare": Color(0.22, 0.40, 0.80),
	"epic": Color(0.78, 0.19, 0.17),
	"legendary": Color(0.84, 0.60, 0.14),
}


## 按稀有度生成整张牌的样式（正常 / 悬停 / 按下）
func _style_for(rarity: String, bright: float) -> StyleBoxFlat:
	var base: Color = RARITY_BG.get(rarity, RARITY_BG["common"])
	var sb := StyleBoxFlat.new()
	sb.bg_color = base.lightened(bright)
	sb.border_color = base.darkened(0.35)
	sb.set_border_width_all(4)
	sb.set_corner_radius_all(14)
	sb.content_margin_left = 18
	sb.content_margin_right = 18
	sb.content_margin_top = 16
	sb.content_margin_bottom = 16
	return sb


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_build()
	hide_ui()


func _build() -> void:
	_root = Control.new()
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_root)

	_bg = ColorRect.new()
	_bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	_bg.color = Color(0.0, 0.0, 0.0, 0.62)
	_root.add_child(_bg)

	for i in range(MAX_CARDS):
		var b := Button.new()
		b.size = Vector2(CARD_W, CARD_H)
		b.mouse_filter = Control.MOUSE_FILTER_STOP
		var idx: int = i
		b.pressed.connect(func(): _on_pick(idx))
		_root.add_child(b)
		_cards.append(b)


func show_ui(choices: Array) -> void:
	_choices = choices
	var n: int = choices.size()
	var total: float = CARD_W * float(n) + GAP * float(n - 1)
	var start_x: float = (1920.0 - total) * 0.5
	var top: float = (1080.0 - CARD_H) * 0.5

	for i in range(_cards.size()):
		var b: Button = _cards[i]
		if i >= n:
			b.visible = false
			continue
		var c: CardDef = choices[i]
		var lv: int = 0
		if _prog != null:
			lv = _prog.perk_stacks(String(c.id))
		var lv_txt: String = ""
		if c.kind == "weapon_new":
			lv_txt = "新武器"
		elif c.kind == "weapon_up":
			# 淬炼牌是掷骰生成的一次性结果，价值全在标题（倍率）和描述（数值）里
			lv_txt = ""
		else:
			lv_txt = "第 1 级" if lv == 0 else "升到 %d 级（上限 %d）" % [lv + 1, c.max_level]
		b.position = Vector2(start_x + float(i) * (CARD_W + GAP), top)
		b.text = "%s\n\n%s\n\n%s\n\n[ %d ]" % [String(c.title), String(c.desc), lv_txt, i + 1]

		# 整张牌按稀有度上色
		var rar: String = c.rarity if c.rarity != "" else "common"
		b.add_theme_stylebox_override("normal", _style_for(rar, 0.0))
		b.add_theme_stylebox_override("hover", _style_for(rar, 0.10))
		b.add_theme_stylebox_override("pressed", _style_for(rar, -0.10))
		# 深底用白字，浅底（白卡）用黑字
		var fc: Color = Color(1, 1, 1) if rar != "common" else Color(0.10, 0.10, 0.12)
		for state in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color"]:
			b.add_theme_color_override(state, fc)
		b.visible = true
	_visible_now = true
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func hide_ui() -> void:
	_visible_now = false
	for b in _cards:
		b.visible = false
	_bg.visible = false
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _input(event: InputEvent) -> void:
	if not _visible_now:
		return
	if event is InputEventKey and event.pressed and not event.echo:
		match event.keycode:
			KEY_1: _on_pick(0)
			KEY_2: _on_pick(1)
			KEY_3: _on_pick(2)
			KEY_4: _on_pick(3)


func _on_pick(idx: int) -> void:
	if not _visible_now or idx >= _choices.size():
		return
	# 必须先把卡牌和遮罩收起来，再发信号。
	# 因为 picked -> arena._on_upgrade_picked -> game_director.confirm_upgrade()
	# 里会 _set_state(PLAYING) 把 get_tree().paused 解掉；只要这里没隐藏，
	# 卡牌就会一直留在屏幕上。
	hide_ui()
	picked.emit(idx)


func get_choices() -> Array:
	return _choices
