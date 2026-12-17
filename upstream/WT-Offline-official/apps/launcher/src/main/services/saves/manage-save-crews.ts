import { AppError } from '@shared/errors.ts';
import type { SaveCrewEdit, SaveCrewPreview, SaveCrewView } from '@shared/schemas/crew-saves.ts';
import { offlineClientCacheFolders, requireSaveCopy, runSaveTask, saveLocation, writeSave } from './manage-saves.ts';
import { captureSave, restoreDirectory, saveBackup } from './save-archive.ts';

export async function getSaveCrews(copyId: string, userId: string, country: string | undefined): Promise<SaveCrewView> {
  const copy = await requireSaveCopy(copyId);
  return await runSaveTask({ operation: 'readCrews', ...saveLocation(copy), userId, country }) as SaveCrewView;
}

export async function previewSaveCrew(copyId: string, userId: string, country: string, edit: SaveCrewEdit): Promise<SaveCrewPreview> {
  const copy = await requireSaveCopy(copyId);
  return await runSaveTask({ operation: 'previewCrew', ...saveLocation(copy), userId, country, edit }) as SaveCrewPreview;
}

export async function changeSaveCrew(copyId: string, userId: string, country: string, edit: SaveCrewEdit, token: string): Promise<SaveCrewView> {
  return writeSave(async () => {
    const copy = await requireSaveCopy(copyId);
    const before = await captureSave(copy, userId);
    const cacheFolders = edit.action === 'close' ? await offlineClientCacheFolders(userId) : [];
    if (edit.action === 'close') await saveBackup(copy, userId, 'crew', before);
    try {
      return await runSaveTask({ operation: 'editCrew', ...saveLocation(copy), userId, country, edit, token, cacheFolders }) as SaveCrewView;
    } catch (error) {
      const refused = error instanceof AppError && ['save_not_found', 'save_crew_invalid', 'save_crew_slot_limit', 'save_crew_stale'].includes(error.code);
      if (!refused) await restoreDirectory(copy, userId, before);
      throw error;
    }
  });
}
