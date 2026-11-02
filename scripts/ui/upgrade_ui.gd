extends CanvasLayer
## 升级 3 选 1 卡牌 UI
##
## 关键：本节点 process_mode = PROCESS_MODE_ALWAYS，
##      因此在 get_tree().paused = true 时仍能接收输入与渲染。
##
## 操作：鼠标点击卡牌，或按 1 / 2 / 3

signal picked(idx: int)

const CARD_W: float = 300.0
const CARD_H: float = 380.0
const GAP: float = 28.0

var _root: Control = null
var _bg: ColorRect = null
var _cards: Array = []
var _choices: Array = []
var _visible_now: bool = false
var _prog: Node = null


## 由 arena 注入 Progression 节点，用于读取已有词条层数
func setup(prog: Node) -> void:
	_prog = prog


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

	var total := CARD_W * 3.0 + GAP * 2.0
	var start_x := (1920.0 - total) * 0.5
	var top := (1080.0 - CARD_H) * 0.5

	for i in range(3):
		var b := Button.new()
		b.position = Vector2(start_x + float(i) * (CARD_W + GAP), top)
		b.size = Vector2(CARD_W, CARD_H)
		b.mouse_filter = Control.MOUSE_FILTER_STOP
		var idx: int = i
		b.pressed.connect(func(): _on_pick(idx))
		_root.add_child(b)
		_cards.append(b)


func show_ui(choices: Array) -> void:
	_choices = choices
	for i in range(_cards.size()):
		var b: Button = _cards[i]
		if i < choices.size():
			var d: Dictionary = choices[i]
			var stacks: int = 0
			if _prog != null:
				stacks = _prog.perk_stacks(String(d["id"]))
			var stack_txt := ""
			if stacks > 0:
				stack_txt = "\n（已有 %d/%d 层）" % [stacks, int(d.get("max", 5))]
			b.text = "%s\n\n%s%s\n\n[ %d ]" % [String(d["name"]), String(d["desc"]), stack_txt, i + 1]
			b.visible = true
		else:
			b.visible = false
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


func _on_pick(idx: int) -> void:
	if not _visible_now:
		return
	# 必须先把卡牌和遮罩收起来，再发信号。
	# 因为 picked -> arena._on_upgrade_picked -> game_director.confirm_upgrade()
	# 里会 _set_state(PLAYING) 把 get_tree().paused 解掉；只要这里没隐藏，
	# 卡牌就会一直留在屏幕上。
	hide_ui()
	picked.emit(idx)


func get_choices() -> Array:
	return _choices
