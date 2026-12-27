/*
 * Give the ground AI script exclusive access to driving inputs for LocalMP slot bots.
 * Keep the stock behavior tree attached for physics and bypass its driveToPos node.
 * The engine uses MoveSystem.inactive for vehicle state, including engine sound.
 */
#include "hook_config.h"
#include "local_mp_internal.h"
#include "local_mp_offsets.h"

#include <errno.h>
#include <stdlib.h>
#include <string.h>

#define SCRIPT_READY_ACTION "wtoGroundAiScriptReady"
#define DRIVE_CONTROL_ACTION "wtoGroundAiDriveControl"
#define NAV_ACTION "wtoNav"
#define ATGM_LOCK_ACTION "wtoAtgmLock"
#define AIM_ACTION "wtoGroundAiAim"
#define AIR_DEF_PLAN_ACTION "wtoAirDefPlan"
#define INTERCEPT_PLAN_ACTION "wtoInterceptPlan"

typedef void (__fastcall *MissionActionFn)(const char *name, const void *blk);
typedef uint8_t *(__fastcall *AsGroundModelFn)(uint8_t *unit);
typedef uint8_t (__fastcall *DriveToPosUpdateFn)(void *node, void *agent, float dt);
typedef void (__fastcall *GroundAiBlkSetIntFn)(void *blk, const char *name, const int32_t *value);
typedef void (__fastcall *GroundAiBlkSetStrFn)(void *blk, const char *name, const char *value);
typedef void (__fastcall *GroundAiBlkToOwnedFn)(void *blk);

static MissionActionFn orig_mission_action;
static DriveToPosUpdateFn orig_drive_to_pos_update;
static AsGroundModelFn as_ground_model;

static volatile LONG g_script_owns_movement;

static int custom_drive_active(void)
{
    return local_mp_is_host() && InterlockedCompareExchange(&g_script_owns_movement, 0, 0);
}

static int is_owned_slot_bot(const uint8_t *unit, uint32_t eid)
{
    const uint8_t *owner = *(const uint8_t *const *)(unit + LMP_UNIT_OFF_MPLAYER);
    return owner != NULL && !local_mp_is_local_mplayer(owner) &&
           owner == local_mp_find_mplayer(-1, owner[LMP_MP_OFF_PID]) &&
           *(const int64_t *)(owner + LMP_MP_OFF_USER_ID) < -1 &&
           *(const uint32_t *)(owner + LMP_MP_OFF_UNIT_EID) == eid;
}

static int32_t grant_drive_control(uint32_t eid)
{
    uint8_t *unit;
    const uint8_t *ground_model;

    if (eid == 0 || !custom_drive_active())
        return 0;
    unit = (uint8_t *)g_lmp_get_unit_by_eid(eid);
    ground_model = unit ? as_ground_model(unit) : NULL;
    if (ground_model == NULL ||
        *(const void *const *)(ground_model + g_lmp.ground_ai_move_system) == NULL ||
        !is_owned_slot_bot(unit, eid))
        return 0;

    log_line("local_mp: ground AI owns drive eid=%#lx", (unsigned long)eid);
    return 1;
}

static int read_uint(const void *blk, const char *key, uint32_t *out)
{
    const char *value = g_lmp_datablock_get_str(blk, key, "");
    char *end;
    unsigned long parsed;

    if (value == NULL || *value < '0' || *value > '9')
        return 0;
    errno = 0;
    parsed = strtoul(value, &end, 0);
    if (errno != 0 || *end != 0)
        return 0;
    *out = (uint32_t)parsed;
    return 1;
}

static int read_uint64(const void *blk, const char *key, uint64_t *out)
{
    const char *value = g_lmp_datablock_get_str(blk, key, "");
    char *end;
    unsigned long long parsed;

    if (value == NULL || *value < '0' || *value > '9')
        return 0;
    errno = 0;
    parsed = strtoull(value, &end, 0);
    if (errno != 0 || *end != 0)
        return 0;
    *out = (uint64_t)parsed;
    return 1;
}

