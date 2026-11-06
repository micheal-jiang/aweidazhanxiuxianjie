extends SceneTree
## 一次性工具：给 CPU 压测场景生成一块全平的地形数据。
## 压测只关心 CPU 侧（追击 + 分离），地形用 collisionOnly，不产生任何渲染开销。
## zone 只需覆盖刷怪半径（r<=40），所以取 64m 就够，体积也小。

const IMG_PATH: String = "res://terrainBrush相关_flat/Heightmap_0_0.res"
const N: int = 64

func _init() -> void:
	var img: Image = Image.create(N, N, false, Image.FORMAT_RGF)
	img.fill(Color(0.0, 0.0, 0.0, 1.0))
	print("save err=", ResourceSaver.save(img, IMG_PATH))
	quit(0)
