/*
 * Bot respawn policy for LocalMP ground battles.
 *
 * The stock BotSystem chooses the next vehicle for every respawn from the static
 * allowedTanks pool and stops after numTankBotRespawnsInMultiSlot spawns. This module
 * can force a per-team opening SPAA quota on first selection (entry respawn counter == 0,
 * ground tank pool, army 1/2), and when a bot is about to receive its fourth vehicle
 * (entry respawn counter == 3) it swaps that bot group table for a one-entry SPAA-only
 * group. Opening names come from each team's wtoInitialSpaaNamesA/B; a team with no
 * own candidates is left to the normal pool. Fourth-spawn names come from wtoBotSpaa
 * (semicolon separated), written by the server.
 */
#include "hooks.h"
#include "hook_config.h"
#include "local_mp_internal.h"
#include "local_mp_offsets.h"
#include "MinHook.h"

#include <windows.h>
#include <intrin.h>
#include <stdlib.h>
#include <string.h>

#define BOT_UPDATE_SIGNATURE_BYTES 64
#define BOT_SELECT_SIGNATURE_BYTES 64
#define BOT_SELECT_RETURN_RVA 0x12f264fULL

static const uint8_t BOT_UPDATE_PATTERN[BOT_UPDATE_SIGNATURE_BYTES] = {
    0x41,0x57,0x41,0x56,0x41,0x55,0x41,0x54,0x56,0x57,0x55,0x53,0x48,0x81,0xec,0x08,
    0x03,0x00,0x00,0x44,0x0f,0x29,0x9c,0x24,0xf0,0x02,0x00,0x00,0x44,0x0f,0x29,0x94,
    0x24,0xe0,0x02,0x00,0x00,0x44,0x0f,0x29,0x8c,0x24,0xd0,0x02,0x00,0x00,0x44,0x0f,
    0x29,0x84,0x24,0xc0,0x02,0x00,0x00,0x0f,0x29,0xbc,0x24,0xb0,0x02,0x00,0x00,0x0f
};
static const uint8_t BOT_SELECT_PATTERN[BOT_SELECT_SIGNATURE_BYTES] = {
    0x41,0x57,0x41,0x56,0x41,0x55,0x41,0x54,0x56,0x57,0x55,0x53,0x48,0x83,0xec,0x78,
    0x0f,0x29,0x7c,0x24,0x60,0x0f,0x29,0x74,0x24,0x50,0x44,0x89,0xc0,0x4c,0x8b,0xb4,
    0xc1,0xa0,0x03,0x00,0x00,0x89,0xd7,0xf3,0x41,0x0f,0x10,0x4c,0xbe,0x70,0xf3,0x0f,
    0x10,0x05,0xd2,0xe3,0xf3,0x05,0x0f,0x2e,0xc1,0x0f,0x83,0xe1,0x04,0x00,0x00,0x4d
};

typedef void (__fastcall *BotUpdateFn)(uint8_t *bot, float dt);
typedef int (__fastcall *BotSelectGroupFn)(uint8_t *bot, int team, int type_index, uint8_t *entry_tail);

static BotUpdateFn g_orig_bot_update;
static BotSelectGroupFn g_orig_select_group;
static uint8_t *g_module_base;

static uint8_t **g_swapped_slot;
static uint8_t *g_swapped_saved;
static uint8_t *g_swapped_bot;
static int g_swapped_country;
static int g_swapped_type;

static uint8_t g_spaa_group[0x88];
typedef struct SpaaCandidate {
    const char *name;
    float weight;
    float pad;
} SpaaCandidate;
static SpaaCandidate g_spaa_candidate;
static char g_spaa_storage[16384];
static const char *g_spaa_names[512];
static int g_spaa_name_count;
static uint8_t *g_spaa_mission;
static unsigned g_spaa_cursor;

/*
 * Opening SPAA guarantee (ground realistic, written by the server as customBots
 * wtoInitialSpaaA/B and wtoInitialSpaaNamesA/B).  Army 1 is Team A and army 2
 * is Team B.  Each selected radar FCS represents one complete air-defence unit.
 */
#define INITIAL_DECISION_CAP 512