static int is_slot_bot_agent(const void *agent)
{
    const uint8_t *mgr;
    uint32_t idx, count;
    uint8_t *const *units;
    const uint8_t *unit, *owner;

    if (agent == NULL || g_lmp.ground_ai_unit_mgr == NULL)
        return 0;
    mgr = *(const uint8_t *const *)g_lmp.ground_ai_unit_mgr;
    if (mgr == NULL)
        return 0;
    idx = *(const uint32_t *)((const uint8_t *)agent + g_lmp.ground_ai_agent_unit_idx);
    count = *(const uint32_t *)(mgr + g_lmp.ground_ai_unit_count);
    units = *(uint8_t *const *const *)(mgr + g_lmp.ground_ai_unit_array);
    if (units == NULL || idx >= count)
        return 0;
    unit = units[idx];
    if (unit == NULL)
        return 0;
    owner = *(const uint8_t *const *)(unit + LMP_UNIT_OFF_MPLAYER);
    return owner != NULL && !local_mp_is_local_mplayer(owner) &&
           *(const int64_t *)(owner + LMP_MP_OFF_USER_ID) < -1;
}

static void write_int_reply(void *blk, const char *name, int32_t value)
{
    if (blk == NULL || g_lmp.blk_set_int == NULL || g_lmp.blk_to_owned == NULL)
        return;
    if (*(const int32_t *)((const uint8_t *)blk + LMP_BLK_OFF_OWNED_STATE) != -1)
        ((GroundAiBlkToOwnedFn)g_lmp.blk_to_owned)(blk);
    ((GroundAiBlkSetIntFn)g_lmp.blk_set_int)(blk, name, &value);
}

static void write_pve_mode_flag(void *blk)
{
    int32_t pve = 0;

    if (g_local_mp_mission_settings != NULL && g_lmp_datablock_get_str != NULL) {
        const char *flag = g_lmp_datablock_get_str(
            g_local_mp_mission_settings + LMP_MIS_OFF_CUSTOM_BOTS, "wtoPveMode", "0");
        pve = (flag != NULL && strcmp(flag, "1") == 0) ? 1 : 0;
    }
    write_int_reply(blk, "pveMode", pve);
}

static void write_str_reply(void *blk, const char *name, const char *value)
{
    if (blk != NULL && g_lmp.blk_set_str != NULL && value != NULL)
        ((GroundAiBlkSetStrFn)g_lmp.blk_set_str)(blk, name, value);
}

/* Integer param of the customBots block, which the server writes as text. */
static int32_t custom_bots_int(const uint8_t *bots, const char *name, int32_t fallback)
{
    const char *text = g_lmp_datablock_get_str(bots, name, "");
    char *end;
    long value;

    if (text == NULL || text[0] == '\0')
        return fallback;
    value = strtol(text, &end, 10);
    return *end == '\0' && value >= 0 && value <= INT32_MAX ? (int32_t)value : fallback;
}

/*
 * The server's air-defence plan (customBots wtoAirDef*): which vehicles each team fields and how
 * many units open the battle with. The ground AI script spawns them as mission AI; only this
 * module can read MissionSettings, so the plan is handed over on request.
 */
static void write_air_def_plan(void *blk)
{
    const uint8_t *bots;

    if (blk == NULL || g_local_mp_mission_settings == NULL || g_lmp_datablock_get_str == NULL)
        return;
    bots = g_local_mp_mission_settings + LMP_MIS_OFF_CUSTOM_BOTS;
    write_str_reply(blk, "namesA", g_lmp_datablock_get_str(bots, "wtoAirDefNamesA", ""));
    write_str_reply(blk, "namesB", g_lmp_datablock_get_str(bots, "wtoAirDefNamesB", ""));
    write_int_reply(blk, "countA", custom_bots_int(bots, "wtoAirDefCountA", 0));
    write_int_reply(blk, "countB", custom_bots_int(bots, "wtoAirDefCountB", 0));
    write_int_reply(blk, "ticketCost", custom_bots_int(bots, "wtoAirDefTicketCost", 0));
}

