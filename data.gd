class_name Data
extends RefCounted
## Game data. The weapon / field-mode tables come from the original web port;
## the outdoor-range additions (distances, durations, targets, wind, ballistics) are new.

# ------------------------------------------------------------------ weapons
## vel = muzzle velocity m/s, drag = quadratic drag coefficient (1/m), br = bullet radius (m, used for scoring).
const GUNS := {
	"rifle": {"name": "AKM", "info": "Автомат. 200 м хүртэл шулуун нисдэг.", "k": 1.2, "mag": 30, "total": 120, "cd": 0.11, "auto": true,
		"spread": 0.008, "ads": 0.0025, "rec": 0.009, "dmg": 31, "reload": 1.7, "reload_empty": 2.4, "zoom": 0.5, "scope": false,
		"tone": 1.0, "muzzle": -0.66, "sight": 0.0456, "pose": Vector3(0.19, -0.2, -0.57),
		"vel": 850.0, "drag": 0.0010, "br": 0.0028},
	"pistol": {"name": "GLOCK 19", "info": "Хөнгөн, хурдан. Сум удаан тул 100 м дотор тохиромжтой.", "k": 1.0, "mag": 15, "total": 32, "cd": 0.17, "auto": false,
		"spread": 0.006, "ads": 0.002, "rec": 0.012, "dmg": 26, "reload": 1.1, "zoom": 0.6, "scope": false,
		"tone": 1.5, "muzzle": -0.17, "sight": 0.0172, "pose": Vector3(0.13, -0.125, -0.62),
		"vel": 360.0, "drag": 0.0017, "br": 0.0045},
	"sniper": {"name": "SVD DRAGUNOV", "info": "Дурантай. 25–200 м.", "k": 0.65, "mag": 5, "total": 30, "cd": 1.0, "auto": false,
		"spread": 0.012, "ads": 0.0, "rec": 0.045, "dmg": 120, "reload": 2.2, "zoom": 0.2, "scope": true,
		"tone": 0.65, "muzzle": -1.14, "sight": 0.0683, "pose": Vector3(0.2, -0.2, -0.8),
		"vel": 850.0, "drag": 0.0006, "br": 0.0039},
}
const GUN_ORDER := ["rifle", "pistol", "sniper"]

# ------------------------------------------------------------------ shooting modes
## paper = uses the electric target carrier; timed = uses the session duration.
const MODES := {
	"precision": {"name": "Нарийвчлал", "info": "Сонгосон зайд цаасан байг хугацаатай буудна.", "paper": true, "timed": true, "grades": [0.9, 0.78, 0.6]},
	"practice": {"name": "Дасгал", "info": "Цаасан байн хязгааргүй дасгал. Хугацаагүй.", "paper": true, "timed": false, "grades": [0.9, 0.78, 0.6]},
	"classic": {"name": "Сонгодог", "info": "Талбайн бай санамсаргүй зайд гарч ирнэ. Зарим нь хөдөлнө.", "paper": false, "timed": true, "grades": [280, 180, 100]},
	"moving": {"name": "Хөдөлгөөнт", "info": "Төмөр замаар гулсах бай.", "paper": false, "timed": true, "grades": [260, 170, 90]},
	"flying": {"name": "Нисдэг", "info": "Шидэгчээс нисэх шавар таваг.", "paper": false, "timed": true, "grades": [400, 250, 120]},
	# Multi Target (Stage 1: data only). Until placement/scoring exist it is flagged paper so that, if selected, it
	# takes the proven single-paper-target flow instead of the field-target path.
	"multi": {"name": "Олон бай", "info": "Сонгосон зайд хэд хэдэн цаасан бай.", "paper": true, "timed": true, "grades": [0.9, 0.78, 0.6]},
}
const MODE_ORDER := ["precision", "practice", "classic", "moving", "flying", "multi"]

const DIFF := [
	{"name": "Хялбар", "size": 1.25, "speed": 0.7, "wind": 0.4, "info": "Том, удаан бай."},
	{"name": "Дунд", "size": 1.0, "speed": 1.0, "wind": 1.0, "info": "Энгийн горим."},
	{"name": "Хэцүү", "size": 0.78, "speed": 1.35, "wind": 1.5, "info": "Жижиг, хурдан бай."},
]

# ------------------------------------------------------------------ distance / duration
const DISTANCES := [25, 50, 100, 150, 200, 300]
## The only distances offered on the main menu, and the session settings that are no longer choosable there.
const MENU_DISTANCES := [25, 50, 100, 200]
## Countryside distances offered for each weapon (the hall offers INDOOR_DISTANCES to all of them).
const GUN_DISTANCES := {"rifle": [25, 50, 100], "pistol": [25, 50], "sniper": [25, 50, 100, 200]}
const INDOOR_DISTANCES := [10, 25]
const PLACES := ["field", "indoor"]
const PLACE_NAMES := ["ХЭЭР ТАЛБАЙ", "ДОТОР ЗААЛ"]


static func distances(place: String, gun: String) -> Array:
	return INDOOR_DISTANCES if place == "indoor" else GUN_DISTANCES[gun]

## Shooting positions, chosen on the menu. eye = eye height (m), sway = aim wander, rec = recoil (multipliers of standing).
const STANCE_ORDER := ["stand", "sit", "prone"]
const STANCES := {
	"stand": {"name": "Зогсоо", "eye": 1.7, "sway": 1.0, "rec": 1.0},
	"sit": {"name": "Суугаа", "eye": 1.25, "sway": 0.6, "rec": 0.8},
	"prone": {"name": "Хэвтээ", "eye": 0.5, "sway": 0.3, "rec": 0.6},
}
const MENU_FIXED := {"mode": "precision", "dur": 1, "ttype": "circle", "tsize": 0, "wind": 4, "speed": 1,
	"aid": true, "snd": true, "sens": 1.0}
