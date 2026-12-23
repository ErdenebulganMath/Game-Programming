extends Node3D
## Range Master: countryside shooting range simulator (Godot 4.3+).
## main.gd is the orchestrator. It owns the player weapon (recoil, ADS, scope, camera) and wires together
## EnvironmentManager, WindManager, ShootingManager, TargetManager, TargetRetrievalSystem, SessionManager,
## HUDManager and ResultsManager. The whole world is built from code; main.tscn only holds this script.

const EYE := 1.7
const BASE_FOV := 62.0
const SAVE_PATH := "user://range_master.cfg"
const INSPECT_MIN := 0.45
const INSPECT_MAX := 2.6

var cfg := {"gun": "rifle", "stance": "stand", "place": "field", "mode": "precision", "diff": 1, "sens": 1.0, "snd": true,
	"single": false, "dist": 100, "dur": 1, "dur_custom": 90, "ttype": "circle", "tsize": 0, "wind": 1, "aid": true, "speed": 1,
	"gfx": GraphicsQuality.DEFAULT,
	"multi_count": Data.MULTI_COUNT_DEFAULT, "multi_dist": Data.MULTI_DIST_DEFAULT}

# modules
var session: SessionManager
var wind: WindManager
var env: EnvironmentManager
var indoor: IndoorRange
var _field_environment: Environment
var station: ShootingStation
var retrieval: TargetRetrievalSystem
var target: TargetManager
var field: FieldTargets
var shooting: ShootingManager
var fx: FX
var hud: HUDManager
var state: String:
	get:
		return session.state

var session_distance := 100.0
var last_shot_text := ""
var last_results: Dictionary = {}

# weapon / camera (from the original game)
var cool := 0.0
var reload_t := 0.0
var reload_player: AudioStreamPlayer
var pistol_mag: MeshInstance3D
# Match start: the shooter loads by hand before the first shot. 0 = done, 1 = put the round in the magazine,
# 2 = attach the magazine, 3 = pull the handle. The poses are a frozen empty reload at these progress values.
const LOAD_HOLD := {"rifle": [0.35, 0.60], "pistol": [0.33, 0.60], "sniper": [0.33, 0.64]}
var load_step := 0
var load_p := 0.0         # reload progress shown now
var load_to := 0.0        # where the running step ends
# Pistol and sniper reload moments, as fractions of the reload: magazine released, gone, coming back, seated, then
# (empty only) bolt or slide back and home. The sound clips in assets/audio are mixed to the same numbers.
const RELOAD_AT := {"pistol": [0.10, 0.30, 0.36, 0.58, 0.74, 0.82], "sniper": [0.10, 0.30, 0.40, 0.62, 0.77, 0.87]}
var auto_t := 0.0                  # pause before the target is called in automatically
var ammo := 30                    # rounds in the magazine
var reserve := 90                 # spare rounds outside the magazine
var breath := 3.0
var breath_spent := false        # ran out of breath: no steadying until it has partly recovered
var yaw := 0.0
var pitch := 0.0
var debt := 0.0
var kick := 0.0
var kick_v := 0.0
var scoped := false
var scope_on := false
var ads_amount := 0.0
var single := false
var trigger := false
var hit_fx := 0.0
var insp_dist := 1.6
var insp_pan := Vector2.ZERO
var auto_send := false             # self-test / screenshots skip the close-up of the fresh target
var paper_shot_base := 0          # session.shots.size() when the current sheet of paper was put up

var cam: Camera3D
var gun: Node3D
var casings: Casings
const AUTO_RETRIEVE_DELAY := 0.8
const SvdModel := preload("res://scripts/svd_model.gd")
const MatchManager := preload("res://scripts/match_manager.gd")
var match_mgr: MatchManager
const GlockModel := preload("res://scripts/glock_model.gd")
const AkmRig := preload("res://scripts/akm_rig.gd")
var gun_models := {}
var akm: AkmRig
var reload_dur := 1.0             # length of the reload in progress
var reload_empty := false         # that reload started with an empty magazine

var bank := AudioBank.new()
var players: Array = []
var player_i := 0
var motor_player: AudioStreamPlayer
var wind_player: AudioStreamPlayer
var bird_t := 6.0
var save := ConfigFile.new()

var _deploy_token := 0
var _cur_shot := -1
var _station_t := 0.0
var selftest := false
var shot_name := ""
var st_log: Array = []
var st_fail := 0


func _ready() -> void:
	randomize()
	var args := OS.get_cmdline_user_args()
	selftest = "--selftest" in args
	auto_send = selftest
	for a in args:
		if a.begins_with("--shot="):
			shot_name = a.substr(7)
	save.load(SAVE_PATH)
	for k in cfg.keys():
		cfg[k] = save.get_value("cfg", k, cfg[k])
	# once: move saves made with the old High default to the smooth preset (a later choice is kept)
	if not save.has_section_key("cfg", "smooth_default"):
		cfg.gfx = GraphicsQuality.DEFAULT
		save.set_value("cfg", "smooth_default", true)
	cfg.single = false   # no fire mode choice any more: practice is automatic
	_sanitize_cfg()
	if "--indoor" in args:
		cfg.place = "indoor"
	elif selftest:
		cfg.place = "field"
	_apply_menu_defaults()
	bank.build()
	_build_audio()
	session = SessionManager.new()
	add_child(session)
	wind = WindManager.new()
	add_child(wind)
	wind.configure("light")
	env = EnvironmentManager.new()
	env.name = "Environment"
	add_child(env)
	env.build()
	_field_environment = env.world_env.environment
	indoor = IndoorRange.new()
	indoor.name = "IndoorRange"
	add_child(indoor)
	indoor.build()
	indoor.visible = false
	apply_graphics()
	cam = Camera3D.new()
	cam.position = Vector3(0, EYE, 0)
	cam.near = 0.08
	cam.far = 9000.0
	cam.fov = BASE_FOV
	cam.current = true
	add_child(cam)
	station = ShootingStation.new()
	station.name = "ShootingStation"
	add_child(station)
	station.build(false)
	retrieval = TargetRetrievalSystem.new()
	retrieval.name = "TargetRetrievalSystem"
	add_child(retrieval)
	retrieval.build()
	target = TargetManager.new()
	target.name = "TargetManager"
	add_child(target)
	target.configure(_target_type(), 0.0, float(cfg.dist))
	retrieval.attach(target.root)
	fx = FX.new()
	add_child(fx)
	fx.build()
	casings = preload("res://scripts/casings.gd").new()
	add_child(casings)
	casings.build()
	field = FieldTargets.new()
	field.name = "FieldTargets"
	add_child(field)
	field.build(self)
	shooting = ShootingManager.new()
	shooting.name = "ShootingManager"
	add_child(shooting)
	shooting.main = self
	shooting.wind = wind
	shooting.target = target
	shooting.field = field
	shooting.build()
	shooting.impact.connect(_on_impact)
	_build_gun()
	hud = HUDManager.new()
	hud.name = "HUD"
	add_child(hud)
	hud.build(self)
	hud.start_pressed.connect(start_game)
	match_mgr = MatchManager.new()
	match_mgr.name = "Match"
	add_child(match_mgr)
	match_mgr.setup(self)
	hud.match_pressed.connect(match_mgr.open)
	hud.profile_pressed.connect(match_mgr.open_profile)
	hud.retrieve_pressed.connect(retrieve_target)
	hud.return_pressed.connect(return_target)
	hud.cease_pressed.connect(cease_fire)
	hud.send_pressed.connect(send_target)
	hud.results_pressed.connect(show_results)
	hud.new_session_pressed.connect(func() -> void:
		hud.show_page("play")
		_show_menu())
	hud.inspect_pressed.connect(inspect_again)
	hud.fresh_paper_pressed.connect(fresh_paper)
	hud.resume_pressed.connect(resume)
	hud.restart_pressed.connect(start_game)
	hud.menu_pressed.connect(func() -> void:
		# the preview's button goes back to the choices just made; the pause menu goes to the main menu
		hud.show_page("play" if session.state == "preview" else "home")
		_show_menu())
	hud.quit_pressed.connect(func() -> void: get_tree().quit())
	hud.setup_changed.connect(_on_setup_changed)
	hud.gfx_changed.connect(func() -> void:
		apply_graphics()
		_save_cfg())
	session.state_changed.connect(_on_state)
	session.countdown_tick.connect(func(_n: int) -> void: sfx("beep_lo", -6.0))
	session.go.connect(func() -> void: sfx("beep_hi", -6.0))
	session.timer_expired.connect(_on_timer_expired)
	retrieval.arrived.connect(func(_d: float) -> void: sfx("thunk", -4.0))
	if selftest:
		retrieval.speed_scale = 40.0
	_show_menu()
	if selftest:
		_selftest_run.call_deferred()
	elif shot_name != "":
		_demo_run.call_deferred()


func _sanitize_cfg() -> void:
	if not Data.GUNS.has(cfg.gun):
		cfg.gun = "rifle"
	if not Data.STANCES.has(cfg.stance):
		cfg.stance = "stand"
	if not Data.PLACES.has(cfg.place):
		cfg.place = "field"
	if not Data.MODES.has(cfg.mode):
		cfg.mode = "precision"
	cfg.diff = clampi(int(cfg.diff), 0, 2)
	cfg.dist = clampi(int(cfg.dist), Data.DIST_MIN, Data.DIST_MAX)
	cfg.dur = clampi(int(cfg.dur), 0, Data.DURATIONS.size())
	cfg.dur_custom = clampi(int(cfg.dur_custom), Data.DUR_MIN, Data.DUR_MAX)
	if not Data.TARGET_TYPES.has(cfg.ttype):
		cfg.ttype = "circle"
	cfg.tsize = clampi(int(cfg.tsize), 0, Data.TARGET_SIZES.size() - 1)
	cfg.wind = clampi(int(cfg.wind), 0, Data.WIND_LEVELS.size() - 1)
	cfg.speed = clampi(int(cfg.speed), 0, Data.TRAVEL_SPEEDS.size() - 1)
	cfg.single = bool(cfg.single)
	cfg.aid = bool(cfg.aid)
	cfg.snd = bool(cfg.snd)
	cfg.gfx = GraphicsQuality.sanitize(cfg.gfx)
	cfg.multi_count = Data.multi_count(cfg.multi_count)
	cfg.multi_dist = Data.multi_dist(cfg.multi_dist)


## The main menu only offers weapon and distance, so older saved choices for anything else are overridden.
func _apply_menu_defaults() -> void:
	for k in Data.MENU_FIXED:
		cfg[k] = Data.MENU_FIXED[k]
	_fit_distance()


func _fit_distance() -> void:
	var list := Data.distances(cfg.place, cfg.gun)
	if not int(cfg.dist) in list:
		cfg.dist = list[-1]


func is_indoor() -> bool:
	return cfg.place == "indoor"


## The hall always uses the torso target; outdoors it is the chosen (menu: round) target.
func _target_type() -> String:
	return "torso" if is_indoor() else cfg.ttype


## Swaps the countryside for the hall (or back). The hall has no wind, sun, scenery or outdoor bench.
func _apply_place() -> void:
	var inside := is_indoor()
	for c in env.get_children():
		if c is Node3D:
			c.visible = not inside
	indoor.visible = inside
	env.world_env.environment = indoor.environment if inside else _field_environment
	station.visible = not inside
	wind.forced_vec = Vector3.ZERO if inside else Vector3.INF
	apply_graphics()


## Frame-rate independent exponential easing factor. Calibrated so that at exactly 60 fps it equals the previous
## minf(1, dt * k), i.e. the feel is unchanged at 60 fps and stays consistent at 30/120/144 fps.
func _ease(dt: float, k: float) -> float:
	return 1.0 - pow(1.0 - minf(k / 60.0, 0.999), dt * 60.0)


## Apply the saved graphics preset (viewport AA/scale, SSAO/glow, shadows, grass density).
func apply_graphics() -> void:
	GraphicsQuality.apply(int(cfg.gfx), get_viewport(), env)


func _save_cfg() -> void:
	if selftest or shot_name != "":
		return
	for k in cfg.keys():
		save.set_value("cfg", k, cfg[k])
	save.save(SAVE_PATH)


# ---------------------------------------------------------------- gun and audio (original code)

func _mat(col: Color, rough := 0.85, metal := 0.0) -> StandardMaterial3D:
	return MeshKit.mat(col, rough, metal)


func _box(size: Vector3, pos: Vector3, col: Color, parent: Node, rough := 0.85, metal := 0.0) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.material_override = _mat(col, rough, metal)
	mi.position = pos
	parent.add_child(mi)
	return mi


func _build_gun() -> void:
	gun = Node3D.new()
	cam.add_child(gun)
	var dark := Color("2b2f33")
	var tan := Color("8a7b55")
	var steel := Color("4a5058")
	akm = AkmRig.new()   # animated AKM with arms (scripts/akm_rig.gd)
	var r: Node3D = akm
	var p: Node3D = GlockModel.build()   # photo-based Glock 19 (scripts/glock_model.gd)
	var s: Node3D = SvdModel.build()   # 3D SVD Dragunov asset (scripts/svd_model.gd)
	gun_models = {"rifle": r, "pistol": p, "sniper": s}
	# the Glock model is one piece, so the magazine that leaves the grip is its own small block
	pistol_mag = MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = Vector3(0.021, 0.088, 0.031)
	pistol_mag.mesh = box
	pistol_mag.material_override = _mat(Color("1d1f22"), 0.45, 0.5)
	pistol_mag.rotation.x = -0.31
	pistol_mag.visible = false
	p.add_child(pistol_mag)
	for k in gun_models:
		gun.add_child(gun_models[k])
		gun_models[k].visible = false
	_set_gun(cfg.gun)


func _set_gun(id: String) -> void:
	cfg.gun = id
	for k in gun_models:
		gun_models[k].visible = (k == id)


func _build_audio() -> void:
	for i in 14:
		var p := AudioStreamPlayer.new()
		add_child(p)
		players.append(p)
	reload_player = AudioStreamPlayer.new()
	add_child(reload_player)
	motor_player = AudioStreamPlayer.new()
	motor_player.stream = bank.pick("motor")
	motor_player.volume_db = -80.0
	add_child(motor_player)
	wind_player = AudioStreamPlayer.new()
	wind_player.stream = bank.pick("wind")
	wind_player.volume_db = -80.0
	add_child(wind_player)
	motor_player.play()
	wind_player.play()


func sfx(id: String, vol_db := 0.0, pitch := 1.0) -> void:
	if not cfg.snd:
		return
	var p: AudioStreamPlayer = players[player_i]
	player_i = (player_i + 1) % players.size()
	p.stream = bank.pick(id)
	p.volume_db = vol_db
	p.pitch_scale = pitch
	p.play()


func _update_audio(dt: float) -> void:
	# the reload clip stays in step with the hands: it freezes with the game and ends with the reload
	reload_player.stream_paused = session.state == "pause"
	if reload_t <= 0.0 and reload_player.playing and session.state in ["menu", "ready", "preview"]:
		reload_player.stop()
	var on: bool = cfg.snd
	var mv := retrieval.motor_norm
	motor_player.volume_db = lerpf(motor_player.volume_db, (lerpf(-34.0, -12.0, mv) if (on and retrieval.moving) else -80.0), minf(1.0, dt * 6.0))
	motor_player.pitch_scale = 0.75 + 0.55 * mv
	wind_player.volume_db = lerpf(wind_player.volume_db, (-30.0 + minf(wind.speed, 10.0) * 2.0) if on else -80.0, minf(1.0, dt * 3.0))
	wind_player.pitch_scale = 0.85 + minf(wind.speed, 10.0) * 0.03
	bird_t -= dt
	if bird_t <= 0.0:
		bird_t = randf_range(7.0, 18.0)
		sfx("chirp", -17.0, randf_range(0.9, 1.15))


# ---------------------------------------------------------------- menu / setup

func _duration_secs() -> float:
	var i := int(cfg.dur)
	if i < Data.DURATIONS.size():
		return float(Data.DURATIONS[i].s)
	return float(cfg.dur_custom)


## The chosen shooting position. The field games are built around the standing eye height.
func stance() -> Dictionary:
	return Data.STANCES[cfg.stance if _is_paper_mode() and not is_indoor() else "stand"]


func _is_paper_mode() -> bool:
	return Data.MODES[cfg.mode].paper


func _show_menu() -> void:
	_deploy_token += 1
	shooting.clear()
	session.set_state("menu")
	trigger = false
	scoped = false
	target.active = false
	hud.sync_setup()
	_on_setup_changed()
	yaw = 0.0
	pitch = 0.0
	_save_cfg()