/*
 * The server's ground-interceptor plans (customBots wtoInterceptCountA/B & wtoInterceptEntriesA/B,
 * plus legacy single-side wtoInterceptCount / wtoInterceptEntries): per-team fighter candidates and
 * their stock loadout presets, encoded as `name|preset|mod1,mod2;...`. Native only forwards them.
 */
static void write_intercept_plan(void *blk)
{
    const uint8_t *bots;

    if (blk == NULL || g_local_mp_mission_settings == NULL || g_lmp_datablock_get_str == NULL)
        return;
    bots = g_local_mp_mission_settings + LMP_MIS_OFF_CUSTOM_BOTS;
    write_int_reply(blk, "countA", custom_bots_int(bots, "wtoInterceptCountA", 0));
    write_str_reply(blk, "entriesA", g_lmp_datablock_get_str(bots, "wtoInterceptEntriesA", ""));
    write_int_reply(blk, "countB", custom_bots_int(bots, "wtoInterceptCountB", 0));
    write_str_reply(blk, "entriesB", g_lmp_datablock_get_str(bots, "wtoInterceptEntriesB", ""));
    write_int_reply(blk, "seadCountA", custom_bots_int(bots, "wtoSeadCountA", 0));
    write_str_reply(blk, "seadEntriesA", g_lmp_datablock_get_str(bots, "wtoSeadEntriesA", ""));
    write_int_reply(blk, "seadCountB", custom_bots_int(bots, "wtoSeadCountB", 0));
    write_str_reply(blk, "seadEntriesB", g_lmp_datablock_get_str(bots, "wtoSeadEntriesB", ""));
    write_int_reply(blk, "count", custom_bots_int(bots, "wtoInterceptCount", 0));
    write_str_reply(blk, "entries", g_lmp_datablock_get_str(bots, "wtoInterceptEntries", ""));
    // Level mapCoord rectangle `minX|maxX|minZ|maxZ`; empty means no explicit bounds were supplied.
    write_str_reply(blk, "airBounds", g_lmp_datablock_get_str(bots, "wtoAirBounds", ""));
}

/* Maps WeaponTriggerGroups to WeaponController::guidanceLocks slot index (0..5). */
static int guidance_lock_slot(uint32_t group)
{
    switch (group) {
    case 0: return 0; /* TRIGGER_GROUP_PRIMARY */
    case 1: return 1; /* TRIGGER_GROUP_SECONDARY */
    case 4: return 2; /* TRIGGER_GROUP_SPECIAL_GUN */
    case 7: return 3; /* TRIGGER_GROUP_ROCKETS */
    case 8: return 4; /* TRIGGER_GROUP_ROCKETS_SECONDARY */
    case 9: return 5; /* TRIGGER_GROUP_ROCKETS_TERTIARY */
    default: return -1;
    }
}

uint8_t *local_mp_ground_ai_owned_weapon(uint32_t eid, uint8_t **ground_model)
{
    *ground_model = NULL;
    if (eid == 0 || as_ground_model == NULL || g_lmp_get_unit_by_eid == NULL || !local_mp_is_host())
        return NULL;
    uint8_t *unit = (uint8_t *)g_lmp_get_unit_by_eid(eid);
    uint8_t *gm = unit ? as_ground_model(unit) : NULL;
    if (gm == NULL || !is_owned_slot_bot(unit, eid))
        return NULL;
    *ground_model = gm;
    return *(uint8_t **)(gm + g_lmp.ground_ai_unit_weap);
}

