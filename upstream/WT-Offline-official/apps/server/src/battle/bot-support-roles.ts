/**
 * Ground vehicles that fight with an automatic cannon or carry missiles (IFVs, ATGM carriers), read
 * from the vehicles' own weapon files (dataset ground-sim-vehicles). The bot pool lets these join
 * battles below their window (`lineupWeights.supportMrankBelow`), as players bring them up.
 */
import type { CatalogueVehicle } from '../game-data/datasets/vehicle-catalogue.ts';
import type { GroundSimVehicles } from '../game-data/datasets/ground-sim-vehicles.ts';
import { vehicleTypeOfClass } from '../research/vehicle-types.ts';

export function selectSupportVehicles(
  vehicles: readonly CatalogueVehicle[],
  simVehicles: GroundSimVehicles,
  automaticMinShotsPerSec: number,
): ReadonlySet<string> {
  const out = new Set<string>();
  for (const vehicle of vehicles) {
    if (vehicleTypeOfClass(vehicle.unitClass) !== 'Tank' || vehicle.unitClass === 'exp_SPAA') continue;
    const sim = simVehicles[vehicle.name.toLowerCase()];
    if (sim === undefined) continue;
    const gun = sim.gun;
    const automatic = gun !== undefined && !gun.isRocketOnly
      && (gun.isBelt || (gun.isCannon && gun.shotFreq >= automaticMinShotsPerSec));
    if (automatic || sim.hasAtgm) out.add(vehicle.name);
  }
  return out;
}
