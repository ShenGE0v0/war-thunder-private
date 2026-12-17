import { useEffect, useId, useState } from 'react';
import { createPortal } from 'react-dom';
import { useTranslation } from 'react-i18next';
import type { MapNavCheck } from '@shared/schemas/map-nav-pack.ts';
import { formatBytes } from '../format.ts';

type MapNavOffer = NonNullable<MapNavCheck['latest']>;

const SUPPRESS_KEY = 'wto:suppress-map-nav-launch-prompt';

export function isMapNavPromptSuppressed(): boolean {
  try {
    return window.localStorage.getItem(SUPPRESS_KEY) === '1';
  } catch {
    return false;
  }
}

function saveMapNavPromptSuppressed(suppressed: boolean): void {
  if (!suppressed) return;
  try {
    window.localStorage.setItem(SUPPRESS_KEY, '1');
  } catch {
    // Ignore storage quota or privacy restrictions.
  }
}

interface MapNavPromptModalProps {
  readonly latest: MapNavOffer | null;
  readonly onGoDownload: () => void;
  readonly onLaunchAnyway: () => void;
  readonly onClose: () => void;
}

/** Pre-launch prompt shown when no ground map navigation pack is installed. */
export function MapNavPromptModal({ latest, onGoDownload, onLaunchAnyway, onClose }: MapNavPromptModalProps) {
  const { t } = useTranslation();
  const titleId = useId();
  const [dontRemind, setDontRemind] = useState(false);

  useEffect(() => {
    const onKeyDown = (event: KeyboardEvent): void => {
      if (event.key === 'Escape') onClose();
    };
    window.addEventListener('keydown', onKeyDown);
    return () => window.removeEventListener('keydown', onKeyDown);
  }, [onClose]);

  const confirmAndRun = (action: () => void): void => {
    saveMapNavPromptSuppressed(dontRemind);
    action();
  };

  return createPortal(
    <div
      className="modal-backdrop"
      role="presentation"
      onClick={(event) => {
        if (event.target === event.currentTarget) onClose();
      }}
    >
      <div className="modal-dialog modal-dialog-compact" role="dialog" aria-modal="true" aria-labelledby={titleId}>
        <header className="modal-head">
          <h3 id={titleId} className="modal-title">{t('launch.mapNavPrompt.title')}</h3>
          <button type="button" className="modal-close" aria-label={t('window.close')} onClick={onClose}>×</button>
        </header>
        <div className="modal-body modal-body-stack">
          <p>{t('launch.mapNavPrompt.body')}</p>
          {latest && (
            <p className="small">
              {t('launch.mapNavPrompt.available', {
                version: latest.version,
                count: latest.mapCount,
                size: formatBytes(latest.size),
              })}
            </p>
          )}
          <label className="check">
            <input type="checkbox" checked={dontRemind} onChange={(event) => setDontRemind(event.target.checked)} />
            <span>{t('launch.mapNavPrompt.dontRemind')}</span>
          </label>
        </div>
        <footer className="modal-foot">
          <button type="button" className="button" onClick={() => confirmAndRun(onLaunchAnyway)}>
            {t('launch.mapNavPrompt.launchAnyway')}
          </button>
          <button type="button" className="button button-primary" onClick={() => confirmAndRun(onGoDownload)}>
            {t('launch.mapNavPrompt.goDownload')}
          </button>
        </footer>
      </div>
    </div>,
    document.body,
  );
}
