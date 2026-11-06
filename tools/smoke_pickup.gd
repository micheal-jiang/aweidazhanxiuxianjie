extends SceneTree
## 冒烟：灵石自动飞向玩家（不需要走过去捡）。
##
## 验证三件事：
##   ① 在 20m 外掉落，玩家站着不动，灵石也会自己飞过来并自动进经验
##   ② 到位耗时 ≈ 距离 / ATTRACT_SPEED(14 m/s)
##   ③ 贴身掉落立刻结算（不需要等）
##
## 跑法：
##   godot --headless --path . --script tools/smoke_pickup.gd

const DROP_DIST: float = 20.0
const SPEED: float = 14.0

var _scene: Node = null
var _pick: Node = null
var _prog: Node = null
var _player: Node3D = null
var _t: float = 0.0
var _stage: int = 0
var _t_drop: float = 0.0
var _exp0: float = 0.0
var _fails: Array[String] = []


func _process(delta: float) -> bool:
	if _scene == null:
		_scene = load("res://scenes/levels/arena.tscn").instantiate()
		root.add_child(_scene)
		_pick = _scene.get_node("PickupManager")
		_prog = _scene.get_node("Progression")
		_player = _scene.get_node("Player")
		_scene.get_node("EnemyManager").contact_damage = 0.0
		return false

	_t += delta

	match _stage:
		0:
			if _t > 1.0:
				# 顶住升级：升级会额外加血/改属性，让 exp_current 的变化不好读
				_prog.exp_to_next = 1e9
				_exp0 = float(_prog.exp_current)
				_t_drop = _t
				print("\n===== 灵石自动拾取冒烟 =====")
				print("玩家位置 %s，在 %s 掉落（距离 %.1fm）" % [
					str(_player.global_position),
					str(_player.global_position + Vector3(DROP_DIST, 0, 0)), DROP_DIST])
				_pick.drop_exp(_player.global_position + Vector3(DROP_DIST, 0, 0), 5.0)
				_stage = 1
		1:
			if float(_prog.exp_current) > _exp0:
				var took: float = _t - _t_drop
				var want: float = DROP_DIST / SPEED
				var ok: bool = absf(took - want) < 0.25
				if not ok:
					_fails.append("飞行 %.2fs，理论应 %.2fs" % [took, want])
				print("  %s 飞了 %.2fs 自动进经验（理论 %.2fs），剩余灵石 %d 个" % [
					"✓" if ok else "✗", took, want, int(_pick.active_count())])
				_exp0 = float(_prog.exp_current)
				_t_drop = _t
				_pick.drop_exp(_player.global_position + Vector3(0.2, 0, 0), 5.0)
				_stage = 2
			elif _t - _t_drop > 6.0:
				_fails.append("20m 外的灵石 6 秒都没飞过来")
				print("  ✗ 超时：灵石还在 %.1f 个没被吸过来" % float(_pick.active_count()))
				if not (_pick._items as Array).is_empty():
					var it: Dictionary = _pick._items[0]
					var pos := Vector3(float(it["x"]), float(it["y"]), float(it["z"]))
					print("    灵石现在在 %s，离玩家 %.2fm  内部计时 t=%.2f" % [
						str(pos), pos.distance_to(_player.global_position), float(it["t"])])
				print("    physics_processing=%s  can_process=%s  in_tree=%s" % [
					str(_pick.is_physics_processing()), str(_pick.can_process()), str(_pick.is_inside_tree())])
				print("    player 引用=%s  progression 引用=%s" % [
					str(_pick._player), str(_pick._progression)])
				_stage = 3
		2:
			if float(_prog.exp_current) > _exp0:
				var took: float = _t - _t_drop
				var ok: bool = took < 0.1
				if not ok:
					_fails.append("贴身灵石用了 %.2fs，应该立刻结算" % took)
				print("  %s 贴身灵石 %.3fs 内结算" % ["✓" if ok else "✗", took])
				_stage = 3
		3:
			_report()
			return true
	return false


func _report() -> void:
	print("\n===== 结果 =====")
	if _fails.is_empty():
		print("全部通过")
	else:
		for f in _fails:
			print("✗ " + f)