const DIST_MIN := 10
const DIST_MAX := 300
const DIST_STEP := 5
## Paper modes shoot at up to 300 m, so the original (<=100 m) spread is scaled down.
const PAPER_SPREAD := 0.2
## Multi Target mode: how many targets (1-7) and the distance setting (25-300 m, same 5 m step as DIST_STEP).
const MULTI_COUNT_MIN := 1
const MULTI_COUNT_MAX := 7
const MULTI_COUNT_DEFAULT := 3
const MULTI_DIST_MIN := 25
const MULTI_DIST_MAX := 300
const MULTI_DIST_DEFAULT := 100
const HOME_DIST := 3.2   # carrier parking distance in front of the shooter (m)

const DURATIONS := [
	{"label": "30 с", "s": 30},
	{"label": "1 мин", "s": 60},
	{"label": "3 мин", "s": 180},
	{"label": "5 мин", "s": 300},
	{"label": "10 мин", "s": 600},
]
const DUR_MIN := 10
const DUR_MAX := 1800

# ------------------------------------------------------------------ targets
const TARGET_TYPES := {
	"circle": {"name": "Стандарт", "info": "Арван цагирагт бай, бүхэл оноо.", "max": 10.0},
	"competition": {"name": "Тэмцээн", "info": "Хар төвтэй, 10.9 хүртэл бутархай оноо.", "max": 10.9},
	"silhouette": {"name": "Дүрс", "info": "Их биеийн бүс: A = 5, C = 3, D = 1.", "max": 5.0},
	"torso": {"name": "Цээжин", "info": "Дотор заалны бай: улаан төв 10, гадагшаа 5 хүртэл.", "max": 10.0},
}
const TARGET_ORDER := ["circle", "competition", "silhouette"]
## size = diameter of the outer scoring ring in metres (silhouette: nominal width scale). 0 = automatic for distance.
const TARGET_SIZES := [
	{"name": "Авто", "m": 0.0},
	{"name": "30 см", "m": 0.30},
	{"name": "50 см", "m": 0.50},
	{"name": "80 см", "m": 0.80},
	{"name": "120 см", "m": 1.20},
]

# ------------------------------------------------------------------ wind
## Illustrative gameplay ranges (m/s). gust = how strong gusts are relative to the band, veer = direction wobble (rad).
const WIND_LEVELS := [
	{"id": "calm", "name": "Намуун", "min": 0.0, "max": 2.0, "gust": 0.5, "veer": 0.35},
	{"id": "light", "name": "Сул", "min": 2.0, "max": 4.0, "gust": 0.7, "veer": 0.5},
	{"id": "moderate", "name": "Дунд зэрэг", "min": 4.0, "max": 7.0, "gust": 0.8, "veer": 0.65},
	{"id": "strong", "name": "Хүчтэй", "min": 7.0, "max": 10.0, "gust": 0.9, "veer": 0.8},
	{"id": "random", "name": "Санамсаргүй", "min": 0.0, "max": 10.0, "gust": 0.8, "veer": 0.6},
]

const TRAVEL_SPEEDS := [
	{"name": "Удаан", "v": 10.0},
	{"name": "Дунд", "v": 22.0},
	{"name": "Хурдан", "v": 45.0},
]

# ------------------------------------------------------------------ field modes (Classic / Moving / Flying)
## Classic: near band [min, max] for the first 3 targets, far band for the rest.
const BAND := {"pistol": [7, 12, 12, 22], "rifle": [14, 24, 24, 48], "sniper": [35, 55, 55, 100]}
const LANES_Z := {"pistol": [7, 9.5, 12, 15, 19], "rifle": [14, 20, 28, 36, 48], "sniper": [36, 48, 62, 78, 96]}
const LANES_Y := [1.35, 2.3, 1.5, 2.7, 1.9]
const TRAP_Z := {"pistol": -15.0, "rifle": -26.0, "sniper": -42.0}
## Distance the weapon is zeroed at in the field modes.
const ZERO_FIELD := {"pistol": 15.0, "rifle": 35.0, "sniper": 70.0}


## Coerce any saved value (int, float, numeric string, null, NaN, junk) to an int in [lo, hi]; `fallback` if unusable.
static func clean_int(v: Variant, lo: int, hi: int, fallback: int) -> int:
	var f := NAN
	match typeof(v):
		TYPE_INT:
			f = float(v)
		TYPE_FLOAT:
			f = v
		TYPE_STRING, TYPE_STRING_NAME:
			if String(v).strip_edges().is_valid_float():
				f = String(v).strip_edges().to_float()
	if is_nan(f) or is_inf(f):
		return clampi(fallback, lo, hi)
	return clampi(int(round(f)), lo, hi)


static func multi_count(v: Variant) -> int:
	return clean_int(v, MULTI_COUNT_MIN, MULTI_COUNT_MAX, MULTI_COUNT_DEFAULT)


static func multi_dist(v: Variant) -> int:
	return clean_int(v, MULTI_DIST_MIN, MULTI_DIST_MAX, MULTI_DIST_DEFAULT)


static func base_r(z: float) -> float:
	return maxf(0.42, 0.5 + (-z - 10.0) * 0.011)


## Physical size (outer ring diameter, m) for a target at `dist` metres.
static func auto_target_size(dist: float) -> float:
	return clampf(0.30 + dist * 0.0042, 0.40, 1.50)


static func fmt_time(s: float) -> String:
	var t := int(ceil(maxf(0.0, s)))
	return "%d:%02d" % [t / 60, t % 60]
