extends CanvasLayer
class_name CharacterSelect
## 开局选角。20 个修仙者摆成 5×4，点一个就开打。
##
## 为什么要有这一屏：角色是「起始武器 + 每级被动」，它是整局第一个也是影响最大的一次选择。
## 藏到检查器里去改，等于这一层设计根本不存在。
##
## 用 get_tree().paused = true 冻住全场，所以本节点必须 PROCESS_MODE_ALWAYS。
## 注意：暂停期间 player / progression / spawn_director 全停，
## 但开局那只精英已经在 setup 里刷出来了，它会站在原地看着你选。

signal picked(character_id: String)

## 测试用武器。空 = 跟随角色自带的 start_weapon。
## 由右上角的下拉框设置，进游戏前选好，arena 会强制装备它。
var selected_weapon: StringName = &""

const DIR: String = "res://config/characters"
const WEAPON_DIR: String = "res://config/weapons"
const COLS: int = 5
const CARD_W: float = 336.0
const CARD_H: float = 176.0
const GAP: float = 14.0
const TOP: float = 150.0

var _root: Control = null
var _title: Label = null
var _silver: Label = null
var _buttons: Array = []
var _meta: MetaSave = null
## 卡牌按这个顺序建，和 _buttons 一一对应，刷新文字时不用重新扫目录
var _ids: Array = []
var _defs: Array = []
var _note_t: float = 0.0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_meta = MetaSave.load_or_new()
	_build()
	_load_cards()
	_refresh()
	open()


func _build() -> void:
	_root = Control.new()
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(_root)

	var bg := ColorRect.new()
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.color = Color(0.03, 0.035, 0.05, 0.96)
	_root.add_child(bg)

	_title = Label.new()
	_title.text = "选择你的修仙者"
	_title.position = Vector2(0, 62)
	_title.size = Vector2(1920, 60)
	_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_title.add_theme_font_size_override("font_size", 44)
	_title.add_theme_color_override("font_color", Color(1.0, 0.86, 0.45))
	_root.add_child(_title)

	var hint := Label.new()
	hint.text = "起始武器不同，每级成长不同。点一下直接开始。"
	hint.position = Vector2(0, 108)
	hint.size = Vector2(1920, 30)
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hint.add_theme_font_size_override("font_size", 18)
	hint.add_theme_color_override("font_color", Color(0.7, 0.75, 0.85))
	_root.add_child(hint)

	# 右上角银币余额 + 提示
	_silver = Label.new()
	_silver.position = Vector2(1500, 62)
	_silver.size = Vector2(400, 40)
	_silver.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_silver.add_theme_font_size_override("font_size", 24)
	_silver.add_theme_color_override("font_color", Color(0.82, 0.88, 1.0))
	_root.add_child(_silver)

	_build_weapon_picker()


## 武器测试下拉。列出 config/weapons/ 下所有配置，
## 选中后 arena 会强制装备这把枪，忽略角色的 start_weapon。
func _build_weapon_picker() -> void:
	var label := Label.new()
	label.text = "测试武器"
	label.position = Vector2(1500, 112)
	label.size = Vector2(120, 30)
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	label.add_theme_font_size_override("font_size", 18)
	label.add_theme_color_override("font_color", Color(0.7, 0.75, 0.85))
	_root.add_child(label)

	var pick := OptionButton.new()
	pick.position = Vector2(1640, 108)
	pick.size = Vector2(260, 36)
	pick.add_theme_font_size_override("font_size", 16)
	pick.add_item("跟随角色", 0)
	pick.set_item_metadata(0, &"")
	pick.item_selected.connect(func(i: int) -> void:
		selected_weapon = pick.get_item_metadata(i))

	var dir := DirAccess.open(WEAPON_DIR)
	if dir == null:
		push_error("[选角] 武器目录不存在: %s" % WEAPON_DIR)
		_root.add_child(pick)
		return
	var names: Array = []
	for f in dir.get_files():
		if f.ends_with(".tres"):
			names.append(f)
	names.sort()
	var idx := 1
	for f in names:
		var wd: WeaponDef = load(WEAPON_DIR + "/" + f)
		if wd == null:
			continue
		pick.add_item("%s (%s)" % [wd.display_name, wd.id], idx)
		pick.set_item_metadata(idx, wd.id)
		idx += 1
	_root.add_child(pick)
	print("[选角] 武器下拉已建，%d 项" % idx)


