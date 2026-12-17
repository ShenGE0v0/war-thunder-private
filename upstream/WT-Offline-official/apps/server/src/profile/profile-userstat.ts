/**
 * Persistent player combat statistics stored in the server-only `wtoUserstat` profile block
 * (stripped on the wire by clientProfile.ts so the client profile keeps its stock shape).
 */
import { ensureBlock, findBlock, setParam, type BlkBlock } from '@wto/blk';
import type { ModeDifficulty, UnitClass } from '../game-modes/catalogue/game-mode-declaration.ts';
import type { TechTree } from '../research/tech-tree.ts';
import { intField } from './blk-fields.ts';

/** Server-only block in the saved profile; stripped on the wire by clientProfile(). */
export const USERSTAT_BLOCK = 'wtoUserstat';
export const SUMMARY_BLOCK = 'summary';
export const USERSTAT_SECTION = 'userstat';
export const MODES_SECTION = 'modes';

const PVP_MODE = 'pvp_played';
const PVE_MODE = 'single_played';
const TOTAL_BUCKET = 'total';
const ATOMIC_ACE_COUNTER = 'atomic_ace__counter';
const PEACEMAKER_COUNTER = 'peacemaker__counter';
const MS_PER_DAY = 86_400_000;

/** `userstat` (service records) uses egd lowercase names: arcade / historical / simulation. */
const USERSTAT_DIFF_KEY: Readonly<Record<ModeDifficulty, 'arcade' | 'historical' | 'simulation'>> = {
  arcade: 'arcade',
  realistic: 'historical',
  simulator: 'simulation',
};

/** `summary` (profile stats page) uses `g_difficulty.name`: arcade / realistic / simulator. */
const SUMMARY_DIFF_KEY: Readonly<Record<ModeDifficulty, 'arcade' | 'realistic' | 'simulator'>> = {
  arcade: 'arcade',
  realistic: 'realistic',
  simulator: 'simulator',
};

/** Valid `statsFm` keys in scripts/user/userInfoStats.nut. */
const SUMMARY_FM_CLASSES: ReadonlySet<string> = new Set([
  'fighter', 'bomber', 'assault', 'helicopter',
  'tank', 'tank_destroyer', 'heavy_tank', 'SPAA',
  'torpedo_boat', 'gun_boat', 'torpedo_gun_boat', 'submarine_chaser',
  'destroyer', 'naval_ferry_barge', 'cruiser',
]);

export interface BattleVehicleStat {
  readonly vehicle: string;
  readonly flyouts: number;
  readonly deaths: number;
  readonly timePlayedSec: number;
  readonly airKills: number;
  readonly groundKills: number;
  readonly navalKills: number;
  readonly wpTotal: number;
  readonly expTotal: number;
}

export interface BattleUserstatInput {
  readonly difficulty: ModeDifficulty;
  readonly requiredClass?: UnitClass;
  /** PvE assault battles record into `summary/single_played` only and do not touch PvP stats. */
  readonly isPve?: boolean;
  readonly win: boolean;
  readonly vehicles: readonly BattleVehicleStat[];
  readonly aiKills?: number;
  readonly score?: number;
  readonly relPositionPermille?: number;
  readonly nuclearStrikes?: number;
  readonly peacefulAtoms?: number;
  readonly techTree: TechTree;
}

/** Number of nuclear bombs dropped by the player across settled battles. */
export function atomicAceCount(profile: BlkBlock): number {
  const root = findBlock(profile, USERSTAT_BLOCK);
  return root ? intField(root, ATOMIC_ACE_COUNTER) : 0;
}

/** Number of nuclear carriers shot down by the player across settled battles. */
export function peacemakerCount(profile: BlkBlock): number {
  const root = findBlock(profile, USERSTAT_BLOCK);
  return root ? intField(root, PEACEMAKER_COUNTER) : 0;
}

/** Accumulate one settled battle into the saved profile's persistent `wtoUserstat` block. */
export function recordBattleUserstat(profile: BlkBlock, input: BattleUserstatInput): void {
  const root = ensureBlock(profile, USERSTAT_BLOCK);
  const today = currentUnixDay();
  if (intField(root, 'registerDay') <= 0) setParam(root, 'registerDay', { type: 'int', value: today });
  setParam(root, 'lastDay', { type: 'int', value: today });

  const nukes = Math.max(0, Math.trunc(input.nuclearStrikes ?? 0));
  if (nukes > 0) addInt(root, ATOMIC_ACE_COUNTER, nukes);
  const peacemakers = Math.max(0, Math.trunc(input.peacefulAtoms ?? 0));
  if (peacemakers > 0) addInt(root, PEACEMAKER_COUNTER, peacemakers);
  if (input.vehicles.length === 0) return;

  const summaryMode = input.isPve ? PVE_MODE : PVP_MODE;
  const summaryDiff = ensureBlock(ensureBlock(ensureBlock(root, SUMMARY_BLOCK), summaryMode), SUMMARY_DIFF_KEY[input.difficulty]);
  const userstatTotal = input.isPve
    ? undefined
    : ensureBlock(ensureBlock(ensureBlock(root, USERSTAT_SECTION), USERSTAT_DIFF_KEY[input.difficulty]), TOTAL_BUCKET);

  addInt(summaryDiff, 'missionsComplete', 1);
  if (input.win) addInt(summaryDiff, 'victories', 1);
  const totals = accumulateVehicles(summaryDiff, userstatTotal, input);
  if (!input.isPve) recordLeaderboardMode(root, input, totals);
}

