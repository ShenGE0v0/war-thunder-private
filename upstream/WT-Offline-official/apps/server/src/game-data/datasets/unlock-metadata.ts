/**
 * Datasets: unlock types, title prerequisites, unit_collector threshold, and
 * battle-progressable unlock rules extracted from char.vromfs.bin config/unlocks.blk.
 */
import type { BlkBlock } from '@wto/blk';
import { boolField, numberField, stringField, stringList } from './blk-fields.ts';
import type { Dataset } from './dataset.ts';

const UNLOCKS = 'config/unlocks.blk';
const UNIT_COLLECTOR_ID = 'unit_collector';

/** Maps every unlock id in config/unlocks.blk to its `type` ("medal", "title", "trophy_steam", ...). */
export const unlockTypes: Dataset<Readonly<Record<string, string>>> = {
  id: 'unlock-types',
  version: 1,
  extract: (source) => {
    const types: Record<string, string> = {};
    for (const entry of source.readBlk('char.vromfs.bin', UNLOCKS).blocks) {
      const id = stringField(entry, 'id');
      const type = stringField(entry, 'type');
      if (id && type) types[id] = type;
    }
    return types;
  },
};

/** Maps title unlock ids with `mode{ type:t="char_unlocks" }` to their prerequisite unlock ids. */
export const titlePrerequisites: Dataset<Readonly<Record<string, readonly string[]>>> = {
  id: 'title-prerequisites',
  version: 1,
  extract: (source) => {
    const result: Record<string, readonly string[]> = {};
    for (const entry of source.readBlk('char.vromfs.bin', UNLOCKS).blocks) {
      if (stringField(entry, 'type') !== 'title') continue;
      const id = stringField(entry, 'id');
      const mode = entry.blocks.find((block) => block.name === 'mode');
      if (!id || !mode || stringField(mode, 'type') !== 'char_unlocks') continue;
      const required = stringList(mode, 'unlock');
      if (required.length > 0) result[id] = required;
    }
    return result;
  },
};

/** Owned vehicle count required for the `unit_collector` showcase unlock (`char_aircrafts_count`). */
export const unitCollectorThreshold: Dataset<number> = {
  id: 'unit-collector-threshold',
  version: 1,
  extract: (source) => {
    const entry = source.readBlk('char.vromfs.bin', UNLOCKS).blocks
      .find((block) => stringField(block, 'id') === UNIT_COLLECTOR_ID);
    const mode = entry?.blocks.find((block) => block.name === 'mode');
    const num = mode ? numberField(mode, 'num') : undefined;
    if (num === undefined || !Number.isFinite(num) || num <= 0) {
      throw new Error(`config/unlocks.blk is missing a positive mode.num for ${UNIT_COLLECTOR_ID}`);
    }
    return Math.trunc(num);
  },
};

export type BattleUnlockModeType = 'killedPlayersScore' | 'killedPlayers' | 'missionsWonScore' | 'missionsPlayedScore';

export interface BattleUnlockRule {
  readonly id: string;
  readonly type: string;
  readonly modeType: BattleUnlockModeType;
  readonly num: number;
  readonly stages: readonly number[];
  readonly mulArcade: number;
  readonly mulRealistic: number;
  readonly mulHardcore: number;
  /** Repeated condition blocks are AND-ed; values within a single condition block are OR-ed. */
  readonly countryGroups?: readonly (readonly string[])[];
  readonly offenderTypeGroups?: readonly (readonly string[])[];
  readonly offenderUnitGroups?: readonly (readonly string[])[];
  readonly offenderTagGroups?: readonly (readonly string[])[];
  readonly targetTypeGroups?: readonly (readonly string[])[];
  readonly targetTagGroups?: readonly (readonly string[])[];
  readonly minActivity?: number;
  readonly maxPlace?: readonly [number, number, number];
  readonly minRank?: number;
  readonly maxRank?: number;
  readonly targetIncludePlayers?: boolean;
  readonly targetIncludeAi?: boolean;
}

const PROGRESSABLE_TYPES: ReadonlySet<string> = new Set([
  'medal', 'challenge', 'achievement', 'trophy_steam', 'title', 'decal', 'skin', 'attachable',
]);
const SUPPORTED_MODES: ReadonlySet<string> = new Set<BattleUnlockModeType>([
  'killedPlayersScore', 'killedPlayers', 'missionsWonScore', 'missionsPlayedScore',
]);
const ALWAYS_MET_CONDITIONS: ReadonlySet<string> = new Set(['online']);
const OFFLINE_PLATFORMS: ReadonlySet<string> = new Set(['win64', 'win32', 'win32_wow64']);

