import assert from 'node:assert/strict';
import { spawnSync } from 'node:child_process';
import { existsSync, mkdtempSync, readdirSync, readFileSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { basename, join } from 'node:path';
import { describe, it } from 'node:test';
import { fileURLToPath } from 'node:url';
import { adaptGroundAiScriptForVersion } from './game-pack.ts';

const repoRoot = fileURLToPath(new URL('../../../..', import.meta.url));
const groundAiDir = join(repoRoot, 'game-ai', 'ground');
const buildDir = join(repoRoot, 'build');
const daslangExe = join(buildDir, 'daslang', 'bin', 'daslang.exe');
const simConfig = join(buildDir, 'wto-ai-sim', 'wto_ai_config_common.das');
const projectFile = join(repoRoot, 'native', 'wto-ai-sim', 'das', 'sim.das_project');
const compileCheck = join(repoRoot, 'native', 'wto-ai-sim', 'das', 'compile_check.das');

interface GroundAiScript {
  readonly name: string;
  readonly source: string;
  readonly code: string;
}

function stripLineComments(source: string): string {
  return source
    .split(/\r?\n/)
    .map((line) => {
      const idx = line.indexOf('//');
      return idx >= 0 ? line.slice(0, idx) : line;
    })
    .join('\n');
}

function loadGroundAiScripts(): GroundAiScript[] {
  return readdirSync(groundAiDir)
    .filter((name) => name.endsWith('.das'))
    .sort()
    .map((name) => {
      const source = readFileSync(join(groundAiDir, name), 'utf8');
      return { name, source, code: stripLineComments(source) };
    });
}

function readScript(name: string): string {
  return stripLineComments(readFileSync(join(groundAiDir, name), 'utf8'));
}

// Source of one definition, from its `def` line up to (not including) the next marker.
function sliceDef(source: string, startMarker: string, endMarker: string): string {
  const start = source.indexOf(startMarker);
  assert.ok(start >= 0, `${startMarker} missing`);
  const end = source.indexOf(endMarker, start + startMarker.length);
  assert.ok(end > start, `${endMarker} missing after ${startMarker}`);
  return source.slice(start, end);
}

function runDaslang(scriptPath: string) {
  return spawnSync(
    daslangExe,
    ['-v1syntax', '-no-module-cache', '-project', projectFile, scriptPath],
    { cwd: buildDir, encoding: 'utf8' },
  );
}

function runDaslangTrap(label: string, body: string) {
  const dir = mkdtempSync(join(tmpdir(), 'wto-das-trap-'));
  try {
    const file = join(dir, `${label}.das`);
    writeFileSync(file, body, 'utf8');
    return runDaslang(file);
  } finally {
    rmSync(dir, { recursive: true, force: true });
  }
}

describe('ground AI daScript real-engine contract', () => {
  const scripts = loadGroundAiScripts();

  it('every script using %game.utils.utils_common helpers explicitly requires it', () => {
    const utilsHelper = /\b(foreach_primary_gun|foreach_weapon|foreach_torpedo_gun|foreach_rocket_gun)\s*\(/;
    const calcShootTm3 = /\bweapon_calcShootTm\s*\([^,\n]+,[^,\n]+,[^,\n]+\)/;
    const requireUtils = /^[ \t]*require[ \t]+%game\.utils\.utils_common\b/m;

    for (const s of scripts) {
      if (utilsHelper.test(s.code) || calcShootTm3.test(s.code)) {
        assert.match(
          s.code,
          requireUtils,
          `${s.name} calls a %game.utils.utils_common helper without requiring %game.utils.utils_common`,
        );
      }
    }
  });

  it('never treats WTBulletSet.bullet[i] (BulletProperties) as a PropsId or BaseShellProperties', () => {
    const derefBullet = /\*[ \t]*[A-Za-z0-9_.]+\.bullet\s*\[/;
    const badBulletField = /\.bullet\s*\[[^\]]+\]\s*\.\s*(shellPropsId|valid|spacked)\b/;

    for (const s of scripts) {
      assert.doesNotMatch(
        s.code,
        derefBullet,
        `${s.name} dereferences WTBulletSet.bullet[i] (BulletProperties const? is not PropsId)`,
      );
      assert.doesNotMatch(
        s.code,
        badBulletField,
        `${s.name} reads shellPropsId/valid/spacked on WTBulletSet.bullet[i] instead of weapon.prop.shellProps.shellPropsId`,
      );
    }
  });

  it('never copies temporary shellProps.shellPropsId without .spacked', () => {
    const rawAssign = /=[ \t]*[^;\n]*shellProps\.shellPropsId(?!\s*\.\s*spacked\b)/;

    for (const s of scripts) {
      assert.doesNotMatch(
        s.code,
        rawAssign,
        `${s.name} copies shellProps.shellPropsId directly without .spacked (causes error[30915] in real engine)`,
      );
    }
  });

  it('all local %appGame.wtoai requires resolve and module declarations match filenames', () => {
    const known = new Set(scripts.map((s) => basename(s.name, '.das')));
    known.add('wto_ai_config_common');
    const localRequire = /^[ \t]*require[ \t]+%appGame\.wtoai\.([a-z0-9_]+)\b/gm;

    for (const s of scripts) {
      const stem = basename(s.name, '.das');
      for (const match of s.code.matchAll(localRequire)) {
        const target = match[1]!;
        assert.ok(known.has(target), `${s.name} requires unknown module %appGame.wtoai.${target}`);
      }
      if (s.name.endsWith('_common.das')) {
        assert.match(
          s.code,
          new RegExp(`^[ \\t]*module[ \\t]+${stem}[ \\t]+shared\\b`, 'm'),
          `${s.name} must declare "module ${stem} shared"`,
        );
      }
      if (s.name === 'wto_ai_runtime.das') {
        assert.doesNotMatch(
          s.code,
          /^[ \t]*module\b.*\bshared\b/m,
          'wto_ai_runtime.das must not declare itself as a shared module',
        );
      }
    }
  });

  it('version adaptation rewrites 2.63 bullet fields across all shipped ground AI scripts', () => {
    for (const s of scripts) {
      assert.equal(adaptGroundAiScriptForVersion(s.source, '2.63.0.15'), s.source, s.name);
      const legacy = adaptGroundAiScriptForVersion(s.source, '2.62.0.1');
      assert.doesNotMatch(legacy, /\bloadedBulletType\b/, `${s.name} kept loadedBulletType for <2.63`);
      assert.doesNotMatch(legacy, /\bselectedBulletType\b/, `${s.name} kept selectedBulletType for <2.63`);
    }
  });

  it('no struct in options no_global_heap = true ground AI scripts declares a string field', () => {
    for (const s of scripts) {
      if (!/^[ \t]*options[ \t]+no_global_heap[ \t]*=[ \t]*true\b/m.test(s.code)) continue;
      const lines = s.code.split(/\r?\n/);
      let inStruct = false;
      for (let i = 0; i < lines.length; i++) {
        const line = lines[i] ?? '';
        if (/^struct\b/.test(line)) {
          inStruct = true;
          continue;
        }
        if (inStruct && /^\S/.test(line)) {
          inStruct = false;
        }
        if (inStruct) {
          assert.doesNotMatch(
            line,
            /^[ \t]+[a-zA-Z0-9_]+[ \t]*:[ \t]*string\b/,
            `${s.name}:${i + 1} declares a string field inside a struct under no_global_heap = true (causes dangling temp-heap pointer)`,
          );
        }
      }
    }
  });

  it('local_mp_bot_tank_ammo.c uses eastl::vector (begin/end/cap_end) and 6-slot empty weapon_name layout', () => {
    const ammoHook = readFileSync(join(repoRoot, 'native', 'wto-net', 'src', 'local_mp_bot_tank_ammo.c'), 'utf8');
    assert.match(ammoHook, /typedef\s+struct\s+ReflBulletVec\b/);
    assert.match(ammoHook, /const\s+ReflBulletEntry\s*\*\s*begin\s*;/);
    assert.match(ammoHook, /const\s+ReflBulletEntry\s*\*\s*end\s*;/);
    assert.match(ammoHook, /const\s+ReflBulletEntry\s*\*\s*cap_end\s*;/);
    assert.doesNotMatch(ammoHook, /\bLMP_TAB_OFF_COUNT\b/);
    assert.doesNotMatch(ammoHook, /\bLMP_TAB_OFF_CAPACITY\b/);
    assert.match(ammoHook, /\bREFL_TANK_BULLET_SLOTS\s*=\s*6\b/);
    assert.match(ammoHook, /entries\[count\]\.weapon_name\s*=\s*""/);
    assert.match(ammoHook, /stock->weapon_name\[0\]\s*==\s*'\\0'/);
    assert.match(ammoHook, /memcpy\(merged,\s*overrides,\s*count\s*\*\s*sizeof\(\*merged\)\)/);
  });
});

describe('ground AI split SAM and anti-stacking invariants', () => {
  it('wires crowd dispersion and split SAM hooks into wto_ai_runtime.das', () => {
    const runtime = readScript('wto_ai_runtime.das');
    for (const symbol of [
      'wto_crowd_update_all',
      'wto_split_sam_tick',
      'wto_split_sam_wants_parked',
      'wto_split_sam_is_managed_launcher',
      'wto_split_sam_on_unit_dead',
      'wto_airdef_tick',
      'wto_airdef_is_managed',
      'wto_split_sam_tick_sites',
    ]) {
      assert.match(runtime, new RegExp(`\\b${symbol}\\b`), `wto_ai_runtime.das missing ${symbol}`);
    }
  });

  it('keeps WTO_BHV_DISPERSE wired between behavior and tactics', () => {
    const behavior = readScript('wto_ai_behavior_common.das');
    const tactics = readScript('wto_ai_tactics_common.das');
    assert.match(behavior, /\bWTO_BHV_DISPERSE\b/);
    assert.match(tactics, /def\s+private\s+wto_tac_disperse\b|def\s+wto_tac_disperse\b/);
    assert.match(tactics, /\bwto_tac_disperse\s*\(/);
  });

  it('parks deployed split SAM batteries and preserves in-flight missile guidance', () => {
    const ssam = readScript('wto_ai_split_sam_common.das');
    assert.match(ssam, /desiredSpeedMps\s*=\s*0\.0/);
    assert.match(ssam, /moveSys\.inactive\s*=\s*true/);
    assert.match(ssam, /\bhasMissilesInFlight\b/);
    assert.doesNotMatch(ssam, /detectors\s*\|>\s*push\s*\(\s*bat\.fcsEid\s*\)/);
    assert.doesNotMatch(ssam, /"attack_target"/);
    assert.match(ssam, /set_unit_attack_type\([^)]*"fire_at_will"\)/);
    // LocalMP player-slot bots have URF_LOCAL_CONTROL (unit+0x58 & 0x04) == 0, so
    // set_search_radar_enabled(true) returns early without updating SensorArray. Both
    // set_search_radar_enabled(true) and changeSensorPowerModeByCond(false) must be called once
    // stationary, and changeSensorPowerModeByCond(true) (power OFF) must never be called.
    assert.match(ssam, /set_search_radar_enabled\s*\(\s*true\s*\)/);
    const enableStart = ssam.indexOf('def private wto_ssam_enable_fcs_radar');
    const enableEnd = ssam.indexOf('def private wto_ssam_bind_site', enableStart);
    assert.ok(enableStart >= 0 && enableEnd > enableStart, 'wto_ssam_enable_fcs_radar missing');
    const enableBody = ssam.slice(enableStart, enableEnd);
    assert.match(enableBody, /set_search_radar_enabled\s*\(\s*true\s*\)/);
    assert.match(enableBody, /changeSensorPowerModeByCond\s*\(\s*false\s*\)/);

    const tickStart = ssam.indexOf('def public wto_split_sam_tick');
    assert.ok(tickStart >= 0, 'wto_split_sam_tick missing');
    const tickBody = ssam.slice(tickStart);
    assert.doesNotMatch(tickBody, /useSearchRadar\s*=\s*false/, 'wto_split_sam_tick must not disable FCS radar');
    assert.doesNotMatch(tickBody, /set_search_radar_enabled\s*\(\s*false\s*\)/, 'wto_split_sam_tick must not disable FCS radar');
    assert.doesNotMatch(tickBody, /changeSensorPowerModeByCond\s*\(\s*true\s*\)/, 'wto_split_sam_tick must not power off FCS radar');
    const seekEnd = tickBody.indexOf('if bat.state == WTO_SSAM_DEPLOYING');
    assert.ok(seekEnd > 0, 'WTO_SSAM_DEPLOYING block missing');
    assert.doesNotMatch(tickBody.slice(0, seekEnd), /wto_ssam_enable_fcs_radar\s*\(/, 'SEEK_SITE must not deploy radar while moving');

    // Launcher fire-control configuration: match stock sam_site_* (maxNumAttackersPerTarget = 0),
    // bypass flaky radar-bitmask check_visibility_target gating, and override large gun BLK
    // aimMinDist (e.g. Aster 30 3000 m, Buk-M3 1500 m) with a positive close-range minimum.
    const cfgStart = ssam.indexOf('def private wto_ssam_configure_launcher');
    const cfgEnd = ssam.indexOf('def private wto_ssam_enable_fcs_radar', cfgStart);
    assert.ok(cfgStart >= 0 && cfgEnd > cfgStart, 'wto_ssam_configure_launcher missing');
    const cfgBody = ssam.slice(cfgStart, cfgEnd);
    assert.match(cfgBody, /set_check_visibility_target\s*\(\s*false\s*\)/);
    assert.doesNotMatch(cfgBody, /set_check_visibility_target\s*\(\s*true\s*\)/);
    assert.match(cfgBody, /maxNumAttackersPerTarget\s*=\s*0\b/);
    assert.match(cfgBody, /maxNumAttackersPerTargetGroupIdx\s*=\s*-1\b/);
    assert.doesNotMatch(cfgBody, /register_attack_counter\s*\(/);
    assert.doesNotMatch(cfgBody, /set_gun_properties_from_mission\([^)]*maxR,\s*-1\.0/);
  });

  it('fields air defence as mission AI on probed posts, capped and replaced only on loss', () => {
    // A player-slot bot is flagged remotely controlled: its sensor state machines and AI fire
    // control never run, so a SPAA bot can neither radiate nor launch. In Ground Realistic the
    // server hands its air-defence candidates to the game and the ground AI fields them as
    // mission AI instead (what stock sam_sites.das does for its own tracker_radar and launchers).
    const spawnMod = readScript('wto_ai_spawn_common.das');
    const airdef = readScript('wto_ai_air_defence_common.das');
    const ssam = readScript('wto_ai_split_sam_common.das');
    const runtime = readScript('wto_ai_runtime.das');

    // No stand-in beside a bot any more, and nothing bound to one.
    assert.equal(existsSync(join(groundAiDir, 'wto_ai_twin_common.das')), false);
    for (const source of [airdef, ssam, runtime, spawnMod]) {
      assert.doesNotMatch(source, /\bwto_twin\w*|\bradarEid\b|\bg_twins\b/, 'stand-in leftovers');
    }

    // Every vehicle is created the way a battery launcher is: air targets only, ground targets off.
    const spawn = sliceDef(spawnMod, 'def public wto_spawn_unit', 'def public wto_spawn_ammo');
    assert.match(spawn, /createEntity\("tank\+unit_init_params"\)/);
    assert.match(spawn, /set\("unit__className", bare\)/);
    assert.match(spawn, /set\("setting__targetAir", true\)/);
    assert.match(spawn, /set\("setting__targetGnd", false\)/);
    assert.match(spawn, /set\("setting__targetAAA", false\)/);
    assert.match(spawn, /set\("setting__toGround", true\)/);
    assert.doesNotMatch(spawn, /"attack_target"/);
    for (const source of [airdef, spawnMod]) {
      // The radar is only ever powered up: split SAM radar BLKs park it for good on power off.
      assert.doesNotMatch(source, /set_search_radar_enabled\s*\(\s*false\s*\)/);
      assert.doesNotMatch(source, /changeSensorPowerModeByCond\s*\(\s*true\s*\)/);
      assert.doesNotMatch(source, /useSearchRadar\s*=\s*false/);
    }

    // No vehicle appears on an unprobed point: the centre, corners and edge centres of its hull
    // footprint are probed against the real ground before anything is created.
    const ground = sliceDef(spawnMod, 'def public wto_spawn_ground_ok', 'def public wto_spawn_pick_spot');
    assert.match(ground, /wto_terrain_point_valid\(army, pt\)/);
    assert.match(ground, /for c in range\(8\)/);
    assert.match(ground, /WTO_SPAWN_FOOTPRINT_STEP_M/);
    assert.match(spawnMod, /for ri in range\(2\)[\s\S]*wto_spawn_ground_ok\(army, cand, halfLen, halfWid\)/);

    // The plan comes from the server through the native mission action; names are used at once
    // and never kept in module state (no string survives the call under no_global_heap).
    assert.match(airdef, /call_mission_action\("wtoAirDefPlan", blk\)/);
    const state = sliceDef(airdef, 'struct public WtoAirDefUnit', 'def public wto_airdef_is_managed');
    assert.doesNotMatch(state, /:\s*string\b/);

    // Posts are spaced: every candidate is checked against the live posts and both spawn points.
    const allowed = sliceDef(airdef, 'def private wto_airdef_post_allowed', 'def private wto_airdef_find_post');
    assert.match(allowed, /wto_spawn_ground_ok\(army, cand, 3\.4, 2\.0\)/);
    assert.match(allowed, /world\.caps\[c\]\.center/);
    assert.match(allowed, /WTO_AIRDEF_SPAWN_CLEAR_M/);
    assert.match(allowed, /teamSpawnCenter\[enemy\]/);
    assert.match(allowed, /WTO_AIRDEF_BATTERY_GAP_M/);
    assert.match(allowed, /WTO_AIRDEF_SINGLE_GAP_M/);

    // A battery is a radar vehicle on the post with its launchers flanking it; a single is one
    // vehicle. Both go through the probed spawn path.
    const deploy = sliceDef(airdef, 'def private wto_airdef_deploy', 'def private wto_airdef_apply_single');
    assert.match(deploy, /wto_split_sam_deploy_site\(world, now, army, cls, pos, faceDir, launchers, deploySec, ticketCost, sam\)/);
    assert.match(deploy, /wto_spawn_unit\(cls, army, pos, faceDir, ticketCost\)/);
    assert.doesNotMatch(deploy, /createEntity\(/);

    // The team never fields more units than it opened with, and only a loss triggers a
    // replacement: a cap on the late battle instead of the piling-up of forced last respawns.
    const teamTick = sliceDef(airdef, 'def private wto_airdef_team_tick', 'def public wto_airdef_tick');
    assert.match(teamTick, /team\.reinforceLeft > 0 && firstLost >= 0 && alive < team\.planned && now >= team\.reinforceAt/);
    assert.match(teamTick, /team\.reinforceLeft--/);
    assert.match(airdef, /let private WTO_AIRDEF_REINFORCE_MAX = 2/);
    assert.match(airdef, /let private WTO_AIRDEF_MAX_BATTERIES = 2/);
    // Batteries take at most half the team count and never more than two: a 3-unit team fields
    // 1 battery + 2 singles, a 4-unit team 2 batteries + 2 singles (or 1 battery + 3 singles when
    // only one battery candidate exists), so the enemy never drops below one battery.
    const composition = sliceDef(airdef, 'def private wto_airdef_composition', 'def private wto_airdef_nominal');
    assert.match(composition, /batteries = min\(min\(count \/ 2, WTO_AIRDEF_MAX_BATTERIES\), haveB\)/);
    assert.match(composition, /singles = min\(count - batteries, haveS\)/);
    assert.match(composition, /min\(haveB, WTO_AIRDEF_MAX_BATTERIES\)/, 'shortage fill must never exceed the two-battery cap');
    // A vehicle the engine set down elsewhere is put back on its probed post.
    const update = sliceDef(airdef, 'def private wto_airdef_update_units', 'def private wto_airdef_team_tick');
    assert.match(update, /teleportToPos\(false, u\.pos\)/);

    // Mission AI only: nothing the ground AI spawned enters the bot pipeline, in either tick.
    const pipeline = sliceDef(runtime, 'def wto_ai_pipeline_es', 'def wto_ai_phys_tick_es');
    const physTick = runtime.slice(runtime.indexOf('def wto_ai_phys_tick_es'));
    assert.match(pipeline, /wto_airdef_is_managed\(g_airdef, eid\)/);
    assert.match(physTick, /wto_airdef_is_managed\(g_airdef, eid\)/);
    assert.match(runtime, /g_airdef = WtoAirDefState\(\)/);
    const worldTick = sliceDef(runtime, 'def wto_ai_world_tick_es', '[es(tag=server, before=wto_ai_pipeline_es)]');
    assert.match(worldTick, /wto_split_sam_tick_sites\(g_world, now, g_split_sam\)/);
    assert.match(worldTick, /wto_airdef_tick\(g_world, now, g_airdef, g_split_sam\)/);
    assert.doesNotMatch(pipeline, /wto_airdef_tick\(/);

    // A deployed site binds its own radar vehicle as the tracker, and that vehicle is managed
    // (kept out of the bot pipeline) like the launchers.
    const bind = sliceDef(ssam, 'def private wto_ssam_bind_site', 'def private wto_ssam_launcher_ammo');
    assert.match(bind, /trackers \|> push\(bat\.fcsEid\)/);
    const managed = sliceDef(ssam, 'def public wto_split_sam_is_managed_launcher', 'def private wto_ssam_find_by_fcs');
    assert.match(managed, /if b\.site && b\.fcsEid == eid/);
    const site = sliceDef(ssam, 'def public wto_split_sam_deploy_site', 'def public wto_split_sam_site_dead');
    assert.match(site, /wto_spawn_unit\(fcsClassName, army, sitePos, faceDir, ticketCost\)/);
    assert.match(site, /wto_ssam_spawn_launchers\(world, now, sitePos, fcsClassName, bat\)/);
    const sites = ssam.slice(ssam.indexOf('def public wto_split_sam_tick_sites'));
    assert.match(sites, /wto_ssam_bind_site\(fcsUnit, now, bat\)/);
    assert.match(sites, /wto_ssam_tick_active\(world, fcsUnit, now, bat\)/);
  });

  it('keeps standalone SPAA/SAM bots steady at post and engaging aircraft with fire_at_will', () => {
    const fire = readScript('wto_ai_fire_common.das');
    const runtime = readScript('wto_ai_runtime.das');
    const anchors = readScript('wto_ai_commander_anchors_common.das');
    const actions = readScript('wto_ai_tactics_actions_common.das');
    const behavior = readScript('wto_ai_behavior_common.das');

    // wto_yield_air_fire must use fire_at_will (never attack_target, which requires mission target lists)
    // and keep search radar enabled.
    const yieldStart = fire.indexOf('def private wto_yield_air_fire');
    const yieldEnd = fire.indexOf('def private wto_fire_refresh_primary', yieldStart);
    assert.ok(yieldStart >= 0 && yieldEnd > yieldStart, 'wto_yield_air_fire missing');
    const yieldBody = fire.slice(yieldStart, yieldEnd);
    assert.match(yieldBody, /set_unit_attack_type\([^)]*"fire_at_will"\)/);
    assert.doesNotMatch(yieldBody, /"attack_target"/);
    assert.match(yieldBody, /set_search_radar_enabled\s*\(\s*true\s*\)/);
    assert.match(yieldBody, /changeSensorPowerModeByCond\s*\(\s*false\s*\)/);
    assert.match(yieldBody, /set_check_visibility_target\s*\(\s*false\s*\)/);

    // Spawn-time SPAA radar & missile min-range preparation must stay wired in runtime.
    assert.match(fire, /def\s+public\s+wto_fire_prepare_spaa\b/);
    assert.match(runtime, /\bwto_fire_prepare_spaa\s*\(/);

    // Commander SPAA assignment must hold one stable post instead of periodic tickIdx/shot churn.
    const spaaCmdStart = anchors.indexOf('def private wto_cmd_pick_spaa_anchor');
    assert.ok(spaaCmdStart >= 0, 'wto_cmd_pick_spaa_anchor missing');
    const spaaCmdBody = anchors.slice(spaaCmdStart);
    assert.doesNotMatch(spaaCmdBody, /\btickIdx\b/, 'SPAA anchor must not rotate periodically on tickIdx');
    assert.doesNotMatch(spaaCmdBody, /\bshotTriggered\b/, 'SPAA anchor must not relocate after every shot');

    // SPAA tactics must scan world.units for enemy aircraft across air-defense range, not rely
    // solely on the 2600 m ground-barrel perception cone.
    const spaaTacStart = actions.indexOf('def public wto_sm_handle_spaa');
    const spaaTacEnd = actions.indexOf('def public wto_sm_handle_disabled_and_repair', spaaTacStart);
    assert.ok(spaaTacStart >= 0 && spaaTacEnd > spaaTacStart, 'wto_sm_handle_spaa missing');
    const spaaTacBody = actions.slice(spaaTacStart, spaaTacEnd);
    assert.match(spaaTacBody, /world\.unitCount/);
    assert.match(spaaTacBody, /\bu\.isAir\b/);
    assert.match(spaaTacBody, /spaaYieldAir\s*=\s*true/);
    // Single SPAA hull handling lives entirely in wto_sm_handle_spaa (next test); the generic
    // scorer must not carry a SPAA special case that only works once the post is reached.
    assert.doesNotMatch(behavior, /\bspaaSettled\b/);
  });

  it('gives every single SPAA one reachable, spaced post and never falls back to tank hull behaviors', () => {
    const anchors = readScript('wto_ai_commander_anchors_common.das');
    const commander = readScript('wto_ai_commander_common.das');
    const corridors = readScript('wto_ai_commander_corridors_common.das');
    const actions = readScript('wto_ai_tactics_actions_common.das');
    const tactics = readScript('wto_ai_tactics_common.das');
    const behavior = readScript('wto_ai_behavior_common.das');
    const order = readScript('wto_ai_order_common.das');

    // Posts are ranked over all five slots by navigation-mesh reachability from the vehicle, open
    // sky, and spacing from the posts other friendly SPAAs already hold (eid % 5 alone collides).
    const gap = sliceDef(anchors, 'def private wto_cmd_spaa_post_gap_sq', 'def private wto_cmd_pick_spaa_anchor');
    assert.match(gap, /other\.spaaAnchorValid\s*&&\s*other\.role\s*==\s*WTO_CMD_SPAA/);
    assert.match(gap, /wto_xz_dist_sq\(cand,\s*other\.spaaAnchorPos\)/);
    const reach = sliceDef(anchors, 'def private wto_cmd_spaa_post_reach', 'def private wto_cmd_spaa_post_gap_sq');
    assert.match(reach, /\bwto_navq_raycast\s*\(/);
    assert.match(reach, /\bwto_navq_nearest\s*\(/);
    const pick = sliceDef(anchors, 'def private wto_cmd_pick_spaa_anchor', 'def private wto_cmd_pick_spaa_settle');
    assert.match(pick, /\bwto_cmd_spaa_post_reach\s*\(/);
    assert.match(pick, /\bwto_cmd_spaa_post_gap_sq\s*\(/);
    assert.match(pick, /WTO_AI_CMD_SPAA_POST_SPACING_M/);
    assert.doesNotMatch(pick, /\bbreak\b/, 'every slot must be ranked, not the first sky-clear one taken');
    // Both commander paths hand over the bot table plus the vehicle's own slot index.
    assert.match(commander, /wto_cmd_assign_spaa\([^;]*spaaIdx\[si\],\s*bots\)/);
    assert.match(corridors, /wto_cmd_assign_spaa\([^;]*spaaIdx\[si\],\s*bots\)/);

    // A SPAA that stops closing in on its post switches to another post once, then takes root in
    // place; evading, repairing and engaging aircraft never count as being stuck.
    const watch = sliceDef(anchors, 'def private wto_cmd_spaa_watch(', 'def public wto_cmd_assign_spaa');
    assert.match(watch, /spaaPostSwitched\s*=\s*true/);
    assert.match(watch, /if\s+!ord\.spaaPostSwitched/);
    assert.match(watch, /why=switch/);
    assert.match(watch, /why=settle/);
    assert.match(watch, /\bwto_cmd_pick_spaa_settle\s*\(/);
    assert.match(watch, /spaaSettleArrive\s*=\s*true/);
    assert.match(watch, /clusterAllyCount\s*>=\s*3/, 'sitting in a traffic jam must not count as a dead end');
    assert.match(watch, /!marching/);
    assert.doesNotMatch(watch, /WTO_STATE_DISABLED/, 'evading/repairing must not feed the watchdog');
    assert.match(order, /WTO_ORDER_SPAA_HOLD_RADIUS_M\s*:\s*float\s*=\s*25\.0/);
    assert.match(order, /spaaSettleArrive\s*:\s*bool\s*=\s*false/);

    // wto_sm_handle_spaa owns the whole hull of a single SPAA: evade < 220 m, stop for aircraft,
    // hold at the post (any SPAA, gun or SAM), otherwise march. Its only `return false` is the
    // role check, so ridge withdrawal and the tank behavior scorer are never reached.
    const unjam = sliceDef(actions, 'def private wto_spaa_unjam', 'def public wto_sm_handle_spaa');
    const spaa = sliceDef(actions, 'def public wto_sm_handle_spaa', 'def public wto_sm_handle_disabled_and_repair');
    assert.match(spaa, /distXZ\s*<\s*220\.0/);
    assert.match(spaa, /"spaa_evade_tank"/);
    assert.match(spaa, /"spaa_air_engage"/);
    assert.match(spaa, /"spaa_air_watch"/);
    assert.match(spaa, /"spaa_advance"/);
    assert.match(spaa, /WTO_ORDER_SPAA_HOLD_RADIUS_M/);
    assert.doesNotMatch(spaa, /!hasGroundThreat\s*&&/, 'distant ground LOS must not cancel the post hold');
    assert.equal(spaa.match(/return false/g)?.length, 1, 'wto_sm_handle_spaa must handle every SPAA tick');
    assert.doesNotMatch(spaa, /WTO_STATE_(RIDGE_WITHDRAW|RETREAT_COVER|COVER_RELOAD|REPOSITION|SHORT_HALT|HULL_ANGLE)\b/);
    // Crowd dispersion only for a hard jam (< 7 m), never for soft crowding.
    assert.match(spaa, /\bwto_spaa_unjam\s*\(/);
    assert.match(unjam, /nearestAllyDistM\s*>=\s*7\.0/);
    assert.match(unjam, /\bwto_crowd_pick_disperse_pos\s*\(/);
    assert.doesNotMatch(behavior, /\bspaaSettled\b/);

    // Order inside the tactics tick: repairs, then the SPAA branch, then ridge / generic scoring.
    const updateStart = tactics.indexOf('def public wto_tactics_update');
    assert.ok(updateStart >= 0, 'wto_tactics_update missing');
    const update = tactics.slice(updateStart);
    const repairAt = update.indexOf('wto_sm_handle_disabled_and_repair(');
    const spaaAt = update.indexOf('wto_sm_handle_spaa(');
    const ridgeAt = update.indexOf('wto_sm_handle_ridge(');
    const chooseAt = update.indexOf('wto_bhv_choose(');
    assert.ok(repairAt >= 0 && spaaAt > repairAt, 'SPAA handling must follow the repair branch');
    assert.ok(ridgeAt > spaaAt && chooseAt > spaaAt, 'SPAA handling must precede ridge withdrawal and behavior scoring');
    assert.match(update, /WTO_BHV_WITHDRAW[\s\S]*WTO_BHV_DISPERSE[\s\S]*WTO_BHV_ADVANCE[\s\S]*WTO_BHV_HOLD/);
  });

  it('actively selects highest-pen APFSDS in wto_select_next_shell without blocking on !wantSoft', () => {
    const primaryWeapon = readScript('wto_ai_primary_weapon_common.das');
    const fnStart = primaryWeapon.indexOf('def private wto_select_next_shell');
    assert.ok(fnStart >= 0, 'wto_select_next_shell missing');
    const fnBody = primaryWeapon.slice(fnStart, primaryWeapon.indexOf('def private wto_take_primary_gun', fnStart));
    assert.doesNotMatch(fnBody, /if\s+!wantSoft\s*\r?\n\s*return\b/, 'wto_select_next_shell must not exit early on !wantSoft');
    assert.match(fnBody, /\bbestApfsds\b/);
    assert.match(fnBody, /\bapds_fs\b|\bisApfsds\b/);
    assert.match(fnBody, /spec\.isAutocannon\s*&&\s*!spec\.hasApfsds/);
  });
});

describe('daslang.exe compile check and negative engine-stub traps', () => {
  const hasDaslang = existsSync(daslangExe) && existsSync(simConfig);

  it('compile_check.das passes against tightened engine stubs', (t) => {
    if (!hasDaslang) return t.skip('daslang.exe or build/wto-ai-sim/wto_ai_config_common.das missing');
    const res = runDaslang(compileCheck);
    assert.equal(res.status, 0, `compile_check.das failed:\n${res.stdout}\n${res.stderr}`);
    assert.match(res.stdout, /WTO_COMPILE_CHECK\|OK\|weak_point\+split_sam\+runtime/);
  });

  it('trap A: calling foreach_primary_gun without %game.utils.utils_common fails to compile', (t) => {
    if (!hasDaslang) return t.skip('daslang.exe or build/wto-ai-sim/wto_ai_config_common.das missing');
    const res = runDaslangTrap(
      'trap_missing_utils_foreach',
      [
        'options indenting = 2',
        'require Weapon',
        '',
        '[export]',
        'def main',
        '  var holder : WeaponsHolder',
        '  foreach_primary_gun(holder) <| $(var weapon : Weapon?#)',
        '    pass',
        '',
      ].join('\n'),
    );
    assert.notEqual(res.status, 0, 'foreach_primary_gun must fail without require %game.utils.utils_common');
  });

  it('trap B: calling 3-arg weapon_calcShootTm without %game.utils.utils_common fails to compile', (t) => {
    if (!hasDaslang) return t.skip('daslang.exe or build/wto-ai-sim/wto_ai_config_common.das missing');
    const res = runDaslangTrap(
      'trap_missing_utils_shoottm',
      [
        'options indenting = 2',
        'require DagorMath',
        'require Weapon',
        '',
        '[export]',
        'def main',
        '  var w : Weapon',
        '  var inTm : float3x4',
        '  var outTm : float3x4',
        '  weapon_calcShootTm(w, inTm, outTm)',
        '',
      ].join('\n'),
    );
    assert.notEqual(res.status, 0, '3-arg weapon_calcShootTm must fail without require %game.utils.utils_common');
  });

  it('trap C: treating WTBulletSet.bullet[0] as PropsId or reading .shellPropsId fails to compile', (t) => {
    if (!hasDaslang) return t.skip('daslang.exe or build/wto-ai-sim/wto_ai_config_common.das missing');
    const derefRes = runDaslangTrap(
      'trap_bullet_deref_props',
      [
        'options indenting = 2',
        'require Weapon',
        'require PropsManager',
        '',
        '[export]',
        'def main',
        '  var bs : WTBulletSet',
        '  if length(bs.bullet) > 0 && bs.bullet[0] != null',
        '    let s : PropsId = *bs.bullet[0]',
        '    print("{s.valid}")',
        '',
      ].join('\n'),
    );
    assert.notEqual(derefRes.status, 0, 'dereferencing bs.bullet[0] as PropsId must fail to compile');

    const fieldRes = runDaslangTrap(
      'trap_bullet_shell_props_id',
      [
        'options indenting = 2',
        'require Weapon',
        'require PropsManager',
        '',
        '[export]',
        'def main',
        '  var bs : WTBulletSet',
        '  if length(bs.bullet) > 0 && bs.bullet[0] != null',
        '    let s = bs.bullet[0].shellPropsId',
        '    print("{s.valid}")',
        '',
      ].join('\n'),
    );
    assert.notEqual(fieldRes.status, 0, 'reading bs.bullet[0].shellPropsId must fail to compile');
  });
});
