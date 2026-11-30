extends SceneTree
## 冒烟：地形修改接口六个操作，四层必须一起动。
##   ① 接口自己的 height_at        ② 玩家 _ground 高度场
##   ③ 敌人 _ground 高度场        ④ 物理射线（只打 World_Static，避免打到角色）
## 任何一层没跟着动，就说明有系统漏同步 —— 表现为敌人悬空 / 相机穿地。
##
## 跑法：godot --headless --path . --script tools/smoke_terrain_edit.gd

const DIST: float = 9.0

var _arena: Node = null
var _edit: Node = null
var _pl: Node3D = null
var _mgr: Node = null
var _t: float = 0.0
var _done: bool = false


func _initialize() -> void:
	var ps: PackedScene = load("res://scenes/levels/天宫.tscn")
	_arena = ps.instantiate()
	root.add_child(_arena)


func _process(delta: float) -> bool:
	if _done:
		return true
	_t += delta
	if _t < 1.5:
		return false
	_done = true
	_run()
	return true


func _run() -> void:
	_edit = _arena.get_node_or_null("TerrainEdit")
	_pl = _arena.get_node_or_null("Player")
	_mgr = _arena.get_node_or_null("EnemyManager")
	if _edit == null or _pl == null or _mgr == null:
		print("FAIL 节点缺失 edit=%s pl=%s mgr=%s" % [_edit, _pl, _mgr])
		return

	var fwd: Vector3 = -_pl.camera.global_transform.basis.z
	fwd.y = 0.0
	fwd = fwd.normalized()
	var target: Vector3 = _pl.global_position + fwd * DIST
	print("目标点 = (%.1f, %.1f)  玩家 = (%.1f, %.1f)" % [
		target.x, target.z, _pl.global_position.x, _pl.global_position.z])

	print("\n========== 基线 ==========")
	var base: Array = _probe(target)
	_report("基线", base)

	# ---------- 1 隆起 ----------
	print("\n========== 1 隆起 ==========")
	_call("shift_circle +2.5", func(): _edit.shift_circle(target, 10.0, 2.5))
	var a: Array = _probe(target)
	_report("隆起后", a)
	_expect("四层都上升 2.5 左右", a, base, 2.5)

	# ---------- 6 复原 ----------
	print("\n========== 6 复原 ==========")
	_call("restore", func(): _edit.restore())
	var b: Array = _probe(target)
	_report("复原后", b)
	_expect("四层都回到基线", b, base, 0.0)

	# ---------- 2 下陷 ----------
	print("\n========== 2 下陷 ==========")
	_call("shift_circle -2.5", func(): _edit.shift_circle(target, 10.0, -2.5))
	var c: Array = _probe(target)
	_report("下陷后", c)
	_expect("四层都下降 2.5 左右", c, base, -2.5)
	_call("restore", func(): _edit.restore())

	# ---------- 3 地脊 ----------
	print("\n========== 3 地脊 ==========")
	var s_base: Array = _probe(target + fwd * 6.0)
	_call("shift_strip +2.0", func(): _edit.shift_strip(target, fwd, 18.0, 8.0, 2.0))
	var d: Array = _probe(target + fwd * 6.0)
	_report("地脊中段", d)
	_expect("四层都上升 2.0 左右", d, s_base, 2.0)
	_call("restore", func(): _edit.restore())

	# ---------- 4 沟壑 ----------
	print("\n========== 4 沟壑 ==========")
	var d_base: Array = _probe(target + fwd * 6.0)
	_call("shift_strip -2.0", func(): _edit.shift_strip(target, fwd, 18.0, 8.0, -2.0))
	var e: Array = _probe(target + fwd * 6.0)
	_report("沟壑中段", e)
	_expect("四层都下降 2.0 左右", e, d_base, -2.0)
	_call("restore", func(): _edit.restore())

	# ---------- 5 削平 ----------
	print("\n========== 5 削平 ==========")
	_call("flatten_circle", func(): _edit.flatten_circle(target, 12.0))
	var g: Array = _probe(target)
	_report("削平后", g)
	print("  （削平是压向中心当前高度，基准点本身不变，看 3/6/9 米处是否被拉平）")
	for r in [3.0, 6.0, 9.0]:
		print("    偏 %.0f 米处高度 = %.2f" % [r, float(_edit.height_at(target.x + r, target.z))])
	_call("restore", func(): _edit.restore())

	print("\n========== 最终还原检查 ==========")
	var z: Array = _probe(target)
	_report("最终", z)
	_expect("四层都回到基线", z, base, 0.0)

	print("\nRESULT DONE")
	quit()


func _call(name: String, fn: Callable) -> void:
	var t0: int = Time.get_ticks_usec()
	fn.call()
	print("  %s 耗时 %.2f ms" % [name, float(Time.get_ticks_usec() - t0) / 1000.0])


## 返回 [接口高度, 玩家高度场, 敌人高度场, 射线命中]
func _probe(p: Vector3, _dummy: bool = false) -> Array:
	var h_edit: float = _edit.height_at(p.x, p.z)
	var h_pl: float = _pl._ground.height_at(p.x, p.z)
	var h_mgr: float = _mgr._ground.height_at(p.x, p.z)
	return [h_edit, h_pl, h_mgr, _ray(p)]


func _ray(p: Vector3) -> float:
	var space: PhysicsDirectSpaceState3D = _arena.get_world_3d().direct_space_state
	var q: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(
		p + Vector3(0.0, 80.0, 0.0), p - Vector3(0.0, 80.0, 0.0))
	# 只打 World_Static(layer 1)，否则会先命中站在那里的角色
	q.collision_mask = 1
	var hit: Dictionary = space.intersect_ray(q)
	if hit.is_empty():
		return -999.0
	return (hit["position"] as Vector3).y


func _report(tag: String, a: Array) -> void:
	print("  %s：接口 %.2f   玩家场 %.2f   敌人场 %.2f   射线 %.2f" % [
		tag, a[0], a[1], a[2], a[3]])


func _expect(tag: String, a: Array, base: Array, want: float) -> void:
	var ok: bool = true
	var hint: Array = []
	for i in range(a.size()):
		var got: float = float(a[i]) - float(base[i])
		var good: bool = absf(got - want) < 0.35
		if not good:
			ok = false
		hint.append("%s %+.2f%s" % [
			["接口", "玩家", "敌人", "射线"][i], got, "" if good else " ✗"])
	print("  %s -> %s  [%s]" % [tag, "通过" if ok else "**不一致**", ", ".join(hint)])
