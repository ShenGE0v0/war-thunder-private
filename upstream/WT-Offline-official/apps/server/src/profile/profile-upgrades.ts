/**
 * The save format's upgrade steps (saves/save-upgrades.ts), in version order. A later change
 * to what saves hold adds a new step; released steps are not removed.
 */
import { ensureBlock } from '@wto/blk';
import { SaveUpgrades } from '../saves/save-upgrades.ts';
import { CLOSED_CREWS } from './profile-crews.ts';
import { applyStartingContent, type StartingContent } from './starting-content.ts';

export function profileUpgrades(content: StartingContent): SaveUpgrades {
  // Applying the starting content is idempotent, so each step brings the save up to the
  // starting content of this release.
  const addStartingContent = (profile: Parameters<typeof applyStartingContent>[0]): void => applyStartingContent(profile, content);
  return new SaveUpgrades([
    // 1 -> 2: reserve vehicles of every branch, completed difficulty-gating tutorials.
    addStartingContent,
    // 2 -> 3: rank I open in every branch.
    addStartingContent,
    // 3 -> 4: archive closed crew slots separately from active crews.
    (profile) => { ensureBlock(profile, CLOSED_CREWS); },
  ]);
}
