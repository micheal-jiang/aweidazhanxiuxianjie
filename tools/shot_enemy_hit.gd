extends SceneTree
## 只看不玩：在真 arena + 真敌人模型上炸一发火球，看敌人身上干不干净。
##
## 专门回答两件事：
##   1. 贴花（Decal）会不会把焦痕糊到敌人身上（真人形模型，不是胶囊替身）
##   2. 挂着「迟滞」状态的敌人会不会被染色
##
## ⚠️ 必须主视口：TerraBrush 在离屏 SubViewport 里会渲成一片白。
## 跑法：godot --path . --script tools/shot_enemy_hit.gd
## 产物：tools/_shot_enemy_hit.png（2×2 时间序列）

const ARENA := "res://scenes/levels/arena.tscn"
const VFX := preload("res://特效/脚本/特效总管.gd")
const OUT := "res://tools/_shot_enemy_hit.png"
const TIMES := [0.15, 0.65, 1.30, 2.30]
const BLAST: float = 2.2
const WARMUP: int = 8
## 靶子摆成一道弧，弧心在玩家正前方这么远
const ARC_DIST: float = 6.0
const ARC_COUNT: int = 5

var _arena: Node = null
var _mgr: Node = null
var _frame: int = 0
var _t: float = 0.0
var _next: int = 0
var _fired: bool = false
var _status_done: bool = false
var _shots: Array = []
var _group: Array = []
var _boom_at: Vector3 = Vector3.ZERO
var _ground_y: float = 0.0


func _process(delta: float) -> bool:
	_frame += 1
	if _frame == 1:
		_build()
		return false
	if _frame < WARMUP:
		return false

	_t += delta
	# 先挂状态：敌人刷出来有现形时间，现形期内 apply_status 会被拒
	if not _status_done and _t > 0.70:
		_status_done = true
		_apply_slow()
	if not _fired and _t > 0.90:
		_fired = true
		_arena.get_node("VFX").burst_impact(VFX.Element.FIRE, _boom_at, BLAST)
		print("火球爆炸：%s" % str(_boom_at))

	if _next < TIMES.size() and _t > 0.90 + float(TIMES[_next]):
		var img: Image = root.get_texture().get_image()
		img.convert(Image.FORMAT_RGBA8)
		_shots.append(img)
		img.save_png(OUT.get_basename() + "_%d.png" % _next)
		print("  截图 %.2fs" % TIMES[_next])
		_next += 1
	if _next >= TIMES.size():
		_montage()
		return true
	return false


func _build() -> void:
	_arena = load(ARENA).instantiate()
	root.add_child(_arena)
	_arena.get_node("SpawnDirector").set_physics_process(false)
	_arena.get_node("WeaponSystem").set_process(false)
	_arena.get_node("Player").visible = false
	for c in _arena.get_children():
		if c is CanvasLayer:
			c.visible = false

	var terrain: Node = _arena.get_node("TerraBrush")
	_mgr = _arena.get_node("EnemyManager")
	_mgr.move_speed = 0.0

	var p: Vector3 = _arena.get_node("Player").global_position
	_ground_y = float(terrain.getHeightAtPosition(p.x, p.z - ARC_DIST, true))
	_boom_at = Vector3(p.x, _ground_y + 0.35, p.z - ARC_DIST)

	# 靶子站成一道弧：正对相机一字排开，间距 1.3m 避免互相推开
	for i in range(ARC_COUNT):
		var t: float = (float(i) / float(ARC_COUNT - 1)) - 0.5
		var gp := Vector3(p.x + t * 3.2, 0.0, p.z - ARC_DIST + absf(t) * 0.8)
		_group.append(int(_mgr.spawn(gp, 400.0)))

	var cam := Camera3D.new()
	cam.fov = 65.0
	root.add_child(cam)
	cam.look_at_from_position(
		Vector3(p.x + 2.6, _ground_y + 2.9, p.z - 0.6),
		Vector3(p.x, _ground_y + 0.85, p.z - ARC_DIST + 0.3), Vector3.UP)
	cam.current = true


## 给中间那只挂「迟滞」。以前这一下会让它整只泛蓝光 —— 就是截图里那种"身上糊了张贴图"。
func _apply_slow() -> void:
	var slot: int = -1
	for s in range(int(_mgr._slot_count)):
		if String(_mgr._status_defs[s].id) == "slow":
			slot = s
	if slot < 0:
		push_error("[渲染验证] 没找到 slow 状态")
		return
	var ok: bool = bool(_mgr.apply_status(int(_group[2]), slot, 1))
	print("给中间那只挂迟滞 -> %s" % ("成功" if ok else "被拒"))


func _montage() -> void:
	var w: int = _shots[0].get_width()
	var h: int = _shots[0].get_height()
	var out := Image.create(w * 2, h * 2, false, Image.FORMAT_RGBA8)
	for i in range(_shots.size()):
		var img: Image = _shots[i]
		out.blit_rect(img, Rect2i(Vector2i.ZERO, img.get_size()),
			Vector2i((i % 2) * w, (i / 2) * h))
	var err: int = out.save_png(OUT)
	if err != OK:
		push_error("存图失败 %d" % err)
		quit(1)
		return
	print("已存 %s" % OUT)
	quit(0)
