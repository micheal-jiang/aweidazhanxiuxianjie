extends SceneTree
## 只读探针：测量"挤在一起时"敌人的真实中心距，用来定血煞的 AoE 半径。
##
## 跑法：
##   godot --headless --path . --script tools/probe_spacing.gd
##
## 做法：等场景起来后，手动在一点密集塞 60 只（半径 2.5m 内），
## 让物理跑 4 秒等分离力收敛，然后统计"每个敌人到最近邻的距离"。
## 这个数字才是 aoe_radius 该对齐的目标 —— 不是 SEPARATION_RADIUS 的理论值。

const WARM_SEC: float = 3.0
const SETTLE_SEC: float = 4.0
const INJECT_N: int = 60
const INJECT_R: float = 2.5
const CANDIDATE_R: Array[float] = [2.0, 2.5, 3.0, 3.5, 4.0, 4.5, 5.0]

var _t: float = 0.0
var _root: Node = null
var _mgr: Node = null
var _injected: bool = false
var _done: bool = false


func _initialize() -> void:
	change_scene_to_file("res://scenes/levels/arena.tscn")


func _process(delta: float) -> bool:
	_t += delta
	if _root == null:
		_root = current_scene
		if _root != null:
			_mgr = _root.get_node_or_null("EnemyManager")
	if _root == null or _mgr == null:
		return _t > 30.0
	if not _injected and _t >= WARM_SEC:
		_injected = true
		_inject()
	if _injected and not _done and _t >= WARM_SEC + SETTLE_SEC:
		_done = true
		_measure()
		return true
	return false


func _inject() -> void:
	var player: Node3D = _root.get_node("Player")
	var center: Vector3 = player.global_position + Vector3(0.0, 0.0, -7.0)
	var n := 0
	for k in range(INJECT_N):
		var a: float = randf() * TAU
		var r: float = sqrt(randf()) * INJECT_R
		var pos := center + Vector3(cos(a) * r, 0.0, sin(a) * r)
		# hp 给大一点，别被光环/燃烧顺手打死影响计数
		if int(_mgr.spawn(pos, 99999.0)) >= 0:
			n += 1
	print("[注入] 在一点周围 %.1fm 内塞了 %d 只，等 %.1fs 让分离收敛" % [INJECT_R, n, SETTLE_SEC])


func _measure() -> void:
	var pos: Array[Vector3] = []
	for i in range(240):
		if bool(_mgr.is_valid(i)):
			pos.append(_mgr.position_of(i))
	var n: int = pos.size()
	print("\n===== 实测（存活 %d）=====" % n)
	if n < 4:
		print("样本不足")
		return

	# 最近邻距离：每个敌人到它最近那个的距离
	var nn: Array[float] = []
	for a in range(n):
		var best: float = 99.0
		for b in range(n):
			if a == b:
				continue
			var d: float = pos[a].distance_to(pos[b])
			if d < best:
				best = d
		nn.append(best)
	nn.sort()
	var sum := 0.0
	for v in nn:
		sum += v
	print("最近邻距离  最小 %.2f  中位 %.2f  平均 %.2f m" % [
		nn[0], nn[n / 2], sum / float(n)])

	print("\n半径    平均波及    最多波及    打不到任何人的占比")
	for r in CANDIDATE_R:
		var total: int = 0
		var mx: int = 0
		var zero: int = 0
		for a in range(n):
			var c: int = 0
			for b in range(n):
				if a != b and pos[a].distance_to(pos[b]) <= r:
					c += 1
			total += c
			if c > mx:
				mx = c
			if c == 0:
				zero += 1
		print("%.1f m   %6.2f 只   %4d 只       %5.1f%%" % [
			r, float(total) / float(n), mx, 100.0 * float(zero) / float(n)])
