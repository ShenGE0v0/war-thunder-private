/**
 * Mission eligibility, random mission picking (honoring bans/dislikes), slot-capacity limits,
 * and mission localization name fallback for BattleMatchmaker.
 */
import { randomInt } from 'node:crypto';
import type { MissionHeader } from '../game-data/datasets/multiplayer-missions.ts';
import type { OfferedGameMode } from '../game-modes/game-modes.ts';

/** PvE modes wired for single-sided LocalMP Assault survival. */
const SUPPORTED_PVE_MODES: ReadonlySet<string> = new Set([
  'air_assault_pve',
  'tank_assault_pve',
]);

export function isSupportedPveMode(mode: OfferedGameMode): boolean {
  return mode.declaration.displayType === 'pve_battle' && SUPPORTED_PVE_MODES.has(mode.declaration.name);
}

export function eligibleMissionsOf(mode: OfferedGameMode, roomMrank?: number): MissionHeader[] {
  const isPve = isSupportedPveMode(mode);
  return mode.missions.filter((mission) => {
    if (isPve) {
      if (mission.playerSlots.teamA === 0) return false;
      if (roomMrank === undefined || !mission.pveRankRanges?.length) return true;
      return mission.pveRankRanges.some(({ minMRank, maxMRank }) => roomMrank >= minMRank && roomMrank <= maxMRank);
    }
    if (mission.playerSlots.teamA === 0 || mission.playerSlots.teamB === 0) return false;
    if (!mode.missionRanks || roomMrank === undefined) return true;
    return mode.missionRanks.byMission.get(mission.name)?.some(({ minMRank, maxMRank }) =>
      roomMrank >= minMRank && roomMrank <= maxMRank);
  });
}

export function pickMission(
  missions: readonly MissionHeader[],
  banned: ReadonlySet<string>,
  disliked: ReadonlySet<string>,
): MissionHeader {
  const unbanned = missions.filter((mission) => !banned.has(mission.name));
  const poolAfterBan = unbanned.length > 0 ? unbanned : missions;
  const preferred = poolAfterBan.filter((mission) => !disliked.has(mission.name));
  const pool = preferred.length > 0 ? preferred : poolAfterBan;
  return pool[randomInt(pool.length)]!;
}

export function maxSlotsForMission(mission: MissionHeader, desiredMaxPlayers: number, isPve: boolean): number {
  const { teamA, teamB } = mission.playerSlots;
  if (isPve) return Math.max(1, Math.min(desiredMaxPlayers, teamA));
  return Math.max(2, Math.min(desiredMaxPlayers, Math.min(teamA, teamB) * 2));
}

export function resolveMissionLocName(mission: MissionHeader): string | undefined {
  if (mission.locName && mission.locName.length > 0) return mission.locName;
  if (mission.postfix && mission.postfix.length > 0 && mission.name.endsWith(mission.postfix)) {
    const baseName = mission.name.slice(0, -mission.postfix.length);
    if (baseName.length > 0) return `missions/${mission.postfix};missions/${baseName}`;
  }
  return undefined;
}
