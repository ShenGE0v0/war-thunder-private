/**
 * The local server: emulates Gaijin's servers on this machine so the unmodified game logic
 * signs in, loads the profile and sends player actions as it would online.
 */
export { LOOPBACK, startServer, type ServerOptions, type RunningServer } from './server.ts';
export { AccountStore, type RegistrationResult } from './accounts/account-store.ts';
export { REGISTRATION_PATH } from './accounts/registration-service.ts';
export { HEALTH_PATH } from './transport/http-listener.ts';
export { editSaveResearch, readSaveResearch } from './saves/save-research.ts';
export { editSaveCrew, previewSaveCrewEdit, readSaveCrews, syncRestoredCrewPresets } from './saves/save-crews.ts';
export { editSaveAccount, editSaveCurrencies, listSaveSummaries, readSaveDetails } from './saves/save-editor.ts';
export { listSaveAvatars, readSaveAvatar } from './saves/save-avatars.ts';
export { importOfficialBackup, previewOfficialBackup } from './saves/import/official-backup.ts';
export { prepareTransferredProfile } from './saves/transferred-profile.ts';
export { loadGroundAiTuning, type GroundAiTuning } from './tuning/ground-ai-tuning.ts';
export { readLauncherTuning, writeLauncherTuning, type GroundAiTuningPatch, type LauncherTuningPatch } from './tuning/launcher-tuning.ts';
export { multiVehiclePackIds } from './store/store-pack-ids.ts';
// Ground AI simulator (scripts/build-sim-data.ts, apps/ai-lab): game data and the AI line-up pool.
export { GameFiles, type GamePackName } from './game-data/game-files.ts';
export type { Dataset, DatasetSource } from './game-data/datasets/dataset.ts';
export { vehicleCatalogue, type CatalogueVehicle } from './game-data/datasets/vehicle-catalogue.ts';
export {
  groundSimVehicles, type GroundSimVehicles, type SimGun, type SimShell, type SimVehicleData,
} from './game-data/datasets/ground-sim-vehicles.ts';
export { selectCustomBots, vehicleMrank, type BotPoolEntry, type BotPoolQuery, type TankLineupWeights } from './battle/battle-ranks.ts';
export { loadTuning, type Tuning } from './tuning/tuning.ts';
