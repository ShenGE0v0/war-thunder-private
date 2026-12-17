/*
 * State shared by the navigation engine's translation units (wto_nav_runtime.cpp: packs and
 * loading; wto_nav_paths.cpp: queued sliced path searches; wto_nav_queries.cpp: point queries and
 * dynamic costs). Everything below is guarded by g_lock unless noted.
 */
#pragma once

#include "wto_nav_runtime.h"
#include "wto_nav_format.h"

#include "DetourCommon.h"
#include "DetourNavMesh.h"
#include "DetourNavMeshQuery.h"

#include <windows.h>

#include <vector>

#ifndef DT_VIRTUAL_QUERYFILTER
#error "Detour must be built with DT_VIRTUAL_QUERYFILTER for the chokepoint and dynamic cost filter"
#endif

namespace wtonav {

constexpr int kPathSearchNodes = 32768; /* Node pool of the sliced path search, per tier */
constexpr int kPointSearchNodes = 2048; /* Node pool of point queries (wall distance) */
constexpr int kMaxPathPolys = 4096;

/* A circle that multiplies the cost of every edge passing through it. A very high multiplier is a
   block: searches route around it and cross it only when there is no other way. `group` is -1
   for all searches, or 0..WTO_NAV_RT_TRAFFIC_GROUPS-1 to apply only to that team's searches. */
struct DynamicCost {
    float pos[3];
    float radius;
    float mul;
    float until;
    int group;
};

extern DynamicCost g_dynamic[WTO_NAV_RT_MAX_DYNAMIC];
extern uint32_t g_dynamic_count;

/* Area costs per WtoPolyArea, times the chokepoint multiplier, live dynamic costs and the
 * traffic of the searching path's group. */
class QueryFilter : public dtQueryFilter {
public:
    float chokepointMul = 1.0f;
    uint32_t battleArmy = 0;
    uint32_t battleTier = 0;

    bool passFilter(const dtPolyRef ref, const dtMeshTile *tile, const dtPoly *poly) const override;
    float getCost(const float *pa, const float *pb,
                  const dtPolyRef, const dtMeshTile *, const dtPoly *,
                  const dtPolyRef curRef, const dtMeshTile *, const dtPoly *curPoly,
                  const dtPolyRef, const dtMeshTile *, const dtPoly *) const override;
};

struct Pack {
    float heightSpan = 0.0f;                           /* Vertical extent of the mesh bounds */
    dtNavMesh *meshes[WTO_NAV_TIER_COUNT] = {};
    dtNavMeshQuery *pathQueries[WTO_NAV_TIER_COUNT] = {};  /* Owned by the sliced path search */
    dtNavMeshQuery *pointQueries[WTO_NAV_TIER_COUNT] = {}; /* Snapping, raycasts, wall distance */
    std::vector<WtoCoverPoint> covers;
    std::vector<WtoTacticalCell> tactical;
    /* First flat polygon index of every tile slot, and per traffic group how many counted paths
     * cross each polygon (indexed by tileBase[tile] + polygon). */
    std::vector<uint32_t> tileBase[WTO_NAV_TIER_COUNT];
    std::vector<uint16_t> traffic[WTO_NAV_TIER_COUNT][WTO_NAV_RT_TRAFFIC_GROUPS];
    /* Per-pump battle-area checks, with the result stored in the low bit. */
    std::vector<uint32_t> battleChecks[WTO_NAV_TIER_COUNT][WTO_NAV_RT_TRAFFIC_GROUPS];
};

struct VantageTable {
    WtoVantHeader header = {};
    std::vector<WtoVantZone> zones;
    std::vector<WtoVantRoute> routes;
    std::vector<WtoVantStation> stations;
    std::vector<WtoVantMetric> metrics;
    std::vector<float> retreatPts; /* 3 floats (XYZ) per retreatPointCount */
};

extern SRWLOCK g_lock;
extern Pack *g_pack;
extern VantageTable *g_vantage;
extern QueryFilter g_filters[WTO_NAV_RT_FILTER_COUNT];
extern WtoNavStats g_stats;
extern WtoNavTuning g_tuning;

/* Tier and traffic group (0-based, -1 none) of the search being advanced; read by getCost. */
extern int g_cost_tier;
extern int g_cost_group;

double now_micros();

bool battle_point_allowed(uint32_t army, const float pos[3], float margin);
bool battle_segment_allowed(uint32_t army, const float from[3], const float to[3]);
void battle_checks_advance_locked();

/* Flat polygon index for Pack::traffic, or -1. */
int poly_index(const Pack &pack, uint32_t tier, dtPolyRef ref);

/*
 * Nearest polygon within `snap` metres; mission points (spawn and capture zone centres) carry
 * heights that are not on the ground, so a miss is retried over the mesh's whole height range,
 * still within `snap` horizontally.
 */
bool snap_to_mesh(const dtNavMeshQuery *query, const dtQueryFilter &filter, float snap, float height_span,
                  const float point[3], dtPolyRef *ref, float nearest[3]);

/* Walkable pullback points on tier-1 mesh for corner-peek (~4 m along -coverDir) and hull-down. */
void diagonal_cover_hide(const Pack &pack, const WtoCoverPoint &c, float hide[3]);
void hulldown_cover_hide(const Pack &pack, const WtoCoverPoint &c, float hide[3]);

/* Called with g_lock held whenever the loaded pack changes. */
void paths_reset_locked();
void dynamic_reset_locked();
void vantage_reset_locked();
void dynamic_expire_locked(float now);
uint32_t paths_pending_locked();
uint32_t traffic_paths_locked();

} // namespace wtonav
