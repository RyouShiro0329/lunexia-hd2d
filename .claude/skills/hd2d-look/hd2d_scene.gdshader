shader_type spatial;
// 場景貼圖專用的著色器（地面、牆、屋頂），由 hd2d.gd 的 pixel_material、face_material、slope_material 掛上去，不要直接用。
// 說明在技能 hd2d-look。它做三件事：
// 1. 決定貼圖怎麼對到模型上（mapping），三種都是每公尺 px_per_m 個像素，像素才會和角色一樣大：
//    0 照世界座標鋪：物體不管多大、哪一面都對得上，但只適合水平和垂直的面（地面、牆）。
//    1 一面一張：整張圖照模型的 UV 貼滿那個面（房子的正面牆）。面的大小要等於圖的像素數除以 px_per_m。
//    2 照模型的 UV 鋪，UV 的單位是公尺（斜屋頂）。斜面用 0 的話貼圖會沿著斜坡被拉長。
// 2. 取樣：圖上一個像素在螢幕上佔超過一格時，交界用一個螢幕像素寬過渡，像素還是方的、走動時不閃（和角色著色器相同）；
//    佔不到一格時（遠處、鏡頭拉遠）改用貼圖的縮小版平均，才不會閃成雜點。所以貼圖要帶縮小版（mipmap）。
// 3. glow 圖上有顏色的地方會發光（亮著的窗、燈）。強度要超過泛光的門檻才會暈開。

uniform sampler2D tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D glow : source_color, filter_linear_mipmap, repeat_enable, hint_default_black;
uniform float glow_energy = 0.0;
uniform float px_per_m = 88.0;
uniform int mapping = 0;
uniform vec3 tint : source_color = vec3(1.0);

varying vec3 wpos;
varying vec3 wnrm;

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	wnrm = normalize(MODEL_NORMAL_MATRIX * NORMAL);
}

void fragment() {
	vec2 size = vec2(textureSize(tex, 0));
	vec2 uv;
	vec2 dx;
	vec2 dy;
	if (mapping != 0) {
		uv = UV;
		dx = dFdx(UV);
		dy = dFdy(UV);
		if (mapping == 2) {
			vec2 k = vec2(px_per_m) / size;
			uv *= k;
			dx *= k;
			dy *= k;
		}
	} else {
		// 看這個面主要朝哪個方向，就從那個方向把貼圖投上去。圖的上方永遠是世界的上方（牆）或北方（地面）
		vec3 n = abs(wnrm);
		vec3 px3 = dFdx(wpos);
		vec3 py3 = dFdy(wpos);
		if (n.y >= n.x && n.y >= n.z) {
			uv = wpos.xz;
			dx = px3.xz;
			dy = py3.xz;
		} else if (n.x >= n.z) {
			float s = sign(wnrm.x);
			uv = vec2(-s * wpos.z, -wpos.y);
			dx = vec2(-s * px3.z, -px3.y);
			dy = vec2(-s * py3.z, -py3.y);
		} else {
			float s = sign(wnrm.z);
			uv = vec2(s * wpos.x, -wpos.y);
			dx = vec2(s * px3.x, -px3.y);
			dy = vec2(s * py3.x, -py3.y);
		}
		vec2 k = vec2(px_per_m) / size;
		uv *= k;
		dx *= k;
		dy *= k;
	}
	vec2 px = uv * size;
	// 圖上一個像素在螢幕上佔幾分之一格的倒數；超過 1（縮小）就不再收窄交界，交給縮小版去平均
	vec2 fw = clamp((abs(dx) + abs(dy)) * size, vec2(0.0001), vec2(1.0));
	vec2 seam = floor(px + 0.5);
	px = seam + clamp((px - seam) / fw, -0.5, 0.5);
	if (mapping == 1) {
		px = clamp(px, vec2(0.5), size - vec2(0.5));     // 一面一張時不要取到對邊的像素
	}
	vec2 at = px / size;
	ALBEDO = textureGrad(tex, at, dx, dy).rgb * tint;
	ROUGHNESS = 1.0;
	SPECULAR = 0.5;
	EMISSION = textureGrad(glow, at, dx, dy).rgb * glow_energy;
}
