extends VBoxContainer
## Left half of the setup page: the chosen weapon's name, side view, specifications and ratings.

const UIStyle := preload("res://scripts/ui_style.gd")
# The texts and ratings follow the design mockups. The pictures are cut from the same mockups.
const INFO := {
	"rifle": {"sub": "Assault Rifle · Soviet Union", "cal": "7.62 × 39 mm", "bore": "7.62 mm", "mag": 30, "mass": "3.06 – 3.30 kg", "range": "300 m",
		"rate": [4.0, 3.0, 3.0, 2.0, 3.0]},
	"pistol": {"sub": "Pistol · Austria", "cal": "9 × 19 mm", "bore": "9 mm", "mag": 15, "mass": "610 g (хоосон)", "range": "50 m",
		"rate": [2.5, 3.0, 5.0, 4.0, 2.5]},
	"sniper": {"sub": "Designated Marksman Rifle · Soviet Union", "cal": "7.62 × 54R mm", "bore": "7.62 mm", "mag": 10, "mass": "≈ 4.30 kg", "range": "800 m",
		"rate": [4.5, 4.5, 2.0, 2.5, 1.5]},
}
const RATINGS := ["Хохирол", "Нарийвчлал", "Хөдөлгөөнт байдал", "Буцалт", "Буудлагын хурд"]

var _name: Label
var _sub: Label
var _pic: TextureRect
var _values: Array[Label] = []
var _bars: Array = []       # rows of 5 ColorRects


func _text(parent: Node, txt: String, size: int, col: Color) -> Label:
	var l := Label.new()
	l.text = txt
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", col)
	parent.add_child(l)
	return l


func _init() -> void:
	custom_minimum_size = Vector2(490, 0)
	alignment = BoxContainer.ALIGNMENT_CENTER
	add_theme_constant_override("separation", 6)
	_name = _text(self, "", 40, UIStyle.PARCHMENT)
	_sub = _text(self, "", 16, UIStyle.GOLD)
	for l in [_name, _sub]:
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER

	_pic = TextureRect.new()
	_pic.custom_minimum_size = Vector2(490, 238)
	_pic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_pic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	add_child(_pic)

	var box := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color("12232c", 0.92)
	sb.border_color = Color(UIStyle.GOLD, 0.4)
	sb.set_border_width_all(1)
	sb.set_content_margin_all(9)
	box.add_theme_stylebox_override("panel", sb)
	add_child(box)
	var cols := HBoxContainer.new()
	cols.add_theme_constant_override("separation", 12)
	box.add_child(cols)
	var specs := GridContainer.new()
	specs.columns = 2
	specs.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cols.add_child(specs)
	for key in ["• Калибр:", "• Нэрлэсэн сумны голч:", "• Магазин:", "• Жин:", "• Ашигтай тусгал:"]:
		_text(specs, key, 13, UIStyle.PARCHMENT).size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var v := _text(specs, "", 13, UIStyle.PARCHMENT)
		v.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		_values.append(v)
	cols.add_child(VSeparator.new())
	var rates := GridContainer.new()
	rates.columns = 2
	rates.add_theme_constant_override("h_separation", 10)
	cols.add_child(rates)
	for r in RATINGS:
		_text(rates, r, 13, UIStyle.PARCHMENT)
		var h := HBoxContainer.new()
		h.add_theme_constant_override("separation", 3)
		rates.add_child(h)
		var row: Array = []
		for i in 5:
			var seg := ColorRect.new()
			seg.custom_minimum_size = Vector2(14, 8)
			seg.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			seg.color = Color(1, 1, 1, 0.15)
			h.add_child(seg)
			var fill := ColorRect.new()
			fill.color = UIStyle.PARCHMENT
			seg.add_child(fill)
			row.append(fill)
		_bars.append(row)


func show_gun(id: String) -> void:
	var g: Dictionary = Data.GUNS[id]
	var d: Dictionary = INFO[id]
	_name.text = g.name
	_sub.text = d.sub
	_pic.texture = load("res://assets/ui/gun_%s.png" % id)
	var mag := "%d сум" % d.mag
	if d.mag != g.mag:
		mag += " (тоглоомд %d)" % g.mag
	var vals := [d.cal, d.bore, mag, d.mass, d.range]
	for i in vals.size():
		_values[i].text = vals[i]
	for i in _bars.size():
		for k in 5:
			(_bars[i][k] as ColorRect).size = Vector2(14.0 * clampf(float(d.rate[i]) - k, 0.0, 1.0), 8)
