// The simulator's own numbers: how the simulated world turns a vehicle's game data into motion and
// how the simplified engagement resolves. Vehicles themselves come from the game's files (the
// scenario's vehicle data, scripts/build-sim-data.ts); the AI's tuning stays in
// apps/server/tuning/ground-ai.jsonc. Values are first guesses, to be calibrated against game
// traces (plan 3.1).
options indenting = 2
module sim_tuning shared public

// Frame step and battle length when the scenario does not set one.
let SIM_DT = 1.0 / 30.0
let SIM_TIME_LIMIT_SEC = 900.0

// Vehicle model: acceleration per horsepower and tonne, within limits; braking and rolling.
let SIM_ACCEL_PER_HP_T = 0.065
let SIM_ACCEL_MIN = 0.5
let SIM_ACCEL_MAX = 4.0
let SIM_BRAKE_DECEL = 6.0
let SIM_COAST_DECEL = 0.8
let SIM_LAT_ACCEL = 3.5
// Tracked vehicles without a neutral gear turn on the spot slower (one track braked).
let SIM_TRACK_BRAKED_TURN = 0.6
// Wheeled vehicles cannot turn standing; the tightest turn at walking speed.
let SIM_WHEEL_MIN_RADIUS_M = 7.0
// Barrel length from the calibre, within limits.
let SIM_BARREL_PER_CALIBER = 45.0
let SIM_BARREL_MIN_M = 2.0
let SIM_BARREL_MAX_M = 7.0
// A unit counts as shooting this long after its last shot.
let SIM_SHOOTING_SEC = 1.0

// Engagement: chance that a hit destroys a target of each class (WTO_ROLE_* order: medium, light,
// heavy, tank destroyer, SPAA), scaled by the shell's penetration against SIM_PEN_REF_MM (within
// SIM_PEN_MUL_MIN..MAX) and for automatic guns by SIM_AUTOCANNON_KILL_MUL per round.
let SIM_CLS_KILL_PROB = fixed_array<float>(0.35, 0.6, 0.2, 0.4, 0.7)
let SIM_PEN_REF_MM = 150.0
let SIM_PEN_MUL_MIN = 0.1
let SIM_PEN_MUL_MAX = 1.5
let SIM_AUTOCANNON_KILL_MUL = 0.15

// Capture: progress per second while one team alone is in the zone. The game does not capture
// faster with more vehicles inside (user, 2026-12-06). The rate itself is still a guess.
let SIM_CAP_RATE_PER_SEC = 4.0

// Scraping a hard object: share of the speed kept while the hull slides along it, and how far each
// step nudges the hull off the struck surface (sim_drive scrape).
let SIM_SCRAPE_SPEED_KEEP = 0.7
let SIM_SCRAPE_PUSH_M = 0.02

// Spawn: vehicles of a team are lined up around its spawn points this far apart.
let SIM_SPAWN_SPACING_M = 12.0
