shader_type spatial;
// 像素角色專用的著色器，由 hd2d.gd 的 setup_sprite 掛上去，不要直接用。說明與對照圖在技能 hd2d-look。
// 和 Sprite3D 內建材質的差別只有「怎麼吃光」：
// 內建的做法把角色當成一片面向鏡頭的板子，暖色陽光會把銀白髮染成米灰色、深藍衣染成灰紫色。
// 這裡改成：照樣會被影子蓋到、照樣隨燈光變亮變暗，但只吃一部分燈光的顏色，角色自己的顏色才留得住。
render_mode cull_disabled;

uniform sampler2D tex : source_color, filter_linear, repeat_disable;
// 燈光的顏色去掉多少。0 是完全照燈光的顏色，1 是只吃亮度不吃顏色
uniform float light_desat : hint_range(0.0, 1.0) = 0.6;
// 直射光打在角色身上的強度。不看板子朝哪邊，所以鏡頭或太陽轉向時角色不會忽明忽暗
uniform float light_gain : hint_range(0.0, 2.0) = 0.62;
// 環境光吃幾成。環境光是偏藍的冷色，全吃的話角色一走進影子就整個發藍
uniform float ambient_keep : hint_range(0.0, 1.0) = 0.35;
// 不帶顏色的補光，補回少吃的環境光，角色在影子裡才不會太暗
uniform float fill : hint_range(0.0, 0.5) = 0.1;
// 發光圖：和 tex 同樣大小，有顏色的地方會發光（街燈的火光）。沒給就是全黑、不發光
uniform sampler2D glow : source_color, filter_linear, repeat_disable, hint_default_black;
uniform float glow_energy = 0.0;

void vertex() {
	// 直立、只繞 Y 軸面向鏡頭，並保留節點的縮放。寫法和引擎內建的 BILLBOARD_FIXED_Y 加 keep scale 相同
	MODELVIEW_MATRIX = VIEW_MATRIX * mat4(
			vec4(normalize(cross(vec3(0.0, 1.0, 0.0), MAIN_CAM_INV_VIEW_MATRIX[2].xyz)), 0.0),
			vec4(0.0, 1.0, 0.0, 0.0),
			vec4(normalize(cross(MAIN_CAM_INV_VIEW_MATRIX[0].xyz, vec3(0.0, 1.0, 0.0))), 0.0),
			MODEL_MATRIX[3]);
	MODELVIEW_MATRIX = MODELVIEW_MATRIX * mat4(
			vec4(length(MODEL_MATRIX[0].xyz), 0.0, 0.0, 0.0),
			vec4(0.0, length(MODEL_MATRIX[1].xyz), 0.0, 0.0),
			vec4(0.0, 0.0, length(MODEL_MATRIX[2].xyz), 0.0),
			vec4(0.0, 0.0, 0.0, 1.0));
	MODELVIEW_NORMAL_MATRIX = mat3(MODELVIEW_MATRIX);
	// Sprite3D 把 modulate 放在頂點顏色裡，是 sRGB，要轉成線性
	COLOR.rgb = mix(
			pow((COLOR.rgb + vec3(0.055)) * (1.0 / (1.0 + 0.055)), vec3(2.4)),
			COLOR.rgb * (1.0 / 12.92),
			lessThan(COLOR.rgb, vec3(0.04045)));
}

void fragment() {
	// 取樣：圖上一個像素在螢幕上佔好幾格時，結果和最近點取樣一樣銳利。
	// 佔不到兩三格時（細像素的角色在手機上大約 1.7 格），最近點取樣會讓有的像素佔一格、有的佔兩格，一走動邊緣就閃；
	// 所以在兩個像素的交界用一個螢幕像素的寬度過渡，像素還是方的，但寬度平均、不會閃
	vec2 size = vec2(textureSize(tex, 0));
	vec2 px = UV * size;
	vec2 seam = floor(px + 0.5);
	px = seam + clamp((px - seam) / max(fwidth(px), vec2(0.0001)), -0.5, 0.5);
	vec2 at = px / size;
	vec4 c = texture(tex, at) * COLOR;
	ALBEDO = c.rgb;
	ALPHA = c.a;
	ALPHA_SCISSOR_THRESHOLD = 0.5;      // 硬邊去背，才會投影
	ROUGHNESS = 1.0;
	SPECULAR = 0.0;
	AO = ambient_keep;                  // 只壓環境光，不影響直射光
	EMISSION = c.rgb * fill + texture(glow, at).rgb * glow_energy;
}

void light() {
	vec3 lc = LIGHT_COLOR / PI;         // 引擎給的燈光顏色多乘了一個圓周率
	float luma = dot(lc, vec3(0.2126, 0.7152, 0.0722));
	DIFFUSE_LIGHT += ATTENUATION * mix(lc, vec3(luma), light_desat) * light_gain;
}
