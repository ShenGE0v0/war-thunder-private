// The bot's focus (revision plan 4.1): one enemy of the threat table that the turret, the trigger
// and the hull all deal with, instead of each picking its own. The most dangerous entry wins (the
// threat table already discounts enemies not seen clearly or out of sight this tick, and doubles
// one that has just hit the bot). A focus in sight keeps its place against anyone less than
// turret.switchMargin more dangerous, so two attackers firing in turn do not swing the turret back
// and forth; a new focus also holds for turret.minDwellSec unless the challenger is urgent: it
// sees and aims at the bot within threat.pointBlankM, or it hit the bot within threat.hitMemorySec.
// A focus out of sight gives way at once.
options indenting = 2
options no_global_heap = true
module wto_ai_focus_common shared

require ecs
require math
require %appGame.wtoai.wto_ai_config_common
require %appGame.wtoai.wto_ai_math_common
require %appGame.wtoai.wto_ai_combat_types_common
require %appGame.wtoai.wto_ai_types_common
require %appGame.wtoai.wto_ai_threat_common

def private wto_focus_is_urgent(now : float; e : WtoThreatEntry const&; p : WtoPerceiveState const&) : bool
  if wto_threat_hit_recently(now, e.eid, p)
    return true
  return e.seesMe && e.aiming && e.dist <= WTO_AI_THREAT_CLOSE_RANGE_M

// Which threat entry to focus this tick; -1 when the table is empty.
[never_inline]
def private wto_focus_pick(now : float; slot : WtoBotSlot const&) : int
  assume tt = slot.threat
  assume f = slot.focus
  var cur = -1
  var best = -1
  for i in range(tt.count)
    if tt.entries[i].eid == f.eid
      cur = i
    if best < 0 || tt.entries[i].danger > tt.entries[best].danger
      best = i
  if cur < 0 || best == cur || !tt.entries[cur].seesMe
    return best
  let held = now - f.since < WTO_AI_TURRET_MIN_DWELL_SEC
  if held && !wto_focus_is_urgent(now, tt.entries[best], slot.perceive)
    return cur
  return tt.entries[best].danger > tt.entries[cur].danger * (1.0 + WTO_AI_TURRET_SWITCH_MARGIN) ? best : cur

// Per perception tick, right after wto_threat_update.
[never_inline]
def public wto_focus_update(now : float; var slot : WtoBotSlot&)
  assume f = slot.focus
  let pick = wto_focus_pick(now, slot)
  if pick < 0
    f = WtoFocusState()
    return
  assume e = slot.threat.entries[pick]
  if e.eid != f.eid
    f.since = now
    f.urgent = wto_focus_is_urgent(now, e, slot.perceive)
    if WTO_AI_DIAG_TELEMETRY
      print("WTO_AI|FOCUS|t={now}|eid={uint(slot.eid)}|target={uint(e.eid)}|dist={e.dist}|danger={e.danger}|urgent={f.urgent}\n")
  f.eid = e.eid
  f.pos = e.pos
  f.danger = e.danger
  f.visible = e.seesMe

// The focus's threat entry, or -1.
def public wto_focus_entry(slot : WtoBotSlot const&) : int
  if !slot.focus.eid
    return -1
  for i in range(slot.threat.count)
    if slot.threat.entries[i].eid == slot.focus.eid
      return i
  return -1
