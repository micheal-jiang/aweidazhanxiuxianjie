shader_type canvas_item;
// 漫画式集中线。从屏幕中心向外放射的楔形条纹。
//
// 做法：把屏幕按**极坐标**切开 —— 角度方向切成一格一格的条纹，
// 半径方向压一个遮罩（中心干净、边缘才画），再随机丢掉一部分格子，
// 于是看起来像手绘的"唰"一下，而不是一圈均匀的齿轮。
//
// intensity = 0 时完全不输出，所以平时它是一张空的全屏透明层，不吃绘制成本。

uniform float intensity : hint_range(0.0, 1.0) = 0.0;
// 屏幕一周分多少格。手绘集中线不是等距的，靠下面的随机挑选打散。
uniform float density : hint_range(20.0, 240.0) = 64.0;
// 每格归一化后的线宽占比
uniform float thickness : hint_range(0.02, 0.95) = 0.16;
// 中心留白半径（0 = 从正中开始画，0.5 = 全屏）
uniform float inner : hint_range(0.0, 1.0) = 0.66;
uniform vec3 line_color : source_color = vec3(1.0, 0.97, 0.90);
uniform float opacity : hint_range(0.0, 1.0) = 0.30;

void fragment() {
	vec2 p = UV - vec2(0.5);
	// 按屏幕宽高比校正，否则线在 16:9 上会被拉成长条
	float aspect = SCREEN_PIXEL_SIZE.y / SCREEN_PIXEL_SIZE.x;
	p.x /= aspect;

	float r = length(p) * 2.0;
	float a = atan(p.y, p.x) / 6.2831853 + 0.5;

	float cell = floor(a * density);
	float local = fract(a * density);

	// 每格随机偏移，让条纹不是从正中心均匀放射
	float jitter = fract(sin(cell * 12.9898) * 43758.5453) * 0.5;
	local = fract(local + jitter);

	// 硬边。漫画集中线是笔画，不是雾 —— 用 smoothstep 会糊成一片烟。
	float line = step(0.5 - thickness * 0.5, local)
			* (1.0 - step(0.5 + thickness * 0.5, local));

	// 只保留一部分格子，否则会像太阳
	float keep = step(0.45, fract(sin(cell * 78.233) * 43758.5453));

	// 边缘强、中间空
	float mask = smoothstep(inner, 1.05, r);

	float alpha = line * keep * mask * intensity * opacity;
	COLOR = vec4(line_color, alpha);
}