typedef struct InitialEntryDecision {
    const uint8_t *entry;
    int team;
    int spaa;
    const char *name;
} InitialEntryDecision;

static int g_initial_spaa_target[3];
static int g_initial_spaa_forced[3];
static int g_initial_spaa_cap_warned[3];
static InitialEntryDecision g_initial_decisions[INITIAL_DECISION_CAP];
static int g_initial_decision_count;
static int g_initial_spaa_loaded;
static int g_spaa_config_loaded;
static uint8_t *g_config_mission;
static char g_team_spaa_storage[3][16384];
static const char *g_team_spaa_names[3][512];
static int g_team_spaa_name_count[3];
static unsigned g_team_spaa_cursor[3];
static uint8_t g_forced_non_spaa_group[0x88];

typedef struct LoggedEntry {
    const uint8_t *entry;
    int last_count;
} LoggedEntry;
static LoggedEntry g_logged[512];

static uint8_t *find_unique_pattern(const uint8_t *pattern, size_t length)
{
    uint8_t *module = (uint8_t *)GetModuleHandleW(NULL);
    IMAGE_DOS_HEADER *dos = (IMAGE_DOS_HEADER *)module;
    IMAGE_NT_HEADERS64 *nt;
    IMAGE_SECTION_HEADER *sections;
    unsigned i;
    uint8_t *found = NULL;
    unsigned hits = 0;

    if (module == NULL || dos->e_magic != IMAGE_DOS_SIGNATURE)
        return NULL;
    nt = (IMAGE_NT_HEADERS64 *)(module + dos->e_lfanew);
    if (nt->Signature != IMAGE_NT_SIGNATURE)
        return NULL;
    sections = IMAGE_FIRST_SECTION(nt);
    for (i = 0; i < nt->FileHeader.NumberOfSections; i++) {
        IMAGE_SECTION_HEADER *s = &sections[i];
        uint8_t *start;
        size_t size, off;
        if ((s->Characteristics & IMAGE_SCN_MEM_EXECUTE) == 0 || s->Misc.VirtualSize < length)
            continue;
        start = module + s->VirtualAddress;
        size = s->Misc.VirtualSize;
        for (off = 0; off + length <= size; off++) {
            if (start[off] == pattern[0] && memcmp(start + off, pattern, length) == 0) {
                found = start + off;
                hits++;
                if (hits > 1)
                    return NULL;
            }
        }
    }
    return hits == 1 ? found : NULL;
}

static int name_in_spaa_list(const char *name)
{
    int i;
    if (name == NULL)
        return 0;
    for (i = 0; i < g_spaa_name_count; i++) {
        if (strcmp(g_spaa_names[i], name) == 0)
            return 1;
    }
    return 0;
}

static int split_name_list(const char *source, char *storage, size_t storage_size,
                           const char **names, int max_names)
{
    char *cursor;
    int count = 0;

    if (source == NULL || source[0] == '\0')
        return 0;
    strncpy_s(storage, storage_size, source, _TRUNCATE);
    cursor = storage;
    while (*cursor != '\0' && count < max_names) {
        char *end;
        while (*cursor == ';' || *cursor == ' ' || *cursor == '\t')
            cursor++;
        if (*cursor == '\0')
            break;
        end = cursor;
        while (*end != '\0' && *end != ';')
            end++;
        if (*end == ';')
            *end++ = '\0';
        names[count++] = cursor;
        cursor = end;
    }
    return count;
}

static void load_spaa_names(void)
{
    const char *source = "";
    if (g_local_mp_mission_settings != NULL && g_lmp_datablock_get_str != NULL) {
        source = g_lmp_datablock_get_str(
            g_local_mp_mission_settings + LMP_MIS_OFF_CUSTOM_BOTS, "wtoBotSpaa", "");
    }
    g_spaa_name_count = split_name_list(source, g_spaa_storage, sizeof(g_spaa_storage),
                                         g_spaa_names, (int)(sizeof(g_spaa_names) / sizeof(g_spaa_names[0])));
}

