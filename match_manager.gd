extends CanvasLayer
## Match: the player and the computer shooters fire at the same time, all with the same weapon, exactly SHOTS
## rounds each (the computer shooters are done within TIME_LIMIT seconds; the player has no time limit). A live table fills as shots land; then a ranked leaderboard (1st / 2nd / 3rd).
## Also holds the player's profile (name), saved in its own file.
## Phases: off, profile, setup, shooting, result (the player's paper), board.

const SHOTS := 5
const TIME_LIMIT := 30.0
const MAX_OPPONENTS := 7
const BOT_LEVEL := 7.5
const DEFAULT_NAME := "Тоглогч"
const FIRST_NAMES := ["James", "Oliver", "Jack", "Harry", "William", "Thomas", "Henry", "George", "Ethan", "Lucas", "Ryan", "Daniel",
	"Emma", "Olivia", "Sophie", "Grace", "Emily", "Chloe", "Lily", "Hannah"]
const LAST_NAMES := ["SMITH", "JOHNSON", "BROWN", "TAYLOR", "WALKER", "WRIGHT", "HARRIS", "CLARK", "LEWIS", "YOUNG", "HALL", "KING",
	"SCOTT", "GREEN", "BAKER", "ADAMS", "CARTER", "MITCHELL", "TURNER", "PARKER"]

const UIStyle := preload("res://scripts/ui_style.gd")
const SAND := UIStyle.PARCHMENT
const GOLD := UIStyle.GOLD
const INK := UIStyle.INK
const CHAR := Color("0e1a20")
const DIM := Color("9fa9a6")
const HISTORY_MAX := 100
const MEDALS := [["АЛТ", Color("ffd24a")], ["МӨНГӨ", Color("d5e2ea")], ["ХҮРЭЛ", Color("e0955f")]]

var main: Node
var phase := "off"
var profile_path := "user://profile.cfg"
var player_name := ""
var stats := blank_stats()     # everything the player has achieved, saved with the profile
var _logged_session := -1
var form := 9.3                # the player's recent points per shot; the opponents shoot around this level
var opponents := 7
var place := "field"
var dist := 25
var gun := "rifle"
var bots: Array = []           # {name, shots: [float], times: [float]}
var clock := 0.0               # seconds of shooting, shared by everyone
var results: Array = []        # final entries {name, me, shots, total, best}
var _after_profile := "home"
var _saved_cfg: Dictionary = {}
var _saved_auto := false
var _root: Control
var _table: VBoxContainer
var _table_key := ""


func setup(m: Node) -> void:
	main = m
	layer = 20
	if main.selftest:
		profile_path = "user://profile_selftest.cfg"
	else:
		load_profile()
	_root = Control.new()
	_root.theme = main.hud.theme_res
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_root)
	main.session.state_changed.connect(_on_state)


static func blank_stats() -> Dictionary:
	return {"matches": 0, "gold": 0, "silver": 0, "bronze": 0, "shots": 0, "tens": 0,
		"match_best": {}, "history": [], "train_sessions": 0, "train_best": {}}


func load_profile() -> void:
	stats = blank_stats()
	var f := ConfigFile.new()
	if f.load(profile_path) == OK:
		player_name = str(f.get_value("profile", "name", "")).strip_edges().left(18)
		form = clampf(float(f.get_value("profile", "form", 9.3)), 0.0, 10.9)
		var saved = f.get_value("profile", "stats", {})
		if saved is Dictionary:
			for k in stats:
				if saved.has(k) and typeof(saved[k]) == typeof(stats[k]):
					stats[k] = saved[k]


func save_profile() -> void:
	var f := ConfigFile.new()
	f.set_value("profile", "name", player_name)
	f.set_value("profile", "form", form)
	f.set_value("profile", "stats", stats)
	f.save(profile_path)


func _today() -> String:
	return Time.get_date_string_from_system()


func _count_shots(points: Array) -> void:
	stats.shots += points.size()
	stats.tens += points.filter(func(p: float) -> bool: return p >= 10.0).size()


