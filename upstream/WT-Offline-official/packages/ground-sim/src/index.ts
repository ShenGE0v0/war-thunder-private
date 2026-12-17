/**
 * Ground AI lab: map data readers and the replay trace shared by the replay viewer (apps/ai-lab)
 * and the simulator (docs: tank-ai-revision-plan, section 3).
 */
export {
  NAV_AREA_NAMES, NAV_FLAG, NAV_TIER_NAMES, NavPackError, readNavPack,
  type NavCover, type NavHeader, type NavPack, type NavTactical, type NavTier,
} from './map/wtonav.ts';
export { GEO_CLASS_NAMES, GeoError, geoHeightAt, readGeo, type GeoData } from './map/wtogeo.ts';
export {
  SCENE_BUILD_DEFAULTS, SCENE_KIND_NAMES, buildMapScene, decodeMapScene, encodeMapScene, sceneHeightAt,
  type MapScene, type SceneBuildOptions, type SceneMesh, type SceneTerrain,
} from './map/scene.ts';
export { parsePois, type MapPoint, type MapPois } from './map/pois.ts';
export {
  BEHAVIOR_NAMES, BLOCK_NAMES, COMMAND_NAMES, DENY_NAMES, DUEL_NAMES, LANE_NAMES, LOOK_NAMES, STATE_NAMES,
  URGENCY_NAMES, VEHICLE_CLASS_NAMES, nameOf,
} from './trace/names.ts';
export { parseTraceLog } from './trace/parse.ts';
export type { BotSample, CapSample, TraceBattle, TraceEvent, TraceFrame, UnitSample } from './trace/types.ts';