interface BattleTotals {
  flyouts: number;
  deaths: number;
  playerKills: number;
}

function accumulateVehicles(
  summaryDiff: BlkBlock,
  userstatTotal: BlkBlock | undefined,
  input: BattleUserstatInput,
): BattleTotals {
  const totals: BattleTotals = { flyouts: 0, deaths: 0, playerKills: 0 };
  for (const item of input.vehicles) {
    const flyouts = Math.max(0, Math.trunc(item.flyouts));
    const deaths = Math.max(0, Math.trunc(item.deaths));
    const timeSec = Math.max(0, Math.round(item.timePlayedSec));
    const airKills = Math.max(0, Math.trunc(item.airKills));
    const groundKills = Math.max(0, Math.trunc(item.groundKills));
    const navalKills = Math.max(0, Math.trunc(item.navalKills));

    totals.flyouts += flyouts;
    totals.deaths += deaths;
    totals.playerKills += airKills + groundKills + navalKills;

    addInt(summaryDiff, 'respawns', flyouts);
    addInt(summaryDiff, 'air_kills', airKills);
    addInt(summaryDiff, 'ground_kills', groundKills);
    addInt(summaryDiff, 'naval_kills', navalKills);

    const fm = fmClassOf(input.techTree, item.vehicle);
    if (fm && timeSec > 0) addInt(ensureBlock(summaryDiff, fm), 'timePlayed', timeSec);
    if (userstatTotal) {
      recordVehicleUserstat(userstatTotal, item, input.win, flyouts, deaths, airKills, groundKills, navalKills);
    }
  }
  return totals;
}

function recordVehicleUserstat(
  userstatTotal: BlkBlock,
  item: BattleVehicleStat,
  win: boolean,
  flyouts: number,
  deaths: number,
  airKills: number,
  groundKills: number,
  navalKills: number,
): void {
  const vehicleBlock = ensureBlock(userstatTotal, item.vehicle);
  addInt(vehicleBlock, win ? 'victories' : 'defeats', 1);
  addInt(vehicleBlock, 'flyouts', flyouts);
  addInt(vehicleBlock, 'deaths', deaths);
  addInt(vehicleBlock, 'air_kills', airKills);
  addInt(vehicleBlock, 'ground_kills', groundKills);
  addInt(vehicleBlock, 'naval_kills', navalKills);
  addInt(vehicleBlock, 'wp_total', Math.max(0, Math.round(item.wpTotal)));
  addInt(vehicleBlock, 'online_exp_total', Math.max(0, Math.round(item.expTotal)));
}

function recordLeaderboardMode(root: BlkBlock, input: BattleUserstatInput, totals: BattleTotals): void {
  const lbMode = leaderboardModeKey(input.requiredClass, input.difficulty);
  if (!lbMode) return;
  const modeBlock = ensureBlock(ensureBlock(root, MODES_SECTION), lbMode);
  addInt(modeBlock, 'sessions', 1);
  if (input.win) addInt(modeBlock, 'victories', 1);
  addInt(modeBlock, 'flyouts', totals.flyouts);
  addInt(modeBlock, 'deaths', totals.deaths);
  addInt(modeBlock, 'kills_player_or_bot', totals.playerKills);
  addInt(modeBlock, 'kills_ai', Math.max(0, Math.trunc(input.aiKills ?? 0)));
  addInt(modeBlock, 'score', Math.max(0, Math.trunc(input.score ?? 0)));
  addInt(modeBlock, 'rel_pos_sum', Math.max(0, Math.trunc(input.relPositionPermille ?? 1000)));
}

function leaderboardModeKey(unitClass: UnitClass | undefined, difficulty: ModeDifficulty): string | undefined {
  if (!unitClass) return undefined;
  const diffSuffix = difficulty === 'simulator' ? 'simulation' : difficulty;
  if (unitClass === 'tank') return `tank_${diffSuffix}`;
  if (unitClass === 'helicopter') return difficulty === 'arcade' ? 'helicopter_arcade' : `air_${diffSuffix}`;
  if (unitClass === 'aircraft') return `air_${diffSuffix}`;
  if (unitClass === 'ship') return `test_ship_${diffSuffix}`;
  return undefined;
}

function fmClassOf(techTree: TechTree, vehicleName: string): string | undefined {
  const unitClass = techTree.vehicle(vehicleName)?.unitClass;
  if (!unitClass) return undefined;
  const stripped = unitClass.replace(/^exp_/, '');
  return SUMMARY_FM_CLASSES.has(stripped) ? stripped : undefined;
}

function currentUnixDay(): number {
  return Math.floor(Date.now() / MS_PER_DAY);
}

function addInt(block: BlkBlock, name: string, delta: number): void {
  if (delta <= 0) return;
  const next = Math.min(0x7fffffff, intField(block, name) + delta);
  setParam(block, name, { type: 'int', value: next });
}
