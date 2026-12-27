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

/* ChangeUnitReflection.bullets (+0x190) is eastl::vector<ReflBulletEntry>, not dag::Vector. */
typedef struct ReflBulletVec {
    const ReflBulletEntry *begin;
    const ReflBulletEntry *end;
    const ReflBulletEntry *cap_end;
} ReflBulletVec;

enum {
    REFL_BULLETS_PER_WEAPON = 2,
    REFL_TANK_BULLET_SLOTS = 6,
    REFL_ANY_TRIGGER = 0xff,
    REFL_SECONDARY_TRIGGER = 1
};

typedef struct BotWeaponAmmo {
    char weapon[96];
    char mods[REFL_BULLETS_PER_WEAPON][96];
} BotWeaponAmmo;

typedef void (__fastcall *BulletSetVecAssignFn)(void *dst_vec, const void *first, const void *last);
typedef uint64_t (__fastcall *StrHashFnv1Fn)(const char *str, size_t len);
typedef int32_t (__fastcall *NameMapAddNameIdFn)(void *map, const char *str, size_t len, uint64_t hash);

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
        /* War Thunder tank reflection slots always store weapon_name = "" with trigger_group = 0xff. */
        entries[count].weapon_name = "";
        entries[count].bullet_mod = storage->mods[count];
        entries[count].trigger_group = group;
        ++count;
        if (next == NULL)
            return count;
        start = next + 1;
    }
    return 0;
}

static int replaces_weapon(const ReflBulletEntry *stock, const char *const *weapon_names, size_t weapon_count)
{
    /* Empty weapon_name slots are War Thunder's 6-slot tank ammo table. */
    if (stock->weapon_name == NULL || stock->weapon_name[0] == '\0')
        return 1;
    for (size_t i = 0; i < weapon_count; ++i) {
        if (weapon_names[i] != NULL && weapon_names[i][0] != '\0' &&
            _stricmp(stock->weapon_name, weapon_names[i]) == 0)
            return 1;
    }
    return 0;
}

static int merge_ammo(uint8_t *vec_raw, const ReflBulletEntry *overrides, size_t count,
                      const char *const *weapon_names, size_t weapon_count)
{
    BulletSetVecAssignFn assign = (BulletSetVecAssignFn)g_lmp.bullet_vec_assign;
    const ReflBulletVec *vec = (const ReflBulletVec *)vec_raw;
    size_t stock_count = 0;
    const ReflBulletEntry *stock = NULL;

    if (vec->begin != NULL && vec->end != vec->begin) {
        if (vec->end < vec->begin || vec->cap_end < vec->end)
            return 0;
        size_t byte_len = (size_t)((const uint8_t *)vec->end - (const uint8_t *)vec->begin);
        if (byte_len % sizeof(ReflBulletEntry) != 0)
            return 0;
        stock_count = byte_len / sizeof(ReflBulletEntry);
        if (stock_count > 64)
            return 0;
        stock = vec->begin;
    }

    size_t alloc_count = stock_count + count;
    if (alloc_count < REFL_TANK_BULLET_SLOTS) alloc_count = REFL_TANK_BULLET_SLOTS;
    ReflBulletEntry *merged = calloc(alloc_count, sizeof(*merged));
    if (merged == NULL)
        return 0;

    /* Put overrides first so the bot's primary APFSDS is guaranteed to sit in slot 0. */
    memcpy(merged, overrides, count * sizeof(*merged));
    size_t total = count;
    size_t kept = 0;
    int success = 1;
    for (size_t i = 0; i < stock_count; ++i) {
        if (replaces_weapon(&stock[i], weapon_names, weapon_count))
            continue;
        /* Assignment can destroy the original entries before copying the new range. */
        ReflBulletEntry *copy = &merged[total++];
        ++kept;
        *copy = stock[i];
        copy->weapon_name = stock[i].weapon_name ? _strdup(stock[i].weapon_name) : NULL;
        copy->bullet_mod = stock[i].bullet_mod ? _strdup(stock[i].bullet_mod) : NULL;
        if ((stock[i].weapon_name && !copy->weapon_name) || (stock[i].bullet_mod && !copy->bullet_mod)) {
            success = 0;
            break;
        }
    }
    if (success) {
        /* Pad to the standard 6-slot tank reflection layout with empty entries. */
        while (total < REFL_TANK_BULLET_SLOTS) {
            merged[total].weapon_name = "";
            merged[total].bullet_mod = "";
            merged[total].count = 0;
            merged[total].trigger_group = REFL_ANY_TRIGGER;
            ++total;
        }
        assign(vec_raw, merged, merged + total);
    }
    for (size_t i = count; i < count + kept; ++i) {
        free((void *)merged[i].weapon_name);
        free((void *)merged[i].bullet_mod);
    }
    free(merged);
    return success;
}

static void enable_bullet_mods(uint8_t *refl, const ReflBulletEntry *entries, size_t count)
{
    StrHashFnv1Fn hash_fn = (StrHashFnv1Fn)g_lmp.str_hash_fnv1;
    NameMapAddNameIdFn add_fn = (NameMapAddNameIdFn)g_lmp.namemap_add_name_id;
    if (!hash_fn || !add_fn)
        return;
    void *enabled_map = refl + LMP_REFL_OFF_ENABLED_MODS;
    for (size_t i = 0; i < count; ++i) {
        const char *mod = entries[i].bullet_mod;
        if (mod == NULL || mod[0] == '\0')
            continue;
        size_t len = strlen(mod);
        add_fn(enabled_map, mod, len, hash_fn(mod, len));
    }
}

void local_mp_apply_bot_tank_ammo(const uint8_t *unit, uint8_t *refl)
{
    if (!g_local_mp_mission_settings || !g_lmp_datablock_get_str)
        return;
    const char *name = *(const char *const *)(refl + LMP_REFL_OFF_UNIT_NAME);
    if (name == NULL || *name == '\0')
        return;
    if (!is_bot_unit(unit))
        return;
    if (strncmp(name, "tankModels/", 11) == 0)
        name += 11;

    BotWeaponAmmo primary = {0}, secondary = {0};
    ReflBulletEntry entries[2 * REFL_BULLETS_PER_WEAPON] = {0};
    size_t main = read_weapon_ammo(name, "wtoAmmo", REFL_ANY_TRIGGER, &primary, entries);
    size_t aux = read_weapon_ammo(name, "wtoSecondaryAmmo", REFL_ANY_TRIGGER, &secondary, entries + main);
    const char *weapon_names[2] = { main > 0 ? primary.weapon : NULL, aux > 0 ? secondary.weapon : NULL };
    if (main + aux > 0) {
        if (merge_ammo(refl + LMP_REFL_OFF_BULLETS_VEC, entries, main + aux, weapon_names, 2)) {
            enable_bullet_mods(refl, entries, main + aux);
            log_line("local_mp: bot tank ammo unit='%s' entries=%zu primary=%zu secondary=%zu", name,
                     main + aux, main, aux);
        } else {
            log_line("local_mp: bot tank ammo merge_failed unit='%s' entries=%zu", name, main + aux);
        }
    }
}
