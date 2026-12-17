/*
 * Build the level's human navmesh into PathFinder slot 0, in infantry battles only.
 *
 * A level's 'Lnvs' chunk holds one navmesh block per kind ("human", "tank", ...). The block
 * handler (navmesh_chunk_handler) keeps a block only when its kind appears in a token list it gets
 * as an argument; a block whose kind is not listed returns true without building anything. This
 * client's dispatcher always passes the empty list, so every kind-tagged block is dropped: only
 * the kindless 'Lnav' block is built, and it lands in slot 1 (slot = is_empty(kind)). Every
 * infantry path query reads slot 0 (pathfinder_is_loaded, find_path), so in an infantry battle
 * the soldiers have no navmesh at all.
 *
 * The fix is one argument of one call: for an 'Lnv3' block with kind "human" in a battle that
 * asks for human bots, the kind list is replaced by the literal "human". Everything else -- the
 * tank block, 'Lnav'/'Lnv2', any other kind, and any non-empty list the client passed itself --
 * is forwarded unchanged, and a non-empty list is never overridden, which also keeps us from
 * letting the tank block (#1 of the same 'Lnvs' chunk, same slot 0) overwrite the human mesh.
 *
 * The gate is the battle's own mission data: useHumanBots, the switch MissionSettings::load
 * stores for the mission the server sent, and as an independent second signal the mission name
 * the local server writes to customBots.wtoMission. Only the five infantry missions of the stock
 * data set carry the switch (gamedata/missions/cta/humans/<map>_inf{dom,ctr}.blk) and only they end
 * in _infdom/_infctr. Nothing is written to game memory and nothing is kept between battles: the
 * decision is made again for every block, from the settings of the battle being loaded.
 */
#include "hook_config.h"
#include "local_mp_internal.h"
#include "local_mp_offsets.h"
#include "local_mp_values.h"

#include <stdint.h>
#include <string.h>

/* The one chunk tag whose blocks carry a kind word. */
#define NAVMESH_TAG_KINDED 0x33766e4cu /* "Lnv3" */

typedef uint64_t (__fastcall *NavMeshBlockFn)(
    uint64_t tag, uint64_t reader, uint64_t slot, uint64_t kind,
    uint64_t a5, uint64_t a6, uint64_t out, uint64_t name, uint64_t list
);

static NavMeshBlockFn orig_block;

/* The list substituted for the empty one: a read-only literal, the client only compares it. */
static const char HUMAN_KIND[] = "human";

/* A gate decision of one block, for the log line only. */
typedef struct NavGate {
    int open;
    const char *reason;
    int use_human_bots;
    int infantry_mission;
    char mission[64];
} NavGate;

static int memory_readable(const void *address, size_t size)
{
    MEMORY_BASIC_INFORMATION info;
    const uint8_t *at = (const uint8_t *)address;
    if (at == NULL || size == 0)
        return 0;
    if (VirtualQuery(at, &info, sizeof(info)) != sizeof(info))
        return 0;
    if (info.State != MEM_COMMIT || (info.Protect & (PAGE_NOACCESS | PAGE_GUARD)) != 0)
        return 0;
    return (size_t)((const uint8_t *)info.BaseAddress + info.RegionSize - at) >= size;
}

/* A bounded copy of a string the game owns; returns 1 only when a NUL-terminated string was read. */
static int copy_text(const char *text, char *buffer, size_t size)
{
    size_t i;
    if (size == 0)
        return 0;
    buffer[0] = '\0';
    if (text == NULL || !memory_readable(text, 1))
        return 0;
    for (i = 0; i + 1 < size; i++) {
        if (!memory_readable(text + i, 1)) {
            buffer[i] = '\0';
            return 0;
        }
        buffer[i] = text[i];
        if (text[i] == '\0')
            return 1;
    }
    buffer[i] = '\0';
    return 1;
}

static int ends_with_infantry(const char *mission)
{
    static const char *const SUFFIXES[] = { "_infdom", "_infctr" };
    const size_t length = strlen(mission);
    size_t i;
    for (i = 0; i < sizeof(SUFFIXES) / sizeof(SUFFIXES[0]); i++) {
        const size_t suffix = strlen(SUFFIXES[i]);
        if (length >= suffix && _stricmp(mission + length - suffix, SUFFIXES[i]) == 0)
            return 1;
    }
    return 0;
}

