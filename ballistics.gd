class_name Ballistics
extends RefCounted
## Simplified exterior ballistics: gravity + quadratic air drag relative to the moving air mass.
## a = g - drag * |v - wind| * (v - wind)
## Wind therefore acts on the bullet for its whole time of flight (not as a random offset at impact).

const G := 9.80665
const STEP := 1.0 / 480.0


static func accel(vel: Vector3, wind: Vector3, drag: float) -> Vector3:
	var rel := vel - wind
	return Vector3(0.0, -G, 0.0) - rel * (rel.length() * drag)


## Height (m) of a still-air shot at horizontal range `dist`, fired at elevation `ang` (rad) from the eye.
static func _height_at(vel0: float, drag: float, ang: float, dist: float) -> float:
	var p := Vector2.ZERO
	var v := Vector2(cos(ang), sin(ang)) * vel0
	var n := 0
	while n < 40000:
		var prev := p
		var a := Vector2(0.0, -G) - v * (v.length() * drag)
		v += a * STEP
		p += v * STEP
		n += 1
		if p.x >= dist:
			var f := (dist - prev.x) / maxf(1e-6, p.x - prev.x)
			return lerpf(prev.y, p.y, f)
	return -1e6


## Elevation (rad) above the line of sight at which a bullet crosses the line of sight again at `dist` (the "zero").
static func zero_angle(vel0: float, drag: float, dist: float) -> float:
	var lo := 0.0
	var hi := 0.2
	for i in 24:
		var mid := (lo + hi) * 0.5
		if _height_at(vel0, drag, mid, dist) < 0.0:
			lo = mid
		else:
			hi = mid
	return (lo + hi) * 0.5


## Fly a bullet down -Z (still sight direction) and return where it crosses z = -dist.
## Returns {"x": lateral offset (m, + = right), "y": height relative to the sight line, "t": flight time (s)}.
static func trajectory_at(vel0: float, drag: float, zero_ang: float, dist: float, wind: Vector3) -> Dictionary:
	var p := Vector3.ZERO
	var v := Vector3(0.0, sin(zero_ang), -cos(zero_ang)) * vel0
	var t := 0.0
	var n := 0
	while n < 40000:
		var prev := p
		v += accel(v, wind, drag) * STEP
		p += v * STEP
		t += STEP
		n += 1
		if -p.z >= dist:
			var f := (dist + prev.z) / maxf(1e-6, prev.z - p.z)
			var q := prev.lerp(p, f)
			return {"x": q.x, "y": q.y, "t": t - STEP * (1.0 - f)}
	return {"x": 0.0, "y": -99.0, "t": t}