## One finished match: medals, the best total per weapon and a history line.
func record_match(mine: Dictionary, rank: int) -> void:
	stats.matches += 1
	if rank <= 3:
		stats[["gold", "silver", "bronze"][rank - 1]] += 1
	_count_shots(mine.shots)
	stats.match_best[gun] = maxf(float(stats.match_best.get(gun, 0.0)), mine.total)
	stats.history.push_front({"date": _today(), "gun": gun, "place": place, "dist": dist, "rank": rank,
		"of": bots.size() + 1, "total": mine.total})
	stats.history = stats.history.slice(0, HISTORY_MAX)


## One finished training session (ТОГЛОХ): counted once, however often the paper is looked at again.
func _record_training() -> void:
	var s: SessionManager = main.session
	if not s.finished or s.shots.is_empty() or s.started_at == _logged_session or not s.is_paper():
		return
	_logged_session = s.started_at
	stats.train_sessions += 1
	_count_shots(s.shots.map(func(sh: Dictionary) -> float: return shot_points(sh)))
	var key := "%s_%d" % [main.cfg.gun, int(main.session_distance)]
	stats.train_best[key] = maxf(float(stats.train_best.get(key, 0.0)), s.score)
	save_profile()


func shown_name() -> String:
	return player_name if player_name != "" else DEFAULT_NAME


func _enter() -> void:
	if phase == "off":
		_saved_cfg = main.cfg.duplicate()
		_saved_auto = main.auto_send
	main.hud.visible = false


## From the home page: a player without a name fills in the profile first.
func open() -> void:
	_enter()
	if player_name == "":
		open_profile("setup")
	else:
		_show_setup()


func open_profile(after := "home") -> void:
	_enter()
	_after_profile = after
	_show_profile()


func _profile_done(text: String) -> void:
	player_name = text.strip_edges().left(18)
	save_profile()                      # stays on the page: only БУЦАХ leaves it


## БУЦАХ on the profile page: back to the match setup if it was opened on the way there (and there is a name).
func _profile_back() -> void:
	if _after_profile == "setup" and player_name != "":
		_show_setup()
	else:
		close()


## Leaves the match and puts the player's own menu choices back.
func close() -> void:
	if phase == "off":
		return
	phase = "off"
	_clear()
	for k in _saved_cfg:
		main.cfg[k] = _saved_cfg[k]
	main.auto_send = _saved_auto
	main.hud.btn["restart"].visible = true
	main.hud.visible = true
	main.hud.show_page("home")
	main._show_menu()


func distances() -> Array:
	return Data.distances(place, gun)


func start_match() -> void:
	opponents = clampi(opponents, 1, MAX_OPPONENTS)
	if not dist in distances():
		dist = distances()[0]
	_make_bots()
	results.clear()
	clock = 0.0
	phase = "shooting"
	_clear()
	var c: Dictionary = main.cfg
	c.gun = gun
	c.place = place
	c.dist = dist
	c.mode = "precision"
	c.stance = "stand"
	c.ttype = "circle"
	c.tsize = 0
	c.single = true
	main.auto_send = true
	main.hud.visible = true
	main.hud.btn["restart"].visible = false      # no second attempts
	main._show_menu()
	main.start_game()
	main.ammo = SHOTS
	main.reserve = 0
	# no clock for the player: the match ends only when all SHOTS rounds are fired, like everyone else's
	main.session.timed = false
	if not main.selftest:
		main.begin_loading()
	_make_table()


## The opponents: random English names and average marksmanship (about BOT_LEVEL points a shot, roughly 36 of 50),
## whatever the player's own level; each has a form on the day and now and then a pulled shot.
func _make_bots() -> void:
	var first := FIRST_NAMES.duplicate()
	var last := LAST_NAMES.duplicate()
	first.shuffle()
	last.shuffle()
	bots.clear()
	for i in opponents:
		var day := clampf(randfn(BOT_LEVEL, 0.5), 6.5, 8.5)
		var pts: Array = []
		var times: Array = []
		for k in SHOTS:
			var p := randfn(day, 1.0)
			if randf() < 0.10:
				p -= randf_range(1.5, 3.5)
			pts.append(snappedf(clampf(p, 0.0, 10.9), 0.1))
		var t := randf_range(2.0, 6.0)
		for k in SHOTS:
			times.append(t)
			t += randf_range(2.5, 5.4)           # last shot at 27.6 s at the latest
		bots.append({"name": "%s %s" % [first[i], last[i]], "shots": pts, "times": times})


