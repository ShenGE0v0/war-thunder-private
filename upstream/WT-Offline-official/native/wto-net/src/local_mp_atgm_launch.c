/* Pulse only the original fire inputs of the approved LocalMP optical launchers. */
#include "hook_config.h"
#include "local_mp_internal.h"
#include "local_mp_offsets.h"

#include <string.h>

#define MAX_FIRE_TRIGGERS 64u
#define GUIDANCE_GROUPS 6u
#define MAX_PENDING_LAUNCHES 64u

typedef void (__fastcall *UpdateWeaponsFn)(
    uint8_t *controller, uintptr_t mode, float previous_time, float current_time, uint8_t active);

typedef struct AtgmLaunch {
    uint8_t *controller;
    ULONGLONG expires;
    uint64_t trigger_mask;
    uint32_t eid;
    uint32_t group;
} AtgmLaunch;

static UpdateWeaponsFn orig_update_weapons;
static SRWLOCK launch_lock = SRWLOCK_INIT;
static AtgmLaunch launches[MAX_PENDING_LAUNCHES];
static size_t launch_count;

static uint8_t *trigger_flags(uint8_t *model, uint32_t *count)
{
    if (model == NULL) {
        *count = 0;
        return NULL;
    }
    uint8_t *vector = model + g_lmp.atgm_ground_fire_flags;
    *count = *(const uint32_t *)(vector + LMP_TAB_OFF_COUNT);
    if (*count > MAX_FIRE_TRIGGERS)
        *count = MAX_FIRE_TRIGGERS;
    return *(uint8_t **)(vector + LMP_TAB_OFF_DATA);
}

static uint64_t valid_trigger_mask(uint32_t count)
{
    if (count == 0)
        return 0;
    if (count >= MAX_FIRE_TRIGGERS)
        return ~UINT64_C(0);
    return (UINT64_C(1) << count) - 1;
}

static void drop_expired(ULONGLONG now)
{
    for (size_t i = 0; i < launch_count; ) {
        if (launches[i].expires <= now)
            launches[i] = launches[--launch_count];
        else
            ++i;
    }
}

int local_mp_queue_atgm_launch(uint32_t eid, uint32_t group, uint64_t trigger_mask, uint32_t lifetime_ms)
{
    uint8_t *model;
    uint32_t count;
    if (orig_update_weapons == NULL || lifetime_ms == 0 || trigger_mask == 0 || group >= MAX_FIRE_TRIGGERS)
        return 0;
    uint8_t *controller = local_mp_ground_ai_owned_weapon(eid, &model);
    if (controller == NULL || !local_mp_ground_ai_is_tracking(controller, group) ||
        trigger_flags(model, &count) == NULL)
        return 0;
    trigger_mask &= valid_trigger_mask(count);
    if (trigger_mask == 0)
        return 0;

    ULONGLONG now = GetTickCount64();
    AcquireSRWLockExclusive(&launch_lock);
    drop_expired(now);
    size_t index = 0;
    while (index < launch_count && (launches[index].eid != eid || launches[index].group != group))
        ++index;
    if (index == MAX_PENDING_LAUNCHES) {
        ReleaseSRWLockExclusive(&launch_lock);
        return 0;
    }
    AtgmLaunch launch = { controller, now + lifetime_ms, trigger_mask, eid, group };
    launches[index] = launch;
    if (index == launch_count)
        ++launch_count;
    ReleaseSRWLockExclusive(&launch_lock);
    return 1;
}

void local_mp_cancel_atgm_launch(uint32_t eid, uint32_t group)
{
    AcquireSRWLockExclusive(&launch_lock);
    for (size_t i = 0; i < launch_count; ++i) {
        if (launches[i].eid == eid && launches[i].group == group) {
            launches[i] = launches[--launch_count];
            break;
        }
    }
    ReleaseSRWLockExclusive(&launch_lock);
}