static void load_team_spaa_names(void)
{
    int team;
    for (team = 1; team <= 2; team++) {
        const char *source = "";
        const char *key = team == 1 ? "wtoInitialSpaaNamesA" : "wtoInitialSpaaNamesB";
        if (g_local_mp_mission_settings != NULL && g_lmp_datablock_get_str != NULL) {
            source = g_lmp_datablock_get_str(
                g_local_mp_mission_settings + LMP_MIS_OFF_CUSTOM_BOTS, key, "");
        }
        g_team_spaa_name_count[team] = split_name_list(source, g_team_spaa_storage[team],
            sizeof(g_team_spaa_storage[team]), g_team_spaa_names[team],
            (int)(sizeof(g_team_spaa_names[team]) / sizeof(g_team_spaa_names[team][0])));
    }
}

static const char *const *initial_spaa_names_for_team(int team, int *out_count)
{
    if (out_count == NULL)
        return NULL;
    if (team >= 1 && team <= 2 && g_team_spaa_name_count[team] > 0) {
        *out_count = g_team_spaa_name_count[team];
        return g_team_spaa_names[team];
    }
    *out_count = 0;
    return NULL;
}

static void ensure_spaa_config(void)
{
    if (g_spaa_config_loaded)
        return;
    load_spaa_names();
    load_team_spaa_names();
    g_spaa_config_loaded = 1;
}

static int name_in_team_spaa_list(int team, const char *name)
{
    int i;
    if (team < 1 || team > 2 || name == NULL)
        return 0;
    for (i = 0; i < g_team_spaa_name_count[team]; i++) {
        if (strcmp(g_team_spaa_names[team][i], name) == 0)
            return 1;
    }
    return 0;
}

static int parse_initial_spaa_target(const char *value)
{
    char *end = NULL;
    long n;

    if (value == NULL || value[0] == '\0')
        return 0;
    n = strtol(value, &end, 10);
    while (end != NULL && (*end == ' ' || *end == '\t' || *end == '\r' || *end == '\n'))
        end++;
    if (end == value || (end != NULL && *end != '\0') || n < 0 || n > 4 || n == 1)
        return -1;
    return (int)n;
}

static void load_initial_spaa_targets(void)
{
    int team;
    if (g_initial_spaa_loaded)
        return;
    ensure_spaa_config();
    if (g_local_mp_mission_settings == NULL || g_lmp_datablock_get_str == NULL)
        return;
    for (team = 1; team <= 2; team++) {
        const char *key = team == 1 ? "wtoInitialSpaaA" : "wtoInitialSpaaB";
        const char *value = g_lmp_datablock_get_str(
            g_local_mp_mission_settings + LMP_MIS_OFF_CUSTOM_BOTS, key, "");
        int n = parse_initial_spaa_target(value);
        if (n < 0) {
            log_line("local_mp: initial SPAA team=%d invalid target '%s', disabled",
                     team, value != NULL ? value : "");
            n = 0;
        }
        if (n > 0) {
            int name_count = 0;
            (void)initial_spaa_names_for_team(team, &name_count);
            if (name_count == 0) {
                log_line("local_mp: initial SPAA team=%d disabled: no SPAA names", team);
                n = 0;
            }
        }
        g_initial_spaa_target[team] = n;
    }
    g_initial_spaa_loaded = 1;
    if (g_initial_spaa_target[1] > 0 || g_initial_spaa_target[2] > 0) {
        int names1 = 0;
        int names2 = 0;
        (void)initial_spaa_names_for_team(1, &names1);
        (void)initial_spaa_names_for_team(2, &names2);
        log_line("local_mp: initial SPAA targets team1=%d team2=%d names1=%d names2=%d",
                 g_initial_spaa_target[1], g_initial_spaa_target[2],
                 names1, names2);
    }
}

static InitialEntryDecision *find_initial_decision(const uint8_t *entry)
{
    int i;
    for (i = 0; i < g_initial_decision_count; i++) {
        if (g_initial_decisions[i].entry == entry)
            return &g_initial_decisions[i];
    }
    return NULL;
}