## True while the player still holds match rounds: shooting cannot be ended yet.
func must_keep_shooting() -> bool:
	return phase == "shooting" and main.ammo > 0


func _my_points() -> Array:
	var pts: Array = []
	for s in main.session.shots:
		if s.result != "flying":
			pts.append(shot_points(s))
	return pts


func _entry(n: String, me: bool, pts: Array) -> Dictionary:
	var total := 0.0
	var best := 0.0
	for p in pts:
		total += p
		best = maxf(best, p)
	return {"name": n, "me": me, "shots": pts, "total": snappedf(total, 0.1), "best": best}


## Everyone's score at this moment of the match.
func standings() -> Array:
	var r: Array = [_entry(shown_name(), true, _my_points())]
	for b in bots:
		var fired := 0
		for t in b.times:
			if clock >= t:
				fired += 1
		r.append(_entry(b.name, false, b.shots.slice(0, fired)))
	return _sorted(r)


func _process(delta: float) -> void:
	if phase != "shooting" and phase != "result":
		return
	if main.session.state in ["play", "ceasefire", "retrieve", "inspect"]:
		var before := clock
		clock += delta
		for b in bots:
			for t in b.times:
				if before < t and clock >= t:
					main.sfx("shot_sniper" if gun == "sniper" else ("shot_pistol" if gun == "pistol" else "shot_rifle"), -16.0, randf_range(0.93, 1.07))
	_update_table()


## One shot in points, with a decimal for closeness to the centre (at most 10.9).
func shot_points(s: Dictionary) -> float:
	if not s.scoring:
		return 0.0
	var extra := 0.9 * float(s.acc)
	if main.target.type != "torso":
		var f: float = float(s.d) / main.target.R * 10.0
		extra = 0.9 * (1.0 - (f - (10.0 - float(s.score))))
	return snappedf(float(s.score) + clampf(extra, 0.0, 0.9), 0.1)


func _on_state(_old: String, new: String) -> void:
	if phase == "off" and new == "inspect":
		_record_training.call_deferred()
	if phase != "shooting":
		return
	if new == "menu" and clock > 0.0:          # left through the pause menu: the match is abandoned
		close.call_deferred()
	elif new == "inspect":
		_finish.call_deferred()


## The player is done. Opponents still shooting carry on until the final table is asked for.
func _finish() -> void:
	if phase != "shooting":
		return
	phase = "result"
	var pts := _my_points()
	while pts.size() < SHOTS:
		pts.append(0.0)
	var mine := _entry(shown_name(), true, pts)
	form = lerpf(form, mine.total / SHOTS, 0.5)
	var everyone: Array = [mine]
	for b in bots:
		everyone.append(_entry(b.name, false, b.shots))
	var order := _sorted(everyone)
	for i in order.size():
		if order[i].me:
			record_match(mine, i + 1)
	save_profile()
	_show_result(mine)


func show_final() -> void:
	clock = TIME_LIMIT
	var mine := _my_points()
	while mine.size() < SHOTS:
		mine.append(0.0)
	results = [_entry(shown_name(), true, mine)]
	for b in bots:
		results.append(_entry(b.name, false, b.shots))
	results = _sorted(results)
	phase = "board"
	main._show_menu()
	main.hud.visible = false
	_show_board()


func _sorted(list: Array) -> Array:
	list.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return a.total > b.total if not is_equal_approx(a.total, b.total) else a.best > b.best)
	return list


# ---------------------------------------------------------------- screens
func _clear() -> void:
	for c in _root.get_children():
		_root.remove_child(c)
		c.queue_free()
	_table = null


func _box_style(col: Color, border := Color(0, 0, 0, 0), pad := 8) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = col
	s.border_color = border
	s.set_border_width_all(1 if border.a > 0.0 else 0)
	s.content_margin_left = pad
	s.content_margin_right = pad
	s.content_margin_top = 3
	s.content_margin_bottom = 3
	return s