/*
 * The switch of the battle being loaded. Read only: the mission settings, the customBots block
 * inside them and its wtoMission string. Missing or unreadable data leaves the gate closed.
 */
static void gate_evaluate(NavGate *gate)
{
    const uint8_t *settings = g_local_mp_mission_settings;

    memset(gate, 0, sizeof(*gate));
    gate->reason = "no-mission-settings";
    if (settings == NULL || g_lmp.mis_use_human_bots == 0 ||
        !memory_readable(settings, g_lmp.mis_use_human_bots + 1))
        return;
    gate->use_human_bots = *(settings + g_lmp.mis_use_human_bots) != 0;
    if (g_lmp.mis_custom_bots != 0 && g_lmp_datablock_get_str != NULL &&
        memory_readable(settings + g_lmp.mis_custom_bots, LMP_BLK_SIZE))
        copy_text(g_lmp_datablock_get_str(settings + g_lmp.mis_custom_bots, "wtoMission", ""),
                  gate->mission, sizeof(gate->mission));
    gate->infantry_mission = ends_with_infantry(gate->mission);
    if (gate->use_human_bots || gate->infantry_mission) {
        gate->open = 1;
        gate->reason = gate->use_human_bots ? "use-human-bots" : "infantry-mission";
        return;
    }
    gate->reason = "not-infantry";
}

/*
 * The per-block handler: the one place where an argument is changed.
 * arg3 slot, arg4 kind, arg9 list. Only arg9 is ever replaced, and only when the block is 'Lnv3'
 * with kind "human", the incoming list is empty and the gate is open.
 */
static uint64_t __fastcall hook_block(uint64_t tag, uint64_t reader, uint64_t slot, uint64_t kind,
                                      uint64_t a5, uint64_t a6, uint64_t out, uint64_t name,
                                      uint64_t list)
{
    char kind_text[32];
    char list_text[64];
    NavGate gate;

    if (!local_mp_is_host())
        return orig_block(tag, reader, slot, kind, a5, a6, out, name, list);
    if ((uint32_t)tag != NAVMESH_TAG_KINDED)
        return orig_block(tag, reader, slot, kind, a5, a6, out, name, list);
    if (!copy_text((const char *)kind, kind_text, sizeof(kind_text)) ||
        strcmp(kind_text, "human") != 0)
        return orig_block(tag, reader, slot, kind, a5, a6, out, name, list);
    if (!copy_text((const char *)list, list_text, sizeof(list_text))) {
        log_line("WTO_NAVMESH|GATE|open=0|reason=unreadable-list|listPtr=0x%llx",
                 (unsigned long long)list);
        return orig_block(tag, reader, slot, kind, a5, a6, out, name, list);
    }
    if (list_text[0] != '\0') {
        /* The client passed its own request: never overridden. */
        log_line("WTO_NAVMESH|GATE|open=0|reason=explicit-list|list=\"%s\"", list_text);
        return orig_block(tag, reader, slot, kind, a5, a6, out, name, list);
    }
    gate_evaluate(&gate);
    log_line("WTO_NAVMESH|GATE|open=%d|reason=%s|useb=%d|infMission=%d|mission=\"%s\"|slot=%llu",
             gate.open, gate.reason, gate.use_human_bots, gate.infantry_mission, gate.mission,
             (unsigned long long)slot);
    if (!gate.open)
        return orig_block(tag, reader, slot, kind, a5, a6, out, name, list);
    log_line("WTO_NAVMESH|ALLOW|kind=human|was=\"\"|now=\"human\"|slot=%llu|mission=\"%s\"",
             (unsigned long long)slot, gate.mission);
    return orig_block(tag, reader, slot, kind, a5, a6, out, name, (uint64_t)(uintptr_t)HUMAN_KIND);
}

int install_local_mp_human_navmesh_hooks(void)
{
    const LocalMpHookSpec hooks[] = {
        { "navmesh_chunk_handler", g_lmp.navmesh_chunk_handler, (void *)&hook_block,
          (void **)&orig_block },
    };

    if (g_local_mp_mission_settings == NULL || g_lmp_datablock_get_str == NULL) {
        log_line("WTO_NAVMESH|UNAVAILABLE|reason=mission settings of local_mp_core not resolved");
        return 0;
    }
    if (!local_mp_queue_hooks("local_mp_human_navmesh", hooks, sizeof(hooks) / sizeof(hooks[0])))
        return 0;
    log_line("WTO_NAVMESH|READY");
    return 1;
}
