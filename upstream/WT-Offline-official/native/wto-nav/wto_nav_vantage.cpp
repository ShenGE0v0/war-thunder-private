/*
 * Runtime `.wtovant` vantage table loader and tactical route / station / nearby-cover queries
 * (wto_nav_runtime.h). Loaded alongside the battle's `.wtonav` pack and cleared automatically
 * whenever the pack is replaced or unloaded.
 */
#include "wto_nav_internal.h"

#include <float.h>
#include <math.h>
#include <stdio.h>
#include <string.h>

static_assert(sizeof(WtoVantHeader) == 64, "WtoVantHeader binary layout must be 64 bytes");
static_assert(sizeof(WtoVantZone) == 20, "WtoVantZone binary layout must be 20 bytes");
static_assert(sizeof(WtoVantRoute) == 296, "WtoVantRoute binary layout must be 296 bytes");
static_assert(sizeof(WtoVantStation) == 36, "WtoVantStation binary layout must be 36 bytes");
static_assert(sizeof(WtoVantMetric) == 16, "WtoVantMetric binary layout must be 16 bytes");

namespace wtonav {

VantageTable *g_vantage;

void vantage_reset_locked()
{
    delete g_vantage;
    g_vantage = nullptr;
}

namespace {

constexpr size_t kMaxVantBytes = 64u * 1024u * 1024u;
constexpr float kPi = 3.14159265358979323846f;
constexpr float kDegToRad = 0.0174532925f;

float clampf(float v, float lo, float hi)
{
    return v < lo ? lo : (v > hi ? hi : v);
}

void decode_yaw_dir(int16_t qyaw, float out[3])
{
    const float rad = ((float)qyaw / 32767.0f) * kPi;
    out[0] = cosf(rad);
    out[1] = 0.0f;
    out[2] = sinf(rad);
}

void normalize_xz(float dx, float dz, float fallback_x, float fallback_z, float *ox, float *oz)
{
    const float len = hypotf(dx, dz);
    if (len > 1.0e-3f) {
        *ox = dx / len;
        *oz = dz / len;
    } else {
        *ox = fallback_x;
        *oz = fallback_z;
    }
}

bool read_vant_file(const wchar_t *path, std::vector<uint8_t> &out, WtoVantLoadInfo *info)
{
    FILE *file = nullptr;
    if (path == nullptr || path[0] == L'\0' || _wfopen_s(&file, path, L"rb") != 0 || file == nullptr) {
        const DWORD attrs = (path != nullptr && path[0] != L'\0') ? GetFileAttributesW(path) : INVALID_FILE_ATTRIBUTES;
        info->result = attrs == INVALID_FILE_ATTRIBUTES ? WTO_NAV_LOAD_MISSING : WTO_NAV_LOAD_UNREADABLE;
        snprintf(info->detail, sizeof(info->detail), "%s",
                 info->result == WTO_NAV_LOAD_MISSING ? "no vantage file" : "cannot open vantage file");
        return false;
    }
    bool ok = _fseeki64(file, 0, SEEK_END) == 0;
    const long long size = ok ? _ftelli64(file) : -1;
    ok = ok && size >= (long long)sizeof(WtoVantHeader) && (unsigned long long)size <= kMaxVantBytes &&
         _fseeki64(file, 0, SEEK_SET) == 0;
    if (ok) {
        out.resize((size_t)size);
        ok = fread(out.data(), 1, out.size(), file) == out.size();
    }
    fclose(file);
    if (!ok) {
        info->result = WTO_NAV_LOAD_UNREADABLE;
        snprintf(info->detail, sizeof(info->detail), "cannot read vantage (%lld bytes)", size);
    }
    return ok;
}

VantageTable *parse_vant(const std::vector<uint8_t> &data, WtoVantLoadInfo *info)
{
    WtoVantHeader hdr;
    if (data.size() < sizeof(hdr)) {
        snprintf(info->detail, sizeof(info->detail), "vantage shorter than header");
        return nullptr;
    }
    memcpy(&hdr, data.data(), sizeof(hdr));
    if (memcmp(hdr.magic, WTO_VANT_MAGIC, 4) != 0 || hdr.version != WTO_VANT_VERSION) {
        snprintf(info->detail, sizeof(info->detail), "bad vantage magic or version");
        return nullptr;
    }
    if (hdr.zoneCount > 32u || hdr.routeCount > 512u || hdr.stationCount > 200000u || hdr.retreatPointCount > 800000u) {
        snprintf(info->detail, sizeof(info->detail), "vantage counts out of bounds");
        return nullptr;
    }
    const uint64_t zonesBytes = (uint64_t)hdr.zoneCount * sizeof(WtoVantZone);
    const uint64_t routesBytes = (uint64_t)hdr.routeCount * sizeof(WtoVantRoute);
    const uint64_t stationsBytes = (uint64_t)hdr.stationCount * sizeof(WtoVantStation);
    const uint64_t metricCount = (uint64_t)hdr.stationCount * (uint64_t)hdr.zoneCount * 2ull;
    const uint64_t metricsBytes = metricCount * sizeof(WtoVantMetric);
    const uint64_t retreatBytes = (uint64_t)hdr.retreatPointCount * 3ull * sizeof(float);
    const uint64_t expected = sizeof(hdr) + zonesBytes + routesBytes + stationsBytes + metricsBytes + retreatBytes;
    if ((uint64_t)data.size() != expected) {
        snprintf(info->detail, sizeof(info->detail), "vantage size mismatch (%zu vs %llu)",
                 data.size(), (unsigned long long)expected);
        return nullptr;
    }

    VantageTable *vt = new VantageTable();
    vt->header = hdr;
    size_t off = sizeof(hdr);
    if (hdr.zoneCount > 0) {
        vt->zones.resize(hdr.zoneCount);
        memcpy(vt->zones.data(), data.data() + off, (size_t)zonesBytes);
        off += (size_t)zonesBytes;
    }
    if (hdr.routeCount > 0) {
        vt->routes.resize(hdr.routeCount);
        memcpy(vt->routes.data(), data.data() + off, (size_t)routesBytes);
        off += (size_t)routesBytes;
    }
    if (hdr.stationCount > 0) {
        vt->stations.resize(hdr.stationCount);
        memcpy(vt->stations.data(), data.data() + off, (size_t)stationsBytes);
        off += (size_t)stationsBytes;
    }
    if (metricCount > 0) {
        vt->metrics.resize((size_t)metricCount);
        memcpy(vt->metrics.data(), data.data() + off, (size_t)metricsBytes);
        off += (size_t)metricsBytes;
    }
    if (hdr.retreatPointCount > 0) {
        vt->retreatPts.resize((size_t)hdr.retreatPointCount * 3u);
        memcpy(vt->retreatPts.data(), data.data() + off, (size_t)retreatBytes);
    }

    for (const WtoVantRoute &r : vt->routes) {
        if (r.pointCount > WTO_VANT_MAX_ROUTE_PTS || (r.army != 1 && r.army != 2) ||
            (hdr.zoneCount > 0 && r.zone >= hdr.zoneCount)) {
            delete vt;
            snprintf(info->detail, sizeof(info->detail), "corrupt vantage route entry");
            return nullptr;
        }
    }
    for (const WtoVantStation &s : vt->stations) {
        if (s.retreatLen > WTO_VANT_MAX_RETREAT_PTS ||
            (uint64_t)s.retreatFirst + (uint64_t)s.retreatLen > (uint64_t)hdr.retreatPointCount) {
            delete vt;
            snprintf(info->detail, sizeof(info->detail), "corrupt vantage station retreat range");
            return nullptr;
        }
    }
    info->zones = hdr.zoneCount;
    info->routes = hdr.routeCount;
    info->stations = hdr.stationCount;
    memcpy(info->area, hdr.area, sizeof(info->area));
    return vt;
}

void fill_station_out(const VantageTable &vt, size_t idx, const float watch_dir[3], WtoVantPostOut *out)
{
    const WtoVantStation &s = vt.stations[idx];
    out->found = 1;
    out->kind = (int)s.kind;
    dtVcopy(out->stance, s.pos);
    dtVcopy(out->hide, s.hide);
    dtVcopy(out->watchDir, watch_dir);
    const int rlen = s.retreatLen <= WTO_NAV_VANT_MAX_RETREAT_PTS ? (int)s.retreatLen : WTO_NAV_VANT_MAX_RETREAT_PTS;
    out->retreatLen = rlen;
    for (int k = 0; k < rlen; k++) {
        const float *rp = vt.retreatPts.data() + ((size_t)s.retreatFirst + (size_t)k) * 3u;
        dtVcopy(out->retreatPts[k], rp);
    }
}

float kind_bonus(uint8_t kind, int prefer_hd)
{
    if (kind == WTO_VANT_HULLDOWN)
        return prefer_hd ? 185.0f : 145.0f;
    if (kind == WTO_VANT_PEEK)
        return 135.0f;
    if (kind == WTO_VANT_COVER)
        return 90.0f;
    return 0.0f;
}

float route_see_score(int route_see, float w_primary)
{
    const int core = route_see < 8 ? route_see : 8;
    const int extra = route_see > 8 ? ((route_see < 20 ? route_see : 20) - 8) : 0;
    return (float)core * w_primary + (float)extra * (w_primary * 0.32f);
}

float hide_safety_score(const WtoVantStation &s)
{
    const bool hasHide = dtVdist2DSqr(s.pos, s.hide) >= 9.0f;
    if (hasHide || s.retreatLen > 0)
        return (hasHide ? 42.0f : 0.0f) + (s.retreatLen > 0 ? 28.0f : 0.0f);
    return s.kind == WTO_VANT_GROUND ? -95.0f : -20.0f;
}

int sector10_of(float dx, float dz)
{
    int sec = (int)floorf((atan2f(dz, dx) + kPi) * (10.0f / (2.0f * kPi)));
    if (sec < 0)
        sec = 0;
    if (sec >= 10)
        sec = 9;
    return sec;
}

struct PostEvalCtx {
    int enemyArmy;
    int enemyRouteCount;
    int sectorMaxBots;
    int claimedN;
    float enemySpawn[3];
    float enemyDistZone;
    float toEnemyX;
    float toEnemyZ;
    float latAxisX;
    float latAxisZ;
    float mapW;
    float minSpaceSq;
    uint8_t claimIn260[WTO_NAV_VANT_MAX_CLAIMED];
    int8_t claimSec[WTO_NAV_VANT_MAX_CLAIMED];
    float claimUx[WTO_NAV_VANT_MAX_CLAIMED];
    float claimUz[WTO_NAV_VANT_MAX_CLAIMED];
};

bool score_post_candidate(const VantageTable &vt, const WtoVantPostRequest &req, const PostEvalCtx &ctx,
                          bool relaxed, size_t si, float *out_score)
{
    const WtoVantStation &s = vt.stations[si];
    const WtoVantZone &z = vt.zones[(size_t)req.zoneIdx];
    const size_t mIdx = (si * (size_t)vt.header.zoneCount + (size_t)req.zoneIdx) * 2u + (size_t)(ctx.enemyArmy - 1);
    const WtoVantMetric &m = vt.metrics[mIdx];

    if (m.zoneSeeFrac == 0 && m.routeSeeCount == 0)
        return false;
    if (dtVdist2DSqr(s.pos, ctx.enemySpawn) < 240.0f * 240.0f)
        return false;
    const float zdx = s.pos[0] - z.pos[0];
    const float zdz = s.pos[2] - z.pos[2];
    const float distZone = hypotf(zdx, zdz);
    if (distZone < z.radius + 18.0f)
        return false;

    const bool sIn260 = distZone > 1.0f && distZone <= 260.0f;
    int sSec = -1;
    float sUx = 0.0f, sUz = 0.0f;
    if (sIn260 && ctx.claimedN > 0) {
        sUx = zdx / distZone;
        sUz = zdz / distZone;
        sSec = sector10_of(zdx, zdz);
    }
    int clusterHits = 0;
    for (int c = 0; c < ctx.claimedN; c++) {
        const float dSq = dtVdist2DSqr(s.pos, req.claimed[c]);
        if (dSq < ctx.minSpaceSq)
            return false;
        bool sameCluster = dSq <= 110.0f * 110.0f;
        if (!sameCluster && sIn260 && ctx.claimIn260[c] != 0) {
            const float cosAng = sUx * ctx.claimUx[c] + sUz * ctx.claimUz[c];
            sameCluster = (sSec == (int)ctx.claimSec[c]) || (cosAng >= 0.9510565f);
        }
        if (sameCluster && ++clusterHits >= ctx.sectorMaxBots)
            return false;
    }

    const int corr = req.corridorId < -2 ? -2 : (req.corridorId > 2 ? 2 : req.corridorId);
    const float latS = zdx * ctx.latAxisX + zdz * ctx.latAxisZ;
    const float latOff = fabsf(latS);
    float corridorScore = 0.0f;

    if (corr == -2 || corr == 2) {
        const float cSign = corr > 0 ? 1.0f : -1.0f;
        if (latS * cSign <= 0.0f)
            return false;
        const float strictOuterLat = clampf(ctx.mapW * 0.16f, 170.0f, 580.0f);
        const float relaxOuterLat = strictOuterLat * 0.65f > 110.0f ? strictOuterLat * 0.65f : 110.0f;
        const float reqOuterLat = relaxed ? relaxOuterLat : strictOuterLat;
        if (latOff < reqOuterLat)
            return false;
        const float outerSpan = ctx.mapW * 0.22f > 80.0f ? ctx.mapW * 0.22f : 80.0f;
        corridorScore = 50.0f + clampf((latOff - reqOuterLat) / outerSpan, 0.0f, 1.0f) * 35.0f;
    } else if (corr == -1 || corr == 1) {
        const float cSign = corr > 0 ? 1.0f : -1.0f;
        const float signedLatC = latS * cSign;
        if (!relaxed && signedLatC < -15.0f)
            return false;
        const float bandMax = ctx.mapW * 0.28f > 190.0f ? ctx.mapW * 0.28f : 190.0f;
        if (signedLatC >= 60.0f && signedLatC <= bandMax)
            corridorScore = 85.0f;
        else if (signedLatC >= 40.0f && signedLatC < 60.0f)
            corridorScore = 55.0f + (signedLatC - 40.0f) * 1.5f;
        else if (signedLatC > bandMax)
            corridorScore = 85.0f - clampf((signedLatC - bandMax) * 0.35f, 0.0f, 110.0f);
        else
            corridorScore = -85.0f + signedLatC * 1.5f;
    } else if (req.role != 1) {
        const float centerHalfW = clampf(ctx.mapW * 0.14f, 140.0f, 320.0f);
        if (latOff <= centerHalfW)
            corridorScore = 50.0f * (1.0f - 0.30f * (latOff / centerHalfW));
        else
            corridorScore = -clampf((latOff - centerHalfW) * 0.45f, 0.0f, 140.0f);
    }

    const float minR = relaxed ? req.minRangeM * 0.65f : req.minRangeM;
    float effMaxR = relaxed ? req.maxRangeM * 1.25f : req.maxRangeM;
    if (corr == -2 || corr == 2) {
        const float outerNeedMax = clampf(ctx.mapW * 0.16f, 170.0f, 580.0f) * (relaxed ? 2.0f : 1.75f);
        if (effMaxR < outerNeedMax)
            effMaxR = outerNeedMax;
    }

    const float routeDist = (float)m.routeMeanDistM;
    const int routeSee = (int)m.routeSeeCount;
    const float zoneSee = (float)m.zoneSeeFrac / 255.0f;
    const float hullDown = (float)m.hullDownFrac / 255.0f;
    const float exposed = (float)m.exposedFrac / 255.0f;
    const float crossfire = (float)m.crossfireSin / 255.0f;
    const float crossfireEff = routeSee >= 3 ? crossfire :
                               (routeSee == 2 ? crossfire * 0.85f : (routeSee == 1 ? crossfire * 0.55f : 0.0f));
    const float elevAdvM = (float)m.elevAdvHalfM * 0.5f;
    const float elevNorm = clampf(elevAdvM / 14.0f, -0.3f, 1.0f);
    const float alongEnemy = zdx * ctx.toEnemyX + zdz * ctx.toEnemyZ;
    const float travelM = hypotf(s.pos[0] - req.refPos[0], s.pos[2] - req.refPos[2]);

    const bool isWideOrReserve = req.role == 1 || req.role == 4 || corr == -2 || corr == 2;
    if (!relaxed && !isWideOrReserve && req.forwardBias > 0.2f && alongEnemy < -50.0f * req.forwardBias)
        return false;
    if (!relaxed && isWideOrReserve && alongEnemy < -360.0f && routeSee < 2)
        return false;

    const float behindStart = ctx.enemyDistZone > 120.0f ? ctx.enemyDistZone - 80.0f : 40.0f;
    const float behindEnemyPen = alongEnemy > behindStart ? (alongEnemy - behindStart) * 0.90f : 0.0f;

    const float normAlong = clampf(alongEnemy / 350.0f, -1.5f, 1.5f);
    const float cosEnemy = distZone > 1.0f ? alongEnemy / distZone : 0.0f;
    const float fwdScore = req.forwardBias * (normAlong * 105.0f + cosEnemy * 50.0f);

    float rfScore = 0.0f;
    if (req.routeFilter >= 0 && ctx.enemyRouteCount > 0) {
        const int rf = req.routeFilter % ctx.enemyRouteCount;
        int rfHits = 0;
        if (rf < 4)
            rfHits = (int)((m.routeSeeNibbles >> (rf * 4)) & 0x0Fu);
        else if (rf < 8)
            rfHits = ((m.routeMask >> rf) & 1u) != 0 ? 2 : 0;
        rfScore = (float)rfHits * 15.0f + (m.bestEnemyRouteIdx == rf ? 32.0f : 0.0f) - (rfHits == 0 ? 55.0f : 0.0f);
    }

    const bool inRouteR = routeSee > 0 && routeDist >= minR && routeDist <= effMaxR;
    const bool inZoneR = distZone >= minR && distZone <= effMaxR;

    float sc = 0.0f;
    const float hideScore = hide_safety_score(s);
    if (req.role == 4) {
        /* RESERVE / long-range sniper */
        const int minSee = relaxed ? 1 : 2;
        const int minCap = relaxed ? 20 : 40;
        if ((routeSee < minSee && (int)m.zoneSeeFrac < minCap) || (!inRouteR && !inZoneR) || distZone > effMaxR * 1.65f)
            return false;
        const float effRange = routeSee > 0 && routeDist > distZone ? routeDist : distZone;
        const float span = effMaxR > minR + 1.0f ? (effMaxR - minR) : 1.0f;
        const float rangeFrac = clampf((effRange - minR) / span, 0.0f, 1.0f);
        sc = crossfireEff * 185.0f + elevNorm * 95.0f + hullDown * 170.0f +
             (s.kind == WTO_VANT_HULLDOWN ? 215.0f : kind_bonus(s.kind, 1)) +
             route_see_score(routeSee, 12.5f) + zoneSee * 55.0f + rangeFrac * 70.0f +
             hideScore - exposed * 115.0f + fwdScore + rfScore + corridorScore -
             travelM * 0.025f - behindEnemyPen;
    } else if (req.role == 3) {
        /* DEFEND / watch cap */
        const int minCap = relaxed ? 25 : 50;
        const bool isOuter = corr == -2 || corr == 2;
        const bool fwdScreen = (req.forwardBias > 0.0f || isOuter) && routeSee >= (relaxed ? 2 : 3);
        const bool rangeOk = isOuter ? ((inRouteR || inZoneR) && distZone <= effMaxR * 1.50f) : inZoneR;
        if (((int)m.zoneSeeFrac < minCap && !fwdScreen) || !rangeOk)
            return false;
        sc = zoneSee * 155.0f + route_see_score(routeSee, req.forwardBias > 0.0f ? 11.0f : 6.0f) +
             crossfireEff * 65.0f + elevNorm * 45.0f +
             hullDown * (req.preferHullDown ? 140.0f : 100.0f) + kind_bonus(s.kind, req.preferHullDown) +
             hideScore - exposed * 95.0f + fwdScore + corridorScore - travelM * 0.12f - behindEnemyPen;
    } else if (req.role == 1) {
        /* FLANK / wide lateral & across-lake crossfire */
        if (corr == 0) {
            const float reqLat = minR * (relaxed ? 0.32f : 0.55f);
            if (latOff < reqLat)
                return false;
        }
        if ((!inRouteR && !inZoneR) || distZone > effMaxR * 1.65f)
            return false;
        if (routeSee < (relaxed ? 1 : 2) && (int)m.zoneSeeFrac < (relaxed ? 20 : 35))
            return false;
        const float latNorm = clampf(latOff / (effMaxR > 100.0f ? effMaxR : 100.0f), 0.0f, 1.2f);
        float sideBonus = 0.0f;
        if (corr == 0 && req.routeFilter >= 0) {
            const float wantSign = (req.routeFilter & 1) == 0 ? 1.0f : -1.0f;
            if (latS * wantSign > 0.0f)
                sideBonus = 24.0f;
        }
        sc = crossfireEff * 185.0f + elevNorm * 95.0f + hullDown * 170.0f +
             kind_bonus(s.kind, req.preferHullDown) +
             route_see_score(routeSee, 13.0f) + zoneSee * 45.0f + latNorm * 75.0f +
             hideScore - exposed * 95.0f + fwdScore + rfScore + sideBonus + corridorScore -
             travelM * 0.025f - behindEnemyPen;
    } else {
        /* role == 2 (OVERWATCH / cut enemy approach) and default */
        if (routeSee < (relaxed ? 1 : 2))
            return false;
        const bool isOuter = corr == -2 || corr == 2;
        if ((!inRouteR && !inZoneR) || distZone > effMaxR * (isOuter ? 1.65f : 1.35f))
            return false;
        sc = crossfireEff * (isOuter ? 185.0f : 120.0f) + elevNorm * (isOuter ? 95.0f : 65.0f) +
             hullDown * (isOuter ? 170.0f : (req.preferHullDown ? 150.0f : 115.0f)) +
             kind_bonus(s.kind, req.preferHullDown) +
             route_see_score(routeSee, 12.5f) + zoneSee * 45.0f +
             hideScore - exposed * 100.0f + fwdScore + rfScore + corridorScore -
             travelM * (isOuter ? 0.025f : 0.08f) - behindEnemyPen;
    }

    *out_score = sc;
    return true;
}

int seek_from_pack_covers(const Pack &pack, const float near_pos[3], const float target_pos[3],
                          float max_move_m, int prefer_cover, WtoVantPostOut *out)
{
    if (pack.covers.empty() || !(max_move_m > 0.0f))
        return 0;
    const float maxSq = max_move_m * max_move_m;
    float bestScore = -FLT_MAX;
    float altScore = -FLT_MAX;
    WtoVantPostOut bestCand = {};
    float altStance[3] = {};
    float altHide[3] = {};
    bool foundBest = false;
    bool foundAlt = false;

    for (const WtoCoverPoint &c : pack.covers) {
        int subCount = 0;
        float stances[2][3];
        int kinds[2];
        if (c.kind == WTO_COVER_HULLDOWN) {
            dtVcopy(stances[subCount], c.pos);
            kinds[subCount] = WTO_VANT_HULLDOWN;
            subCount++;
        } else {
            if (c.hasPeekLeft) {
                dtVcopy(stances[subCount], c.peekLeft);
                kinds[subCount] = WTO_VANT_PEEK;
                subCount++;
            }
            if (c.hasPeekRight) {
                dtVcopy(stances[subCount], c.peekRight);
                kinds[subCount] = WTO_VANT_PEEK;
                subCount++;
            }
            if (subCount == 0 && !prefer_cover) {
                dtVcopy(stances[subCount], c.pos);
                kinds[subCount] = WTO_VANT_COVER;
                subCount++;
            }
        }
        const float minCos = cosf(c.halfAngleDeg * kDegToRad);
        for (int s = 0; s < subCount; s++) {
            const float *st = stances[s];
            const float moveSq = dtVdist2DSqr(st, near_pos);
            if (moveSq > maxSq)
                continue;
            const float fx = target_pos[0] - st[0], fz = target_pos[2] - st[2];
            const float fLen = hypotf(fx, fz);
            if (fLen < 6.0f)
                continue;
            const float cosCov = (fx * c.coverDir[0] + fz * c.coverDir[1]) / fLen;
            if (cosCov < minCos)
                continue;
            const float sc = (kinds[s] == WTO_VANT_HULLDOWN ? 115.0f : (kinds[s] == WTO_VANT_PEEK ? 100.0f : 35.0f)) +
                             cosCov * 35.0f - sqrtf(moveSq) * 1.35f;
            if (sc > bestScore) {
                if (foundBest && dtVdist2DSqr(st, bestCand.stance) >= 324.0f && bestScore > altScore) {
                    altScore = bestScore;
                    dtVcopy(altStance, bestCand.stance);
                    dtVcopy(altHide, bestCand.hide);
                    foundAlt = true;
                }
                bestScore = sc;
                foundBest = true;
                memset(&bestCand, 0, sizeof(bestCand));
                bestCand.found = 1;
                bestCand.kind = kinds[s];
                dtVcopy(bestCand.stance, st);
                if (kinds[s] == WTO_VANT_HULLDOWN)
                    hulldown_cover_hide(pack, c, bestCand.hide);
                else
                    diagonal_cover_hide(pack, c, bestCand.hide);
                bestCand.watchDir[0] = fx / fLen;
                bestCand.watchDir[1] = 0.0f;
                bestCand.watchDir[2] = fz / fLen;
                bestCand.retreatLen = 1;
                dtVcopy(bestCand.retreatPts[0], bestCand.hide);
            } else if (foundBest && dtVdist2DSqr(st, bestCand.stance) >= 324.0f && sc > altScore) {
                altScore = sc;
                dtVcopy(altStance, st);
                if (kinds[s] == WTO_VANT_HULLDOWN)
                    hulldown_cover_hide(pack, c, altHide);
                else
                    diagonal_cover_hide(pack, c, altHide);
                foundAlt = true;
            }
        }
    }
    if (!foundBest)
        return 0;
    *out = bestCand;
    if (foundAlt && dtVdist2DSqr(altStance, out->stance) >= 324.0f) {
        out->hasAlt = 1;
        dtVcopy(out->altStance, altStance);
        dtVcopy(out->altHide, altHide);
    }
    return 1;
}

} // namespace
} // namespace wtonav

