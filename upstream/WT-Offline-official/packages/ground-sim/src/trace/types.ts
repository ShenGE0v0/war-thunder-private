/**
 * One battle of the ground AI replay trace (game-ai/ground/wto_ai_trace_common.das), as read from
 * a decrypted game log or written by the simulator. Times are mission seconds; positions world
 * metres; headings degrees of atan2(z, x). Entity ids stay the strings the log prints.
 */

export interface CapSample {
  readonly idx: number;
  readonly x: number;
  readonly z: number;
  readonly r: number;
  readonly owner: number;
  readonly progress: number;
}

export interface UnitSample {
  readonly eid: string;
  readonly army: number;
  readonly bot: boolean;
  readonly human: boolean;
  readonly alive: boolean;
  readonly x: number;
  readonly y: number;
  readonly z: number;
  readonly yaw: number;
  /** Hull pitch, nose up positive, and roll, left side up positive; undefined in older traces. */
  readonly hullPitch: number | undefined;
  readonly hullRoll: number | undefined;
  /** Main gun world yaw and pitch; undefined when the gun was not read. */
  readonly gunYaw: number | undefined;
  readonly gunPitch: number | undefined;
  readonly speed: number;
  readonly shooting: boolean;
  readonly light: boolean;
}

export interface BotSample {
  readonly eid: string;
  readonly vehicleClass: number;
  readonly hasOrder: boolean;
  readonly command: number;
  readonly urgency: number;
  readonly capIdx: number;
  readonly lane: number;
  readonly goalX: number;
  readonly goalZ: number;
  readonly behavior: number;
  readonly behaviorScore: number;
  readonly state: number;
  readonly wantSpeed: number;
  readonly forwardSpeed: number;
  readonly reverseTravel: boolean;
  /** Perception target; "0" when none. */
  readonly target: string;
  readonly targetInSight: boolean;
  readonly threatCount: number;
  readonly topThreat: string;
  readonly topVisibleThreat: string;
  /** What the turret aims at (engaged target or watched threat); "0" otherwise. */
  readonly lookAt: string;
  readonly lookReason: number;
  readonly wishYaw: number;
  /** Live barrel heading; undefined when the barrel could not be sampled. */
  readonly gunYaw: number | undefined;
  readonly gunReady: boolean;
  readonly reloading: boolean;
  readonly deny: number;
  readonly hitProb: number;
  readonly threshold: number;
  readonly requestedSpeed: number;
  /** The enemy the bot deals with (turret, trigger and hull); "0" when none or in older traces. */
  readonly focus: string;
  /** Observation direction (free look / commander view) and the believed threat direction the
   * turret holds; undefined when absent. */
  readonly observeYaw: number | undefined;
  readonly holdYaw: number | undefined;
  /** Duel or unseen-contact choice (WTO_DUEL_*); 0 when none or in older traces. */
  readonly duel: number;
}

export interface TraceFrame {
  readonly t: number;
  readonly caps: CapSample[];
  readonly units: Map<string, UnitSample>;
  readonly bots: Map<string, BotSample>;
}

/** Any other WTO_AI line of the battle (SHOT, HIT, DEATH, BEHAVIOR, DENY, TURRET_FOCUS, NAV_*...). */
export interface TraceEvent {
  readonly t: number;
  readonly kind: string;
  /** Entity the line is about (its `eid` field), when it has one. */
  readonly eid: string | undefined;
  readonly fields: Readonly<Record<string, string>>;
}

export interface TraceBattle {
  /** Level name from the navigation pack line (e.g. avg_berlin), when logged. */
  readonly level: string | undefined;
  readonly frames: TraceFrame[];
  readonly events: TraceEvent[];
  readonly startT: number;
  readonly endT: number;
}
