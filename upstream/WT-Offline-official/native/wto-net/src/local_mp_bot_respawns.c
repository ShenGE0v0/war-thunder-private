/*
 * Bot respawn policy for LocalMP ground battles.
 *
 * The stock BotSystem chooses the next vehicle for every respawn from the static
 * allowedTanks pool and stops after numTankBotRespawnsInMultiSlot spawns. This module
 * keeps the first spawns untouched and, when a bot is about to receive its fourth
 * vehicle (entry respawn counter == 3), swaps that bot type/country group table for
 * a one-entry SPAA-only group. The vehicle names come from MissionSettings.customBots
 * .wtoBotSpaa (semicolon separated), written by the open-source server.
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
typedef int (__fastcall *BotSelectGroupFn)(uint8_t *bot, int country, int type_index, uint8_t *entry_tail);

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

static void load_spaa_names(void)
{
    const char *source = "";
    char *cursor;
    int count = 0;

    g_spaa_name_count = 0;
    if (g_local_mp_mission_settings != NULL && g_lmp_datablock_get_str != NULL) {
        source = g_lmp_datablock_get_str(
            g_local_mp_mission_settings + LMP_MIS_OFF_CUSTOM_BOTS, "wtoBotSpaa", "");
    }
    if (source == NULL || source[0] == '\0')
        return;
    strncpy_s(g_spaa_storage, sizeof(g_spaa_storage), source, _TRUNCATE);
    cursor = g_spaa_storage;
    while (*cursor != '\0' && count < (int)(sizeof(g_spaa_names) / sizeof(g_spaa_names[0]))) {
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
        g_spaa_names[count++] = cursor;
        cursor = end;
    }
    g_spaa_name_count = count;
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

static void log_spawn(const uint8_t *entry, int count, const char *unit, int spaa)
{
    if (entry == NULL || was_logged(entry, count))
        return;
    write_logged(entry, count);
    log_line("local_mp: bot spawn bot_id=%p team=0 spawn_index=%d unit='%s' unit_class=%s spaa=%d",
             (const void *)entry, count + 1, unit != NULL ? unit : "", spaa ? "exp_SPAA" : "exp_tank", spaa);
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

static const char *group_first_name(const uint8_t *bot, int country, int type_index, int group_index)
{
    uint8_t *type_base;
    uint8_t *groups;
    uint8_t *group;
    const char *name;

    if (bot == NULL || country < 0 || country > 63 || type_index < 0 || type_index > 3 || group_index < 0)
        return NULL;
    type_base = *(uint8_t **)(bot + (size_t)type_index * 8 + 0x3a0);
    if (type_base == NULL)
        return NULL;
    groups = *(uint8_t **)(type_base + (size_t)country * 24 + 0x28);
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

static int prepare_spaa_group(uint8_t *bot, int country, int type_index)
{
    uint8_t *type_base;
    uint8_t **slot;
    const char *name;

    load_spaa_names();
    if (g_spaa_name_count == 0) {
        log_line("local_mp: bot respawn: wtoBotSpaa is empty, fourth spawn keeps normal pool");
        return 0;
    }
    name = g_spaa_names[g_spaa_cursor++ % (unsigned)g_spaa_name_count];
    memset(&g_spaa_group, 0, sizeof(g_spaa_group));
    g_spaa_candidate.name = name;
    g_spaa_candidate.weight = 1.0f;
    g_spaa_candidate.pad = 0.0f;
    *(const char **)(g_spaa_group + 0x00) = name;
    *(uint8_t **)(g_spaa_group + 0x18) = (uint8_t *)&g_spaa_candidate;
    *(uint32_t *)(g_spaa_group + 0x28) = 1;
    *(uint8_t **)(g_spaa_group + 0x30) = NULL;
    *(uint32_t *)(g_spaa_group + 0x40) = 0;
    *(float *)(g_spaa_group + 0x7c) = 1.0f;

    if (bot == NULL || country < 0 || country > 63 || type_index < 0 || type_index > 3)
        return 0;
    type_base = *(uint8_t **)(bot + (size_t)type_index * 8 + 0x3a0);
    if (type_base == NULL)
        return 0;
    slot = (uint8_t **)(type_base + (size_t)country * 24 + 0x28);
    if (*slot == NULL)
        return 0;
    g_swapped_slot = slot;
    g_swapped_saved = *slot;
    g_swapped_bot = bot;
    g_swapped_country = country;
    g_swapped_type = type_index;
    *slot = g_spaa_group;
    log_line("local_mp: bot respawn forcing SPAA unit=%s slot=%p old=%p", name, (void *)slot, (void *)g_swapped_saved);
    return 1;
}

static int __fastcall hook_select_group(uint8_t *bot, int country, int type_index, uint8_t *entry_tail)
{
    void *return_address = _ReturnAddress();
    uint8_t *entry;
    int count;
    int result;

    restore_swapped_groups();
    if ((uintptr_t)return_address != (uintptr_t)g_module_base + BOT_SELECT_RETURN_RVA || entry_tail == NULL)
        return g_orig_select_group(bot, country, type_index, entry_tail);

    entry = entry_tail - 0x50;
    count = *(const int *)(entry + 0x1c);
    if (count == 3 && prepare_spaa_group(bot, country, type_index))
        result = 0;
    else
        result = g_orig_select_group(bot, country, type_index, entry_tail);

    if (count >= 0 && count <= 3) {
        const char *name = group_first_name(bot, country, type_index, result);
        int spaa = count == 3 && result == 0 && name_in_spaa_list(name);
        log_spawn(entry, count, name, spaa);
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
