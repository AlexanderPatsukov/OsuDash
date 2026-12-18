class_name GDUI
extends RefCounted
## Fonts, labels and panels in Geometry Dash style.

static var _font: Font
static var _gold_shader: Shader

const GOLD_SHADER := """
shader_type canvas_item;
uniform vec4 top_color : source_color = vec4(1.0, 0.96, 0.45, 1.0);
uniform vec4 bottom_color : source_color = vec4(1.0, 0.56, 0.06, 1.0);
uniform float y0 = 0.0;
uniform float y1 = 64.0;
varying float vy;
void vertex() { vy = VERTEX.y; }
void fragment() {
	vec4 c = COLOR;
	float lum = max(c.r, max(c.g, c.b));
	float t = clamp((vy - y0) / max(y1 - y0, 1.0), 0.0, 1.0);
	vec3 g = mix(top_color.rgb, bottom_color.rgb, t);
	c.rgb = mix(c.rgb, g * lum, step(0.5, lum));
	COLOR = c;
}
"""


static func font() -> Font:
	if _font == null:
		for fname in ["font.ttf", "font.otf", "Pusab.ttf", "pusab.ttf"]:
			if FileAccess.file_exists("user://pack/" + fname):
				var ff := FontFile.new()
				if ff.load_dynamic_font(ProjectSettings.globalize_path("user://pack/" + fname)) == OK:
					_font = ff
					return _font
		if FileAccess.file_exists("user://pack/bigFont.fnt"):
			var bf := FontFile.new()
			if bf.load_bitmap_font(ProjectSettings.globalize_path("user://pack/bigFont.fnt")) == OK:
				_font = bf
				return _font
		var f := SystemFont.new()
		f.font_names = PackedStringArray(["Pusab", "Arial Black", "Segoe UI Black", "Impact", "Arial"])
		f.font_weight = 900
		f.antialiasing = TextServer.FONT_ANTIALIASING_GRAY
		_font = f
	return _font


static func settings(size: int, color: Color = Color.WHITE, outline: int = -1) -> LabelSettings:
	var ls := LabelSettings.new()
	ls.font = font()
	ls.font_size = size
	ls.font_color = color
	ls.outline_size = outline if outline >= 0 else maxi(int(size * 0.3), 4)
	ls.outline_color = Color.BLACK
	ls.shadow_size = 0
	return ls


static func label(text: String, size: int, color: Color = Color.WHITE, align: int = HORIZONTAL_ALIGNMENT_CENTER) -> Label:
	var l := Label.new()
	l.text = text
	l.label_settings = settings(size, color)
	l.horizontal_alignment = align
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l


static func gold_label(text: String, size: int, align: int = HORIZONTAL_ALIGNMENT_CENTER) -> Label:
	var l := label(text, size, Color.WHITE, align)
	if _gold_shader == null:
		_gold_shader = Shader.new()
		_gold_shader.code = GOLD_SHADER
	var m := ShaderMaterial.new()
	m.shader = _gold_shader
	l.material = m
	l.resized.connect(func():
		m.set_shader_parameter("y0", l.size.y * 0.5 - size * 0.45)
		m.set_shader_parameter("y1", l.size.y * 0.5 + size * 0.45))
	return l


static func brown_style(radius: int = 20) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color8(171, 92, 45)
	sb.border_color = Color8(84, 38, 12)
	sb.set_border_width_all(5)
	sb.set_corner_radius_all(radius)
	sb.shadow_color = Color(0, 0, 0, 0.35)
	sb.shadow_size = 8
	sb.shadow_offset = Vector2(0, 5)
	return sb


static func blue_style(radius: int = 20) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color8(0, 56, 141, 230)
	sb.border_color = Color8(0, 20, 60)
	sb.set_border_width_all(4)
	sb.set_corner_radius_all(radius)
	return sb


static func dark_style(radius: int = 16, alpha: float = 0.45) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0, 0, 0, alpha)
	sb.set_corner_radius_all(radius)
	return sb


static func panel(style: StyleBox) -> Panel:
	var p := Panel.new()
	p.add_theme_stylebox_override("panel", style)
	return p


static func full_rect(c: Control) -> Control:
	c.set_anchors_preset(Control.PRESET_FULL_RECT)
	c.offset_left = 0
	c.offset_top = 0
	c.offset_right = 0
	c.offset_bottom = 0
	return c


static func place(c: Control, anchor: Vector2, pos: Vector2, size: Vector2) -> Control:
	# anchor in 0..1 of parent, pos = offset of the control's centre from the anchor point
	c.anchor_left = anchor.x
	c.anchor_right = anchor.x
	c.anchor_top = anchor.y
	c.anchor_bottom = anchor.y
	c.offset_left = pos.x - size.x * 0.5
	c.offset_right = pos.x + size.x * 0.5
	c.offset_top = pos.y - size.y * 0.5
	c.offset_bottom = pos.y + size.y * 0.5
	return c


static func fmt_time(sec: float) -> String:
	var s := int(sec)
	return "%d:%02d" % [s / 60, s % 60]
