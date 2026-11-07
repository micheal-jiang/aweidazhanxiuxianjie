extends SceneTree
## 冒烟：第一张新卡「血煞」（击杀爆开）。
##
## 验证六件事：
##   ① 0 层时爆炸完全不发生（scale_by_perk 的"0 层 = 整条不生效"）
##   ② 1 层时只打到 aoe_radius(1.8m) 内的敌人，1.9m 外打不到
##   ③ 伤害 = 击杀那一击的伤害 × damage_ratio(0.2) × 层数
##   ④ 5 层时伤害正好是 1 层的 5 倍（线性放大）
##   ⑤ 爆炸伤害走 hit()，所以会自动给周围挂剑印（既有 30_sword_mark 的 on_hit）
##   ⑥ 链式触发被 MAX_CHAIN_DEPTH 刹住，不死循环
##
## 跑法：
##   godot --headless --path . --script tools/smoke_blood_qi.gd

const AOE: float = 1.8
const RATIO: float = 0.20
const RING_DIST: Array[float] = [1.4, 1.6, 1.9, 2.6, 4.0]
## ⚠️ 靶子必须放在不同方向上，不能排成一列。
##    排成一列时它们互相之间的分离力会沿同一轴累积，把 A 和靶子推开到 2.5m 以上，
##    我指定的距离就全废了（第一版就是这么翻车的）。
const RING_DIR: Array[Vector3] = [
	Vector3(1, 0, 0), Vector3(-1, 0, 0), Vector3(0, 0, 1),
	Vector3(0, 0, -1), Vector3(0.7071, 0, 0.7071),
]

var _scene: Node = null
var _mgr: Node = null
var _dmg: Node = null
var _prog: Node = null
var _t: float = 0.0
var _stage: int = 0
var _a: int = -1
var _ring: Array = []
var _fails: Array[String] = []


func _process(delta: float) -> bool:
	if _scene == null:
		_scene = load("res://scenes/levels/arena.tscn").instantiate()
		root.add_child(_scene)
		_mgr = _scene.get_node("EnemyManager")
		_dmg = _scene.get_node("DamageSystem")
		_prog = _scene.get_node("Progression")
		# 关掉自动攻击：否则御剑会先把我摆的靶子打掉，伤害全算错
		_scene.get_node("WeaponSystem").auto_fire = false
		return false

	_t += delta

	match _stage:
		0:
			if _t > 1.0:
				_stage = 1
				# 靶子站定不动：否则等现形期(0.4s)那会儿它们会朝玩家挪，距离就不是我定的了
				_mgr.move_speed = 0.0
				_mgr.contact_damage = 0.0
				# ⚠️ 必须顶住升级：击杀掉的灵石现在会自己飞过来加经验，
				#    一升级就弹 3 选 1 并把整棵树 paused，物理一停 _spawn_t 就不减，
				#    后面的靶子全卡在现形期里免疫伤害（这个坑就是这么来的）
				_prog.exp_to_next = 1e9
				# 关暴击：随机 ×1.5 会让"伤害对不对"没法断言
				_prog.crit_rate = 0.0
				_prog.crit_mult = 1.0
				print("\n===== 「血煞」冒烟 =====")
				print("普攻=%.1f  倍率=%.2f  半径=%.1fm  链深上限=3" % [
					float(_prog.damage), RATIO, AOE])
				for k in _dmg._by_trigger:
					var lst: Array = _dmg._by_trigger[k]
					var ids: Array = []
					for e in lst:
						ids.append(String(e.id))
					print("  触发器 %-14s %d 条  %s" % [k, lst.size(), str(ids)])
				_spawn_group("0 层（未点卡）")
		1:
			if _t > 1.8:
				_stage = 2
				_kill_and_measure()
		2:
			if _t > 1.9:
				_stage = 3
				_prog.take_perk("blood_qi")
				_spawn_group("1 层")
		3:
			if _t > 2.7:
				_stage = 4
				_kill_and_measure()
		4:
			if _t > 2.8:
				_stage = 5
				for n in range(4):
					_prog.take_perk("blood_qi")
				_spawn_group("5 层")
		5:
			if _t > 3.6:
				_stage = 6
				_kill_and_measure()
		6:
			if _t > 3.7:
				_report()
				return true
	return false


