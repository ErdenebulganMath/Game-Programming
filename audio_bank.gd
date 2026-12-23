class_name AudioBank
extends RefCounted
## Procedural sound effects. Nothing is loaded from disk: every sound is synthesised
## into an AudioStreamWAV when the game starts (about the same layers as the web version).

const SR := 22050
var streams := {}
var rng := RandomNumberGenerator.new()


func build() -> void:
	rng.seed = 7
	streams["shot_rifle"] = [
		_shot(1.4, 0.006, 0.05, 6000.0, 350.0, 135.0, 38.0, 0.07, 0.30, 0.16, 0.30),
		_shot(1.4, 0.007, 0.055, 5600.0, 330.0, 128.0, 36.0, 0.075, 0.32, 0.16, 0.30)]
	streams["shot_pistol"] = [
		_shot(1.0, 0.004, 0.03, 5200.0, 600.0, 230.0, 70.0, 0.045, 0.20, 0.14, 0.22),
		_shot(1.0, 0.005, 0.032, 4900.0, 560.0, 215.0, 66.0, 0.05, 0.22, 0.14, 0.22)]
	streams["shot_sniper"] = [
		_shot(2.6, 0.010, 0.12, 5200.0, 160.0, 95.0, 26.0, 0.18, 0.70, 0.22, 0.45),
		_shot(2.6, 0.011, 0.13, 4900.0, 150.0, 90.0, 25.0, 0.19, 0.75, 0.22, 0.45)]
	streams["ding"] = [_ding(0), _ding(5), _ding(10)]
	streams["wood"] = [_gen(0.16, _wood)]
	streams["shatter"] = [_gen(0.4, _shatter)]
	streams["throw"] = [_gen(0.3, _throw)]
	streams["empty"] = [_gen(0.08, _empty)]
	_build_reloads()
	streams["cycle"] = [_gen(0.9, _cycle)]
	streams["beep_lo"] = [_gen(0.18, _beep.bind(620.0, 0.13))]
	streams["beep_hi"] = [_gen(0.4, _beep.bind(1046.0, 0.35))]
	# outdoor range additions
	streams["motor"] = [_loop(_motor_loop())]
	streams["wind"] = [_loop(_wind_loop())]
	streams["click"] = [_gen(0.09, _button)]
	streams["thunk"] = [_gen(0.4, _thunk)]
	streams["chirp"] = [_gen(0.34, _chirp.bind(3300.0)), _gen(0.3, _chirp.bind(2600.0)), _gen(0.4, _chirp.bind(4000.0))]


func pick(id: String) -> AudioStreamWAV:
	var list: Array = streams[id]
	return list[rng.randi() % list.size()]


func _to_stream(f: PackedFloat32Array) -> AudioStreamWAV:
	var bytes := PackedByteArray()
	bytes.resize(f.size() * 2)
	for i in f.size():
		bytes.encode_s16(i * 2, int(clampf(tanh(f[i] * 0.9), -1.0, 1.0) * 32767.0))
	var s := AudioStreamWAV.new()
	s.format = AudioStreamWAV.FORMAT_16_BITS
	s.mix_rate = SR
	s.stereo = false
	s.data = bytes
	return s


func _gen(dur: float, fn: Callable) -> AudioStreamWAV:
	var n := int(SR * dur)
	var f := PackedFloat32Array()
	f.resize(n)
	for i in n:
		f[i] = fn.call(float(i) / SR)
	return _to_stream(f)


## One gunshot: supersonic crack + muzzle blast + body thump + room tail + two slap-back echoes.
func _shot(length: float, crack_tau: float, blast_tau: float, fc0: float, fc1: float, f0: float, f1: float,
		thump_tau: float, tail_tau: float, tail_amp: float, echo_gain: float) -> AudioStreamWAV:
	var n := int(SR * length)
	var f := PackedFloat32Array()
	f.resize(n)
	var lp1 := 0.0
	var lp2 := 0.0
	var lp3 := 0.0
	var ph := 0.0
	for i in n:
		var t := float(i) / SR
		var x := rng.randf_range(-1.0, 1.0)
		lp1 += (x - lp1) * 0.35
		var crack := (x - lp1) * exp(-t / crack_tau) * 1.1
		var fc := lerpf(fc0, fc1, clampf(t / (blast_tau * 3.0), 0.0, 1.0))
		lp2 += (x - lp2) * (1.0 - exp(-TAU * fc / SR))
		var blast := lp2 * exp(-t / blast_tau) * 1.6
		var fr := f0 * pow(f1 / f0, clampf(t / (thump_tau * 2.5), 0.0, 1.0))
		ph += TAU * fr / SR
		var thump := sin(ph) * exp(-t / thump_tau) * 1.1
		lp3 += (x - lp3) * 0.06
		var tail := lp3 * exp(-t / tail_tau) * tail_amp * 3.0
		f[i] = crack + blast + thump + tail
	var dry := f.duplicate()
	var soft := 0.0
	for tap in [[0.34, echo_gain], [0.68, echo_gain * 0.35]]:
		var d := int(SR * float(tap[0]))
		var g := float(tap[1])
		soft = 0.0
		for i in range(d, n):
			soft += (dry[i - d] - soft) * 0.15
			f[i] += soft * g
	return _to_stream(f)


func _ding(s: int) -> AudioStreamWAV:
	var base := 720.0 + s * 70.0
	return _gen(0.55, func(t: float) -> float:
		var env := exp(-t / 0.12)
		return (sin(TAU * base * t) * 0.35 + sin(TAU * base * 2.76 * t) * 0.12 * exp(-t / 0.05)
			+ sin(TAU * base * 5.4 * t) * 0.04 * exp(-t / 0.02)) * env * minf(1.0, t * 800.0))


