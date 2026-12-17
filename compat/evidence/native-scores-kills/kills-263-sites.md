# local_mp_kills 2.63.0.13 适配证据

- 目标客户端：`E:\WarThunder\win64\aces.exe`（只读）
- 模块：`local_mp_kills`，站点 26/26 全部定位成功；其中新增 2.63.0.13 variant 的站点 16 个。
- 变体约束：每个站点在 2.63.0.13 上恰好一个 variant 命中；旧 2.61.0.37 variant 全部保留。

## 修复站点汇总

| 站点 | variant | RVA | 捕获值（十进制 / 十六进制） | 定位方法 |
|---|---|---|---|---|
| on_unit_dead_once | 2.63.0.13 | 0xf87740 | skip_kill=12488(0x30c8) | signature |
| ground_bailout | 2.63.0.13 | 0x48efde | bailout_dead=14548(0x38d4) | within in iground_on_dead |
| ground_offenders | 2.63.0.13 | 0x48f022 | unit_type=140(0x8c), offenders_count=6072(0x17b8), offenders=6056(0x17a8), offender_size=352(0x160), killer_uid=6720(0x1a40), killer=6632(0x19e8), killer_pid=6664(0x1a08) | within in iground_on_dead |
| stat_kills | 2.63.0.13 | 0x125ade0 | field=2536(0x9e8) | string_ref "kills" |
| stat_ground_kills | 2.63.0.13 | 0x125adf7 | field=2542(0x9ee) | string_ref "groundKills" |
| stat_human_kills | 2.63.0.13 | 0x125ae0e | field=2544(0x9f0) | string_ref "humanKills" |
| stat_naval_kills | 2.63.0.13 | 0x125ae25 | field=2546(0x9f2) | string_ref "navalKills" |
| stat_team_kills | 2.63.0.13 | 0x125ae3c | field=2538(0x9ea) | string_ref "teamKills" |
| stat_ai_kills | 2.63.0.13 | 0x125ae53 | field=2548(0x9f4) | string_ref "aiKills" |
| stat_ai_ground_kills | 2.63.0.13 | 0x125ae6a | field=2550(0x9f6) | string_ref "aiGroundKills" |
| stat_ai_naval_kills | 2.63.0.13 | 0x125ae81 | field=2552(0x9f8) | string_ref "aiNavalKills" |
| stat_assists | 2.63.0.13 | 0x125ae98 | field=2556(0x9fc) | string_ref "assists" |
| stat_deaths | 2.63.0.13 | 0x125aeaf | field=2540(0x9ec) | string_ref "deaths" |
| stat_capture_zone | 2.63.0.13 | 0x125aec6 | field=2558(0x9fe) | string_ref "captureZone" |
| stat_score | 2.63.0.13 | 0x125aef3 | fallback=728(0x2d8), score=2296(0x8f8) | string_ref "score" |
| stat_award_damage | 2.63.0.13 | 0x125af17 | field=2576(0xa10) | string_ref "awardDamage" |

## 依赖旧 variant 恢复的站点（无新增 variant）

| 站点 | 使用 variant | RVA | 捕获值（十进制 / 十六进制） |
|---|---|---|---|
| mplayer_add_score | 2.61.0.37 | 0x61bdc0 |  |
| mplayer_score | 2.61.0.37 | 0x61bdfd | score=2296(0x8f8) |
| mplayer_stat_sync | 2.61.0.37 | 0x61c0e8 | dirty=2592(0xa20), payload=2624(0xa40) |
| net_mark_dirty | 2.61.0.37 | 0x2f4fbf0 |  |
| unit_severe | 2.61.0.37 | 0xf87807 | severe_idx=1616(0x650), severe_uid=1704(0x6a8), severe_pid=1648(0x670) |
| ground_death_flags | 2.61.0.37 | 0x48e9f4 | already_dead=8565(0x2175), dead_silent=7305(0x1c89) |
| iground_award_assists | 2.61.0.37 | 0x4cfdf0 | choose_offender=1176(0x498) |
| offender_fields | 2.61.0.37 | 0x4d00e2 | unit_army=3976(0xf88), army=28(0x1c), uid=88(0x58), pid=32(0x20) |
| stat_air_severe | 2.61.0.37 | 0x13d8f6c | field=2582(0xa16) |
| stat_ship_severe | 2.61.0.37 | 0x13d8f98 | field=2584(0xa18) |