using namespace wtonav;

extern "C" void wto_nav_load_vantage(const wchar_t *vant_path, WtoVantLoadInfo *info)
{
    WtoVantLoadInfo localInfo;
    WtoVantLoadInfo *out = info != nullptr ? info : &localInfo;
    memset(out, 0, sizeof(*out));

    std::vector<uint8_t> data;
    VantageTable *vt = nullptr;
    if (read_vant_file(vant_path, data, out)) {
        vt = parse_vant(data, out);
        out->result = vt != nullptr ? WTO_NAV_LOAD_OK : WTO_NAV_LOAD_CORRUPT;
    }
    AcquireSRWLockExclusive(&g_lock);
    vantage_reset_locked();
    g_vantage = vt;
    ReleaseSRWLockExclusive(&g_lock);
}

extern "C" void wto_nav_unload_vantage(void)
{
    AcquireSRWLockExclusive(&g_lock);
    vantage_reset_locked();
    ReleaseSRWLockExclusive(&g_lock);
}

extern "C" int wto_nav_vantage_loaded(void)
{
    AcquireSRWLockShared(&g_lock);
    const int loaded = g_vantage != nullptr ? 1 : 0;
    ReleaseSRWLockShared(&g_lock);
    return loaded;
}

extern "C" int wto_nav_vantage_route(int army, int zone_idx, int rank, WtoVantRouteOut *out)
{
    if (out == nullptr)
        return 0;
    memset(out, 0, sizeof(*out));
    AcquireSRWLockShared(&g_lock);
    if (g_vantage == nullptr || (army != 1 && army != 2) || zone_idx < 0 ||
        (uint32_t)zone_idx >= g_vantage->header.zoneCount) {
        ReleaseSRWLockShared(&g_lock);
        return 0;
    }
    InterlockedIncrement((volatile LONG *)&g_stats.meshQueries);
    const WtoVantRoute *matches[16];
    int matchCount = 0;
    for (const WtoVantRoute &r : g_vantage->routes) {
        if ((int)r.army == army && (int)r.zone == zone_idx && r.pointCount > 0) {
            if (matchCount < 16)
                matches[matchCount++] = &r;
        }
    }
    if (matchCount > 0) {
        const int idx = ((rank % matchCount) + matchCount) % matchCount;
        const WtoVantRoute &picked = *matches[idx];
        out->found = 1;
        out->pointCount = (int)picked.pointCount;
        out->lengthM = picked.lengthM;
        for (int i = 0; i < out->pointCount; i++)
            dtVcopy(out->points[i], picked.points[i]);
    }
    ReleaseSRWLockShared(&g_lock);
    return out->found;
}

