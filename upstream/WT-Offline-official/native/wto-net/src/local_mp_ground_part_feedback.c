/* Keep the source player of ground part damage until the stock HUD callback runs. */
#include "local_mp_internal.h"
#include "local_mp_values.h"
#include "hook_config.h"

#include <windows.h>

typedef void (__fastcall *ApplyPartDamageFn)(
    const uint8_t *victim, void *damage, const uint8_t *source, uint32_t flags);
typedef void (__fastcall *ShowPartDamageFn)(
    const uint8_t *victim, int32_t part, float damage, float health, uint16_t damage_type);

typedef struct PartDamageSource {
    const uint8_t *victim;
    uint8_t pid;
} PartDamageSource;

static __declspec(thread) const PartDamageSource *active_source;
static ApplyPartDamageFn original_apply_part_damage;
static ShowPartDamageFn original_show_part_damage;
static LONG rejected_direct_feedback_logged;

static void __fastcall hook_apply_part_damage(
    const uint8_t *victim, void *damage, const uint8_t *source, uint32_t flags)
{
    const PartDamageSource *previous = active_source;
    PartDamageSource current;

    active_source = NULL;
    if (source != NULL && local_mp_is_host()) {
        current.victim = victim;
        current.pid = source[g_lmp.ground_part_damage_source_pid];
        active_source = &current;
    }
    original_apply_part_damage(victim, damage, source, flags);
    active_source = previous;
}

static void __fastcall hook_show_part_damage(
    const uint8_t *victim, int32_t part, float damage, float health, uint16_t damage_type)
{
    const PartDamageSource *source = active_source;
    if (local_mp_is_host() &&
        (source == NULL || source->victim != victim || !local_mp_is_view_recipient(source->pid))) {
        if (InterlockedExchange(&rejected_direct_feedback_logged, 1) == 0) {
            if (source != NULL && source->victim == victim)
                log_line("local_mp: dropped direct ground part feedback for non-local pid %u", (unsigned)source->pid);
            else
                log_line("local_mp: dropped direct ground part feedback without matching damage source");
        }
        return;
    }
    original_show_part_damage(victim, part, damage, health, damage_type);
}

int install_local_mp_ground_part_feedback_hooks(void)
{
    if (!local_mp_damage_notifications_ready())
        return 0;

    const LocalMpHookSpec hooks[] = {
        { "apply_part_damage", g_lmp.apply_part_damage, (void *)&hook_apply_part_damage, (void **)&original_apply_part_damage },
        { "show_ground_part_damage", g_lmp.show_ground_part_damage, (void *)&hook_show_part_damage, (void **)&original_show_part_damage },
    };
    return local_mp_queue_hooks("local_mp_ground_part_feedback", hooks, sizeof(hooks) / sizeof(hooks[0]));
}