static uint8_t *guidance_seeker(const uint8_t *weap, uint32_t group, int *lock_index)
{
    int slot;
    size_t stride;

    if (weap == NULL)
        return NULL;
    if (g_lmp.ground_ai_guidance_locks_map != 0) {
        const int16_t *slots;
        const uint8_t *locks;
        uint32_t count = *(const uint32_t *)(weap + g_lmp.ground_ai_guidance_locks_count);

        if (group >= count)
            return NULL;
        slots = *(const int16_t *const *)(weap + g_lmp.ground_ai_guidance_locks_map);
        if (slots == NULL)
            return NULL;
        slot = slots[group];
        if (slot < 0 || slot > 7)
            return NULL;
        locks = *(const uint8_t *const *)(weap + g_lmp.ground_ai_guidance_locks);
        if (locks == NULL)
            return NULL;
        *lock_index = slot;
        return *(uint8_t *const *)(locks + (size_t)slot * g_lmp.ground_ai_guidance_locks_stride);
    }
    slot = guidance_lock_slot(group);
    if (slot < 0 || g_lmp.ground_ai_guidance_locks_slot1 <= g_lmp.ground_ai_guidance_locks)
        return NULL;
    stride = g_lmp.ground_ai_guidance_locks_slot1 - g_lmp.ground_ai_guidance_locks;
    *lock_index = (int)group;
    return *(uint8_t *const *)(weap + g_lmp.ground_ai_guidance_locks + (size_t)slot * stride);
}

int local_mp_ground_ai_is_tracking(const uint8_t *controller, uint32_t group)
{
    enum { RESULT_TRACKING = 0x40 }; /* Native GuidanceLockResult. */
    int lock_index;
    const uint8_t *seeker = guidance_seeker(controller, group, &lock_index);
    return seeker != NULL &&
           *(const int32_t *)(seeker + g_lmp.ground_ai_guidance_lock_result) == RESULT_TRACKING;
}

/*
 * Native ATGM seeker lock-on & status bridge ("wtoAtgmLock") for bot ground models.
 *
 * WeaponController::updateGunsAndCannons calls GuidanceLock::toggleLock on the next tick strictly
 * on a 0 -> 1 rising edge of GroundModel's IWeaponControl (lock_on_prev[group], lock_on_req[group])
 * bytes, then syncs lock_on_prev = lock_on_req. Writing prev=0, req=1 directly guarantees a single
 * rising edge on the exact requested trigger group without GroundModel::onCmdLockOn's fireType
 * gate or GroundModel::setLockOn's slot-selection and two-tick falling-edge quirks.
 */
static void handle_atgm_lock(void *blk)
{
    uint32_t eid = 0, group = 0, lifetime_ms = 0;
    int want = -1;
    const char *want_str;
    uint8_t *gm, *weap, *gl;
    int32_t state;
    int lock_index;

    if (blk == NULL)
        return;
    if (!read_uint(blk, "eid", &eid) || !read_uint(blk, "group", &group)) {
        write_int_reply(blk, "state", -1);
        return;
    }
    if (read_uint(blk, "launchForMs", &lifetime_ms)) {
        uint64_t trigger_mask = 0;
        if (!read_uint64(blk, "triggers", &trigger_mask) || trigger_mask == 0)
            trigger_mask = group < 64u ? (UINT64_C(1) << group) : 0;
        write_int_reply(blk, "queued",
            local_mp_queue_atgm_launch(eid, group, trigger_mask, lifetime_ms));
        return;
    }
    weap = local_mp_ground_ai_owned_weapon(eid, &gm);
    gl = guidance_seeker(weap, group, &lock_index);
    if (gl == NULL) {
        write_int_reply(blk, "state", -1);
        return;
    }

    want_str = g_lmp_datablock_get_str(blk, "want", "");
    if (want_str != NULL) {
        if (strcmp(want_str, "1") == 0)
            want = 1;
        else if (strcmp(want_str, "0") == 0)
            want = 0;
    }

    state = *(int32_t *)(gl + g_lmp.ground_ai_guidance_lock_result);
    if (want == 0)
        local_mp_cancel_atgm_launch(eid, group);
    if ((want == 1 && state == 0) || (want == 0 && state > 0)) {
        gm[g_lmp.ground_ai_lock_on_prev + lock_index] = 0;
        gm[g_lmp.ground_ai_lock_on_req + lock_index] = 1;
    }

    state = *(int32_t *)(gl + g_lmp.ground_ai_guidance_lock_result);
    write_int_reply(blk, "state", state);
}