## 各修复站点的关键原字节与新 pattern

### on_unit_dead_once

- RVA：`0xf87740`；variant：`2.63.0.13`；方法：`signature`
- 捕获：`skip_kill`=12488 (`0x30c8`)
- 原字节（76 字节）：`41 57 41 56 41 55 41 54 56 57 55 53 48 81 ec 98 01 00 00 44 0f 29 84 24 80 01 00 00 0f 29 bc 24 70 01 00 00 0f 29 b4 24 60 01 00 00 80 b9 c8 30 00 00 00 0f 85 b8 03 00 00 48 89 ce 48 8d 54 24 38 e8 ea 69 fc ff 66 83 7c 24 38 ff`
- pattern：`41 57 41 56 41 55 41 54 56 57 55 53 48 81 ec 98 01 00 00 44 0f 29 84 24 80 01 00 00 0f 29 bc 24 70 01 00 00 0f 29 b4 24 60 01 00 00 80 b9 c8 30 00 00 00 0f 85 ?? ?? ?? ?? 48 89 ce 48 8d 54 24 38 e8 ?? ?? ?? ?? 66 83 7c 24 38 ff`

### ground_bailout

- RVA：`0x48efde`；variant：`2.63.0.13`；方法：`within`，in=`iground_on_dead`
- 捕获：`bailout_dead`=14548 (`0x38d4`)
- 原字节（26 字节）：`80 be d4 38 00 00 00 0f 85 32 03 00 00 48 8d 83 70 0c 00 00 48 85 db 48 8d 0d`
- pattern：`80 be ?? ?? ?? ?? 00 0f 85 ?? ?? ?? ?? 48 8d 83 ?? ?? ?? ?? 48 85 db 48 8d 0d`

### ground_offenders

- RVA：`0x48f022`；variant：`2.63.0.13`；方法：`within`，in=`iground_on_dead`
- 捕获：`unit_type`=140 (`0x8c`)，`offenders_count`=6072 (`0x17b8`)，`offenders`=6056 (`0x17a8`)，`offender_size`=352 (`0x160`)，`killer_uid`=6720 (`0x1a40`)，`killer`=6632 (`0x19e8`)，`killer_pid`=6664 (`0x1a08`)
- 原字节（82 字节）：`66 83 be 8c 00 00 00 05 48 89 bc 24 50 01 00 00 0f 85 0a 01 00 00 8b 8e b8 17 00 00 48 85 c9 0f 84 0c 01 00 00 48 8b 86 a8 17 00 00 48 69 c9 60 01 00 00 48 8b 96 40 1a 00 00 48 83 fa ff 41 0f 95 c3 44 0f b7 86 e8 19 00 00 44 0f b6 8e 08 1a 00 00`
- pattern：`66 83 be ?? ?? ?? ?? 05 48 89 bc 24 50 01 00 00 0f 85 ?? ?? ?? ?? 8b 8e ?? ?? ?? ?? 48 85 c9 0f 84 ?? ?? ?? ?? 48 8b 86 ?? ?? ?? ?? 48 69 c9 ?? ?? ?? ?? 48 8b 96 ?? ?? ?? ?? 48 83 fa ff 41 0f 95 c3 44 0f b7 86 ?? ?? ?? ?? 44 0f b6 8e ?? ?? ?? ??`

### stat_kills

