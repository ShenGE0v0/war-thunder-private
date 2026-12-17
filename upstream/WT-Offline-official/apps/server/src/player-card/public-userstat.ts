/**
 * Builds the `ano_get_public_userstat` BLK response for the client's player card and service records.
 *
 * The client requests public stats via `req_player_public_statinfo(uid)` (scripts/myStats.nut)
 * and parses the returned BLK in `getPlayerStatsFromBlk` (scripts/user/userInfoStats.nut) and
 * `ServiceRecordsHandler` (scripts/user/serviceRecords/serviceRecordsHandler.nut).
 */
import { emptyBlock, findBlock, findParam, setParam, type BlkBlock } from '@wto/blk';
import type { Account } from '../accounts/account-store.ts';
import { intField } from '../profile/blk-fields.ts';
import { chosenTitle } from '../profile/profile-appearance.ts';
import { clanMembershipOf } from '../profile/profile-clan.ts';
import { playerExperience } from '../profile/profile-research-points.ts';
import { allUnlockProgress, earnedUnlocks, isTitleEligible, type TitleEligibilityLookup } from '../profile/profile-unlocks.ts';
import { MODES_SECTION, SUMMARY_BLOCK, USERSTAT_BLOCK, USERSTAT_SECTION } from '../profile/profile-userstat.ts';
import type { TechTree } from '../research/tech-tree.ts';

const MS_PER_DAY = 86_400_000;

export interface PublicUserstatUnlocks extends TitleEligibilityLookup {
  allTitlePrerequisites(): ReadonlyMap<string, readonly string[]>;
}

/** Build the BLK response for `ano_get_public_userstat` (clan fields read from synced profile). */
export function buildPublicUserstatBlk(
  profile: BlkBlock,
  account: Account,
  techTree: TechTree,
  unlocks?: PublicUserstatUnlocks,
): BlkBlock {
  const clanInfo = clanMembershipOf(profile);
  const inClan = clanInfo.clanId !== '-1';
  const rawTitle = chosenTitle(profile);
  const title = rawTitle && isTitleEligible(profile, rawTitle, unlocks) ? rawTitle : '';

  const saved = findBlock(profile, USERSTAT_BLOCK);
  const today = Math.floor(Date.now() / MS_PER_DAY);
  const registerDay = unixDayOfIso(account.created) ?? ((saved && intField(saved, 'registerDay')) || today);
  const lastDay = (saved && intField(saved, 'lastDay')) || today;

  const root = emptyBlock();
  setParam(root, 'userid', { type: 'string', value: account.userId });
  setParam(root, 'nick', { type: 'string', value: account.nick });
  setParam(root, 'title', { type: 'string', value: title });
  setParam(root, 'clanTag', { type: 'string', value: inClan ? clanInfo.clanTag : '' });
  setParam(root, 'clanName', { type: 'string', value: inClan ? clanInfo.clanName : '' });
  setParam(root, 'clanType', { type: 'int', value: 0 });
  setParam(root, 'exp', { type: 'int', value: clampInt32(playerExperience(profile)) });
  setParam(root, 'registerDay', { type: 'int', value: registerDay });
  setParam(root, 'lastDay', { type: 'int', value: lastDay });

  const savedSummary = saved && findBlock(saved, SUMMARY_BLOCK);
  const savedUserstat = saved && findBlock(saved, USERSTAT_SECTION);
  root.blocks.push(
    buildTitlesBlock(profile, title, unlocks),
    buildAircraftsBlock(profile, techTree),
    buildUnlocksBlock(profile, unlocks),
    savedSummary ? cloneBlock(savedSummary) : emptyBlock(SUMMARY_BLOCK),
    savedUserstat ? cloneBlock(savedUserstat) : emptyBlock(USERSTAT_SECTION),
    buildLeaderboardBlock(saved),
  );
  return root;
}

function buildTitlesBlock(
  profile: BlkBlock,
  selectedTitle: string,
  unlocks?: PublicUserstatUnlocks,
): BlkBlock {
  const titles = emptyBlock('titles');
  const earned = earnedUnlocks(profile);
  const seen = new Set<string>();
  const add = (name: string): void => {
    if (name === '' || seen.has(name)) return;
    seen.add(name);
    titles.params.push({ name: 'name', value: { type: 'string', value: name } });
  };
  for (const id of earned) {
    if (unlocks?.typeOf(id) === 'title') add(id);
  }
  if (unlocks) {
    for (const [titleId, prereqs] of unlocks.allTitlePrerequisites()) {
      if (prereqs.length > 0 && prereqs.every((req) => earned.has(req))) add(titleId);
    }
  }
  if (selectedTitle) add(selectedTitle);
  return titles;
}

