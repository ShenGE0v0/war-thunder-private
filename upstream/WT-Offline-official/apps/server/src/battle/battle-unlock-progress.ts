/**
 * Advances battle-progressable medals, challenges, achievements, and titles from config/unlocks.blk
 * after each settled battle (`killedPlayersScore`, `killedPlayers`, `missionsWonScore`,
 * `missionsPlayedScore`), applying the mode's difficulty multipliers (mulArcade/mulRealistic/mulHardcore).
 */
import { ensureBlock, findParam, setParam, type BlkBlock } from '@wto/blk';
import type { BattleUnlockRule } from '../game-data/datasets/unlock-metadata.ts';
import type { ModeDifficulty } from '../game-modes/catalogue/game-mode-declaration.ts';
import { UnlockProgressIndex } from '../profile/profile-unlocks.ts';
import { USERSTAT_BLOCK } from '../profile/profile-userstat.ts';
import type { TechTree } from '../research/tech-tree.ts';
import { vehicleTypeOfClass, type VehicleType } from '../research/vehicle-types.ts';
import { ExpEvent } from './battle-economy.ts';
import type { BattleReport } from './battle-report.ts';

export interface BattleUnlockContext {
  readonly difficulty: ModeDifficulty;
  readonly country: string;
  readonly win: boolean;
  readonly activity: number;
  readonly report: BattleReport;
  readonly techTree: TechTree;
}

interface KillFact {
  readonly offender: string;
  readonly victim: string;
  readonly victimExpClass: string;
  readonly victimIsPlayer: boolean;
}

interface EvaluatedBattle {
  readonly difficulty: ModeDifficulty;
  readonly country: string;
  readonly win: boolean;
  readonly activityPct: number;
  readonly teamPlace: number | undefined;
  readonly playedUnits: readonly string[];
  readonly kills: readonly KillFact[];
  readonly techTree: TechTree;
}

const KILL_CODES: ReadonlySet<number> = new Set([ExpEvent.KILL, ExpEvent.KILL_GROUND, ExpEvent.KILL_HUMAN]);
/** Fixed-point denominator for fractional progress remainders (avoids BLK Float32 drift). */
const FRAC_SCALE = 10_000;

const UNIT_TYPE_TOKEN: Partial<Record<VehicleType, string>> = {
  Aircraft: 'aircraft',
  Tank: 'tank',
  Ship: 'ship',
  Boat: 'boat',
  Helicopter: 'helicopter',
  Human: 'human',
};

export function advanceBattleUnlocks(
  profile: BlkBlock,
  ctx: BattleUnlockContext,
  rules: readonly BattleUnlockRule[],
): void {
  if (rules.length === 0) return;
  const playedUnits = [...new Set(ctx.report.lives.map((life) => stripFolder(life.unit)))];
  if (playedUnits.length === 0) return;

  const battle: EvaluatedBattle = {
    difficulty: ctx.difficulty,
    country: normalizeCountry(ctx.country),
    win: ctx.win,
    activityPct: ctx.activity * 100,
    teamPlace: localTeamPlace(ctx.report),
    playedUnits,
    kills: collectKillFacts(ctx.report),
    techTree: ctx.techTree,
  };
  const index = new UnlockProgressIndex(profile);
  let fracBlock: BlkBlock | undefined;

  for (const rule of rules) {
    const current = index.get(rule.id);
    if (current.earned && current.progress >= rule.num) continue;
    const delta = ruleDelta(rule, battle);
    if (delta <= 0) continue;
    const wholeDelta = accumulateDelta(delta, rule.id, () => {
      fracBlock ??= ensureBlock(ensureBlock(profile, USERSTAT_BLOCK), 'unlockFrac');
      return fracBlock;
    });
    if (wholeDelta <= 0) continue;
    const nextProgress = Math.min(rule.num, current.progress + wholeDelta);
    const completedStages = rule.stages.filter((threshold) => nextProgress >= threshold).length;
    index.set(rule.id, nextProgress, Math.max(current.stage, completedStages), current.earned || nextProgress >= rule.num);
  }
}

function collectKillFacts(report: BattleReport): KillFact[] {
  return report.events
    .filter((event) => !event.friendly && KILL_CODES.has(event.code))
    .map((event) => ({
      offender: stripFolder(event.unit),
      victim: stripFolder(event.victim),
      victimExpClass: event.expClass,
      victimIsPlayer: event.victimIsPlayer,
    }));
}

