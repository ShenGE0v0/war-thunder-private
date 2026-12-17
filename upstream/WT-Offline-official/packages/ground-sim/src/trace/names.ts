/**
 * Display names of the numeric codes the ground AI writes into its log lines. They mirror the
 * `let public WTO_*` constants of game-ai/ground; index = code.
 */

export const BEHAVIOR_NAMES = ['advance', 'engage', 'halt', 'cover', 'reposition', 'hold', 'disperse', 'withdraw', 'repair'] as const;

export const STATE_NAMES: Readonly<Record<number, string>> = {
  0: 'march', 1: 'runAndGun', 3: 'shortHalt', 4: 'retreatCover', 5: 'coverReload',
  7: 'hullAngle', 8: 'reposition', 9: 'disabled', 10: 'disperse', 11: 'ridgeWithdraw', 12: 'peekOut',
};

export const DUEL_NAMES = ['none', 'stand', 'hide', 'peek', 'coverAdv', 'push', 'seek', 'ambush'] as const;

export const DENY_NAMES = [
  'ok', 'noTarget', 'notReady', 'hitProb', 'longWindow', 'aimErr', 'settle', 'budget',
  'muzzleHard', 'arcHard', 'friendly', 'multiGun', 'traverse', 'burstPause',
] as const;

export const BLOCK_NAMES = ['none', 'terrain', 'object', 'wreck', 'vehicle', 'smoke', 'foliage'] as const;

export const COMMAND_NAMES = ['assault', 'flank', 'overwatch', 'defend', 'reserve', 'spaa'] as const;

export const URGENCY_NAMES = ['low', 'medium', 'high'] as const;

export const LANE_NAMES = ['center', 'left', 'right'] as const;

export const VEHICLE_CLASS_NAMES = ['medium', 'light', 'heavy', 'td', 'spaa'] as const;

/** Why the turret points where it does (WTO_LOOK_*). */
export const LOOK_NAMES = ['none', 'engage', 'threat', 'watch', 'memory', 'cue', 'scan', 'belief'] as const;

export function nameOf(names: readonly string[] | Readonly<Record<number, string>>, code: number): string {
  const name = Array.isArray(names) ? names[code] : (names as Readonly<Record<number, string>>)[code];
  return name ?? String(code);
}
