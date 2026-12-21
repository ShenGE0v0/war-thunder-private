// daScript module `wto_sim`: what the ground AI simulator's scripts need from native code, the
// level geometry (rays, ground height, water) and the navigation engine behind "wtoNav" requests.
// The engine stand-ins of the simulator (Dacoll, RendInst, Mission...) are scripts built on it.
#include "daScript/misc/platform.h"

#include "daScript/ast/ast.h"
#include "daScript/ast/ast_interop.h"
#include "daScript/ast/ast_handle.h"

#include "sim_geo.h"
#include "sim_nav.h"

#include <cstdio>

namespace das {

// Loads the level geometry; prints why when it fails.
static bool wto_sim_geo_load(const char * path)
{
    std::string error;
    if (wto_sim::geo_load(path ? path : "", error)) {
        std::printf("WTO_SIM|GEO_LOADED|path=%s|tris=%u\n", path, wto_sim::geo_triangle_count());
        return true;
    }
    std::printf("WTO_SIM|GEO_FAILED|path=%s|reason=%s\n", path ? path : "", error.c_str());
    return false;
}

static float wto_sim_geo_height(float x, float z)
{
    return wto_sim::geo_height(x, z);
}

static float wto_sim_geo_water()
{
    return wto_sim::geo_water_level();
}

// Distance to the first hit of the ray, or -1; `kind` is 0 for terrain, else the object group.
static float wto_sim_geo_ray(float3 p, float3 dir, float len, int32_t mask, int32_t & kind, float3 & normal)
{
    const float pa[3] = { p.x, p.y, p.z };
    const float da[3] = { dir.x, dir.y, dir.z };
    const wto_sim::RayHit hit = wto_sim::geo_ray(pa, da, len, mask);
    kind = hit.kind;
    normal = float3(hit.normal[0], hit.normal[1], hit.normal[2]);
    return hit.dist;
}

static void wto_sim_nav_set_pack(const char * packPath, const char * level)
{
    wto_sim::nav_set_pack(packPath ? packPath : "", level ? level : "");
}

static void wto_sim_nav_set_vantage(const char * mapsDir, const char * mission, const char * tag)
{
    wto_sim::nav_set_vantage(mapsDir ? mapsDir : "", mission ? mission : "", tag ? tag : "");
}

static char * wto_sim_nav_request(const char * request, Context * context, LineInfoArg * at)
{
    const std::string reply = wto_sim::nav_request(request ? request : "");
    return context->allocateString(reply, at);
}

// The live runtime's ECS glue marks its event handlers and unit-query lambdas with [es(...)].
// The simulator has no entity managers, so the compile check of the live runtime only needs the
// annotation to accept its arguments: it leaves the function or block unchanged.
struct SimEsAnnotation : FunctionAnnotation {
    SimEsAnnotation() : FunctionAnnotation("es") {}
    bool apply(const FunctionPtr &, ModuleGroup &, AnnotationArgumentList &, string &) override { return true; }
    bool finalize(const FunctionPtr &, ModuleGroup &, AnnotationArgumentList &,
                  const AnnotationArgumentList &, string &) override { return true; }
    bool apply(ExprBlock *, ModuleGroup &, AnnotationArgumentList &, string &) override { return true; }
    bool finalize(ExprBlock *, ModuleGroup &, AnnotationArgumentList &,
                  const AnnotationArgumentList &, string &) override { return true; }
};

class Module_WtoSim : public Module {
public:
    Module_WtoSim() : Module("wto_sim") {
        ModuleLibrary lib;
        lib.addModule(this);
        lib.addBuiltInModule();
        addAnnotation(new SimEsAnnotation());
        addConstant(*this, "WTO_SIM_RAY_TERRAIN", int32_t(wto_sim::RAY_TERRAIN));
        addConstant(*this, "WTO_SIM_RAY_HARD", int32_t(wto_sim::RAY_HARD));
        addConstant(*this, "WTO_SIM_RAY_BRIDGE", int32_t(wto_sim::RAY_BRIDGE));
        addConstant(*this, "WTO_SIM_RAY_CRUSHABLE", int32_t(wto_sim::RAY_CRUSHABLE));
        addConstant(*this, "WTO_SIM_RAY_TREE", int32_t(wto_sim::RAY_TREE));
        addConstant(*this, "WTO_SIM_RAY_PLATFORM", int32_t(wto_sim::RAY_PLATFORM));
        addConstant(*this, "WTO_SIM_RAY_ALL", int32_t(wto_sim::RAY_ALL));
        addExtern<DAS_BIND_FUN(wto_sim_geo_load)>(*this, lib, "wto_sim_geo_load",
            SideEffects::modifyExternal, "wto_sim_geo_load")->args({"path"});
        addExtern<DAS_BIND_FUN(wto_sim_geo_height)>(*this, lib, "wto_sim_geo_height",
            SideEffects::accessExternal, "wto_sim_geo_height")->args({"x", "z"});
        addExtern<DAS_BIND_FUN(wto_sim_geo_water)>(*this, lib, "wto_sim_geo_water",
            SideEffects::accessExternal, "wto_sim_geo_water");
        addExtern<DAS_BIND_FUN(wto_sim_geo_ray)>(*this, lib, "wto_sim_geo_ray",
            SideEffects::modifyArgumentAndExternal, "wto_sim_geo_ray")
            ->args({"p", "dir", "len", "mask", "kind", "normal"});
        addExtern<DAS_BIND_FUN(wto_sim_nav_set_pack)>(*this, lib, "wto_sim_nav_set_pack",
            SideEffects::modifyExternal, "wto_sim_nav_set_pack")->args({"pack", "level"});
        addExtern<DAS_BIND_FUN(wto_sim_nav_set_vantage)>(*this, lib, "wto_sim_nav_set_vantage",
            SideEffects::modifyExternal, "wto_sim_nav_set_vantage")->args({"mapsDir", "mission", "tag"});
        addExtern<DAS_BIND_FUN(wto_sim_nav_request)>(*this, lib, "wto_sim_nav_request",
            SideEffects::modifyExternal, "wto_sim_nav_request")->args({"request", "context", "at"});
    }
};

REGISTER_DYN_MODULE(Module_WtoSim, Module_WtoSim);
}

REGISTER_MODULE_IN_NAMESPACE(Module_WtoSim, das);
