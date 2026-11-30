class_name CardEffect
extends Resource
## 牌里的一条属性改写。一张牌可以有 0～3 条。
##
## 只有两种运算，刻意不做第三种：
##   add  加到基础值上。每升级一级叠一次 value。
##   mul  乘到基础值上。每升级一级叠成 1 + (value-1)*level，
##        所以「移速 ×1.08 / 3 级」= ×1.24，是加性叠加不是连乘。
##
## 布尔开关也用 add 表达（value=1），读的时候判 > 0。
## 不引入 set / 枚举类型：现在一张都没有，加了就是死代码。

## 必须是 StatKeys.BASE 里登记过的 key，写错运行时会报错。
@export var key: StringName = &""

@export_enum("add", "mul") var op: String = "add"

@export var value: float = 0.0
