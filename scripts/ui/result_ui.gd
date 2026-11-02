extends CanvasLayer
## 结算面板：本局数据 + 词条列表 + 重开
## 依赖：GameDirector 在 died 时调用 show_result(stats)

signal restart_requested

var _root: Control = null
var _bg: ColorRect = null
var _title: Label = null
var _stats: Label = null
var _perk_list: Label = null
var _btn: Button = null
var _visible_now: bool = false
var _prog: Node = null


## 由 arena 注入 Progression 节点，用于把词条 id 反查成中文名
func setup(prog: Node) -> void:
	_prog = prog


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_build()
	hide_result()
	restart_requested.connect(_on_restart_requested)


func _build() -> void:
	_root = Control.new()
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(_root)

	_bg = ColorRect.new()
	_bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	_bg.color = Color(0.02, 0.02, 0.04, 0.88)
	_root.add_child(_bg)

	_title = Label.new()
	_title.text = "道消身殒"
	_title.position = Vector2(860, 180)
	_title.add_theme_font_size_override("font_size", 48)
	_root.add_child(_title)

	_stats = Label.new()
	_stats.position = Vector2(760, 300)
	_stats.add_theme_font_size_override("font_size", 22)
	_root.add_child(_stats)

	_perk_list = Label.new()
	_perk_list.position = Vector2(760, 430)
	_perk_list.add_theme_font_size_override("font_size", 18)
	_root.add_child(_perk_list)

	_btn = Button.new()
	_btn.text = "再入轮回  [R]"
	_btn.position = Vector2(860, 700)
	_btn.size = Vector2(200, 60)
	_btn.pressed.connect(func(): restart_requested.emit())
	_root.add_child(_btn)


func show_result(stats: Dictionary) -> void:
	var t: float = float(stats.get("time", 0.0))
	var mm: int = int(t) / 60
	var ss: int = int(t) % 60
	_stats.text = "存活  %02d:%02d\n击杀  %d\n境界  %s · Lv%d" % [
		mm, ss,
		int(stats.get("kills", 0)),
		String(stats.get("realm", "练气")),
		int(stats.get("level", 1)),
	]

	var lines: Array[String] = []
	var perks: Dictionary = stats.get("perks", {})
	for pid in perks:
		var s: int = int(perks[pid])
		var nm: String = String(pid)
		for d in _prog.PERK_DEFS:
			if String(d["id"]) == String(pid):
				nm = String(d["name"])
				break
		lines.append("· %s ×%d" % [nm, s])
	_perk_list.text = "\n".join(lines) if lines.size() > 0 else "（未获得词条）"

	_root.visible = true
	_visible_now = true
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func hide_result() -> void:
	_root.visible = false
	_visible_now = false
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _on_restart_requested() -> void:
	hide_result()
	get_tree().reload_current_scene()


func _input(event: InputEvent) -> void:
	if not _visible_now:
		return
	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_R:
			restart_requested.emit()
