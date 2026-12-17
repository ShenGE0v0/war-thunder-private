/*
 * Point queries on the loaded pack (wto_nav_runtime.h) for the ground AI's path follower: what
 * lies under a vehicle (surface, flags, distance to the mesh edge), whether the mesh lets it go
 * straight somewhere, the nearest walkable point, and dynamic cost circles (wrecks, jams, rubble)
 * that later path searches route around.
 */
#include "wto_nav_internal.h"

#include <float.h>
#include <math.h>
#include <string.h>

namespace wtonav {

DynamicCost g_dynamic[WTO_NAV_RT_MAX_DYNAMIC];
uint32_t g_dynamic_count;

void dynamic_reset_locked()
{
    g_dynamic_count = 0;
}

void dynamic_expire_locked(float now)
{
    uint32_t kept = 0;
    for (uint32_t i = 0; i < g_dynamic_count; i++) {
        if (g_dynamic[i].until >= now)
            g_dynamic[kept++] = g_dynamic[i];
    }
    g_dynamic_count = kept;
}

void diagonal_cover_hide(const Pack &pack, const WtoCoverPoint &c, float hide[3])
{
    const dtNavMeshQuery *query = pack.pointQueries[WTO_NAV_TIER_STANDARD];
    if (query != nullptr) {
        const QueryFilter &qf = g_filters[0];
        dtPolyRef startRef = 0;
        float startPt[3];
        const bool hasStart = snap_to_mesh(query, qf, 2.0f, pack.heightSpan, c.pos, &startRef, startPt);
        const float backDists[2] = { 4.0f, 3.2f };
        for (int i = 0; i < 2; i++) {
            const float raw[3] = {
                c.pos[0] - c.coverDir[0] * backDists[i],
                c.pos[1],
                c.pos[2] - c.coverDir[1] * backDists[i],
            };
            dtPolyRef ref = 0;
            float snapped[3];
            if (!snap_to_mesh(query, qf, 1.5f, pack.heightSpan, raw, &ref, snapped))
                continue;
            if (hasStart) {
                float t = 0.0f, normal[3];
                dtPolyRef visited[16];
                int nvis = 0;
                if (dtStatusFailed(query->raycast(startRef, startPt, snapped, &qf, &t, normal, visited, &nvis, 16)) || t < 1.0f)
                    continue;
            }
            dtVcopy(hide, snapped);
            return;
        }
    }
    dtVcopy(hide, c.pos);
}

void hulldown_cover_hide(const Pack &pack, const WtoCoverPoint &c, float hide[3])
{
    const dtNavMeshQuery *query = pack.pointQueries[WTO_NAV_TIER_STANDARD];
    if (query != nullptr) {
        const QueryFilter &qf = g_filters[0];
        dtPolyRef startRef = 0;
        float startPt[3];
        const bool hasStart = snap_to_mesh(query, qf, 2.0f, pack.heightSpan, c.pos, &startRef, startPt);
        const float backDists[2] = { 7.5f, 5.0f };
        for (int i = 0; i < 2; i++) {
            const float raw[3] = {
                c.pos[0] + c.retreatDir[0] * backDists[i],
                c.pos[1],
                c.pos[2] + c.retreatDir[1] * backDists[i],
            };
            dtPolyRef ref = 0;
            float snapped[3];
            if (!snap_to_mesh(query, qf, 2.5f, pack.heightSpan, raw, &ref, snapped))
                continue;
            if (hasStart) {
                float t = 0.0f, normal[3];
                dtPolyRef visited[16];
                int nvis = 0;
                if (dtStatusFailed(query->raycast(startRef, startPt, snapped, &qf, &t, normal, visited, &nvis, 16)) || t < 1.0f)
                    continue;
            }
            dtVcopy(hide, snapped);
            return;
        }
    }
    hide[0] = c.pos[0] + c.retreatDir[0] * 7.5f;
    hide[1] = c.pos[1];
    hide[2] = c.pos[2] + c.retreatDir[1] * 7.5f;
}

namespace {

bool valid_query(uint32_t tier, uint32_t filter)
{
    return g_pack != nullptr && tier < WTO_NAV_TIER_COUNT && filter < WTO_NAV_RT_FILTER_COUNT;
}

/* Closest existing circle of the same group within the merge radius, or -1. */
int find_dynamic(const float pos[3], float radius, int group)
{
    int best = -1;
    float best_d2 = FLT_MAX;
    for (uint32_t i = 0; i < g_dynamic_count; i++) {
        if (g_dynamic[i].group != group)
            continue;
        const float dx = g_dynamic[i].pos[0] - pos[0], dz = g_dynamic[i].pos[2] - pos[2];
        const float d2 = dx * dx + dz * dz;
        float reach = 0.5f * fminf(g_dynamic[i].radius, radius);
        if (group >= 0 && reach < 18.0f)
            reach = 18.0f;
        if (d2 <= reach * reach && d2 < best_d2) {
            best_d2 = d2;
            best = (int)i;
        }
    }
    return best;
}

int soonest_dynamic()
{
    int best = 0;
    for (uint32_t i = 1; i < g_dynamic_count; i++) {
        if (g_dynamic[i].until < g_dynamic[best].until)
            best = (int)i;
    }
    return best;
}

constexpr float kPostsPi = 3.14159265358979323846f;
constexpr int kPostsSectorMaxBots = 3;

int post_sector10(float dx, float dz)
{
    int sec = (int)floorf((atan2f(dz, dx) + kPostsPi) * (10.0f / (2.0f * kPostsPi)));
    if (sec < 0)
        sec = 0;
    if (sec >= 10)
        sec = 9;
    return sec;
}

bool posts_same_cluster(const float a[3], const float b[3], const float focus[3])
{
    if (dtVdist2DSqr(a, b) <= 110.0f * 110.0f)
        return true;
    const float ax = a[0] - focus[0], az = a[2] - focus[2];
    const float bx = b[0] - focus[0], bz = b[2] - focus[2];
    const float da = hypotf(ax, az), db = hypotf(bx, bz);
    if (da <= 1.0f || da > 260.0f || db <= 1.0f || db > 260.0f)
        return false;
    if (post_sector10(ax, az) == post_sector10(bx, bz))
        return true;
    return (ax * bx + az * bz) / (da * db) >= 0.9510565f;
}

} // namespace
} // namespace wtonav