- RVA：`0x125ade0`；variant：`2.63.0.13`；方法：`string_ref`，string=`kills`，lea_at=11
- 捕获：`field`=2536 (`0x9e8`)
- 原字节（18 字节）：`44 0f bf 86 e8 09 00 00 48 89 d9 48 8d 15 ac 0e 49 06`
- pattern：`44 0f bf 86 ?? ?? ?? ?? 48 89 d9 48 8d 15 ?? ?? ?? ??`

### stat_ground_kills

- RVA：`0x125adf7`；variant：`2.63.0.13`；方法：`string_ref`，string=`groundKills`，lea_at=11
- 捕获：`field`=2542 (`0x9ee`)
- 原字节（18 字节）：`44 0f bf 86 ee 09 00 00 48 89 d9 48 8d 15 59 10 49 06`
- pattern：`44 0f bf 86 ?? ?? ?? ?? 48 89 d9 48 8d 15 ?? ?? ?? ??`

### stat_human_kills

- RVA：`0x125ae0e`；variant：`2.63.0.13`；方法：`string_ref`，string=`humanKills`，lea_at=11
- 捕获：`field`=2544 (`0x9f0`)
- 原字节（18 字节）：`44 0f bf 86 f0 09 00 00 48 89 d9 48 8d 15 29 0f 49 06`
- pattern：`44 0f bf 86 ?? ?? ?? ?? 48 89 d9 48 8d 15 ?? ?? ?? ??`

### stat_naval_kills

- RVA：`0x125ae25`；variant：`2.63.0.13`；方法：`string_ref`，string=`navalKills`，lea_at=11
- 捕获：`field`=2546 (`0x9f2`)
- 原字节（18 字节）：`44 0f bf 86 f2 09 00 00 48 89 d9 48 8d 15 8a 0f 49 06`
- pattern：`44 0f bf 86 ?? ?? ?? ?? 48 89 d9 48 8d 15 ?? ?? ?? ??`

### stat_team_kills

- RVA：`0x125ae3c`；variant：`2.63.0.13`；方法：`string_ref`，string=`teamKills`，lea_at=11
- 捕获：`field`=2538 (`0x9ea`)
- 原字节（18 字节）：`44 0f bf 86 ea 09 00 00 48 89 d9 48 8d 15 50 0f 49 06`
- pattern：`44 0f bf 86 ?? ?? ?? ?? 48 89 d9 48 8d 15 ?? ?? ?? ??`

### stat_ai_kills

- RVA：`0x125ae53`；variant：`2.63.0.13`；方法：`string_ref`，string=`aiKills`，lea_at=11
- 捕获：`field`=2548 (`0x9f4`)
- 原字节（18 字节）：`44 0f bf 86 f4 09 00 00 48 89 d9 48 8d 15 d3 0f 49 06`
- pattern：`44 0f bf 86 ?? ?? ?? ?? 48 89 d9 48 8d 15 ?? ?? ?? ??`

### stat_ai_ground_kills

- RVA：`0x125ae6a`；variant：`2.63.0.13`；方法：`string_ref`，string=`aiGroundKills`，lea_at=11
- 捕获：`field`=2550 (`0x9f6`)
- 原字节（18 字节）：`44 0f bf 86 f6 09 00 00 48 89 d9 48 8d 15 2d 10 49 06`
- pattern：`44 0f bf 86 ?? ?? ?? ?? 48 89 d9 48 8d 15 ?? ?? ?? ??`

### stat_ai_naval_kills

- RVA：`0x125ae81`；variant：`2.63.0.13`；方法：`string_ref`，string=`aiNavalKills`，lea_at=11
- 捕获：`field`=2552 (`0x9f8`)
- 原字节（18 字节）：`44 0f bf 86 f8 09 00 00 48 89 d9 48 8d 15 70 0f 49 06`
- pattern：`44 0f bf 86 ?? ?? ?? ?? 48 89 d9 48 8d 15 ?? ?? ?? ??`

### stat_assists

