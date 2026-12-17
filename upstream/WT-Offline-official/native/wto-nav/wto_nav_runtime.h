/*
 * In-game navigation engine: one baked `.wtonav` pack (tools/navgen) held for the battle in
 * progress, queried through upstream Detour. The C side (wto-net local_mp_nav.c) owns the
 * daScript request protocol; this interface only knows packs, levels, paths and mesh queries.
 *
 * Every function is safe to call from any thread; queries are serialized internally.
 */
#pragma once

#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

#define WTO_NAV_RT_AREA_COUNT 12   /* WtoPolyArea values 0..11 */
#define WTO_NAV_RT_FILTER_COUNT 2  /* 0 tracked, 1 wheeled */
#define WTO_NAV_RT_PATH_SLOTS 160  /* Independent path searches the script may keep in flight */
#define WTO_NAV_RT_MAX_CORNERS 96  /* Straight-path corners returned per path */
#define WTO_NAV_RT_MAX_DYNAMIC 128 /* Live dynamic cost circles (wrecks, jams, rubble, team danger zones) */
#define WTO_NAV_RT_TRAFFIC_GROUPS 2 /* Teams whose planned paths count as traffic for each other */

/* Battle-wide search behaviour, set before the pack loads. */
typedef struct WtoNavTuning {
    float trafficCostPerPath;     /* Cost added per path of the same group through a polygon; 0 = off */
    float trafficCostMaxMul;      /* Highest traffic multiplier */
    float trafficHoldSec;         /* A finished path counts as traffic this long (script seconds) */
    float cornerOffsetM;          /* Path corners are moved this far away from the edge they turn around */
    float battleBoundaryStepM;    /* Maximum distance between live boundary samples along a path */
} WtoNavTuning;

/* Detour traversal costs for one vehicle class, indexed by WtoPolyArea. */
typedef struct WtoNavCosts {
    float area[WTO_NAV_RT_AREA_COUNT];
    float chokepointMul;          /* Multiplies the area cost on WTO_FLAG_CHOKEPOINT polygons */
} WtoNavCosts;

typedef enum WtoNavLoadResult {
    WTO_NAV_LOAD_OK = 0,
    WTO_NAV_LOAD_MISSING,         /* No pack file for the level */
    WTO_NAV_LOAD_UNREADABLE,      /* The file exists but cannot be read */
    WTO_NAV_LOAD_CORRUPT,         /* Bad header, offsets or Detour tile data */
} WtoNavLoadResult;

typedef struct WtoNavLoadInfo {
    WtoNavLoadResult result;
    int fingerprintKnown;         /* 1 when the level file's eVER SHA-1 was read */
    int fingerprintMatch;         /* 1 when it equals the pack's; meaningful only when known */
    int prefetched;               /* 1 when the pack was read in the background beforehand */
    uint8_t packSha1[20];
    uint8_t levelSha1[20];
    uint32_t tiers;
    uint32_t covers;
    uint32_t polys[3];
    double readMs;                /* Time spent reading and parsing, wherever it happened */
    double waitMs;                /* Time the caller of wto_nav_load was held up */
    char detail[96];              /* Why loading failed, for the log */
} WtoNavLoadInfo;

typedef enum WtoNavPathStatus {
    WTO_NAV_PATH_FULL = 0,
    WTO_NAV_PATH_PARTIAL,         /* Ends at the reachable polygon closest to the goal */
    WTO_NAV_PATH_NO_START,        /* Start not within the snap radius of the mesh */
    WTO_NAV_PATH_NO_GOAL,         /* Goal not within the goal snap radius of the mesh */
    WTO_NAV_PATH_FAILED,          /* No pack loaded, bad tier or Detour failure */
    WTO_NAV_PATH_PENDING,         /* Queued or being searched; ask again after the next pump */
    WTO_NAV_PATH_STALE,           /* The slot holds another (newer) request, or none */
} WtoNavPathStatus;

typedef struct WtoNavPathRequest {
    uint32_t tier;                /* 0 narrow, 1 standard, 2 wide */
    uint32_t filter;              /* 0 tracked, 1 wheeled */
    float snapM;                  /* Start (and first goal) snap radius */
    float goalSnapM;              /* Wider horizontal goal snap when the goal misses snapM */
    uint32_t group;               /* 1..WTO_NAV_RT_TRAFFIC_GROUPS: avoids and adds to that group's traffic; 0 none */
    float start[3];
    float goal[3];
    uint32_t army;                /* 1 or 2 for the live battle area, 0 for unbounded queries */
} WtoNavPathRequest;

typedef struct WtoNavPathResult {
    WtoNavPathStatus status;
    int count;                    /* Corners written, the first being the snapped start */
    int truncated;                /* 1 when the path has more corners than were returned */
    int goalMoved;                /* 1 when the goal was snapped with goalSnapM */
    float lengthM;                /* Length of the returned corners */
} WtoNavPathResult;

