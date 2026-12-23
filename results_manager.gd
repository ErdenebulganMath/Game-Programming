class_name ResultsManager
extends RefCounted
## Turns a finished session into a summary dictionary, and draws the target map (rings, every hole,
## group circle, point-of-impact marker) used on the results screen.


static func compute(main: Node) -> Dictionary:
	var s: SessionManager = main.session
	var cfg: Dictionary = main.cfg
	var mode: Dictionary = Data.MODES[s.mode]
	var paper: bool = mode.paper
	var total := s.shots.size()
	var scoring := 0
	var on_paper := 0
	var acc_sum := 0.0
	var best: Dictionary = {}
	for sh in s.shots:
		if sh.scoring:
			scoring += 1
			if best.is_empty() or sh.score > best.score:
				best = sh
		if sh.result == "paper":
			on_paper += 1
		acc_sum += sh.acc if paper else (1.0 if sh.scoring else 0.0)
	var res := {
		"mode": s.mode, "mode_name": mode.name, "paper": paper,
		"gun": Data.GUNS[cfg.gun].name, "shots": total, "hits": scoring, "misses": total - scoring,
		"on_paper": on_paper, "score": s.score,
		"accuracy": (acc_sum / float(total) * 100.0) if total > 0 else 0.0,
		"best": best, "duration": s.elapsed, "wind": main.wind.summary(),
		"combo": s.max_combo, "bull": s.bull, "per_min": (float(total) / maxf(1.0, s.elapsed) * 60.0),
		"distance": main.session_distance, "timed": s.timed, "planned": s.duration,
	}
	if paper:
		var tm: TargetManager = main.target
		res["target_name"] = Data.TARGET_TYPES[tm.type].name
		res["size_cm"] = tm.size_m * 100.0
		res["group"] = tm.group_stats()
		res["max_per_shot"] = tm.max_per_shot()
		res["target_type"] = tm.type
	var grade := "C"
	if paper:
		var ratio: float = s.score / maxf(1.0, res.max_per_shot * float(maxi(total, 1)))
		var gr: Array = mode.grades
		if total == 0:
			grade = "-"
		elif ratio >= gr[0]:
			grade = "S"
		elif ratio >= gr[1]:
			grade = "A"
		elif ratio >= gr[2]:
			grade = "B"
		res["ratio"] = ratio
	else:
		var gr2: Array = mode.grades
		var k: float = Data.GUNS[cfg.gun].k * (s.duration / 60.0)
		if s.score >= gr2[0] * k:
			grade = "S"
		elif s.score >= gr2[1] * k:
			grade = "A"
		elif s.score >= gr2[2] * k:
			grade = "B"
	res["grade"] = grade
	return res


static func record_key(main: Node) -> String:
	var cfg: Dictionary = main.cfg
	if Data.MODES[main.session.mode].paper:
		return "best_%s_%s_%d_%s_%d" % [main.session.mode, cfg.gun, int(main.session_distance), main.target.type, int(cfg.wind)]
	return "best_%s_%s_%d" % [main.session.mode, cfg.gun, int(cfg.diff)]


static func wind_text(w: Dictionary) -> String:
	return "%s · дундаж %.1f м/с · шуурга %.1f хүртэл · %s зүгээс" % [w.level, w.avg, w.max, w.from]


# ---------------------------------------------------------------------------------------------
class TargetMap extends Control:
	var type := "circle"
	var R := 0.25
	var sheet := Vector2(0.6, 0.6)
	var hits: Array = []
	var group: Dictionary = {}
	var show_numbers := true

	func set_data(tm: TargetManager) -> void:
		type = tm.type
		R = tm.R
		sheet = tm.sheet
		hits = tm.hits.duplicate()
		group = tm.group_stats()
		queue_redraw()

	func _to_px(p: Vector2, sc: float, c: Vector2) -> Vector2:
		return c + Vector2(p.x, -p.y) * sc

	func _draw() -> void:
		var c := size * 0.5
		var sc := minf((size.x - 16.0) / sheet.x, (size.y - 16.0) / sheet.y)
		var paper := Color(0.93, 0.91, 0.84)
		draw_rect(Rect2(c - sheet * sc * 0.5, sheet * sc), paper)
		var ink := Color(0.08, 0.08, 0.08)
		if type == "torso":
			draw_texture_rect(TargetManager.torso_texture(), Rect2(c - sheet * sc * 0.5, sheet * sc), false)
		elif type == "silhouette":
			var h := sheet.y * sc
			var polyd := PackedVector2Array()
			for p in TargetManager.SIL_D_TORSO:
				polyd.append(c + Vector2(p.x, -p.y) * h)
			draw_colored_polygon(polyd, Color(0.74, 0.60, 0.42))
			draw_circle(c + Vector2(0, -TargetManager.SIL_HEAD.y) * h, 0.145 * h, Color(0.74, 0.60, 0.42))
			var polyc := PackedVector2Array()
			for p in TargetManager.SIL_C_TORSO:
				polyc.append(c + Vector2(p.x, -p.y) * h)
			draw_colored_polygon(polyc, Color(0.67, 0.53, 0.36))
			draw_circle(c + Vector2(0, -TargetManager.SIL_HEAD.y) * h, 0.105 * h, Color(0.67, 0.53, 0.36))
			draw_rect(Rect2(c + Vector2(-0.105, -0.15) * h, Vector2(0.21, 0.25) * h), Color(0.60, 0.46, 0.30))
			draw_circle(c + Vector2(0, -TargetManager.SIL_HEAD.y) * h, 0.055 * h, Color(0.60, 0.46, 0.30))
			draw_polyline(polyd + PackedVector2Array([polyd[0]]), ink, 1.5, true)
			draw_rect(Rect2(c + Vector2(-0.105, -0.15) * h, Vector2(0.21, 0.25) * h), ink, false, 1.5)
		else:
			for i in range(10, 0, -1):
				var r := R * float(i) / 10.0 * sc
				var ring_idx := 10 - i
				var col := paper
				if type == "circle":
					col = Color(0.66, 0.09, 0.07) if ring_idx % 2 == 0 else paper
				else:
					col = ink if i <= 4 else paper
				draw_circle(c, r, col)
				draw_arc(c, r, 0.0, TAU, 64, (Color(0.9, 0.9, 0.85) if (type == "competition" and i <= 4) else ink), 1.0, true)
			# note: rings are drawn outer to inner so ring 10 (centre) ends up on top
		# centre cross
		draw_line(c + Vector2(-10, 0), c + Vector2(10, 0), Color(0.2, 1.0, 0.45), 1.5)
		draw_line(c + Vector2(0, -10), c + Vector2(0, 10), Color(0.2, 1.0, 0.45), 1.5)
		if hits.is_empty():
			return
		for h in hits:
			var p := _to_px(h.pos, sc, c)
			var col: Color = Color(1.0, 0.78, 0.15) if h.scoring else Color(0.6, 0.6, 0.6)
			draw_circle(p, 4.5, Color(0, 0, 0, 0.85))
			draw_circle(p, 3.0, col)
			if show_numbers and hits.size() <= 40:
				draw_string(ThemeDB.fallback_font, p + Vector2(5, -5), str(h.n), HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color(0.05, 0.05, 0.05))