using namespace wtonav;

extern "C" int wto_nav_probe(uint32_t tier, uint32_t filter, const float pos[3], float snap_m, float wall_radius_m, WtoNavProbe *probe)
{
    memset(probe, 0, sizeof(*probe));
    AcquireSRWLockExclusive(&g_lock); /* findDistanceToWall uses the query's node pool */
    if (!valid_query(tier, filter) || !(snap_m > 0.0f)) {
        ReleaseSRWLockExclusive(&g_lock);
        return 0;
    }
    g_stats.meshQueries++;
    dtNavMeshQuery *query = g_pack->pointQueries[tier];
    const QueryFilter &qf = g_filters[filter];
    dtPolyRef ref = 0;
    if (snap_to_mesh(query, qf, snap_m, g_pack->heightSpan, pos, &ref, probe->nearest)) {
        const dtMeshTile *tile = nullptr;
        const dtPoly *poly = nullptr;
        probe->onMesh = 1;
        probe->offsetM = dtVdist2D(pos, probe->nearest);
        if (dtStatusSucceed(g_pack->meshes[tier]->getTileAndPolyByRef(ref, &tile, &poly))) {
            probe->area = poly->getArea();
            probe->flags = poly->flags;
        }
        float hit_pos[3], hit_normal[3];
        float dist = wall_radius_m;
        if (wall_radius_m > 0.0f &&
            dtStatusFailed(query->findDistanceToWall(ref, probe->nearest, wall_radius_m, &qf, &dist, hit_pos, hit_normal)))
            dist = wall_radius_m;
        probe->wallDistM = dist;
    }
    ReleaseSRWLockExclusive(&g_lock);
    return 1;
}