/* What the mesh says about one point of the tier's mesh. */
typedef struct WtoNavProbe {
    int onMesh;                   /* 1 when a polygon lies within the snap radius */
    float nearest[3];             /* Closest point on that polygon */
    float offsetM;                /* Horizontal distance from the asked point to `nearest` */
    float wallDistM;              /* Distance to the mesh edge, capped at the search radius */
    uint32_t area;                /* WtoPolyArea of the polygon */
    uint32_t flags;               /* WtoPolyFlag bits of the polygon */
} WtoNavProbe;

typedef struct WtoNavStats {
    int loaded;
    uint32_t queries;             /* Finished path searches */
    uint32_t failures;            /* Of which not FULL */
    double totalMicros;           /* Search time of finished paths, summed over their frames */
    double maxMicros;             /* Longest search time of a single path */
    uint32_t maxFrames;           /* Most pump frames a single path took */
    double pumpMaxMicros;         /* Longest single pump */
    uint32_t pending;             /* Paths waiting or being searched now */
    uint32_t dynamic;             /* Live dynamic cost circles */
    uint32_t meshQueries;         /* Probe, raycast and nearest calls */
    uint32_t trafficPaths;        /* Finished paths counting as traffic now */
    uint32_t cornersMoved;        /* Path corners moved away from the edge they turn around */
} WtoNavStats;

/* Reads the eVER SHA-1 of a Dagor level file (levels/<name>.bin) without loading the level. */
int wto_nav_read_level_fingerprint(const wchar_t *level_path, uint8_t sha1[20]);

/*
 * Starts reading `pack_path` (and the fingerprint of `level_path`) on a background thread so a
 * later wto_nav_load of the same pack only takes the result. Nothing happens when that pack is
 * already being read or waiting; a different one replaces it.
 */
void wto_nav_prefetch(const wchar_t *pack_path, const wchar_t *level_path);

/*
 * Makes `pack_path` the loaded pack, replacing any other: from the background read when it is
 * the same file (waiting for it to finish), otherwise read here. A fingerprint mismatch is
 * reported but never refuses the pack. Clears paths in flight and dynamic costs.
 */
void wto_nav_load(const wchar_t *pack_path, const wchar_t *level_path, WtoNavLoadInfo *info);
void wto_nav_unload(void);
int wto_nav_is_loaded(void);

/* Replaces the traversal costs of one filter (0 tracked, 1 wheeled). */
void wto_nav_set_costs(uint32_t filter, const WtoNavCosts *costs);

/* Replaces the traffic and corner settings; applies to searches started afterwards. */
void wto_nav_set_tuning(const WtoNavTuning *tuning);

/* Host's live ground battle-area test, including kill areas for the team. The margin is inward.
 * Called synchronously by path and nearest-point queries, never by the pack reader. */
typedef int (*WtoNavBattlePointCheck)(const float pos[3], uint32_t army, float margin_m);
void wto_nav_set_battle_point_check(WtoNavBattlePointCheck check);

/*
 * Queues a path search in `slot`, replacing whatever the slot held. Start and goal are snapped
 * at once; a miss is final and reported through the ticket's result. Returns the ticket that
 * wto_nav_path_result must quote (0 when the slot or request is invalid).
 *
 * With a traffic group the search pays more for polygons that other paths of the group (finished
 * within trafficHoldSec) pass through, and its own result counts for the next ones. The slot's
 * previous path stops counting as soon as the new request arrives.
 */
uint32_t wto_nav_path_request(uint32_t slot, const WtoNavPathRequest *request);

/* Result of `ticket` in `slot`; `points` receives up to `max_points` xyz triples. */
void wto_nav_path_result(uint32_t slot, uint32_t ticket, float *points, int max_points, WtoNavPathResult *result);

/*
 * Advances queued searches for at most `budget_us` microseconds (one call per game frame) and
 * expires dynamic costs whose end time is before `now` (script time, seconds).
 */
void wto_nav_pump(double budget_us, float now);

int wto_nav_probe(uint32_t tier, uint32_t filter, const float pos[3], float snap_m, float wall_radius_m, WtoNavProbe *probe);

/*
 * Walks the mesh surface from `start` toward `goal`. Returns 1 when nothing blocks the way,
 * 0 when a mesh edge does (`hit_frac` and `hit` tell where), -1 when `start` is off the mesh.
 */
int wto_nav_raycast(uint32_t tier, uint32_t filter, float snap_m, const float start[3], const float goal[3],
                    float *hit_frac, float hit[3]);

/* Closest point of the tier's mesh within `radius_m` (horizontally, any height); 1 if found. */
int wto_nav_nearest(uint32_t tier, uint32_t filter, uint32_t army,
                    float radius_m, const float pos[3], float out[3]);

/*
 * Adds a circle that multiplies path costs by `cost_mul` until script time `until`; a circle
 * close to an existing one of the same group merges into it. `group` is -1 for all searches or
 * 0..WTO_NAV_RT_TRAFFIC_GROUPS-1 (team 1 = 0, team 2 = 1) to apply only to that team's searches.
 * Returns the number of live circles.
 */
