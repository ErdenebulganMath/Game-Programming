class_name SessionManager
extends Node
## Session state machine, timer and statistics.
##
## States: menu, deploy (carrier travelling out), count (3-2-1), play, pause, ceasefire (no more shots,
## waiting for RETRIEVE), retrieve, inspect, return, standby (target back out after a finished session), results.

signal state_changed(old_state: String, new_state: String)
signal countdown_tick(n: int)
signal go
signal timer_expired

var state := "menu"
var paused_from := "play"
var mode := "precision"
var timed := true
var duration := 60.0
var time_left := 60.0
var elapsed := 0.0
var count_t := 0.0
var tick_n := 0
var finished := false           # the shooting part of the session is over

var score := 0.0
var hits := 0                   # scoring hits (field modes: every hit)
var combo := 0
var max_combo := 0
var bull := 0
var shots: Array = []           # one record per bullet fired
var started_at := 0


func begin(new_mode: String, secs: float) -> void:
	mode = new_mode
	timed = Data.MODES[mode].timed
	duration = secs
	time_left = secs if timed else 0.0
	elapsed = 0.0
	finished = false
	score = 0.0
	hits = 0
	combo = 0
	max_combo = 0
	bull = 0
	shots.clear()
	started_at = Time.get_ticks_msec()


func set_state(s: String) -> void:
	if s == state:
		return
	var old := state
	state = s
	state_changed.emit(old, s)


func is_paper() -> bool:
	return Data.MODES[mode].paper


func can_shoot() -> bool:
	return state == "play"


func start_countdown(seconds := 3.2) -> void:
	count_t = seconds
	tick_n = 4
	set_state("count")


func pause() -> void:
	if state != "play" and state != "count":
		return
	paused_from = state
	set_state("pause")


func resume() -> void:
	if state == "pause":
		set_state(paused_from)


func update(dt: float) -> void:
	if state == "count":
		count_t -= dt
		var n := int(ceil(count_t))
		if n < tick_n and n > 0:
			tick_n = n
			countdown_tick.emit(n)
		if count_t <= 0.0:
			set_state("play")
			count_t = 0.7
			go.emit()
	elif state == "play":
		elapsed += dt
		count_t -= dt
		if timed:
			time_left -= dt
			if time_left <= 0.0:
				time_left = 0.0
				finished = true
				timer_expired.emit()


## Create the record for a bullet at the moment it leaves the barrel. Returns its index.
func add_shot(info: Dictionary) -> int:
	var rec := {"n": shots.size() + 1, "t": elapsed, "result": "flying", "scoring": false, "score": 0.0, "label": "",
		"acc": 0.0, "d": -1.0, "tof": 0.0, "kind": ""}
	rec.merge(info, true)
	shots.append(rec)
	return shots.size() - 1


func shots_flying() -> int:
	var n := 0
	for s in shots:
		if s.result == "flying":
			n += 1
	return n


func best_shot() -> Dictionary:
	var best: Dictionary = {}
	for s in shots:
		if s.scoring and (best.is_empty() or s.score > best.score):
			best = s
	return best


func total_paper_score() -> float:
	var t := 0.0
	for s in shots:
		t += s.score
	return t