func _on_setup_changed() -> void:
	if session.state != "menu":
		return
	_fit_distance()
	_apply_place()
	_set_gun(cfg.gun)
	var paper := _is_paper_mode()
	env.set_marker(float(cfg.dist), paper)
	if not paper:
		field.setup(cfg.mode, cfg.gun)
	else:
		field.setup("none", cfg.gun)
	retrieval.set_target_visible(paper)
	_save_cfg()


# ---------------------------------------------------------------- session flow

func start_game() -> void:
	_deploy_token += 1
	var token := _deploy_token
	var g: Dictionary = Data.GUNS[cfg.gun]
	var paper := _is_paper_mode()
	session.begin(cfg.mode, _duration_secs())
	if Data.WIND_LEVELS[cfg.wind].id == "random":
		wind.configure_steady()
	else:
		wind.configure(Data.WIND_LEVELS[cfg.wind].id)
	ammo = g.mag
	reserve = g.total - g.mag
	cool = 0.0
	reload_t = 0.0
	load_step = 0
	breath = 3.0
	breath_spent = false
	debt = 0.0
	kick = 0.0
	kick_v = 0.0
	scoped = false
	trigger = false
	single = cfg.single and Data.GUNS[cfg.gun].auto   # only a match fires the AKM single
	yaw = 0.0
	pitch = -0.0
	last_shot_text = ""
	shooting.clear()
	casings.clear()
	paper_shot_base = 0
	hud._monitor_n = -1
	_save_cfg()
	if paper:
		session_distance = float(cfg.dist)
		shooting.set_zero(cfg.gun, session_distance)
		field.setup("none", cfg.gun)
		retrieval.travel_speed = float(Data.TRAVEL_SPEEDS[cfg.speed].v)
		retrieval.set_target_visible(true)
		env.set_marker(session_distance, true)
		if auto_send:
			_deploy(token)
		else:
			_preview(token)
	else:
		session_distance = 0.0
		shooting.set_zero(cfg.gun, float(Data.ZERO_FIELD[cfg.gun]))
		retrieval.set_target_visible(false)
		target.active = false
		env.set_marker(0.0, false)
		field.setup(cfg.mode, cfg.gun)
		session.start_countdown()


## Phase 0: the fresh target hangs right in front of the shooter until SEND TARGET is pressed.
func _preview(token: int) -> void:
	session.set_state("preview")
	target.active = false
	if not retrieval.at_home():
		retrieval.move_to(retrieval.home)
		await retrieval.arrived
		if token != _deploy_token:
			return
	target.configure(_target_type(), Data.TARGET_SIZES[cfg.tsize].m, session_distance)
	hud._monitor_n = -1
	insp_dist = clampf(target.sheet.y * 2.0, 1.0, INSPECT_MAX)
	insp_pan = Vector2.ZERO


func send_target() -> void:
	if session.state != "preview" or not retrieval.at_home():
		return
	sfx("click", -4.0)
	_deploy(_deploy_token)


## Phase 1: the carrier leaves the bench (swapping paper first if it is out on the range) and drives to the distance.
func _deploy(token: int) -> void:
	session.set_state("deploy")
	target.active = false
	if not retrieval.at_home():
		retrieval.move_to(retrieval.home)
		await retrieval.arrived
		if token != _deploy_token:
			return
	var size: float = Data.TARGET_SIZES[cfg.tsize].m
	target.configure(_target_type(), size, session_distance)
	hud._monitor_n = -1
	retrieval.move_to(session_distance)
	await retrieval.arrived
	if token != _deploy_token:
		return
	target.active = true
	session.start_countdown()


func _on_timer_expired() -> void:
	if session.is_paper():
		_enter_ceasefire()
	else:
		trigger = false
		session.finished = true
		show_results()


func _enter_ceasefire() -> void:
	auto_t = AUTO_RETRIEVE_DELAY
	trigger = false
	scoped = false
	sfx("beep_hi", -4.0, 0.7)
	session.set_state("ceasefire")


## Press E / CEASE during a paper session: stop shooting and call the target in.
func cease_fire() -> void:
	if session.state == "play" and session.is_paper() and not match_mgr.must_keep_shooting():
		if session.timed:
			session.finished = true
		_enter_ceasefire()


## Paper sessions: the last round ends the shooting, and after a cease fire the target comes in by itself.
func _auto_retrieve(dt: float) -> void:
	if session.state == "play" and session.is_paper() and ammo <= 0 and reserve <= 0:
		session.finished = true
		_enter_ceasefire()
	elif session.state == "ceasefire" and shooting.in_flight() == 0:
		auto_t -= dt
		if auto_t <= 0.0:
			retrieve_target()


## Phase 3: carrier brings the paper back to the bench. Only possible once every bullet has landed.
func retrieve_target() -> void:
	if session.state != "ceasefire" or shooting.in_flight() > 0:
		return
	_deploy_token += 1
	var token := _deploy_token
	session.set_state("retrieve")
	target.active = false
	station.press_visual("retrieve")
	sfx("click", -4.0)
	retrieval.move_to(retrieval.home)
	await retrieval.arrived
	if token != _deploy_token:
		return
	_enter_inspect()


func _enter_inspect() -> void:
	insp_dist = clampf(target.sheet.y * 2.0, 1.0, INSPECT_MAX)
	insp_pan = Vector2.ZERO
	session.set_state("inspect")
	target.select_hit(0)
	hud.fill_inspect()


## INSPECT TARGET (results screen / standby). If the paper is still out on the range, call it in first.
func inspect_again() -> void:
	if not session.is_paper() or session.state == "inspect":
		return
	if retrieval.at_home():
		_enter_inspect()
	elif not retrieval.moving and session.state in ["results", "standby"]:
		_deploy_token += 1
		var token := _deploy_token
		session.set_state("retrieve")
		target.active = false
		sfx("click", -4.0)
		retrieval.move_to(retrieval.home)
		await retrieval.arrived
		if token == _deploy_token:
			_enter_inspect()


## Phase 4 -> 2: send the same paper (holes and all) back to the selected distance.
func return_target() -> void:
	if session.state != "inspect":
		return
	_deploy_token += 1
	var token := _deploy_token
	session.set_state("return")
	station.press_visual("return")
	sfx("click", -4.0)
	retrieval.move_to(session_distance)
	await retrieval.arrived
	if token != _deploy_token:
		return
	target.active = true
	if session.finished:
		session.set_state("standby")
	else:
		session.start_countdown(1.7)


func fresh_paper() -> void:
	if session.state == "inspect" and not session.timed:
		target.clear_holes()
		paper_shot_base = session.shots.size()
		hud._monitor_n = -1
		hud.fill_inspect()


func show_results() -> void:
	trigger = false
	scoped = false
	session.finished = true
	last_results = ResultsManager.compute(self)
	var key := ResultsManager.record_key(self)
	var old: float = float(save.get_value("best", key, 0.0))
	var rec: bool = last_results.score > old and last_results.shots > 0
	if rec:
		save.set_value("best", key, last_results.score)
		if not selftest and shot_name == "":
			save.save(SAVE_PATH)
	session.set_state("results")
	hud.show_results(last_results, rec)
	if selftest:
		st_log.append("%s/%s score=%s hits=%d shots=%d grade=%s" % [session.mode, cfg.gun, str(last_results.score), last_results.hits, last_results.shots, last_results.grade])


func pause_game() -> void:
	if session.state != "play" and session.state != "count":
		return
	session.pause()
	scoped = false
	trigger = false


func resume() -> void:
	session.resume()


## The mouse is captured while the player can aim, and is a normal cursor whenever there is something to click.
static func mouse_mode_for(s: String) -> Input.MouseMode:
	return Input.MOUSE_MODE_CAPTURED if s in ["deploy", "count", "play"] else Input.MOUSE_MODE_VISIBLE


func _on_state(_old: String, new: String) -> void:
	Input.mouse_mode = mouse_mode_for(new)


# ---------------------------------------------------------------- shooting

func _on_impact(info: Dictionary) -> void:
	var idx: int = info.shot
	if idx < 0 or idx >= session.shots.size():
		return
	var rec: Dictionary = session.shots[idx]
	rec.tof = info.tof
	rec.kind = info.kind
	var br: float = Data.GUNS[cfg.gun].br
	match info.kind:
		"paper":
			var th: Dictionary = info.data
			var h := target.register_hit(th.local, br, rec.n, {"tof": info.tof})
			rec.result = "paper"
			rec.scoring = h.scoring
			rec.score = h.score
			rec.label = h.label
			rec.acc = h.acc
			rec.d = h.d
			rec.local = th.local
			session.score += h.score
			if h.scoring:
				session.hits += 1
				if h.ring == 10 and target.type != "silhouette":
					session.bull += 1
			sfx("wood", -9.0, 1.5)
		"frame":
			rec.result = "frame"
			sfx("wood", -4.0, 0.8)
		"field":
			_cur_shot = idx
			rec.result = "field"
			field.apply_hit(info.data)
			_cur_shot = -1
			last_shot_text = ""
			return
		"ground":
			rec.result = "ground"
			if not is_indoor():
				fx.dirt(info.world, clampf(1.0 + cam.global_position.distance_to(info.world) * 0.025, 1.0, 4.0))
		_:
			rec.result = "gone"
	if field.active:
		session.combo = 0


## Called by FieldTargets for the classic scoring pop-ups and totals.
func scored(pts: int, txt: String, pos: Vector3, col: Color) -> void:
	session.score += pts
	session.hits += 1
	hit_fx = 0.18
	if _cur_shot >= 0 and _cur_shot < session.shots.size():
		var r: Dictionary = session.shots[_cur_shot]
		r.scoring = true
		r.score = float(pts)
		r.label = str(pts)
		r.acc = 1.0
	_popup(txt, pos, col)


func _popup(txt: String, pos: Vector3, col: Color) -> void:
	if cam.is_position_behind(pos):
		return
	var l := Label.new()
	l.text = txt
	l.add_theme_font_size_override("font_size", 30)
	l.add_theme_color_override("font_color", col)
	l.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.85))
	l.add_theme_constant_override("outline_size", 6)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hud.overlay.add_child(l)
	var sp := cam.unproject_position(pos)
	l.position = sp + Vector2(-40, -54)
	var tw := l.create_tween()
	tw.set_parallel(true)
	tw.tween_property(l, "position:y", l.position.y - 64.0, 0.9)
	tw.tween_property(l, "modulate:a", 0.0, 0.9).set_delay(0.3)
	tw.chain().tween_callback(l.queue_free)


func begin_loading() -> void:
	load_step = 1
	load_p = LOAD_HOLD[cfg.gun][0]
	load_to = load_p
	var g: Dictionary = Data.GUNS[cfg.gun]
	reload_empty = true
	reload_dur = g.get("reload_empty", g.reload)
	reload_t = reload_dur * (1.0 - load_p)


func _load_next() -> void:
	if not session.state in ["count", "play"] or not is_equal_approx(load_p, load_to):
		return
	var clip := ""
	if load_step == 1:
		clip = "load_round"
		load_step = 2
	elif load_step == 2:
		clip = "load_mag_" + cfg.gun
		load_to = LOAD_HOLD[cfg.gun][1]
		load_step = 3
	elif load_step == 3:
		clip = "load_rack_" + cfg.gun
		load_to = 1.0
		load_step = 4          # handle moving
	else:
		return
	if cfg.snd:
		reload_player.stream = bank.pick(clip)
		reload_player.volume_db = -2.0
		reload_player.play()


func _update_loading(dt: float) -> void:
	load_p = move_toward(load_p, load_to, dt / reload_dur)
	reload_t = reload_dur * (1.0 - load_p)
	if load_step == 4 and load_p >= 1.0:
		load_step = 0
		reload_t = 0.0


func _reload() -> void:
	if load_step > 0:
		_load_next()
		return
	var g: Dictionary = Data.GUNS[cfg.gun]
	if session.state != "play" or reload_t > 0.0 or ammo == g.mag or reserve <= 0:
		return
	reload_empty = ammo == 0
	reload_dur = g.get("reload_empty", g.reload) if reload_empty else g.reload
	reload_t = reload_dur
	if cfg.snd:
		reload_player.stream = bank.pick("reload_%s%s" % [cfg.gun, "_empty" if reload_empty else ""])
		reload_player.volume_db = -2.0
		reload_player.play()


func _shoot() -> void:
	if not session.can_shoot() or cool > 0.0 or reload_t > 0.0:
		return
	var w: Dictionary = Data.GUNS[cfg.gun]
	if ammo <= 0:
		sfx("empty", -4.0)
		_reload()
		return
	ammo -= 1
	cool = w.cd
	if cfg.gun == "rifle":
		akm.shot()
	var paper := session.is_paper()
	var spread: float = (w.ads if scoped else w.spread) * (Data.PAPER_SPREAD if paper else 1.0)
	var o := cam.global_position
	var ray := (cam.global_basis * Vector3(randf_range(-spread, spread), randf_range(-spread, spread) + shooting.zero_ang, -1.0)).normalized()
	var up: float = w.rec * (0.75 if scoped else 1.0) * stance().rec
	pitch = clampf(pitch + up, -0.5, 0.8)
	debt += up * 0.65
	yaw += randf_range(-up, up) * 0.35
	kick_v += (0.6 if scoped else 1.0) * minf(4.0, w.rec * 160.0)
	var shot_id := "shot_sniper" if w.tone < 0.8 else ("shot_pistol" if w.tone > 1.2 else "shot_rifle")
	sfx(shot_id, 0.0, randf_range(0.94, 1.06))
	if w.cd > 0.15 and w.scope:
		sfx("cycle", -8.0)
	# the streak starts at the real barrel tip of the gun model (bore axis, z = muzzle), wherever the gun is right now
	var muzzle_w := gun.global_transform * Vector3(0.0, 0.0, float(w.muzzle))
	var idx := session.add_shot({"wind_speed": wind.speed, "wind_x": wind.vec.x, "dist": session_distance})
	shooting.fire(idx, o, ray, muzzle_w, cfg.gun, not scoped)
	if scoped:
		_muzzle_flash(float(w.muzzle))
	casings.eject(cfg.gun, gun.global_transform, cam.global_basis)


## Aimed shots: a short glow that stays on the barrel tip (no streak flies downrange).
func _muzzle_flash(z: float) -> void:
	var grad := Gradient.new()
	grad.offsets = PackedFloat32Array([0.0, 0.35, 1.0])
	grad.colors = PackedColorArray([Color(1, 0.95, 0.75, 1), Color(1, 0.6, 0.15, 0.8), Color(1, 0.4, 0.0, 0)])
	var tex := GradientTexture2D.new()
	tex.gradient = grad
	tex.fill = GradientTexture2D.FILL_RADIAL
	tex.fill_from = Vector2(0.5, 0.5)
	tex.fill_to = Vector2(1.0, 0.5)
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	mat.albedo_texture = tex
	var quad := QuadMesh.new()
	quad.size = Vector2(0.09, 0.09)
	var mi := MeshInstance3D.new()
	mi.mesh = quad
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.position = Vector3(0.0, 0.0, z - 0.02)
	gun.add_child(mi)
	get_tree().create_timer(0.05).timeout.connect(mi.queue_free)


# ---------------------------------------------------------------- input

func _unhandled_input(event: InputEvent) -> void:
	var st := session.state
	var aiming := st == "play" or st == "count" or st == "deploy"
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED and aiming:
		var s := 0.0021 * float(cfg.sens) * (cam.fov / BASE_FOV)
		yaw -= event.relative.x * s
		pitch = clampf(pitch - event.relative.y * s, -1.3, 1.3)
	elif event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_LEFT:
			trigger = event.pressed and st == "play"
			if event.pressed:
				if st == "play":
					_shoot()
				elif Input.mouse_mode == Input.MOUSE_MODE_VISIBLE:
					_click_station(event.position)
		elif event.button_index == MOUSE_BUTTON_RIGHT:
			scoped = event.pressed and aiming
		elif event.button_index == MOUSE_BUTTON_MIDDLE and event.pressed:
			_toggle_pause()
		elif event.button_index == MOUSE_BUTTON_WHEEL_UP and event.pressed:
			if st == "inspect":
				insp_dist = clampf(insp_dist - 0.14, INSPECT_MIN, INSPECT_MAX)
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN and event.pressed:
			if st == "inspect":
				insp_dist = clampf(insp_dist + 0.14, INSPECT_MIN, INSPECT_MAX)
			else:
				_reload()
	elif event is InputEventKey and event.pressed and not event.echo:
		match event.keycode:
			KEY_R:
				_reload()
			KEY_E:
				context_action()
			KEY_ESCAPE:
				_toggle_pause()