/** Battle-progressable unlock rules extracted from config/unlocks.blk. */
export const battleUnlockRules: Dataset<readonly BattleUnlockRule[]> = {
  id: 'battle-unlock-rules',
  version: 3,
  extract: (source) => source.readBlk('char.vromfs.bin', UNLOCKS).blocks.flatMap(battleRuleOf),
};

interface ParsedConditions {
  countryGroups: string[][];
  offenderTypeGroups: string[][];
  offenderUnitGroups: string[][];
  offenderTagGroups: string[][];
  targetTypeGroups: string[][];
  targetTagGroups: string[][];
  minActivity?: number;
  maxPlace?: [number, number, number];
  minRank?: number;
  maxRank?: number;
  targetIncludePlayers?: boolean;
  targetIncludeAi?: boolean;
}

function battleRuleOf(entry: BlkBlock): BattleUnlockRule[] {
  const id = stringField(entry, 'id');
  const type = stringField(entry, 'type');
  if (!id || !type || !PROGRESSABLE_TYPES.has(type)) return [];
  const mode = entry.blocks.find((block) => block.name === 'mode');
  if (!mode) return [];
  const modeType = stringField(mode, 'type');
  if (!modeType || !SUPPORTED_MODES.has(modeType)) return [];
  const num = Math.max(0, Math.trunc(numberField(mode, 'num') ?? 0));
  if (num <= 0) return [];

  const conditions = parseConditions(mode);
  if (!conditions) return [];
  const stages = entry.blocks
    .filter((block) => block.name === 'stage')
    .map((block) => Math.max(0, Math.trunc(numberField(block, 'param') ?? 0)))
    .filter((value) => value > 0)
    .sort((a, b) => a - b);

  return [assembleRule(id, type, modeType as BattleUnlockModeType, num, stages, mode, conditions)];
}

function assembleRule(
  id: string,
  type: string,
  modeType: BattleUnlockModeType,
  num: number,
  stages: readonly number[],
  mode: BlkBlock,
  cond: ParsedConditions,
): BattleUnlockRule {
  return {
    id,
    type,
    modeType,
    num,
    stages,
    mulArcade: Math.max(0, numberField(mode, 'mulArcade') ?? 1),
    mulRealistic: Math.max(0, numberField(mode, 'mulRealistic') ?? 1),
    mulHardcore: Math.max(0, numberField(mode, 'mulHardcore') ?? 1),
    ...(cond.countryGroups.length > 0 ? { countryGroups: cond.countryGroups } : {}),
    ...(cond.offenderTypeGroups.length > 0 ? { offenderTypeGroups: cond.offenderTypeGroups } : {}),
    ...(cond.offenderUnitGroups.length > 0 ? { offenderUnitGroups: cond.offenderUnitGroups } : {}),
    ...(cond.offenderTagGroups.length > 0 ? { offenderTagGroups: cond.offenderTagGroups } : {}),
    ...(cond.targetTypeGroups.length > 0 ? { targetTypeGroups: cond.targetTypeGroups } : {}),
    ...(cond.targetTagGroups.length > 0 ? { targetTagGroups: cond.targetTagGroups } : {}),
    ...(cond.minActivity !== undefined ? { minActivity: cond.minActivity } : {}),
    ...(cond.maxPlace ? { maxPlace: cond.maxPlace } : {}),
    ...(cond.minRank !== undefined ? { minRank: cond.minRank } : {}),
    ...(cond.maxRank !== undefined ? { maxRank: cond.maxRank } : {}),
    ...(cond.targetIncludePlayers !== undefined ? { targetIncludePlayers: cond.targetIncludePlayers } : {}),
    ...(cond.targetIncludeAi !== undefined ? { targetIncludeAi: cond.targetIncludeAi } : {}),
  };
}

function parseConditions(mode: BlkBlock): ParsedConditions | undefined {
  const acc: ParsedConditions = {
    countryGroups: [],
    offenderTypeGroups: [],
    offenderUnitGroups: [],
    offenderTagGroups: [],
    targetTypeGroups: [],
    targetTagGroups: [],
  };
  for (const cond of mode.blocks) {
    if (cond.name !== 'condition') continue;
    const condType = stringField(cond, 'type');
    if (!condType) return undefined;
    if (ALWAYS_MET_CONDITIONS.has(condType)) continue;
    if (!applyCondition(condType, cond, acc)) return undefined;
  }
  return acc;
}