func _label(text: String, size: int, parent: Node, col := SAND, width := 0) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", col)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	l.custom_minimum_size.x = width
	parent.add_child(l)
	return l


## A chip in the game's button style; `selected` shows it pressed (parchment).
func _button(text: String, parent: Node, cb: Callable, selected := false, width := 150) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(width, 40)
	b.add_theme_font_size_override("font_size", 17)
	b.toggle_mode = selected
	b.set_pressed_no_signal(selected)
	b.pressed.connect(cb)
	parent.add_child(b)
	return b


## The main menu's banners, side by side.
func _foot(parent: Node, items: Array) -> void:
	var h := _row(parent)
	h.add_theme_constant_override("separation", 96)
	for it in items:
		main.hud._banner(it[0], h, it[1], 19, 190)


func _title(text: String, parent: Node, size := 36) -> void:
	var l := _label(text, size, parent)
	l.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.85))
	l.add_theme_constant_override("outline_size", 6)


func _row(parent: Node) -> HBoxContainer:
	var h := HBoxContainer.new()
	h.alignment = BoxContainer.ALIGNMENT_CENTER
	h.add_theme_constant_override("separation", 10)
	parent.add_child(h)
	return h


## A full page like the main menu: dusky backdrop, dark sheet with the thin gold frame; returns the column.
func _panel(width := 700) -> VBoxContainer:
	_clear()
	var shade := ColorRect.new()
	var sh := Shader.new()
	sh.code = UIStyle.BACKDROP
	var mat := ShaderMaterial.new()
	mat.shader = sh
	shade.material = mat
	shade.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.add_child(shade)
	var cc := CenterContainer.new()
	cc.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.add_child(cc)
	return _sheet(cc, width, 0.82)


func _sheet(parent: Node, width: int, alpha: float) -> VBoxContainer:
	var pc := PanelContainer.new()
	pc.custom_minimum_size = Vector2(width, 0)
	pc.add_theme_stylebox_override("panel", _box_style(Color(CHAR, alpha), Color(0, 0, 0, 0), 0))
	parent.add_child(pc)
	var margin := MarginContainer.new()
	for side in ["left", "right"]:
		margin.add_theme_constant_override("margin_" + side, 44)
	for side in ["top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 18)
	pc.add_child(margin)
	pc.add_child(UIStyle.Frame.new())
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 8)
	margin.add_child(v)
	return v


