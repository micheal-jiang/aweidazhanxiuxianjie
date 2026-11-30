shader_type canvas_item;
// 受伤红边。屏幕四周压一圈红，中间留空。
//
// 为什么用"边"而不是整屏泛红：整屏泛红会把战场颜色全部污染，
// 而玩家最需要看清的正是画面中间那一片。红边只占外围，信息不丢。

uniform float amount : hint_range(0.0, 1.0) = 0.0;
uniform vec3 tint : source_color = vec3(0.86, 0.06, 0.06);
// 从半径多少开始有红。0.5 = 屏幕正中就开始，1.0 = 只有最外一圈
uniform float inner : hint_range(0.0, 1.0) = 0.55;

void fragment() {
	vec2 p = UV - vec2(0.5);
	// 按宽高比校正，否则 16:9 上红边左右会比上下厚
	float aspect = SCREEN_PIXEL_SIZE.y / SCREEN_PIXEL_SIZE.x;
	p.x /= aspect;
	float r = length(p) * 2.0;
	float m = smoothstep(inner, 1.15, r);
	COLOR = vec4(tint, m * amount);
}