func _toggle_pause() -> void:
	if session.state == "preview":
		_show_menu()
	elif session.state == "pause":
		resume()
	else:
		pause_game()


func context_action() -> void:
	match session.state:
		"preview":
			send_target()
		"play":
			cease_fire()
		"ceasefire":
			retrieve_target()
		"inspect":
			return_target()


func _click_station(pos: Vector2) -> void:
	var id := station.pick_button(cam, pos) if station.bench_visible and not is_indoor() else ""
	match id:
		"retrieve":
			retrieve_target()
		"return":
			return_target()
		"cease":
			cease_fire()


# ---------------------------------------------------------------- HUD text helpers

## Paper score stays hidden until the carrier has brought the target back to the bench.
func score_visible() -> bool:
	return not session.is_paper() or session.state in ["inspect", "return", "standby", "results"]


func score_text() -> String:
	if not score_visible():
		return "--"
	if session.is_paper() and target.type == "competition":
		return "%.1f" % session.score
	return str(int(session.score))


func mode_line() -> String:
	var m: String = Data.MODES[session.mode].name
	if session.is_paper():
		return "%s · %s · %s · %s" % [m, Data.TARGET_TYPES[target.type].name, Data.GUNS[cfg.gun].name, stance().name]
	return "%s · %s · %s" % [m, Data.DIFF[cfg.diff].name, Data.GUNS[cfg.gun].name]


func target_status() -> String:
	match session.state:
		"preview":
			return "ШИНЭ БАЙ · %d м" % int(session_distance)
		"deploy":
			return "БАЙ ХОЛДОЖ БАЙНА"
		"count", "play", "pause":
			return "БАЙ БАЙРАНДАА · %d м" % int(session_distance)
		"ceasefire":
			return "ГАЛ ЗОГСОО · БАЙ БАЙРАНДАА"
		"retrieve":
			return "БАЙ ИРЖ БАЙНА"
		"inspect":
			return "БАЙ ШИРЭЭН ДЭЭР"
		"return":
			return "БАЙ ЯВЖ БАЙНА"
		"standby":
			return "БАЙ БАЙРАНДАА · %d м" % int(session_distance)
	return ""


func hint_text() -> String:
	match session.state:
		"preview":
			return "БАЙ ИЛГЭЭХ товчийг дарж байг явуулна уу"
		"play":
			var h := "Зүүн товч: буудах  ·  Баруун: онилох\nДугуй доош: цэнэглэх"
			if Data.GUNS[cfg.gun].auto:
				h += "  ·  Дугуй дээш: авто / дан"
			return h + "\nДунд товч: цэс"
		"ceasefire":
			return "Бай өөрөө ирж байна"
		"inspect":
			return "БАЙГ БУЦААХ эсвэл %s дарна уу" % ("ДҮН ҮЗЭХ" if session.finished else "ДУУСГАХ")
	return ""


func center_message() -> String:
	match session.state:
		"count":
			return str(mini(3, int(ceil(session.count_t))))
		"play":
			if session.count_t > 0.0:
				return "ГАЛ"
			if reload_t > 0.0:
				return "Цэнэглэж байна"
			if ammo == 0:
				return "Дугуйг доош гүйлгэж цэнэглэнэ үү" if reserve > 0 else "Сум дууслаа"
		"ceasefire":
			return "ГАЛ ЗОГСОО"
		"standby":
			return "ТОГЛОЛТ ДУУСЛАА"
	return ""


func _station_status() -> String:
	match session.state:
		"deploy":
			return "БАЙРЛУУЛЖ БАЙНА"
		"count":
			return "БЭЛЭН"
		"play":
			return "БУУДЛАГА"
		"ceasefire":
			return "ГАЛ ЗОГСОО"
		"retrieve":
			return "ТАТАЖ БАЙНА"
		"inspect":
			return "ШИРЭЭН ДЭЭР"
		"return":
			return "БУЦААЖ БАЙНА"
		"standby", "results":
			return "БАЙРАНДАА"
		"pause":
			return "ТҮР ЗОГССОН"
	return "ХҮЛЭЭЛТ"


func _update_station() -> void:
	station.set_board_visible(match_mgr.phase == "off")
	station.set_bench_visible(session.state == "menu" or stance() != Data.STANCES.prone)
	_station_t -= get_process_delta_time()
	if _station_t > 0.0:
		return
	_station_t = 0.1
	var paper := session.is_paper()
	var tm := ""
	if session.timed:
		tm = Data.fmt_time(session.time_left)
	else:
		tm = "%d:%02d" % [int(session.elapsed) / 60, int(session.elapsed) % 60]
	station.update_display({
		"dist": ("%d м" % int(session_distance)) if (paper and session.state != "menu") else ("%d м" % int(cfg.dist) if _is_paper_mode() else "ТАЛБАЙ"),
		"wind": "%.1f м/с" % wind.speed, "wind_dir": atan2(-wind.vec.x, -wind.vec.z), "wind_speed": wind.speed,
		"time": tm if session.state != "menu" else "--:--",
		"score": score_text(), "shots": str(session.shots.size()), "status": _station_status()})
	station.set_lamps("moving" if retrieval.moving else "idle")
	station.set_button_enabled("retrieve", session.state == "ceasefire")
	station.set_button_enabled("return", session.state == "inspect")
	station.set_button_enabled("cease", session.state == "play")


# ---------------------------------------------------------------- per frame

func _process(delta: float) -> void:
	var dt := (1.0 / 30.0) if selftest else minf(delta, 0.05)
	var t := Time.get_ticks_msec() / 1000.0
	var paused := session.state == "pause"
	if not paused:
		wind.update(dt, session.state == "play")
	env.update(dt, wind)
	if not paused:
		session.update(dt)
	field.update(0.0 if paused else dt, t, session.state == "play")
	shooting.update(0.0 if paused else dt)
	if not paused:
		casings.bench = station.bench_visible and not is_indoor()
		casings.update(dt)
	retrieval.update(dt)
	target.update(dt)
	var g: Dictionary = Data.GUNS[cfg.gun]
	if not paused:
		cool -= dt
		if load_step > 0:
			_update_loading(dt)
		elif reload_t > 0.0:
			reload_t -= dt
			if reload_t <= 0.0:
				var loaded := mini(g.mag - ammo, reserve)
				ammo += loaded
				reserve -= loaded
		if trigger and g.auto and not single and cool <= 0.0 and reload_t <= 0.0:
			_shoot()
		_auto_retrieve(dt)
	if session.state == "menu":
		cam.rotation = Vector3(sin(t * 0.13) * 0.015 + 0.02, sin(t * 0.09) * 0.16, 0)
		cam.position = cam.position.lerp(Vector3(0, EYE, 0), _ease(dt, 4.0))
	_update_camera(dt, t, g)
	_update_station()
	_update_audio(dt)
	hud.refresh()


func _update_camera(dt: float, t: float, g: Dictionary) -> void:
	var st := session.state
	hit_fx = maxf(0.0, hit_fx - dt)
	var aiming := st == "play" or st == "count" or st == "deploy"
	if debt > 1e-4:
		var back := debt * minf(1.0, dt * 7.0)
		pitch -= back
		debt -= back
	# breath is held automatically while the sights are up (right button)
	if breath <= 0.05:
		breath_spent = true
	elif breath >= 1.5:
		breath_spent = false
	var holding := scoped and not breath_spent
	breath = clampf(breath + (-dt if holding else dt * 0.5), 0.0, 3.0)
	var amp := (0.00025 if holding else 0.0032) if scoped else 0.0009
	amp *= stance().sway
	var sx := sin(t * 1.3) * amp + sin(t * 2.9) * amp * 0.35
	var sy := sin(t * 1.9 + 1.0) * amp + sin(t * 3.7) * amp * 0.3
	kick_v += (-kick * 190.0 - kick_v * 19.0) * dt
	kick += kick_v * dt
	var goal_pos := Vector3(0, stance().eye, 0)
	if st == "inspect" or (st == "preview" and retrieval.at_home()):
		# camera glides up to the paper; wheel zooms, mouse position pans
		var tz := -retrieval.pos_m
		var vp := get_viewport().get_visible_rect().size
		var mp := get_viewport().get_mouse_position()
		var n := Vector2(clampf(mp.x / maxf(1.0, vp.x) * 2.0 - 1.0, -1.0, 1.0), clampf(mp.y / maxf(1.0, vp.y) * 2.0 - 1.0, -1.0, 1.0))
		var zoomf := clampf((INSPECT_MAX - insp_dist) / (INSPECT_MAX - INSPECT_MIN), 0.0, 1.0)
		var want_pan := Vector2(n.x, -n.y) * target.sheet * 0.34 * zoomf
		insp_pan = insp_pan.lerp(want_pan, _ease(dt, 6.0))
		goal_pos = Vector3(insp_pan.x, EYE + insp_pan.y, tz + insp_dist)
		yaw = lerpf(yaw, 0.0, _ease(dt, 6.0))
		pitch = lerpf(pitch, 0.0, _ease(dt, 6.0))
		cam.rotation = Vector3(pitch, yaw, 0)
		cam.position = cam.position.lerp(goal_pos, _ease(dt, 5.0))
		cam.fov = lerpf(cam.fov, 50.0, _ease(dt, 8.0))
		gun.visible = false
		scope_on = false
		ads_amount = 0.0
		return
	if st != "menu":
		cam.position = cam.position.lerp(goal_pos, _ease(dt, 5.0))
	if aiming or st == "pause":
		cam.rotation = Vector3(pitch + sy + kick * 0.11, yaw + sx, 0)
	elif st != "menu":
		# between shooting phases the shooter watches the lane
		yaw = lerpf(yaw, 0.0, _ease(dt, 3.0))
		pitch = lerpf(pitch, 0.0, _ease(dt, 3.0))
		cam.rotation = Vector3(pitch + sy * 0.5, yaw + sx * 0.5, 0)
	ads_amount += ((1.0 if scoped else 0.0) - ads_amount) * _ease(dt, 14.0)
	scope_on = g.scope and scoped and ads_amount > 0.75
	var fov: float = BASE_FOV * g.zoom if scope_on else (BASE_FOV - ads_amount * 6.0 if g.scope else BASE_FOV * (1.0 - ads_amount * (1.0 - g.zoom)))
	cam.fov = lerpf(cam.fov, fov, _ease(dt, 18.0))
	var a := ads_amount
	var ps: Vector3 = g.pose
	var prog := clampf(1.0 - reload_t / maxf(reload_dur, reload_t), 0.0, 1.0)
	var rl := sin(prog * PI) if reload_t > 0.0 else 0.0
	if cfg.gun == "rifle":
		if st != "pause":
			akm.advance(dt, prog if reload_t > 0.0 else -1.0, reload_empty, scoped)
		rl = 0.0   # the arms animate the reload themselves
	var jolt := 0.0
	if cfg.gun != "rifle":
		rl = 0.0
		var at: Array = RELOAD_AT[cfg.gun]
		var out := 0.0        # how far the magazine is out of the gun, 0..1
		if reload_t > 0.0:
			rl = smoothstep(0.0, at[0], prog) * (1.0 - smoothstep(0.9, 1.0, prog))
			out = smoothstep(at[0], at[1], prog) * (1.0 - smoothstep(at[2], at[3], prog))
			var hits := {at[0]: 0.4, at[3]: 1.0}
			if reload_empty:
				hits.merge({at[4]: -0.6, at[5]: 1.0})
			for when in hits:
				var since: float = (prog - float(when)) * reload_dur
				if since >= 0.0:
					jolt += float(hits[when]) * (since / 0.035) * exp(1.0 - since / 0.035)
		var drop := out * (0.14 if cfg.gun == "pistol" else 0.17)
		pistol_mag.visible = reload_t > 0.0 and out < 0.98
		pistol_mag.position = Vector3(0.0, -0.056 - drop, -0.028 + drop * 0.32)
		var mag: Node3D = gun_models.sniper.find_child("Magazine", true, false)
		if mag:
			if not mag.has_meta("rest"):
				mag.set_meta("rest", mag.position)
			var parent := mag.get_parent() as Node3D
			var down: Vector3 = parent.global_transform.basis.inverse() * (gun_models.sniper.global_transform.basis * Vector3(0, -1, 0))
			mag.position = (mag.get_meta("rest") as Vector3) + down * (drop if cfg.gun == "sniper" else 0.0)
			mag.visible = cfg.gun != "sniper" or out < 0.98
	gun.visible = not scope_on and (aiming or st == "pause" or st == "menu")
	gun.position = Vector3(ps.x * (1.0 - a), ps.y * (1.0 - a) - g.sight * a + rl * 0.035 + jolt * 0.012 - maxf(0.0, kick) * 0.02 * (1.0 - a), ps.z + a * 0.1 + kick * (0.55 - 0.35 * a))
	gun.rotation = Vector3(kick * 0.9 * (1.0 - a * 0.8) + rl * 0.16 + jolt * 0.05, 0.055 * (1.0 - a), rl * 0.55)


# ================================================================ self test and demo helpers

func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


func _wait_state(s: String, max_frames := 6000) -> bool:
	var n := 0
	while session.state != s and n < max_frames:
		await get_tree().process_frame
		n += 1
	return session.state == s


func _check(name: String, ok: bool, info := "") -> void:
	if ok:
		st_log.append("PASS  " + name + ("  " + info if info != "" else ""))
	else:
		st_fail += 1
		st_log.append("FAIL  " + name + ("  " + info if info != "" else ""))


## Aim the camera so the bullet (with zero elevation) heads for `p`.
func _aim_at(p: Vector3) -> void:
	var look := cam.global_position
	var dir := (p - look).normalized()
	yaw = atan2(-dir.x, -dir.z)
	pitch = asin(dir.y)
	cam.rotation = Vector3(pitch, yaw, 0)


func _fire_burst(n: int, aim: Vector3, interval_frames := 3) -> void:
	for i in n:
		cool = 0.0
		reload_t = 0.0
		ammo = maxi(ammo, 5)
		_aim_at(aim)
		_shoot()
		await _frames(interval_frames)


func _wait_landed(max_frames := 900) -> void:
	var n := 0
	while shooting.in_flight() > 0 and n < max_frames:
		await get_tree().process_frame
		n += 1


