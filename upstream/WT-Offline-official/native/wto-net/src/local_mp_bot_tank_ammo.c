/* Apply bot ammunition overrides while preserving stock entries for other weapons. */
#include "hook_config.h"
#include "local_mp_internal.h"
#include "local_mp_offsets.h"

#include <stdio.h>
#include <stdlib.h>
#include <string.h>

typedef struct ReflBulletEntry {
    const char *weapon_name;
    const char *bullet_mod;
    uint16_t count;
    uint8_t trigger_group;
    uint8_t pad[5];
} ReflBulletEntry;

C_ASSERT(sizeof(ReflBulletEntry) == 24);

enum { REFL_BULLETS_PER_WEAPON = 2, REFL_ANY_TRIGGER = 0xff, REFL_SECONDARY_TRIGGER = 1 };

typedef struct BotWeaponAmmo {
    char weapon[96];
    char mods[REFL_BULLETS_PER_WEAPON][96];
} BotWeaponAmmo;

typedef void (__fastcall *BulletSetVecAssignFn)(void *dst_vec, const void *first, const void *last);

static int is_bot_unit(const uint8_t *unit)
{
    const uint8_t *owner = *(const uint8_t *const *)(unit + LMP_UNIT_OFF_MPLAYER);
    return owner != NULL && !local_mp_is_local_mplayer(owner) &&
           *(const int64_t *)(owner + LMP_MP_OFF_USER_ID) < -1;
}

static int parse_pair(const char *start, const char *end, char *mod, size_t size, uint16_t *count)
{
    const char *colon = memchr(start, ':', (size_t)(end - start));
    char *number_end;
    unsigned long value;
    if (colon == NULL || (size_t)(colon - start) >= size || colon + 1 == end)
        return 0;
    value = strtoul(colon + 1, &number_end, 10);
    if (number_end != end || value == 0 || value > 0xfffeu)
        return 0;
    memcpy(mod, start, (size_t)(colon - start));
    mod[colon - start] = '\0';
    *count = (uint16_t)value;
    return 1;
}

static size_t read_weapon_ammo(const char *name, const char *key_prefix, uint8_t group,
                               BotWeaponAmmo *storage, ReflBulletEntry *entries)
{
    char key[128];
    int length = snprintf(key, sizeof(key), "%s_%s", key_prefix, name);
    if (length < 0 || (size_t)length >= sizeof(key))
        return 0;
    const void *bots = g_local_mp_mission_settings + LMP_MIS_OFF_CUSTOM_BOTS;
    const char *spec = g_lmp_datablock_get_str(bots, key, "");
    const char *bar = spec ? strchr(spec, '|') : NULL;
    if (bar == NULL || bar == spec || (size_t)(bar - spec) >= sizeof(storage->weapon))
        return 0;
    memcpy(storage->weapon, spec, (size_t)(bar - spec));
    storage->weapon[bar - spec] = '\0';
    size_t count = 0;
    for (const char *start = bar + 1; count < REFL_BULLETS_PER_WEAPON; ) {
        const char *next = strchr(start, '|');
        const char *end = next ? next : start + strlen(start);
        if (!parse_pair(start, end, storage->mods[count], sizeof(storage->mods[count]), &entries[count].count))
            return 0;
        entries[count].weapon_name = storage->weapon;
        entries[count].bullet_mod = storage->mods[count];
        entries[count].trigger_group = group;
        ++count;
        if (next == NULL)
            return count;
        start = next + 1;
    }
    return 0;
}

static int replaces_weapon(const ReflBulletEntry *stock, const ReflBulletEntry *overrides, size_t count)
{
    if (stock->weapon_name == NULL)
        return 0;
    for (size_t i = 0; i < count; ++i) {
        uint8_t group = overrides[i].trigger_group;
        if ((group == REFL_ANY_TRIGGER || stock->trigger_group == REFL_ANY_TRIGGER || group == stock->trigger_group) &&
            _stricmp(stock->weapon_name, overrides[i].weapon_name) == 0)
            return 1;
    }
    return 0;
}

static int merge_ammo(uint8_t *vec, const ReflBulletEntry *overrides, size_t count)
{
    BulletSetVecAssignFn assign = (BulletSetVecAssignFn)g_lmp.bullet_vec_assign;
    uint32_t stock_count = *(const uint32_t *)(vec + LMP_TAB_OFF_COUNT);
    if (stock_count == 0) {
        assign(vec, overrides, overrides + count);
        return 1;
    }
    const ReflBulletEntry *stock = *(const ReflBulletEntry *const *)(vec + LMP_TAB_OFF_DATA);
    if (stock == NULL || stock_count > *(const uint32_t *)(vec + LMP_TAB_OFF_CAPACITY))
        return 0;
    ReflBulletEntry *merged = calloc((size_t)stock_count + count, sizeof(*merged));
    if (merged == NULL)
        return 0;
    size_t kept = 0;
    int success = 1;
    for (uint32_t i = 0; i < stock_count; ++i) {
        if (replaces_weapon(&stock[i], overrides, count))
            continue;
        /* Assignment can destroy the original entries before copying the new range. */
        ReflBulletEntry *copy = &merged[kept++];
        *copy = stock[i];
        copy->weapon_name = stock[i].weapon_name ? _strdup(stock[i].weapon_name) : NULL;
        copy->bullet_mod = stock[i].bullet_mod ? _strdup(stock[i].bullet_mod) : NULL;
        if ((stock[i].weapon_name && !copy->weapon_name) || (stock[i].bullet_mod && !copy->bullet_mod)) {
            success = 0;
            break;
        }
    }
    if (success) {
        memcpy(merged + kept, overrides, count * sizeof(*merged));
        assign(vec, merged, merged + kept + count);
    }
    for (size_t i = 0; i < kept; ++i) {
        free((void *)merged[i].weapon_name);
        free((void *)merged[i].bullet_mod);
    }
    free(merged);
    return success;
}

void local_mp_apply_bot_tank_ammo(const uint8_t *unit, uint8_t *refl)
{
    if (!g_local_mp_mission_settings || !g_lmp_datablock_get_str)
        return;
    const char *name = *(const char *const *)(refl + LMP_REFL_OFF_UNIT_NAME);
    if (name == NULL || *name == '\0')
        return;
    {
        const uint8_t *probe_owner = *(const uint8_t *const *)(unit + LMP_UNIT_OFF_MPLAYER);
        log_line("local_mp: tank ammo probe unit='%s' owner=%p local=%d uid=%lld", name, (const void *)probe_owner,
                 probe_owner ? local_mp_is_local_mplayer(probe_owner) : -1,
                 probe_owner ? (long long)*(const int64_t *)(probe_owner + LMP_MP_OFF_USER_ID) : 0ll);
    }
    if (!is_bot_unit(unit))
        return;
    if (strncmp(name, "tankModels/", 11) == 0)
        name += 11;

    BotWeaponAmmo primary, secondary;
    ReflBulletEntry entries[2 * REFL_BULLETS_PER_WEAPON] = {0};
    size_t main = read_weapon_ammo(name, "wtoAmmo", REFL_ANY_TRIGGER, &primary, entries);
    size_t aux = read_weapon_ammo(name, "wtoSecondaryAmmo", REFL_SECONDARY_TRIGGER, &secondary, entries + main);
    if (main + aux > 0 && merge_ammo(refl + LMP_REFL_OFF_BULLETS_VEC, entries, main + aux))
        log_line("local_mp: bot tank ammo unit='%s' entries=%zu primary=%zu secondary=%zu", name, main + aux, main, aux);
}
