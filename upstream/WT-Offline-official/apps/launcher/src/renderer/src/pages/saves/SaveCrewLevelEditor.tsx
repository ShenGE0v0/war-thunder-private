import { useState, type FormEvent } from 'react';
import { useTranslation } from 'react-i18next';
import type { SaveCrewEdit, SaveCrewView } from '@shared/schemas/crew-saves.ts';
import { Row } from '../../components/Row.tsx';

type Level = SaveCrewView['crews'][number]['levels'][number];

interface Props {
  readonly crewId: number;
  readonly levels: readonly Level[];
  readonly disabled: boolean;
  readonly onPreview: (edit: SaveCrewEdit) => void;
  readonly onChange: () => void;
}

export function SaveCrewLevelEditor({ crewId, levels, disabled, onPreview, onChange }: Props) {
  const { t } = useTranslation();
  const [type, setType] = useState(levels[0]?.type);
  const [target, setTarget] = useState<string | null>(null);
  const range = levels.find((level) => level.type === type);
  if (!range) return null;

  function submit(event: FormEvent<HTMLFormElement>): void {
    event.preventDefault();
    const value = Number(target);
    if (!disabled && range && target?.trim() && Number.isFinite(value)) {
      onPreview({ action: 'level', crewId, type: range.type, target: value });
    }
  }

  return (
    <form onSubmit={submit}>
      <Row label={t('saves.crews.target')} hint={t('saves.crews.levelRange', { min: range.min, max: range.max })}>
        <select className="select" aria-label={t('saves.crews.type')} value={range.type} disabled={disabled} onChange={(event) => {
          setType(levels.find(({ type: value }) => value === event.target.value)?.type);
          setTarget(null);
          onChange();
        }}>
          {levels.map(({ type: value }) => <option key={value} value={value}>{t(`saves.crews.types.${value}`)}</option>)}
        </select>
        <input className="input" type="number" aria-label={t('saves.crews.target')} disabled={disabled} required step="any"
          min={range.min} max={range.max} value={target ?? String(range.level)} onChange={(event) => { setTarget(event.target.value); onChange(); }} />
        <button type="submit" className="button" disabled={disabled || target === null || !target.trim() || Number(target) === range.level}>
          {t('saves.crews.preview')}
        </button>
      </Row>
    </form>
  );
}