extern "C" int wto_nav_raycast(uint32_t tier, uint32_t filter, float snap_m, const float start[3], const float goal[3],
                               float *hit_frac, float hit[3])
{
    *hit_frac = 0.0f;
    dtVcopy(hit, start);
    AcquireSRWLockShared(&g_lock);
    if (!valid_query(tier, filter) || !(snap_m > 0.0f)) {
        ReleaseSRWLockShared(&g_lock);
        return -1;
    }
    InterlockedIncrement((volatile LONG *)&g_stats.meshQueries);
    const dtNavMeshQuery *query = g_pack->pointQueries[tier];
    const QueryFilter &qf = g_filters[filter];
    dtPolyRef ref = 0;
    float from[3];
    int clear = -1;
    if (snap_to_mesh(query, qf, snap_m, g_pack->heightSpan, start, &ref, from)) {
        float t = 0.0f, normal[3];
        dtPolyRef visited[64];
        int visited_count = 0;
        if (dtStatusSucceed(query->raycast(ref, from, goal, &qf, &t, normal, visited, &visited_count, 64))) {
            clear = t == FLT_MAX ? 1 : 0;
            *hit_frac = t == FLT_MAX ? 1.0f : t;
            dtVlerp(hit, from, goal, *hit_frac);
        }
    }
    ReleaseSRWLockShared(&g_lock);
    return clear;
}

extern "C" int wto_nav_nearest(uint32_t tier, uint32_t filter, uint32_t army,
                                float radius_m, const float pos[3], float out[3])
{
    int found = 0;
    AcquireSRWLockExclusive(&g_lock); /* The team filter can cache polygon results. */
    if (valid_query(tier, filter) && radius_m > 0.0f) {
        g_stats.meshQueries++;
        dtPolyRef ref = 0;
        QueryFilter qf = g_filters[filter];
        qf.battleArmy = army <= WTO_NAV_RT_TRAFFIC_GROUPS ? army : 0u;
        qf.battleTier = tier;
        found = snap_to_mesh(g_pack->pointQueries[tier], qf, radius_m, g_pack->heightSpan, pos, &ref, out) &&
                battle_point_allowed(qf.battleArmy, out, 0.0f);
    }
    ReleaseSRWLockExclusive(&g_lock);
    return found;
}

extern "C" uint32_t wto_nav_add_dynamic_group(const float pos[3], float radius_m, float cost_mul, float until, int group)
{
    if (!(radius_m > 0.0f) || !(cost_mul > 0.0f))
        return 0;
    const int norm_group = (group >= 0 && group < WTO_NAV_RT_TRAFFIC_GROUPS) ? group : -1;
    AcquireSRWLockExclusive(&g_lock);
    int at = find_dynamic(pos, radius_m, norm_group);
    if (at >= 0) {
        DynamicCost &d = g_dynamic[at];
        const float w = cost_mul / (d.mul + cost_mul);
        d.pos[0] += (pos[0] - d.pos[0]) * w;
        d.pos[1] += (pos[1] - d.pos[1]) * w;
        d.pos[2] += (pos[2] - d.pos[2]) * w;
        d.radius = fmaxf(d.radius, radius_m);
        d.mul = fmaxf(d.mul, cost_mul);
        d.until = fmaxf(d.until, until);
    } else {
        at = g_dynamic_count < WTO_NAV_RT_MAX_DYNAMIC ? (int)g_dynamic_count++ : soonest_dynamic();
        DynamicCost &d = g_dynamic[at];
        dtVcopy(d.pos, pos);
        d.radius = radius_m;
        d.mul = cost_mul;
        d.until = until;
        d.group = norm_group;
    }
    const uint32_t count = g_dynamic_count;
    ReleaseSRWLockExclusive(&g_lock);
    return count;
}

extern "C" uint32_t wto_nav_add_dynamic(const float pos[3], float radius_m, float cost_mul, float until)
{
    return wto_nav_add_dynamic_group(pos, radius_m, cost_mul, until, -1);
}

