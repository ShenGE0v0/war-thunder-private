import assert from 'node:assert/strict';
import { describe, it } from 'node:test';
import type { GroundAiLoadoutConfig } from '@wto/patcher';
import type { TankBotAmmoData } from '../game-data/datasets/tank-bot-ammo.ts';
import type { CatalogueVehicle } from '../game-data/datasets/vehicle-catalogue.ts';
import { selectBotTankLoadouts } from './bot-tank-loadouts.ts';

const defaultConfig: GroundAiLoadoutConfig = {
  lowReadyRackThreshold: 15,
  topUpAmmoCount: 22,
  primaryAmmoPct: 80,
  secondaryMinRounds: 3,
  penetrationCompareDistM: 500,
};

function makeVehicle(name: string, unitClass = 'exp_tank'): CatalogueVehicle {
  return { name, unitClass } as CatalogueVehicle;
}

describe('selectBotTankLoadouts APFSDS defaults', () => {
  it('loads 100% highest-pen APFSDS for high-tier MBTs without diluting with HE/HEAT', () => {
    const vehicles = [makeVehicle('us_m1a2_abrams')];
    const ammoData: TankBotAmmoData = {
      us_m1a2_abrams: {
        primary: {
          weaponName: '120mm_M256_user_cannon',
          maxBullets: 42,
          isBelt: false,
          shotsPerSec: 0.16,
          isCannon: true,
          readyRack: 18,
          shells: [
            { modName: '', bulletType: 'heat_fs_tank', speedMps: 1140, pen500Mm: 480, guided: false, requires: [] },
            { modName: 'NATO_APDS_FS', bulletType: 'apds_fs_long_tank', speedMps: 1650, pen500Mm: 591, guided: false, requires: [] },
            { modName: '120mm_M829A_APDS_FS', bulletType: 'apds_fs_long_l30_tank', speedMps: 1675, pen500Mm: 879, guided: false, requires: ['120mm_M829A_APDS_FS_ammo_pack'] },
            { modName: '120mm_DM_HEAT_FS', bulletType: 'heat_mp_vt_tank', speedMps: 1140, pen500Mm: 350, guided: false, requires: ['120mm_DM_HEAT_FS_ammo_pack'] },
            { modName: '120mm_M908_HE_OR', bulletType: 'he_or_tank', speedMps: 1140, pen500Mm: 300, guided: false, requires: ['120mm_M908_HE_OR_ammo_pack'] },
            { modName: '120mm_ATGM', bulletType: 'atgm_tandem_tank', speedMps: 370, pen500Mm: 950, guided: true, requires: ['120mm_ATGM_ammo_pack'] },
          ],
        },
      },
    };

    const out = selectBotTankLoadouts(vehicles, ammoData, defaultConfig, 1.5);
    const loadout = out.get('us_m1a2_abrams');
    assert.ok(loadout?.primary);
    assert.deepEqual(loadout.primary.bullets, [{ modName: '120mm_M829A_APDS_FS', count: 18 }]);
    assert.deepEqual(loadout.modifications, ['120mm_M829A_APDS_FS', '120mm_M829A_APDS_FS_ammo_pack']);
  });

  it('equips full APFSDS load in packs/belts for high-tier autocannons/IFVs', () => {
    const vehicles = [makeVehicle('ussr_2s38'), makeVehicle('germ_schutzenpanzer_puma'), makeVehicle('it_kf_41')];
    const ammoData: TankBotAmmoData = {
      ussr_2s38: {
        primary: {
          weaponName: '57mm_AU_220M_user_cannon',
          maxBullets: 148,
          isBelt: false,
          shotsPerSec: 2,
          isCannon: true,
          readyRack: 148,
          shells: [
            { modName: '', bulletType: 'apcbc_tank', speedMps: 1000, pen500Mm: 5, guided: false, requires: [] },
            { modName: '57mm_APFSDS', bulletType: 'apds_fs_long_tank', speedMps: 1500, pen500Mm: 274, guided: false, requires: ['57mm_APFSDS_ammo_pack'] },
            { modName: '57mm_HE_VT', bulletType: 'he_frag_radio_fuse', speedMps: 1000, pen500Mm: 0, guided: false, requires: ['57mm_HE_VT_ammo_pack'] },
          ],
        },
      },
      germ_schutzenpanzer_puma: {
        primary: {
          weaponName: '30mm_MK30_2_user_cannon',
          maxBullets: 400,
          isBelt: false,
          shotsPerSec: 3.33,
          isCannon: true,
          readyRack: 200,
          shells: [
            { modName: '', bulletType: 'apds_autocannon', speedMps: 1480, pen500Mm: 5, guided: false, ammoCount: 100, requires: [] },
            { modName: '30mm_173_APDS_FS', bulletType: 'apds_fs_long_tank', speedMps: 1405, pen500Mm: 157, guided: false, ammoCount: 100, requires: ['30mm_173_APDS_FS_ammo_pack'] },
          ],
        },
      },
      it_kf_41: {
        primary: {
          weaponName: '30mm_MK30_2_user_cannon',
          maxBullets: 348,
          isBelt: false,
          shotsPerSec: 3.33,
          isCannon: true,
          readyRack: 232,
          shells: [
            { modName: '30mm_173_APDS_FS', bulletType: 'apds_fs_long_tank', speedMps: 1405, pen500Mm: 157, guided: false, ammoCount: 100, requires: ['30mm_173_APDS_FS_ammo_pack'] },
          ],
        },
        secondaryMissile: {
          weaponName: '110mm_spike_lr_launcher',
          maxBullets: 4,
          isBelt: false,
          shotsPerSec: 0.5,
          isCannon: false,
          readyRack: 4,
          shells: [
            { modName: '110mm_spike_lr', bulletType: 'atgm_tandem_tank', speedMps: 200, pen500Mm: 700, guided: true, ammoCount: 2, requires: [] },
          ],
        },
      },
    };

    const out = selectBotTankLoadouts(vehicles, ammoData, defaultConfig, 1.5);
    assert.deepEqual(out.get('ussr_2s38')?.primary?.bullets, [{ modName: '57mm_APFSDS', count: 148 }]);
    assert.deepEqual(out.get('ussr_2s38')?.modifications, ['57mm_APFSDS', '57mm_APFSDS_ammo_pack']);
    assert.deepEqual(out.get('germ_schutzenpanzer_puma')?.primary?.bullets, [{ modName: '30mm_173_APDS_FS', count: 4 }]);
    assert.deepEqual(out.get('germ_schutzenpanzer_puma')?.modifications, ['30mm_173_APDS_FS', '30mm_173_APDS_FS_ammo_pack']);
    assert.deepEqual(out.get('it_kf_41')?.primary?.bullets, [{ modName: '30mm_173_APDS_FS', count: 3 }]);
    assert.deepEqual(out.get('it_kf_41')?.secondaryMissile?.bullets, [{ modName: '110mm_spike_lr', count: 2 }]);
  });

  it('respects maxToRespawn in packs for belt-capped autocannons and fills remainder with APDS', () => {
    const vehicles = [makeVehicle('ussr_bmp_2m')];
    const ammoData: TankBotAmmoData = {
      ussr_bmp_2m: {
        primary: {
          weaponName: '30mm_2A42_user_cannon',
          maxBullets: 500,
          isBelt: false,
          shotsPerSec: 9.16,
          isCannon: true,
          readyRack: 0,
          shells: [
            { modName: '', bulletType: 'ap_t', speedMps: 970, pen500Mm: 3, guided: false, ammoCount: 250, requires: [] },
            { modName: '30mm_2a42_APDS', bulletType: 'apds_autocannon', speedMps: 1120, pen500Mm: 4, guided: false, ammoCount: 250, maxToRespawn: 1, requires: ['30mm_2a42_APDS_ammo_pack'] },
            { modName: '30mm_2a42_APDS_FS', bulletType: 'apds_fs_long_tank', speedMps: 1260, pen500Mm: 132, guided: false, ammoCount: 250, maxToRespawn: 1, requires: ['30mm_2a42_APDS_FS_ammo_pack'] },
          ],
        },
      },
    };

    const out = selectBotTankLoadouts(vehicles, ammoData, defaultConfig, 1.5);
    const loadout = out.get('ussr_bmp_2m');
    assert.deepEqual(loadout?.primary?.bullets, [
      { modName: '30mm_2a42_APDS_FS', count: 1 },
      { modName: '30mm_2a42_APDS', count: 1 },
    ]);
    assert.deepEqual(loadout?.modifications, [
      '30mm_2a42_APDS',
      '30mm_2a42_APDS_FS',
      '30mm_2a42_APDS_FS_ammo_pack',
      '30mm_2a42_APDS_ammo_pack',
    ]);
  });

  it('keeps exp_SPAA untouched even when it has APFSDS', () => {
    const vehicles = [makeVehicle('it_otomatic', 'exp_SPAA')];
    const ammoData: TankBotAmmoData = {
      it_otomatic: {
        primary: {
          weaponName: '76mm_oto_user_cannon',
          maxBullets: 90,
          isBelt: false,
          shotsPerSec: 2,
          isCannon: true,
          readyRack: 29,
          shells: [
            { modName: '76mm_oto_APDSFS', bulletType: 'apds_fs_long_tank', speedMps: 1620, pen500Mm: 336, guided: false, maxToRespawn: 12, requires: [] },
          ],
        },
      },
    };

    const out = selectBotTankLoadouts(vehicles, ammoData, defaultConfig, 1.5);
    assert.equal(out.get('it_otomatic')?.primary, undefined);
  });

  it('keeps primary/secondary split for non-APFSDS mid/low-tier tanks', () => {
    const vehicles = [makeVehicle('germ_pzkpfw_iv_g')];
    const ammoData: TankBotAmmoData = {
      germ_pzkpfw_iv_g: {
        primary: {
          weaponName: '75mm_kwk40_user_cannon',
          maxBullets: 87,
          isBelt: false,
          shotsPerSec: 0.16,
          isCannon: true,
          readyRack: 20,
          shells: [
            { modName: '', bulletType: 'apcbc_tank', speedMps: 750, pen500Mm: 125, guided: false, requires: [] },
            { modName: '75mm_he', bulletType: 'he_frag_tank', speedMps: 550, pen500Mm: 10, guided: false, requires: [] },
          ],
        },
      },
    };

    const out = selectBotTankLoadouts(vehicles, ammoData, defaultConfig, 1.5);
    assert.deepEqual(out.get('germ_pzkpfw_iv_g')?.primary?.bullets, [
      { modName: '', count: 16 },
      { modName: '75mm_he', count: 4 },
    ]);
  });

  it('leaves non-APFSDS high-rate machine-gun autocannons on their stock load', () => {
    const vehicles = [makeVehicle('us_xm800t')];
    const ammoData: TankBotAmmoData = {
      us_xm800t: {
        primary: {
          weaponName: '20mm_rh202_user_cannon',
          maxBullets: 500,
          isBelt: false,
          shotsPerSec: 12.5,
          isCannon: false,
          readyRack: 0,
          shells: [
            { modName: '20mm_rh202_APDS', bulletType: 'apds_autocannon', speedMps: 1120, pen500Mm: 5, guided: false, ammoCount: 500, requires: ['20mm_rh202_APDS_ammo_pack'] },
          ],
        },
      },
    };

    const out = selectBotTankLoadouts(vehicles, ammoData, defaultConfig, 1.5);
    assert.equal(out.get('us_xm800t')?.primary, undefined);
  });

  it('loads APFSDS autocannons that report cannon=false as capped packs', () => {
    const vehicles = [makeVehicle('germ_test_ifv')];
    const ammoData: TankBotAmmoData = {
      germ_test_ifv: {
        primary: {
          weaponName: '25mm_test_autocannon',
          maxBullets: 500,
          isBelt: false,
          shotsPerSec: 9.33,
          isCannon: false,
          readyRack: 0,
          shells: [
            { modName: '', bulletType: 'apds_autocannon', speedMps: 1100, pen500Mm: 4, guided: false, ammoCount: 100, maxToRespawn: 5, requires: [] },
            { modName: '25mm_test_APFSDS', bulletType: 'apds_fs_long_tank', speedMps: 1400, pen500Mm: 130, guided: false, ammoCount: 100, maxToRespawn: 4, requires: ['25mm_test_APFSDS_pack'] },
          ],
        },
      },
    };

    const out = selectBotTankLoadouts(vehicles, ammoData, defaultConfig, 1.5);
    assert.deepEqual(out.get('germ_test_ifv')?.primary?.bullets, [
      { modName: '25mm_test_APFSDS', count: 4 },
      { modName: '', count: 1 },
    ]);
    assert.deepEqual(out.get('germ_test_ifv')?.modifications, ['25mm_test_APFSDS', '25mm_test_APFSDS_pack']);
  });
});
