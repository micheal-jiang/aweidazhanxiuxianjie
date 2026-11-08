extends MeshInstance3D
## 飞剑本体 —— 只回答"长什么样、在哪、朝哪"。
##
## 它不认识武器、伤害、命中、冷却；飞行轨迹和出膛时机都在武器系统那边算，
## 这里只接"挪到哪了"。和 火球本体特效.gd 同一层级、同一种用法。
##
## 剑身是 BoxMesh 压出来的一根长条，长轴是局部 -Z（look_at 让 -Z 对准飞行方向）。
## 材质在场景里：接近黑的底色 + 自发光淡金，自发光强度故意超过 glow_hdr_threshold，
## 靠辉光让玩家读出剑在哪 —— 剑只有 5cm 宽，落在地上的影子是不可读的，所以关掉投影。

func play(at: Vector3, dir: Vector3) -> void:
	global_position = at
	global_basis = _blade_basis(dir)
	visible = true


## 剑只走直线，朝向在出鞘那一刻就定死了，这里只管位置
func move_to(at: Vector3) -> void:
	global_position = at


func stop() -> void:
	visible = false


func _blade_basis(d: Vector3) -> Basis:
	var fwd: Vector3 = d.normalized()
	var up: Vector3 = Vector3.UP
	# 正上/正下飞的时候 cross 会退化，换个参考轴 —— 这不是兜底，是数学上必须的
	if absf(fwd.dot(up)) > 0.99:
		up = Vector3.BACK
	return Basis.looking_at(fwd, up)
