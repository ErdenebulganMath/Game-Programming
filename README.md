# Range Master — Countryside Range (Godot 4.3+)

A first-person outdoor shooting-range simulator. Everything (terrain, grass, trees, buildings, targets, sounds) is generated
in code, so there are no external audio assets. The images are `assets/svd_dragunov.png` and `assets/glock19.png` (photo textures of those view-models). The AKM with the shooter's arms is an imported animated model in `assets/akm_rig/` (played by `scripts/akm_rig.gd`).

## Open
1. Install Godot 4.3 or newer (https://godotengine.org).
2. Project Manager → Import → select `project.godot`, then press F5. The renderer is Forward+ (switch to Compatibility for old GPUs).

## Playing
The **main menu** is ТОГЛОХ / ТОХИРГОО / ТУХАЙ / ГАРАХ. ТОГЛОХ opens the setup page with only a few choices, then START: weapon (AKM, GLOCK 19, SVD DRAGUNOV), for the AKM the fire mode (AUTO / SINGLE, remembered), shooting position (standing / sitting / prone) and distance (AKM 25 / 50 / 100 m, Glock 19 25 / 50 m, SVD 25 / 50 / 100 / 200 m).
Every session is a 1-minute paper-target session with one random wind (1-10 m/s, any direction) that does not change until the next session. The whole game is playable with the mouse.

| Mode | What it is |
|---|---|
| Precision | Timed paper-target session at the selected distance |
| Practice | Same, but unlimited time; fresh paper can be hung during inspection |
| Classic / Moving / Flying | The original pop-up, moving and clay-disc games, now with wind and the new ballistics |

Paper-session flow: carrier drives the target out to the chosen distance → countdown → shoot (holes persist) →
timer expires or E / CEASE → **RETRIEVE TARGET** → the carrier brings the paper back to the bench → inspect (zoom, pan,
per-shot scores, clickable shot list) → **RETURN TARGET** sends it out again (Practice continues, timed sessions go to results) → results screen.

| Mouse | Action |
|---|---|
| Move / left button | Aim / fire |
| Right button (hold) | Sights or scope; breath is held automatically |
| Wheel down / wheel up | Reload / auto-single (AKM) |
| Middle button | Menu: resume, cease fire, restart, main menu, graphics |
| Wheel / move while inspecting | Zoom / pan |

No score or shot feedback is shown while shooting: the score appears after the cable carrier has brought the paper back.
Retrieve, return, results and shot selection are on-screen buttons. Keyboard shortcuts (R, B, E, arrows, Esc) still work.

## Systems (`scripts/`)
| File | Role |
|---|---|
| `main.gd` | Orchestrator: weapon, camera, input, session flow, self-test |
| `environment_manager.gd`, `terrain.gd`, `scenery.gd`, `shaders.gd`, `mesh_kit.gd` | Procedural countryside: heightfield terrain, roads, grass/bush/tree MultiMeshes, fences, huts, sky and fog |
| `shooting_station.gd` | Bench, rest, ammo area, wind dial, info board, control panel |
| `target_manager.gd` | Paper targets (standard, competition, silhouette), scoring, bullet holes, group analysis |
| `target_retrieval_system.gd` | Overhead running wires, gantries, motor and pulley trolley; Tween-driven travel |
| `wind_manager.gd` | Natural wind: mean-reverting speed, gusts, direction drift and veers |
| `shooting_manager.gd`, `ballistics.gd` | Pooled projectiles with drag and wind applied in flight; zeroing solver |
| `session_manager.gd`, `results_manager.gd`, `hud_manager.gd`, `hud_overlay.gd` | Session state machine, results, UI |
| `field_targets.gd` | Original Classic / Moving / Flying logic |
| `audio_bank.gd` | Procedural audio incl. motor, wind, clicks |
| `graphics_quality.gd` | Low / Medium / High presets (AA, 3D scale, SSAO, glow, shadows, grass density/range LOD, small-prop shadow distance); High = original look. Setup screen and pause menu |
| `data.gd` | Weapons, modes, distances, durations, wind levels, target types |

## Tests
`godot --headless --path . -- --selftest` runs the automated checks (ballistics, wind, scoring, distances, timers, retrieve/return,
hole persistence, results, all field modes, graphics presets, grass LOD, shadow distance, shader/animation checks, steppe palette/atmosphere checks). Screenshot helper: `godot --path . -- --shot=menu|play|aim|inspect|results --out=file.png`.

## Dev tools
`tools/` holds render/benchmark helpers that work without a GPU (Xvfb + software Vulkan); see HANDOFF.md, "Rendering and benchmarking without a GPU". They are not used by the game.
