extends Node3D
## 弹体的视觉外壳 —— 只回答"看起来像不像一颗飞着的球"。
##
## 火球本体.tscn 用这一个脚本：内核 + 火焰壳 + 拖尾 + 尾部粒子 + 火星 + 点光。
## 以后加别的元素（雷丸、风刃）只换场景，脚本一行不改。
##
## 它不认识武器、伤害、碰撞，也不知道自己在往哪飞；只管三件事：
##   出现（多大多亮） / 挪到哪 / 收起来。
##
## 尺寸整个场景按"球半径 = 1m"建模，play() 时整体缩放。
## 所以升级把球变大时，火焰壳、拖尾、火星会一起长大，不用各自调参。

## 池里的实例一建出来就是隐藏的，但子节点自己不知道 —— 尤其 `拖尾`（GPUTrail3D）
## 的 _process 里有一句 `await RenderingServer.frame_pre_draw`，**每帧每个实例都挂一次协程**。
## 16 个待机的拖尾实测：对象总数 20s→60s 从 4.1 万涨到 10.5 万（每秒 1570 个、内存 2 MB），
## 血条一样往上爬。所以隐藏期间一律关掉粒子子节点的每帧回调，play() 再开。
func _ready() -> void:
	for c in get_children():
		if c is GPUParticles3D:
			c.set_process(false)


## 出场。radius 是逻辑上的半径（米），视觉尺寸跟着它走。
## dir 是水平飞行方向 —— 火球是圆的，用不上，留着是给以后的尖头弹体摆正朝向。
func play(at: Vector3, radius: float, dir: Vector3) -> void:
	var s: float = maxf(radius, 0.001)
	global_transform = Transform3D(Basis.looking_at(dir, Vector3.UP).scaled(Vector3.ONE * s), at)
	visible = true
	for c in get_children():
		if c is GPUParticles3D:
			var p: GPUParticles3D = c
			p.set_process(true)
			# 复用的实例上可能还挂着上一发的火星，先停一次再起播
			p.emitting = false
			p.restart()
			p.emitting = true


## 每帧跟着飞行位置走。拖尾靠"发射点移动、粒子留在原地"产生，所以这里只管挪自己。
func move_to(at: Vector3) -> void:
	global_position = at


## 回收：停掉发射并隐藏。残留的拖尾一起收掉 —— 它要么被爆炸盖住，要么已经飞出视野。
func stop() -> void:
	for c in get_children():
		if c is GPUParticles3D:
			(c as GPUParticles3D).emitting = false
			c.set_process(false)
	visible = false