static InitialEntryDecision *add_initial_decision(const uint8_t *entry, int team, int spaa, const char *name)
{
    InitialEntryDecision *decision;
    if (g_initial_decision_count >= INITIAL_DECISION_CAP)
        return NULL;
    decision = &g_initial_decisions[g_initial_decision_count++];
    decision->entry = entry;
    decision->team = team;
    decision->spaa = spaa;
    decision->name = name;
    return decision;
}

static void write_logged(const uint8_t *entry, int count)
{
    size_t i;
    for (i = 0; i < sizeof(g_logged) / sizeof(g_logged[0]); i++) {
        if (g_logged[i].entry == entry) {
            g_logged[i].last_count = count;
            return;
        }
        if (g_logged[i].entry == NULL) {
            g_logged[i].entry = entry;
            g_logged[i].last_count = count;
            return;
        }
    }
}

static int was_logged(const uint8_t *entry, int count)
{
    size_t i;
    for (i = 0; i < sizeof(g_logged) / sizeof(g_logged[0]); i++) {
        if (g_logged[i].entry == entry)
            return g_logged[i].last_count == count;
        if (g_logged[i].entry == NULL)
            return 0;
    }
    return 0;
}

static void log_spawn(const uint8_t *entry, int team, int count, const char *unit, int spaa)
{
    if (entry == NULL || was_logged(entry, count))
        return;
    write_logged(entry, count);
    log_line("local_mp: bot spawn bot_id=%p team=%d spawn_index=%d unit='%s' unit_class=%s spaa=%d",
             (const void *)entry, team, count + 1, unit != NULL ? unit : "", spaa ? "exp_SPAA" : "exp_tank", spaa);
}

static void restore_swapped_groups(void)
{
    if (g_swapped_slot != NULL) {
        *g_swapped_slot = g_swapped_saved;
        g_swapped_slot = NULL;
        g_swapped_saved = NULL;
        g_swapped_bot = NULL;
    }
}

static const char *group_first_name(const uint8_t *bot, int team, int type_index, int group_index)
{
    uint8_t *type_base;
    uint8_t *groups;
    uint8_t *group;
    const char *name;

    if (bot == NULL || team < 0 || team > 2 || type_index < 0 || type_index > 3 || group_index < 0)
        return NULL;
    type_base = *(uint8_t **)(bot + (size_t)type_index * 8 + 0x3a0);
    if (type_base == NULL)
        return NULL;
    groups = *(uint8_t **)(type_base + (size_t)team * 24 + 0x28);
    if (groups == NULL)
        return NULL;
    group = groups + (size_t)group_index * 0x88;
    name = *(const char **)group;
    if (name == NULL || name[0] == '\0') {
        uint32_t count = *(const uint32_t *)(group + 0x28);
        uint8_t *entries = *(uint8_t **)(group + 0x18);
        if (count > 0 && entries != NULL)
            name = *(const char **)entries;
    }
    return name;
}

static int name_in_any_spaa_list(int team, const char *name)
{
    return name_in_spaa_list(name) || name_in_team_spaa_list(team, name);
}

static int group_is_spaa(const uint8_t *group, int team)
{
    const char *name;
    const uint8_t *entries;
    uint32_t count;
    uint32_t i;

    if (group == NULL)
        return 0;
    name = *(const char *const *)group;
    if (name_in_any_spaa_list(team, name))
        return 1;
    count = *(const uint32_t *)(group + 0x28);
    entries = *(const uint8_t *const *)(group + 0x18);
    if (count > 512 || (count > 0 && entries == NULL))
        return 1;
    if (entries == NULL)
        return 0;
    for (i = 0; i < count; i++) {
        name = *(const char *const *)(entries + (size_t)i * 0x10);
        if (name_in_any_spaa_list(team, name))
            return 1;
    }
    return 0;
}

static int selected_group_is_spaa(const uint8_t *bot, int team, int type_index, int group_index)
{
    uint8_t *type_base;
    uint8_t *groups;
    uint32_t count;

    if (bot == NULL || team < 1 || team > 2 || type_index < 0 || type_index > 3 || group_index < 0)
        return 0;
    type_base = *(uint8_t **)(bot + (size_t)type_index * 8 + 0x3a0);
    if (type_base == NULL)
        return 0;
    groups = *(uint8_t **)(type_base + (size_t)team * 24 + 0x28);
    count = *(const uint32_t *)(type_base + (size_t)team * 24 + 0x38);
    if (groups == NULL || (uint32_t)group_index >= count)
        return 0;
    return group_is_spaa(groups + (size_t)group_index * 0x88, team);
}

