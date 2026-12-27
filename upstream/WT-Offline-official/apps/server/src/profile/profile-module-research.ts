/**
 * Modification research in the profile:
 *
 *   modsResearch{ us_m22_locust_new_tank_tracks{ us_m22_locust_new_tank_tracks:i64=120 modStatus:i=2 } }
 *
 * One block per modification of an owned vehicle that is not bought yet, named
 * <vehicle>_<modification>. In aces.exe (2.63.0.15 0x1409e6f77 -> 0x1409ea5b0 -> 0x1409d8a20),
 * each subblock reads the earned RP int64 under a parameter carrying the same <vehicle>_<modification>
 * name (unlike unitResearch which uses `exp`), alongside `modStatus:i` (default 1 = locked) and
 * `goldSpent:i` (which the offline service never sets). Reads also accept the legacy `exp` parameter
 * so existing saves migrate seamlessly on the next `refreshModuleState` pass. An entry is always
 * rewritten whole, so it holds nothing else.
 */
import { ensureBlock, findBlock, findParam, type BlkBlock, type BlkParam } from '@wto/blk';
import { recordName } from './profile-modifications.ts';

const MODS_RESEARCH = 'modsResearch';
const STATUS = 'modStatus';
const LEGACY_RESEARCH_POINTS = 'exp';
const LOCKED = 1;

export function readModuleResearchPoints(entry: BlkBlock | undefined, key: string): number {
  if (!entry) return 0;
  const value = (findParam(entry, key) ?? findParam(entry, LEGACY_RESEARCH_POINTS))?.value;
  if (value?.type === 'int64') return Number(value.value);
  return value?.type === 'int' ? value.value : 0;
}

export function moduleResearchPoints(profile: BlkBlock, vehicle: string, modification: string): number {
  const key = recordName(vehicle, modification);
  return readModuleResearchPoints(entryOf(profile, key), key);
}

export function setModuleResearchPoints(profile: BlkBlock, vehicle: string, modification: string, amount: number): void {
  writeEntry(profile, vehicle, modification, amount, moduleStatusOf(profile, vehicle, modification));
}

export function setModuleStatus(profile: BlkBlock, vehicle: string, modification: string, status: number): void {
  writeEntry(profile, vehicle, modification, moduleResearchPoints(profile, vehicle, modification), status);
}

export function removeModuleResearch(profile: BlkBlock, vehicle: string, modification: string): void {
  const block = findBlock(profile, MODS_RESEARCH);
  const name = recordName(vehicle, modification);
  if (block) block.blocks = block.blocks.filter((entry) => entry.name !== name);
}

function moduleStatusOf(profile: BlkBlock, vehicle: string, modification: string): number {
  const entry = entryOf(profile, recordName(vehicle, modification));
  const value = entry && findParam(entry, STATUS)?.value;
  return value?.type === 'int' ? value.value : LOCKED;
}

function writeEntry(profile: BlkBlock, vehicle: string, modification: string, researchPoints: number, status: number): void {
  const key = recordName(vehicle, modification);
  const params: BlkParam[] = [];
  if (researchPoints) params.push({ name: key, value: { type: 'int64', value: BigInt(researchPoints) } });
  params.push({ name: STATUS, value: { type: 'int', value: status } });
  ensureBlock(ensureBlock(profile, MODS_RESEARCH), key).params = params;
}

function entryOf(profile: BlkBlock, key: string): BlkBlock | undefined {
  const block = findBlock(profile, MODS_RESEARCH);
  return block && findBlock(block, key);
}
