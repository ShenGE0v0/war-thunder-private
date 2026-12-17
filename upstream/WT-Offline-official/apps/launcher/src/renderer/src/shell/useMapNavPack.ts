import { useCallback, useEffect, useRef, useState } from 'react';
import type { AppUpdateProgress } from '@shared/schemas/app-update.ts';
import type { ActiveMapNav, MapNavCheck } from '@shared/schemas/map-nav-pack.ts';
import { ipcInvoke, ipcOn } from '../ipc.ts';
import type { PackFailure } from './usePatchPack.ts';

export function useMapNavPack(checkOnStart: boolean, onError: (error: unknown) => void) {
  const [active, setActive] = useState<ActiveMapNav>();
  const [check, setCheck] = useState<MapNavCheck | null>(null);
  const [busy, setBusy] = useState<'checking' | 'applying' | 'deactivating' | null>(null);
  const [progress, setProgress] = useState<AppUpdateProgress | null>(null);
  const [failure, setFailure] = useState<PackFailure | null>(null);
  const startChecked = useRef(false);

  useEffect(() => {
    const refresh = (): void => { ipcInvoke('map-nav:active').then(setActive).catch(onError); };
    refresh();
    window.addEventListener('focus', refresh);
    const disposeCopies = ipcOn('event:copies-changed', refresh);
    const disposeProgress = ipcOn('event:map-nav-progress', setProgress);
    return () => {
      window.removeEventListener('focus', refresh);
      disposeCopies();
      disposeProgress();
    };
  }, [onError]);

  const checkNow = useCallback((): void => {
    setBusy('checking');
    setFailure(null);
    ipcInvoke('map-nav:check')
      .then((result) => {
        setCheck(result);
        setActive(result.active);
      })
      .catch(onError)
      .finally(() => setBusy(null));
  }, [onError]);

  useEffect(() => {
    if (!checkOnStart || startChecked.current) return;
    startChecked.current = true;
    checkNow();
  }, [checkOnStart, checkNow]);

  function apply(version: string): void {
    setBusy('applying');
    setProgress(null);
    setFailure(null);
    ipcInvoke('map-nav:apply', { version })
      .then((result) => {
        if (!result.ok) {
          setFailure(result.problem);
          return;
        }
        setActive(result.active);
        setCheck((previous) => previous ? { ...previous, status: 'up_to_date', active: result.active } : null);
      })
      .catch(onError)
      .finally(() => setBusy(null));
  }

  function deactivate(): void {
    setBusy('deactivating');
    setFailure(null);
    ipcInvoke('map-nav:deactivate')
      .then((result) => {
        setActive(result);
        setCheck(null);
      })
      .catch(onError)
      .finally(() => setBusy(null));
  }

  return { active, check, busy, progress, failure, checkNow, apply, deactivate };
}

export type MapNavPackState = ReturnType<typeof useMapNavPack>;
