extends Control
## Sniper scope, plus the wind dial: an arrow showing where the wind is blowing,
## seen from above with "up" = downrange. Arrow length grows with wind speed.

var main: Node


func _process(_delta: float) -> void:
	queue_redraw()


func _draw() -> void:
	if main == null:
		return
	var st: String = main.session.state
	if st == "play" or st == "count":
		_draw_sight()
	if st != "menu" and st != "results" and st != "inspect" and st != "preview":
		_draw_wind_dial()


## Hip fire shows a crosshair. Aiming (right button) removes it: the AKM and Glock use their own iron sights,
## the SVD scope draws two black lines.
func _draw_sight() -> void:
	var c := size / 2.0
	if main.scope_on:
		var r := size.y * 0.42
		var w := size.length()
		draw_arc(c, r + w / 2.0, 0.0, TAU, 128, Color.BLACK, w)
		draw_line(Vector2(c.x - r, c.y), Vector2(c.x + r, c.y), Color(0, 0, 0, 0.8), 1.5)
		draw_line(Vector2(c.x, c.y - r), Vector2(c.x, c.y + r), Color(0, 0, 0, 0.8), 1.5)
	elif not main.scoped:
		var col := Color(1, 0.55, 0.2) if main.hit_fx > 0.0 else Color(1, 1, 1, 0.9)
		var gap: float = 7.0 + main.kick * 90.0
		for d in [Vector2.LEFT, Vector2.RIGHT, Vector2.UP, Vector2.DOWN]:
			draw_line(c + d * gap, c + d * (gap + 9.0), col, 2.0)


func _draw_wind_dial() -> void:
	var w: WindManager = main.wind
	var c := Vector2(size.x - 108.0, 104.0)
	var r := 48.0
	draw_circle(c, r + 6.0, Color(0.12, 0.14, 0.16, 0.78))
	draw_arc(c, r + 6.0, 0.0, TAU, 48, Color(0.76, 0.68, 0.46), 2.0, true)
	for i in 8:
		var a := TAU * float(i) / 8.0
		var d := Vector2(cos(a), sin(a))
		draw_line(c + d * (r - 2.0), c + d * (r + 3.0), Color(0.76, 0.68, 0.46), 1.5 if i % 2 == 0 else 1.0)
	# downrange marker (shooter is at the bottom, target at the top)
	draw_colored_polygon(PackedVector2Array([c + Vector2(0, -r - 5.0), c + Vector2(-5, -r + 3.0), c + Vector2(5, -r + 3.0)]), Color(0.85, 0.5, 0.2))
	if w.speed < 0.15:
		draw_circle(c, 4.0, Color(0.9, 0.85, 0.65))
		return
	var dir := Vector2(w.vec.x, w.vec.z).normalized()
	var perp := Vector2(-dir.y, dir.x)
	var len := clampf(14.0 + w.speed * 3.2, 16.0, r - 4.0)
	var tail := c - dir * len * 0.75
	var tip := c + dir * len * 0.75
	var col := Color(1.0, 0.72, 0.28) if w.is_gusting() else Color(0.95, 0.55, 0.15)
	var wd := 3.0 + minf(4.0, w.speed * 0.4)
	draw_colored_polygon(PackedVector2Array([tail + perp * wd * 0.5, tip - dir * 12.0 + perp * wd * 0.5, tip - dir * 12.0 - perp * wd * 0.5, tail - perp * wd * 0.5]), col)
	draw_colored_polygon(PackedVector2Array([tip, tip - dir * 14.0 + perp * 8.0, tip - dir * 14.0 - perp * 8.0]), col)