- RVA：`0x125ae98`；variant：`2.63.0.13`；方法：`string_ref`，string=`assists`，lea_at=11
- 捕获：`field`=2556 (`0x9fc`)
- 原字节（18 字节）：`44 0f bf 86 fc 09 00 00 48 89 d9 48 8d 15 86 6e 47 06`
- pattern：`44 0f bf 86 ?? ?? ?? ?? 48 89 d9 48 8d 15 ?? ?? ?? ??`

### stat_deaths

- RVA：`0x125aeaf`；variant：`2.63.0.13`；方法：`string_ref`，string=`deaths`，lea_at=11
- 捕获：`field`=2540 (`0x9ec`)
- 原字节（18 字节）：`44 0f bf 86 ec 09 00 00 48 89 d9 48 8d 15 98 50 49 06`
- pattern：`44 0f bf 86 ?? ?? ?? ?? 48 89 d9 48 8d 15 ?? ?? ?? ??`

### stat_capture_zone

- RVA：`0x125aec6`；variant：`2.63.0.13`；方法：`string_ref`，string=`captureZone`，lea_at=11
- 捕获：`field`=2558 (`0x9fe`)
- 原字节（18 字节）：`44 0f bf 86 fe 09 00 00 48 89 d9 48 8d 15 2c d2 58 06`
- pattern：`44 0f bf 86 ?? ?? ?? ?? 48 89 d9 48 8d 15 ?? ?? ?? ??`

### stat_score

- RVA：`0x125aef3`；variant：`2.63.0.13`；方法：`string_ref`，string=`score`，lea_at=24
- 捕获：`fallback`=728 (`0x2d8`)，`score`=2296 (`0x8f8`)
- 原字节（31 字节）：`44 0f bf 86 d8 02 00 00 8b 86 f8 08 00 00 44 39 c0 44 0f 4f c0 48 89 d9 48 8d 15 fa 47 58 06`
- pattern：`44 0f bf 86 ?? ?? ?? ?? 8b 86 ?? ?? ?? ?? 44 39 c0 44 0f 4f c0 48 89 d9 48 8d 15 ?? ?? ?? ??`

### stat_award_damage

- RVA：`0x125af17`；variant：`2.63.0.13`；方法：`string_ref`，string=`awardDamage`，lea_at=10
- 捕获：`field`=2576 (`0xa10`)
- 原字节（17 字节）：`44 8b 86 10 0a 00 00 48 89 d9 48 8d 15 72 e8 5b 06`
- pattern：`44 8b 86 ?? ?? ?? ?? 48 89 d9 48 8d 15 ?? ?? ?? ??`

## 其余未改动站点（仍由旧 variant 命中）

| 站点 | variant | RVA | 捕获值 |
|---|---|---|---|
| mplayer_add_score | 2.61.0.37 | 0x61bdc0 |  |
| mplayer_score | 2.61.0.37 | 0x61bdfd | score=2296(0x8f8) |
| mplayer_stat_sync | 2.61.0.37 | 0x61c0e8 | dirty=2592(0xa20), payload=2624(0xa40) |
| net_mark_dirty | 2.61.0.37 | 0x2f4fbf0 |  |
| unit_severe | 2.61.0.37 | 0xf87807 | severe_idx=1616(0x650), severe_uid=1704(0x6a8), severe_pid=1648(0x670) |
| ground_death_flags | 2.61.0.37 | 0x48e9f4 | already_dead=8565(0x2175), dead_silent=7305(0x1c89) |
| iground_award_assists | 2.61.0.37 | 0x4cfdf0 | choose_offender=1176(0x498) |
| offender_fields | 2.61.0.37 | 0x4d00e2 | unit_army=3976(0xf88), army=28(0x1c), uid=88(0x58), pid=32(0x20) |
| stat_air_severe | 2.61.0.37 | 0x13d8f6c | field=2582(0xa16) |
| stat_ship_severe | 2.61.0.37 | 0x13d8f98 | field=2584(0xa18) |
