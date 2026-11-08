extends Node3D
## 渲图专用的假地形：用解析函数算高度，接口和 TerraBrush 的 getHeightAtPosition 一致。
##
## 存在的意义只有一个 —— 让贴地贴片在一整片"会起伏的地"上被验证，而不是在一块平面上。
## 真地形是 1 texel ≈ 1m、主波长十几米，这里给的振幅和波长照着那个量级配：
## 贴片要是没顺着走，渲出来的图一眼就能看见——焦痕被坡切掉一半，或者干脆浮起来。

## 起伏振幅（米）。真地形中心区约 0.28m、外圈 1.15m
const AMP: float = 0.55
## 两个方向的波长系数，故意不同频，避免出现规则格子
const FREQ_X: float = 0.62
const FREQ_Z: float = 0.78
## 整体坡度（高度/米）。起伏之外再压一个大坡，让贴片既过凸包也过斜坡
const SLOPE: float = 0.16


func height(x: float, z: float) -> float:
	return sin(x * FREQ_X) * AMP + cos(z * FREQ_Z) * AMP * 0.8 + x * SLOPE


## 解析法线：对 height 求偏导即可，不用挤成三角面再生成。
## 渲染地面网格必须给法线 —— 缺法线的 ArrayMesh 在光照下是纯黑，什么都看不出来。
func normal_at(x: float, z: float) -> Vector3:
	var dx: float = cos(x * FREQ_X) * AMP * FREQ_X + SLOPE
	var dz: float = -sin(z * FREQ_Z) * AMP * 0.8 * FREQ_Z
	return Vector3(-dx, 1.0, -dz).normalized()


## 和 TerraBrush 同名同签名，游戏里的贴片代码可以原样跑在这个假地形上
func getHeightAtPosition(x: float, z: float, _global: bool = true) -> float:
	return height(x, z)
