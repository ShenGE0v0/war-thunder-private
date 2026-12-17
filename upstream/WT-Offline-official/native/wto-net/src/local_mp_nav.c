/*
 * "wtoNav" requests of the ground AI script (call_mission_action, local_mp_ground_ai.c) and the
 * battle's navigation pack (native/wto-nav). The script fills a DataBlock with the request and this
 * module answers synchronously into the same block. The queries are the shared protocol of
 * native/wto-nav/wto_nav_protocol.h; this module adds the ops that depend on the battle:
 *
 *   op=prefetch     -> state=started|skipped, level, reason   (battle still loading)
 *   op=load_map     allowFallback="0|1", plus the costs and tuning of the protocol
 *                   -> state=loaded|fallback|failed, fingerprint=match|mismatch|unknown, level,
 *                      reason, tiers, covers
 *   op=unload_map   -> ok
 *
 * Request values are strings: the script only uses the DataBlock string add it already relies on.
 * Replies are ints and strings written with the setters local_mp_awards resolves.
 *
 * The level comes from the mission settings (customBots wtoLevel, written by the local server),
 * the pack folder from wto_ws.cfg (nav.dir). The script asks for a prefetch while the battle
 * loads, so the pack is read on a background thread. Whether the battle uses the pack, falls back
 * to stock road paths or refuses to drive is decided by the first load_map of the battle and kept
 * until unload_map or the end of the session; it never changes in the middle of a battle.
 */
#include "hook_config.h"
#include "local_mp_internal.h"
#include "local_mp_offsets.h"
#include "local_mp_values.h"
#include "wto_nav_protocol.h"
#include "wto_nav_runtime.h"

#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#define NAV_LEVEL_MAX 64
#define NAV_MISSION_MAX 64
#define NAV_VARIANT_MAX 32

typedef void (__fastcall *BlkSetStrFn)(void *blk, const char *name, const char *value);
typedef void (__fastcall *BlkSetIntFn)(void *blk, const char *name, const int32_t *value);
typedef void (__fastcall *BlkToOwnedFn)(void *blk);
typedef uint8_t (__fastcall *BattleAreaContainsFn)(const float *pos, uint8_t ground, int32_t army,
                                                   float margin, uint8_t kill_area, uint8_t detection_area);

typedef enum NavDecision {
    NAV_UNDECIDED = 0,
    NAV_LOADED,
    NAV_FALLBACK,
    NAV_FAILED,
} NavDecision;

typedef struct NavBattle {
    NavDecision decision;
    char level[NAV_LEVEL_MAX];
    char fingerprint[16];
    char reason[96];
    uint32_t tiers;
    uint32_t covers;
} NavBattle;

static NavBattle g_battle;
static SRWLOCK g_battle_lock = SRWLOCK_INIT;
static LONG g_missing_values_logged;

static int values_ready(void)
{
    if (g_lmp.blk_set_str && g_lmp.blk_set_int && g_lmp.blk_to_owned &&
        g_lmp_datablock_get_str && g_local_mp_mission_settings)
        return 1;
    if (InterlockedExchange(&g_missing_values_logged, 1) == 0)
        log_line("WTO_NAV|UNAVAILABLE|reason=DataBlock setters of local_mp_awards not resolved");
    return 0;
}

static void set_str(void *blk, const char *name, const char *value)
{
    ((BlkSetStrFn)g_lmp.blk_set_str)(blk, name, value ? value : "");
}

/* Integer setters expect an owned DataBlock (as in local_mp_awards.c). */
static void set_int(void *blk, const char *name, int32_t value)
{
    if (*(int32_t *)((uint8_t *)blk + LMP_BLK_OFF_OWNED_STATE) != -1)
        ((BlkToOwnedFn)g_lmp.blk_to_owned)(blk);
    ((BlkSetIntFn)g_lmp.blk_set_int)(blk, name, &value);
}

static long get_long(const void *blk, const char *name, long def)
{
    const char *text = g_lmp_datablock_get_str(blk, name, "");
    char *end;
    long value;
    if (text == NULL || text[0] == '\0')
        return def;
    value = strtol(text, &end, 10);
    return *end == '\0' ? value : def;
}

static const char *block_get_str(const void *blk, const char *name)
{
    const char *text = g_lmp_datablock_get_str(blk, name, "");
    return text ? text : "";
}

