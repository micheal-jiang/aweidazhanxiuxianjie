extends Node3D
## 一次性爆发（爆炸 / 迸发这类"播一遍就结束"的东西）。
##
## 子节点全是 emitting = false 的 GPUParticles3D，play() 时统一重启并播放，
## total_life 到点后自动隐藏，等待特效总管回收复用 —— 不销毁节点，避免运行中反复实例化。
##
## 贴地层（冲击环 / 焦痕 / 余烬）是 MeshInstance3D，各自把贴图投影到脚下真实渲染的地面上
## （见 贴地贴片.gd / 贴地投影.gdshader），不跟着根节点缩放 ——
## 所以根节点怎么摆怎么缩都影响不到它们。
##
## ⚠️ 这一层只负责"把子节点播起来 + 让火光衰减"，不认识任何游戏概念。
##    换成别的特效（冰爆、血雾）时，直接换这个场景里的节点和贴图即可。

signal finished

## 从 play() 到自动隐藏的总时长（秒）。由场景里活得最久的那一层算出来，
## 不手填 —— 手填的数字在改完粒子寿命之后必然忘记同步，尾巴就会被提前掐掉。
var total_life: float = 0.0
## 火光衰减时间。爆炸是一闪就暗，和粒子不是一个时间尺度。
@export_range(0.05, 2.0, 0.01) var flash_decay: float = 0.25

@onready var _flash: OmniLight3D = $火光

var _life: float = 0.0
var _flash_t: float = 0.0
var _flash_peak: float = 0.0
var _pads: Array = []


func _ready() -> void:
	_flash_peak = _flash.light_energy
	# 根节点下的 MeshInstance3D 就是贴地贴片（焦痕 / 余烬 / 冲击环）。
	# 它们不是粒子，得由这里驱动 —— 非 billboard 的粒子四边形根本画不出来
	for c in get_children():
		if c is MeshInstance3D:
			_pads.append(c)
	total_life = _measure_life()
	set_process(false)


## 场景里活得最久的那一层说了算。
func _measure_life() -> float:
	var longest: float = 0.0
	for p in _collect(self):
		longest = maxf(longest, p.lifetime)
	for pad in _pads:
		longest = maxf(longest, float(pad.get("life")))
	return longest


## 在 at 处炸开。size 是整体缩放（火球爆炸按爆炸半径传进来）。
func play(at: Vector3, size: float) -> void:
	global_position = at
	var s: float = maxf(size, 0.01)
	scale = Vector3.ONE * s

	visible = true
	_life = total_life
	_flash_t = flash_decay
	_flash.visible = true
	_flash.light_energy = _flash_peak
	# 贴片是 top_level，吃不到根节点的缩放，尺寸得自己传
	for pad in _pads:
		pad.play(at, s)
	_play_all(self)
	set_process(true)


func is_playing() -> bool:
	return _life > 0.0


func _process(delta: float) -> void:
	if _flash_t > 0.0:
		_flash_t = maxf(_flash_t - delta, 0.0)
		_flash.light_energy = _flash_peak * (_flash_t / flash_decay)
		if _flash_t <= 0.0:
			_flash.visible = false
	if _life <= 0.0:
		return
	_life -= delta
	if _life <= 0.0:
		stop()


## 提前收掉（比如整局结束）。正常播放结束时也会走到这里。
func stop() -> void:
	_life = 0.0
	set_process(false)
	_flash.visible = false
	for pad in _pads:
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
