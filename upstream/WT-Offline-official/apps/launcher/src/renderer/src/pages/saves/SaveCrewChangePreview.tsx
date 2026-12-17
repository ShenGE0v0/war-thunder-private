import { useTranslation } from 'react-i18next';
import type { SaveCrewEdit, SaveCrewPreview } from '@shared/schemas/crew-saves.ts';

export interface PendingCrewChange {
  readonly edit: SaveCrewEdit;
  readonly preview: SaveCrewPreview;
}

interface Props {
  readonly pending: PendingCrewChange;
  readonly disabled: boolean;
  readonly busy: boolean;
  readonly onApply: () => void;
  readonly onCancel: () => void;
}

export function SaveCrewChangePreview({ pending, disabled, busy, onApply, onCancel }: Props) {
  const { t, i18n } = useTranslation();
  const { edit, preview } = pending;
  const language = i18n.language.toLowerCase().startsWith('zh') ? 'zh' : 'en';
  const format = new Intl.NumberFormat(i18n.language);
  const vehicle = preview.vehicle[language];
  const restored = preview.restoredVehicle[language];
  const levels = preview.levels.filter(({ type, before, after }) => (edit.action === 'level' && type === edit.type) || before !== after);

  return (
    <div className="maintenance-confirm" aria-live="polite">
      {edit.action === 'close' && <p>{t('saves.crews.confirmClose')}</p>}
      {edit.action === 'close' && vehicle && <p>{t('saves.crews.removeVehicle', { vehicle })}</p>}
      {edit.action === 'open' && <p>{restored ? t('saves.crews.confirmRestoreVehicle', { vehicle: restored }) : t('saves.crews.confirmOpen')}</p>}
      {edit.action === 'add' && <p>{t('saves.crews.confirmAdd')}</p>}
      {edit.action === 'level' && <p>{t('saves.crews.previewLevel', { target: format.format(edit.target) })}</p>}
      {levels.length > 0 && <ul>{levels.map(({ type, before, after }) => (
        <li key={type}>{t('saves.crews.levelChange', { type: t(`saves.crews.types.${type}`), before: format.format(before), after: format.format(after) })}</li>
      ))}</ul>}
      {preview.presets.length > 0 && (
        <>
          <p>{t('saves.crews.affectedPresets')}</p>
          <ul>{preview.presets.map(({ index, title, vehicle: assignment, empty }) => (
            <li key={index}>
              {title || t('saves.crews.preset', { number: index + 1 })}
              {assignment[language] && ` · ${assignment[language]}`}
              {empty && ` · ${t('saves.crews.emptyPreset')}`}
            </li>
          ))}</ul>
        </>
      )}
      {!preview.changed && <p>{t('saves.crews.noChange')}</p>}
      <div className="copy-list-actions">
        <button type="button" className="button" disabled={busy} onClick={onCancel}>{t('wizard.cancel')}</button>
        <button type="button" className="button button-primary" disabled={disabled || !preview.changed} onClick={onApply}>{t('saves.apply')}</button>
      </div>
    </div>
  );
}
