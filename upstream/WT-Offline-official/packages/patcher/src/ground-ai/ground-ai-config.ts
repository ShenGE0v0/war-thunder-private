/**
 * Ground AI configuration contract shared between `@wto/server` tuning and `@wto/patcher`
 * build-time daScript constant compilation (`game/wtoai/wto_ai_config_common.das`).
 */

/**
 * Which parts of the ground AI replace stock behavior. Each mode is a complete combination:
 * - `stock`: stock tankBot moves, aims and fires; no scripts are packed.
 * - `fire`: stock movement and destinations; custom perception and fire permission.
 * - `drive`: custom team orders and driving; stock aiming and firing (debugging).
 * - `full`: every custom layer.
 */
export const GROUND_AI_MODES = ['stock', 'fire', 'drive', 'full'] as const;
export type GroundAiMode = (typeof GROUND_AI_MODES)[number];
export const GROUND_AI_DRIVE_MODES = ['vehicle_phys', 'movesys'] as const;
export type GroundAiDriveMode = (typeof GROUND_AI_DRIVE_MODES)[number];

export interface GroundAiLoadoutConfig {
  readonly lowReadyRackThreshold: number;
  readonly topUpAmmoCount: number;
  readonly primaryAmmoPct: number;
  readonly secondaryMinRounds: number;
  readonly penetrationCompareDistM: number;
}

/** Path cost multipliers per baked surface; chokepoint multiplies the surface cost. */
export interface GroundAiNavCosts {
  readonly road: number;
  readonly bridge: number;
  readonly ground: number;
  readonly rough: number;
  readonly forest: number;
  readonly crushable: number;
  readonly shallowWater: number;
  readonly chokepoint: number;
}

/** Path following, local avoidance and unstick of the ground AI (navigation plan section 8). */
export interface GroundAiPathFollow {
  readonly replanIntervalSec: number;
  readonly replanGoalMoveM: number;
  readonly offCorridorReplanM: number;
  readonly lookaheadTimeSec: number;
  readonly trackedLookaheadMinM: number;
  readonly trackedLookaheadMaxM: number;
  readonly wheeledLookaheadMinM: number;
  readonly wheeledLookaheadMaxM: number;
  readonly cornerAngleDeg: number;
  readonly cornerLateralAccelMps2: number;
  readonly cornerBrakeDecelMps2: number;
  readonly arriveRadiusM: number;
  readonly arriveMinSpeedMps: number;
  readonly narrowWallMarginM: number;
  readonly narrowSpeedMps: number;
  readonly bumperRayM: number;
  readonly bumperStopM: number;
  readonly bumperBlockSec: number;
  readonly trafficTtcSec: number;
  readonly yieldWaitMaxSec: number;
  readonly stationarySpeedMps: number;
  readonly passMarginM: number;
  readonly passSpeedMps: number;
  readonly blockWaitSec: number;
  readonly blockTtlSec: number;
  readonly contactGapM: number;
  readonly contactReverseSec: number;
  readonly contactRepeatSec: number;
  readonly stuckWindowSec: number;
  readonly stuckMinProgressM: number;
  readonly unstickReverseM: number;
  readonly unstickReverseSec: number;
  readonly unstickRepeatSec: number;
  readonly unstickMaxAttempts: number;
  readonly jamRadiusM: number;
  readonly jamCostMul: number;
  readonly jamTtlSec: number;
  readonly giveUpRadiusM: number;
  readonly giveUpCostMul: number;
  readonly rubbleRadiusM: number;
  readonly rubbleCostMul: number;
  readonly rubbleTtlSec: number;
  readonly wreckRadiusM: number;
  readonly wreckCostMul: number;
  readonly wreckTtlSec: number;
  readonly wreckClusterRadiusM: number;
  readonly wreckClusterMin: number;
  readonly blockRadiusM: number;
  readonly blockCostMul: number;
  readonly orbitWindowSec: number;
  readonly orbitMaxNetM: number;
}

export const GROUND_AI_NAV_COST_KEYS = [
  'road', 'bridge', 'ground', 'rough', 'forest', 'crushable', 'shallowWater', 'chokepoint',
] as const satisfies readonly (keyof GroundAiNavCosts)[];

