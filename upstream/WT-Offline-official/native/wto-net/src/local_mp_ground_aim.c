/* Step scripted mounts with the game's per-turret actuator. This call never fires a weapon. */
#include "hook_config.h"
#include "local_mp_internal.h"
#include "local_mp_offsets.h"

#include <errno.h>
#include <math.h>
#include <stdlib.h>
#include <string.h>

/* The script's bot array and the width of its mount mask. */
enum { AIM_SLOTS = 64, AIM_MOUNTS = 64 };

typedef uint8_t (__fastcall *TurretStepFn)(uint8_t *controller, uint8_t *mount,
    uint64_t speeds, uint64_t accelerations, float dt, uint32_t index,
    float speed_scale, uint8_t use_override, const float *override_point);

typedef struct AimSlot {
    uint8_t *controller;
    uint32_t eid;
    float frame_time;
    uint64_t mounts;
    uint64_t aligned;
} AimSlot;

static TurretStepFn stock_turret_step;
static SRWLOCK aim_lock = SRWLOCK_INIT;
static AimSlot aim_slots[AIM_SLOTS];

static uint64_t pack_axes(float yaw, float pitch)
{
    float axes[] = { yaw, pitch };
    uint64_t packed;
    memcpy(&packed, axes, sizeof(packed));
    return packed;
}

static int get_mount_drive(const uint8_t *mount, uint64_t *speeds, uint64_t *accels)
{
    const uint8_t *app = *(const uint8_t *const *)g_lmp.ground_aim_app;
    if (app == NULL)
        return 0;
    float default_speed = *(const float *)(app + g_lmp.ground_aim_default_speed);
    float default_accel = *(const float *)g_lmp.ground_aim_default_accel;
    float yaw_speed = *(const float *)(mount + g_lmp.ground_aim_yaw_speed);
    float pitch_speed = *(const float *)(mount + g_lmp.ground_aim_pitch_speed);
    float yaw_accel = *(const float *)(mount + g_lmp.ground_aim_yaw_accel);
    float pitch_accel = *(const float *)(mount + g_lmp.ground_aim_pitch_accel);
    yaw_speed = yaw_speed < 0.0f ? default_speed : yaw_speed;
    pitch_speed = pitch_speed < 0.0f ? default_speed : pitch_speed;
    yaw_accel = yaw_accel > 0.0f ? yaw_accel : default_accel;
    pitch_accel = pitch_accel > 0.0f ? pitch_accel : default_accel;
    if (!isfinite(yaw_speed) || yaw_speed < 0.0f || !isfinite(pitch_speed) || pitch_speed < 0.0f ||
        !isfinite(yaw_accel) || yaw_accel <= 0.0f || !isfinite(pitch_accel) || pitch_accel <= 0.0f)
        return 0;
    *speeds = pack_axes(yaw_speed, pitch_speed);
    *accels = pack_axes(yaw_accel, pitch_accel);
    return 1;
}

static int find_owned_mount(uint8_t *controller, uint32_t index, uint8_t *aligned)
{
    if (index >= AIM_MOUNTS || !local_mp_is_host())
        return 0;
    uint64_t bit = UINT64_C(1) << index;
    AimSlot slot = { 0 };
    AcquireSRWLockShared(&aim_lock);
    for (uint32_t i = 0; i < AIM_SLOTS; ++i) {
        if (aim_slots[i].controller == controller && (aim_slots[i].mounts & bit) != 0) {
            slot = aim_slots[i];
            break;
        }
    }
    ReleaseSRWLockShared(&aim_lock);
    uint8_t *model;
    if (slot.eid == 0 || local_mp_ground_ai_owned_weapon(slot.eid, &model) != controller)
        return 0;
    *aligned = (slot.aligned & bit) != 0;
    return 1;
}

static uint8_t __fastcall hook_turret_step(uint8_t *controller, uint8_t *mount,
    uint64_t speeds, uint64_t accels, float dt, uint32_t index, float scale,
    uint8_t use_override, const float *point)
{
    uint8_t aligned;
    /* Zero-time engine calls also initialise mounts when the unit spawns. */
    if (dt > 0.0f && find_owned_mount(controller, index, &aligned))
        return aligned;
    return stock_turret_step(controller, mount, speeds, accels, dt, index, scale, use_override, point);
}

static void release_aim_slot(uint32_t index, uint32_t eid)
{
    AcquireSRWLockExclusive(&aim_lock);
    if (aim_slots[index].eid == eid)
        aim_slots[index] = (AimSlot){ 0 };
    ReleaseSRWLockExclusive(&aim_lock);
}