function buildUnlocksBlock(profile: BlkBlock, unlocks?: PublicUserstatUnlocks): BlkBlock {
  const result = emptyBlock('unlocks');
  for (const [id, state] of allUnlockProgress(profile)) {
    if (!state.earned && state.stage <= 0) continue;
    const type = unlocks?.typeOf(id);
    if (!type) continue;
    const entry = emptyBlock(id);
    setParam(entry, 'type', { type: 'string', value: type });
    setParam(entry, 'stage', { type: 'int', value: Math.max(1, state.stage) });
    result.blocks.push(entry);
  }
  return result;
}

function buildLeaderboardBlock(saved: BlkBlock | undefined): BlkBlock {
  const lb = emptyBlock('leaderboard');
  const modes = saved && findBlock(saved, MODES_SECTION);
  if (!modes) return lb;

  for (const mode of modes.blocks) {
    const sessions = intField(mode, 'sessions');
    if (sessions <= 0) continue;
    const modeOut = emptyBlock(mode.name);
    // Offline mode has no monthly leaderboard reset, so both client periods report cumulative totals.
    for (const period of ['value_total', 'value_inhistory'] as const) {
      modeOut.blocks.push(buildLeaderboardPeriod(mode, period, sessions));
    }
    lb.blocks.push(modeOut);
  }
  return lb;
}

function buildLeaderboardPeriod(mode: BlkBlock, period: string, sessions: number): BlkBlock {
  const pBlock = emptyBlock(period);
  const deaths = intField(mode, 'deaths');
  const playerKills = intField(mode, 'kills_player_or_bot');
  const aiKills = intField(mode, 'kills_ai');
  const score = intField(mode, 'score');

  writeLbInt(pBlock, 'each_player_session', period, sessions);
  writeLbInt(pBlock, 'each_player_victories', period, intField(mode, 'victories'));
  writeLbInt(pBlock, 'flyouts', period, intField(mode, 'flyouts'));
  writeLbInt(pBlock, 'kills_player_or_bot', period, playerKills);
  writeLbInt(pBlock, 'kills_ai', period, aiKills);
  writeLbInt(pBlock, 'score', period, score);
  writeLbReal(pBlock, 'efficiency_vs_players', period, playerKills / Math.max(1, deaths));
  writeLbReal(pBlock, 'efficiency_vs_ai', period, aiKills / Math.max(1, deaths));
  writeLbInt(pBlock, 'average_score', period, Math.round(score / sessions));
  writeLbInt(pBlock, 'avg_rel_position', period, Math.round(intField(mode, 'rel_pos_sum') / sessions));
  return pBlock;
}

function writeLbInt(parent: BlkBlock, field: string, period: string, value: number): void {
  const b = emptyBlock(field);
  setParam(b, period, { type: 'int', value });
  parent.blocks.push(b);
}

function writeLbReal(parent: BlkBlock, field: string, period: string, value: number): void {
  const b = emptyBlock(field);
  setParam(b, period, { type: 'real', value });
  parent.blocks.push(b);
}

function buildAircraftsBlock(profile: BlkBlock, techTree: TechTree): BlkBlock {
  const aircrafts = emptyBlock('aircrafts');
  const hangar = findBlock(profile, 'hangar');
  if (!hangar) return aircrafts;
  const byCountry = new Map<string, BlkBlock>();
  const seen = new Set<string>();

  for (const entry of hangar.blocks) {
    const name = entry.name;
    if (seen.has(name)) continue;
    seen.add(name);
    const vehicle = techTree.vehicle(name);
    if (!vehicle) continue;
    const country = vehicle.country.startsWith('country_') ? vehicle.country : `country_${vehicle.country}`;
    let countryBlock = byCountry.get(country);
    if (!countryBlock) {
      countryBlock = emptyBlock(country);
      byCountry.set(country, countryBlock);
      aircrafts.blocks.push(countryBlock);
    }
    const eliteParam = findParam(entry, 'eliteStatus')?.value;
    const status = eliteParam?.type === 'int' ? eliteParam.value : 0;
    countryBlock.params.push({ name, value: { type: 'int', value: status } });
  }
  return aircrafts;
}

function unixDayOfIso(iso: string): number | undefined {
  const ms = Date.parse(iso);
  return Number.isFinite(ms) && ms > 0 ? Math.floor(ms / MS_PER_DAY) : undefined;
}

function clampInt32(value: bigint): number {
  if (value <= 0n) return 0;
  if (value >= 0x7fffffffn) return 0x7fffffff;
  return Number(value);
}

function cloneBlock(block: BlkBlock): BlkBlock {
  return {
    name: block.name,
    params: block.params.map((param) => ({ name: param.name, value: param.value })),
    blocks: block.blocks.map(cloneBlock),
  };
}
