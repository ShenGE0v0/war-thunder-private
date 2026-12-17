import { useTranslation } from 'react-i18next';
import { Notice } from '../../components/Notice.tsx';
import { ProgressBar } from '../../components/ProgressBar.tsx';
import { formatBytes } from '../../format.ts';
import type { MapNavPackState } from '../../shell/useMapNavPack.ts';

export function MapNavPackSection({ state }: { readonly state: MapNavPackState }) {
  const { t } = useTranslation();
  const { active, busy, check, progress } = state;
  const latest = check?.latest;
  return (
    <section className="about-card">
      <div className="about-card-head">
        <h3 className="about-card-title">{t('about.mapNav.title')}</h3>
        <div className="about-card-actions">
          <button type="button" className="button" disabled={busy !== null} onClick={state.checkNow}>
            {t(busy === 'checking' ? 'about.pack.checking' : 'about.pack.checkButton')}
          </button>
          {active?.source === 'downloaded' && (
            <button type="button" className="button" disabled={busy !== null} onClick={state.deactivate}>
              {t('about.mapNav.deactivate')}
            </button>
          )}
        </div>
      </div>
      <p className="about-card-meta">
        <span className="about-card-label">{t('about.pack.current')}</span>
        {' · '}
        {active === undefined ? '…' : active === null ? t('about.mapNav.missing') : [
          t('about.mapNav.source.' + active.source), active.version,
          t('about.mapNav.mapCount', { count: active.mapCount }),
        ].filter(Boolean).join(' · ')}
      </p>
      <p className="small">{t('about.mapNav.hint')}</p>
      {busy === 'applying' && (
        <div role="status">
          <p className="small">
            {t(progress?.total && progress.received >= progress.total ? 'about.mapNav.installing' : 'about.mapNav.downloading')}
          </p>
          <ProgressBar value={progress?.received ?? 0} max={progress?.total ?? null} />
        </div>
      )}
      {state.failure && <Notice tone="error"><p>{t('about.pack.applyFailed.' + state.failure)}</p></Notice>}
      {busy !== 'checking' && check?.status === 'failed' && (
        <Notice tone="error"><p>{t('about.pack.checkFailed.' + (check.problem ?? 'contents'))}</p></Notice>
      )}
      {busy !== 'checking' && check?.status === 'up_to_date' && (
        <Notice tone="info"><p>{latest ? t('about.mapNav.upToDate', { version: latest.version }) : t('about.mapNav.noneReleased')}</p></Notice>
      )}
      {busy !== 'checking' && check?.status === 'needs_app_update' && latest && (
        <Notice tone="warning"><p>{t('about.pack.needsAppUpdate', { version: latest.version, app: latest.minAppVersion })}</p></Notice>
      )}
      {busy !== 'checking' && check?.status === 'available' && latest && (
        <Notice tone="info">
          <p>{t('about.mapNav.available', { version: latest.version, count: latest.mapCount, size: formatBytes(latest.size) })}</p>
          <p className="small">{t('about.mapNav.compatible', { versions: latest.gameVersions.join(', ') })}</p>
          {busy !== 'applying' && (
            <button type="button" className="button button-primary" disabled={busy !== null} onClick={() => state.apply(latest.version)}>
              {t('about.pack.apply', { version: latest.version })}
            </button>
          )}
        </Notice>
      )}
    </section>
  );
}