void local_mp_ground_aim_reset(void)
{
    AcquireSRWLockExclusive(&aim_lock);
    memset(aim_slots, 0, sizeof(aim_slots));
    ReleaseSRWLockExclusive(&aim_lock);
}

static void step_mounts(uint8_t *controller, uint8_t *turrets, float dt, AimSlot *slot)
{
    for (uint32_t index = 0; index < AIM_MOUNTS; ++index) {
        uint64_t bit = UINT64_C(1) << index;
        if ((slot->mounts & bit) == 0)
            continue;
        uint8_t *mount = turrets + index * g_lmp.ground_aim_turret_stride;
        uint64_t speeds, accels;
        if (!get_mount_drive(mount, &speeds, &accels)) {
            slot->mounts &= ~bit;
            continue;
        }
        /* Stock explicit-drive arguments use unit speed scale and no override point. */
        if (stock_turret_step(controller, mount, speeds, accels, dt, index, 1.0f, 0,
                              (const float *)g_lmp.ground_aim_zero_point))
            slot->aligned |= bit;
    }
}

static int step_ground_aim(uint32_t index, uint32_t eid, float frame_time, float dt, uint64_t mounts)
{
    if (index >= AIM_SLOTS || stock_turret_step == NULL)
        return 0;
    if (mounts == 0 || !isfinite(frame_time) || !isfinite(dt) || dt <= 0.0f) {
        release_aim_slot(index, eid);
        return 0;
    }
    uint8_t *model;
    uint8_t *controller = local_mp_ground_ai_owned_weapon(eid, &model);
    uint8_t *turrets = controller != NULL ? *(uint8_t **)(controller + g_lmp.ground_aim_turret_items) : NULL;
    int32_t count = controller != NULL ? *(int32_t *)(controller + g_lmp.ground_aim_turret_count) : 0;
    if (turrets == NULL || count <= 0) {
        release_aim_slot(index, eid);
        return 0;
    }
    if (count < AIM_MOUNTS)
        mounts &= (UINT64_C(1) << (uint32_t)count) - 1;

    AcquireSRWLockExclusive(&aim_lock);
    AimSlot previous = aim_slots[index];
    if (previous.controller == controller && previous.eid == eid && previous.frame_time == frame_time) {
        ReleaseSRWLockExclusive(&aim_lock);
        return previous.mounts != 0;
    }
    AimSlot slot = { controller, eid, frame_time, mounts, 0 };
    aim_slots[index] = slot;
    ReleaseSRWLockExclusive(&aim_lock);

    step_mounts(controller, turrets, dt, &slot);
    AcquireSRWLockExclusive(&aim_lock);
    if (aim_slots[index].controller == controller && aim_slots[index].eid == eid && aim_slots[index].frame_time == frame_time)
        aim_slots[index] = slot;
    ReleaseSRWLockExclusive(&aim_lock);
    return slot.mounts != 0;
}

static uint64_t read_mount_mask(const void *blk)
{
    const char *value = g_lmp_datablock_get_str(blk, "mounts", "");
    char *end;
    if (value == NULL || *value < '0' || *value > '9')
        return 0;
    errno = 0;
    unsigned long long mask = strtoull(value, &end, 0);
    return errno == 0 && *end == 0 ? (uint64_t)mask : 0;
}

int local_mp_ground_aim_request(const void *blk, uint32_t index, uint32_t eid)
{
    const char *time = g_lmp_datablock_get_str(blk, "time", "0");
    const char *delta = g_lmp_datablock_get_str(blk, "dt", "0");
    uint64_t mask = read_mount_mask(blk);
    char *time_end, *delta_end;
    float frame_time = strtof(time != NULL ? time : "", &time_end);
    float dt = strtof(delta != NULL ? delta : "", &delta_end);
    if (time == NULL || time_end == time || *time_end != 0 ||
        delta == NULL || delta_end == delta || *delta_end != 0)
        mask = 0;
    return step_ground_aim(index, eid, frame_time, dt, mask);
}

int install_local_mp_ground_aim_hooks(void)
{
    LocalMpHookSpec hook = {
        "WeaponController stock turret step",
        g_lmp.ground_aim_step,
        (void *)&hook_turret_step,
        (void **)&stock_turret_step,
    };
    return local_mp_queue_hooks("local_mp_ground_aim", &hook, 1);
}
