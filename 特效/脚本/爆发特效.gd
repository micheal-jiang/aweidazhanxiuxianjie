extends Node3D
## 一次性爆发（爆炸 / 迸发这类"播一遍就结束"的东西）。
##
## 子节点全是 emitting = false 的 GPUParticles3D，play() 时统一重启并播放，
## total_life 到点后自动隐藏，等待特效总管回收复用 —— 不销毁节点，避免运行中反复实例化。
##
## ⚠️ 这一层只负责"把子节点播起来 + 让火光衰减"，不认识任何游戏概念。
##    要换一套特效（雷击、血雾），照这个场景搭一个 .tscn、把 flash 和 pads
##    在检查器里指过去就行，**本脚本一行都不用改**。

signal finished

## 火光：命中那一瞬间照亮周围。
## **留空 = 这层特效没有火光**，不是"取不到就找别的"。
@export var flash: OmniLight3D = null
## 贴地贴花（冲击环 / 焦痕 / 余烬）。留空 = 这个特效不在地上留痕迹。
## 用 Decal 而不是自己的投影着色器 —— Decal 的 cull_mask 能指定"只投到地形那一层"，
## 站在贴花里的敌人不会被染色，不用再猜"这个像素是不是地面"。
## 它们都是 top_level，不吃根节点的缩放，尺寸由各自的 play() 自己算。
@export var pads: Array[Decal] = []

## 从 play() 到自动隐藏的总时长（秒）。由场景里活得最久的那一层算出来，
## 不手填 —— 手填的数字在改完粒子寿命之后必然忘记同步，尾巴就会被提前掐掉。
var total_life: float = 0.0
## 火光衰减时间。爆炸是一闪就暗，和粒子不是一个时间尺度。
@export_range(0.05, 2.0, 0.01) var flash_decay: float = 0.25

## 粒子层整体缩放系数。素材是按 1 米量级做的，直接乘爆炸半径会让火焰
## 盖住爆炸圈好几倍、满屏过曝。0.5 → 半径 4 米时火团直径约 2~3 米，
## 整个火焰核心刚好落在爆炸圈里面。
const PARTICLE_SCALE: float = 0.5
## 火光照射半径 = 爆炸半径 × 这个系数。灯的 range 不吃节点缩放，得自己算，
## 直接沿用场景里填的 9 米在半径 4 米的爆燃上会亮一大片。
const FLASH_RANGE_RATIO: float = 1.5

var _life: float = 0.0
var _flash_t: float = 0.0
var _flash_peak: float = 0.0
## 地形（TerraBrush）。Decal 是从自己的 AABB 往下投的，盒子必须压在真实地面上
## 才投得出痕迹 —— 所以要知道爆炸点脚下的地面高度是多少。
var _terrain: Node = null


func set_terrain(t: Node) -> void:
	_terrain = t


func _ready() -> void:
	if flash != null:
		_flash_peak = flash.light_energy
	total_life = _measure_life()
	set_process(false)


## 场景里活得最久的那一层说了算。
func _measure_life() -> float:
	var longest: float = 0.0
	for p in _collect(self):
		longest = maxf(longest, p.lifetime)
	for pad in pads:
		longest = maxf(longest, float(pad.get("life")))
	return float(longest)


## 在 at 处炸开。radius 是爆炸半径（米）。
## **两层缩放不混用**：粒子按 PARTICLE_SCALE 收小，贴片按半径走（它就是要和
## 爆炸圈对齐的东西），火光范围再单独算 —— 三样东西本来就不是一个数量级。
func play(at: Vector3, radius: float) -> void:
	if _terrain == null:
		push_error("[爆发] %s 没有注入地形 —— 贴片不知道该把痕迹压到哪一层地面上" % name)
		return
	global_position = at
	scale = Vector3.ONE * maxf(radius * PARTICLE_SCALE, 0.01)

	visible = true
	_life = total_life
	if flash != null:
		_flash_t = flash_decay
		flash.visible = true
		flash.light_energy = _flash_peak
		flash.omni_range = radius * FLASH_RANGE_RATIO
	# 贴片是 top_level，吃不到根节点的缩放，尺寸得自己传。
	# 中心点的 y 必须换成**地面高度**：at 是弹体的命中点，在敌人头部，
	# 和地面差一米多。投影的竖直基准一错，"离地多高算地面"这条判据就整个失效。
	var on_ground: Vector3 = Vector3(at.x, float(_terrain.getHeightAtPosition(at.x, at.z, true)), at.z)
	for pad in pads:
		pad.play(on_ground, radius)
	_play_all(self)
	set_process(true)


func _process(delta: float) -> void:
	if flash != null and _flash_t > 0.0:
		_flash_t = maxf(_flash_t - delta, 0.0)
		flash.light_energy = _flash_peak * (_flash_t / flash_decay)
		if _flash_t <= 0.0:
			flash.visible = false
	if _life <= 0.0:
		return
	_life -= delta
	if _life <= 0.0:
		stop()


## 提前收掉（比如整局结束）。正常播放结束时也会走到这里。
func stop() -> void:
	_life = 0.0
	set_process(false)
	if flash != null:
		flash.visible = false
	for pad in pads:
		pad.stop()
	_halt_all(self)
	visible = false
	finished.emit()


## 递归收集粒子：粒子可能挂在子节点里（比如场景以后加了分组节点），只扫一层会漏。
func _collect(n: Node) -> Array:
	var out: Array = []
	for c in n.get_children():
		if c is GPUParticles3D:
			out.append(c)
		else:
			out.append_array(_collect(c))
	return out


func _play_all(n: Node) -> void:
	for p in _collect(n):
		p.emitting = false
		p.restart()
		p.emitting = true


func _halt_all(n: Node) -> void:
	for p in _collect(n):
		p.emitting = false