extern "C" int wto_nav_vantage_post(const WtoVantPostRequest *req, WtoVantPostOut *out)
{
    if (out == nullptr)
        return 0;
    memset(out, 0, sizeof(*out));
    if (req == nullptr || !(req->maxRangeM > 0.0f))
        return 0;

    AcquireSRWLockShared(&g_lock);
    if (g_vantage == nullptr || g_vantage->stations.empty() || (req->army != 1 && req->army != 2) ||
        req->zoneIdx < 0 || (uint32_t)req->zoneIdx >= g_vantage->header.zoneCount) {
        ReleaseSRWLockShared(&g_lock);
        return 0;
    }
    InterlockedIncrement((volatile LONG *)&g_stats.meshQueries);

    const VantageTable &vt = *g_vantage;
    const int enemyArmy = req->army == 1 ? 2 : 1;
    const float *bakedMySpawn = req->army == 1 ? vt.header.spawn1 : vt.header.spawn2;
    const float *bakedEnemySpawn = req->army == 1 ? vt.header.spawn2 : vt.header.spawn1;

    float mySpawn[3];
    if (req->hasMySpawn && hypotf(req->mySpawn[0], req->mySpawn[2]) > 1.0f)
        dtVcopy(mySpawn, req->mySpawn);
    else if (hypotf(bakedMySpawn[0], bakedMySpawn[2]) > 1.0f)
        dtVcopy(mySpawn, bakedMySpawn);
    else
        dtVcopy(mySpawn, req->refPos);

    PostEvalCtx ctx = {};
    ctx.enemyArmy = enemyArmy;
    ctx.sectorMaxBots = req->sectorMaxBots > 0 ? req->sectorMaxBots : 3;
    if (hypotf(req->enemySpawn[0], req->enemySpawn[2]) > 1.0f)
        dtVcopy(ctx.enemySpawn, req->enemySpawn);
    else
        dtVcopy(ctx.enemySpawn, bakedEnemySpawn);

    const WtoVantZone &z = vt.zones[(size_t)req->zoneIdx];
    float myAxisX = 1.0f, myAxisZ = 0.0f;
    if (hypotf(z.pos[0] - mySpawn[0], z.pos[2] - mySpawn[2]) >= 25.0f)
        normalize_xz(z.pos[0] - mySpawn[0], z.pos[2] - mySpawn[2], 1.0f, 0.0f, &myAxisX, &myAxisZ);
    else if (hypotf(z.pos[0] - req->refPos[0], z.pos[2] - req->refPos[2]) >= 25.0f)
        normalize_xz(z.pos[0] - req->refPos[0], z.pos[2] - req->refPos[2], 1.0f, 0.0f, &myAxisX, &myAxisZ);
    else
        normalize_xz(ctx.enemySpawn[0] - mySpawn[0], ctx.enemySpawn[2] - mySpawn[2], 1.0f, 0.0f, &myAxisX, &myAxisZ);

    ctx.enemyDistZone = hypotf(ctx.enemySpawn[0] - z.pos[0], ctx.enemySpawn[2] - z.pos[2]);
    normalize_xz(ctx.enemySpawn[0] - z.pos[0], ctx.enemySpawn[2] - z.pos[2], myAxisX, myAxisZ,
                 &ctx.toEnemyX, &ctx.toEnemyZ);
    ctx.latAxisX = -myAxisZ;
    ctx.latAxisZ = myAxisX;

    const float spanX = vt.header.area[2] - vt.header.area[0];
    const float spanZ = vt.header.area[3] - vt.header.area[1];
    const float minSpan = spanX < spanZ ? spanX : spanZ;
    ctx.mapW = minSpan > 100.0f ? minSpan : 1000.0f;

    for (const WtoVantRoute &r : vt.routes) {
        if ((int)r.army == enemyArmy && (int)r.zone == req->zoneIdx)
            ctx.enemyRouteCount++;
    }

    ctx.minSpaceSq = req->minSpacingM > 0.0f ? req->minSpacingM * req->minSpacingM : 0.0f;
    ctx.claimedN = req->claimedCount < 0 ? 0 :
                   (req->claimedCount > WTO_NAV_VANT_MAX_CLAIMED ? WTO_NAV_VANT_MAX_CLAIMED : req->claimedCount);
    for (int c = 0; c < ctx.claimedN; c++) {
        const float cdx = req->claimed[c][0] - z.pos[0];
        const float cdz = req->claimed[c][2] - z.pos[2];
        const float cd = hypotf(cdx, cdz);
        if (cd > 1.0f && cd <= 260.0f) {
            ctx.claimIn260[c] = 1;
            ctx.claimUx[c] = cdx / cd;
            ctx.claimUz[c] = cdz / cd;
            ctx.claimSec[c] = (int8_t)sector10_of(cdx, cdz);
        }
    }

    size_t bestIdx = SIZE_MAX;
    float bestScore = -FLT_MAX;
    bool usedRelaxed = false;

    for (int pass = 0; pass < 2 && bestIdx == SIZE_MAX; pass++) {
        const bool relaxed = pass == 1;
        for (size_t i = 0; i < vt.stations.size(); i++) {
            float sc = 0.0f;
            if (score_post_candidate(vt, *req, ctx, relaxed, i, &sc) && sc > bestScore) {
                bestScore = sc;
                bestIdx = i;
                usedRelaxed = relaxed;
            }
        }
    }

    if (bestIdx != SIZE_MAX) {
        const size_t mIdx = (bestIdx * (size_t)vt.header.zoneCount + (size_t)req->zoneIdx) * 2u + (size_t)(enemyArmy - 1);
        const WtoVantMetric &bestM = vt.metrics[mIdx];
        float watchDir[3];
        decode_yaw_dir(bestM.watchYaw, watchDir);
        fill_station_out(vt, bestIdx, watchDir, out);
        out->crossfire = (float)bestM.crossfireSin / 255.0f;
        out->routeDistM = (float)bestM.routeMeanDistM;

        size_t altIdx = SIZE_MAX;
        float altScore = -FLT_MAX;
        const float *bestPos = vt.stations[bestIdx].pos;
        for (size_t i = 0; i < vt.stations.size(); i++) {
            if (i == bestIdx || dtVdist2DSqr(vt.stations[i].pos, bestPos) < 1024.0f)
                continue;
            float sc = 0.0f;
            if (score_post_candidate(vt, *req, ctx, usedRelaxed, i, &sc) && sc > altScore) {
                altScore = sc;
                altIdx = i;
            }
        }
        if (altIdx != SIZE_MAX) {
            out->hasAlt = 1;
            dtVcopy(out->altStance, vt.stations[altIdx].pos);
            dtVcopy(out->altHide, vt.stations[altIdx].hide);
        }
    }

    ReleaseSRWLockShared(&g_lock);
    return out->found;
}