func _wood(t: float) -> float:
	var n := rng.randf_range(-1.0, 1.0)
	return n * exp(-t / 0.025) * 0.5 + sin(TAU * lerpf(180.0, 90.0, minf(1.0, t / 0.07)) * t) * exp(-t / 0.03) * 0.3


func _shatter(t: float) -> float:
	return (rng.randf_range(-1.0, 1.0) * exp(-t / 0.07) * 0.5 + sin(TAU * 1900.0 * t) * exp(-t / 0.03) * 0.15) * minf(1.0, t * 400.0)


func _throw(t: float) -> float:
	return rng.randf_range(-1.0, 1.0) * sin(PI * minf(1.0, t / 0.25)) * 0.12 + sin(TAU * 190.0 * t) * exp(-t / 0.06) * 0.05


func _empty(t: float) -> float:
	return sin(TAU * 900.0 * t) * exp(-t / 0.02) * 0.2 + rng.randf_range(-1.0, 1.0) * exp(-t / 0.006) * 0.15


func _click(t: float, at: float, f: float, vol: float) -> float:
	var u := t - at
	if u < 0.0 or u > 0.12:
		return 0.0
	return (rng.randf_range(-1.0, 1.0) * 0.6 + sin(TAU * f * u) * 0.4) * exp(-u / 0.012) * vol


# ---------------------------------------------------------------- reloading
# Recordings of real firearms (assets/audio/CREDITS.md), one clip per weapon and reload kind, already timed to the
# reload: the only sounds here that are not synthesised.

func _build_reloads() -> void:
	streams["load_round"] = [load("res://assets/audio/load_round.wav")]
	for id in Data.GUNS:
		for part in ["mag", "rack"]:
			streams["load_%s_%s" % [part, id]] = [load("res://assets/audio/load_%s_%s.wav" % [part, id])]
	for id in Data.GUNS:
		for suffix in ["", "_empty"]:
			streams["reload_" + id + suffix] = [load("res://assets/audio/reload_%s%s.wav" % [id, suffix])]


func _cycle(t: float) -> float:
	return _click(t, 0.12, 1200.0, 0.3) + _click(t, 0.42, 900.0, 0.35)


func _beep(t: float, freq: float, dur: float) -> float:
	var sq := 1.0 if sin(TAU * freq * t) > 0.0 else -1.0
	return sq * 0.12 * exp(-t / (dur * 0.5))


# ---------------------------------------------------------------- outdoor range sounds

func _loop(st: AudioStreamWAV) -> AudioStreamWAV:
	st.loop_mode = AudioStreamWAV.LOOP_FORWARD
	st.loop_begin = 0
	st.loop_end = st.data.size() / 2
	return st


## Electric motor hum with a gear whine. All partials are whole Hz over 2 s, so the loop is seamless.
func _motor_loop() -> AudioStreamWAV:
	var n := SR * 2
	var f := PackedFloat32Array()
	f.resize(n)
	for i in n:
		var t := float(i) / SR
		var am := 0.78 + 0.22 * sin(TAU * 24.0 * t)
		var v := sin(TAU * 60.0 * t) * 0.20 + sin(TAU * 120.0 * t) * 0.15 + sin(TAU * 180.0 * t) * 0.07
		v += sin(TAU * 840.0 * t) * 0.03 * am + sin(TAU * 1260.0 * t + sin(TAU * 12.0 * t)) * 0.02
		v += sin(TAU * 31.0 * t) * sin(TAU * 977.0 * t) * 0.03
		f[i] = v * am
	return _to_stream(f)


## Filtered noise with a slow gust modulation; cross-faded so it loops without a click.
func _wind_loop() -> AudioStreamWAV:
	var n := SR * 3
	var fade := int(SR * 0.3)
	var raw := PackedFloat32Array()
	raw.resize(n + fade)
	var lp := 0.0
	var lp2 := 0.0
	for i in n + fade:
		var x := rng.randf_range(-1.0, 1.0)
		lp += (x - lp) * 0.05
		lp2 += (lp - lp2) * 0.15
		raw[i] = lp2 * 4.0
	var f := PackedFloat32Array()
	f.resize(n)
	for i in n:
		var v := raw[i]
		if i < fade:
			var w := float(i) / fade
			v = raw[i] * w + raw[n + i] * (1.0 - w)
		var t := float(i) / SR
		f[i] = v * (0.65 + 0.35 * sin(TAU * t / 3.0 + 0.7))
	return _to_stream(f)


func _button(t: float) -> float:
	return (rng.randf_range(-1.0, 1.0) * exp(-t / 0.004) * 0.5 + sin(TAU * 1500.0 * t) * exp(-t / 0.012) * 0.3)


func _thunk(t: float) -> float:
	return sin(TAU * 70.0 * t) * exp(-t / 0.09) * 0.7 + rng.randf_range(-1.0, 1.0) * exp(-t / 0.015) * 0.35 + sin(TAU * 310.0 * t) * exp(-t / 0.04) * 0.2


func _chirp(t: float, f0: float) -> float:
	var env := exp(-pow((t - 0.07) / 0.045, 2.0)) + 0.75 * exp(-pow((t - 0.19) / 0.05, 2.0))
	return sin(TAU * f0 * t + 5.0 * sin(TAU * 16.0 * t)) * env * 0.16