func _selftest_run() -> void:
	await _frames(3)
	var t0 := Time.get_ticks_msec()
	# ------------------------------------------------------------ 1. ballistics and wind physics
	var g: Dictionary = Data.GUNS["rifle"]
	var zr := Ballistics.zero_angle(g.vel, g.drag, 100.0)
	var d100: Dictionary = Ballistics.trajectory_at(g.vel, g.drag, zr, 100.0, Vector3(5, 0, 0))
	var d300: Dictionary = Ballistics.trajectory_at(g.vel, g.drag, Ballistics.zero_angle(g.vel, g.drag, 300.0), 300.0, Vector3(5, 0, 0))
	var calm: Dictionary = Ballistics.trajectory_at(g.vel, g.drag, zr, 100.0, Vector3.ZERO)
	_check("ballistics: still-air bullet crosses line of sight at its zero", absf(calm.y) < 0.01, "y=%.4f" % calm.y)
	_check("ballistics: wind pushes the bullet (5 m/s @100 m)", d100.x > 0.01, "drift %.1f cm" % (d100.x * 100.0))
	_check("ballistics: drift grows with distance (300 m > 100 m)", d300.x > d100.x * 2.0, "%.1f cm -> %.1f cm" % [d100.x * 100.0, d300.x * 100.0])
	var tail: Dictionary = Ballistics.trajectory_at(g.vel, g.drag, zr, 100.0, Vector3(0, 0, -8))
	_check("ballistics: tailwind shortens flight time", tail.t < calm.t, "%.4f vs %.4f s" % [tail.t, calm.t])
	# wind simulation realism
	for lv in 5:
		wind.configure(Data.WIND_LEVELS[lv].id)
		var mn := 99.0
		var mx := 0.0
		var max_step := 0.0
		var max_turn := 0.0
		var last := wind.speed
		var last_dir := wind.dir
		var gusts := 0
		for i in 30 * 150:
			wind.update(1.0 / 30.0, true)
			mn = minf(mn, wind.speed)
			mx = maxf(mx, wind.speed)
			max_step = maxf(max_step, absf(wind.speed - last))
			max_turn = maxf(max_turn, absf(angle_difference(last_dir, wind.dir)))
			last = wind.speed
			last_dir = wind.dir
		gusts = wind.stat_gusts
		var lvd: Dictionary = Data.WIND_LEVELS[lv]
		var ok := max_step < 0.25 and max_turn < 0.05 and gusts >= 4
		_check("wind '%s': smooth, gusts occur" % lvd.name, ok, "range %.1f-%.1f m/s  max step/frame %.3f  max turn/frame %.3f rad  gusts %d" % [mn, mx, max_step, max_turn, gusts])
		if lvd.id != "random":
			_check("wind '%s': speed stays near its band" % lvd.name, mn >= 0.0 and mx <= lvd.max * 1.0 + lvd.max * 0.9 + 1.0)
	# ------------------------------------------------------------ 2. target types and scoring
	var tm_test := TargetManager.new()
	add_child(tm_test)
	for tt in Data.TARGET_ORDER:
		tm_test.configure(tt, 0.5, 100.0)
		var centre := tm_test.score_at(Vector2.ZERO, 0.003)
		var edge := tm_test.score_at(Vector2(tm_test.R * 0.97, 0.0), 0.0)
		var out := tm_test.score_at(Vector2(0.0, tm_test.sheet.y * 0.49), 0.0)
		var exp_c: float = {"circle": 10.0, "competition": 10.9, "silhouette": 5.0}[tt]
		_check("target '%s': centre scores %.1f" % [tt, exp_c], absf(centre.score - exp_c) < 0.05, "got %.1f '%s'" % [centre.score, centre.label])
		_check("target '%s': off-scoring paper scores 0" % tt, out.score == 0.0 and not out.scoring)
		if tt != "silhouette":
			_check("target '%s': outer ring scores 1" % tt, edge.ring == 1)
	tm_test.queue_free()
	# ------------------------------------------------------------ 3. distances, carrier placement, shooting, persistence
	cfg.mode = "precision"
	cfg.dur = 5
	cfg.dur_custom = 25
	cfg.wind = 0
	cfg.ttype = "circle"
	cfg.tsize = 0
	cfg.gun = "rifle"
	for d in [25, 50, 100, 150, 200, 300, 137]:
		cfg.dist = d
		start_game()
		var ok := await _wait_state("play")
		var z := target.root.global_position.z
		_check("distance %d m: target placed at world z=-%d" % [d, d], ok and absf(z + d) < 0.02 and absf(retrieval.pos_m - d) < 0.02, "z=%.3f" % z)
		_check("distance %d m: HUD/station distance matches" % d, int(session_distance) == d)
		if d == 25:
			session.time_left = 0.0   # skip straight to the end for the quick placements
			await _wait_state("ceasefire")
	# ------------------------------------------------------------ 4. shooting, timer, retrieval, persistence at 200 m
	cfg.dist = 200
	cfg.dur_custom = 20
	cfg.gun = "sniper"
	wind.forced_vec = Vector3.INF
	start_game()
	await _wait_state("play", 3000)
	wind.forced_vec = Vector3(-8.0, 0.0, 0.0)  # steady wind blowing toward -X: bullets should land left
	shooting.set_zero("sniper", 200.0)
	var aim := target.root.global_position
	scoped = true   # ADS spread is zero for the sniper rifle, so only physics moves the bullets
	await _fire_burst(5, aim, 4)
	scoped = false
	await _wait_landed()
	var left_x := 0.0
	var cnt := 0
	for h in target.hits:
		left_x += h.pos.x
		cnt += 1
	var pred: Dictionary = Ballistics.trajectory_at(Data.GUNS["sniper"].vel, Data.GUNS["sniper"].drag, shooting.zero_ang, 200.0, Vector3(-8, 0, 0))
	var mean_x := left_x / maxf(1.0, cnt)
	_check("wind drift in flight: shots land downwind", cnt >= 3 and mean_x < -0.05, "mean x %.1f cm (physics predicts %.1f cm) over %d holes" % [mean_x * 100.0, pred.x * 100.0, cnt])
	_check("wind drift matches the ballistic prediction", absf(mean_x - pred.x) < 0.12, "diff %.1f cm" % (absf(mean_x - pred.x) * 100.0))
	wind.forced_vec = Vector3.INF
	var before_shots := session.shots.size()
	var before_hits := target.hits.size()
	var before_pos: Array = []
	for h in target.hits:
		before_pos.append(h.pos)
	# timer: finish the session and verify shots are refused
	session.time_left = 0.05
	await _wait_state("ceasefire", 600)
	var n0 := session.shots.size()
	cool = 0.0
	ammo = 5
	_shoot()
	_check("timer end: no new shots accepted", session.shots.size() == n0 and session.state == "ceasefire")
	_check("timer end: session marked finished", session.finished)
	_check("holes visible == hits recorded", target.hole_count_visible() == target.hits.size(), "%d holes" % target.hits.size())
	# retrieve
	retrieve_target()
	_check("retrieve button starts the carrier", session.state == "retrieve" and retrieval.moving)
	await _frames(30)
	_check("retrieval progress is reported", retrieval.progress > 0.0 and retrieval.progress < 1.0 or session.state == "inspect", "progress %.2f" % retrieval.progress)
	await _wait_state("inspect", 3000)
	_check("target arrives at the station", absf(retrieval.pos_m - retrieval.home) < 0.02 and absf(target.root.global_position.z + retrieval.home) < 0.02, "z=%.2f" % target.root.global_position.z)
	var same := target.hits.size() == before_hits
	for i in before_pos.size():
		if i < target.hits.size() and (target.hits[i].pos as Vector2).distance_to(before_pos[i]) > 1e-6:
			same = false
	_check("bullet holes preserved on the retrieved target", same and target.hole_count_visible() == before_hits, "%d holes" % before_hits)
	_check("inspection panel shows totals only", hud.inspect_panel.find_children("*", "Button", true, false).is_empty() and hud.inspect_hit.text == "Оносон: %d" % target.scoring_count(), "%s | %s | %s" % [hud.inspect_sum.text, hud.inspect_hit.text, hud.inspect_miss.text])
	# a hole in the white paper outside the rings is a miss on the inspection panel
	var keep_hits := target.hits.duplicate()
	target.hits = [{"score": 9.0, "scoring": true}, {"score": 0.0, "scoring": false}]
	var keep_base := paper_shot_base
	paper_shot_base = session.shots.size() - 2
	hud.fill_inspect()
	_check("inspect: blank-paper hole counts as a miss", hud.inspect_hit.text == "Оносон: 1" and hud.inspect_miss.text == "Алдсан: 1", "%s / %s" % [hud.inspect_hit.text, hud.inspect_miss.text])
	target.hits = keep_hits
	paper_shot_base = keep_base
	hud.fill_inspect()
	_check("group statistics computed", target.group_stats().n == target.hits.size())
	await _frames(40)
	_check("inspection camera moved close to the target", cam.position.z < -0.1, "cam z %.2f" % cam.position.z)
	# return
	return_target()
	await _wait_state("standby", 3000)
	_check("return target sends it back to 200 m", absf(retrieval.pos_m - 200.0) < 0.02 and absf(target.root.global_position.z + 200.0) < 0.02)
	_check("holes still on the target after returning", target.hits.size() == before_hits and target.hole_count_visible() == before_hits)
	# results
	show_results()
	var r := last_results
	_check("results: shots = hits + misses", r.shots == r.hits + r.misses and r.shots == before_shots, "%d = %d + %d" % [r.shots, r.hits, r.misses])
	_check("results screen built", session.state == "results" and hud.results_holder.get_child_count() > 0)
	_check("results: wind summary present", r.wind.avg >= 0.0 and r.wind.has("from"))
	# ------------------------------------------------------------ 5. practice mode: no timer, retrieve and continue
	_show_menu()
	cfg.mode = "practice"
	cfg.dist = 50
	cfg.ttype = "competition"
	cfg.gun = "rifle"
	start_game()
	await _wait_state("play", 3000)
	var tl := session.time_left
	await _fire_burst(6, target.root.global_position, 3)
	await _frames(120)
	_check("practice: unlimited, never times out", session.state == "play" and not session.timed)
	cease_fire()
	_check("practice: cease fire enters ceasefire without ending the session", session.state == "ceasefire" and not session.finished)
	await _wait_landed()
	retrieve_target()
	await _wait_state("inspect", 3000)
	var held := target.hits.size()
	fresh_paper()
	_check("practice: fresh paper clears the holes", target.hits.size() == 0 and held > 0)
	return_target()
	await _wait_state("play", 3000)
	_check("practice: shooting resumes after the target returns", session.state == "play" and target.active)
	cease_fire()
	await _wait_landed()
	retrieve_target()
	await _wait_state("inspect", 3000)
	show_results()
	_show_menu()
	# ------------------------------------------------------------ 6. silhouette at a custom distance
	cfg.mode = "precision"
	cfg.dist = 75
	cfg.ttype = "silhouette"
	cfg.dur = 0
	start_game()
	await _wait_state("play", 3000)
	await _fire_burst(4, target.root.global_position, 3)
	await _wait_landed()
	_check("silhouette at custom 75 m scores zone hits", session.hits >= 2 and absf(target.root.global_position.z + 75.0) < 0.02, "hits %d, score %s" % [session.hits, str(session.score)])
	session.time_left = 0.01
	await _wait_state("ceasefire", 600)
	show_results()
	_show_menu()
	# ------------------------------------------------------------ 7. field modes (original gameplay) with the new physics
	var combos := [["classic", "rifle", 1], ["moving", "pistol", 2], ["flying", "sniper", 0], ["classic", "sniper", 1]]
	for c in combos:
		cfg.mode = c[0]
		cfg.gun = c[1]
		cfg.diff = c[2]
		cfg.dur = 0
		start_game()
		await _wait_state("play", 1000)
		var n := 0
		var guard := 0
		while session.state == "play" and guard < 3000:
			guard += 1
			cool = 0.0
			reload_t = 0.0
			ammo = maxi(ammo, 5)
			var best := Vector3.INF
			if cfg.mode == "flying":
				for d in field.discs:
					if d.on:
						best = d.m.position
						break
			else:
				for tg in field.targets:
					if tg.root.visible and tg.down <= 0.0:
						best = Vector3(tg.x, tg.y, tg.z)
						break
			if best != Vector3.INF and guard % 3 == 0:
				_aim_at(best)
				_shoot()
			await get_tree().process_frame
		_check("field mode %s/%s runs to the end" % [c[0], c[1]], session.state == "results" or session.state == "results", "state %s" % session.state)
		_check("field mode %s/%s scored" % [c[0], c[1]], last_results.shots > 0)
		_show_menu()
	# ------------------------------------------------------------ 8. graphics quality presets
	_show_menu()
	await _frames(2)
	var vp := get_viewport()
	var gv := func(arr: Array) -> Dictionary:   # {n: total instances, v: visible now, full: chunks drawn at full density}
		var d := {"n": 0, "v": 0, "full": 0}
		for mi in arr:
			var m: MultiMesh = (mi as MultiMeshInstance3D).multimesh
			d.n += m.instance_count
			d.v += m.instance_count if m.visible_instance_count < 0 else m.visible_instance_count
			if m.visible_instance_count < 0:
				d.full += 1
		return d
	var n_tall: int = gv.call(env.scenery.grass_tall).n
	var n_short: int = gv.call(env.scenery.grass_short).n
	_check("graphics: default preset is Low", GraphicsQuality.DEFAULT == 0 and GraphicsQuality.PRESETS[2].name == "Өндөр")
	GraphicsQuality.apply(2, vp, env)
	_check("graphics: High keeps the original look (MSAA4x+FXAA, SSAO, glow, 4 splits, 170 m, full grass)",
			vp.msaa_3d == Viewport.MSAA_4X and vp.screen_space_aa == Viewport.SCREEN_SPACE_AA_FXAA and is_equal_approx(vp.scaling_3d_scale, 1.0)
			and env.world_env.environment.ssao_enabled and env.world_env.environment.glow_enabled
			and env.sun.directional_shadow_mode == DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS
			and is_equal_approx(env.sun.directional_shadow_max_distance, 170.0)
			and gv.call(env.scenery.grass_tall).v >= n_tall * 0.80 and gv.call(env.scenery.grass_tall).full > 0)
	GraphicsQuality.apply(0, vp, env)
	_check("graphics: Low lowers AA, scale, SSAO, glow and shadows",
			vp.msaa_3d == Viewport.MSAA_DISABLED and is_equal_approx(vp.scaling_3d_scale, 0.7) and not env.sun.shadow_enabled
			and not env.world_env.environment.ssao_enabled and not env.world_env.environment.glow_enabled
			and env.sun.directional_shadow_mode == DirectionalLight3D.SHADOW_ORTHOGONAL and env.sun.directional_shadow_max_distance < 170.0)
	_check("graphics: Low thins grass but keeps every instance (layout/seed untouched)",
			n_tall == 24000 and n_short == 11000
			and gv.call(env.scenery.grass_tall).v > 0 and gv.call(env.scenery.grass_tall).v < n_tall * 0.4 and gv.call(env.scenery.grass_short).v < n_short * 0.4,
			"tall %d/%d  short %d/%d" % [gv.call(env.scenery.grass_tall).v, n_tall, gv.call(env.scenery.grass_short).v, n_short])
	GraphicsQuality.apply(1, vp, env)
	_check("graphics: Medium sits between Low and High",
			vp.msaa_3d == Viewport.MSAA_2X and not env.world_env.environment.ssao_enabled and env.world_env.environment.glow_enabled
			and gv.call(env.scenery.grass_tall).v > n_tall * 0.45 and gv.call(env.scenery.grass_tall).v < n_tall)
	# the HUD chips drive cfg and apply the preset
	hud._set_gfx(0)
	await _frames(2)
	_check("graphics: HUD choice updates cfg and applies it", int(cfg.gfx) == 0 and vp.msaa_3d == Viewport.MSAA_DISABLED
			and (hud.chips["gfx_p"][0] as Button).button_pressed)
	hud._set_gfx(2)
	await _frames(2)
	_check("graphics: High restores full-density near grass", int(cfg.gfx) == 2 and gv.call(env.scenery.grass_tall).v >= n_tall * 0.80 and gv.call(env.scenery.grass_tall).full > 0 and vp.msaa_3d == Viewport.MSAA_4X)
	_check("graphics: bad saved values are sanitized", GraphicsQuality.sanitize(-5) == 0 and GraphicsQuality.sanitize(99) == 2 and GraphicsQuality.sanitize("1") == 1)
	# ------------------------------------------------------------ 9. terrain: heights frozen, steppe ground colours
	# Reference heights recorded from the project before the ground-colour change; terrain geometry must never drift.
	var ref_pts := [Vector2(0, 0), Vector2(10, -100), Vector2(-20, -300), Vector2(60, 40), Vector2(150, -200),
			Vector2(-400, -600), Vector2(900, -1500), Vector2(-1800, -2500), Vector2(30, 24), Vector2(14, -320)]
	var ref_h := [0.0, 0.0, 0.0, 7.59927, 10.40368, 11.27665, 188.28597, 547.41935, 0.43925, 0.0]
	var worst := 0.0
	for i in ref_pts.size():
		worst = maxf(worst, absf(Terrain.height_at(ref_pts[i].x, ref_pts[i].y) - float(ref_h[i])))
	_check("terrain: height_at() unchanged at 10 reference points (lane, hills, mountains, pads)", worst < 0.0005, "max diff %.6f m" % worst)
	var col_ok := true
	var sr := 0.0
	var sg := 0.0
	for i in 40:
		for j in 40:
			var gx := -300.0 + i * 15.0
			var gz := 60.0 - j * 12.0
			var gh := Terrain.height_at(gx, gz)
			var c1 := Terrain.ground_color(gx, gz, gh, 0.1)
			var c2 := Terrain.ground_color(gx, gz, gh, 0.1)
			col_ok = col_ok and c1 == c2 and is_finite(c1.r) and is_finite(c1.g) and is_finite(c1.b) and c1.r >= 0.0 and c1.g >= 0.0 and c1.b >= 0.0 and c1.r <= 1.0 and c1.g <= 1.0 and c1.b <= 1.0
			sr += c1.r
			sg += c1.g
	_check("terrain: ground colours valid and deterministic (1600 samples)", col_ok)
	_check("terrain: ground reads as dry steppe (straw-dominant, not lush green)", sr / sg > 0.95, "mean R/G %.2f (was 0.78)" % (sr / sg))
	var lane_c := Terrain.ground_color(0.0, -100.0, 0.0, 0.0)
	var yard_c := Terrain.ground_color(0.0, 10.0, 0.0, 0.0)
	var lane_d := Vector3(lane_c.r, lane_c.g, lane_c.b).distance_to(Vector3(yard_c.r, yard_c.g, yard_c.b))
	_check("terrain: lane stays distinct from the packed-earth yard", lane_d > 0.02, "dist %.3f" % lane_d)
	# ------------------------------------------------------------ 10. LOD, shadow distance, shader and animation optimisations
	var sc: Scenery = env.scenery
	# 10a. scenery layout is bit-for-bit the pre-LOD layout (reference values recorded from the previous project)
	var ref_layers := {
		"grass_tall": [24000, -58974.967, 104638.077, -3260013.757, 931541318.1], "grass_short": [11000, 28011.787, 0.0, -521217.082, 41773198.7],
		"bush0": [83, -94.842, 592.426, -9537.185, 3380849.6], "bush1": [85, -225.200, 650.410, -11529.852, 3800559.1],
		"bush2": [86, 1086.699, 661.980, -11185.947, 3740642.0], "trunk": [62, -889.876, 513.158, -9086.802, 2835725.4],
		"crown_a": [33, -883.522, 360.379, -3933.845, 1237609.0], "crown_b": [33, -879.125, 360.192, -3935.733, 1237827.8],
		"pine": [369, 4750.282, 4923.162, -163905.429, 161776729.4], "rock0": [44, 298.866, 472.878, -4612.284, 2089586.2],
		"rock1": [61, 1087.221, 573.210, -10285.506, 4031136.5], "rock2": [65, 324.768, 641.173, -9549.821, 3991910.9],
		"fence_post": [274, -24.000, 202.139, -43688.000, 10916381.6], "fence_rail": [544, 0.0, 528.362, -86784.000, 21594406.9]}
	var layout_ok := true
	var layout_bad := ""
	for k in ref_layers:
		var st: Dictionary = sc.layout_stats.get(k, {})
		var rf: Array = ref_layers[k]
		var good: bool = not st.is_empty() and st.n == rf[0] and absf(st.x - rf[1]) < 0.01 and absf(st.y - rf[2]) < 0.01 and absf(st.z - rf[3]) < 0.01 and absf(st.sumsq - rf[4]) < maxf(0.5, rf[4] * 1e-8)
		if not good:
			layout_ok = false
			layout_bad += k + " "
	_check("lod: all 14 scenery layers keep the exact seeded layout (count, position sums)", layout_ok, layout_bad)
	# 10b. chunked grass keeps every instance and stays culled per cell
	var tall_n := 0
	var max_chunk := 0
	for mi in sc.grass_tall:
		var chunk_n := ((mi as MultiMeshInstance3D).multimesh).instance_count
		tall_n += chunk_n
		max_chunk = maxi(max_chunk, chunk_n)
	_check("lod: tall grass split into many culling cells without losing tufts", tall_n == 24000 and sc.grass_tall.size() >= 30 and max_chunk <= 2500,
			"%d chunks, biggest %d" % [sc.grass_tall.size(), max_chunk])
	var fade_ok := true
	for c in sc._lod_chunks:
		var mi2: MultiMeshInstance3D = c.mi
		fade_ok = fade_ok and mi2.visibility_range_fade_mode == GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF and mi2.visibility_range_end_margin > 0.0 and mi2.visibility_range_end > 0.0
	_check("lod: every grass cell fades out over a margin instead of popping", fade_ok)
	# 10c. density LOD: monotonic with distance, never empty, preset-ordered
	var cam0 := Vector3(0.0, 1.7, 0.0)
	var tot := {}
	for pi in 3:
		GraphicsQuality.apply(pi, vp, env)
		sc.update_lod(cam0, true)
		tot[pi] = gv.call(sc.grass_tall).v + gv.call(sc.grass_short).v
	_check("lod: visible grass ordered Low < Medium < High <= total", tot[0] < tot[1] and tot[1] < tot[2] and tot[2] <= 35000, "%s" % str(tot))
	GraphicsQuality.apply(2, vp, env)
	sc.update_lod(cam0, true)
	var pairs: Array = []
	var min_vis := 999999
	for c in sc._lod_chunks:
		if c.layer == "grass_tall":
			pairs.append([sc._chunk_fraction(c, cam0), (c.rect as Rect2).get_center().distance_to(Vector2(cam0.x, cam0.z))])
			min_vis = mini(min_vis, (c.mm as MultiMesh).instance_count if (c.mm as MultiMesh).visible_instance_count < 0 else (c.mm as MultiMesh).visible_instance_count)
	pairs.sort_custom(func(a, b): return a[1] < b[1])
	var mono := true
	var biggest_jump := 0.0
	for i in range(1, pairs.size()):
		# centre distance only approximates the rect distance used for the fraction, so allow a small wobble
		biggest_jump = maxf(biggest_jump, pairs[i][0] - pairs[i - 1][0])
	mono = pairs[pairs.size() - 1][0] <= pairs[0][0] + 1e-6 and biggest_jump < 0.12
	_check("lod: grass thins smoothly with distance (no hard density boundary)", mono, "near %.2f far %.2f  largest rise between neighbours %.3f" % [pairs[0][0], pairs[pairs.size() - 1][0], biggest_jump])
	_check("lod: no grass cell is ever emptied (landscape never looks bare)", min_vis >= 1)
	# 10d. range scales with the preset and a camera far down-range keeps nearby grass
	GraphicsQuality.apply(0, vp, env)
	var r_low: float = (sc.grass_tall[0] as MultiMeshInstance3D).visibility_range_end
	GraphicsQuality.apply(1, vp, env)
	var r_med: float = (sc.grass_tall[0] as MultiMeshInstance3D).visibility_range_end
	GraphicsQuality.apply(2, vp, env)
	var r_high: float = (sc.grass_tall[0] as MultiMeshInstance3D).visibility_range_end
	_check("lod: grass range Low < Medium < High (High keeps the original 190 m)", r_low < r_med and r_med < r_high and is_equal_approx(r_high, 190.0), "%.0f / %.0f / %.0f m" % [r_low, r_med, r_high])
	sc.update_lod(Vector3(0.0, 1.7, -250.0), true)
	var near_far_cam := 0
	for c in sc._lod_chunks:
		if c.layer == "grass_tall" and (c.rect as Rect2).get_center().distance_to(Vector2(0.0, -250.0)) < 40.0:
			near_far_cam += 1 if (c.mm as MultiMesh).visible_instance_count < 0 else 0
	_check("lod: density follows the camera (inspect view far down-range gets full-density grass)", near_far_cam > 0)
	sc.update_lod(cam0, true)
	# 10e. shadow distance optimisation
	var casters_before := 0
	var count_casters := func(root_n: Node) -> int:
		var q := [root_n]
		var c := 0
		while not q.is_empty():
			var n: Node = q.pop_back()
			if n is MeshInstance3D and (n as MeshInstance3D).cast_shadow != GeometryInstance3D.SHADOW_CASTING_SETTING_OFF:
				c += 1
			q.append_array(n.get_children())
		return c
	casters_before = count_casters.call(station)
	var offs := {}
	for pi in 3:
		GraphicsQuality.apply(pi, vp, env)
		sc.update_lod(cam0, true)
		offs[pi] = sc.shadow_off_count
	_check("shadows: tiny far props stop casting, more on lower presets (Low >= Medium >= High > 0)", offs[0] >= offs[1] and offs[1] >= offs[2] and offs[2] > 0 and offs[0] > offs[2], "%s props dropped" % str(offs))
	var near_ok := true
	for e in sc._shadow_nodes:
		if cam0.distance_to(e.pos) <= 15.0 and not e.on:
			near_ok = false
	_check("shadows: nothing within 15 m of the shooter ever loses its shadow (even on Low)", near_ok)
	_check("shadows: the player's own station casters are untouched by presets", count_casters.call(station) == casters_before)
	GraphicsQuality.apply(2, vp, env)
	sc.set_shadow_detail(0.0, 0.0)
	_check("shadows: disabling the optimisation restores every original caster", sc.shadow_off_count == 0)
	GraphicsQuality.apply(2, vp, env)
	var pine_on := 0
	var pine_off := 0
	for ch in sc.get_children():
		if ch is MultiMeshInstance3D and (ch as MultiMeshInstance3D).visibility_range_end == 1400.0:
			if (ch as GeometryInstance3D).cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF:
				pine_off += (ch as MultiMeshInstance3D).multimesh.instance_count
			else:
				pine_on += (ch as MultiMeshInstance3D).multimesh.instance_count
	_check("shadows: far pines (beyond the sun-shadow distance) are a separate no-shadow layer, nothing lost", pine_on + pine_off == 369 and pine_off > 200 and pine_on > 0, "%d with shadows, %d without" % [pine_on, pine_off])
	_check("shadows: cascade blending on Medium/High, off on Low", GraphicsQuality.PRESETS[2].blend and GraphicsQuality.PRESETS[1].blend and not GraphicsQuality.PRESETS[0].blend and env.sun.directional_shadow_blend_splits)
	# 10f. shaders: one Shader per source, public uniform names intact
	var sa := Shaders.make(Shaders.GRASS)
	var sb := Shaders.make(Shaders.GRASS)
	_check("shaders: one Shader per source, separate ShaderMaterials", sa.shader == sb.shader and sa != sb and Shaders.make(Shaders.FOLIAGE).shader != sa.shader)
	var uni_ok := true
	for pair in [[Shaders.GRASS, ["uniform vec3 wind", "uniform vec3 base_col", "uniform vec3 tip_col"]], [Shaders.FOLIAGE, ["uniform vec3 wind", "uniform float sway"]],
			[Shaders.FLAG, ["uniform float wspeed", "uniform vec3 col_a", "uniform vec3 col_b"]], [Shaders.SOCK, ["uniform float wspeed"]],
			[Shaders.SKY, ["uniform vec2 cloud_offset", "uniform float cloud_cover", "uniform vec3 top_col"]], [Shaders.TERRAIN, ["uniform float lane_half_w", "uniform float lane_z_near", "uniform float lane_z_far"]],
			[Shaders.PAPER, ["uniform int mode", "uniform vec2 sheet", "uniform float radius", "uniform sampler2D art"]]]:
		for u in pair[1]:
			uni_ok = uni_ok and (pair[0] as String).contains(u)
	_check("shaders: every existing uniform name is still present", uni_ok)
	# the closed-form inverse used by the wind shaders equals inverse(mat3) for the instance transforms Scenery builds
	var inv_err := 0.0
	var irng := RandomNumberGenerator.new()
	irng.seed = 7
	for i in 400:
		var s1 := irng.randf_range(0.2, 3.0)
		var tf: Transform3D = sc._xf(Vector3.ZERO, irng.randf() * TAU, Vector3(s1, s1 * irng.randf_range(0.6, 2.0), s1))
		var dd := Vector3(irng.randf_range(-1, 1), 0.0, irng.randf_range(-1, 1)) * irng.randf_range(0.001, 0.2)
		var m3 := tf.basis
		var want := m3.inverse() * dd
		var got := Vector3(m3.x.dot(dd) / m3.x.dot(m3.x), m3.y.dot(dd) / m3.y.dot(m3.y), m3.z.dot(dd) / m3.z.dot(m3.z))
		inv_err = maxf(inv_err, (want - got).length() / maxf(dd.length(), 1e-9))
	_check("shaders: wind-shader closed-form inverse matches inverse(mat3) (400 instance transforms)", inv_err < 1e-4, "max relative error %.7f" % inv_err)
	# 10g. animation: frame-rate independent easing, calibrated to the old feel at 60 fps
	var ease_ok := true
	for k in [3.0, 4.0, 5.0, 6.0, 8.0, 14.0, 18.0]:
		ease_ok = ease_ok and absf(_ease(1.0 / 60.0, k) - minf(1.0, k / 60.0)) < 1e-9
		var one := _ease(1.0 / 30.0, k)
		var two := 1.0 - (1.0 - _ease(1.0 / 60.0, k)) * (1.0 - _ease(1.0 / 60.0, k))
		var four := 1.0 - pow(1.0 - _ease(1.0 / 120.0, k), 4.0)
		ease_ok = ease_ok and absf(one - two) < 1e-9 and absf(one - four) < 1e-9
	_check("animation: camera easing equals the old feel at 60 fps and is frame-rate independent", ease_ok)
	env._cloud_push_t = 0.0   # the throttle timer carries state from earlier frames; start the window cleanly
	var sky_before = env.sky_mat.get_shader_parameter("cloud_offset")
	var co0: Vector2 = env.cloud_off
	env.update(0.01, wind)
	env.update(0.01, wind)
	var cloud_held: bool = env.sky_mat.get_shader_parameter("cloud_offset") == sky_before and env.cloud_off != co0
	var cloud_pushed := false
	for i in 4:
		env.update(0.01, wind)
		if env.sky_mat.get_shader_parameter("cloud_offset") == env.cloud_off:
			cloud_pushed = true
			break
	_check("animation: cloud drift accumulates every frame but reaches the sky shader at 20 Hz", cloud_held and cloud_pushed)
	GraphicsQuality.apply(int(cfg.gfx), vp, env)
	sc.update_lod(cam0, true)
	# ------------------------------------------------------------ 11. steppe vegetation colours, atmosphere, terrain transitions
	var sat_of := func(c: Color) -> float:   # HSV-style saturation of a linear colour, measured in sRGB
		var cs_ := c.linear_to_srgb()
		var mxc := maxf(cs_.r, maxf(cs_.g, cs_.b))
		return (mxc - minf(cs_.r, minf(cs_.g, cs_.b))) / maxf(mxc, 1e-4)
	var lum_of := func(c: Color) -> float:   # linear luminance of an sRGB colour
		var lc := c.srgb_to_linear()
		return 0.2126 * lc.r + 0.7152 * lc.g + 0.0722 * lc.b
	# 11a. the colour work did not touch the random sequence or the layout
	_check("steppe: scenery RNG ends in exactly the same state as before the colour change (no call added/removed/reordered)",
			sc.rng.state == -7922569938448253561 and sc.rng.seed == 20260)
	# 11b. grass colours: muted straw/olive, consistent with the ground
	_check("steppe: grass shader colours are set from the steppe palette", sc.grass_mat.get_shader_parameter("tip_col") == Scenery.GRASS_TIP_COL and sc.grass_mat.get_shader_parameter("base_col") == Scenery.GRASS_BASE_COL)
	var tip_lin := Scenery.GRASS_TIP_COL.srgb_to_linear()
	var grass_ok := true
	var grass_info := ""
	for t in [0.0, 0.5, 1.0]:
		var tint := Scenery.GRASS_TINT_SAGE.lerp(Scenery.GRASS_TINT_STRAW, t)
		var tipc := Color(tip_lin.r * tint.r, tip_lin.g * tint.g, tip_lin.b * tint.b)
		var tsr := tipc.linear_to_srgb()
		var sat: float = sat_of.call(tipc)
		grass_ok = grass_ok and sat > 0.30 and sat < 0.58 and tsr.g / tsr.r > 0.80 and tsr.g / tsr.r < 1.12 and tsr.b / tsr.r > 0.35 and tsr.b / tsr.r < 0.66
		grass_info += "t=%.1f sat %.2f G/R %.2f  " % [t, sat, tsr.g / tsr.r]
	_check("steppe: grass tips are muted olive-to-straw (saturation 0.3-0.58, not lime; was 0.69-0.73)", grass_ok, grass_info)
	var cs: Dictionary = sc.colour_stats
	var ref_tint := {"grass_tall": [0.9221, 0.9458, 0.7999], "grass_short": [0.8934, 0.9322, 0.7771], "pine": [1.0588, 1.0289, 0.8689], "rock1": [1.0160, 0.9872, 0.9133]}
	var tint_ok := true
	for k in ref_tint:
		var st: Dictionary = cs.get(k, {})
		var rf: Array = ref_tint[k]
		tint_ok = tint_ok and not st.is_empty() and absf(st.r / st.n - rf[0]) < 0.002 and absf(st.g / st.n - rf[1]) < 0.002 and absf(st.b / st.n - rf[2]) < 0.002
	_check("steppe: per-layer tint statistics are deterministic (reference values)", tint_ok)
	var range_ok := true
	for k in cs:
		range_ok = range_ok and cs[k].lo > 0.45 and cs[k].hi < 1.35
	_check("steppe: no instance tint is extreme (all layers within 0.45-1.35 brightness)", range_ok and cs.size() == 12, "%d tinted layers" % cs.size())
	# 11c. vegetation follows the ground: the grass tint's warmth tracks the terrain dryness at the same spot
	var prng := RandomNumberGenerator.new()
	prng.seed = 11
	var dxs: Array = []
	var warm: Array = []
	for i in 500:
		var px := prng.randf_range(-120.0, 120.0)
		var pz := prng.randf_range(60.0, -330.0)
		var dr := Terrain.dryness_at(px, pz)
		var tn := Scenery._grass_tint(px, pz, dr)
		dxs.append(dr)
		warm.append(tn.r / tn.g)
	var mx_ := 0.0
	var my_ := 0.0
	for i in dxs.size():
		mx_ += dxs[i]
		my_ += warm[i]
	mx_ /= dxs.size()
	my_ /= dxs.size()
	var sxy := 0.0
	var sxx := 0.0
	var syy := 0.0
	for i in dxs.size():
		sxy += (dxs[i] - mx_) * (warm[i] - my_)
		sxx += (dxs[i] - mx_) * (dxs[i] - mx_)
		syy += (warm[i] - my_) * (warm[i] - my_)
	var corr := sxy / sqrt(maxf(sxx * syy, 1e-12))
	var dmin := 1.0
	var dmax := 0.0
	for d in dxs:
		dmin = minf(dmin, d)
		dmax = maxf(dmax, d)
	_check("steppe: grass warmth follows the ground's dry/fresh patches (correlation > 0.8)", corr > 0.8 and (dmax - dmin) > 0.4, "r = %.2f, dryness spans %.2f-%.2f" % [corr, dmin, dmax])
	_check("steppe: colour helpers are deterministic and RNG-free", Scenery._grass_tint(3.0, 4.0, 0.4) == Scenery._grass_tint(3.0, 4.0, 0.4) and Scenery._hash2(7.5, -3.25, 1.0) >= 0.0 and Scenery._hash2(7.5, -3.25, 1.0) < 1.0
			and Terrain.dryness_at(12.0, -80.0) == Terrain.dryness_at(12.0, -80.0))
	# 11d. shrubs and trees stay distinguishable from grass: darker, and the conifers darkest
	var grass_lum: float = lum_of.call(Scenery.GRASS_TIP_COL)
	var dark_ok := true
	for c in Scenery.BUSH_TOP + [Scenery.CROWN_A[1], Scenery.CROWN_B[1], Scenery.PINE_COLS[1]]:
		dark_ok = dark_ok and float(lum_of.call(c)) < grass_lum * 0.85
	_check("steppe: bushes, tree crowns and pines are clearly darker than the grass", dark_ok and float(lum_of.call(Scenery.PINE_COLS[1])) < float(lum_of.call(Scenery.CROWN_A[1])),
			"grass tip L %.3f, pine L %.3f" % [grass_lum, float(lum_of.call(Scenery.PINE_COLS[1]))])
	var foliage_sat_ok := true
	for c in Scenery.BUSH_TOP + [Scenery.CROWN_A[1], Scenery.CROWN_B[1], Scenery.PINE_COLS[1]]:
		var cc: Color = c
		foliage_sat_ok = foliage_sat_ok and (maxf(cc.r, maxf(cc.g, cc.b)) - minf(cc.r, minf(cc.g, cc.b))) / maxf(cc.r, maxf(cc.g, cc.b)) < 0.62
	_check("steppe: foliage palettes are not over-saturated greens (was up to 0.70)", foliage_sat_ok)
	# 11e. terrain appearance: ragged rock transition, softer snow, geometry untouched (heights guarded in section 9)
	var rock_flat := Terrain.ground_color(150.0, -200.0, 10.0, 0.05)
	var rock_steep := Terrain.ground_color(150.0, -200.0, 10.0, 0.9)
	_check("terrain: steep ground turns to grey-brown rock (less saturated than the flat steppe)", float(sat_of.call(rock_steep)) < float(sat_of.call(rock_flat)) - 0.08,
			"flat %.2f -> steep %.2f" % [float(sat_of.call(rock_flat)), float(sat_of.call(rock_steep))])
	var far_n := 0
	var far_white := 0
	var far_snowy := 0
	for gi in 151:
		for gj in 66:
			var fx := -3000.0 + gi * 40.0
			var fz := -600.0 - gj * 40.0
			var fh := Terrain.height_at(fx, fz)
			var fe := 8.0
			var fsl := Vector2(Terrain.height_at(fx + fe, fz) - Terrain.height_at(fx - fe, fz), Terrain.height_at(fx, fz + fe) - Terrain.height_at(fx, fz - fe)).length() / (2.0 * fe)
			var fc := Terrain.ground_color(fx, fz, fh, fsl).linear_to_srgb()
			var fl := 0.2126 * fc.r + 0.7152 * fc.g + 0.0722 * fc.b
			far_n += 1
			far_white += 1 if fl > 0.80 else 0
			far_snowy += 1 if fl > 0.70 else 0
	_check("terrain: far mountains keep some snow but no longer a stark white outline (near-white 6.8% -> under 2%)",
			far_white * 50 < far_n and far_snowy * 200 > far_n and far_snowy * 20 < far_n, "near-white %.2f%%, snowy %.2f%%" % [100.0 * far_white / far_n, 100.0 * far_snowy / far_n])
	# 11f. atmosphere: natural, hazy, and still clear for targets at 100-300 m
	var wenv: Environment = env.world_env.environment
	var sky_top: Color = env.sky_mat.get_shader_parameter("top_col")
	var sky_hor: Color = env.sky_mat.get_shader_parameter("hor_col")
	_check("atmosphere: light fog, so targets stay clear (>= 90% transmission at 300 m)", is_equal_approx(wenv.fog_density, 0.00021) and exp(-wenv.fog_density * 300.0) > 0.90,
			"%.1f%% at 300 m" % (100.0 * exp(-wenv.fog_density * 300.0)))
	_check("atmosphere: fog colour matches the horizon so ridges fade into the sky (distance < 0.05)",
			Vector3(wenv.fog_light_color.r - sky_hor.r, wenv.fog_light_color.g - sky_hor.g, wenv.fog_light_color.b - sky_hor.b).length() < 0.05)
	_check("atmosphere: sky stays clearly blue but less saturated than before (zenith saturation < 0.82; pale horizon)",
			sky_top.s > 0.50 and sky_top.s < 0.82 and sky_top.b > sky_top.g and sky_top.g > sky_top.r and sky_top.b - sky_top.r > 0.35 and sky_hor.s < 0.26 and sky_hor.v > 0.80,
			"zenith s %.2f, horizon s %.2f v %.2f" % [sky_top.s, sky_hor.s, sky_hor.v])
	_check("atmosphere: no heavy grading or bloom (saturation <= 1.12, glow threshold and intensity unchanged)",
			wenv.adjustment_saturation <= 1.12 and wenv.adjustment_contrast <= 1.12 and is_equal_approx(wenv.glow_hdr_threshold, 1.5) and is_equal_approx(wenv.glow_intensity, 0.35))
	var sun_c := env.sun.light_color
	_check("atmosphere: sunlight is warm but not orange (R >= G >= B, B/R > 0.75)", sun_c.r >= sun_c.g and sun_c.g >= sun_c.b and sun_c.b / sun_c.r > 0.75 and is_equal_approx(env.sun.light_energy, 1.45))
	# 11g. the optimisation work from the previous session is intact
	_check("steppe: grass chunking, density LOD, 20 Hz clouds and shared shaders still in place",
			sc.grass_tall.size() >= 30 and sc._lod_chunks.size() >= 140 and is_equal_approx(EnvironmentManager.CLOUD_PUSH_INTERVAL, 0.05)
			and Shaders.make(Shaders.GRASS).shader == Shaders.make(Shaders.GRASS).shader and GraphicsQuality.PRESETS.size() == 3
			and is_equal_approx(GraphicsQuality.PRESETS[2].grass_range, 1.0) and is_equal_approx(GraphicsQuality.PRESETS[2].grass, 1.0))
	# ------------------------------------------------------------ 12. grass tuft silhouette (mesh only, topology unchanged)
	var tuft_ok := true
	var tuft_info := ""
	for hw in [[0.55, 0.17], [0.17, 0.10]]:
		var th: float = hw[0]
		var tw: float = hw[1]
		var tm: ArrayMesh = MeshKit.grass_tuft(th, tw)
		var ta := tm.surface_get_arrays(0)
		var tv: PackedVector3Array = ta[Mesh.ARRAY_VERTEX]
		var tuv: PackedVector2Array = ta[Mesh.ARRAY_TEX_UV]
		var ti: PackedInt32Array = ta[Mesh.ARRAY_INDEX]
		var ymax := -1.0
		var ymin := 1.0
		var reach := 0.0
		var finite := true
		for v in tv:
			ymax = maxf(ymax, v.y)
			ymin = minf(ymin, v.y)
			reach = maxf(reach, Vector2(v.x, v.z).length())
			finite = finite and is_finite(v.x) and is_finite(v.y) and is_finite(v.z)
		var uv_ok := true
		for uvv in tuv:
			uv_ok = uv_ok and (is_equal_approx(uvv.y, 0.0) or is_equal_approx(uvv.y, 0.55) or is_equal_approx(uvv.y, 1.0))
		var min_area := 1e9
		for k in range(0, ti.size(), 3):
			min_area = minf(min_area, (tv[ti[k + 1]] - tv[ti[k]]).cross(tv[ti[k + 2]] - tv[ti[k]]).length() * 0.5)
		# the three blades must differ in height (tip y of each blade) and in how far the tip leans out
		var tip_y: Array = [tv[4].y, tv[9].y, tv[14].y]
		var tip_r: Array = [Vector2(tv[4].x, tv[4].z).length(), Vector2(tv[9].x, tv[9].z).length(), Vector2(tv[14].x, tv[14].z).length()]
		var h_spread := (maxf(tip_y[0], maxf(tip_y[1], tip_y[2])) - minf(tip_y[0], minf(tip_y[1], tip_y[2]))) / th
		var r_spread := (maxf(tip_r[0], maxf(tip_r[1], tip_r[2])) - minf(tip_r[0], minf(tip_r[1], tip_r[2]))) / th
		tuft_ok = tuft_ok and tv.size() == 15 and ti.size() == 27 and tuv.size() == 15 and uv_ok and finite and is_equal_approx(ymax, th) and is_equal_approx(ymin, 0.0)
		tuft_ok = tuft_ok and h_spread > 0.2 and r_spread > 0.08 and reach < 0.6 * th + tw and min_area > 1e-7
		tuft_info += "h=%.2f: tip heights vary %.0f%%, lean varies %.0f%% of h, reach %.2f m, min tri %.6f m2   " % [th, 100.0 * h_spread, 100.0 * r_spread, reach, min_area]
	_check("grass: tuft keeps 15 vertices / 9 triangles / UV layout, base at y=0, tallest blade = h, no degenerate triangles; blades now differ", tuft_ok, tuft_info)
	var tuft_a := MeshKit.grass_tuft(0.55, 0.17).surface_get_arrays(0)
	var tuft_b := MeshKit.grass_tuft(0.55, 0.17).surface_get_arrays(0)
	_check("grass: tuft mesh is deterministic", tuft_a[Mesh.ARRAY_VERTEX] == tuft_b[Mesh.ARRAY_VERTEX] and tuft_a[Mesh.ARRAY_INDEX] == tuft_b[Mesh.ARRAY_INDEX])
	var tall_mesh: Mesh = (sc.grass_tall[0] as MultiMeshInstance3D).multimesh.mesh
	var tall_aabb := tall_mesh.get_aabb()
	_check("grass: scenery uses the new tuft (same 9 tris) and its bounds stay modest for chunk culling", tall_mesh.surface_get_arrays(0)[Mesh.ARRAY_INDEX].size() == 27 and tall_aabb.size.y > 0.54 and tall_aabb.size.y < 0.56 and maxf(tall_aabb.size.x, tall_aabb.size.z) < 0.5,
			"bounds %.2f x %.2f x %.2f m" % [tall_aabb.size.x, tall_aabb.size.y, tall_aabb.size.z])
	# ------------------------------------------------------------ 13. conifer (pine) silhouette: mesh-only change (Session 7)
	var cn_h := 1.0
	var cn_r := 0.36
	var cn_lo := Color(0.07, 0.15, 0.10)
	var cn_hi := Color(0.15, 0.27, 0.16)
	var cn_mesh := MeshKit.conifer(cn_h, cn_r, 4, 303, cn_lo, cn_hi)
	var cn_a := cn_mesh.surface_get_arrays(0)
	var cn_v: PackedVector3Array = cn_a[Mesh.ARRAY_VERTEX]
	var cn_n: PackedVector3Array = cn_a[Mesh.ARRAY_NORMAL]
	var cn_uv: PackedVector2Array = cn_a[Mesh.ARRAY_TEX_UV]
	var cn_c: PackedColorArray = cn_a[Mesh.ARRAY_COLOR]
	# 13a. topology: unindexed flat-shaded triangles, every attribute array the same length, polygon budget kept small
	var cn_tris := cn_v.size() / 3
	_check("pine: conifer topology = 84 triangles / 252 vertices (was 28 / 84), all attribute arrays match, within the polygon budget",
			cn_v.size() == 252 and cn_v.size() % 3 == 0 and cn_n.size() == cn_v.size() and cn_uv.size() == cn_v.size() and cn_c.size() == cn_v.size() and cn_tris <= 100,
			"%d vertices, %d triangles" % [cn_v.size(), cn_tris])
	# 13b. bounds: base never below y = 0 (ground clearance as before), leader tip just under the nominal height, footprint close to the old cone stack (0.39)
	var cn_ymin := 1e9
	var cn_ymax := -1e9
	var cn_reach := 0.0
	var cn_finite := true
	for p in cn_v:
		cn_ymin = minf(cn_ymin, p.y)
		cn_ymax = maxf(cn_ymax, p.y)
		cn_reach = maxf(cn_reach, Vector2(p.x, p.z).length())
		cn_finite = cn_finite and is_finite(p.x) and is_finite(p.y) and is_finite(p.z)
	_check("pine: conifer bounds (base y >= 0, tip 0.95..1.0 of height, reach 0.30..0.50 of the 0.36 radius scale), all finite",
			cn_finite and cn_ymin >= 0.0 and cn_ymax > 0.95 * cn_h and cn_ymax <= cn_h and cn_reach > 0.30 and cn_reach < 0.50,
			"y %.3f..%.3f, reach %.3f (old cone stack: y 0..0.955, reach 0.393)" % [cn_ymin, cn_ymax, cn_reach])
	# 13c. no degenerate triangles; flat unit normals that equal the face normal of the winding, and every face points outward and up
	#      (Godot front faces are clockwise, so the outward normal is -(b-a)x(c-a); a wrong winding would flip these checks)
	var cn_min_area := 1e9
	var cn_norm_ok := true
	var cn_out_ok := true
	var cn_min_ny := 1e9
	var cn_min_agree := 1e9
	for k in range(0, cn_v.size(), 3):
		var cn_cross := (cn_v[k + 1] - cn_v[k]).cross(cn_v[k + 2] - cn_v[k])
		cn_min_area = minf(cn_min_area, cn_cross.length() * 0.5)
		var cn_geo := -cn_cross.normalized()
		var cen := (cn_v[k] + cn_v[k + 1] + cn_v[k + 2]) / 3.0
		for j in 3:
			var nn := cn_n[k + j]
			cn_norm_ok = cn_norm_ok and is_finite(nn.x) and is_finite(nn.y) and is_finite(nn.z) and absf(nn.length() - 1.0) < 1e-3
			cn_min_agree = minf(cn_min_agree, nn.dot(cn_geo))
		cn_min_ny = minf(cn_min_ny, cn_geo.y)
		cn_out_ok = cn_out_ok and cn_geo.y > 0.0 and cn_geo.x * cen.x + cn_geo.z * cen.z > 0.0
	_check("pine: conifer has no degenerate triangles; normals are finite, unit length, flat (= face normal) and every face winds outward and up", cn_min_area > 1e-3 and cn_norm_ok and cn_out_ok and cn_min_agree > 0.999,
			"min triangle area %.5f (height^2 units), min face normal.y %.3f, min normal/face agreement %.4f" % [cn_min_area, cn_min_ny, cn_min_agree])
	# 13d. UV.y is the height fraction (0 at the base, 1 at the leader tip, as the foliage sway shader expects); colours follow the same pine palette
	var cn_uv_ok := true
	var cn_uv_max := 0.0
	var cn_col_ok := true
	for i in cn_v.size():
		cn_uv_ok = cn_uv_ok and is_equal_approx(cn_uv[i].x, 0.0) and cn_uv[i].y >= 0.0 and cn_uv[i].y <= 1.0 and absf(cn_uv[i].y - cn_v[i].y / (cn_h * MeshKit.CONIFER_TOP)) < 1e-4
		cn_uv_max = maxf(cn_uv_max, cn_uv[i].y)
		var want := cn_lo.lerp(cn_hi, cn_uv[i].y)
		for ch in 3:
			# per-tier shade is 0.94..1.06; mesh colours are stored as 8-bit, so allow one quantisation step (1/255) on top
			cn_col_ok = cn_col_ok and cn_c[i][ch] >= want[ch] * 0.94 - 1.0 / 255.0 and cn_c[i][ch] <= want[ch] * 1.06 + 1.0 / 255.0
	_check("pine: conifer UV.y = height fraction (tip = 1) and vertex colours stay on the existing pine palette (per-tier shade 0.94..1.06, 8-bit storage)", cn_uv_ok and cn_col_ok and is_equal_approx(cn_uv_max, 1.0))
	# 13e. deterministic (local seeded RNG only) and sensitive to its seed
	var cn_b := MeshKit.conifer(cn_h, cn_r, 4, 303, cn_lo, cn_hi).surface_get_arrays(0)
	var cn_other := MeshKit.conifer(cn_h, cn_r, 4, 304, cn_lo, cn_hi).surface_get_arrays(0)
	_check("pine: conifer mesh is deterministic (vertices, normals, UVs, colours identical) and depends on its seed",
			cn_b[Mesh.ARRAY_VERTEX] == cn_a[Mesh.ARRAY_VERTEX] and cn_b[Mesh.ARRAY_NORMAL] == cn_a[Mesh.ARRAY_NORMAL] and cn_b[Mesh.ARRAY_TEX_UV] == cn_a[Mesh.ARRAY_TEX_UV] and cn_b[Mesh.ARRAY_COLOR] == cn_a[Mesh.ARRAY_COLOR] and cn_other[Mesh.ARRAY_VERTEX] != cn_a[Mesh.ARRAY_VERTEX])
	# 13f. irregular tiers: the lowest branches differ in length and droop (the old cone stack had one radius per layer), and the crown tapers
	var cn_low_r: Array = []
	var cn_low_y: Array = []
	var cn_top_reach := 0.0
	for p in cn_v:
		var rr := Vector2(p.x, p.z).length()
		if p.y < 0.15 * cn_h and rr > 0.12:
			cn_low_r.append(rr)
			cn_low_y.append(p.y)
		if p.y > 0.80 * cn_h:
			cn_top_reach = maxf(cn_top_reach, rr)
	var cn_r_spread := (float(cn_low_r.max()) - float(cn_low_r.min())) / float(cn_low_r.max()) if cn_low_r.size() > 3 else 0.0
	var cn_y_spread := (float(cn_low_y.max()) - float(cn_low_y.min())) / cn_h if cn_low_y.size() > 3 else 0.0
	_check("pine: lowest branches vary in length and droop, and the crown tapers to a narrow leader", cn_r_spread > 0.25 and cn_y_spread > 0.02 and cn_top_reach < 0.4 * cn_reach,
			"bottom-tier branch length spread %.0f %%, droop spread %.1f %% of height, reach above 80 %% height %.3f vs overall %.3f" % [100.0 * cn_r_spread, 100.0 * cn_y_spread, cn_top_reach, cn_reach])
	# 13g. scenery really uses it: same 369 instances (layout guard above covers positions), foliage shader/material unchanged, modest bounds for culling
	var cn_inst := 0
	var cn_mesh_ok := true
	var cn_mat_ok := true
	for ch in sc.get_children():
		if ch is MultiMeshInstance3D and (ch as MultiMeshInstance3D).visibility_range_end == 1400.0:
			var cmi := ch as MultiMeshInstance3D
			cn_inst += cmi.multimesh.instance_count
			cn_mesh_ok = cn_mesh_ok and cmi.multimesh.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX].size() == 252 and cmi.multimesh.mesh.get_aabb().size.y <= 1.0
			cn_mat_ok = cn_mat_ok and cmi.material_override is ShaderMaterial and (cmi.material_override as ShaderMaterial).shader.code.contains("uniform float sway") and cmi.multimesh.use_colors
	_check("pine: scenery still has 369 pines using the new mesh with the unchanged foliage shader, instance colours and sway", cn_inst == 369 and cn_mesh_ok and cn_mat_ok, "%d instances" % cn_inst)
	# ------------------------------------------------------------ 14. single paper target: retrieve, inspect holes, clear result (Session 8)
	_show_menu()
	cfg.mode = "precision"
	cfg.dist = 50
	cfg.ttype = "circle"
	cfg.gun = "rifle"
	cfg.dur = 0
	start_game()
	await _wait_state("play", 3000)
	await _fire_burst(4, target.root.global_position, 3)
	await _fire_burst(1, target.root.global_position + Vector3(6.0, 0.0, 0.0), 1)   # well off the paper
	await _wait_landed()
	var sg_fired := session.shots.size()
	var sg_hits := target.hits.size()
	_check("single target: some bullets hit the paper and one missed it", sg_hits >= 2 and sg_fired > sg_hits, "fired %d, on paper %d" % [sg_fired, sg_hits])
	session.time_left = 0.01
	await _wait_state("ceasefire", 600)
	retrieve_target()
	await _wait_state("inspect", 3000)
	_check("single target: target comes back along the rail to the bench", absf(retrieval.pos_m - retrieval.home) < 0.02 and session.state == "inspect")
	_check("single target: inspect states the result, shots fired and missed", hud.inspect_head.text.begins_with("ДҮН") and hud.inspect_sum.text.contains("Буудсан: %d" % sg_fired) and hud.inspect_miss.text == "Алдсан: %d" % (sg_fired - target.scoring_count()), hud.inspect_miss.text)
	return_target()
	await _wait_state("standby", 3000)
	show_results()
	_check("single target: results screen still shows after the paper went back out", session.state == "results" and absf(retrieval.pos_m - 50.0) < 0.02)
	inspect_again()
	_check("single target: INSPECT TARGET on the results screen calls the paper in (was a no-op)", session.state == "retrieve" and retrieval.moving)
	await _wait_state("inspect", 3000)
	_check("single target: ... and ends in inspection at the bench with every hole kept", session.state == "inspect" and retrieval.at_home() and target.hits.size() == sg_hits and target.hole_count_visible() == sg_hits)
	# ------------------------------------------------------------ 15. multi target: data and configuration only (Stage 1)
	_check("multi data: 'multi' mode exists, is a separate entry and is last in MODE_ORDER",
		Data.MODES.has("multi") and Data.MODE_ORDER.size() == 6 and Data.MODE_ORDER[5] == "multi")
	_check("multi data: existing mode order unchanged", Data.MODE_ORDER.slice(0, 5) == ["precision", "practice", "classic", "moving", "flying"])
	var mm_ok := true
	for k in Data.MODE_ORDER:
		mm_ok = mm_ok and Data.MODES.has(k) and Data.MODES[k].has_all(["name", "info", "paper", "timed", "grades"])
	_check("multi data: every MODE_ORDER entry has a complete MODES record, and MODES has no unlisted mode", mm_ok and Data.MODES.size() == Data.MODE_ORDER.size())
	_check("multi data: limits are count 1..7 and distance 25..300 m, defaults inside them",
		Data.MULTI_COUNT_MIN == 1 and Data.MULTI_COUNT_MAX == 7 and Data.MULTI_DIST_MIN == 25 and Data.MULTI_DIST_MAX == 300
		and Data.MULTI_COUNT_DEFAULT >= 1 and Data.MULTI_COUNT_DEFAULT <= 7 and Data.MULTI_DIST_DEFAULT >= 25 and Data.MULTI_DIST_DEFAULT <= 300)
	_check("multi data: single-target distance range (10..300) untouched", Data.DIST_MIN == 10 and Data.DIST_MAX == 300 and Data.DISTANCES == [25, 50, 100, 150, 200, 300])
	_check("multi cfg: new keys present with safe defaults", cfg.has("multi_count") and cfg.has("multi_dist")
		and int(cfg.multi_count) == Data.MULTI_COUNT_DEFAULT and int(cfg.multi_dist) == Data.MULTI_DIST_DEFAULT)
	var cnt_in: Array = [0, 1, 4, 7, 8, -3, 999, 3.4, 3.6, "5", " 6 ", "abc", "", null, NAN, INF, -INF, true, [], {}]
	var cnt_out: Array = [1, 1, 4, 7, 7, 1, 7, 3, 4, 5, 6, 3, 3, 3, 3, 3, 3, 3, 3, 3]
	var cnt_got: Array = []
	for v in cnt_in:
		cnt_got.append(Data.multi_count(v))
	_check("multi cfg: target count sanitised to 1..7 (ints, floats, strings, null, NaN, junk)", cnt_got == cnt_out, str(cnt_got))
	var dst_in: Array = [0, 24, 25, 26, 100, 300, 301, 5000, -50, 99.6, "150", "x", null, NAN, INF]
	var dst_out: Array = [25, 25, 25, 26, 100, 300, 300, 300, 25, 100, 150, 100, 100, 100, 100]
	var dst_got: Array = []
	for v in dst_in:
		dst_got.append(Data.multi_dist(v))
	_check("multi cfg: distance sanitised to 25..300 m", dst_got == dst_out, str(dst_got))
	var cfg_keep := cfg.duplicate()
	cfg.multi_count = 99
	cfg.multi_dist = 5
	cfg.mode = "multi"
	_sanitize_cfg()
	_check("multi cfg: _sanitize_cfg clamps both and keeps mode 'multi'", cfg.multi_count == 7 and cfg.multi_dist == 25 and cfg.mode == "multi")
	cfg.multi_count = "junk"
	cfg.multi_dist = null
	cfg.mode = "bogus"
	_sanitize_cfg()
	_check("multi cfg: junk values fall back to defaults, unknown mode still falls back to precision",
		cfg.multi_count == Data.MULTI_COUNT_DEFAULT and cfg.multi_dist == Data.MULTI_DIST_DEFAULT and cfg.mode == "precision")
	# compatibility: an old save (no multi keys) loads with defaults and every old value kept; a new save round-trips
	var old_cf := ConfigFile.new()
	for k in ["gun", "mode", "diff", "sens", "snd", "dist", "dur", "dur_custom", "ttype", "tsize", "wind", "aid", "speed", "gfx"]:
		old_cf.set_value("cfg", k, cfg_keep[k])
	old_cf.set_value("cfg", "dist", 175)
	old_cf.set_value("cfg", "mode", "practice")
	var loaded := cfg_keep.duplicate()
	for k in loaded.keys():
		loaded[k] = old_cf.get_value("cfg", k, loaded[k])
	cfg = loaded
	_sanitize_cfg()
	_check("multi cfg: old save without multi keys loads with defaults and keeps its own values",
		cfg.multi_count == Data.MULTI_COUNT_DEFAULT and cfg.multi_dist == Data.MULTI_DIST_DEFAULT and cfg.dist == 175 and cfg.mode == "practice")
	var new_cf := ConfigFile.new()
	new_cf.set_value("cfg", "mode", "multi")
	new_cf.set_value("cfg", "multi_count", 5)
	new_cf.set_value("cfg", "multi_dist", 250)
	cfg = cfg_keep.duplicate()
	for k in cfg.keys():
		cfg[k] = new_cf.get_value("cfg", k, cfg[k])
	_sanitize_cfg()
	_check("multi cfg: new save with mode multi / 5 targets / 250 m round-trips", cfg.mode == "multi" and cfg.multi_count == 5 and cfg.multi_dist == 250)
	cfg = cfg_keep
	_check("multi cfg: Multi uses the single paper flow for now (not offered on the menu)",
		Data.MODES["multi"].paper == true and Data.MODES["multi"].timed == true)
	_show_menu()
	# ------------------------------------------------------------ 16. mouse-only control and the two-choice menu
	var press := func(button: int, down := true) -> void:
		var ev := InputEventMouseButton.new()
		ev.button_index = button
		ev.pressed = down
		_unhandled_input(ev)
	hud.chips["place"][1].pressed.emit()
	_check("indoor: hall shown, countryside hidden, no wind, distance fits", cfg.place == "indoor" and indoor.visible
		and not env.scenery.visible and not station.visible and int(cfg.dist) in Data.INDOOR_DISTANCES and wind.forced_vec == Vector3.ZERO)
	_check("indoor: far wall is behind the farthest target", IndoorRange.FAR_Z < -float(Data.INDOOR_DISTANCES[-1]))
	_check("indoor: walls stop bullets, the lane does not", IndoorRange.blocks(Vector3(0, 1.5, -40)) and not IndoorRange.blocks(Vector3(0, 1.5, -25)))
	start_game()
	await _wait_state("play", 3000)
	_check("indoor: torso target hangs in the hall", target.type == "torso")
	_check("torso: centre 10, no side bulls, white paper misses", target.score_at(TargetManager.TORSO_CENTER * target.sheet.y, 0.0).score == 10.0
		and [-0.17, 0.17].all(func(x: float) -> bool: return target.score_at(Vector2(x, 0.286) * target.sheet.y, 0.0).score < 8.0) and not target.score_at(Vector2(0.27, 0.0), 0.0).scoring)
	await _fire_burst(3, target.root.global_position + Vector3(0, TargetManager.TORSO_CENTER.y * target.sheet.y, 0), 3)
	await _wait_landed()
	_check("torso: live shots score", session.hits >= 1, "hits %d, score %s" % [session.hits, str(session.score)])
	_show_menu()
	hud.chips["place"][0].pressed.emit()
	start_game()
	await _wait_state("play", 3000)
	_check("field: round target outdoors", target.type == "circle")
	_show_menu()
	_check("indoor: switching back restores the countryside", not indoor.visible and env.scenery.visible and station.visible and wind.forced_vec == Vector3.INF)
	_check("menu: only weapon, place, position and distance rows", hud.chips.keys().filter(func(k: String) -> bool: return not k.begins_with("gfx")) == ["gun", "place", "stance", "dist", "dist_indoor"]
			and hud.setup_root.find_children("*", "Slider", true, false).is_empty() and hud.setup_root.find_children("*", "CheckButton", true, false).is_empty())
	_check("menu: weapons and distances are the requested ones",
			hud.chips["gun"].map(func(b: Button) -> String: return b.text) == ["AKM", "GLOCK 19", "SVD DRAGUNOV"]
			and hud.chips["dist"].map(func(b: Button) -> String: return b.text) == ["25 м", "50 м", "100 м", "200 м"])
	for i in Data.GUN_ORDER.size():
		hud.chips["gun"][i].pressed.emit()
		var shown: Array = hud.chips["dist"].filter(func(b: Button) -> bool: return b.visible).map(func(b: Button) -> String: return b.text)
		_check("menu: %s offers only its own distances" % Data.GUN_ORDER[i], shown == [["25 м", "50 м", "100 м"], ["25 м", "50 м"], ["25 м", "50 м", "100 м", "200 м"]][i], str(shown))
	hud.chips["dist"][3].pressed.emit()
	hud.chips["gun"][1].pressed.emit()
	_check("menu: changing weapon drops a distance it does not offer", cfg.gun == "pistol" and cfg.dist == 50)
	cfg.mode = "flying"
	cfg.gun = "rifle"
	cfg.dist = 300
	cfg.snd = false
	_apply_menu_defaults()
	_check("menu: old saved choices are overridden", cfg.mode == "precision" and cfg.dist == 100 and cfg.snd)
	hud.chips["gun"][0].pressed.emit()
	hud.chips["dist"][0].pressed.emit()
	_check("menu: clicks set weapon and distance", cfg.gun == "rifle" and cfg.dist == 25)
	start_game()
	_check("fire mode: nothing to set, the AKM is automatic in practice", not single and not hud.chips.has("fire"))
	_show_menu()
	_check("mouse: captured only while aiming",
			["deploy", "count", "play"].all(func(x: String) -> bool: return mouse_mode_for(x) == Input.MOUSE_MODE_CAPTURED)
			and ["menu", "pause", "ceasefire", "retrieve", "inspect", "return", "standby", "results"].all(func(x: String) -> bool: return mouse_mode_for(x) == Input.MOUSE_MODE_VISIBLE))
	start_game()
	await _wait_state("play", 3000)
	press.call(MOUSE_BUTTON_LEFT)
	press.call(MOUSE_BUTTON_LEFT, false)
	_check("mouse: left button fires", session.shots.size() == 1)
	press.call(MOUSE_BUTTON_RIGHT)
	_check("mouse: right button aims", scoped)
	await _frames(120)
	_check("mouse: breath is held automatically, then runs out", breath_spent)
	press.call(MOUSE_BUTTON_RIGHT, false)
	press.call(MOUSE_BUTTON_WHEEL_DOWN)
	_check("mouse: wheel down reloads", reload_t > 0.0)
	press.call(MOUSE_BUTTON_MIDDLE)
	await _frames(2)
	_check("mouse: middle button opens the menu with a cease-fire button", session.state == "pause" and hud.btn["cease"].visible)
	hud.btn["cease"].pressed.emit()
	_check("mouse: cease fire from the menu", session.state == "ceasefire")
	await _wait_landed()
	await _frames(2)
	hud.btn["retrieve"].pressed.emit()
	await _wait_state("inspect", 3000)
	_check("mouse: retrieve button brings the target to inspection", session.state == "inspect")
	_show_menu()
	start_game()
	await _wait_state("play", 3000)
	reload_t = 1.0
	await _frames(3)
	var screen := get_viewport().get_visible_rect()
	_check("layout: ammo, weapon name and centre message are on screen", [hud.ammo_l, hud.gun_l, hud.msg_l].all(func(c: Control) -> bool: return screen.encloses(c.get_global_rect())),
			"%s %s %s" % [hud.ammo_l.get_global_rect(), hud.gun_l.get_global_rect(), hud.msg_l.get_global_rect()])
	cease_fire()
	await _frames(3)
	retrieve_target()
	await _wait_state("inspect", 3000)
	await _frames(5)
	_check("layout: inspection panel and buttons are on screen", screen.encloses(hud.inspect_panel.get_global_rect()) and screen.encloses(hud.action_box.get_global_rect()),
			"%s %s" % [hud.inspect_panel.get_global_rect(), hud.action_box.get_global_rect()])
	_show_menu()
	# ------------------------------------------------------------ 16b. shooting position
	_check("stance: menu offers standing, sitting, prone", hud.chips["stance"].map(func(b: Button) -> String: return b.text) == ["Зогсоо", "Суугаа", "Хэвтээ"])
	_apply_menu_defaults()
	for i in 3:
		var id: String = Data.STANCE_ORDER[i]
		hud.chips["stance"][i].pressed.emit()
		start_game()
		await _wait_state("play", 3000)
		await _frames(90)
		_check("stance %s: eye height and bench" % id, absf(cam.position.y - float(Data.STANCES[id].eye)) < 0.02 and station.bench_visible == (id != "prone"), "eye %.2f" % cam.position.y)
		_aim_at(target.root.global_position)
		scoped = true
		await _fire_burst(3, target.root.global_position)
		await _wait_landed()
		scoped = false
		_check("stance %s: shots reach the paper" % id, target.hits.size() > 0, "%d hits" % target.hits.size())
		_show_menu()
	await _frames(3)
	_check("stance: bench is back on the menu", station.bench_visible)
	cfg.stance = "junk"
	_sanitize_cfg()
	_check("stance: unknown saved value falls back to standing", cfg.stance == "stand")
	# ------------------------------------------------------------ 16c. menu pages
	hud.show_page("home")
	_check("menu pages: home has play, about, exit", ["play", "about", "exit"].map(func(k: String) -> String: return hud.btn[k].text) == ["ТОГЛОХ", "ТУХАЙ", "ГАРАХ"])
	for pid in ["play", "about"]:
		hud.btn[pid].pressed.emit()
		await _frames(12)
		_check("menu pages: %s opens alone (and fits the screen when rendered)" % pid, hud.pages.keys().filter(func(k: String) -> bool: return hud.pages[k].visible) == [pid]
				and (DisplayServer.get_name() == "headless" or get_viewport().get_visible_rect().encloses((hud.pages[pid].get_child(0) as Control).get_global_rect())), str((hud.pages[pid].get_child(0) as Control).get_global_rect()))
		hud.show_page("home")
	# ------------------------------------------------------------ 17. one random, unchanging wind per session
	_apply_menu_defaults()
	start_game()
	await _wait_state("play", 3000)
	var w0 := wind.vec
	await _fire_burst(3, target.root.global_position)
	await _frames(600)
	_check("wind: random 1-10 m/s, unchanged through shots and time", wind.vec == w0 and wind.speed >= 1.0 and wind.speed <= 10.0 and not wind.is_gusting(),
			"%.2f m/s" % wind.speed)
	_check("wind: every shot recorded the same wind", session.shots.size() == 3 and session.shots.all(func(r: Dictionary) -> bool: return r.wind_x == w0.x))
	start_game()
	_check("wind: a new session draws a new wind", wind.vec != w0)
	_show_menu()
	# ------------------------------------------------------------ 18. score only after the target is retrieved
	start_game()
	await _wait_state("play", 3000)
	await _fire_burst(3, target.root.global_position)
	await _wait_landed()
	await _frames(3)
	var hidden := func() -> bool:
		return hud.v_score.text == "--" and score_text() == "--" and not hud.monitor_panel.visible and hud.last_l.text == "" and hit_fx == 0.0
	_check("score: hidden while shooting", session.score > 0.0 and hidden.call())
	cease_fire()
	await _frames(3)
	_check("score: hidden at cease fire", hidden.call())
	retrieve_target()
	await _frames(1)
	_check("score: hidden while the paper travels in", session.state == "retrieve" and hidden.call())
	await _wait_state("inspect", 3000)
	await _frames(3)
	_check("score: shown once the paper is at the bench", hud.v_score.text == str(int(session.score)))
	_show_menu()
	# ------------------------------------------------------------ 19. overhead wire, no progress bars
	start_game()
	await _frames(2)
	_check("ui: no progress bar anywhere, no percentage on the station board",
			hud.root.find_children("*", "ProgressBar", true, false).is_empty() and not "%" in _station_status())
	var lowest := 99.0
	for n in retrieval.carrier.find_children("*", "MeshInstance3D", false, false):
		lowest = minf(lowest, (n as MeshInstance3D).global_position.y)
	_check("wire: trolley hangs from above, nothing rides on the ground", lowest >= TargetRetrievalSystem.MOUNT_Y - 0.01
			and TargetRetrievalSystem.WIRE_Y > TargetRetrievalSystem.MOUNT_Y + 1.0)
	_show_menu()
	# ------------------------------------------------------------ 20. no smoke, no group overlay
	var puffing := func() -> bool:
		return fx.dust_pool.any(func(p: CPUParticles3D) -> bool: return p.emitting) or fx.spark_pool.any(func(p: CPUParticles3D) -> bool: return p.emitting)
	await _frames(90)
	start_game()
	await _wait_state("play", 3000)
	var smoked := false
	await _fire_burst(3, target.root.global_position)
	smoked = puffing.call()
	await _fire_burst(2, Vector3(3, 0, -30))
	await _wait_landed()
	_check("smoke: no smoke puffs or sparks when shooting", not smoked and not puffing.call())
	cease_fire()
	await _frames(2)
	retrieve_target()
	await _wait_state("inspect", 3000)
	_check("overlay: inspection adds no group overlay or toggle", not target.has_method("show_analysis")
			and hud.inspect_panel.find_children("*", "CheckButton", true, false).is_empty())
	_show_menu()
	# ------------------------------------------------------------ 21. limited ammunition
	for id in Data.GUN_ORDER:
		var w: Dictionary = Data.GUNS[id]
		cfg.gun = id
		start_game()
		await _wait_state("play", 3000)
		var fired := 0
		var guard := 0
		while (ammo > 0 or reserve > 0) and guard < 400:
			guard += 1
			if ammo == 0:
				_reload()
				await _frames(int(w.reload * 30.0) + 3)
			cool = 0.0
			var before := ammo
			_shoot()
			fired += before - ammo
		cool = 0.0
		_shoot()
		_reload()
		_check("ammo: %s fires exactly %d rounds, then stays empty" % [w.name, w.total], fired == w.total and ammo == 0 and reserve == 0 and reload_t <= 0.0, "fired %d" % fired)
		_show_menu()
	# ------------------------------------------------------------ 22. ejected cases
	for id in Data.GUN_ORDER:
		cfg.gun = id
		start_game()
		await _wait_state("play", 3000)
		var clean := casings.count() == 0
		await _fire_burst(3, target.root.global_position)
		await _frames(90)
		var rest := casings.pool.slice(0, 3).all(func(c: Dictionary) -> bool: return not c.moving and c.node.global_position.y < 1.1)
		_check("casings: %s ejects one case per shot and they come to rest" % Data.GUNS[id].name, clean and casings.count() == 3 and rest, "%d cases" % casings.count())
		_show_menu()
	# ------------------------------------------------------------ 23. close-up of the target before shooting
	auto_send = false
	cfg.mode = "precision"
	cfg.dist = 100
	start_game()
	await _frames(90)
	_check("preview: target waits in front of the shooter", session.state == "preview" and retrieval.at_home() and cam.position.z < -0.5 and hud.btn["send"].visible and not session.can_shoot(), "cam z %.2f" % cam.position.z)
	hud.btn["send"].pressed.emit()
	await _wait_state("play", 3000)
	_check("preview: SEND TARGET moves it to the distance, then shooting starts", session.state == "play" and absf(retrieval.pos_m - 100.0) < 0.02)
	_show_menu()
	auto_send = true
	# ------------------------------------------------------------ 24. soil thrown up by ground hits
	start_game()
	await _wait_state("play", 3000)
	var dirty := func() -> int:
		return fx.dirt_pool.filter(func(p: CPUParticles3D) -> bool: return p.emitting).size()
	await _frames(90)
	await _fire_burst(1, target.root.global_position)
	await _wait_landed()
	_check("dirt: none for a hit on the paper", dirty.call() == 0)
	await _fire_burst(1, Vector3(2, 0, -20), 1)
	await _wait_landed()
	_check("dirt: a bullet into the ground throws up soil", dirty.call() == 1)
	_show_menu()
	# ------------------------------------------------------------ 25. match: everyone at once, one weapon
	var before: Dictionary = cfg.duplicate()
	DirAccess.remove_absolute(match_mgr.profile_path)
	match_mgr.stats = MatchManager.blank_stats()
	match_mgr.player_name = ""
	match_mgr.open()
	_check("profile: a player without a name is asked for one first", match_mgr.phase == "profile")
	match_mgr._profile_done("  Tester  ")
	match_mgr.player_name = ""
	match_mgr.load_profile()
	_check("profile: the name is saved and loaded, and saving stays on the page", match_mgr.player_name == "Tester" and match_mgr.phase == "profile")
	match_mgr._profile_back()
	_check("profile: back continues to the match setup", match_mgr.phase == "setup")
	for gid in ["pistol", "sniper"]:
		match_mgr.gun = gid
		match_mgr.opponents = 7
		match_mgr.dist = 25
		match_mgr.start_match()
		await _wait_state("play", 3000)
		_check("match %s: 5 rounds, no time limit, 8 shooters" % gid, ammo == 5 and reserve == 0 and not session.timed and cfg.gun == gid and match_mgr.standings().size() == 8)
		var names: Array = match_mgr.bots.map(func(b: Dictionary) -> String: return b.name)
		_check("match %s: opponents have different English names" % gid, names.all(func(n: String) -> bool:
			var part := n.split(" ")
			return part.size() == 2 and part[0] in MatchManager.FIRST_NAMES and part[1] in MatchManager.LAST_NAMES and names.count(n) == 1), str(names))
		_update_station()
		_check("match %s: no electronic board" % gid, not station._board.visible)
		var sum := 0.0
		for i in 200:
			match_mgr._make_bots()
			for b in match_mgr.bots:
				for p in b.shots:
					sum += p
		var mean := sum / (200.0 * 7 * 5)
		begin_loading()
		var loaded_ok := true
		for step in 3:
			cool = 0.0
			_shoot()
			loaded_ok = loaded_ok and ammo == 5 and load_step == step + 1
			_reload()
			for i in 90:
				if load_step == 0 or is_equal_approx(load_p, load_to):
					break
				await _frames(1)
		_check("match %s: no shot until the round, magazine and handle are done" % gid, loaded_ok and load_step == 0 and reload_t <= 0.0)
		_check("match %s: opponents are average shooters" % gid, mean > 6.8 and mean < 7.6, "%.2f per shot" % mean)
		match_mgr.clock = 12.0
		var partial: Array = match_mgr.standings().filter(func(e: Dictionary) -> bool: return not e.me)
		_check("match %s: opponents fire while the player does" % gid, partial.all(func(e: Dictionary) -> bool: return e.shots.size() >= 1 and e.shots.size() < 5))
		for k in (5 if gid == "pistol" else 2):
			cool = 0.0
			_aim_at(target.root.global_position)
			_shoot()
			await _frames(4)
		if gid == "sniper":
			# neither cease fire nor a long wait may end the match with rounds left
			cease_fire()
			session.update(120.0)
			_check("match: cannot finish with unfired rounds", session.state == "play" and ammo == 3 and match_mgr.phase == "shooting")
			for k in 3:
				cool = 0.0
				_aim_at(target.root.global_position)
				_shoot()
				await _frames(4)
		await _wait_state("inspect", 6000)
		await _frames(3)
		_check("match %s: player is scored" % gid, match_mgr.phase == "result")
		_check("match %s: the player fired exactly 5 rounds" % gid, session.shots.size() == 5)
		match_mgr.show_final()
		var order: Array = match_mgr.results
		_check("match %s: final table of 8, ranked" % gid, match_mgr.phase == "board" and order.size() == 8 and range(7).all(func(i: int) -> bool: return order[i].total >= order[i + 1].total)
			and order.all(func(e: Dictionary) -> bool: return e.shots.size() == 5))
	var medals: int = match_mgr.stats.gold + match_mgr.stats.silver + match_mgr.stats.bronze
	match_mgr.load_profile()
	_check("profile: both matches are recorded", match_mgr.stats.matches == 2 and match_mgr.stats.history.size() == 2 and match_mgr.stats.shots == 10
		and match_mgr.stats.match_best.has("pistol") and match_mgr.stats.match_best.has("sniper") and match_mgr.stats.gold + match_mgr.stats.silver + match_mgr.stats.bronze == medals, str(match_mgr.stats))
	match_mgr.close()
	_update_station()
	_check("match: the electronic board is back after a match", station._board.visible)
	_check("match: own menu choices restored", cfg.gun == before.gun and cfg.dist == before.dist and match_mgr.phase == "off" and hud.visible)
	cfg.gun = "pistol"
	cfg.dist = 25
	start_game()
	await _wait_state("play", 3000)
	await _fire_burst(3, target.root.global_position, 3)
	await _wait_landed()
	cease_fire()
	await _wait_state("inspect", 6000)
	await _frames(3)
	_check("profile: a training session is recorded", match_mgr.stats.train_sessions == 1 and match_mgr.stats.train_best.has("pistol_25") and match_mgr.stats.shots == 13, str(match_mgr.stats.train_best))
	match_mgr._record_training()
	_check("profile: the same session is not counted twice", match_mgr.stats.train_sessions == 1)
	match_mgr.open_profile()
	_check("profile: the page opens with the records", match_mgr.phase == "profile")
	match_mgr.close()
	cfg.gun = before.gun
	cfg.dist = before.dist
	# ------------------------------------------------------------ report
	var ms := Time.get_ticks_msec() - t0
	for l in st_log:
		print("SELFTEST ", l)
	print("SELFTEST %s  (%d failures, %.1f s)" % ["OK" if st_fail == 0 else "FAILED", st_fail, ms / 1000.0])
	get_tree().quit(1 if st_fail > 0 else 0)