export interface GroundAiConfig {
  readonly mode: GroundAiMode;
  readonly loadout: GroundAiLoadoutConfig;
  readonly cadence: {
    readonly maxBots: number;
    readonly macroTickSec: number;
    readonly tacticsTickSec: number;
    readonly navTickSec: number;
  };
  readonly commander: {
    readonly rebalanceSec: number;
    readonly roleHoldSec: number;
    readonly bttlAssaultPct: number;
    readonly bttlFlankPct: number;
    readonly bttlOverwatchPct: number;
    readonly conqAssaultPct: number;
    readonly conqFlankPct: number;
    readonly conqHoldDefendPct: number;
    readonly conqHoldOverwatchPct: number;
    readonly domAssaultPct: number;
    readonly domMaxDefendersPerCap: number;
    readonly overwatchStandOffM: number;
    readonly flankStandOffM: number;
    readonly spaaFollowOffsetM: number;
    readonly flankMaxLengthRatio: number;
    readonly flankMinSeparationM: number;
    readonly rallyProgressFrac: number;
    readonly rallyWaitSec: number;
    readonly rallyMinFrac: number;
    readonly rallyRadiusM: number;
    readonly recallSafeHoldSec: number;
    readonly sniperMuzzleSpeedMinMps: number;
    readonly longRangePostMinM: number;
    readonly longRangePostMaxM: number;
    readonly overwatchPostMinM: number;
    readonly overwatchPostMaxM: number;
    readonly flankPostMinM: number;
    readonly flankPostMaxM: number;
    readonly advantagePushOffsetM: number;
    readonly routeClearPushSec: number;
    readonly stationSpacingM: number;
    readonly urgentTicketRatio: number;
    readonly recallMaxShare: number;
    readonly domMaxCapShare: number;
    readonly outerCorridorShare: number;
    readonly sectorMaxBots: number;
    readonly corridorGateWidthFrac: number;
  };
  readonly macro: {
    readonly openingSplitSec: number;
    readonly capMaxInsiders: number;
    readonly recaptureMinBots: number;
    readonly recaptureMaxBots: number;
    readonly capStickyBonusM: number;
    readonly deathZoneRadiusM: number;
    readonly deathZoneTtlSec: number;
    readonly deathZoneMinKills: number;
    readonly deathZoneCapExemptMarginM: number;
    readonly deathZoneSpawnExemptM: number;
    readonly deathZoneNavCostMul: number;
    readonly deathZoneNavTtlSec: number;
    readonly deathZoneHeavyCostMul: number;
    readonly deathZoneHeavyTtlSec: number;
    readonly watchedZoneRadiusM: number;
    readonly watchedZoneCostMul: number;
    readonly watchedZoneTtlSec: number;
    readonly spaaRearOffsetM: number;
    readonly spaaRelocateSec: number;
    readonly enemySpawnAvoidM: number;
    readonly stationExposeCooldownSec: number;
  };
  readonly crowd: {
    readonly personalSpaceM: number;
    readonly clusterRadiusM: number;
    readonly clusterMaxAllies: number;
    readonly disperseStepM: number;
    readonly disperseHoldSec: number;
  };
  readonly terrain: {
    readonly maxClimbSlopeDeg: number;
    readonly maxDropSlopeDeg: number;
    readonly maxWaterDepthM: number;
    readonly collisionMarginM: number;
    readonly crestLookaheadM: number;
    readonly ridgeMaxDwellSec: number;
    readonly ridgeMaxShots: number;
  };
  readonly navigation: {
    readonly driveMode: GroundAiDriveMode;
    readonly maxPhysBots: number;
    readonly steerSign: 1 | -1;
    readonly deadEchoSec: number;
    readonly controlTimeoutSec: number;
    readonly movingFireSpeedRampMps: number;
    readonly pivotAngleDeg: number;
    readonly tacticalReverseDistM: number;
    readonly tacticalReverseMaxSec: number;
  };
  /** Baked navigation packs loaded by the native engine (native/wto-nav). */
  readonly navEngine: {
    readonly enabled: boolean;
    readonly allowFallback: boolean;
    readonly snapRadiusM: number;
    /** Farther goal snap when a goal misses snapRadiusM (positions picked off the mesh). */
    readonly goalSnapRadiusM: number;
    /** Time queued path searches may take per game frame. */
    readonly pathBudgetMsPerFrame: number;
    readonly battleBoundaryStepM: number;
    /** Team traffic: cost added per teammate path through a polygon, its cap, and how long a path counts. */
    readonly trafficCostPerPath: number;
    readonly trafficCostMaxMul: number;
    readonly trafficHoldSec: number;
    /** Path corners are moved this far away from the edge they turn around. */
    readonly cornerOffsetM: number;
  };
  readonly navCostsTracked: GroundAiNavCosts;
  readonly navCostsWheeled: GroundAiNavCosts;
  readonly pathFollow: GroundAiPathFollow;
  /**
   * Bake-time values the runtime must agree with (the rest of navBake is read by tools/navgen):
   * riExtra objects up to this stock hp are crushable, so the bumper rays drive through them.
   */
  readonly navBake: {
    readonly crushableMaxRiExtraHp: number;
  };
  readonly perception: {
    readonly foliageTransparency: number;
    readonly nearSpotRangeM: number;
    readonly firingSpotRangeM: number;
    readonly fastSpotSec: number;
    readonly normalSpotSec: number;
    readonly farSpotSec: number;
    readonly decayPerSec: number;
    readonly gunFovHalfDeg: number;
    readonly nearAwareM: number;
    readonly nearArcDeg: number;
    readonly midAwareM: number;
    readonly nearSpotMul: number;
    readonly midSpotMul: number;
    readonly lookAroundSec: number;
    readonly lookAroundHoldSec: number;
    readonly allAroundM: number;
    readonly observeFovHalfDeg: number;
    readonly observeSpotMul: number;
    readonly observeSweepDeg: number;
    readonly observeSweepPeriodSec: number;
    readonly discoverScore: number;
  };
  readonly stateMachine: {
    readonly shortHaltMaxSec: number;
    readonly shortHaltCooldownSec: number;
    readonly turnLaunchSpeedMps: number;
    readonly coverMinDistM: number;
    readonly coverMaxDistM: number;
    readonly coverRetreatBudgetSec: number;
    readonly maxTotalHaltSec: number;
    readonly stalemateMissShots: number;
    readonly stalemateNoShotHalts: number;
    readonly repositionMinMoveM: number;
    readonly repositionStepM: number;
    readonly repairSafeEnemyDistM: number;
    readonly clearLofHoldSec: number;
    readonly clearLofStepM: number;
  };
  readonly tactics: {
    readonly visionRangeM: number;
    readonly engineAudioRangeM: number;
    readonly shotAudioRangeM: number;
    readonly radioShareRangeM: number;
    readonly memoryTtlSec: number;
    readonly peekCooldownSec: number;
  };
  readonly estimation: {
    readonly watchMinSec: number;
    readonly watchMaxSec: number;
    readonly velSampleMinSpanSec: number;
    readonly velStableSpanSec: number;
    readonly velJumpResetMps: number;
    readonly baseAimSigmaM: number;
    readonly leadErrorFrac: number;
    readonly maxBiasM: number;
    readonly aimExtrapolateMaxSec: number;
  };
  readonly threat: {
    readonly rangeScaleM: number;
    readonly discoveredMul: number;
    readonly aimConeDeg: number;
    readonly notAimingMul: number;
    readonly unseenMul: number;
    readonly hitMemorySec: number;
    readonly hitMul: number;
    readonly pointBlankM: number;
    readonly pointBlankWeight: number;
    readonly pointBlankNotAimingMul: number;
  };
  readonly turret: {
    readonly minDwellSec: number;
    readonly switchMargin: number;
    readonly scanArcDeg: number;
    readonly scanPeriodSec: number;
    readonly fixedMountYawSpanDeg: number;
    readonly beliefDecaySec: number;
    readonly beliefMergeDeg: number;
    readonly beliefSwitchMargin: number;
    readonly audioBeliefWeight: number;
    readonly radioBeliefWeight: number;
    readonly hitBeliefWeight: number;
    readonly priorBeliefWeight: number;
  };
  readonly behavior: {
    readonly scoreIntervalSec: number;
    readonly advanceHoldSec: number;
    readonly engageHoldSec: number;
    readonly haltHoldSec: number;
    readonly coverHoldSec: number;
    readonly repositionHoldSec: number;
    readonly postHoldSec: number;
    readonly disperseHoldSec: number;
    readonly temperSpread: number;
    readonly targetValueWeight: number;
    readonly nearThreatHaltBonus: number;
    readonly switchMargin: number;
    readonly advanceScore: number;
    readonly engageScore: number;
    readonly urgencyWeight: number;
    readonly haltScore: number;
    readonly crossfirePenalty: number;
    readonly coverScore: number;
    readonly coverDangerWeight: number;
    readonly coverRetrySec: number;
    readonly duelCoverAdvanceM: number;
    readonly duelPushScore: number;
    readonly duelSupportRadiusM: number;
    readonly peekOutMaxSec: number;
    readonly unseenRangeM: number;
    readonly unseenSeekScore: number;
    readonly unseenAmbushMaxSec: number;
    readonly repositionScore: number;
    readonly holdScore: number;
    readonly disperseScore: number;
    readonly engageCreepMps: number;
    readonly hullAngleDeg: number;
    readonly faceToleranceDeg: number;
    readonly faceMinDanger: number;
    readonly reverseTravelAngleDeg: number;
    readonly reverseMaxTurnDistM: number;
    readonly reverseMinSpeedMps: number;
    readonly reverseHoldSec: number;
    readonly stanceArriveRadiusM: number;
    readonly proactiveCoverRangeM: number;
    readonly combatAlertCoverDistM: number;
    readonly frontalMoveConeDeg: number;
    readonly sidescrapeMaxDeg: number;
    readonly transitMinGoalM: number;
    readonly shooterCrowdRadiusM: number;
    readonly shooterCrowdMaxAdv: number;
    readonly shooterCrowdMaxSup: number;
    readonly transitMaxLongShots: number;
    readonly transitShotCooldownSec: number;
    readonly selfDefenseAimedMul: number;
    readonly crowdWreckWeight: number;
    readonly crowdHurtSec: number;
    readonly crowdCloseM: number;
  };
  readonly fireControl: {
    readonly maxEngageRangeM: number;
    readonly closeRangeM: number;
    readonly midRangeM: number;
    readonly longRangeM: number;
    readonly stopSpeedMaxMps: number;
    readonly haltGainMin: number;
    readonly haltReachFrac: number;
    readonly longRangeWindowSec: number;
    readonly baseAlignDeg: number;
    readonly barrelSettleDegSec: number;
    readonly closeSettleHoldSec: number;
    readonly settleHoldSec: number;
    readonly aimErrorDeg: number;
    readonly moveErrDegPerMps: number;
    readonly turnErrDegPerDegSec: number;
    readonly stabErrFactor: number;
    readonly targetHalfHeightM: number;
    readonly fireThreshold: number;
    readonly minFireThreshold: number;
    readonly aimingThresholdBonus: number;
    readonly closeThresholdBonus: number;
    readonly enemyReloadThresholdBonus: number;
    readonly enemyReloadSec: number;
    readonly fleetingThresholdBonus: number;
    readonly fleetingLateralMps: number;
    readonly fleetingLookAheadSec: number;
    readonly reloadThresholdPenalty: number;
    readonly longReloadSec: number;
    readonly lowAmmoRounds: number;
    readonly lowAmmoThresholdPenalty: number;
    readonly aimSkill: number;
    readonly autocannonMinShotsPerSec: number;
    readonly aimPickBlend: number;
    readonly aimPickKeepM: number;
    readonly aimSwitchAfterHits: number;
    readonly aimSwitchAfterShots: number;
    /** Aim at weak points found on the target's real damage model (falls back to the exposed-part pick). */
    readonly weakPointAim: boolean;
    readonly weakPointRefreshSec: number;
    readonly weakPointMaxCandidates: number;
    readonly weakPointMaxRangeM: number;
    readonly retreatThresholdPenalty: number;
    readonly minShotIntervalSec: number;
    readonly autocannonAimSlack: number;
    readonly burstSec: number;
    readonly burstPauseSec: number;
    readonly autocannonReloadDetectSec: number;
    readonly auxWeapons: boolean;
    readonly auxMaxRangeM: number;
    readonly auxFireAtArmor: boolean;
    readonly autocannonMinAimSlackDeg: number;
    readonly burstHoldSlackMul: number;
    readonly machineGunMaxRangeM: number;
    readonly atgmAimSlackDeg: number;
    readonly atgmFlightSpeedMps: number;
    readonly friendlyCorridorM: number;
    readonly ballisticStepMaxM: number;
    readonly ballisticSweepRadiusM: number;
    readonly maxPreFireChecksPerTick: number;
    readonly maxPreFireWaitSec: number;
    readonly minCombatMoveMps: number;
    readonly longRangeStandCapFrac: number;
    readonly rangeErrNoRf: number;
    readonly rangeErrOpticalRf: number;
    readonly rangeErrLaserRf: number;
  };
  readonly splitSam: {
    readonly enabled: boolean;
    readonly maxEngageRangeM: number;
    readonly missileChannelsMax: number;
    readonly targetChannelsMax: number;
    readonly maxAttackersPerTarget: number;
    readonly reactionDelaySec: number;
    readonly relaunchCooldownSec: number;
    readonly rearmTimeSec: number;
    readonly siteMinDistFromSpawnM: number;
    readonly siteMaxDistFromSpawnM: number;
    readonly siteTravelTimeoutSec: number;
    readonly launcherRadiusMinM: number;
    readonly launcherRadiusMaxM: number;
  };
  readonly diagnostics: {
    readonly telemetry: boolean;
    readonly telemetryIntervalSec: number;
    readonly battleStats: boolean;
    readonly statsLogIntervalSec: number;
    readonly statsSampleSec: number;
    readonly statsSampleRangeM: number;
    readonly statsRearArcDeg: number;
    readonly trace: boolean;
    readonly traceIntervalSec: number;
  };
}

