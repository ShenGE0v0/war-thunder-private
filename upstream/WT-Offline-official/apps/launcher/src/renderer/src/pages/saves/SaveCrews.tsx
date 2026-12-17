import { useEffect, useState } from 'react';
import { useTranslation } from 'react-i18next';
import type { SaveCrewEdit, SaveCrewView } from '@shared/schemas/crew-saves.ts';
import { Row } from '../../components/Row.tsx';
import { ipcInvoke } from '../../ipc.ts';
import { SaveCrewChangePreview, type PendingCrewChange } from './SaveCrewChangePreview.tsx';
import { SaveCrewLevelEditor } from './SaveCrewLevelEditor.tsx';

interface Props {
  readonly copyId: string;
  readonly userId: string;
  readonly readOnly: boolean;
  readonly onError: (error: unknown) => void;
}

function useCrewPanel({ copyId, userId, readOnly, onError }: Props) {
  const [view, setView] = useState<SaveCrewView | null>(null);
  const [busy, setBusy] = useState(false);
  const [loadFailed, setLoadFailed] = useState(false);
  const [saved, setSaved] = useState(false);
  const [pending, setPending] = useState<PendingCrewChange | null>(null);
  const keys = { copyId, userId };
  const disabled = busy || readOnly;

  useEffect(() => {
    let mounted = true;
    ipcInvoke('saves:crews', { copyId, userId }).then((next) => {
      if (mounted) setView(next);
    }).catch((error: unknown) => {
      if (mounted) {
        setLoadFailed(true);
        onError(error);
      }
    });
    return () => { mounted = false; };
  }, [copyId, userId, onError]);

  function run(action: () => Promise<void>): void {
    setBusy(true);
    setSaved(false);
    setPending(null);
    action().catch(onError).finally(() => setBusy(false));
  }

  function preview(edit: SaveCrewEdit): void {
    const country = view?.selected;
    if (!country || disabled) return;
    run(async () => setPending({ edit, preview: await ipcInvoke('saves:previewCrew', { ...keys, country, edit }) }));
  }

  function apply(onApplied: () => void): void {
    const country = view?.selected;
    if (!pending || !country || disabled) return;
    run(async () => {
      setView(await ipcInvoke('saves:editCrew', { ...keys, country, edit: pending.edit, token: pending.preview.token }));
      setSaved(true);
      onApplied();
    });
  }
  return {
    view, busy, disabled, loadFailed, saved, pending, preview, apply,
    cancel: () => setPending(null),
    chooseCountry: (country: string) => run(async () => setView(await ipcInvoke('saves:crews', { ...keys, country }))),
  };
}

export function SaveCrews(props: Props) {
  const { t, i18n } = useTranslation();
  const { view, busy, disabled, loadFailed, saved, pending, chooseCountry, preview, apply, cancel } = useCrewPanel(props);
  const [editing, setEditing] = useState<number | null>(null);
  const language = i18n.language.toLowerCase().startsWith('zh') ? 'zh' : 'en';
  const format = new Intl.NumberFormat(i18n.language);

  if (!view) return <p className="lead">{t(loadFailed ? 'saves.crews.loadFailed' : 'saves.loading')}</p>;
  if (!view.selected) return <p className="lead">{t('saves.crews.noCountries')}</p>;
  const confirmation = pending && <SaveCrewChangePreview pending={pending} disabled={disabled} busy={busy} onApply={() => apply(() => setEditing(null))} onCancel={cancel} />;

  return (
    <>
      <Row label={t('saves.tree.country')}>
        <select className="select" aria-label={t('saves.tree.country')} value={view.selected} disabled={busy} onChange={(event) => {
          setEditing(null);
          chooseCountry(event.target.value);
        }}>
          {view.countries.map(({ id, name }) => <option value={id} key={id}>{name[language]}</option>)}
        </select>
      </Row>
      <Row label={t('saves.crews.slots', { open: view.activeCount, max: view.max })} hint={t('saves.crews.minimum', { count: view.min })}>
        <button type="button" className="button" disabled={disabled || !view.canAdd} onClick={() => preview({ action: 'add' })}>{t('saves.crews.add')}</button>
      </Row>
      {props.readOnly && <p className="small">{t('saves.readOnly')}</p>}
      {saved && <p className="small" role="status">{t('saves.crews.saved')}</p>}
      {pending?.edit.action === 'add' && confirmation}
      <div className="save-crews-list">
        {view.crews.map((crew, index) => (
          <div key={crew.id}>
            <Row label={t('saves.crews.group', { number: index + 1 })} hint={crew.vehicle[language] || t('saves.crews.noVehicle')}>
              <span>{t(crew.open ? 'saves.crews.opened' : 'saves.crews.closed')}</span>
              <span className="small">{crew.levels.map(({ type, level }) => `${t(`saves.crews.types.${type}`)} ${format.format(level)}`).join(' · ')}</span>
              <button type="button" className="button" disabled={disabled || !crew.canToggle} onClick={() => preview({ action: crew.open ? 'close' : 'open', crewId: crew.id })}>
                {t(crew.open ? 'saves.crews.close' : 'saves.crews.open')}
              </button>
              {crew.levels.length > 0 && <button type="button" className="button" disabled={disabled} aria-expanded={editing === crew.id} onClick={() => {
                setEditing(editing === crew.id ? null : crew.id);
                cancel();
              }}>{t('saves.crews.editLevel')}</button>}
            </Row>
            {editing === crew.id && <SaveCrewLevelEditor crewId={crew.id} levels={crew.levels} disabled={disabled} onPreview={preview} onChange={cancel} />}
            {pending?.edit.action !== 'add' && pending?.preview.crewId === crew.id && confirmation}
          </div>
        ))}
      </div>
    </>
  );
}
