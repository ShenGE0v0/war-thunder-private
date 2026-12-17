// "wtoNav" requests in the simulator (see sim_nav.h). The script's DataBlock arrives as text
// lines; queries go through the shared protocol, the pack ops are answered here: the simulated
// battle's pack is set by the host, so there is no prefetch and no fingerprint check.
#include "sim_nav.h"

#include "wto_nav_protocol.h"
#include "wto_nav_runtime.h"

#include <cstdio>
#include <cstdlib>
#include <map>
#include <vector>

#ifndef WIN32_LEAN_AND_MEAN
#define WIN32_LEAN_AND_MEAN
#endif
#include <windows.h>

namespace wto_sim {

namespace {

struct Block {
    std::map<std::string, std::string> values;
    std::vector<std::pair<std::string, std::string>> reply;
};

std::string g_pack;
std::string g_level;
std::string g_maps_dir;
std::string g_mission;
std::string g_variant;
float g_boundary_min[2], g_boundary_max[2];

const char * block_get(const void * blk, const char * name)
{
    const Block * b = static_cast<const Block *>(blk);
    const auto it = b->values.find(name);
    return it == b->values.end() ? "" : it->second.c_str();
}

void block_set(Block * b, const char * name, const std::string & value)
{
    b->values[name] = value;
    b->reply.emplace_back(name, value);
}

void block_set_str(void * blk, const char * name, const char * value)
{
    block_set(static_cast<Block *>(blk), name, value ? value : "");
}

void block_set_int(void * blk, const char * name, int32_t value)
{
    block_set(static_cast<Block *>(blk), name, std::to_string(value));
}

void parse(const std::string & text, Block & b)
{
    size_t at = 0;
    while (at < text.size()) {
        size_t end = text.find('\n', at);
        if (end == std::string::npos)
            end = text.size();
        const size_t eq = text.find('=', at);
        if (eq != std::string::npos && eq < end)
            b.values[text.substr(at, eq - at)] = text.substr(eq + 1, end - eq - 1);
        at = end + 1;
    }
}

std::wstring widen(const std::string & s)
{
    if (s.empty())
        return std::wstring();
    const int n = MultiByteToWideChar(CP_UTF8, 0, s.c_str(), int(s.size()), nullptr, 0);
    std::wstring out(size_t(n), L'\0');
    MultiByteToWideChar(CP_UTF8, 0, s.c_str(), int(s.size()), out.data(), n);
    return out;
}

int battle_point_allowed(const float pos[3], uint32_t, float margin)
{
    return pos[0] >= g_boundary_min[0] + margin && pos[0] <= g_boundary_max[0] - margin &&
           pos[2] >= g_boundary_min[1] + margin && pos[2] <= g_boundary_max[1] - margin;
}

bool read_boundary(const Block &b)
{
    const char *min_x = block_get(&b, "simBoundaryMinX");
    const char *min_z = block_get(&b, "simBoundaryMinZ");
    const char *max_x = block_get(&b, "simBoundaryMaxX");
    const char *max_z = block_get(&b, "simBoundaryMaxZ");
    if (!*min_x || !*min_z || !*max_x || !*max_z)
        return false;
    g_boundary_min[0] = std::strtof(min_x, nullptr);
    g_boundary_min[1] = std::strtof(min_z, nullptr);
    g_boundary_max[0] = std::strtof(max_x, nullptr);
    g_boundary_max[1] = std::strtof(max_z, nullptr);
    return g_boundary_min[0] < g_boundary_max[0] && g_boundary_min[1] < g_boundary_max[1];
}

void load_map(const WtoNavBlock & nb, Block & b)
{
    WtoNavLoadInfo info = {};
    std::string reason;
    if (g_pack.empty()) {
        reason = "no pack set for the simulated level";
    } else {
        wto_nav_protocol_setup(&nb);
        wto_nav_set_battle_point_check(read_boundary(b) ? battle_point_allowed : nullptr);
        wto_nav_load(widen(g_pack).c_str(), nullptr, &info);
        if (info.result != WTO_NAV_LOAD_OK) {
            reason = info.detail;
        } else if (!g_maps_dir.empty() && !g_level.empty() && !g_mission.empty()) {
            const std::string tag = g_variant.empty() ? "arcade" : g_variant;
            const std::string base = g_maps_dir + "/vantage/" + g_level + "." + g_mission + ".";
            WtoVantLoadInfo vinfo = {};
            wto_nav_load_vantage(widen(base + tag + ".wtovant").c_str(), &vinfo);
            if (vinfo.result == WTO_NAV_LOAD_MISSING && tag != "arcade")
                wto_nav_load_vantage(widen(base + "arcade.wtovant").c_str(), &vinfo);
        }
    }
    const bool ok = reason.empty();
    const bool fallback = std::string(block_get(&b, "allowFallback")) != "0";
    block_set(&b, "state", ok ? "loaded" : fallback ? "fallback" : "failed");
    block_set(&b, "fingerprint", "unknown");
    block_set(&b, "level", g_level);
    block_set(&b, "reason", reason);
    block_set_int(&b, "tiers", ok ? int32_t(info.tiers) : 0);
    block_set_int(&b, "covers", ok ? int32_t(info.covers) : 0);
}

}

void nav_set_pack(const std::string & packPath, const std::string & level)
{
    g_pack = packPath;
    g_level = level;
    g_maps_dir.clear();
    g_mission.clear();
    g_variant.clear();
}

void nav_set_vantage(const std::string & mapsDir, const std::string & mission, const std::string & variant)
{
    g_maps_dir = mapsDir;
    g_mission = mission;
    g_variant = variant;
}

std::string nav_request(const std::string & request)
{
    Block b;
    parse(request, b);
    WtoNavBlock nb;
    nb.blk = &b;
    nb.get_str = block_get;
    nb.set_str = block_set_str;
    nb.set_int = block_set_int;
    const std::string op = block_get(&b, "op");
    if (!wto_nav_protocol_query(&nb, op.c_str())) {
        if (op == "load_map") {
            load_map(nb, b);
        } else if (op == "prefetch") {
            block_set(&b, "state", "skipped");
            block_set(&b, "level", g_level);
            block_set(&b, "reason", "the simulator loads on load_map");
        } else if (op == "unload_map") {
            wto_nav_unload();
            block_set_int(&b, "ok", 1);
        } else {
            std::fprintf(stderr, "WTO_NAV|BAD_REQUEST|op=%s\n", op.c_str());
        }
    }
    std::string out;
    for (const auto & kv : b.reply)
        out += kv.first + "=" + kv.second + "\n";
    return out;
}

}