static size_t take_launches(uint8_t *controller, AtgmLaunch ready[GUIDANCE_GROUPS])
{
    size_t taken = 0;
    AcquireSRWLockExclusive(&launch_lock);
    if (launch_count != 0)
        drop_expired(GetTickCount64());
    for (size_t i = 0; i < launch_count; ) {
        if (launches[i].controller != controller) {
            ++i;
            continue;
        }
        if (taken < GUIDANCE_GROUPS)
            ready[taken++] = launches[i];
        launches[i] = launches[--launch_count];
    }
    ReleaseSRWLockExclusive(&launch_lock);
    return taken;
}

static uint64_t pulse_launches(uint8_t *controller, uint32_t eid, const AtgmLaunch *ready,
                               size_t ready_count, uint8_t **original_flags)
{
    uint8_t *model;
    uint32_t count;
    *original_flags = NULL;
    if (local_mp_ground_ai_owned_weapon(eid, &model) != controller)
        return 0;
    uint8_t *flags = trigger_flags(model, &count);
    if (flags == NULL)
        return 0;
    *original_flags = flags;

    uint64_t pulsed = 0;
    uint64_t valid = valid_trigger_mask(count);
    for (size_t i = 0; i < ready_count; ++i) {
        if (ready[i].eid != eid || !local_mp_ground_ai_is_tracking(controller, ready[i].group))
            continue;
        uint64_t mask = ready[i].trigger_mask & valid;
        for (uint32_t trigger = 0; trigger < count; ++trigger) {
            uint64_t bit = UINT64_C(1) << trigger;
            if ((mask & bit) != 0 && flags[trigger] == 0) {
                flags[trigger] = 1;
                pulsed |= bit;
            }
        }
    }
    return pulsed;
}

static void release_pulses(uint8_t *controller, uint32_t eid, uint8_t *original_flags, uint64_t pulsed)
{
    uint8_t *model;
    uint32_t count;
    if (local_mp_ground_ai_owned_weapon(eid, &model) != controller)
        return;
    uint8_t *flags = trigger_flags(model, &count);
    if (flags != original_flags)
        return;
    for (uint32_t trigger = 0; trigger < count; ++trigger) {
        if ((pulsed & (UINT64_C(1) << trigger)) != 0)
            flags[trigger] = 0;
    }
}

static void __fastcall hook_update_weapons(
    uint8_t *controller, uintptr_t mode, float previous_time, float current_time, uint8_t active)
{
    if (active == 0) {
        orig_update_weapons(controller, mode, previous_time, current_time, active);
        return;
    }
    AtgmLaunch ready[GUIDANCE_GROUPS];
    size_t count = take_launches(controller, ready);
    uint8_t *flags = NULL;
    uint32_t eid = count != 0 ? ready[0].eid : 0;
    uint64_t pulsed = count != 0 ? pulse_launches(controller, eid, ready, count, &flags) : 0;
    orig_update_weapons(controller, mode, previous_time, current_time, active);
    if (pulsed != 0) {
        release_pulses(controller, eid, flags, pulsed);
        log_line("local_mp: optical missile stock trigger eid=0x%lx triggers=0x%llx",
                 (unsigned long)eid, (unsigned long long)pulsed);
    }
}

int install_local_mp_atgm_launch_hooks(void)
{
    const uint8_t *thunk = g_lmp.atgm_weapon_update_thunk;
    if (thunk == NULL || thunk[0] != 0xe9 || g_lmp.atgm_ground_fire_flags == 0)
        return 0;
    int32_t relative;
    memcpy(&relative, thunk + 1, sizeof(relative));
    LocalMpHookSpec hook = {
        "WeaponController::updateGunsAndCannons",
        (void *)(thunk + 5 + relative),
        (void *)&hook_update_weapons,
        (void **)&orig_update_weapons,
    };
    return local_mp_queue_hooks("local_mp_atgm_launch", &hook, 1);
}
