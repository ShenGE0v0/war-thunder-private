/**
 * Earned unlocks in the profile.
 *
 *   unlocks{
 *     unlock{ item:t="country_usa"  cachedIndex:i=-1  expired:b=no  earned:b=yes }
 *   }
 *
 * The client's profile reader (aces.exe 2.61.0.37 0x919060, from 0x91bad2) walks the
 * sub-blocks of "unlocks" named "unlock" and reads each one's parameters in this order,
 * matching every position by name:
 *   item:t               the unlock's id from config/unlocks.blk; must come first
 *                        ("TROPHY: Bad DataBlock for unlock - NO id param" otherwise)
 *   cachedIndex:i        optional; the unlock's position in the client's table, only a
 *                        lookup hint: a negative value makes the client look it up by name
 *                        (0x91c052)
 *   expired:b            optional
 *   removeTimeMinutes:i  optional
 *   earned:b             only "earned:b=yes" marks the unlock earned (0x91c289..0x91c2b7
 *                        sets the flag that the script function is_unlocked, 0x179eae0,
 *                        reads); without it the unlock is registered but not earned
 * The client's own profile writer (0x91cd6f..) emits the same head: item, cachedIndex,
 * expired, then removeTimeMinutes when set, then earned.
 */
import { ensureBlock, findParam, type BlkBlock, type BlkParam } from '@wto/blk';

const UNLOCKS = 'unlocks';
const UNLOCK = 'unlock';
const ITEM = 'item';

/** The unlocks recorded as earned. */
export function earnedUnlocks(profile: BlkBlock): Set<string> {
  const unlocks = profile.blocks.find((block) => block.name === UNLOCKS);
  const earned = new Set<string>();
  for (const unlock of unlocks?.blocks ?? []) {
    const name = unlockName(unlock);
    const flag = findParam(unlock, 'earned')?.value;
    if (name !== undefined && flag?.type === 'bool' && flag.value) earned.add(name);
  }
  return earned;
}

/** Progress state of one unlock entry in `unlocks{ unlock{ ... } }`. */
export interface UnlockProgressState {
  readonly earned: boolean;
  readonly stage: number;
  readonly progress: number;
}

/** Read all unlock progress entries indexed by unlock id (O(U) single pass). */
export function allUnlockProgress(profile: BlkBlock): Map<string, UnlockProgressState> {
  const result = new Map<string, UnlockProgressState>();
  const unlocks = profile.blocks.find((block) => block.name === UNLOCKS);
  for (const entry of unlocks?.blocks ?? []) {
    const name = unlockName(entry);
    if (name !== undefined) result.set(name, readEntryProgress(entry));
  }
  return result;
}

/** Read current progress state of one unlock entry. */
export function unlockProgress(profile: BlkBlock, name: string): UnlockProgressState {
  const unlocks = profile.blocks.find((block) => block.name === UNLOCKS);
  const entry = unlocks?.blocks.find((unlock) => unlockName(unlock) === name);
  return entry ? readEntryProgress(entry) : { earned: false, stage: 0, progress: 0 };
}

function readEntryProgress(entry: BlkBlock): UnlockProgressState {
  const earnedVal = findParam(entry, 'earned')?.value;
  const stageVal = findParam(entry, 'stage')?.value;
  const progressVal = findParam(entry, 'progress')?.value;
  return {
    earned: earnedVal?.type === 'bool' && earnedVal.value,
    stage: stageVal?.type === 'int' ? Math.max(0, stageVal.value) : 0,
    progress: progressVal?.type === 'int' ? Math.max(0, progressVal.value) : 0,
  };
}

/**
 * Indexed writer over `unlocks{ unlock{ ... } }` for batch updates (e.g. advancing 5,000+
 * battle unlock rules in O(R + U) instead of O(R * U)).
 */
export class UnlockProgressIndex {
  readonly #unlocks: BlkBlock;
  readonly #byName = new Map<string, BlkBlock>();

  constructor(profile: BlkBlock) {
    this.#unlocks = ensureBlock(profile, UNLOCKS);
    for (const entry of this.#unlocks.blocks) {
      const name = unlockName(entry);
      if (name !== undefined) this.#byName.set(name, entry);
    }
  }

  get(name: string): UnlockProgressState {
    const entry = this.#byName.get(name);
    return entry ? readEntryProgress(entry) : { earned: false, stage: 0, progress: 0 };
  }

  set(name: string, progress: number, stage: number, earned: boolean): void {
    const params = unlockParams(name, progress, stage, earned);
    const existing = this.#byName.get(name);
    if (existing) {
      existing.params = params;
      return;
    }
    const created: BlkBlock = { name: UNLOCK, params, blocks: [] };
    this.#unlocks.blocks.push(created);
    this.#byName.set(name, created);
  }
}

/** Record the unlock as earned, rewriting an existing entry for it. */
export function addUnlock(profile: BlkBlock, name: string): void {
  const current = unlockProgress(profile, name);
  setUnlockProgress(profile, name, current.progress, current.stage, true);
}

export interface TitleEligibilityLookup {
  typeOf(id: string): string | undefined;
  titlePrerequisites(id: string): readonly string[] | undefined;
}

/**
 * Whether `title` is a valid, earned title for this profile (either earned directly or granted by
 * `char_unlocks` prerequisites). Empty string is always valid (clears the title).
 */
export function isTitleEligible(
  profile: BlkBlock,
  title: string,
  unlocks?: TitleEligibilityLookup,
): boolean {
  if (title === '') return true;
  const earned = earnedUnlocks(profile);
  if (unlocks) {
    if (unlocks.typeOf(title) !== 'title') return false;
    if (earned.has(title)) return true;
    const prereqs = unlocks.titlePrerequisites(title);
    return prereqs !== undefined && prereqs.length > 0 && prereqs.every((req) => earned.has(req));
  }
  return earned.has(title);
}

/**
 * Write an unlock entry's progress, stage, and earned flag in the exact parameter order the
 * client's sequential unlock reader expects (aces.exe 2.61.0.71 0x91e588..0x91f246):
 *   item, cachedIndex, expired, earned, [stage], [progress].
 */
export function setUnlockProgress(
  profile: BlkBlock,
  name: string,
  progress: number,
  stage: number,
  earned: boolean,
): void {
  const unlocks = ensureBlock(profile, UNLOCKS);
  const existing = unlocks.blocks.find((unlock) => unlockName(unlock) === name);
  const params = unlockParams(name, progress, stage, earned);
  if (existing) existing.params = params;
  else unlocks.blocks.push({ name: UNLOCK, params, blocks: [] });
}

function unlockParams(name: string, progress: number, stage: number, earned: boolean): BlkParam[] {
  const params: BlkParam[] = [
    { name: ITEM, value: { type: 'string', value: name } },
    { name: 'cachedIndex', value: { type: 'int', value: -1 } },
    { name: 'expired', value: { type: 'bool', value: false } },
    { name: 'earned', value: { type: 'bool', value: earned } },
  ];
  if (stage > 0) params.push({ name: 'stage', value: { type: 'int', value: Math.trunc(stage) } });
  if (progress > 0) params.push({ name: 'progress', value: { type: 'int', value: Math.trunc(progress) } });
  return params;
}

function unlockName(unlock: BlkBlock): string | undefined {
  if (unlock.name !== UNLOCK) return undefined;
  const item = findParam(unlock, ITEM)?.value;
  return item?.type === 'string' ? item.value : undefined;
}