## Screenshot scenarios: godot -- --shot=<menu|play|inspect|results|aim> --out=/path.png
func _demo_run() -> void:
	var out := "/home/claude/scratch/shot.png"
	var dist := int(cfg.dist)
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			out = a.substr(6)
		if a.begins_with("--dist="):
			dist = int(a.substr(7))
		if a.begins_with("--type="):
			cfg.ttype = a.substr(7)
		if a.begins_with("--page="):
			hud.show_page(a.substr(7))
		if a.begins_with("--stance="):
			cfg.stance = a.substr(9)
		if a.begins_with("--gun="):
			cfg.gun = a.substr(6)
		if a.begins_with("--wind="):
			cfg.wind = int(a.substr(7))
		if a.begins_with("--mode="):
			cfg.mode = a.substr(7)
	cfg.dist = dist
	cfg.snd = false
	auto_send = true
	retrieval.speed_scale = 30.0
	await _frames(6)
	if shot_name == "menu":
		hud.sync_setup()
		_on_setup_changed()
		await _frames(10)
	else:
		cfg.dur = 1
		start_game()
		await _wait_state("play", 3000)
		_set_gun(cfg.gun)
		if shot_name in ["inspect", "results"]:
			await _fire_burst(10, target.root.global_position, 3)
			await _wait_landed()
			cease_fire()
			await _wait_landed()
			retrieve_target()
			await _wait_state("inspect", 3000)
			await _frames(70)
			if shot_name == "results":
				session.finished = true
				show_results()
				await _frames(10)
		elif shot_name == "aim":
			scoped = true
			await _frames(40)
			_aim_at(target.root.global_position)
			await _fire_burst(3, target.root.global_position, 3)
			await _frames(20)
		else:
			await _fire_burst(3, target.root.global_position + Vector3(0.1, 0, 0), 3)
			await _frames(40)
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(out)
	get_tree().quit()