static uint8_t __fastcall hook_drive_to_pos_update(void *node, void *agent, float dt)
{
    /* Keep the BehTree object initialized on the unit so vehicle physics steps normally,
     * short-circuiting stock driveToPos only for MPlayer slot bots. Non-MPlayer mission AI
     * units (such as Ground Assault enemy tank waves) keep running stock mission movement. */
    if (custom_drive_active() && is_slot_bot_agent(agent))
        return 1;
    return orig_drive_to_pos_update(node, agent, dt);
}

static void __fastcall hook_mission_action(const char *name, const void *blk)
{
    uint32_t eid = 0, own = 0;

    if (name != NULL && strcmp(name, SCRIPT_READY_ACTION) == 0) {
        if (blk != NULL) {
            local_mp_ground_aim_reset();
            read_uint(blk, "customDrive", &own);
            LONG active = own != 0;
            LONG prev = InterlockedExchange(&g_script_owns_movement, active);
            if (prev != active) {
                log_line("local_mp: ground AI script ready (ownMovement=%u; stock tankBot %s)",
                    (unsigned)(own ? 1 : 0), own ? "disabled" : "kept");
            }
            write_pve_mode_flag((void *)blk);
        }
        return;
    }
    if (name != NULL && strcmp(name, NAV_ACTION) == 0) {
        /* The script's request block doubles as the reply (local_mp_nav.c). */
        local_mp_nav_request((void *)blk);
        return;
    }
    if (name != NULL && strcmp(name, AIM_ACTION) == 0) {
        uint32_t index;
        if (blk != NULL && read_uint(blk, "index", &index) && read_uint(blk, "eid", &eid))
            write_int_reply((void *)blk, "stepped", local_mp_ground_aim_request(blk, index, eid));
        return;
    }
    if (name != NULL && strcmp(name, ATGM_LOCK_ACTION) == 0) {
        handle_atgm_lock((void *)blk);
        return;
    }
    if (name != NULL && strcmp(name, AIR_DEF_PLAN_ACTION) == 0) {
        write_air_def_plan((void *)blk);
        return;
    }
    if (name != NULL && strcmp(name, INTERCEPT_PLAN_ACTION) == 0) {
        write_intercept_plan((void *)blk);
        return;
    }
    if (name == NULL || strcmp(name, DRIVE_CONTROL_ACTION) != 0) {
        orig_mission_action(name, blk);
        return;
    }
    if (blk != NULL && read_uint(blk, "eid", &eid))
        write_int_reply((void *)blk, "ownsDrive", grant_drive_control(eid));
}

void local_mp_ground_ai_update(void)
{
    if (orig_mission_action != NULL && !local_mp_is_host())
        local_mp_nav_session_ended();
}

int install_local_mp_ground_ai_hooks(void)
{
    LocalMpHookSpec hooks[] = {
        { "das_call_mission_action", g_lmp.ground_ai_mission_action, (void *)&hook_mission_action, (void **)&orig_mission_action },
        { "drive_to_pos_update", g_lmp.ground_ai_drive_to_pos_update, (void *)&hook_drive_to_pos_update, (void **)&orig_drive_to_pos_update },
    };

    as_ground_model = (AsGroundModelFn)g_lmp.ground_ai_as_ground_model;
    return local_mp_queue_hooks("local_mp_ground_ai", hooks, sizeof(hooks) / sizeof(hooks[0]));
}