extern "C" int wto_nav_vantage_seek(const float near_pos[3], const float target_pos[3], float max_move_m,
                                    int prefer_cover, WtoVantPostOut *out)
{
    if (out == nullptr)
        return 0;
    memset(out, 0, sizeof(*out));
    if (near_pos == nullptr || target_pos == nullptr || !(max_move_m > 0.0f))
        return 0;

    AcquireSRWLockShared(&g_lock);
    InterlockedIncrement((volatile LONG *)&g_stats.meshQueries);

    if (g_vantage != nullptr && !g_vantage->stations.empty()) {
        const VantageTable &vt = *g_vantage;
        const float maxSq = max_move_m * max_move_m;
        size_t bestIdx = SIZE_MAX;
        float bestScore = -FLT_MAX;

        for (size_t i = 0; i < vt.stations.size(); i++) {
            const WtoVantStation &s = vt.stations[i];
            if (prefer_cover && s.kind == WTO_VANT_GROUND)
                continue;
            const float moveSq = dtVdist2DSqr(s.pos, near_pos);
            if (moveSq > maxSq)
                continue;
            const float fx = target_pos[0] - s.pos[0], fz = target_pos[2] - s.pos[2];
            const float fLen = hypotf(fx, fz);
            if (fLen < 6.0f)
                continue;
            const float ufx = fx / fLen, ufz = fz / fLen;

            float cosCov = 0.5f;
            if (g_pack != nullptr && s.coverIdx >= 0 && (size_t)s.coverIdx < g_pack->covers.size()) {
                const WtoCoverPoint &c = g_pack->covers[(size_t)s.coverIdx];
                cosCov = ufx * c.coverDir[0] + ufz * c.coverDir[1];
                if (cosCov < cosf(c.halfAngleDeg * kDegToRad))
                    continue;
            } else if (s.seenYaw == -32768) {
                continue;
            }

            float seenBonus = 0.0f;
            if (s.seenYaw != -32768) {
                float sdir[3];
                decode_yaw_dir(s.seenYaw, sdir);
                const float cosSeen = ufx * sdir[0] + ufz * sdir[2];
                if (s.coverIdx < 0 && cosSeen < 0.25f)
                    continue;
                seenBonus = cosSeen * 28.0f;
            }

            uint8_t bestHd = 0;
            const size_t mBase = i * (size_t)vt.header.zoneCount * 2u;
            const size_t mEnd = mBase + (size_t)vt.header.zoneCount * 2u;
            for (size_t mi = mBase; mi < mEnd && mi < vt.metrics.size(); mi++) {
                if (vt.metrics[mi].hullDownFrac > bestHd)
                    bestHd = vt.metrics[mi].hullDownFrac;
            }

            const float kBonus = s.kind == WTO_VANT_HULLDOWN ? (prefer_cover ? 120.0f : 85.0f) :
                                 s.kind == WTO_VANT_PEEK ? (prefer_cover ? 105.0f : 75.0f) :
                                 s.kind == WTO_VANT_COVER ? 35.0f : 0.0f;
            const float hideSep = dtVdist2DSqr(s.pos, s.hide) >= 4.0f ? 14.0f : 0.0f;
            const float sc = kBonus + cosCov * 35.0f + seenBonus + ((float)bestHd / 255.0f) * 24.0f +
                             (s.retreatLen > 0 ? 15.0f : 0.0f) + hideSep - sqrtf(moveSq) * 1.35f;
            if (sc > bestScore) {
                bestScore = sc;
                bestIdx = i;
            }
        }

        if (bestIdx != SIZE_MAX) {
            const WtoVantStation &best = vt.stations[bestIdx];
            float watchDir[3] = { 1.0f, 0.0f, 0.0f };
            normalize_xz(target_pos[0] - best.pos[0], target_pos[2] - best.pos[2], 1.0f, 0.0f,
                         &watchDir[0], &watchDir[2]);
            fill_station_out(vt, bestIdx, watchDir, out);

            size_t altIdx = SIZE_MAX;
            float altScore = -FLT_MAX;
            for (size_t i = 0; i < vt.stations.size(); i++) {
                const WtoVantStation &s = vt.stations[i];
                if (i == bestIdx || s.kind == WTO_VANT_GROUND)
                    continue;
                const float moveSq = dtVdist2DSqr(s.pos, near_pos);
                if (moveSq > maxSq || dtVdist2DSqr(s.pos, best.pos) < 324.0f)
                    continue;
                const float fx = target_pos[0] - s.pos[0], fz = target_pos[2] - s.pos[2];
                const float fLen = hypotf(fx, fz);
                if (fLen < 6.0f)
                    continue;
                if (g_pack != nullptr && s.coverIdx >= 0 && (size_t)s.coverIdx < g_pack->covers.size()) {
                    const WtoCoverPoint &c = g_pack->covers[(size_t)s.coverIdx];
                    if ((fx * c.coverDir[0] + fz * c.coverDir[1]) / fLen < cosf(c.halfAngleDeg * kDegToRad))
                        continue;
                } else if (s.seenYaw != -32768) {
                    float sdir[3];
                    decode_yaw_dir(s.seenYaw, sdir);
                    if ((fx * sdir[0] + fz * sdir[2]) / fLen < 0.25f)
                        continue;
                } else {
                    continue;
                }
                const float sc = (s.kind >= WTO_VANT_HULLDOWN ? 100.0f : 35.0f) - sqrtf(moveSq) * 1.35f;
                if (sc > altScore) {
                    altScore = sc;
                    altIdx = i;
                }
            }
            if (altIdx != SIZE_MAX) {
                out->hasAlt = 1;
                dtVcopy(out->altStance, vt.stations[altIdx].pos);
                dtVcopy(out->altHide, vt.stations[altIdx].hide);
            }
            ReleaseSRWLockShared(&g_lock);
            return 1;
        }
    }

    int found = 0;
    if (g_pack != nullptr)
        found = seek_from_pack_covers(*g_pack, near_pos, target_pos, max_move_m, prefer_cover, out);
    ReleaseSRWLockShared(&g_lock);
    return found;
}