export function isGroundAiActive(config: GroundAiConfig | undefined): boolean {
  return config !== undefined && config.mode !== 'stock';
}

/** True when custom team orders and driving replace stock movement. */
export function groundAiOwnsMovement(config: GroundAiConfig): boolean {
  return config.mode === 'drive' || config.mode === 'full';
}

/** True when custom perception and fire permission replace stock aiming and firing. */
export function groundAiOwnsFire(config: GroundAiConfig): boolean {
  return config.mode === 'fire' || config.mode === 'full';
}

type DasEntry = readonly [name: string, kind: 'bool' | 'int' | 'float' | 'string', value: boolean | number | string];

export function compileGroundAiConfigDas(config: GroundAiConfig): string {
  const entries = collectConfigEntries(config);
  const lines = [
    '// Auto-generated from tuning/ground-ai.jsonc during game copy build. Do not edit by hand.',
    'options indenting = 2',
    'options no_global_heap = true',
    'module wto_ai_config_common shared',
    '',
  ];
  for (const [name, kind, value] of entries) {
    lines.push(`let public ${name} : ${kind} = ${formatDasLiteral(name, kind, value)}`);
  }
  lines.push('');
  return lines.join('\n');
}

function collectConfigEntries(c: GroundAiConfig): readonly DasEntry[] {
  const movement = groundAiOwnsMovement(c);
  const fire = groundAiOwnsFire(c);
  return [
    ['WTO_AI_ENABLED', 'bool', isGroundAiActive(c)],
    ['WTO_AI_LAYER_MACRO', 'bool', movement],
    // Perception runs inside the tactics layer, so every custom mode keeps it on.
    ['WTO_AI_LAYER_TACTICS', 'bool', movement || fire],
    ['WTO_AI_LAYER_NAVIGATION', 'bool', movement],
    ['WTO_AI_LAYER_FIRE_CONTROL', 'bool', fire],
    ['WTO_AI_MAX_TRACKED_BOTS', 'int', c.cadence.maxBots],
    ['WTO_AI_MACRO_TICK_SEC', 'float', c.cadence.macroTickSec],
    ['WTO_AI_TACTICS_TICK_SEC', 'float', c.cadence.tacticsTickSec],
    ['WTO_AI_NAV_TICK_SEC', 'float', c.cadence.navTickSec],
    ['WTO_AI_CMD_REBALANCE_SEC', 'float', c.commander.rebalanceSec],
    ['WTO_AI_CMD_ROLE_HOLD_SEC', 'float', c.commander.roleHoldSec],
    ['WTO_AI_CMD_BTTL_ASSAULT_PCT', 'int', c.commander.bttlAssaultPct],
    ['WTO_AI_CMD_BTTL_FLANK_PCT', 'int', c.commander.bttlFlankPct],
    ['WTO_AI_CMD_BTTL_OVERWATCH_PCT', 'int', c.commander.bttlOverwatchPct],
    ['WTO_AI_CMD_CONQ_ASSAULT_PCT', 'int', c.commander.conqAssaultPct],
    ['WTO_AI_CMD_CONQ_FLANK_PCT', 'int', c.commander.conqFlankPct],
    ['WTO_AI_CMD_CONQ_HOLD_DEFEND_PCT', 'int', c.commander.conqHoldDefendPct],
    ['WTO_AI_CMD_CONQ_HOLD_OVERWATCH_PCT', 'int', c.commander.conqHoldOverwatchPct],
    ['WTO_AI_CMD_DOM_ASSAULT_PCT', 'int', c.commander.domAssaultPct],
    ['WTO_AI_CMD_DOM_MAX_DEFENDERS', 'int', c.commander.domMaxDefendersPerCap],
    ['WTO_AI_CMD_OVERWATCH_STANDOFF_M', 'float', c.commander.overwatchStandOffM],
    ['WTO_AI_CMD_FLANK_STANDOFF_M', 'float', c.commander.flankStandOffM],
    ['WTO_AI_CMD_SPAA_FOLLOW_OFFSET_M', 'float', c.commander.spaaFollowOffsetM],
    ['WTO_AI_CMD_FLANK_MAX_RATIO', 'float', c.commander.flankMaxLengthRatio],
    ['WTO_AI_CMD_FLANK_MIN_SEP_M', 'float', c.commander.flankMinSeparationM],
    ['WTO_AI_CMD_RALLY_PROG_FRAC', 'float', c.commander.rallyProgressFrac],
    ['WTO_AI_CMD_RALLY_WAIT_SEC', 'float', c.commander.rallyWaitSec],
    ['WTO_AI_CMD_RALLY_MIN_FRAC', 'float', c.commander.rallyMinFrac],
    ['WTO_AI_CMD_RALLY_RADIUS_M', 'float', c.commander.rallyRadiusM],
    ['WTO_AI_CMD_RECALL_SAFE_SEC', 'float', c.commander.recallSafeHoldSec],
    ['WTO_AI_CMD_SNIPER_MUZZLE_MIN_MPS', 'float', c.commander.sniperMuzzleSpeedMinMps],
    ['WTO_AI_CMD_LONG_POST_MIN_M', 'float', c.commander.longRangePostMinM],
    ['WTO_AI_CMD_LONG_POST_MAX_M', 'float', c.commander.longRangePostMaxM],
    ['WTO_AI_CMD_OVERWATCH_POST_MIN_M', 'float', c.commander.overwatchPostMinM],
    ['WTO_AI_CMD_OVERWATCH_POST_MAX_M', 'float', c.commander.overwatchPostMaxM],
    ['WTO_AI_CMD_FLANK_POST_MIN_M', 'float', c.commander.flankPostMinM],
    ['WTO_AI_CMD_FLANK_POST_MAX_M', 'float', c.commander.flankPostMaxM],
    ['WTO_AI_CMD_ADV_PUSH_OFFSET_M', 'float', c.commander.advantagePushOffsetM],
    ['WTO_AI_CMD_ROUTE_CLEAR_PUSH_SEC', 'float', c.commander.routeClearPushSec],
    ['WTO_AI_CMD_STATION_SPACING_M', 'float', c.commander.stationSpacingM],
    ['WTO_AI_CMD_URGENT_TICKET_RATIO', 'float', c.commander.urgentTicketRatio],
    ['WTO_AI_CMD_RECALL_MAX_SHARE', 'float', c.commander.recallMaxShare],
    ['WTO_AI_CMD_DOM_MAX_CAP_SHARE', 'float', c.commander.domMaxCapShare],
    ['WTO_AI_CMD_OUTER_CORRIDOR_SHARE', 'float', c.commander.outerCorridorShare],
    ['WTO_AI_CMD_SECTOR_MAX_BOTS', 'int', c.commander.sectorMaxBots],
    ['WTO_AI_CMD_CORRIDOR_WIDTH_FRAC', 'float', c.commander.corridorGateWidthFrac],
    ['WTO_AI_MACRO_OPENING_SPLIT_SEC', 'float', c.macro.openingSplitSec],
    ['WTO_AI_MACRO_CAP_MAX_INSIDERS', 'int', c.macro.capMaxInsiders],
    ['WTO_AI_MACRO_RECAP_MIN_BOTS', 'int', c.macro.recaptureMinBots],
    ['WTO_AI_MACRO_RECAP_MAX_BOTS', 'int', c.macro.recaptureMaxBots],
    ['WTO_AI_MACRO_CAP_STICKY_BONUS_M', 'float', c.macro.capStickyBonusM],
    ['WTO_AI_MACRO_DEATH_ZONE_RAD_M', 'float', c.macro.deathZoneRadiusM],
    ['WTO_AI_MACRO_DEATH_ZONE_TTL_SEC', 'float', c.macro.deathZoneTtlSec],
    ['WTO_AI_MACRO_DEATH_ZONE_MIN_KILLS', 'int', c.macro.deathZoneMinKills],
    ['WTO_AI_MACRO_DZ_CAP_EXEMPT_M', 'float', c.macro.deathZoneCapExemptMarginM],
    ['WTO_AI_MACRO_DZ_SPAWN_EXEMPT_M', 'float', c.macro.deathZoneSpawnExemptM],
    ['WTO_AI_MACRO_DZ_NAV_COST_MUL', 'float', c.macro.deathZoneNavCostMul],
    ['WTO_AI_MACRO_DZ_NAV_TTL_SEC', 'float', c.macro.deathZoneNavTtlSec],
    ['WTO_AI_MACRO_DZ_HEAVY_COST_MUL', 'float', c.macro.deathZoneHeavyCostMul],
    ['WTO_AI_MACRO_DZ_HEAVY_TTL_SEC', 'float', c.macro.deathZoneHeavyTtlSec],
    ['WTO_AI_MACRO_WATCH_RAD_M', 'float', c.macro.watchedZoneRadiusM],
    ['WTO_AI_MACRO_WATCH_COST_MUL', 'float', c.macro.watchedZoneCostMul],
    ['WTO_AI_MACRO_WATCH_TTL_SEC', 'float', c.macro.watchedZoneTtlSec],
    ['WTO_AI_MACRO_SPAA_REAR_OFFSET_M', 'float', c.macro.spaaRearOffsetM],
    ['WTO_AI_MACRO_SPAA_RELOCATE_SEC', 'float', c.macro.spaaRelocateSec],
    ['WTO_AI_MACRO_ENEMY_SPAWN_AVOID_M', 'float', c.macro.enemySpawnAvoidM],
    ['WTO_AI_MACRO_EXPOSE_COOLDOWN_SEC', 'float', c.macro.stationExposeCooldownSec],
    ['WTO_AI_CROWD_PERSONAL_SPACE_M', 'float', c.crowd.personalSpaceM],
    ['WTO_AI_CROWD_CLUSTER_RADIUS_M', 'float', c.crowd.clusterRadiusM],
    ['WTO_AI_CROWD_CLUSTER_MAX_ALLIES', 'int', c.crowd.clusterMaxAllies],
    ['WTO_AI_CROWD_DISPERSE_STEP_M', 'float', c.crowd.disperseStepM],
    ['WTO_AI_CROWD_DISPERSE_HOLD_SEC', 'float', c.crowd.disperseHoldSec],
    ['WTO_AI_TERRAIN_MAX_CLIMB_DEG', 'float', c.terrain.maxClimbSlopeDeg],
    ['WTO_AI_TERRAIN_MAX_DROP_DEG', 'float', c.terrain.maxDropSlopeDeg],
    ['WTO_AI_TERRAIN_MAX_WATER_M', 'float', c.terrain.maxWaterDepthM],
    ['WTO_AI_TERRAIN_MARGIN_M', 'float', c.terrain.collisionMarginM],
    ['WTO_AI_TERRAIN_CREST_LOOKAHEAD_M', 'float', c.terrain.crestLookaheadM],
    ['WTO_AI_TERRAIN_RIDGE_MAX_DWELL_SEC', 'float', c.terrain.ridgeMaxDwellSec],
    ['WTO_AI_TERRAIN_RIDGE_MAX_SHOTS', 'int', c.terrain.ridgeMaxShots],
    ['WTO_AI_NAV_DRIVE_MODE', 'string', c.navigation.driveMode],
    ['WTO_AI_NAV_MAX_PHYS_BOTS', 'int', c.navigation.maxPhysBots],
    ['WTO_AI_NAV_STEER_SIGN', 'float', c.navigation.steerSign],
    ['WTO_AI_NAV_DEAD_ECHO_SEC', 'float', c.navigation.deadEchoSec],
    ['WTO_AI_NAV_CONTROL_TIMEOUT_SEC', 'float', c.navigation.controlTimeoutSec],
    ['WTO_AI_NAV_MOVING_FIRE_SPEED_RAMP_MPS', 'float', c.navigation.movingFireSpeedRampMps],
    ['WTO_AI_NAV_PIVOT_ANGLE_DEG', 'float', c.navigation.pivotAngleDeg],
    ['WTO_AI_NAV_TAC_REV_DIST_M', 'float', c.navigation.tacticalReverseDistM],
    ['WTO_AI_NAV_TAC_REV_MAX_SEC', 'float', c.navigation.tacticalReverseMaxSec],
    ['WTO_AI_NAVMESH_ENABLED', 'bool', c.navEngine.enabled],
    ['WTO_AI_NAVMESH_ALLOW_FALLBACK', 'bool', c.navEngine.allowFallback],
    ['WTO_AI_NAVMESH_SNAP_M', 'float', c.navEngine.snapRadiusM],
    ['WTO_AI_NAVMESH_GOAL_SNAP_M', 'float', c.navEngine.goalSnapRadiusM],
    ['WTO_AI_NAVMESH_PATH_BUDGET_US', 'float', c.navEngine.pathBudgetMsPerFrame * 1000],
    ['WTO_AI_NAV_BOUNDARY_STEP_M', 'float', c.navEngine.battleBoundaryStepM],
    ['WTO_AI_NAVMESH_TRAFFIC_PER_PATH', 'float', c.navEngine.trafficCostPerPath],
    ['WTO_AI_NAVMESH_TRAFFIC_MAX_MUL', 'float', c.navEngine.trafficCostMaxMul],
    ['WTO_AI_NAVMESH_TRAFFIC_HOLD_SEC', 'float', c.navEngine.trafficHoldSec],
    ['WTO_AI_NAVMESH_CORNER_OFFSET_M', 'float', c.navEngine.cornerOffsetM],
    ...navCostEntries('T', c.navCostsTracked),
    ...navCostEntries('W', c.navCostsWheeled),
    ...pathFollowEntries(c.pathFollow),
    ['WTO_AI_NAVBAKE_CRUSH_MAX_HP', 'float', c.navBake.crushableMaxRiExtraHp],
    ['WTO_AI_PERC_FOLIAGE_TRANS', 'float', c.perception.foliageTransparency],
    ['WTO_AI_PERC_NEAR_SPOT_M', 'float', c.perception.nearSpotRangeM],
    ['WTO_AI_PERC_FIRING_SPOT_M', 'float', c.perception.firingSpotRangeM],
    ['WTO_AI_PERC_FAST_SPOT_SEC', 'float', c.perception.fastSpotSec],
    ['WTO_AI_PERC_NORMAL_SPOT_SEC', 'float', c.perception.normalSpotSec],
    ['WTO_AI_PERC_FAR_SPOT_SEC', 'float', c.perception.farSpotSec],
    ['WTO_AI_PERC_DECAY_PER_SEC', 'float', c.perception.decayPerSec],
    ['WTO_AI_PERC_GUN_FOV_HALF_DEG', 'float', c.perception.gunFovHalfDeg],
    ['WTO_AI_PERC_NEAR_AWARE_M', 'float', c.perception.nearAwareM],
    ['WTO_AI_PERC_NEAR_ARC_DEG', 'float', c.perception.nearArcDeg],
    ['WTO_AI_PERC_MID_AWARE_M', 'float', c.perception.midAwareM],
    ['WTO_AI_PERC_NEAR_SPOT_MUL', 'float', c.perception.nearSpotMul],
    ['WTO_AI_PERC_MID_SPOT_MUL', 'float', c.perception.midSpotMul],
    ['WTO_AI_PERC_LOOK_AROUND_SEC', 'float', c.perception.lookAroundSec],
    ['WTO_AI_PERC_LOOK_AROUND_HOLD_SEC', 'float', c.perception.lookAroundHoldSec],
    ['WTO_AI_PERC_ALL_AROUND_M', 'float', c.perception.allAroundM],
    ['WTO_AI_PERC_OBS_FOV_HALF_DEG', 'float', c.perception.observeFovHalfDeg],
    ['WTO_AI_PERC_OBS_SPOT_MUL', 'float', c.perception.observeSpotMul],
    ['WTO_AI_PERC_OBS_SWEEP_DEG', 'float', c.perception.observeSweepDeg],
    ['WTO_AI_PERC_OBS_SWEEP_SEC', 'float', c.perception.observeSweepPeriodSec],
    ['WTO_AI_PERC_DISCOVER_SCORE', 'float', c.perception.discoverScore],
    ['WTO_AI_SM_SHORT_HALT_MAX_SEC', 'float', c.stateMachine.shortHaltMaxSec],
    ['WTO_AI_SM_SHORT_HALT_COOLDOWN_SEC', 'float', c.stateMachine.shortHaltCooldownSec],
    ['WTO_AI_SM_TURN_LAUNCH_MPS', 'float', c.stateMachine.turnLaunchSpeedMps],
    ['WTO_AI_SM_COVER_MIN_DIST_M', 'float', c.stateMachine.coverMinDistM],
    ['WTO_AI_SM_COVER_MAX_DIST_M', 'float', c.stateMachine.coverMaxDistM],
    ['WTO_AI_SM_COVER_RETREAT_SEC', 'float', c.stateMachine.coverRetreatBudgetSec],
    ['WTO_AI_SM_MAX_TOTAL_HALT_SEC', 'float', c.stateMachine.maxTotalHaltSec],
    ['WTO_AI_SM_STALE_MISS_SHOTS', 'int', c.stateMachine.stalemateMissShots],
    ['WTO_AI_SM_STALE_NOSHOT_HALTS', 'int', c.stateMachine.stalemateNoShotHalts],
    ['WTO_AI_SM_REPOS_MIN_MOVE_M', 'float', c.stateMachine.repositionMinMoveM],
    ['WTO_AI_SM_REPOS_STEP_M', 'float', c.stateMachine.repositionStepM],
    ['WTO_AI_SM_REPAIR_SAFE_DIST_M', 'float', c.stateMachine.repairSafeEnemyDistM],
    ['WTO_AI_SM_CLEAR_LOF_HOLD_SEC', 'float', c.stateMachine.clearLofHoldSec],
    ['WTO_AI_SM_CLEAR_LOF_STEP_M', 'float', c.stateMachine.clearLofStepM],
    ['WTO_AI_TACTICS_VISION_RANGE_M', 'float', c.tactics.visionRangeM],
    ['WTO_AI_TACTICS_ENGINE_AUDIO_M', 'float', c.tactics.engineAudioRangeM],
    ['WTO_AI_TACTICS_SHOT_AUDIO_M', 'float', c.tactics.shotAudioRangeM],
    ['WTO_AI_TACTICS_RADIO_SHARE_M', 'float', c.tactics.radioShareRangeM],
    ['WTO_AI_TACTICS_MEMORY_TTL_SEC', 'float', c.tactics.memoryTtlSec],
    ['WTO_AI_TACTICS_PEEK_COOLDOWN_SEC', 'float', c.tactics.peekCooldownSec],
    ['WTO_AI_EST_WATCH_MIN_SEC', 'float', c.estimation.watchMinSec],
    ['WTO_AI_EST_WATCH_MAX_SEC', 'float', c.estimation.watchMaxSec],
    ['WTO_AI_EST_MIN_SPAN_SEC', 'float', c.estimation.velSampleMinSpanSec],
    ['WTO_AI_EST_STABLE_SPAN_SEC', 'float', c.estimation.velStableSpanSec],
    ['WTO_AI_EST_JUMP_RESET_MPS', 'float', c.estimation.velJumpResetMps],
    ['WTO_AI_EST_BASE_SIGMA_M', 'float', c.estimation.baseAimSigmaM],
    ['WTO_AI_EST_LEAD_ERR_FRAC', 'float', c.estimation.leadErrorFrac],
    ['WTO_AI_EST_MAX_BIAS_M', 'float', c.estimation.maxBiasM],
    ['WTO_AI_EST_AIM_EXTRAP_MAX_SEC', 'float', c.estimation.aimExtrapolateMaxSec],
    ['WTO_AI_THREAT_RANGE_SCALE_M', 'float', c.threat.rangeScaleM],
    ['WTO_AI_THREAT_DISCOVERED_MUL', 'float', c.threat.discoveredMul],
    ['WTO_AI_THREAT_AIM_CONE_DEG', 'float', c.threat.aimConeDeg],
    ['WTO_AI_THREAT_NOT_AIMING_MUL', 'float', c.threat.notAimingMul],
    ['WTO_AI_THREAT_UNSEEN_MUL', 'float', c.threat.unseenMul],
    ['WTO_AI_THREAT_HIT_MEMORY_SEC', 'float', c.threat.hitMemorySec],
    ['WTO_AI_THREAT_HIT_MUL', 'float', c.threat.hitMul],
    ['WTO_AI_THREAT_CLOSE_RANGE_M', 'float', c.threat.pointBlankM],
    ['WTO_AI_THREAT_CLOSE_W', 'float', c.threat.pointBlankWeight],
    ['WTO_AI_THREAT_CLOSE_NOT_AIMING_MUL', 'float', c.threat.pointBlankNotAimingMul],
    ['WTO_AI_TURRET_MIN_DWELL_SEC', 'float', c.turret.minDwellSec],
    ['WTO_AI_TURRET_SWITCH_MARGIN', 'float', c.turret.switchMargin],
    ['WTO_AI_TURRET_SCAN_ARC_DEG', 'float', c.turret.scanArcDeg],
    ['WTO_AI_TURRET_SCAN_PERIOD_SEC', 'float', c.turret.scanPeriodSec],
    ['WTO_AI_TURRET_FIXED_MOUNT_SPAN_DEG', 'float', c.turret.fixedMountYawSpanDeg],
    ['WTO_AI_TURRET_BELIEF_DECAY_SEC', 'float', c.turret.beliefDecaySec],
    ['WTO_AI_TURRET_BELIEF_MERGE_DEG', 'float', c.turret.beliefMergeDeg],
    ['WTO_AI_TURRET_BELIEF_SWITCH_MARGIN', 'float', c.turret.beliefSwitchMargin],
    ['WTO_AI_TURRET_AUDIO_BELIEF_W', 'float', c.turret.audioBeliefWeight],
    ['WTO_AI_TURRET_RADIO_BELIEF_W', 'float', c.turret.radioBeliefWeight],
    ['WTO_AI_TURRET_HIT_BELIEF_W', 'float', c.turret.hitBeliefWeight],
    ['WTO_AI_TURRET_PRIOR_BELIEF_W', 'float', c.turret.priorBeliefWeight],
    ['WTO_AI_BHV_SCORE_SEC', 'float', c.behavior.scoreIntervalSec],
    ['WTO_AI_BHV_ADVANCE_HOLD_SEC', 'float', c.behavior.advanceHoldSec],
    ['WTO_AI_BHV_ENGAGE_HOLD_SEC', 'float', c.behavior.engageHoldSec],
    ['WTO_AI_BHV_HALT_HOLD_SEC', 'float', c.behavior.haltHoldSec],
    ['WTO_AI_BHV_COVER_HOLD_SEC', 'float', c.behavior.coverHoldSec],
    ['WTO_AI_BHV_REPOSITION_HOLD_SEC', 'float', c.behavior.repositionHoldSec],
    ['WTO_AI_BHV_POST_HOLD_SEC', 'float', c.behavior.postHoldSec],
    ['WTO_AI_BHV_DISPERSE_HOLD_SEC', 'float', c.behavior.disperseHoldSec],
    ['WTO_AI_BHV_TEMPER_SPREAD', 'float', c.behavior.temperSpread],
    ['WTO_AI_BHV_TARGET_VALUE_W', 'float', c.behavior.targetValueWeight],
    ['WTO_AI_BHV_NEAR_HALT_BONUS', 'float', c.behavior.nearThreatHaltBonus],
    ['WTO_AI_BHV_SWITCH_MARGIN', 'float', c.behavior.switchMargin],
    ['WTO_AI_BHV_ADVANCE', 'float', c.behavior.advanceScore],
    ['WTO_AI_BHV_ENGAGE', 'float', c.behavior.engageScore],
    ['WTO_AI_BHV_URGENCY_W', 'float', c.behavior.urgencyWeight],
    ['WTO_AI_BHV_HALT', 'float', c.behavior.haltScore],
    ['WTO_AI_BHV_CROSSFIRE', 'float', c.behavior.crossfirePenalty],
    ['WTO_AI_BHV_COVER', 'float', c.behavior.coverScore],
    ['WTO_AI_BHV_COVER_DANGER_W', 'float', c.behavior.coverDangerWeight],
    ['WTO_AI_BHV_COVER_RETRY_SEC', 'float', c.behavior.coverRetrySec],
    ['WTO_AI_BHV_DUEL_COVER_ADV_M', 'float', c.behavior.duelCoverAdvanceM],
    ['WTO_AI_BHV_DUEL_PUSH', 'float', c.behavior.duelPushScore],
    ['WTO_AI_BHV_DUEL_SUPPORT_M', 'float', c.behavior.duelSupportRadiusM],
    ['WTO_AI_BHV_PEEK_OUT_SEC', 'float', c.behavior.peekOutMaxSec],
    ['WTO_AI_BHV_UNSEEN_RANGE_M', 'float', c.behavior.unseenRangeM],
    ['WTO_AI_BHV_UNSEEN_SEEK', 'float', c.behavior.unseenSeekScore],
    ['WTO_AI_BHV_UNSEEN_AMBUSH_SEC', 'float', c.behavior.unseenAmbushMaxSec],
    ['WTO_AI_BHV_REPOSITION', 'float', c.behavior.repositionScore],
    ['WTO_AI_BHV_HOLD', 'float', c.behavior.holdScore],
    ['WTO_AI_BHV_DISPERSE', 'float', c.behavior.disperseScore],
    ['WTO_AI_BHV_ENGAGE_CREEP_MPS', 'float', c.behavior.engageCreepMps],
    ['WTO_AI_BHV_HULL_ANGLE_DEG', 'float', c.behavior.hullAngleDeg],
    ['WTO_AI_BHV_FACE_TOL_DEG', 'float', c.behavior.faceToleranceDeg],
    ['WTO_AI_BHV_FACE_MIN_DANGER', 'float', c.behavior.faceMinDanger],
    ['WTO_AI_BHV_REVERSE_ANGLE_DEG', 'float', c.behavior.reverseTravelAngleDeg],
    ['WTO_AI_BHV_REVERSE_MAX_TURN_M', 'float', c.behavior.reverseMaxTurnDistM],
    ['WTO_AI_BHV_REVERSE_MIN_MPS', 'float', c.behavior.reverseMinSpeedMps],
    ['WTO_AI_BHV_REVERSE_HOLD_SEC', 'float', c.behavior.reverseHoldSec],
    ['WTO_AI_BHV_STANCE_ARRIVE_M', 'float', c.behavior.stanceArriveRadiusM],
    ['WTO_AI_BHV_PROACTIVE_COVER_M', 'float', c.behavior.proactiveCoverRangeM],
    ['WTO_AI_BHV_ALERT_COVER_DIST_M', 'float', c.behavior.combatAlertCoverDistM],
    ['WTO_AI_BHV_FRONTAL_CONE_DEG', 'float', c.behavior.frontalMoveConeDeg],
    ['WTO_AI_BHV_SIDESCRAPE_MAX_DEG', 'float', c.behavior.sidescrapeMaxDeg],
    ['WTO_AI_BHV_TRANSIT_MIN_GOAL_M', 'float', c.behavior.transitMinGoalM],
    ['WTO_AI_BHV_SHOOTER_CROWD_R_M', 'float', c.behavior.shooterCrowdRadiusM],
    ['WTO_AI_BHV_SHOOTER_CROWD_MAX_ADV', 'int', c.behavior.shooterCrowdMaxAdv],
    ['WTO_AI_BHV_SHOOTER_CROWD_MAX_SUP', 'int', c.behavior.shooterCrowdMaxSup],
    ['WTO_AI_BHV_TRANSIT_MAX_SHOTS', 'int', c.behavior.transitMaxLongShots],
    ['WTO_AI_BHV_TRANSIT_COOLDOWN_SEC', 'float', c.behavior.transitShotCooldownSec],
    ['WTO_AI_BHV_SELF_DEF_AIMED_MUL', 'float', c.behavior.selfDefenseAimedMul],
    ['WTO_AI_BHV_CROWD_WRECK_WEIGHT', 'float', c.behavior.crowdWreckWeight],
    ['WTO_AI_BHV_CROWD_HURT_SEC', 'float', c.behavior.crowdHurtSec],
    ['WTO_AI_BHV_CROWD_CLOSE_M', 'float', c.behavior.crowdCloseM],
    ['WTO_AI_FC_MAX_RANGE_M', 'float', c.fireControl.maxEngageRangeM],
    ['WTO_AI_FC_CLOSE_RANGE_M', 'float', c.fireControl.closeRangeM],
    ['WTO_AI_FC_MID_RANGE_M', 'float', c.fireControl.midRangeM],
    ['WTO_AI_FC_LONG_RANGE_M', 'float', c.fireControl.longRangeM],
    ['WTO_AI_FC_STOP_SPEED_MAX_MPS', 'float', c.fireControl.stopSpeedMaxMps],
    ['WTO_AI_FC_HALT_GAIN_MIN', 'float', c.fireControl.haltGainMin],
    ['WTO_AI_FC_HALT_REACH_FRAC', 'float', c.fireControl.haltReachFrac],
    ['WTO_AI_FC_LONG_WINDOW_SEC', 'float', c.fireControl.longRangeWindowSec],
    ['WTO_AI_FC_BASE_ALIGN_DEG', 'float', c.fireControl.baseAlignDeg],
    ['WTO_AI_FC_BARREL_SETTLE_DEG_SEC', 'float', c.fireControl.barrelSettleDegSec],
    ['WTO_AI_FC_CLOSE_SETTLE_HOLD_SEC', 'float', c.fireControl.closeSettleHoldSec],
    ['WTO_AI_FC_SETTLE_HOLD_SEC', 'float', c.fireControl.settleHoldSec],
    ['WTO_AI_FC_AIM_ERROR_DEG', 'float', c.fireControl.aimErrorDeg],
    ['WTO_AI_FC_MOVE_ERR_DEG_PER_MPS', 'float', c.fireControl.moveErrDegPerMps],
    ['WTO_AI_FC_TURN_ERR_DEG_PER_DEG_SEC', 'float', c.fireControl.turnErrDegPerDegSec],
    ['WTO_AI_FC_STAB_ERR_FACTOR', 'float', c.fireControl.stabErrFactor],
    ['WTO_AI_FC_TARGET_HALF_HEIGHT_M', 'float', c.fireControl.targetHalfHeightM],
    ['WTO_AI_FC_FIRE_THRESHOLD', 'float', c.fireControl.fireThreshold],
    ['WTO_AI_FC_MIN_THRESHOLD', 'float', c.fireControl.minFireThreshold],
    ['WTO_AI_FC_AIMING_BONUS', 'float', c.fireControl.aimingThresholdBonus],
    ['WTO_AI_FC_CLOSE_BONUS', 'float', c.fireControl.closeThresholdBonus],
    ['WTO_AI_FC_ENEMY_RELOAD_BONUS', 'float', c.fireControl.enemyReloadThresholdBonus],
    ['WTO_AI_FC_ENEMY_RELOAD_SEC', 'float', c.fireControl.enemyReloadSec],
    ['WTO_AI_FC_FLEETING_BONUS', 'float', c.fireControl.fleetingThresholdBonus],
    ['WTO_AI_FC_FLEETING_LAT_MPS', 'float', c.fireControl.fleetingLateralMps],
    ['WTO_AI_FC_FLEETING_LOOKAHEAD_SEC', 'float', c.fireControl.fleetingLookAheadSec],
    ['WTO_AI_FC_RELOAD_PENALTY', 'float', c.fireControl.reloadThresholdPenalty],
    ['WTO_AI_FC_LONG_RELOAD_SEC', 'float', c.fireControl.longReloadSec],
    ['WTO_AI_FC_LOW_AMMO_ROUNDS', 'int', c.fireControl.lowAmmoRounds],
    ['WTO_AI_FC_LOW_AMMO_PENALTY', 'float', c.fireControl.lowAmmoThresholdPenalty],
    ['WTO_AI_FC_AIM_SKILL', 'float', c.fireControl.aimSkill],
    ['WTO_AI_FC_AC_MIN_RATE_HZ', 'float', c.fireControl.autocannonMinShotsPerSec],
    ['WTO_AI_FC_AIM_PICK_BLEND', 'float', c.fireControl.aimPickBlend],
    ['WTO_AI_FC_AIM_PICK_KEEP_M', 'float', c.fireControl.aimPickKeepM],
    ['WTO_AI_FC_AIM_SWITCH_HITS', 'int', c.fireControl.aimSwitchAfterHits],
    ['WTO_AI_FC_AIM_SWITCH_SHOTS', 'int', c.fireControl.aimSwitchAfterShots],
    ['WTO_AI_FC_WEAK_POINT_AIM', 'bool', c.fireControl.weakPointAim],
    ['WTO_AI_FC_WEAK_POINT_REFRESH_SEC', 'float', c.fireControl.weakPointRefreshSec],
    ['WTO_AI_FC_WEAK_POINT_MAX_CANDIDATES', 'int', c.fireControl.weakPointMaxCandidates],
    ['WTO_AI_FC_WEAK_POINT_MAX_RANGE_M', 'float', c.fireControl.weakPointMaxRangeM],
    ['WTO_AI_FC_RETREAT_PENALTY', 'float', c.fireControl.retreatThresholdPenalty],
    ['WTO_AI_FC_MIN_SHOT_INTERVAL_SEC', 'float', c.fireControl.minShotIntervalSec],
    ['WTO_AI_FC_AC_AIM_SLACK', 'float', c.fireControl.autocannonAimSlack],
    ['WTO_AI_FC_BURST_SEC', 'float', c.fireControl.burstSec],
    ['WTO_AI_FC_BURST_PAUSE_SEC', 'float', c.fireControl.burstPauseSec],
    ['WTO_AI_FC_AC_RELOAD_DETECT_SEC', 'float', c.fireControl.autocannonReloadDetectSec],
    ['WTO_AI_FC_AUX_ENABLED', 'bool', c.fireControl.auxWeapons],
    ['WTO_AI_FC_AUX_MAX_RANGE_M', 'float', c.fireControl.auxMaxRangeM],
    ['WTO_AI_FC_AUX_FIRE_AT_ARMOR', 'bool', c.fireControl.auxFireAtArmor],
    ['WTO_AI_FC_AC_MIN_AIM_SLACK_DEG', 'float', c.fireControl.autocannonMinAimSlackDeg],
    ['WTO_AI_FC_BURST_HOLD_SLACK_MUL', 'float', c.fireControl.burstHoldSlackMul],
    ['WTO_AI_FC_MG_MAX_RANGE_M', 'float', c.fireControl.machineGunMaxRangeM],
    ['WTO_AI_FC_ATGM_AIM_SLACK_DEG', 'float', c.fireControl.atgmAimSlackDeg],
    ['WTO_AI_FC_ATGM_SPEED_MPS', 'float', c.fireControl.atgmFlightSpeedMps],
    ['WTO_AI_FC_FRIENDLY_CORRIDOR_M', 'float', c.fireControl.friendlyCorridorM],
    ['WTO_AI_FC_BALLISTIC_STEP_M', 'float', c.fireControl.ballisticStepMaxM],
    ['WTO_AI_FC_BALLISTIC_SWEEP_R_M', 'float', c.fireControl.ballisticSweepRadiusM],
    ['WTO_AI_FC_MAX_CHECKS_PER_TICK', 'int', c.fireControl.maxPreFireChecksPerTick],
    ['WTO_AI_FC_MAX_CHECK_WAIT_SEC', 'float', c.fireControl.maxPreFireWaitSec],
    ['WTO_AI_FC_MIN_COMBAT_MOVE_MPS', 'float', c.fireControl.minCombatMoveMps],
    ['WTO_AI_FC_STAND_CAP_FRAC', 'float', c.fireControl.longRangeStandCapFrac],
    ['WTO_AI_FC_RANGE_ERR_NO_RF', 'float', c.fireControl.rangeErrNoRf],
    ['WTO_AI_FC_RANGE_ERR_OPTICAL_RF', 'float', c.fireControl.rangeErrOpticalRf],
    ['WTO_AI_FC_RANGE_ERR_LASER_RF', 'float', c.fireControl.rangeErrLaserRf],
    ['WTO_AI_SPLIT_SAM_ENABLED', 'bool', c.splitSam.enabled],
    ['WTO_AI_SPLIT_SAM_MAX_RANGE_M', 'float', c.splitSam.maxEngageRangeM],
    ['WTO_AI_SPLIT_SAM_MISSILE_CHANNELS', 'int', c.splitSam.missileChannelsMax],
    ['WTO_AI_SPLIT_SAM_TARGET_CHANNELS', 'int', c.splitSam.targetChannelsMax],
    ['WTO_AI_SPLIT_SAM_MAX_ATTACKERS', 'int', c.splitSam.maxAttackersPerTarget],
    ['WTO_AI_SPLIT_SAM_REACTION_SEC', 'float', c.splitSam.reactionDelaySec],
    ['WTO_AI_SPLIT_SAM_RELAUNCH_CD_SEC', 'float', c.splitSam.relaunchCooldownSec],
    ['WTO_AI_SPLIT_SAM_REARM_SEC', 'float', c.splitSam.rearmTimeSec],
    ['WTO_AI_SPLIT_SAM_SITE_MIN_M', 'float', c.splitSam.siteMinDistFromSpawnM],
    ['WTO_AI_SPLIT_SAM_SITE_MAX_M', 'float', c.splitSam.siteMaxDistFromSpawnM],
    ['WTO_AI_SPLIT_SAM_TRAVEL_TIMEOUT_SEC', 'float', c.splitSam.siteTravelTimeoutSec],
    ['WTO_AI_SPLIT_SAM_LAUNCHER_MIN_M', 'float', c.splitSam.launcherRadiusMinM],
    ['WTO_AI_SPLIT_SAM_LAUNCHER_MAX_M', 'float', c.splitSam.launcherRadiusMaxM],
    ['WTO_AI_DIAG_TELEMETRY', 'bool', c.diagnostics.telemetry],
    ['WTO_AI_DIAG_INTERVAL_SEC', 'float', c.diagnostics.telemetryIntervalSec],
    ['WTO_AI_STATS_ENABLED', 'bool', c.diagnostics.battleStats],
    ['WTO_AI_STATS_LOG_SEC', 'float', c.diagnostics.statsLogIntervalSec],
    ['WTO_AI_STATS_SAMPLE_SEC', 'float', c.diagnostics.statsSampleSec],
    ['WTO_AI_STATS_RANGE_M', 'float', c.diagnostics.statsSampleRangeM],
    ['WTO_AI_STATS_REAR_ARC_DEG', 'float', c.diagnostics.statsRearArcDeg],
    ['WTO_AI_TRACE_ENABLED', 'bool', c.diagnostics.trace],
    ['WTO_AI_TRACE_SEC', 'float', c.diagnostics.traceIntervalSec],
  ];
}