static int swap_group_slot(uint8_t *bot, int team, int type_index, uint8_t *group)
{
    uint8_t *type_base;
    uint8_t **slot;

    if (bot == NULL || team < 1 || team > 2 || type_index < 0 || type_index > 3 || group == NULL)
        return 0;
    type_base = *(uint8_t **)(bot + (size_t)type_index * 8 + 0x3a0);
    if (type_base == NULL)
        return 0;
    slot = (uint8_t **)(type_base + (size_t)team * 24 + 0x28);
    if (*slot == NULL)
        return 0;
    g_swapped_slot = slot;
    g_swapped_saved = *slot;
    g_swapped_bot = bot;
    g_swapped_country = team;
    g_swapped_type = type_index;
    *slot = group;
    return 1;
}

static int build_spaa_group(uint8_t *bot, int team, int type_index, const char *name)
{
    if (name == NULL || name[0] == '\0')
        return 0;
    memset(&g_spaa_group, 0, sizeof(g_spaa_group));
    g_spaa_candidate.name = name;
    g_spaa_candidate.weight = 1.0f;
    g_spaa_candidate.pad = 0.0f;
    *(const char **)(g_spaa_group + 0x00) = name;
    *(uint8_t **)(g_spaa_group + 0x18) = (uint8_t *)&g_spaa_candidate;
    *(uint32_t *)(g_spaa_group + 0x28) = 1;
    *(uint8_t **)(g_spaa_group + 0x30) = NULL;
    *(uint32_t *)(g_spaa_group + 0x40) = 0;
    *(float *)(g_spaa_group + 0x78) = 1.0f;
    *(float *)(g_spaa_group + 0x7c) = 1.0f;
    g_spaa_group[0x80] = 1;
    if (!swap_group_slot(bot, team, type_index, g_spaa_group))
        return 0;
    log_line("local_mp: bot spawn forcing SPAA unit=%s team=%d slot=%p old=%p",
             name, team, (void *)g_swapped_slot, (void *)g_swapped_saved);
    return 1;
}

static int prepare_spaa_group_from_list(uint8_t *bot, int team, int type_index,
                                        const char *const *names, int name_count, unsigned *cursor,
                                        const char **out_name)
{
    const char *name;

    if (names == NULL || cursor == NULL || name_count <= 0)
        return 0;
    name = names[(*cursor)++ % (unsigned)name_count];
    if (!build_spaa_group(bot, team, type_index, name))
        return 0;
    if (out_name != NULL)
        *out_name = name;
    return 1;
}

static int prepare_spaa_group(uint8_t *bot, int team, int type_index)
{
    ensure_spaa_config();
    if (g_spaa_name_count == 0)
        return 0;
    return prepare_spaa_group_from_list(bot, team, type_index,
                                        g_spaa_names, g_spaa_name_count, &g_spaa_cursor, NULL);
}

static int prepare_initial_spaa_group(uint8_t *bot, int team, int type_index,
                                      const char *forced_name, const char **out_name)
{
    int name_count = 0;
    const char *const *names;
    const char *name;

    if (team < 1 || team > 2)
        return 0;
    ensure_spaa_config();
    if (forced_name != NULL) {
        if (!build_spaa_group(bot, team, type_index, forced_name))
            return 0;
        if (out_name != NULL)
            *out_name = forced_name;
        return 1;
    }
    names = initial_spaa_names_for_team(team, &name_count);
    if (names == NULL || name_count <= 0)
        return 0;
    name = names[g_team_spaa_cursor[team] % (unsigned)name_count];
    if (!build_spaa_group(bot, team, type_index, name))
        return 0;
    g_team_spaa_cursor[team]++;
    if (out_name != NULL)
        *out_name = name;
    return 1;
}