uint32_t wto_nav_add_dynamic_group(const float pos[3], float radius_m, float cost_mul, float until, int group);
uint32_t wto_nav_add_dynamic(const float pos[3], float radius_m, float cost_mul, float until);

/* A baked cover point matching a threat direction, with its best corner peek spot if any. */
typedef struct WtoNavCover {
    int found;                    /* 1 when a matching cover point was found */
    int kind;                     /* WtoCoverKind: 1 full, 2 hull-down */
    int hasPeek;                  /* 1 when `peek` holds a baked corner peek spot */
    float pos[3];                 /* Parking position behind cover */
    float peek[3];                /* Chosen corner peek spot */
} WtoNavCover;

#define WTO_NAV_MAX_POSTS 12

/* One candidate tactical cover stance (hull-down or corner peek) and its reload hide spot. */
typedef struct WtoNavPost {
    int kind;                     /* WtoCoverKind: 1 corner peek, 2 hull-down */
    float stance[3];              /* Firing position (hull-down spot or corner peek spot) */
    float hide[3];                /* Full-cover position to reverse into while reloading */
} WtoNavPost;

/*
 * Closest baked cover within [min_r, max_r] of `pos` that shields against `threat` without
 * turning broadside: pullback (`forward_ok == 0`) requires rear sector; advance (`1`) front sector.
 */
int wto_nav_find_cover(const float pos[3], const float threat[3], float min_r, float max_r,
                       int forward_ok, int full_only, WtoNavCover *out);

/*
 * Up to `WTO_NAV_MAX_POSTS` distinct baked cover stances (>= 24 m apart) within `search_r` of
 * `center` that face `focus` at range [min_focus_r, max_focus_r].
 */
int wto_nav_find_posts(const float center[3], const float focus[3], float search_r,
                       float min_focus_r, float max_focus_r, int prefer_hulldown, WtoNavPost out[WTO_NAV_MAX_POSTS]);

#define WTO_NAV_VANT_MAX_ROUTE_PTS 24
#define WTO_NAV_VANT_MAX_RETREAT_PTS 4
#define WTO_NAV_VANT_MAX_CLAIMED 64

typedef struct WtoVantLoadInfo {
    WtoNavLoadResult result;
    uint32_t zones;
    uint32_t routes;
    uint32_t stations;
    float area[4];                /* minX, minZ, maxX, maxZ */
    char detail[96];
} WtoVantLoadInfo;

typedef struct WtoVantRouteOut {
    int found;
    int pointCount;
    float lengthM;
    float points[WTO_NAV_VANT_MAX_ROUTE_PTS][3];
} WtoVantRouteOut;

typedef struct WtoVantPostRequest {
    int army;
    int zoneIdx;
    int role;
    int routeFilter;
    int corridorId;               /* -2 left outer, -1 left-center, 0 center, +1 right-center, +2 right outer */
    int sectorMaxBots;            /* Max claimed posts within 110 m or same 36-deg sector (<260 m); <=0 defaults to 3 */
    int preferHullDown;
    int hasMySpawn;
    int claimedCount;
    float refPos[3];
    float mySpawn[3];
    float enemySpawn[3];
    float minRangeM;
    float maxRangeM;
    float forwardBias;
    float minSpacingM;
    float claimed[WTO_NAV_VANT_MAX_CLAIMED][3];
} WtoVantPostRequest;

typedef struct WtoVantPostOut {
    int found;
    int kind;                     /* WtoVantKind: 0 ground, 1 cover, 2 hull-down, 3 peek */
    int hasAlt;
    int retreatLen;
    float crossfire;              /* 0..1 broadside angle sin against enemy approach route */
    float routeDistM;             /* Mean shooting distance to seen enemy route points (metres) */
    float stance[3];
    float hide[3];
    float watchDir[3];
    float altStance[3];
    float altHide[3];
    float retreatPts[WTO_NAV_VANT_MAX_RETREAT_PTS][3];
} WtoVantPostOut;

/* Loads a mission `.wtovant` table alongside the active `.wtonav` pack (cleared on wto_nav_load/unload). */
void wto_nav_load_vantage(const wchar_t *vant_path, WtoVantLoadInfo *info);
void wto_nav_unload_vantage(void);
int wto_nav_vantage_loaded(void);

/* Returns the `rank`-th (`rank % count`) baked A* approach route for `(army, zone_idx)`. */
int wto_nav_vantage_route(int army, int zone_idx, int rank, WtoVantRouteOut *out);

/* Scores `.wtovant` stations for `(army, zoneIdx, role)` and picks primary + >=32 m alternate stance. */
int wto_nav_vantage_post(const WtoVantPostRequest *req, WtoVantPostOut *out);

/* Best nearby station (or `.wtonav` cover/peek fallback) within `max_move_m` facing `target_pos`. */
int wto_nav_vantage_seek(const float near_pos[3], const float target_pos[3], float max_move_m,
                         int prefer_cover, WtoVantPostOut *out);

void wto_nav_get_stats(WtoNavStats *stats);

#ifdef __cplusplus
}
#endif