func _load_cards() -> void:
	var dir := DirAccess.open(DIR)
	if dir == null:
		push_error("[选角] 角色目录不存在: %s" % DIR)
		return
	var names: Array = []
	for f in dir.get_files():
		if f.ends_with(".tres") or f.ends_with(".res"):
			names.append(f)
	names.sort()

	var i := 0
	for f in names:
		var c: CharacterDef = load(DIR + "/" + f)
		if c == null or not c.enabled:
			continue
		var b := Button.new()
		b.size = Vector2(CARD_W, CARD_H)
		b.position = _slot_pos(i)
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		b.add_theme_font_size_override("font_size", 13)
		var cid: String = String(c.id)
		b.pressed.connect(func(): _on_pick(cid))
		_root.add_child(b)
		_buttons.append(b)
		_ids.append(cid)
		_defs.append(c)
		i += 1


func _slot_pos(i: int) -> Vector2:
	var col: int = i % COLS
	var row: int = i / COLS
	var total_w: float = float(COLS) * CARD_W + float(COLS - 1) * GAP
	var x0: float = (1920.0 - total_w) * 0.5
	return Vector2(x0 + float(col) * (CARD_W + GAP), TOP + float(row) * (CARD_H + GAP))


## 起始武器要显示中文名，不能把 id 直接甩给玩家
func _weapon_name(id: StringName) -> String:
	var d: WeaponDef = load("res://config/weapons/%s.tres" % id)
	return String(d.display_name) if d != null else String(id)


func _card_text(idx: int) -> String:
	var c: CharacterDef = _defs[idx]
	var weapon: String = _weapon_name(c.start_weapon)
	var passive: String = c.desc if not c.per_level.is_empty() else "（无每级成长）"
	# 说明文字截断：卡宽 336、字号 13，一行约 22 个汉字，三行放不下 40 个
	if passive.length() > 30:
		passive = passive.substr(0, 30) + "…"
	var head: String = "%s   起始：%s" % [String(c.display_name), weapon]
	if not _meta.is_unlocked(_ids[idx]):
		var price: int = _meta.price_of(_ids[idx])
		var afford: String = "" if _meta.total_silver >= price else "（银币不足）"
		return "未解锁  %d 银币%s\n%s\n%s" % [price, afford, head, passive]
	return "%s\n%s" % [head, passive]


## 刷新所有卡面 + 余额。解锁之后调一次。
func _refresh() -> void:
	for i in range(_buttons.size()):
		var b: Button = _buttons[i]
		b.text = _card_text(i)
		# 买不起的暗一点，一眼能看出哪些现在动不了
		if _meta.is_unlocked(_ids[i]) or _meta.total_silver >= _meta.price_of(_ids[i]):
			b.modulate = Color(1, 1, 1, 1)
		else:
			b.modulate = Color(1, 1, 1, 0.45)
	_silver.text = "银币 %d" % _meta.total_silver


func open() -> void:
	_root.visible = true
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func _on_pick(id: String) -> void:
	if not _root.visible:
		return
	# 没解锁：先尝试买。买得起就地刷新，**不自动开局** ——
	# 自动开局会让玩家还没看清新角色就进去了。
	if not _meta.is_unlocked(id):
		if _meta.unlock(id):
			_refresh()
			_title.text = "已解锁"
			_note_t = 2.0
		else:
			_title.text = "银币不足"
			_note_t = 1.2
		return
	_root.visible = false
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	picked.emit(id)


func _process(delta: float) -> void:
	if _note_t <= 0.0:
		return
	_note_t -= delta
	if _note_t <= 0.0:
		_title.text = "选择你的修仙者"