extern "C" int wto_nav_find_cover(const float pos[3], const float threat[3], float min_r, float max_r,
                                  int forward_ok, int full_only, WtoNavCover *out)
{
    memset(out, 0, sizeof(*out));
    AcquireSRWLockShared(&g_lock);
    if (g_pack == nullptr || g_pack->covers.empty() || !(max_r > 0.0f)) {
        ReleaseSRWLockShared(&g_lock);
        return 0;
    }
    InterlockedIncrement((volatile LONG *)&g_stats.meshQueries);
    const float mdx = threat[0] - pos[0], mdz = threat[2] - pos[2];
    const float mlen = hypotf(mdx, mdz);
    const float mtx = mlen > 0.01f ? mdx / mlen : 1.0f;
    const float mtz = mlen > 0.01f ? mdz / mlen : 0.0f;
    const float minSq = min_r > 0.0f ? min_r * min_r : 0.0f;
    const float maxSq = max_r * max_r;
    const WtoCoverPoint *best = nullptr;
    float bestScore = FLT_MAX;

    for (const WtoCoverPoint &c : g_pack->covers) {
        if (full_only && c.kind != WTO_COVER_FULL)
            continue;
        if (forward_ok && c.kind != WTO_COVER_HULLDOWN && !c.hasPeekLeft && !c.hasPeekRight)
            continue;
        const float dx = c.pos[0] - pos[0], dz = c.pos[2] - pos[2];
        const float dSq = dx * dx + dz * dz;
        if (dSq < minSq || dSq > maxSq)
            continue;
        const float tx = threat[0] - c.pos[0], tz = threat[2] - c.pos[2];
        const float tlen = hypotf(tx, tz);
        if (tlen < 4.0f)
            continue;
        const float cosAng = (tx * c.coverDir[0] + tz * c.coverDir[1]) / tlen;
        if (cosAng < cosf(c.halfAngleDeg * 0.0174532925f))
            continue;
        const float d = sqrtf(dSq);
        const float fwd = d > 0.2f ? (dx * mtx + dz * mtz) / d : 0.0f;
        /* Keep front armor toward the threat: never cross broadside (|fwd| < 0.55) to take cover. */
        if (!forward_ok && fwd > -0.55f)
            continue;
        if (forward_ok && fwd < 0.55f)
            continue;
        float sc = d;
        if (!forward_ok) {
            sc += fwd * 8.0f;
            if (c.hasPeekLeft || c.hasPeekRight)
                sc -= 4.0f;
        } else if (c.kind == WTO_COVER_HULLDOWN) {
            sc -= 6.0f;
        }
        if (sc < bestScore) {
            bestScore = sc;
            best = &c;
        }
    }

    if (best != nullptr) {
        out->found = 1;
        out->kind = (int)best->kind;
        dtVcopy(out->pos, best->pos);
        if (best->hasPeekLeft && best->hasPeekRight) {
            const float dl = dtVdist2DSqr(pos, best->peekLeft);
            const float dr = dtVdist2DSqr(pos, best->peekRight);
            out->hasPeek = 1;
            dtVcopy(out->peek, dl <= dr ? best->peekLeft : best->peekRight);
            diagonal_cover_hide(*g_pack, *best, out->pos);
        } else if (best->hasPeekLeft) {
            out->hasPeek = 1;
            dtVcopy(out->peek, best->peekLeft);
            diagonal_cover_hide(*g_pack, *best, out->pos);
        } else if (best->hasPeekRight) {
            out->hasPeek = 1;
            dtVcopy(out->peek, best->peekRight);
            diagonal_cover_hide(*g_pack, *best, out->pos);
        }
    }
    ReleaseSRWLockShared(&g_lock);
    return out->found;
}