function ruleDelta(rule: BattleUnlockRule, battle: EvaluatedBattle): number {
  const mul = difficultyMultiplier(rule, battle.difficulty);
  if (mul <= 0) return 0;
  if (rule.countryGroups && !rule.countryGroups.every((group) => group.includes(battle.country))) return 0;
  if (rule.minActivity !== undefined && battle.activityPct < rule.minActivity) return 0;
  if (rule.maxPlace && (battle.teamPlace === undefined || battle.teamPlace > maxPlaceForDifficulty(rule.maxPlace, battle.difficulty))) {
    return 0;
  }

  if (rule.modeType === 'killedPlayersScore' || rule.modeType === 'killedPlayers') {
    const allowPlayers = rule.targetIncludePlayers ?? true;
    const allowAi = rule.targetIncludeAi ?? false;
    let matched = 0;
    for (const kill of battle.kills) {
      if (kill.victimIsPlayer ? !allowPlayers : !allowAi) continue;
      if (!matchesOffender(kill.offender, rule, battle.techTree)) continue;
      if (!matchesTarget(kill.victim, kill.victimExpClass, rule, battle.techTree)) continue;
      matched++;
    }
    return matched * mul;
  }
  if (rule.modeType === 'missionsWonScore') {
    return battle.win && battle.playedUnits.some((unit) => matchesOffender(unit, rule, battle.techTree)) ? mul : 0;
  }
  return battle.playedUnits.some((unit) => matchesOffender(unit, rule, battle.techTree)) ? mul : 0;
}

function accumulateDelta(delta: number, ruleId: string, getFracBlock: () => BlkBlock): number {
  const scaledDelta = Math.round(delta * FRAC_SCALE);
  if (scaledDelta <= 0) return 0;
  let wholeDelta = Math.trunc(scaledDelta / FRAC_SCALE);
  const fracScaled = scaledDelta % FRAC_SCALE;
  if (fracScaled <= 0) return wholeDelta;

  const fracBlock = getFracBlock();
  const prevParam = findParam(fracBlock, ruleId)?.value;
  const prevScaled = prevParam?.type === 'int'
    ? prevParam.value
    : prevParam?.type === 'real'
      ? Math.round(prevParam.value * FRAC_SCALE)
      : 0;
  const combined = prevScaled + fracScaled;
  wholeDelta += Math.trunc(combined / FRAC_SCALE);
  setParam(fracBlock, ruleId, { type: 'int', value: combined % FRAC_SCALE });
  return wholeDelta;
}

function difficultyMultiplier(rule: BattleUnlockRule, difficulty: ModeDifficulty): number {
  if (difficulty === 'arcade') return rule.mulArcade;
  if (difficulty === 'realistic') return rule.mulRealistic;
  return rule.mulHardcore;
}

function maxPlaceForDifficulty(place: readonly [number, number, number], difficulty: ModeDifficulty): number {
  if (difficulty === 'arcade') return place[0];
  if (difficulty === 'realistic') return place[1];
  return place[2];
}

function localTeamPlace(report: BattleReport): number | undefined {
  const local = report.players.find((p) => p.id === report.localPlayerId);
  if (!local) return undefined;
  const teammates = report.players
    .filter((p) => p.team === local.team)
    .sort((a, b) => b.score - a.score);
  const index = teammates.findIndex((p) => p.id === local.id);
  return index >= 0 ? index + 1 : undefined;
}

function matchesOffender(unitName: string, rule: BattleUnlockRule, techTree: TechTree): boolean {
  if (rule.offenderUnitGroups && !rule.offenderUnitGroups.every((group) => group.includes(unitName))) return false;
  const vehicle = techTree.vehicle(unitName);
  if (rule.offenderTypeGroups) {
    const token = vehicle && UNIT_TYPE_TOKEN[vehicle.type];
    if (!token || !rule.offenderTypeGroups.every((group) => matchesUnitType(group, token))) return false;
  }
  if (rule.offenderTagGroups && (!vehicle || !rule.offenderTagGroups.every((group) => matchesTags(group, vehicle.country, vehicle.unitClass)))) {
    return false;
  }
  if (rule.minRank !== undefined && (!vehicle || vehicle.rank < rule.minRank)) return false;
  if (rule.maxRank !== undefined && (!vehicle || vehicle.rank > rule.maxRank)) return false;
  return true;
}

function matchesTarget(victimName: string, victimExpClass: string, rule: BattleUnlockRule, techTree: TechTree): boolean {
  const vehicle = techTree.vehicle(victimName);
  const type = vehicle?.type ?? vehicleTypeOfClass(victimExpClass);
  if (rule.targetTypeGroups) {
    const token = type && UNIT_TYPE_TOKEN[type];
    if (!token || !rule.targetTypeGroups.every((group) => matchesUnitType(group, token))) return false;
  }
  if (rule.targetTagGroups) {
    if (!vehicle || !rule.targetTagGroups.every((group) => matchesTags(group, vehicle.country, vehicle.unitClass))) return false;
  }
  return true;
}

function matchesUnitType(allowed: readonly string[], token: string): boolean {
  if (allowed.includes(token)) return true;
  if (token === 'boat' && allowed.includes('ship')) return true;
  return false;
}

function matchesTags(requiredTags: readonly string[], country: string, unitClass: string): boolean {
  const normCountry = normalizeCountry(country);
  const classTag = `type_${unitClass.replace(/^exp_/, '')}`;
  return requiredTags.some((tag) => tag === normCountry || tag === classTag);
}

function normalizeCountry(country: string): string {
  return country.startsWith('country_') ? country : `country_${country}`;
}

function stripFolder(name: string): string {
  const slash = name.lastIndexOf('/');
  return slash >= 0 ? name.slice(slash + 1) : name;
}
