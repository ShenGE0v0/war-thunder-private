/** Chinese display names for the trace codes (the codes themselves are in @wto/ground-sim). */

export const BEHAVIOR_ZH = ['推进', '交战推进', '短停', '回掩体', '换位', '守位', '疏散', '撤回', '维修'] as const;

export const BEHAVIOR_COLORS = ['#6c8ebf', '#e0884a', '#e5d34a', '#8fbf6c', '#b07cc6', '#5fb8b0', '#9a9a9a', '#c65f5f', '#7a5a3a'] as const;

export const STATE_ZH: Readonly<Record<number, string>> = {
  0: '行军', 1: '行进交战', 3: '短停', 4: '退入掩体', 5: '掩体装填', 7: '原地守位', 8: '换位',
  9: '失能', 10: '疏散', 11: '坡脊撤回', 12: '探出射击',
};

export const DUEL_ZH = ['无', '停车打', '退避/装填躲藏', '探出射击', '边打边进掩体', '主动压上', '听声绕侧寻敌', '听声架枪守候'] as const;

export const DUEL_COLORS = ['#2a2d30', '#e5d34a', '#8fbf6c', '#26c6da', '#42a5f5', '#ef5350', '#ab47bc', '#5fb8b0'] as const;

export const DENY_ZH = [
  '放行', '无目标', '炮未就绪', '命中概率不足', '远距窗口不足', '瞄准误差', '等待炮管稳定', '检查预算',
  '炮口有硬物', '弹道有硬物', '友军', '多炮检查', '射界外', '点射间歇',
] as const;

export const DENY_COLORS = [
  '#4caf50', '#333', '#666', '#e53935', '#8e24aa', '#fb8c00', '#fdd835', '#90a4ae',
  '#6d4c41', '#795548', '#03a9f4', '#9e9e9e', '#d81b60', '#26a69a',
] as const;

export const LOOK_ZH = ['—', '交战目标', '处置对象', '目标消失处', '记忆位置', '受击方向', '沿路线摆动', '警戒方向'] as const;

export const LOOK_COLORS = ['#333', '#e53935', '#fb8c00', '#fdd835', '#8e24aa', '#03a9f4', '#607d8b', '#7e57c2'] as const;

/** Entity ids in the trace are hex; 0x0 (0 in older lines) is none. */
export function noEid(id: string): boolean {
  return id === '0' || id === '0x0';
}

export const COMMAND_ZH = ['进圈占点', '绕侧', '控制来路', '盯点', '远程掩护', '防空'] as const;

export const URGENCY_ZH = ['低', '中', '高'] as const;

export const LANE_ZH = ['中路', '左翼', '右翼'] as const;

export const CLASS_ZH = ['中坦', '轻坦', '重坦', '歼击车', '防空'] as const;

export function zh(names: readonly string[] | Readonly<Record<number, string>>, code: number): string {
  const name = Array.isArray(names) ? names[code] : (names as Readonly<Record<number, string>>)[code];
  return name ?? String(code);
}