extern "C" int wto_nav_find_posts(const float center[3], const float focus[3], float search_r,
                                  float min_focus_r, float max_focus_r, int prefer_hulldown,
                                  WtoNavPost out[WTO_NAV_MAX_POSTS])
{
    AcquireSRWLockShared(&g_lock);
    if (g_pack == nullptr || g_pack->covers.empty() || !(search_r > 0.0f) || !(max_focus_r > 0.0f)) {
        ReleaseSRWLockShared(&g_lock);
        return 0;
    }
    InterlockedIncrement((volatile LONG *)&g_stats.meshQueries);
    const float sSq = search_r * search_r;
    const float minFSq = min_focus_r > 0.0f ? min_focus_r * min_focus_r : 0.0f;
    const float maxFSq = max_focus_r * max_focus_r;
    float scores[WTO_NAV_MAX_POSTS];
    int count = 0;

    for (const WtoCoverPoint &c : g_pack->covers) {
        if (c.kind != WTO_COVER_HULLDOWN && !c.hasPeekLeft && !c.hasPeekRight)
            continue;
        const float csx = c.pos[0] - center[0], csz = c.pos[2] - center[2];
        const float csSq = csx * csx + csz * csz;
        if (csSq > sSq)
            continue;
        const float fx = focus[0] - c.pos[0], fz = focus[2] - c.pos[2];
        const float fSq = fx * fx + fz * fz;
        if (fSq < minFSq || fSq > maxFSq || fSq < 16.0f)
            continue;
        const float flen = sqrtf(fSq);
        if ((fx * c.coverDir[0] + fz * c.coverDir[1]) / flen < cosf(c.halfAngleDeg * 0.0174532925f))
            continue;

        WtoNavPost cand;
        cand.kind = (int)c.kind;
        if (c.kind == WTO_COVER_HULLDOWN) {
            dtVcopy(cand.stance, c.pos);
            hulldown_cover_hide(*g_pack, c, cand.hide);
        } else {
            const float *pk = c.hasPeekLeft ? c.peekLeft : c.peekRight;
            if (c.hasPeekLeft && c.hasPeekRight && dtVdist2DSqr(center, c.peekRight) < dtVdist2DSqr(center, c.peekLeft))
                pk = c.peekRight;
            dtVcopy(cand.stance, pk);
            diagonal_cover_hide(*g_pack, c, cand.hide);
        }

        float sc = sqrtf(csSq) - (c.kind == WTO_COVER_HULLDOWN ? (prefer_hulldown ? 45.0f : 20.0f) : 0.0f);
        int nearIdx = -1;
        for (int k = 0; k < count; k++) {
            if (dtVdist2DSqr(cand.stance, out[k].stance) < 576.0f) {
                nearIdx = k;
                break;
            }
        }
        if (nearIdx >= 0) {
            if (sc < scores[nearIdx]) {
                int otherHits = 0;
                for (int k = 0; k < count; k++) {
                    if (k != nearIdx && posts_same_cluster(cand.stance, out[k].stance, focus))
                        otherHits++;
                }
                if (otherHits < kPostsSectorMaxBots) {
                    out[nearIdx] = cand;
                    scores[nearIdx] = sc;
                }
            }
            continue;
        }
        int clusterHits = 0;
        int worstCluster = -1;
        for (int k = 0; k < count; k++) {
            if (posts_same_cluster(cand.stance, out[k].stance, focus)) {
                clusterHits++;
                if (worstCluster < 0 || scores[k] > scores[worstCluster])
                    worstCluster = k;
            }
        }
        if (clusterHits >= kPostsSectorMaxBots) {
            if (worstCluster >= 0 && sc < scores[worstCluster] && clusterHits == kPostsSectorMaxBots) {
                out[worstCluster] = cand;
                scores[worstCluster] = sc;
            }
            continue;
        }
        if (count < WTO_NAV_MAX_POSTS) {
            out[count] = cand;
            scores[count] = sc;
            count++;
        } else {
            int worst = 0;
            for (int k = 1; k < count; k++)
                if (scores[k] > scores[worst])
                    worst = k;
            if (sc < scores[worst]) {
                out[worst] = cand;
                scores[worst] = sc;
            }
        }
    }
    ReleaseSRWLockShared(&g_lock);
    return count;
}