func _show_profile() -> void:
	phase = "profile"
	var v := _panel(860)
	_title("ПРОФАЙЛ", v, 32)
	var nr := _row(v)
	var e := LineEdit.new()
	e.text = player_name
	e.placeholder_text = "Нэрээ оруулна уу"
	e.max_length = 18
	e.alignment = HORIZONTAL_ALIGNMENT_CENTER
	e.custom_minimum_size = Vector2(320, 40)
	e.add_theme_font_size_override("font_size", 20)
	e.text_submitted.connect(func(t: String) -> void:
		if t.strip_edges() != "":
			_profile_done(t))
	nr.add_child(e)
	var save := _button("ХАДГАЛАХ", nr, func() -> void: _profile_done(e.text), false, 170)
	save.disabled = player_name == ""
	# the button confirms the save, and offers it again as soon as the name is edited
	var saved := func(_t := "") -> void:
		save.text = "ХАДГАЛЛАА ✓"
		save.disabled = true
	save.pressed.connect(saved)
	e.text_submitted.connect(func(t: String) -> void:
		if t.strip_edges() != "":
			saved.call())
	e.text_changed.connect(func(t: String) -> void:
		save.text = "ХАДГАЛАХ"
		save.disabled = t.strip_edges() == "")

	var tiles := _row(v)
	for t in [["Тэмцээн", stats.matches, SAND], ["Алт", stats.gold, MEDALS[0][1]], ["Мөнгө", stats.silver, MEDALS[1][1]],
			["Хүрэл", stats.bronze, MEDALS[2][1]], ["Дасгал", stats.train_sessions, SAND], ["Сум", stats.shots, SAND], ["10+ оноо", stats.tens, SAND]]:
		var box := PanelContainer.new()
		box.add_theme_stylebox_override("panel", _box_style(Color(CHAR, 0.75), Color(GOLD, 0.55)))
		box.custom_minimum_size = Vector2(98, 0)
		tiles.add_child(box)
		var col := VBoxContainer.new()
		col.add_theme_constant_override("separation", 0)
		box.add_child(col)
		_label(str(t[1]), 24, col, t[2])
		_label(t[0], 12, col, DIM)

	_label("ДЭЭД АМЖИЛТ", 14, v, GOLD)
	var grid := GridContainer.new()
	grid.columns = 3
	grid.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	grid.add_theme_constant_override("h_separation", 24)
	v.add_child(grid)
	for h in ["Буу", "Тэмцээн", "Дасгал (зай: оноо)"]:
		_label(h, 13, grid, DIM)
	for id: String in Data.GUN_ORDER:
		_label(Data.GUNS[id].name, 15, grid)
		_label("%.1f" % stats.match_best[id] if stats.match_best.has(id) else "–", 15, grid)
		var parts := PackedStringArray()
		for d in [10, 25, 50, 100, 200]:
			var key := "%s_%d" % [id, d]
			if stats.train_best.has(key):
				parts.append("%d м: %d" % [d, int(round(stats.train_best[key]))])
		_label("   ".join(parts) if parts.size() > 0 else "–", 15, grid)

	_label("ТЭМЦЭЭНИЙ ТҮҮХ", 14, v, GOLD)
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(0, 112)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	v.add_child(scroll)
	var list := VBoxContainer.new()
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list.add_theme_constant_override("separation", 2)
	scroll.add_child(list)
	if stats.history.is_empty():
		_label("Одоогоор тэмцээнд оролцоогүй байна.", 14, list, DIM)
	for m: Dictionary in stats.history:
		var col: Color = MEDALS[m.rank - 1][1] if m.rank <= 3 else SAND
		_label("%s   ·   %s   ·   %d м%s   ·   %d/%d байр   ·   %.1f" % [m.date, Data.GUNS[m.gun].name, m.dist,
			" (заал)" if m.place == "indoor" else "", m.rank, m.of, m.total], 14, list, col)
	_foot(v, [["БУЦАХ", _profile_back]])


func _show_setup() -> void:
	phase = "setup"
	if not dist in distances():
		dist = distances()[0]
	var v := _panel()
	_title("ТЭМЦЭЭН", v)
	_label("Бүгд нэг буугаар, хүн бүр яг %d сум буудна." % SHOTS, 15, v)
	var who := _row(v)
	_label(shown_name(), 22, who)
	_button("ПРОФАЙЛ", who, func() -> void: open_profile("setup"), false, 130)
	var gr := _row(v)
	for id: String in Data.GUN_ORDER:
		_button(Data.GUNS[id].name, gr, func() -> void:
			gun = id
			_show_setup(), gun == id, 180)
	var pr := _row(v)
	for i in Data.PLACES.size():
		var p: String = Data.PLACES[i]
		_button(Data.PLACE_NAMES[i], pr, func() -> void:
			place = p
			_show_setup(), place == p, 200)
	var dr := _row(v)
	for d: int in distances():
		_button("%d м" % d, dr, func() -> void:
			dist = d
			_show_setup(), dist == d, 120)
	var counts := _row(v)
	_label("Өрсөлдөгч", 18, counts, SAND, 120)
	_button("−", counts, func() -> void:
		opponents = maxi(1, opponents - 1)
		_show_setup(), false, 44)
	_label(str(opponents), 22, counts, SAND, 30)
	_button("+", counts, func() -> void:
		opponents = mini(MAX_OPPONENTS, opponents + 1)
		_show_setup(), false, 44)
	_foot(v, [["БУЦАХ", close], ["ЭХЛЭХ", start_match]])