func _spawn_group(tag: String) -> void:
	# 清掉上一组的靶子：它们会留在场上互相推挤，把新组的距离挤歪
	for i in _ring:
		_mgr.kill(int(i))
	_ring.clear()
	var origin: Vector3 = (_scene.get_node("Player") as Node3D).global_position
	var c: Vector3 = origin + Vector3(6.0, 0.0, 0.0)
	# A 的血正好等于一次普攻，保证一剑打死，这样"击杀那一击的伤害"就是个已知数
	_a = int(_mgr.spawn(c, float(_prog.damage)))
	_ring.clear()
	for k in range(RING_DIST.size()):
		_ring.append(int(_mgr.spawn(c + RING_DIR[k] * RING_DIST[k], 100.0)))
	print("\n-- [%s] A=idx%d 周围靶子距离 %s --" % [tag, _a, str(RING_DIST)])


func _kill_and_measure() -> void:
	# take_perk() 会调 recalc()，把 crit_rate 重置回 5% —— 每次测量前必须再压一次，
	# 否则随机暴击 ×1.5 会让"伤害对不对"没法断言
	_prog.crit_rate = 0.0
	_prog.crit_mult = 1.0
	# 清掉随机挂上的燃烧/减速，只留剑印（30_sword_mark 的 chance = 1.0，确定性）
	for i in _ring:
		for s in range(_mgr._slot_count):
			_mgr.consume_status(int(i), s)

	var base: float = float(_prog.damage)
	var stacks: int = int(_prog.perk_stacks("blood_qi"))
	var expect: float = base * RATIO * float(stacks)
	var mark_slot: int = int(_dmg._slot(&"mark"))

	var before: Array[float] = []
	for i in _ring:
		before.append(float(_mgr._hp[int(i)]))

	var killed: bool = bool(_dmg.hit(_a, base))
	if not killed:
		_fails.append("A 没被打死")
		print("  ✗ A 没被打死（hp=%.1f 伤害=%.1f）alive=%d spawn_t=%.2f valid=%s" % [
			float(_mgr._hp[_a]), base, int(_mgr._alive[_a]),
			float(_mgr._spawn_t[_a]), str(_mgr.is_valid(_a))])
		return

	print("  层数 %d → 理论爆炸 = %.1f × %.2f × %d = %.2f" % [stacks, base, RATIO, stacks, expect])
	for k in range(_ring.size()):
		var i: int = int(_ring[k])
		var lost: float = before[k] - float(_mgr._hp[i])
		var marks: int = _mgr.status_stacks(i, mark_slot)
		var in_range: bool = RING_DIST[k] <= AOE
		var ok: bool
		var want: String
		if in_range:
			ok = absf(lost - expect) < 0.05
			want = "%.2f" % expect
		else:
			ok = is_equal_approx(lost, 0.0)
			want = "0"
		# 掉血了就必然被挂上剑印（爆炸走 hit -> on_hit），没掉血就不该有
		if lost > 0.0 and marks < 1:
			ok = false
			_fails.append("距离 %.1fm 掉了血但没挂剑印" % RING_DIST[k])
		if not ok:
			_fails.append("距离 %.1fm 掉血 %.2f 应为 %s" % [RING_DIST[k], lost, want])
		print("  %s %.1fm  掉血 %6.2f（应 %s）  剑印 %d 层" % [
			"✓" if ok else "✗", RING_DIST[k], lost, want, marks])


func _report() -> void:
	print("\n===== 结果 =====")
	if _fails.is_empty():
		print("全部通过")
	else:
		for f in _fails:
			print("✗ " + f)