/* Copy an enabled stock group from the same army pool, avoiding a second orig call. */
static int prepare_non_spaa_group(uint8_t *bot, int team, int type_index)
{
    uint8_t *type_base;
    uint8_t *groups;
    uint32_t count;
    uint32_t i;

    if (bot == NULL || team < 1 || team > 2 || type_index < 0 || type_index > 3)
        return 0;
    type_base = *(uint8_t **)(bot + (size_t)type_index * 8 + 0x3a0);
    if (type_base == NULL)
        return 0;
    groups = *(uint8_t **)(type_base + (size_t)team * 24 + 0x28);
    count = *(const uint32_t *)(type_base + (size_t)team * 24 + 0x38);
    if (groups == NULL || count == 0 || count > 512)
        return 0;
    for (i = 0; i < count; i++) {
        const uint8_t *group = groups + (size_t)i * 0x88;
        const uint8_t *entries;
        uint32_t entry_count;
        float weight;
        float weight_sum;

        if (group[0x80] != 1)
            continue;
        weight = *(const float *)(group + 0x78);
        weight_sum = *(const float *)(group + 0x7c);
        if (!(weight > 0.0f) || !(weight_sum > 0.0f))
            continue;
        entry_count = *(const uint32_t *)(group + 0x28);
        entries = *(const uint8_t *const *)(group + 0x18);
        if (entry_count == 0 || entry_count > 512 || entries == NULL)
            continue;
        if (group_is_spaa(group, team))
            continue;
        memcpy(g_forced_non_spaa_group, group, sizeof(g_forced_non_spaa_group));
        if (!swap_group_slot(bot, team, type_index, g_forced_non_spaa_group))
            return 0;
        log_line("local_mp: bot initial SPAA cap forcing non-SPAA group=%p team=%d entries=%u slot=%p old=%p",
                 (const void *)group, team, (unsigned)entry_count,
                 (void *)g_swapped_slot, (void *)g_swapped_saved);
        return 1;
    }
    return 0;
}

void local_mp_bot_respawn_reset(void)
{
    int team;
    restore_swapped_groups();
    for (team = 0; team <= 2; team++) {
        g_initial_spaa_target[team] = 0;
        g_initial_spaa_forced[team] = 0;
        g_initial_spaa_cap_warned[team] = 0;
        g_team_spaa_name_count[team] = 0;
        g_team_spaa_cursor[team] = 0;
    }
    g_initial_decision_count = 0;
    memset(g_initial_decisions, 0, sizeof(g_initial_decisions));
    g_initial_spaa_loaded = 0;
    g_spaa_config_loaded = 0;
    g_config_mission = NULL;
    g_spaa_name_count = 0;
    g_spaa_cursor = 0;
    memset(g_logged, 0, sizeof(g_logged));
}

static void reset_if_context_changed(void)
{
    if (g_config_mission != g_local_mp_mission_settings) {
        local_mp_bot_respawn_reset();
        g_config_mission = g_local_mp_mission_settings;
    }
}