func _make_table() -> void:
	var pc := PanelContainer.new()
	pc.add_theme_stylebox_override("panel", _box_style(Color(CHAR, 0.72), Color(GOLD, 0.6), 10))
	pc.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pc.position = Vector2(14, 110)
	_root.add_child(pc)
	_table = VBoxContainer.new()
	_table.add_theme_constant_override("separation", 2)
	pc.add_child(_table)
	_table_key = ""
	_update_table()


## Live table on the left: rank, name, shots fired, total.
func _update_table() -> void:
	if _table == null:
		return
	var list := standings()
	var key := str(list.map(func(e: Dictionary) -> String: return "%s%d%.1f" % [e.name, e.shots.size(), e.total]))
	if key == _table_key:
		return
	_table_key = key
	for c in _table.get_children():
		_table.remove_child(c)
		c.queue_free()
	for i in list.size():
		var e: Dictionary = list[i]
		var h := HBoxContainer.new()
		_table.add_child(h)
		var col: Color = MEDALS[0][1] if e.me else SAND
		_label(str(i + 1), 14, h, col, 20)
		var n := _label(e.name, 14, h, col, 140)
		n.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
		n.clip_text = true
		_label("%d/%d" % [e.shots.size(), SHOTS], 12, h, DIM, 30)
		_label("%.1f" % e.total, 15, h, col, 44)


## The player's own paper stays visible behind a small score card at the bottom; the live table keeps running.
func _show_result(mine: Dictionary) -> void:
	_clear()
	main.hud.visible = false
	var shade := Control.new()
	shade.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.add_child(shade)
	_make_table()
	var holder := VBoxContainer.new()
	holder.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	holder.grow_horizontal = Control.GROW_DIRECTION_BOTH
	holder.grow_vertical = Control.GROW_DIRECTION_BEGIN
	holder.offset_bottom = -16
	_root.add_child(holder)
	var v := _sheet(holder, 520, 0.9)
	_label("%s  ·  %s" % [mine.name, Data.GUNS[gun].name], 18, v)
	_label("   ".join(PackedStringArray(mine.shots.map(func(p: float) -> String: return "%.1f" % p))), 18, v)
	_label("Нийт: %.1f" % mine.total, 30, v, MEDALS[0][1])
	_foot(v, [["ЭЦСИЙН ДҮН", show_final]])


func _cell(parent: Node, text: String, width: int, bg: Color, fg: Color, size := 18, border := Color(GOLD, 0.45)) -> void:
	var pc := PanelContainer.new()
	pc.add_theme_stylebox_override("panel", _box_style(bg, border, 10))
	pc.custom_minimum_size = Vector2(width, 34)
	parent.add_child(pc)
	_label(text, size, pc, fg)


func _show_board() -> void:
	var v := _panel(760)
	v.add_theme_constant_override("separation", 5)
	_title("ЭЦСИЙН ДҮН", v, 32)
	_label("%s  ·  %s  ·  %d м  ·  %d сум" % [Data.GUNS[gun].name, Data.PLACE_NAMES[Data.PLACES.find(place)], dist, SHOTS], 15, v, GOLD)
	for i in results.size():
		var e: Dictionary = results[i]
		var bg := SAND if e.me else Color(CHAR, 0.8)
		var fg := INK if e.me else SAND
		var h := _row(v)
		h.add_theme_constant_override("separation", 4)
		_cell(h, str(i + 1), 48, bg, MEDALS[i][1] if i < 3 and not e.me else fg)
		_cell(h, e.name, 340, bg, fg)
		_cell(h, "%.1f" % e.total, 100, bg, fg, 21)
		if i < 3:
			_cell(h, MEDALS[i][0], 130, Color(CHAR, 0.85), MEDALS[i][1], 17, MEDALS[i][1])
		else:
			_cell(h, "%d БАЙР" % (i + 1), 130, Color(CHAR, 0.8), DIM, 14)
	_spacer(v, 4)
	_foot(v, [["ДАХИН", start_match], ["ТОХИРГОО", _show_setup], ["ЦЭС", close]])


func _spacer(parent: Node, h: int) -> void:
	var c := Control.new()
	c.custom_minimum_size = Vector2(0, h)
	parent.add_child(c)
