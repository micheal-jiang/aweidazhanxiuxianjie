extends RefCounted
## 渲染层分工。值就是 VisualInstance3D.layers 的位掩码。
##
## 【为什么需要这个】
## 贴地贴花用 Decal 的 cull_mask，只投到地形那一层 —— 这是唯一能保证
## "站在贴花里的敌人不会被染色"的办法（自己写投影着色器去猜"这像素是不是地面"，
## 怎么猜都会漏）。
##
## ⚠️ TerraBrush 是 GDExtension，节点不是 VisualInstance3D，改不了它的层。
##    所以**地形固定在默认的第 1 层**，其余会站在地面上的东西全部挪出去。
##
## 用法：`n.layers = RenderLayers.CHARACTER`
## 新加任何"会站在地面上"的可视节点，都必须设，否则会被贴花投到。

## 地形 / 静态环境。贴地贴花的 cull_mask 只开这一层。
const TERRAIN: int = 1
## 敌人 / 玩家 / 掉落物 —— 任何会站在地面上的东西
const CHARACTER: int = 2