function applyCondition(condType: string, cond: BlkBlock, acc: ParsedConditions): boolean {
  switch (condType) {
    case 'targetIsPlayer': return applyTargetIsPlayer(cond, acc);
    case 'playerPlatform': return platformAllowed(cond);
    case 'playerHasFeature': return featureAllowed(cond);
    case 'playerCountry': return pushNonEmpty(acc.countryGroups, stringList(cond, 'country'));
    case 'offenderType':
    case 'playerType': return pushNonEmpty(acc.offenderTypeGroups, stringList(cond, 'unitType'));
    case 'offenderUnit':
    case 'playerUnit': return pushNonEmpty(acc.offenderUnitGroups, stringList(cond, 'class'));
    case 'offenderTag': return pushNonEmpty(acc.offenderTagGroups, stringList(cond, 'tag'));
    case 'targetType': return pushNonEmpty(acc.targetTypeGroups, stringList(cond, 'unitType'));
    case 'targetTag': return pushNonEmpty(acc.targetTagGroups, stringList(cond, 'tag'));
    case 'activity': return applyMinActivity(cond, acc);
    case 'minStat': return applyMinStat(cond, acc);
    case 'playerUnitRank': return applyRankBounds(cond, acc);
    default: return false;
  }
}

function pushNonEmpty(groups: string[][], list: string[]): boolean {
  if (list.length === 0) return false;
  groups.push(list);
  return true;
}

function applyTargetIsPlayer(cond: BlkBlock, acc: ParsedConditions): boolean {
  const incPlayers = boolField(cond, 'includePlayers') ?? true;
  const incAi = boolField(cond, 'includeAI') ?? false;
  acc.targetIncludePlayers = acc.targetIncludePlayers === undefined ? incPlayers : acc.targetIncludePlayers && incPlayers;
  acc.targetIncludeAi = acc.targetIncludeAi === undefined ? incAi : acc.targetIncludeAi && incAi;
  return Boolean(acc.targetIncludePlayers || acc.targetIncludeAi);
}

function platformAllowed(cond: BlkBlock): boolean {
  const platforms = stringList(cond, 'platform');
  if (platforms.length === 0) return false;
  const hasWin = platforms.some((p) => OFFLINE_PLATFORMS.has(p));
  return boolField(cond, 'not') === true ? !hasWin : hasWin;
}

function featureAllowed(cond: BlkBlock): boolean {
  const features = stringList(cond, 'feature');
  // Regional restriction flags like UnlocksUnavailableForChina do not block offline play.
  return features.length > 0 && features.every((f) => f === 'UnlocksUnavailableForChina');
}

function applyMinActivity(cond: BlkBlock, acc: ParsedConditions): boolean {
  const percent = numberField(cond, 'percent');
  if (percent === undefined) return false;
  acc.minActivity = acc.minActivity === undefined ? percent : Math.max(acc.minActivity, percent);
  return true;
}

function applyMinStat(cond: BlkBlock, acc: ParsedConditions): boolean {
  if (stringField(cond, 'stat') !== 'place') return false;
  const val = cond.params.find((p) => p.name === 'value')?.value;
  let next: [number, number, number];
  if (val?.type === 'ipoint3') next = [val.value[0], val.value[1], val.value[2]];
  else if (val?.type === 'int') next = [val.value, val.value, val.value];
  else return false;
  acc.maxPlace = acc.maxPlace
    ? [Math.min(acc.maxPlace[0], next[0]), Math.min(acc.maxPlace[1], next[1]), Math.min(acc.maxPlace[2], next[2])]
    : next;
  return true;
}

function applyRankBounds(cond: BlkBlock, acc: ParsedConditions): boolean {
  const lo = numberField(cond, 'minRank');
  const hi = numberField(cond, 'maxRank');
  if (lo === undefined && hi === undefined) return false;
  if (lo !== undefined) acc.minRank = acc.minRank === undefined ? lo : Math.max(acc.minRank, lo);
  if (hi !== undefined) acc.maxRank = acc.maxRank === undefined ? hi : Math.min(acc.maxRank, hi);
  return true;
}