static WtoNavBlock game_block(void *blk)
{
    WtoNavBlock b;
    b.blk = blk;
    b.get_str = block_get_str;
    b.set_str = set_str;
    b.set_int = set_int;
    return b;
}

static void hex20(const uint8_t *sha1, char out[41])
{
    static const char digits[] = "0123456789abcdef";
    int i;
    for (i = 0; i < 20; i++) {
        out[i * 2] = digits[sha1[i] >> 4];
        out[i * 2 + 1] = digits[sha1[i] & 15];
    }
    out[40] = '\0';
}

/* "levels/avg_berlin.bin" -> "avg_berlin"; only names the bake could have produced. */
static int battle_level(char out[NAV_LEVEL_MAX])
{
    const char *path = g_lmp_datablock_get_str(g_local_mp_mission_settings + LMP_MIS_OFF_CUSTOM_BOTS, "wtoLevel", "");
    const char *name, *dot;
    size_t len, i;

    if (path == NULL || path[0] == '\0')
        return 0;
    name = strrchr(path, '/');
    name = name ? name + 1 : path;
    dot = strrchr(name, '.');
    len = dot ? (size_t)(dot - name) : strlen(name);
    if (len == 0 || len >= NAV_LEVEL_MAX)
        return 0;
    for (i = 0; i < len; i++) {
        const char c = name[i];
        if (!((c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') || (c >= '0' && c <= '9') || c == '_'))
            return 0;
        out[i] = c;
    }
    out[len] = '\0';
    return 1;
}

static int sanitize_token(const char *raw, int allow_dash, char *out, size_t out_max)
{
    size_t len, i;
    if (raw == NULL || raw[0] == '\0') {
        out[0] = '\0';
        return 0;
    }
    len = strlen(raw);
    if (len == 0 || len >= out_max) {
        out[0] = '\0';
        return 0;
    }
    for (i = 0; i < len; i++) {
        const char c = raw[i];
        const int ok = (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') ||
                       (c >= '0' && c <= '9') || c == '_' || (allow_dash && c == '-');
        if (!ok) {
            out[0] = '\0';
            return 0;
        }
        out[i] = c;
    }
    out[len] = '\0';
    return 1;
}

static void load_battle_vantage(const char *level)
{
    const void *bots = g_local_mp_mission_settings + LMP_MIS_OFF_CUSTOM_BOTS;
    const wchar_t *dir = config_nav_dir();
    char mission[NAV_MISSION_MAX], variant[NAV_VARIANT_MAX];
    const char *used_variant;
    wchar_t vant_path[MAX_PATH];
    WtoVantLoadInfo vinfo;

    if (dir[0] == L'\0' || !sanitize_token(g_lmp_datablock_get_str(bots, "wtoMission", ""), 1, mission, sizeof(mission)))
        return;
    if (!sanitize_token(g_lmp_datablock_get_str(bots, "wtoVariant", ""), 0, variant, sizeof(variant)))
        snprintf(variant, sizeof(variant), "arcade");

    used_variant = variant;
    if (_snwprintf_s(vant_path, MAX_PATH, _TRUNCATE, L"%s\\vantage\\%S.%S.%S.wtovant", dir, level, mission, used_variant) <= 0)
        return;
    wto_nav_load_vantage(vant_path, &vinfo);
    if (vinfo.result == WTO_NAV_LOAD_MISSING && strcmp(variant, "arcade") != 0) {
        used_variant = "arcade";
        if (_snwprintf_s(vant_path, MAX_PATH, _TRUNCATE, L"%s\\vantage\\%S.%S.arcade.wtovant", dir, level, mission) > 0)
            wto_nav_load_vantage(vant_path, &vinfo);
    }
    if (vinfo.result == WTO_NAV_LOAD_OK) {
        log_line("WTO_NAV|VANTAGE_LOADED|level=%s|mission=%s|variant=%s|zones=%u|routes=%u|stations=%u",
                 level, mission, used_variant, vinfo.zones, vinfo.routes, vinfo.stations);
    } else if (vinfo.result != WTO_NAV_LOAD_MISSING) {
        log_line("WTO_NAV|VANTAGE_FAILED|level=%s|mission=%s|variant=%s|reason=%s",
                 level, mission, used_variant, vinfo.detail);
    }
}

/* <game>\levels\<level>.bin, the game folder being the parent of the executable's win64 folder. */
static int level_file_path(const char *level, wchar_t *out, size_t out_count)
{
    wchar_t exe[MAX_PATH];
    wchar_t *slash;
    DWORD length = GetModuleFileNameW(NULL, exe, MAX_PATH);
    int i;

    if (length == 0 || length >= MAX_PATH)
        return 0;
    for (i = 0; i < 2; i++) {
        slash = wcsrchr(exe, L'\\');
        if (slash == NULL)
            return 0;
        *slash = L'\0';
    }
    return _snwprintf_s(out, out_count, _TRUNCATE, L"%s\\levels\\%S.bin", exe, level) > 0;
}

/*
 * Pack and level paths of the battle in the mission settings; on failure `reason` says why.
 * `level_path` is left empty when the level file cannot be located (fingerprint unknown).
 */
static int battle_paths(char level[NAV_LEVEL_MAX], wchar_t pack[MAX_PATH], wchar_t level_path[MAX_PATH],
                        char *reason, size_t reason_size)
{
    const wchar_t *dir = config_nav_dir();
    if (!battle_level(level)) {
        level[0] = '\0';
        snprintf(reason, reason_size, "battle level unknown (customBots wtoLevel)");
        return 0;
    }
    if (dir[0] == L'\0') {
        snprintf(reason, reason_size, "no pack folder (wto_ws.cfg nav.dir)");
        return 0;
    }
    if (_snwprintf_s(pack, MAX_PATH, _TRUNCATE, L"%s\\%S.wtonav", dir, level) <= 0) {
        snprintf(reason, reason_size, "pack path too long");
        return 0;
    }
    if (!level_file_path(level, level_path, MAX_PATH))
        level_path[0] = L'\0';
    return 1;
}

static void log_loaded(const WtoNavLoadInfo *info)
{
    char expected[41], actual[41];
    hex20(info->packSha1, expected);
    hex20(info->levelSha1, actual);
    if (info->fingerprintKnown && !info->fingerprintMatch)
        log_line("WTO_NAV|FINGERPRINT_MISMATCH|level=%s|expected=%s|actual=%s", g_battle.level, expected, actual);
    log_line("WTO_NAV|LOADED|level=%s|fingerprint=%s|tiers=%u|covers=%u|polys=%u/%u/%u|prefetched=%d|readMs=%.0f|waitMs=%.1f",
             g_battle.level, g_battle.fingerprint, info->tiers, info->covers,
             info->polys[0], info->polys[1], info->polys[2], info->prefetched, info->readMs, info->waitMs);
}

/* The two queries use the live ground areas for this team. A positive engine margin expands
 * a region, so an inward clearance shrinks the outer area and expands the kill areas. */
static int battle_point_allowed(const float pos[3], uint32_t army, float margin)
{
    const BattleAreaContainsFn contains = (BattleAreaContainsFn)g_lmp.nav_battle_area_contains;
    return contains(pos, 1, (int32_t)army, -margin, 0, 0) &&
           !contains(pos, 1, (int32_t)army, margin, 1, 0);
}

static void decide_locked(const void *blk, int allow_fallback)
{
    wchar_t pack[MAX_PATH], level_path[MAX_PATH];
    WtoNavLoadInfo info;
    WtoNavBlock request = game_block((void *)blk);

    memset(&info, 0, sizeof(info));
    info.result = WTO_NAV_LOAD_MISSING;
    if (battle_paths(g_battle.level, pack, level_path, g_battle.reason, sizeof(g_battle.reason))) {
        wto_nav_protocol_setup(&request);
        wto_nav_set_battle_point_check(lmp_values_load("local_mp_nav_boundary") ? battle_point_allowed : NULL);
        wto_nav_load(pack, level_path[0] ? level_path : NULL, &info);
        if (info.result != WTO_NAV_LOAD_OK)
            snprintf(g_battle.reason, sizeof(g_battle.reason), "%s", info.detail);
    }

    if (info.result == WTO_NAV_LOAD_OK && g_battle.reason[0] == '\0') {
        g_battle.decision = NAV_LOADED;
        g_battle.tiers = info.tiers;
        g_battle.covers = info.covers;
        snprintf(g_battle.fingerprint, sizeof(g_battle.fingerprint), "%s",
                 !info.fingerprintKnown ? "unknown" : info.fingerprintMatch ? "match" : "mismatch");
        log_loaded(&info);
        load_battle_vantage(g_battle.level);
        return;
    }
    snprintf(g_battle.fingerprint, sizeof(g_battle.fingerprint), "unknown");
    g_battle.decision = allow_fallback ? NAV_FALLBACK : NAV_FAILED;
    if (allow_fallback)
        log_line("WTO_NAV|FALLBACK_STOCK_NAV|level=%s|reason=%s", g_battle.level, g_battle.reason);
    else
        log_line("WTO_NAV|LOAD_FAILED_NO_FALLBACK|level=%s|reason=%s", g_battle.level, g_battle.reason);
}

static void prefetch(void *blk)
{
    wchar_t pack[MAX_PATH], level_path[MAX_PATH];
    char level[NAV_LEVEL_MAX], reason[96] = "";
    int started = 0;

    AcquireSRWLockExclusive(&g_battle_lock);
    if (g_battle.decision != NAV_UNDECIDED) {
        snprintf(reason, sizeof(reason), "battle already decided");
        level[0] = '\0';
    } else if (battle_paths(level, pack, level_path, reason, sizeof(reason))) {
        wto_nav_prefetch(pack, level_path);
        started = 1;
        log_line("WTO_NAV|PREFETCH|level=%s", level);
    }
    ReleaseSRWLockExclusive(&g_battle_lock);
    set_str(blk, "state", started ? "started" : "skipped");
    set_str(blk, "level", level);
    set_str(blk, "reason", reason);
}

static void load_map(void *blk)
{
    static const char *const STATES[] = { "", "loaded", "fallback", "failed" };
    const int allow_fallback = get_long(blk, "allowFallback", 1) != 0;

    AcquireSRWLockExclusive(&g_battle_lock);
    if (g_battle.decision == NAV_UNDECIDED)
        decide_locked(blk, allow_fallback);
    set_str(blk, "state", STATES[g_battle.decision]);
    set_str(blk, "fingerprint", g_battle.fingerprint);
    set_str(blk, "level", g_battle.level);
    set_str(blk, "reason", g_battle.reason);
    set_int(blk, "tiers", (int32_t)g_battle.tiers);
    set_int(blk, "covers", (int32_t)g_battle.covers);
    ReleaseSRWLockExclusive(&g_battle_lock);
}

static void unload_locked(const char *why)
{
    if (g_battle.decision == NAV_UNDECIDED)
        return;
    if (wto_nav_is_loaded()) {
        WtoNavStats stats;
        wto_nav_get_stats(&stats);
        log_line("WTO_NAV|UNLOADED|level=%s|why=%s|paths=%u|failures=%u|avgUs=%.0f|maxUs=%.0f|maxFrames=%u|pumpMaxUs=%.0f|meshQueries=%u|cornersMoved=%u",
                 g_battle.level, why, stats.queries, stats.failures,
                 stats.queries ? stats.totalMicros / stats.queries : 0.0, stats.maxMicros,
                 stats.maxFrames, stats.pumpMaxMicros, stats.meshQueries, stats.cornersMoved);
        wto_nav_unload();
    }
    wto_nav_set_battle_point_check(NULL);
    memset(&g_battle, 0, sizeof(g_battle));
}

void local_mp_nav_request(void *blk)
{
    WtoNavBlock request;
    const char *op;

    if (blk == NULL || !values_ready())
        return;
    op = g_lmp_datablock_get_str(blk, "op", "");
    if (op == NULL)
        return;
    request = game_block(blk);
    if (wto_nav_protocol_query(&request, op))
        return;
    if (strcmp(op, "prefetch") == 0) {
        prefetch(blk);
    } else if (strcmp(op, "load_map") == 0) {
        load_map(blk);
    } else if (strcmp(op, "unload_map") == 0) {
        AcquireSRWLockExclusive(&g_battle_lock);
        unload_locked("battle ended");
        ReleaseSRWLockExclusive(&g_battle_lock);
        set_int(blk, "ok", 1);
    } else {
        log_line("WTO_NAV|BAD_REQUEST|op=%s", op);
    }
}

void local_mp_nav_session_ended(void)
{
    if (TryAcquireSRWLockExclusive(&g_battle_lock)) {
        unload_locked("session ended");
        ReleaseSRWLockExclusive(&g_battle_lock);
    }
}
