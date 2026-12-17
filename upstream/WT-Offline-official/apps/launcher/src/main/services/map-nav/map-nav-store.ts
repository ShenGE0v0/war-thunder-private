import { readFileSync, readdirSync } from 'node:fs';
import { mkdir, rename, rm } from 'node:fs/promises';
import { dirname, join } from 'node:path';
import { app } from 'electron';
import { compareAppVersions } from '@wto/patcher';
import {
  MAP_NAV_FORMAT, MapNavManifestSchema, MapNavVersionSchema, type ActiveMapNav, type MapNavManifest,
} from '@shared/schemas/map-nav-pack.ts';
import { writeJsonAtomic } from '../../util/atomic-json.ts';
import { bundledResourcePaths } from '../resources/resource-paths.ts';

interface MapNavPack {
  readonly folder: string;
  readonly info: NonNullable<ActiveMapNav>;
}

export function mapNavStoreFolder(): string {
  return join(app.getPath('userData'), 'map-nav');
}

function activeFile(): string {
  return join(mapNavStoreFolder(), 'active.json');
}

export function needsMapNavLauncherUpdate(manifest: MapNavManifest): boolean {
  return manifest.format !== MAP_NAV_FORMAT || compareAppVersions(app.getVersion(), manifest.minAppVersion) < 0;
}

function readManifest(folder: string): MapNavManifest | null {
  try {
    return MapNavManifestSchema.parse(JSON.parse(readFileSync(join(dirname(folder), 'manifest.json'), 'utf8')));
  } catch (error) {
    if ((error as NodeJS.ErrnoException).code !== 'ENOENT') console.warn('[map-nav] could not read the pack manifest:', error);
    return null;
  }
}

function foundPack(folder: string, source: NonNullable<ActiveMapNav>['source']): MapNavPack | null {
  let maps: string[];
  try {
    maps = readdirSync(folder, { withFileTypes: true })
      .filter((file) => (file.isFile() || file.isSymbolicLink()) && file.name.endsWith('.wtonav'))
      .map((file) => file.name);
  } catch (error) {
    if (!['ENOENT', 'ENOTDIR'].includes((error as NodeJS.ErrnoException).code ?? '')) {
      console.warn('[map-nav] could not read the maps folder:', error);
    }
    return null;
  }
  if (maps.length === 0) return null;
  const manifest = readManifest(folder);
  if (manifest && needsMapNavLauncherUpdate(manifest)) return null;
  return {
    folder,
    info: { source, version: manifest?.version ?? null, gameVersions: manifest?.gameVersions ?? [], mapCount: maps.length },
  };
}

function downloadedPack(): MapNavPack | null {
  try {
    const active = JSON.parse(readFileSync(activeFile(), 'utf8')) as { version?: unknown };
    const version = MapNavVersionSchema.parse(active.version);
    const pack = foundPack(join(mapNavStoreFolder(), version, 'maps'), 'downloaded');
    return pack?.info.version === version ? pack : null;
  } catch (error) {
    if ((error as NodeJS.ErrnoException).code !== 'ENOENT') console.warn('[map-nav] the active pack is unusable:', error);
    return null;
  }
}

export function selectedMapNavPack(dataPath: string | null): MapNavPack | null {
  return downloadedPack() ??
    (dataPath ? foundPack(join(dataPath, 'map-nav', 'maps'), 'local') : null) ??
    foundPack(bundledResourcePaths().bundledMapNavFolder, 'bundled');
}

/** Commit a verified map directory, then switch the pointer used by new launches. */
export async function activateMapNavPack(version: string, stagedFolder?: string): Promise<void> {
  const store = mapNavStoreFolder();
  if (stagedFolder !== undefined) {
    await mkdir(store, { recursive: true });
    await rename(stagedFolder, join(store, version));
  }
  await writeJsonAtomic(activeFile(), { version });
}

export async function deactivateMapNavPack(): Promise<void> {
  await rm(activeFile(), { force: true });
}
