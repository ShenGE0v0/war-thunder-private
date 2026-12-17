// The simulator's world geometry: the level's terrain heightmap and the collision triangles of its
// placed objects, read from the navigation extractor's `.wtogeo` (native/wto-nav/wto_nav_format.h),
// which is also what the AI lab's 3D view draws. Rays answer the AI script's line of sight, ground
// and obstacle probes in place of the engine's traces.
#pragma once

#include <cstdint>
#include <string>

namespace wto_sim {

// Ray masks: terrain plus groups of WtoObstacleClass.
enum RayMask : int {
    RAY_TERRAIN = 1,
    RAY_HARD = 2,        // buildings, rocks, walls (hard solid and hard without cover)
    RAY_BRIDGE = 4,      // bridge decks
    RAY_CRUSHABLE = 8,   // fences, bushes, light objects a tank drives through
    RAY_TREE = 16,       // tree trunks
    RAY_PLATFORM = 32,   // walkable tops of placed objects
    RAY_ALL = 63,
};

// What a ray hit: -1 nothing, 0 terrain, otherwise the RayMask bit of the object group.
struct RayHit {
    float dist = -1.0f;
    int kind = -1;
    float normal[3] = { 0.0f, 1.0f, 0.0f };
};

// Loads the geometry; on failure returns false and `error` says why. Replaces what was loaded.
bool geo_load(const std::string & path, std::string & error);
bool geo_loaded();
// Bilinear terrain height (clamped to the heightmap); 0 when nothing is loaded.
float geo_height(float x, float z);
// The level's water level, or -1e6 when it has none.
float geo_water_level();
// First hit of the ray p + dir * t for t in [0, len], against what `mask` selects. `dir` is unit.
RayHit geo_ray(const float p[3], const float dir[3], float len, int mask);
// Triangles kept after dropping buried faces, and grid cells, for the load log.
uint32_t geo_triangle_count();

}