/** WTO_AI_NAVMESH_<T|W>_<KEY>, e.g. WTO_AI_NAVMESH_T_SHALLOW_WATER. */
function navCostEntries(prefix: 'T' | 'W', costs: GroundAiNavCosts): readonly DasEntry[] {
  return GROUND_AI_NAV_COST_KEYS.map((key): DasEntry => [
    `WTO_AI_NAVMESH_${prefix}_${key.replace(/[A-Z]/g, (c) => `_${c}`).toUpperCase()}`, 'float', costs[key],
  ]);
}

/** WTO_AI_PF_* constants of the path following, avoidance and unstick modules. */
function pathFollowEntries(p: GroundAiPathFollow): readonly DasEntry[] {
  return [
    ['WTO_AI_PF_REPLAN_SEC', 'float', p.replanIntervalSec],
    ['WTO_AI_PF_REPLAN_GOAL_MOVE_M', 'float', p.replanGoalMoveM],
    ['WTO_AI_PF_OFF_TRACK_REPLAN_M', 'float', p.offCorridorReplanM],
    ['WTO_AI_PF_LOOKAHEAD_SEC', 'float', p.lookaheadTimeSec],
    ['WTO_AI_PF_TRACKED_LOOK_MIN_M', 'float', p.trackedLookaheadMinM],
    ['WTO_AI_PF_TRACKED_LOOK_MAX_M', 'float', p.trackedLookaheadMaxM],
    ['WTO_AI_PF_WHEELED_LOOK_MIN_M', 'float', p.wheeledLookaheadMinM],
    ['WTO_AI_PF_WHEELED_LOOK_MAX_M', 'float', p.wheeledLookaheadMaxM],
    ['WTO_AI_PF_CORNER_ANGLE_DEG', 'float', p.cornerAngleDeg],
    ['WTO_AI_PF_CORNER_LAT_ACCEL', 'float', p.cornerLateralAccelMps2],
    ['WTO_AI_PF_BRAKE_DECEL', 'float', p.cornerBrakeDecelMps2],
    ['WTO_AI_PF_ARRIVE_RADIUS_M', 'float', p.arriveRadiusM],
    ['WTO_AI_PF_ARRIVE_MIN_MPS', 'float', p.arriveMinSpeedMps],
    ['WTO_AI_PF_NARROW_WALL_M', 'float', p.narrowWallMarginM],
    ['WTO_AI_PF_NARROW_SPEED_MPS', 'float', p.narrowSpeedMps],
    ['WTO_AI_PF_BUMPER_RAY_M', 'float', p.bumperRayM],
    ['WTO_AI_PF_BUMPER_STOP_M', 'float', p.bumperStopM],
    ['WTO_AI_PF_BUMPER_BLOCK_SEC', 'float', p.bumperBlockSec],
    ['WTO_AI_PF_TRAFFIC_TTC_SEC', 'float', p.trafficTtcSec],
    ['WTO_AI_PF_YIELD_WAIT_SEC', 'float', p.yieldWaitMaxSec],
    ['WTO_AI_PF_STATIONARY_MPS', 'float', p.stationarySpeedMps],
    ['WTO_AI_PF_PASS_MARGIN_M', 'float', p.passMarginM],
    ['WTO_AI_PF_PASS_SPEED_MPS', 'float', p.passSpeedMps],
    ['WTO_AI_PF_BLOCK_WAIT_SEC', 'float', p.blockWaitSec],
    ['WTO_AI_PF_BLOCK_TTL_SEC', 'float', p.blockTtlSec],
    ['WTO_AI_PF_CONTACT_GAP_M', 'float', p.contactGapM],
    ['WTO_AI_PF_CONTACT_REVERSE_SEC', 'float', p.contactReverseSec],
    ['WTO_AI_PF_CONTACT_REPEAT_SEC', 'float', p.contactRepeatSec],
    ['WTO_AI_PF_STUCK_WINDOW_SEC', 'float', p.stuckWindowSec],
    ['WTO_AI_PF_STUCK_MIN_PROGRESS_M', 'float', p.stuckMinProgressM],
    ['WTO_AI_PF_UNSTICK_REV_M', 'float', p.unstickReverseM],
    ['WTO_AI_PF_UNSTICK_REV_SEC', 'float', p.unstickReverseSec],
    ['WTO_AI_PF_UNSTICK_REPEAT_SEC', 'float', p.unstickRepeatSec],
    ['WTO_AI_PF_UNSTICK_MAX_ATTEMPTS', 'int', p.unstickMaxAttempts],
    ['WTO_AI_PF_JAM_RADIUS_M', 'float', p.jamRadiusM],
    ['WTO_AI_PF_JAM_COST_MUL', 'float', p.jamCostMul],
    ['WTO_AI_PF_JAM_TTL_SEC', 'float', p.jamTtlSec],
    ['WTO_AI_PF_GIVE_UP_RADIUS_M', 'float', p.giveUpRadiusM],
    ['WTO_AI_PF_GIVE_UP_COST_MUL', 'float', p.giveUpCostMul],
    ['WTO_AI_PF_RUBBLE_RADIUS_M', 'float', p.rubbleRadiusM],
    ['WTO_AI_PF_RUBBLE_COST_MUL', 'float', p.rubbleCostMul],
    ['WTO_AI_PF_RUBBLE_TTL_SEC', 'float', p.rubbleTtlSec],
    ['WTO_AI_PF_WRECK_RADIUS_M', 'float', p.wreckRadiusM],
    ['WTO_AI_PF_WRECK_COST_MUL', 'float', p.wreckCostMul],
    ['WTO_AI_PF_WRECK_TTL_SEC', 'float', p.wreckTtlSec],
    ['WTO_AI_PF_WRECK_CLUSTER_M', 'float', p.wreckClusterRadiusM],
    ['WTO_AI_PF_WRECK_CLUSTER_MIN', 'int', p.wreckClusterMin],
    ['WTO_AI_PF_BLOCK_RADIUS_M', 'float', p.blockRadiusM],
    ['WTO_AI_PF_BLOCK_COST_MUL', 'float', p.blockCostMul],
    ['WTO_AI_PF_ORBIT_WINDOW_SEC', 'float', p.orbitWindowSec],
    ['WTO_AI_PF_ORBIT_MAX_NET_M', 'float', p.orbitMaxNetM],
  ];
}

function formatDasLiteral(name: string, kind: 'bool' | 'int' | 'float' | 'string', value: boolean | number | string): string {
  if (kind === 'bool') {
    if (typeof value !== 'boolean') throw new Error(`ground AI config ${name} must be boolean`);
    return value ? 'true' : 'false';
  }
  if (kind === 'int') {
    if (typeof value !== 'number' || !Number.isInteger(value) || value < -2147483648 || value > 2147483647) {
      throw new Error(`ground AI config ${name} must be a 32-bit integer`);
    }
    return String(value);
  }
  if (kind === 'float') {
    if (typeof value !== 'number' || !Number.isFinite(value)) throw new Error(`ground AI config ${name} must be finite`);
    const text = String(value);
    return text.includes('.') || text.includes('e') || text.includes('E') ? text : `${text}.0`;
  }
  if (typeof value !== 'string' || /[\r\n\0]/.test(value)) {
    throw new Error(`ground AI config ${name} must be a single-line string`);
  }
  return `"${value.replaceAll('\\', '\\\\').replaceAll('"', '\\"')}"`;
}