static int __fastcall hook_select_group(uint8_t *bot, int team, int type_index, uint8_t *entry_tail)
{
    void *return_address = _ReturnAddress();
    uint8_t *entry;
    int count;
    int result = -1;
    int initial = 0;

    restore_swapped_groups();
    if ((uintptr_t)return_address != (uintptr_t)g_module_base + BOT_SELECT_RETURN_RVA || entry_tail == NULL)
        return g_orig_select_group(bot, team, type_index, entry_tail);

    entry = entry_tail - 0x50;
    count = *(const int *)(entry + 0x1c);
    reset_if_context_changed();
    ensure_spaa_config();
    if (count == 0 && type_index == 1 && team >= 1 && team <= 2) {
        load_initial_spaa_targets();
        if (g_initial_spaa_target[team] > 0) {
            int name_count = 0;
            const char *const *names = initial_spaa_names_for_team(team, &name_count);
            InitialEntryDecision *decision = find_initial_decision(entry);

            if (names != NULL && name_count > 0) {
                initial = 1;
                if (decision != NULL) {
                    if (decision->spaa) {
                        result = prepare_initial_spaa_group(bot, team, type_index, decision->name, NULL)
                            ? 0 : g_orig_select_group(bot, team, type_index, entry_tail);
                    } else {
                        result = g_orig_select_group(bot, team, type_index, entry_tail);
                        if (result >= 0 && selected_group_is_spaa(bot, team, type_index, result)) {
                            if (prepare_non_spaa_group(bot, team, type_index)) {
                                result = 0;
                            } else if (!g_initial_spaa_cap_warned[team]) {
                                g_initial_spaa_cap_warned[team] = 1;
                                log_line("local_mp: initial SPAA cap team=%d has no non-SPAA group; keeping original selection", team);
                            }
                        }
                    }
                } else if (g_initial_spaa_forced[team] < g_initial_spaa_target[team] &&
                           g_initial_decision_count < INITIAL_DECISION_CAP) {
                    const char *chosen = NULL;
                    if (prepare_initial_spaa_group(bot, team, type_index, NULL, &chosen) &&
                        add_initial_decision(entry, team, 1, chosen) != NULL) {
                        g_initial_spaa_forced[team]++;
                        result = 0;
                    } else {
                        if (g_swapped_slot != NULL)
                            restore_swapped_groups();
                        result = g_orig_select_group(bot, team, type_index, entry_tail);
                    }
                } else {
                    result = g_orig_select_group(bot, team, type_index, entry_tail);
                    if (result >= 0 && selected_group_is_spaa(bot, team, type_index, result)) {
                        if (prepare_non_spaa_group(bot, team, type_index)) {
                            result = 0;
                        } else if (!g_initial_spaa_cap_warned[team]) {
                            g_initial_spaa_cap_warned[team] = 1;
                            log_line("local_mp: initial SPAA cap team=%d has no non-SPAA group; keeping original selection", team);
                        }
                    }
                    (void)add_initial_decision(entry, team, 0, NULL);
                }
            }
        }
    }
    if (!initial) {
        if (count == 3 && prepare_spaa_group(bot, team, type_index))
            result = 0;
        else
            result = g_orig_select_group(bot, team, type_index, entry_tail);
    }

    if (count >= 0 && count <= 3) {
        const char *name = group_first_name(bot, team, type_index, result);
        int spaa = selected_group_is_spaa(bot, team, type_index, result);
        log_spawn(entry, team, count, name, spaa);
    }
    return result;
}

static void __fastcall hook_bot_update(uint8_t *bot, float dt)
{
    g_orig_bot_update(bot, dt);
    restore_swapped_groups();
}

int install_local_mp_bot_respawn_hooks(void)
{
    uint8_t *update;
    uint8_t *select;
    MH_STATUS status;

    g_module_base = (uint8_t *)GetModuleHandleW(NULL);
    update = find_unique_pattern(BOT_UPDATE_PATTERN, sizeof(BOT_UPDATE_PATTERN));
    select = find_unique_pattern(BOT_SELECT_PATTERN, sizeof(BOT_SELECT_PATTERN));
    if (update == NULL || select == NULL) {
        log_line("local_mp: bot respawn targets unavailable (update=%p select=%p)", (void *)update, (void *)select);
        return 0;
    }
    status = MH_CreateHook(update, (void *)hook_bot_update, (void **)&g_orig_bot_update);
    if (status != MH_OK) {
        log_line("local_mp: bot update hook failed (%s)", MH_StatusToString(status));
        return 0;
    }
    status = MH_CreateHook(select, (void *)hook_select_group, (void **)&g_orig_select_group);
    if (status != MH_OK) {
        log_line("local_mp: bot select hook failed (%s)", MH_StatusToString(status));
        MH_RemoveHook(update);
        return 0;
    }
    status = MH_QueueEnableHook(update);
    if (status == MH_OK)
        status = MH_QueueEnableHook(select);
    if (status != MH_OK) {
        log_line("local_mp: bot respawn queue hook failed (%s)", MH_StatusToString(status));
        MH_RemoveHook(select);
        MH_RemoveHook(update);
        return 0;
    }
    log_line("local_mp: bot respawn hooks prepared update=%p select=%p", (void *)update, (void *)select);
    return 1;
}
