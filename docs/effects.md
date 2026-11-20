# 效果唯一维护表

修改本表后运行 `python _tools/data/build_effects_json.py`；只核对运行 `python _tools/data/build_effects_json.py --check`（不写文件）。运行时只读取生成的配置，本表不直接进入游戏。

效果ID为系列ID加下划线和等级（如 `w_surprise_1`），角色见系列表。保持已有ID；停用推荐改启用为 `false`，保留旧存档识别。删除等级行会移除其后续候选资格，但有前置引用时构建拒绝；不要删除已有存档使用的ID。等级允许空缺但不自动重编号。系列已无效果时同时删除系列行。

等级状态为完整覆盖，参数不是逐级增量。名称、说明、稀有度、参数和启用均只改效果表；系列名、角色、前置、标签、权重与章节改系列表；`min_chapter`只管剧情模式的章节，战斗模式按层级取`min_layer`，未填时由章节换算为第一个内容不早于该章的层（第3章起为第二层，第4章起为第四层）。稀有度修改会自动重算阶段与候选池；启用仍是独立开关。`扩展`为JSON对象，通常留空对象；可覆盖短说明、阶段、章节、危机门槛（`min_crisis`，0—5，本局等级未达到时该级不进入任何候选、升级或授予）和候选池。新增机制或新参数仍需游戏代码支持，不能只填表。

系列表扩展保存kind、max_direct_drop_level、tags、base_weight等实际配置；requires是系列ID到最低等级的映射；excludes列出本局互斥系列。max_direct_drop_level是不持有低等级时可直接刷出的最高等级：碎骨在剧情模式入队晚，除稀有度4外的等级都可直出，稀有度4仍须逐级。battle_max_direct_drop_level只在战斗模式取代它（未填沿用max_direct_drop_level）：战斗模式碎骨开局就在，按W与弑君者的口径收紧，稀有度3及以上逐级，核心骨斩只能从I开始，攻击、防御直出到III，疾走、伏击、迷彩、瞬爆、刺阵、转进、广域仍保留低稀有度直出；W的候选不满足前置或逐级时不刷出，由对应低级效果代替（缺小丑盒子时代替为惊喜I）。元数据保留概率表、角色名称、参数白名单等全局配置；_schema.note记录当前维护表的生成来源。JSON单元格不能含裸竖线；文字中的竖线写`&#124;`。

## 全局元数据

```json
{"_schema":{"note":"由 _tools/data/build_effects_json.py 生成；名称、描述、稀有度和参数只改 docs/effects.md，禁止手改本文件。","stage_index":{"chapter1":1,"chapter2":2,"trio_joined":3,"trio_mid":4,"late":5,"final":6},"level_fields":["level","rarity","display","description","short_description","min_stage","pool_enabled","allowed_pool_types","stats","min_chapter","min_crisis"],"series_fields":["series_id","character","name","kind","max_direct_drop_level","tags","base_weight","allowed_pool_types","levels","min_chapter","requires","excludes"],"stat_keys":["ambush_dismount_stealth_seconds","ambush_negate_damage","ambush_stealth_seconds","attached_damage_scale","blade_attack_penalty","blade_range_bonus","blast_break_levels","blast_center_stealth_seconds","blast_damage","blast_defense_ignore","blast_hits","blast_radius_scale","bleed_harvest_cooldown","bleed_melee_bonus","bleed_seconds","bleed_tick_damage","box_blocks_gun","box_limit","box_recharge_penalty","break_clears_platform_cd","break_levels","break_platform_reset_interval","break_slow_multiplier","break_slow_seconds","break_spell_burst","buff_melee_spell","buff_roll_recharge_penalty","burn_kill_field_seconds","capacity","chain_grenade_on_break_death","challenger_crit_chance","challenger_damage","charge_damage_per_stack","charge_max_stacks","charge_speed_scale","crit_blast_radius_scale","crit_break_stun","crit_chance_bonus","crit_chance_vs_break","crit_damage_bonus","crit_hit_break_up","crit_kill_dodge_scale","crit_kill_heal","crit_kills","crit_magic_penetration","crit_stab_knockback","crit_stab_stun_seconds","damage","damage_flat","damage_scale","decoy_damageable","decoy_hit_interval","decoy_hp_bonus","decoy_limit","decoy_radius","decoy_seconds","defense","deflect_level","detonation_delay","dismount_dodge_seconds","dismount_recharge_bonus","dismount_recharge_seconds","dismount_suppression_seconds","dodge_cd_discount","dodge_crit_chance","dodge_crit_damage","dodge_stun_seconds","double_drop_chance","drop_chance_bonus","dud_bayonet_push","dud_drop_chance","elevated_bullet_ignores_obstacles","elevated_defense_penalty","elevated_dodge_chance","elevated_fire_bonus","elevated_magic_resistance_penalty","elevated_recharge_penalty","enemy_move_bonus","execution_chain","execution_chain_scale","execution_crit_penalty","execution_crit_penalty_seconds","execution_threshold","explosion_cap","explosion_heal","explosion_kills","explosive_target_bias","field_attack_speed_scale","field_seconds","fixation_fire_bonus","fixation_hits","fixation_other_damage_scale","fixation_transfer","fuse_bullet_radius","fuse_hits_required","fuse_time_reduction","grenade_bayonet_crit_chance","grenade_bayonet_crit_damage","grenade_bounce","grenade_break_up","grenade_damage_bonus","grenade_radius_penalty","grenade_recharge_penalty","handoff","high_ground_delay","high_ground_radius","hook_range","hunt_ground_auto_collect","hunt_ground_pull","hunt_ground_radius","hunt_ground_seconds","intercept_bonus_seconds","intercept_cooldown","intercept_damage_bonus","intercept_windup_delay","jackpot_elite_chance","jackpot_elite_drop_count","jackpot_pool_size","kill_extend_seconds","kill_speed_bonus","kill_speed_seconds","landing_attack_scale","landing_knockback","last_stand_seconds","lift_seconds","low_hp_dodge_scale","low_hp_protection_scale","magic_ignore","magic_resistance","magic_shred_per_second","magic_shred_seconds","melee_attack_penalty","mercenary_hp_cap","mercenary_hp_per_ingot","mercenary_speed_cap","mercenary_speed_per_ingot","move_speed_bonus","multi_hit_threshold","nested_chance","nested_double_chance","pickup_radius_bonus","pickup_share_forms","pickup_share_radius","pickup_share_scale","pilfer_radius","platform_cd","prey_chain","prey_enrage","prey_on_roll","prey_stealth_seconds","rally_extra_members","rally_hp_bonus","rally_speed_bonus","random_projectiles","recharge","recycle_radius","redeploy_fire_bonus","redeploy_fire_seconds","redeploy_grenade_radius_scale","redeploy_grenade_refund","relay_kingslayer","relay_protection_seconds","relay_recharge_scale","relay_skull","repair_kills","repair_shield","rescue_duration_scale","roll_distance_scale","roll_knockback","roll_speed_scale","rooftop_platform_cd","rooftop_stealth_cooldown","rooftop_stealth_radius","scavenge_radius_bonus","scavenge_seconds","self_break_up","shield_max","shield_on_crit_kill","shrapnel_count","slow_multiplier","sneak_shot_chance","sneak_shot_damage","sneak_shot_radius","spell_damage","spell_grenade","spell_melee","squad_stealth_seconds","stab_damage_bonus","stab_kill_cd","stab_kill_charge","stab_radius_bonus","stealth_crit_chance","stealth_crit_damage","stealth_damage","stealth_extend_seconds","stealth_fire_rate_scale","stealth_seconds","stun_end_chance","stun_refresh_radius","stun_seconds","substitute_chance","substitute_lethal","substitute_share","support_allies","support_center_stun_seconds","support_proc_chance","suppress_enrage_seconds","suppression_blocks_gun","swap_cooldown","taunt_radius","taunt_seconds","temporary_shield_seconds","thorns_damage","thorns_spell","unscathed_crit_chance","unscathed_damage","unscathed_dual_scale","unscathed_seconds","unscathed_shield_trigger","weaken_freezes_break","weaken_seconds","withdrawal_grenade_refund","withdrawal_grenade_window","withdrawal_interval"],"notes":"同系列只保留最高等级。Lv4须请求携带资格，无投放上限。三角色共池；UI以 character_names + label_separator 组成『角色·效果』。"},"characters":["w","kingslayer","skull","misha"],"character_names":{"w":"W","kingslayer":"弑君者","skull":"碎骨","misha":"米莎"},"label_separator":"·","rarity_rates":{"chapter1":{"1":85,"2":15,"3":0,"4":0},"chapter2":{"1":65,"2":33,"3":2,"4":0},"trio_joined":{"1":45,"2":50,"3":5,"4":0},"trio_mid":{"1":30,"2":62,"3":8,"4":0},"late":{"1":18,"2":72,"3":10,"4":0},"final":{"1":10,"2":72,"3":18,"4":0}},"rarity_rates_design_reference":{"chapter1":{"1":75,"2":25,"3":0,"4":0},"chapter2":{"1":55,"2":35,"3":10,"4":0},"trio_joined":{"1":35,"2":45,"3":20,"4":0},"trio_mid":{"1":20,"2":45,"3":35,"4":0},"late":{"1":10,"2":35,"3":45,"4":10},"final":{"1":5,"2":25,"3":50,"4":20}}}
```

## 系列表

| 系列ID | 角色 | 系列名称 | 前置JSON | 扩展JSON |
|---|---|---|---|---|
| w_attack | w | 攻击 | {} | {"kind":"numeric","max_direct_drop_level":3,"tags":["纯数值","攻击"],"base_weight":1.0} |
| w_defense | w | 防御 | {} | {"kind":"numeric","max_direct_drop_level":3,"tags":["纯数值","防御"],"base_weight":1.0} |
| w_magic_resistance | w | 法抗 | {} | {"kind":"numeric","max_direct_drop_level":1,"tags":["纯数值","防御"],"base_weight":1.0} |
| w_capacity | w | 扩容 | {"w_surprise":1} | {"kind":"numeric","max_direct_drop_level":1,"tags":["纯数值","资源"],"base_weight":1.0} |
| w_recharge | w | 充能 | {"w_surprise":1} | {"kind":"numeric","max_direct_drop_level":1,"tags":["纯数值","资源"],"base_weight":1.0} |
| w_shield | w | 厚盾 | {} | {"kind":"numeric","max_direct_drop_level":1,"tags":["纯数值","护盾"],"base_weight":1.0} |
| w_surprise | w | 惊喜 | {} | {"kind":"core","max_direct_drop_level":1,"tags":["机制","爆炸","召唤"],"base_weight":1.0} |
| w_shock | w | 震荡 | {"w_surprise":1} | {"kind":"mechanic","max_direct_drop_level":2,"tags":["机制","晕眩","爆炸"],"base_weight":1.0} |
| w_support_alpha | w | 支援阿尔法 | {"w_surprise":1} | {"kind":"single","max_direct_drop_level":1,"tags":["机制","隐匿"],"base_weight":1.0} |
| w_support_beta | w | 支援贝塔 | {"w_surprise":1} | {"kind":"single","max_direct_drop_level":1,"tags":["机制","隐匿"],"base_weight":1.0} |
| w_expert | w | 专家 | {} | {"kind":"mechanic","max_direct_drop_level":1,"tags":["机制","爆炸","防御"],"base_weight":1.0} |
| w_sneak_shot | w | 奇袭 | {} | {"kind":"mechanic","max_direct_drop_level":1,"tags":["机制","隐匿","爆炸"],"base_weight":1.0} |
| w_bounty | w | 赏金 | {"w_surprise":1} | {"kind":"mechanic","max_direct_drop_level":1,"tags":["机制","经济","资源"],"base_weight":1.0} |
| w_jackpot | w | 大奖 | {"w_surprise":1} | {"kind":"single","max_direct_drop_level":1,"tags":["机制","资源"],"base_weight":1.0} |
| w_decoy | w | 诱饵 | {"w_surprise":1} | {"kind":"mechanic","max_direct_drop_level":1,"tags":["机制","控制","召唤"],"base_weight":1.0} |
| w_recycle | w | 回收 | {"w_surprise":1} | {"excludes":["w_shapeshift"],"kind":"single","max_direct_drop_level":1,"tags":["机制","召唤","资源"],"base_weight":1.0} |
| w_aftermath | w | 余波 | {"w_surprise":1} | {"kind":"mechanic","max_direct_drop_level":1,"tags":["机制","控制","爆炸"],"base_weight":1.0} |
| w_lightfoot | w | 轻装 | {"w_surprise":1} | {"kind":"single","max_direct_drop_level":1,"tags":["机制","位移"],"base_weight":1.0} |
| w_fuse | w | 引信 | {"w_surprise":1} | {"kind":"mechanic","max_direct_drop_level":1,"tags":["机制","爆炸","召唤"],"base_weight":1.0} |
| w_smoke | w | 烟尘 | {"w_surprise":1} | {"kind":"single","max_direct_drop_level":1,"tags":["机制","隐匿","爆炸"],"base_weight":1.0} |
| w_arts_infusion | w | 技艺灌注 | {"w_surprise":1} | {"kind":"mechanic","max_direct_drop_level":1,"tags":["机制","攻击"],"base_weight":1.0} |
| w_relay | w | 接力 | {"w_surprise":1} | {"kind":"mechanic","max_direct_drop_level":1,"tags":["机制","爆炸","召唤"],"base_weight":1.0} |
| w_compatriots | w | 同胞 | {} | {"min_chapter":4,"min_layer":3,"kind":"mechanic","max_direct_drop_level":1,"tags":["机制","召唤"],"base_weight":1.0} |
| w_rooftop | w | 揭瓦 | {"w_surprise":1} | {"kind":"mechanic","max_direct_drop_level":1,"tags":["机制","高台","隐匿"],"base_weight":1.0} |
| w_handoff | w | 交接 | {"w_rooftop":1} | {"kind":"single","max_direct_drop_level":1,"tags":["机制","高台","位移"],"base_weight":1.0} |
| w_mercenary | w | 佣兵 | {"w_compatriots":1} | {"min_chapter":4,"min_layer":3,"kind":"single","max_direct_drop_level":1,"tags":["机制","召唤","经济"],"base_weight":1.0} |
| w_white_fuse | w | 白色引线 | {"w_surprise":1} | {"kind":"single","max_direct_drop_level":1,"tags":["机制","爆炸"],"base_weight":1.0} |
| ks_attack | kingslayer | 攻击 | {} | {"kind":"numeric","max_direct_drop_level":3,"tags":["纯数值","攻击"],"base_weight":1.0} |
| ks_defense | kingslayer | 防御 | {} | {"kind":"numeric","max_direct_drop_level":3,"tags":["纯数值","防御"],"base_weight":1.0} |
| ks_magic_resistance | kingslayer | 法抗 | {} | {"kind":"numeric","max_direct_drop_level":1,"tags":["纯数值","防御"],"base_weight":1.0} |
| ks_capacity | kingslayer | 扩容 | {} | {"kind":"numeric","max_direct_drop_level":1,"tags":["纯数值","资源"],"base_weight":1.0} |
| ks_recharge | kingslayer | 充能 | {} | {"kind":"numeric","max_direct_drop_level":1,"tags":["纯数值","资源"],"base_weight":1.0} |
| ks_shield | kingslayer | 厚盾 | {} | {"kind":"numeric","max_direct_drop_level":1,"tags":["纯数值","护盾"],"base_weight":1.0} |
| ks_wolf_fang | kingslayer | 狼牙 | {} | {"kind":"core","max_direct_drop_level":1,"tags":["机制","破防","暴击"],"base_weight":1.0} |
| ks_raid | kingslayer | 绕袭 | {} | {"kind":"mechanic","max_direct_drop_level":1,"tags":["机制","翻滚","暴击"],"base_weight":1.0} |
| ks_exploit_alpha | kingslayer | 乘危阿尔法 | {} | {"kind":"single","max_direct_drop_level":1,"tags":["机制","晕眩","控制"],"base_weight":1.0} |
| ks_exploit_beta | kingslayer | 乘危贝塔 | {} | {"kind":"single","max_direct_drop_level":1,"tags":["机制","破防","晕眩"],"base_weight":1.0} |
| ks_assassin | kingslayer | 暗杀 | {} | {"kind":"mechanic","max_direct_drop_level":1,"tags":["机制","隐匿","暴击"],"base_weight":1.0} |
| ks_blood_shield | kingslayer | 血盾 | {} | {"kind":"single","max_direct_drop_level":1,"tags":["机制","护盾","暴击"],"base_weight":1.0} |
| ks_counter | kingslayer | 防反 | {} | {"kind":"mechanic","max_direct_drop_level":2,"tags":["机制","防御","控制"],"base_weight":1.0} |
| ks_hunt | kingslayer | 追猎 | {} | {"kind":"mechanic","max_direct_drop_level":1,"tags":["机制","隐匿","翻滚"],"base_weight":1.0} |
| ks_last_stand | kingslayer | 孤注 | {} | {"kind":"mechanic","max_direct_drop_level":1,"tags":["机制","翻滚","防御"],"base_weight":1.0} |
| ks_grace | kingslayer | 擦弹 | {} | {"kind":"single","max_direct_drop_level":1,"tags":["机制","翻滚","位移"],"base_weight":1.0} |
| ks_sheath | kingslayer | 收刀 | {} | {"kind":"single","max_direct_drop_level":1,"tags":["机制","位移"],"base_weight":1.0} |
| ks_provoke | kingslayer | 挑衅 | {} | {"kind":"single","max_direct_drop_level":1,"tags":["机制","控制","防御"],"base_weight":1.0} |
| ks_momentum | kingslayer | 余势 | {} | {"kind":"single","max_direct_drop_level":1,"tags":["机制","翻滚","暴击"],"base_weight":1.0} |
| ks_tread | kingslayer | 踏敌 | {} | {"kind":"single","max_direct_drop_level":1,"tags":["机制","翻滚","控制"],"base_weight":1.0} |
| ks_blood_blade | kingslayer | 血刃 | {} | {"kind":"mechanic","max_direct_drop_level":1,"tags":["机制","攻击"],"base_weight":1.0} |
| ks_intercept | kingslayer | 截击 | {} | {"kind":"mechanic","max_direct_drop_level":1,"tags":["机制","翻滚","控制"],"base_weight":1.0} |
| ks_laceration | kingslayer | 裂伤 | {} | {"kind":"mechanic","max_direct_drop_level":1,"tags":["机制","攻击"],"base_weight":1.0} |
| ks_usurp | kingslayer | 夺冕 | {} | {"min_chapter":4,"min_layer":3,"kind":"mechanic","max_direct_drop_level":1,"tags":["机制","召唤"],"base_weight":1.0} |
| ks_insight | kingslayer | 看破 | {} | {"kind":"mechanic","max_direct_drop_level":1,"tags":["纯数值","暴击"],"base_weight":1.0} |
| ks_overcrit | kingslayer | 超会心 | {} | {"kind":"mechanic","max_direct_drop_level":1,"tags":["纯数值","暴击"],"base_weight":1.0} |
| ks_raiders | kingslayer | 奇兵 | {"ks_usurp":1} | {"min_chapter":4,"min_layer":3,"kind":"mechanic","max_direct_drop_level":1,"tags":["机制","召唤","隐匿"],"base_weight":1.0} |
| ks_bloodthirst | kingslayer | 噬血 | {} | {"kind":"mechanic","max_direct_drop_level":1,"tags":["机制","暴击","治疗"],"base_weight":1.0} |
| ks_quickstep | kingslayer | 闪身 | {} | {"kind":"mechanic","max_direct_drop_level":1,"tags":["机制","翻滚","位移"],"base_weight":1.0} |
| ks_challenger | kingslayer | 挑战者 | {} | {"kind":"single","max_direct_drop_level":1,"tags":["机制","攻击","暴击"],"base_weight":1.0} |
|ks_unscathed|kingslayer|无伤|{}|{"kind":"mechanic","max_direct_drop_level":1,"tags":["机制","暴击","护盾","攻击"],"base_weight":1}|
|ks_charge|kingslayer|蓄力|{}|{"kind":"mechanic","max_direct_drop_level":1,"tags":["机制","攻击"],"base_weight":1}|
| sk_attack | skull | 攻击 | {} | {"kind":"numeric","max_direct_drop_level":4,"battle_max_direct_drop_level":3,"tags":["纯数值","攻击"],"base_weight":1.0} |
| sk_defense | skull | 防御 | {} | {"kind":"numeric","max_direct_drop_level":5,"battle_max_direct_drop_level":3,"tags":["纯数值","防御"],"base_weight":1.0} |
| sk_magic_resistance | skull | 法抗 | {} | {"kind":"numeric","max_direct_drop_level":2,"battle_max_direct_drop_level":1,"tags":["纯数值","防御"],"base_weight":1.0} |
| sk_capacity | skull | 扩容 | {} | {"kind":"numeric","max_direct_drop_level":2,"battle_max_direct_drop_level":1,"tags":["纯数值","资源"],"base_weight":1.0} |
| sk_recharge | skull | 充能 | {} | {"kind":"numeric","max_direct_drop_level":2,"battle_max_direct_drop_level":1,"tags":["纯数值","资源"],"base_weight":1.0} |
| sk_shield | skull | 厚盾 | {} | {"kind":"numeric","max_direct_drop_level":2,"battle_max_direct_drop_level":1,"tags":["纯数值","护盾"],"base_weight":1.0} |
| sk_bone_slash | skull | 骨斩 | {} | {"kind":"core","max_direct_drop_level":3,"battle_max_direct_drop_level":1,"tags":["机制","破防","爆炸"],"base_weight":1.0} |
| sk_ambush | skull | 伏击 | {} | {"kind":"mechanic","max_direct_drop_level":2,"tags":["机制","高台","隐匿"],"base_weight":1.0} |
| sk_camouflage | skull | 迷彩 | {} | {"kind":"mechanic","max_direct_drop_level":2,"tags":["机制","高台","防御"],"base_weight":1.0} |
| sk_withdrawal | skull | 撤收 | {} | {"kind":"mechanic","max_direct_drop_level":2,"battle_max_direct_drop_level":1,"tags":["机制","高台","位移"],"base_weight":1.0} |
| sk_mobility_alpha | skull | 机动阿尔法 | {} | {"kind":"mechanic","max_direct_drop_level":1,"tags":["机制","高台","位移"],"base_weight":1.0} |
| sk_mobility_beta | skull | 机动贝塔 | {} | {"kind":"single","max_direct_drop_level":1,"tags":["机制","高台","位移"],"base_weight":1.0} |
| sk_mobility_gamma | skull | 机动伽马 | {} | {"kind":"single","max_direct_drop_level":1,"tags":["机制","破防","位移"],"base_weight":1.0} |
| sk_wide | skull | 广域 | {} | {"kind":"mechanic","max_direct_drop_level":3,"battle_max_direct_drop_level":2,"tags":["机制","经济","资源"],"base_weight":1.0} |
| sk_hunting_ground | skull | 猎场 | {} | {"kind":"mechanic","max_direct_drop_level":2,"battle_max_direct_drop_level":1,"tags":["机制","资源","控制"],"base_weight":1.0} |
| sk_high_ground | skull | 制高 | {} | {"kind":"mechanic","max_direct_drop_level":2,"battle_max_direct_drop_level":1,"tags":["机制","高台","控制"],"base_weight":1.0} |
| sk_scavenge | skull | 搜刮 | {} | {"kind":"single","max_direct_drop_level":1,"tags":["机制","经济","资源"],"base_weight":1.0} |
| misha_bone | misha | 骨肉 | {} | {"kind":"core","max_direct_drop_level":1,"tags":["机制"],"base_weight":1.0} |
| sk_landing | skull | 落地 | {} | {"kind":"single","max_direct_drop_level":1,"tags":["机制","高台","控制"],"base_weight":1.0} |
| sk_ricochet | skull | 抛物 | {} | {"kind":"single","max_direct_drop_level":1,"tags":["机制","爆炸","高台"],"base_weight":1.0} |
| sk_pilfer | skull | 顺手牵羊 | {} | {"kind":"single","max_direct_drop_level":1,"tags":["机制","高台","经济"],"base_weight":1.0} |
| sk_bayonet | skull | 刺阵 | {} | {"kind":"mechanic","max_direct_drop_level":3,"battle_max_direct_drop_level":2,"tags":["机制","攻击"],"base_weight":1.0} |
| sk_burning_blade | skull | 灼刃 | {} | {"kind":"mechanic","max_direct_drop_level":2,"battle_max_direct_drop_level":1,"tags":["机制","攻击"],"base_weight":1.0} |
| sk_molten_grenade | skull | 熔弹 | {} | {"kind":"mechanic","max_direct_drop_level":2,"battle_max_direct_drop_level":1,"tags":["机制","攻击"],"base_weight":1.0} |
| sk_mount_gun | skull | 架枪 | {} | {"kind":"mechanic","max_direct_drop_level":1,"tags":["机制","攻击"],"base_weight":1.0} |
| sk_supply | skull | 军需 | {} | {"kind":"mechanic","max_direct_drop_level":2,"battle_max_direct_drop_level":1,"tags":["机制","攻击"],"base_weight":1.0} |
| sk_redeployment | skull | 转进 | {} | {"kind":"mechanic","max_direct_drop_level":3,"battle_max_direct_drop_level":2,"tags":["机制","高台","爆炸"],"base_weight":1.0} |
| sk_reunion | skull | 余烬行军 | {} | {"min_chapter":4,"min_layer":3,"kind":"mechanic","max_direct_drop_level":2,"battle_max_direct_drop_level":1,"tags":["机制","召唤"],"base_weight":1.0} |
| sk_field_repair | skull | 经验修补 | {} | {"kind":"mechanic","max_direct_drop_level":2,"battle_max_direct_drop_level":1,"tags":["机制","斩击","爆炸","护盾"],"base_weight":1.0} |
| sk_flashburst | skull | 瞬爆 | {} | {"kind":"mechanic","max_direct_drop_level":2,"tags":["机制","暴击","爆炸"],"base_weight":1.0} |
| sk_heavy_shell | skull | 重炮 | {"sk_flashburst":1} | {"kind":"single","max_direct_drop_level":1,"tags":["机制","暴击","爆炸"],"base_weight":1.0} |
| sk_heavy_blade | skull | 重刃 | {"sk_flashburst":1} | {"kind":"single","max_direct_drop_level":1,"tags":["机制","暴击","控制"],"base_weight":1.0} |
| sk_vantage | skull | 优势枪位 | {} | {"kind":"single","max_direct_drop_level":1,"tags":["机制","高台","攻击"],"base_weight":1.0} |
| sk_rally | skull | 感召 | {} | {"min_chapter":4,"min_layer":3,"kind":"mechanic","max_direct_drop_level":1,"tags":["机制","召唤"],"base_weight":1.0} |
| sk_long_blade | kingslayer | 长刃 | {} | {"kind":"mechanic","max_direct_drop_level":1,"tags":["机制","攻击"],"base_weight":1.0} |

| w_substitute | w | 替身 | {"w_surprise":1} | {"kind":"mechanic","max_direct_drop_level":1,"tags":["机制"],"base_weight":1.0} |
| w_shapeshift | w | 换形 | {"w_surprise":1} | {"kind":"single","max_direct_drop_level":1,"tags":["机制"],"base_weight":1.0,"excludes":["w_recycle"]} |
| w_shrapnel | w | 破片 | {"w_surprise":1} | {"kind":"mechanic","max_direct_drop_level":1,"tags":["机制"],"base_weight":1.0} |
| w_shelter | w | 荫蔽 | {"w_surprise":1} | {"kind":"single","max_direct_drop_level":1,"tags":["机制"],"base_weight":1.0} |
| w_demon_arts | w | 魔族技艺 | {} | {"kind":"mechanic","max_direct_drop_level":1,"tags":["机制","爆炸","治疗"],"base_weight":1.0} |
| w_magnetic_bomb | w | 磁吸炸弹 | {"w_surprise":1} | {"kind":"single","max_direct_drop_level":1,"tags":["机制","爆炸","召唤"],"base_weight":1.0} |
| w_fixation | w | 偏执 | {} | {"kind":"mechanic","max_direct_drop_level":1,"tags":["机制","攻击","攻速","标记"],"base_weight":1.0} |
| w_nested_box | w | 套娃 | {"w_surprise":1} | {"kind":"mechanic","max_direct_drop_level":1,"tags":["机制","爆炸","召唤"],"base_weight":1.0} |
| w_thermobaric | w | 温压 | {"w_surprise":1} | {"kind":"mechanic","max_direct_drop_level":1,"tags":["机制","爆炸","控制"],"base_weight":1.0} |
| w_minds_eye | w | 心眼 | {} | {"kind":"mechanic","max_direct_drop_level":1,"tags":["机制","爆炸","穿甲"],"base_weight":1.0} |
| w_wacky_gun | w | 妙妙枪 | {} | {"kind":"single","max_direct_drop_level":1,"tags":["机制"],"base_weight":1.0} |
| w_sprint | w | 疾走 | {} | {"kind":"numeric","max_direct_drop_level":3,"tags":["纯数值","位移"],"base_weight":1.0} |
| ks_sprint | kingslayer | 疾走 | {} | {"kind":"numeric","max_direct_drop_level":3,"tags":["纯数值","位移"],"base_weight":1.0} |
| sk_sprint | skull | 疾走 | {} | {"kind":"numeric","max_direct_drop_level":3,"tags":["纯数值","位移"],"base_weight":1.0} |
| ks_thorns | kingslayer | 荆棘 | {} | {"kind":"mechanic","max_direct_drop_level":1,"tags":["机制"],"base_weight":1.0} |

## 效果表

| 系列ID | 等级 | 名称 | 稀有度 | 说明 | 实际参数JSON | 启用 | 扩展JSON |
|---|---|---|---|---|---|---|---|
| w_attack | 1 | 攻击I | 1 | 伤害+0.5 | {"damage":0.5} | true | {} |
| w_attack | 2 | 攻击II | 2 | 伤害+1 | {"damage":1.0} | true | {} |
| w_attack | 3 | 攻击III | 3 | 伤害+1.5 | {"damage":1.5} | true | {} |
| w_attack | 4 | 攻击IV | 3 | 伤害+2 | {"damage":2.0} | true | {} |
| w_attack | 5 | 攻击V | 4 | 伤害+3 | {"damage":3.0} | true | {} |
| w_defense | 1 | 防御I | 1 | 防御+0.5 | {"defense":0.5} | true | {} |
| w_defense | 2 | 防御II | 1 | 防御+1 | {"defense":1.0} | true | {} |
| w_defense | 3 | 防御III | 2 | 防御+1.5 | {"defense":1.5} | true | {} |
| w_defense | 4 | 防御IV | 3 | 防御+2 | {"defense":2.0} | true | {} |
| w_defense | 5 | 防御V | 3 | 防御+3 | {"defense":3.0} | true | {} |
| w_magic_resistance | 1 | 法抗I | 2 | 法术抗性+0.5 | {"magic_resistance":0.5} | true | {} |
| w_magic_resistance | 2 | 法抗II | 3 | 法术抗性+1.5 | {"magic_resistance":1.5} | true | {} |
| w_magic_resistance | 3 | 法抗III | 4 | 法术抗性+2.5 | {"magic_resistance":2.5} | true | {} |
| w_capacity | 1 | 扩容I | 1 | 技能储存+1 | {"capacity":1} | true | {} |
| w_capacity | 2 | 扩容II | 3 | 技能储存+2 | {"capacity":2} | true | {} |
| w_recharge | 1 | 充能I | 1 | 技能冷却-1秒 | {"recharge":1.0} | true | {} |
| w_recharge | 2 | 充能II | 2 | 技能冷却-3秒 | {"recharge":3.0} | true | {} |
| w_shield | 1 | 厚盾I | 1 | 护盾上限+1 | {"shield_max":1} | true | {} |
| w_shield | 2 | 厚盾II | 3 | 护盾上限+2 | {"shield_max":2} | true | {} |
| w_surprise | 1 | 惊喜I | 2 | 获得技能「小丑盒子」 | {"blast_radius_scale":0.6} | true | {} |
| w_surprise | 2 | 惊喜II | 2 | 扩大小丑盒子爆炸范围，伤害+1，充能时间+1秒 | {"blast_radius_scale":1.0,"blast_damage":1.0,"box_recharge_penalty":1.0} | true | {} |
| w_surprise | 3 | 惊喜III | 3 | 爆炸半径为基础值的117%，破防等级+1；中心敌人获得2秒隐匿 | {"blast_radius_scale":1.17,"blast_damage":1.0,"blast_break_levels":1.0,"box_recharge_penalty":1.0,"blast_center_stealth_seconds":2.0} | true | {} |
| w_surprise | 4 | 惊喜IV | 4 | 小丑盒子伤害再+1，连续造成3次伤害；盒子存在时W无法发射子弹 | {"blast_radius_scale":1.3,"blast_damage":2.0,"blast_break_levels":1.0,"blast_hits":3.0,"box_recharge_penalty":1.0,"blast_center_stealth_seconds":2.0,"box_blocks_gun":1.0} | true | {} |
| w_shock | 1 | 震荡I | 1 | W的爆炸使敌人晕眩0.5秒 | {"stun_seconds":0.5} | true | {} |
| w_shock | 2 | 震荡II | 2 | W的爆炸使敌人晕眩1.5秒 | {"stun_seconds":1.5} | true | {} |
| w_shock | 3 | 震荡III | 3 | W的爆炸使敌人晕眩3秒 | {"stun_seconds":3.0} | true | {"min_crisis":2} |
| w_support_alpha | 1 | 支援阿尔法 | 3 | 爆炸范围内W和弑君者获得5秒隐匿，但中心队友晕眩0.5秒 | {"stealth_seconds":5.0,"support_center_stun_seconds":0.5} | true | {"min_crisis":3} |
| w_support_beta | 1 | 支援贝塔 | 3 | 爆炸范围内W和碎骨获得5秒隐匿，但中心队友晕眩0.5秒 | {"stealth_seconds":5.0,"support_center_stun_seconds":0.5} | true | {"min_crisis":3} |
| w_expert | 1 | 专家I | 1 | 受到的爆炸伤害最高为1，但敌人的爆炸攻击更容易锁定W | {"explosion_cap":1.0,"explosive_target_bias":1.0} | true | {} |
| w_expert | 2 | 专家II | 2 | W受到的爆炸伤害最高为0.5 | {"explosion_cap":0.5,"explosive_target_bias":1.0} | true | {} |
| w_expert | 3 | 专家III | 4 | W免疫爆炸伤害 | {"explosion_cap":0.0,"explosive_target_bias":1.0} | true | {} |
| w_sneak_shot | 1 | 奇袭I | 2 | 隐匿期间攻击速度降低，但子弹命中时有较低概率产生爆炸 | {"sneak_shot_chance":0.15,"sneak_shot_radius":40.0,"sneak_shot_damage":1.0,"stealth_fire_rate_scale":0.85} | true | {} |
| w_sneak_shot | 2 | 奇袭II | 3 | 提高奇袭的爆炸概率 | {"sneak_shot_chance":0.3,"sneak_shot_radius":40.0,"sneak_shot_damage":1.0,"stealth_fire_rate_scale":0.85} | true | {} |
| w_bounty | 1 | 赏金I | 2 | W的爆炸击杀敌人时，极小幅提高道具掉落概率 | {"drop_chance_bonus":0.15} | true | {} |
| w_bounty | 2 | 赏金II | 3 | 提高道具掉落概率 | {"drop_chance_bonus":0.3} | true | {} |
| w_bounty | 3 | 赏金III | 4 | 进一步提高爆炸击杀的掉落概率，并有概率掉落双份道具 | {"drop_chance_bonus":0.3,"double_drop_chance":0.35} | true | {} |
| w_jackpot | 1 | 大奖 | 3 | 小丑盒子爆炸后，随机掉落一件道具或生成一名本层精英敌人 | {"jackpot_pool_size":6.0,"jackpot_elite_chance":0.5,"jackpot_elite_drop_count":2.0} | true | {} |
| w_decoy | 1 | 诱饵I | 2 | 小丑盒子吸引112像素内最多5名敌人，可能被敌人拆除 | {"decoy_radius":112.0,"decoy_limit":5,"decoy_seconds":3.0,"decoy_damageable":1.0,"decoy_hit_interval":0.75} | true | {} |
| w_decoy | 2 | 诱饵II | 3 | 小丑盒子吸引240像素内最多12名敌人，盒子生命+0.5，但敌人能更快地拆除盒子 | {"decoy_radius":240.0,"decoy_limit":12,"decoy_hp_bonus":0.5,"decoy_seconds":3.0,"decoy_damageable":1.0,"decoy_hit_interval":0.375} | true | {} |
| w_recycle | 1 | 回收 | 2 | 回收未触发的小丑盒子，返还技能储存 | {"recycle_radius":200.0} | true | {"min_crisis":4} |
| w_aftermath | 1 | 余波I | 1 | 爆炸结束后留下短暂冲击区域，使经过的敌人减速 | {"field_seconds":3.0,"slow_multiplier":0.6} | true | {"min_crisis":3} |
| w_aftermath | 2 | 余波II | 2 | 冲击区域内敌人的攻击速度降低 | {"field_seconds":3.0,"slow_multiplier":0.6,"field_attack_speed_scale":0.75} | true | {} |
| w_lightfoot | 1 | 轻装 | 1 | 技能储存未满时，移动速度小幅提高 | {"move_speed_bonus":0.12} | true | {} |
| w_fuse | 1 | 引信I | 1 | 子弹命中小丑盒子5次可提前引爆 | {"fuse_bullet_radius":10.0,"fuse_hits_required":5.0} | true | {} |
| w_fuse | 2 | 引信II | 2 | 提前引爆所需的命中次数降为2次 | {"fuse_bullet_radius":10.0,"fuse_hits_required":2.0} | true | {} |
| w_smoke | 1 | 烟尘 | 2 | 一次爆炸命中多个敌人时，W获得短暂隐匿 | {"multi_hit_threshold":2.0,"stealth_seconds":3.0} | true | {"min_crisis":5} |
| w_arts_infusion | 1 | 技艺灌注I | 2 | 小丑盒子爆炸改为法术伤害，但引爆时间增加1秒 | {"spell_damage":1.0,"detonation_delay":1.0} | true | {} |
| w_arts_infusion | 2 | 技艺灌注II | 3 | 命中后每秒降低目标0.5法抗，持续5秒 | {"spell_damage":1.0,"detonation_delay":1.0,"magic_shred_per_second":0.5,"magic_shred_seconds":5.0} | true | {} |
| w_arts_infusion | 3 | 技艺灌注III | 4 | 5秒后消耗目标全部破防，按破防层数造成法术伤害 | {"spell_damage":1.0,"detonation_delay":1.0,"magic_shred_per_second":0.5,"magic_shred_seconds":5.0,"break_spell_burst":1.0} | true | {} |
| w_relay | 1 | 接力I | 2 | 主控弑君者可定向近战引爆盒子，并获得1秒无敌。 | {"relay_kingslayer":1.0,"relay_protection_seconds":1.0} | true | {} |
| w_relay | 2 | 接力II | 3 | 主控碎骨刺刀也可引爆盒子；引爆者当前技能剩余充能时间减半。 | {"relay_kingslayer":1.0,"relay_skull":1.0,"relay_protection_seconds":1.0,"relay_recharge_scale":0.5} | true | {"min_crisis":4} |
| w_compatriots | 1 | 同胞I | 2 | 支援时有33%概率召来3名刀兵 | {"support_proc_chance":0.33} | true | {"min_chapter":4} |
| w_compatriots | 2 | 同胞II | 3 | 支援额外召来大剑士1名与弩手1名 | {"support_proc_chance":0.33} | true | {"min_chapter":4} |
| w_compatriots | 3 | 同胞III | 4 | 支援再额外召来术士1名 | {"support_proc_chance":0.33} | true | {"min_chapter":4} |
| w_rooftop | 1 | 揭瓦I | 1 | 可登上高台并远程投放小丑盒子，上下台冷却8秒。 | {"rooftop_platform_cd":8.0} | true | {} |
| w_rooftop | 2 | 揭瓦II | 2 | 站在高台上时有25%概率闪避敌人的攻击。 | {"rooftop_platform_cd":8.0,"elevated_dodge_chance":0.25} | true | {"min_crisis":4} |
| w_rooftop | 3 | 揭瓦III | 3 | 两名队友都在附近时，台上W获得隐匿。 | {"rooftop_platform_cd":8.0,"elevated_dodge_chance":0.25,"rooftop_stealth_radius":96.0,"rooftop_stealth_cooldown":5.0} | true | {"min_crisis":5} |
| w_handoff | 1 | 交接 | 2 | 主控W可与碎骨交换高台位置，消耗W的上下台冷却。 | {"handoff":1.0} | true | {} |
| w_mercenary | 1 | 佣兵 | 2 | 持有源石锭越多，我方萨卡兹援军越强，最多生命+10、移速+25%。 | {"mercenary_hp_per_ingot":0.1,"mercenary_hp_cap":10.0,"mercenary_speed_per_ingot":0.0025,"mercenary_speed_cap":0.25} | true | {"min_chapter":4} |
| w_white_fuse | 1 | 白色引线 | 2 | 小丑盒子爆炸时间-1秒 | {"fuse_time_reduction":1.0} | true | {} |
| ks_attack | 1 | 攻击I | 1 | 伤害+0.5 | {"damage":0.5} | true | {} |
| ks_attack | 2 | 攻击II | 2 | 伤害+1 | {"damage":1.0} | true | {} |
| ks_attack | 3 | 攻击III | 3 | 伤害+1.5 | {"damage":1.5} | true | {} |
| ks_attack | 4 | 攻击IV | 3 | 伤害+2 | {"damage":2.0} | true | {} |
| ks_attack | 5 | 攻击V | 4 | 伤害+3 | {"damage":3.0} | true | {} |
| ks_defense | 1 | 防御I | 1 | 防御+0.5 | {"defense":0.5} | true | {} |
| ks_defense | 2 | 防御II | 1 | 防御+1 | {"defense":1.0} | true | {} |
| ks_defense | 3 | 防御III | 2 | 防御+1.5 | {"defense":1.5} | true | {} |
| ks_defense | 4 | 防御IV | 3 | 防御+2 | {"defense":2.0} | true | {} |
| ks_defense | 5 | 防御V | 3 | 防御+3 | {"defense":3.0} | true | {} |
| ks_magic_resistance | 1 | 法抗I | 2 | 法术抗性+0.5 | {"magic_resistance":0.5} | true | {} |
| ks_magic_resistance | 2 | 法抗II | 3 | 法术抗性+1.5 | {"magic_resistance":1.5} | true | {} |
| ks_magic_resistance | 3 | 法抗III | 4 | 法术抗性+2.5 | {"magic_resistance":2.5} | true | {} |
| ks_capacity | 1 | 扩容I | 1 | 技能储存+1 | {"capacity":1} | true | {} |
| ks_capacity | 2 | 扩容II | 3 | 技能储存+2 | {"capacity":2} | true | {} |
| ks_recharge | 1 | 充能I | 1 | 技能冷却-0.5秒 | {"recharge":0.5} | true | {} |
| ks_recharge | 2 | 充能II | 2 | 技能冷却-1.5秒 | {"recharge":1.5} | true | {} |
| ks_shield | 1 | 厚盾I | 1 | 护盾上限+1 | {"shield_max":1} | true | {} |
| ks_shield | 2 | 厚盾II | 3 | 护盾上限+2 | {"shield_max":2} | true | {} |
| ks_wolf_fang | 1 | 狼牙I | 2 | 攻击破防敌人时，提高暴击率 | {"crit_chance_vs_break":0.25} | true | {} |
| ks_wolf_fang | 2 | 狼牙II | 2 | 暴击命中时，使自己和目标破防等级+1；击杀破防敌人时清除自身破防 | {"crit_chance_vs_break":0.25,"crit_hit_break_up":1.0,"self_break_up":1.0} | true | {} |
| ks_wolf_fang | 3 | 狼牙III | 3 | 目标破防达到4级时发动处决，伤害随破防层数提高；之后普通暴击率短暂降低 | {"crit_chance_vs_break":0.25,"crit_hit_break_up":1.0,"execution_threshold":4.0,"self_break_up":1.0,"execution_crit_penalty":0.15,"execution_crit_penalty_seconds":2.0} | true | {} |
| ks_wolf_fang | 4 | 狼牙IV | 4 | 处决击杀后，瞬移至最近敌人继续处决，每次伤害降为上次的75% | {"crit_chance_vs_break":0.25,"crit_hit_break_up":1.0,"execution_threshold":4.0,"execution_chain":1.0,"self_break_up":1.0,"execution_crit_penalty":0.15,"execution_crit_penalty_seconds":2.0,"execution_chain_scale":0.75} | true | {} |
| ks_raid | 1 | 绕袭I | 1 | 翻滚穿过敌人或成功躲避弹幕后，提高下一次攻击的暴击率 | {"dodge_crit_chance":0.2} | true | {} |
| ks_raid | 2 | 绕袭II | 2 | 同时提高下一次攻击的暴击伤害 | {"dodge_crit_chance":0.2,"dodge_crit_damage":0.15} | true | {} |
| ks_raid | 3 | 绕袭III | 3 | 被翻滚穿过的敌人晕眩2秒，并进一步提高暴击率 | {"dodge_crit_chance":0.3,"dodge_crit_damage":0.15,"dodge_stun_seconds":2.0} | true | {"min_crisis":2} |
| ks_exploit_alpha | 1 | 乘危阿尔法 | 2 | 暴击击杀晕眩敌人时，重置或立即结束附近其他敌人的晕眩 | {"stun_refresh_radius":120.0,"stun_end_chance":0.5} | true | {"min_crisis":3} |
| ks_exploit_beta | 1 | 乘危贝塔 | 2 | 暴击破防敌人时，使其晕眩0.5秒 | {"crit_break_stun":0.5} | true | {} |
| ks_assassin | 1 | 暗杀I | 2 | 隐匿状态下攻击+1 | {"stealth_damage":1.0} | true | {} |
| ks_assassin | 2 | 暗杀II | 4 | 隐匿状态下进一步提高暴击率和暴击伤害 | {"stealth_damage":1.0,"stealth_crit_chance":0.25,"stealth_crit_damage":0.25} | true | {} |
| ks_blood_shield | 1 | 血盾 | 2 | 暴击击杀敌人时获得1点临时护盾，持续5秒 | {"shield_on_crit_kill":1.0,"temporary_shield_seconds":5.0} | true | {"min_crisis":4} |
| ks_counter | 1 | 防反I | 1 | 斩击可以抵消敌方子弹 | {"deflect_level":1.0} | true | {} |
| ks_counter | 2 | 防反II | 2 | 被斩击抵消的敌方子弹改为反射 | {"deflect_level":2.0} | true | {} |
| ks_counter | 3 | 防反III | 4 | 反射弹命中后转向最近敌人；若周围不存在敌人，则向弑君者发射 | {"deflect_level":3.0} | true | {} |
| ks_hunt | 1 | 追猎I | 2 | 翻滚穿过敌人将其标记为猎物；击杀猎物恢复一次翻滚，但猎物会狂暴 | {"prey_on_roll":1.0,"prey_enrage":1.0} | true | {} |
| ks_hunt | 2 | 追猎II | 2 | 击杀猎物后最近敌人自动成为新猎物；翻滚穿过当前猎物使狂暴暂时失效2秒 | {"prey_on_roll":1.0,"prey_chain":1.0,"prey_enrage":1.0,"suppress_enrage_seconds":2.0} | true | {} |
| ks_hunt | 3 | 追猎III | 3 | 击杀猎物获得2秒隐匿；隐匿期间翻滚穿过猎物，使隐匿延长1秒 | {"prey_on_roll":1.0,"prey_chain":1.0,"prey_stealth_seconds":2.0,"stealth_extend_seconds":1.0,"prey_enrage":1.0,"suppress_enrage_seconds":2.0} | true | {} |
| ks_last_stand | 1 | 孤注I | 3 | 生命值≤1时，翻滚的无敌时间和位移距离大幅增加 | {"low_hp_dodge_scale":1.6,"low_hp_protection_scale":1.6} | true | {} |
| ks_last_stand | 2 | 孤注II | 4 | 生命归零后继续行动4秒，每次击杀延长1秒；期间无法获得护盾和治疗，倒地后救援时长翻倍 | {"low_hp_dodge_scale":1.6,"low_hp_protection_scale":1.6,"last_stand_seconds":4.0,"kill_extend_seconds":1.0,"rescue_duration_scale":2.0} | true | {} |
| ks_grace | 1 | 擦弹 | 1 | 翻滚成功躲避弹幕后，小幅减少下一次翻滚冷却 | {"dodge_cd_discount":0.5} | true | {} |
| ks_sheath | 1 | 收刀 | 1 | 击杀敌人后，短时间内移动速度提高 | {"kill_speed_bonus":0.2,"kill_speed_seconds":3.0} | true | {} |
| ks_provoke | 1 | 挑衅 | 2 | 抵消、反射子弹或翻滚躲避攻击时，使攻击来源短时间内优先攻击弑君者 | {"taunt_radius":160.0,"taunt_seconds":2.5} | true | {} |
| ks_momentum | 1 | 余势 | 2 | 暴击击杀敌人后，下一次翻滚距离增加 | {"crit_kill_dodge_scale":1.35} | true | {"min_crisis":5} |
| ks_tread | 1 | 踏敌 | 1 | 翻滚穿过敌人时，将其轻微击退 | {"roll_knockback":28.0} | true | {} |
| ks_blood_blade | 1 | 血刃I | 2 | 扳机过载、穿甲弹或形态强化期间，近战改为法术伤害；翻滚充能时间增加0.5秒 | {"buff_melee_spell":1.0,"buff_roll_recharge_penalty":0.5} | true | {} |
| ks_blood_blade | 2 | 血刃II | 3 | 暴击时无视1点法术抗性 | {"buff_melee_spell":1.0,"buff_roll_recharge_penalty":0.5,"crit_magic_penetration":1.0} | true | {} |
| ks_intercept | 1 | 截击I | 1 | 翻滚穿敌可打断普通攻击蓄力，对同一目标冷却4秒。 | {"intercept_cooldown":4.0} | true | {} |
| ks_intercept | 2 | 截击II | 2 | 成功打断后，下一次近战伤害+1，持续3秒。 | {"intercept_cooldown":4.0,"intercept_damage_bonus":1.0,"intercept_bonus_seconds":3.0} | true | {"min_crisis":3} |
| ks_intercept | 3 | 截击III | 3 | 成功打断后，目标下次普通攻击蓄力延长1秒。 | {"intercept_cooldown":4.0,"intercept_damage_bonus":1.0,"intercept_bonus_seconds":3.0,"intercept_windup_delay":1.0} | true | {"min_crisis":5} |
| ks_laceration | 1 | 裂伤I | 1 | 近战使敌人流血3秒，每秒损失0.5生命。 | {"bleed_seconds":3.0,"bleed_tick_damage":0.5} | true | {} |
| ks_laceration | 2 | 裂伤II | 2 | 流血延长至5秒，对流血敌人的近战伤害+0.5。 | {"bleed_seconds":5.0,"bleed_tick_damage":0.5,"bleed_melee_bonus":0.5} | true | {} |
| ks_laceration | 3 | 裂伤III | 4 | 近战引爆并刷新流血，对同一目标冷却2秒。 | {"bleed_seconds":5.0,"bleed_tick_damage":0.5,"bleed_melee_bonus":0.5,"bleed_harvest_cooldown":2.0} | true | {} |
| ks_usurp | 1 | 夺冕I | 2 | 支援时有33%概率召来3名轻装突击兵 | {"support_proc_chance":0.33} | true | {"min_chapter":4} |
| ks_usurp | 2 | 夺冕II | 3 | 支援额外召来猎犬2名 | {"support_proc_chance":0.33} | true | {"min_chapter":4} |
| ks_usurp | 3 | 夺冕III | 4 | 支援再额外召来精锐突袭兵1名 | {"support_proc_chance":0.33} | true | {"min_chapter":4} |
| ks_insight | 1 | 看破I | 1 | 暴击率+5% | {"crit_chance_bonus":0.05} | true | {} |
| ks_insight | 2 | 看破II | 2 | 暴击率+10% | {"crit_chance_bonus":0.1} | true | {} |
| ks_insight | 3 | 看破III | 3 | 暴击率+20% | {"crit_chance_bonus":0.2} | true | {"min_crisis":3} |
| ks_overcrit | 1 | 超会心I | 1 | 暴击倍率+0.05 | {"crit_damage_bonus":0.05} | true | {} |
| ks_overcrit | 2 | 超会心II | 2 | 暴击倍率+0.10 | {"crit_damage_bonus":0.1} | true | {} |
| ks_overcrit | 3 | 超会心III | 4 | 暴击倍率+0.20 | {"crit_damage_bonus":0.2} | true | {} |
| ks_raiders | 1 | 奇兵I | 2 | 夺冕支援小队成员入场后获得8秒隐匿。 | {"squad_stealth_seconds":8.0} | true | {"min_chapter":4} |
| ks_raiders | 2 | 奇兵II | 3 | 夺冕支援小队成员入场后获得16秒隐匿。 | {"squad_stealth_seconds":16.0} | true | {"min_chapter":4,"min_crisis":4} |
| ks_bloodthirst | 1 | 噬血I | 2 | 每暴击击杀5名敌人，回复0.5点生命 | {"crit_kills":5,"crit_kill_heal":0.5} | true | {} |
| ks_bloodthirst | 2 | 噬血II | 3 | 每暴击击杀5名敌人，回复1点生命 | {"crit_kills":5,"crit_kill_heal":1} | true | {} |
| ks_quickstep | 1 | 闪身I | 1 | 翻滚速度+25% | {"roll_speed_scale":1.25} | true | {} |
| ks_quickstep | 2 | 闪身II | 2 | 翻滚速度+25%，单次翻滚位移增加25% | {"roll_speed_scale":1.25,"roll_distance_scale":1.25} | true | {} |
| ks_challenger | 1 | 挑战者 | 2 | Boss第一阶段结束后，弑君者攻击+1、暴击率+10%，持续至该Boss离场。 | {"challenger_damage":1.0,"challenger_crit_chance":0.1} | true | {} |
|ks_unscathed|1|无伤I|1|生命全满10秒：暴击率+10%，失满失效。|{"unscathed_seconds":10,"unscathed_crit_chance":0.1}|true|{}|
|ks_unscathed|2|无伤II|2|生命全满10秒：暴击率+10%、攻击力+1，失满失效。|{"unscathed_seconds":10,"unscathed_crit_chance":0.1,"unscathed_damage":1}|true|{}|
|ks_unscathed|3|无伤III|3|生命或护盾全满10秒：暴击率+10%、攻击力+1；双满10秒时加成×1.5，均失满则失效。|{"unscathed_seconds":10,"unscathed_crit_chance":0.1,"unscathed_damage":1,"unscathed_shield_trigger":1,"unscathed_dual_scale":1.5}|true|{}|
|ks_charge|1|蓄力I|1|停刀每普攻间隔蓄1层，上限1层；下刀耗尽，每层伤害倍率+0.22。|{"charge_max_stacks":1,"charge_damage_per_stack":0.22,"charge_speed_scale":1}|true|{}|
|ks_charge|2|蓄力II|2|停刀每普攻间隔蓄1层，上限2层；下刀耗尽，每层伤害倍率+0.3。|{"charge_max_stacks":2,"charge_damage_per_stack":0.3,"charge_speed_scale":1}|true|{}|
|ks_charge|3|蓄力III|3|停刀按普攻间隔蓄力，速度+50%，上限2层；下刀耗尽，每层伤害倍率+0.3。|{"charge_max_stacks":2,"charge_damage_per_stack":0.3,"charge_speed_scale":1.5}|true|{}|
|ks_charge|4|蓄力IV|4|停刀按普攻间隔蓄力，速度+50%，上限3层；下刀耗尽，每层伤害倍率+0.5。|{"charge_max_stacks":3,"charge_damage_per_stack":0.5,"charge_speed_scale":1.5}|true|{}|
| sk_attack | 1 | 攻击I | 1 | 伤害倍率+0.1，并额外伤害+0.5 | {"damage_scale":0.1,"damage_flat":0.5} | true | {} |
| sk_attack | 2 | 攻击II | 2 | 伤害倍率+0.2，并额外伤害+0.5 | {"damage_scale":0.2,"damage_flat":0.5} | true | {} |
| sk_attack | 3 | 攻击III | 3 | 伤害倍率+0.3，并额外伤害+0.5 | {"damage_scale":0.3,"damage_flat":0.5} | true | {} |
| sk_attack | 4 | 攻击IV | 3 | 伤害倍率+0.4，并额外伤害+0.5 | {"damage_scale":0.4,"damage_flat":0.5} | true | {} |
| sk_attack | 5 | 攻击V | 4 | 伤害倍率+0.5，并额外伤害+0.5 | {"damage_scale":0.5,"damage_flat":0.5} | true | {} |
| sk_defense | 1 | 防御I | 1 | 防御+0.5 | {"defense":0.5} | true | {} |
| sk_defense | 2 | 防御II | 1 | 防御+1 | {"defense":1.0} | true | {} |
| sk_defense | 3 | 防御III | 2 | 防御+1.5 | {"defense":1.5} | true | {} |
| sk_defense | 4 | 防御IV | 3 | 防御+2 | {"defense":2.0} | true | {} |
| sk_defense | 5 | 防御V | 3 | 防御+3 | {"defense":3.0} | true | {} |
| sk_magic_resistance | 1 | 法抗I | 2 | 法术抗性+0.5 | {"magic_resistance":0.5} | true | {} |
| sk_magic_resistance | 2 | 法抗II | 3 | 法术抗性+1.5 | {"magic_resistance":1.5} | true | {} |
| sk_magic_resistance | 3 | 法抗III | 4 | 法术抗性+2.5 | {"magic_resistance":2.5} | true | {} |
| sk_capacity | 1 | 扩容I | 1 | 技能储存+1 | {"capacity":1} | true | {} |
| sk_capacity | 2 | 扩容II | 3 | 技能储存+2 | {"capacity":2} | true | {} |
| sk_recharge | 1 | 充能I | 1 | 技能冷却-1秒 | {"recharge":1.0} | true | {} |
| sk_recharge | 2 | 充能II | 2 | 技能冷却-2秒 | {"recharge":2.0} | true | {} |
| sk_shield | 1 | 厚盾I | 1 | 护盾上限+1 | {"shield_max":1} | true | {} |
| sk_shield | 2 | 厚盾II | 3 | 护盾上限+2 | {"shield_max":2} | true | {} |
| sk_bone_slash | 1 | 骨斩I | 2 | 近战攻击和榴弹伤害施加1级破防 | {"break_levels":1.0} | true | {} |
| sk_bone_slash | 2 | 骨斩II | 2 | 同时施加2秒减速 | {"break_levels":1.0,"break_slow_seconds":2.0,"break_slow_multiplier":0.6} | true | {} |
| sk_bone_slash | 3 | 骨斩III | 3 | 榴弹命中已破防敌人时破防等级额外+1；技能储存为空时刺刀也获得此效果 | {"break_levels":1.0,"break_slow_seconds":2.0,"break_slow_multiplier":0.6,"grenade_break_up":1.0} | true | {} |
| sk_bone_slash | 4 | 骨斩IV | 4 | 榴弹伤害+2；破防敌人死亡时向最多3名附近破防敌人发射榴弹；技能充能时间+1秒 | {"break_levels":1.0,"break_slow_seconds":2.0,"break_slow_multiplier":0.6,"grenade_break_up":1.0,"grenade_damage_bonus":2.0,"chain_grenade_on_break_death":1.0,"grenade_recharge_penalty":1.0} | true | {} |
| sk_ambush | 1 | 伏击I | 1 | 登上高台时获得5秒隐匿 | {"ambush_stealth_seconds":5.0} | true | {} |
| sk_ambush | 2 | 伏击II | 2 | 从高台下落或转移至其他高台时，同样获得5秒隐匿 | {"ambush_stealth_seconds":5.0,"ambush_dismount_stealth_seconds":5.0} | true | {} |
| sk_ambush | 3 | 伏击III | 4 | 受到攻击而解除隐匿状态时，抵消该次攻击造成的伤害 | {"ambush_stealth_seconds":5.0,"ambush_dismount_stealth_seconds":5.0,"ambush_negate_damage":1.0} | true | {} |
| sk_camouflage | 1 | 迷彩I | 1 | 高台上有30%概率闪避攻击 | {"elevated_dodge_chance":0.3} | true | {} |
| sk_camouflage | 2 | 迷彩II | 2 | 高台闪避概率提高至50% | {"elevated_dodge_chance":0.5} | true | {} |
| sk_camouflage | 3 | 迷彩III | 4 | 高台闪避概率提高至75%，但在高台上时防御-1、法抗-1 | {"elevated_dodge_chance":0.75,"elevated_defense_penalty":1.0,"elevated_magic_resistance_penalty":1.0} | true | {} |
| sk_withdrawal | 1 | 撤收I | 1 | 高台上受伤后重置上下台冷却，冷却8秒 | {"withdrawal_interval":8.0} | true | {} |
| sk_withdrawal | 2 | 撤收II | 3 | 触发间隔降为4秒；触发后2秒内完成下台，恢复1格榴弹 | {"withdrawal_interval":4.0,"withdrawal_grenade_window":2.0,"withdrawal_grenade_refund":1.0} | true | {} |
| sk_mobility_alpha | 1 | 机动阿尔法I | 1 | 上下平台冷却降低至4秒 | {"platform_cd":4.0} | true | {} |
| sk_mobility_alpha | 2 | 机动阿尔法II | 4 | 上下台冷却降至2秒，下台后2秒内闪避所有攻击 | {"platform_cd":2.0,"dismount_dodge_seconds":2.0} | true | {} |
| sk_mobility_beta | 1 | 机动贝塔 | 2 | 用钩爪移动至瞄准的高台 | {"hook_range":220.0} | true | {} |
| sk_mobility_gamma | 1 | 机动伽马 | 3 | 施加破防时重置上下台冷却，冷却2秒 | {"break_clears_platform_cd":1.0,"break_platform_reset_interval":2.0} | true | {} |
| sk_wide | 1 | 广域I | 1 | 扩大拾取范围 | {"pickup_radius_bonus":24.0} | true | {} |
| sk_wide | 2 | 广域II | 2 | 附近队友共享50%的拾取效果，形态强化不共享 | {"pickup_radius_bonus":24.0,"pickup_share_radius":96.0,"pickup_share_scale":0.5} | true | {} |
| sk_wide | 3 | 广域III | 3 | 扩大拾取与共享范围；队友共享50%效果，形态强化不共享 | {"pickup_radius_bonus":48.0,"pickup_share_radius":160.0,"pickup_share_scale":0.5} | true | {"min_crisis":2} |
| sk_wide | 4 | 广域IV | 4 | 附近队友共享全部拾取效果，形态强化也可共享 | {"pickup_radius_bonus":48.0,"pickup_share_radius":160.0,"pickup_share_scale":1.0,"pickup_share_forms":1} | true | {"min_crisis":2} |
| sk_hunting_ground | 1 | 猎场I | 2 | 高台击杀形成短暂猎场吸引掉落物；其中敌人移动速度提高15% | {"hunt_ground_radius":64.0,"hunt_ground_seconds":3.0,"hunt_ground_pull":90.0,"enemy_move_bonus":0.15} | true | {} |
| sk_hunting_ground | 2 | 猎场II | 3 | 扩大猎场范围和持续时间；结束时自动拾取剩余道具，其中敌人移动速度提高15% | {"hunt_ground_radius":96.0,"hunt_ground_seconds":5.0,"hunt_ground_pull":120.0,"hunt_ground_auto_collect":1.0,"enemy_move_bonus":0.15} | true | {"min_crisis":3} |
| sk_high_ground | 1 | 制高I | 2 | 高台停留后，使附近敌人持续虚弱 | {"high_ground_delay":1.5,"high_ground_radius":96.0,"weaken_seconds":1.5} | true | {"min_crisis":4} |
| sk_high_ground | 2 | 制高II | 3 | 扩大制高范围并暂停虚弱敌人的破防计时；压制期间无法普通射击，下落后压制保留2秒 | {"high_ground_delay":1.5,"high_ground_radius":144.0,"weaken_seconds":1.5,"weaken_freezes_break":1.0,"suppression_blocks_gun":1.0,"dismount_suppression_seconds":2.0} | true | {} |
| sk_scavenge | 1 | 搜刮 | 1 | 拾取道具后，短时间扩大拾取范围 | {"scavenge_radius_bonus":32.0,"scavenge_seconds":4.0} | true | {} |
| sk_landing | 1 | 落地 | 1 | 从高台落地时，对附近敌人造成轻微击退 | {"landing_knockback":28.0} | true | {"min_crisis":3} |
| sk_ricochet | 1 | 抛物 | 2 | 榴弹可在障碍物表面弹开 | {"grenade_bounce":1.0} | true | {"min_crisis":5} |
| sk_pilfer | 1 | 顺手牵羊 | 2 | 从高台转移或下落时，自动拾取移动路径附近的道具 | {"pilfer_radius":40.0} | true | {} |
| sk_bayonet | 1 | 刺阵I | 1 | 地面刺刀攻击范围增加20% | {"stab_radius_bonus":0.2} | true | {} |
| sk_bayonet | 2 | 刺阵II | 2 | 刺刀伤害+1，但刺刀攻击时无法同时普通射击 | {"stab_radius_bonus":0.2,"stab_damage_bonus":1.0} | true | {"min_crisis":3} |
| sk_bayonet | 3 | 刺阵III | 3 | 刺刀击杀恢复1格技能储存，冷却3秒 | {"stab_radius_bonus":0.2,"stab_damage_bonus":1.0,"stab_kill_charge":1.0,"stab_kill_cd":3.0} | true | {"min_crisis":5} |
| sk_burning_blade | 1 | 灼刃I | 2 | 地面刺刀改为法术伤害，但攻击速度降低15% | {"spell_melee":1.0,"melee_attack_penalty":0.15} | true | {} |
| sk_burning_blade | 2 | 灼刃II | 3 | 刺刀无视0.5法术抗性 | {"spell_melee":1.0,"melee_attack_penalty":0.15,"magic_ignore":0.5} | true | {} |
| sk_burning_blade | 3 | 灼刃III | 4 | 刺刀击杀后留下2秒灼烧区，敌人进入后离开会使其蔓延；灼烧区存在时碎骨无法登上高台 | {"spell_melee":1.0,"melee_attack_penalty":0.15,"magic_ignore":0.5,"burn_kill_field_seconds":2.0} | true | {} |
| sk_molten_grenade | 1 | 熔弹I | 2 | 榴弹改为法术伤害，但爆炸范围缩小15% | {"spell_grenade":1.0,"grenade_radius_penalty":0.15} | true | {} |
| sk_molten_grenade | 2 | 熔弹II | 3 | 榴弹无视0.5法术抗性 | {"spell_grenade":1.0,"grenade_radius_penalty":0.15,"magic_ignore":0.5} | true | {} |
| sk_mount_gun | 1 | 架枪I | 2 | 高台普通射击攻速提高25%，榴弹充能速度降低15%；下落后3秒内充能速度提高25% | {"elevated_fire_bonus":0.25,"elevated_recharge_penalty":0.15,"dismount_recharge_bonus":0.25,"dismount_recharge_seconds":3.0} | true | {} |
| sk_supply | 1 | 军需I | 2 | 拾取道具有20%概率留下未爆弹，2秒后爆炸，对敌人造成2法伤、对队友造成0.5法伤 | {"dud_drop_chance":0.2} | true | {} |
| sk_supply | 2 | 军需II | 3 | 刺刀可以向攻击方向推弹，被推动的未爆弹不再伤害队友 | {"dud_drop_chance":0.2,"dud_bayonet_push":1.0} | true | {"min_crisis":4} |
| sk_redeployment | 1 | 转进I | 1 | 下台后，地面普通射击攻速+20%，持续4秒。 | {"redeploy_fire_bonus":0.2,"redeploy_fire_seconds":4.0} | true | {} |
| sk_redeployment | 2 | 转进II | 2 | 换至另一高台后，下一枚主动天降榴弹范围+25%。 | {"redeploy_fire_bonus":0.2,"redeploy_fire_seconds":4.0,"redeploy_grenade_radius_scale":1.25} | true | {} |
| sk_redeployment | 3 | 转进III | 3 | 这枚榴弹命中敌人后，返还1格榴弹。 | {"redeploy_fire_bonus":0.2,"redeploy_fire_seconds":4.0,"redeploy_grenade_radius_scale":1.25,"redeploy_grenade_refund":1.0} | true | {"min_crisis":3} |
| sk_reunion | 1 | 余烬行军I | 2 | 支援时有33%概率召来3名暴徒 | {"support_proc_chance":0.33} | true | {"min_chapter":4} |
| sk_reunion | 2 | 余烬行军II | 3 | 支援额外召来炮兵1名与重装防御者1名 | {"support_proc_chance":0.33} | true | {"min_chapter":4} |
| sk_reunion | 3 | 余烬行军III | 4 | 支援再额外召来术士1名 | {"support_proc_chance":0.33} | true | {"min_chapter":4} |
| sk_field_repair | 1 | 经验修补I | 2 | 每用斩击或榴弹击杀8名敌人，回复1点护盾 | {"repair_kills":8,"repair_shield":1} | true | {} |
| sk_field_repair | 2 | 经验修补II | 3 | 每用斩击或榴弹击杀4名敌人，回复1点护盾 | {"repair_kills":4,"repair_shield":1} | true | {} |
| sk_flashburst | 1 | 瞬爆I | 1 | 榴弹和刺刀可以暴击，暴击率10%，暴击倍率1.10。 | {"grenade_bayonet_crit_chance":0.1,"grenade_bayonet_crit_damage":0.1} | true | {} |
| sk_flashburst | 2 | 瞬爆II | 2 | 榴弹和刺刀暴击率提高至15%，暴击倍率1.20。 | {"grenade_bayonet_crit_chance":0.15,"grenade_bayonet_crit_damage":0.2} | true | {} |
| sk_heavy_shell | 1 | 重炮 | 2 | 榴弹暴击时爆炸半径增加25%。 | {"crit_blast_radius_scale":1.25} | true | {} |
| sk_heavy_blade | 1 | 重刃 | 2 | 刺刀暴击时击退目标并使其晕眩1秒。 | {"crit_stab_stun_seconds":1.0,"crit_stab_knockback":1.0} | true | {} |
| sk_vantage | 1 | 优势枪位 | 2 | 高台子弹可穿过地图障碍物。 | {"elevated_bullet_ignores_obstacles":1.0} | true | {} |
| sk_rally | 1 | 感召I | 2 | 整合运动支援小队人数+1。 | {"rally_extra_members":1.0} | true | {"min_chapter":4} |
| sk_rally | 2 | 感召II | 4 | 每位成员生命上限+5、移速+10%。 | {"rally_extra_members":1.0,"rally_hp_bonus":5.0,"rally_speed_bonus":0.1} | true | {"min_chapter":4} |
| sk_long_blade | 1 | 长刃I | 1 | 近战攻击距离+10%，但攻击速度略微降低 | {"blade_range_bonus":0.1,"blade_attack_penalty":0.05} | true | {} |
| sk_long_blade | 2 | 长刃II | 2 | 近战攻击距离+20%，攻击速度略微降低 | {"blade_range_bonus":0.2,"blade_attack_penalty":0.08} | true | {} |
| sk_long_blade | 3 | 长刃III | 3 | 近战攻击距离+40%，攻击速度略微降低 | {"blade_range_bonus":0.4,"blade_attack_penalty":0.12} | true | {} |
| w_substitute | 1 | 替身I | 2 | 小丑盒子有25%概率为W分担一半伤害 | {"substitute_chance":0.25,"substitute_share":0.5} | true | {} |
| w_substitute | 2 | 替身II | 3 | W受到致命伤害时，小丑盒子代为承受并损坏 | {"substitute_chance":0.25,"substitute_share":0.5,"substitute_lethal":1} | true | {} |
| w_shapeshift | 1 | 换形 | 2 | W按R可与小丑盒子交换位置 | {"swap_cooldown":5} | true | {} |
| w_shrapnel | 1 | 破片I | 1 | 小丑盒子爆炸时向四周发射一圈子弹 | {"shrapnel_count":8} | true | {} |
| w_shrapnel | 2 | 破片II | 2 | 小丑盒子爆炸时向四周发射更多子弹 | {"shrapnel_count":16} | true | {} |
| w_shelter | 1 | 荫蔽 | 2 | 支援部队也能享受小丑盒子的支援，包括负面效果 | {"support_allies":1} | true | {} |
| w_demon_arts | 1 | 魔族技艺I | 2 | 单次爆炸击杀至少5名敌人时，回复0.5点生命 | {"explosion_kills":5,"explosion_heal":0.5} | true | {} |
| w_demon_arts | 2 | 魔族技艺II | 3 | 单次爆炸击杀至少5名敌人时，回复1点生命 | {"explosion_kills":5,"explosion_heal":1} | true | {} |
| w_magnetic_bomb | 1 | 磁吸炸弹 | 3 | 放下的小丑盒子吸附于离落点最近的敌人，对其爆炸伤害为1.35倍；该敌人在爆炸前死亡时，盒子消失；吸附中的盒子无法用于换形 | {"attached_damage_scale":1.35} | true | {} |
| w_fixation | 1 | 偏执I | 1 | 普攻连续命中同一敌人5次后标记它，攻速+15%，普通攻击对其他敌人伤害减半，持续至标记目标死亡 | {"fixation_hits":5,"fixation_fire_bonus":0.15,"fixation_other_damage_scale":0.5} | true | {} |
| w_fixation | 2 | 偏执II | 2 | 标记期间的攻速加成提高到30%，保留普通攻击的伤害代价 | {"fixation_hits":5,"fixation_fire_bonus":0.3,"fixation_other_damage_scale":0.5} | true | {} |
| w_fixation | 3 | 偏执III | 4 | 小丑盒子炸到标记目标时，将本应对其他敌人造成的爆炸伤害转移给标记目标 | {"fixation_hits":5,"fixation_fire_bonus":0.3,"fixation_other_damage_scale":0.5,"fixation_transfer":1} | true | {} |
| w_nested_box | 1 | 套娃I | 1 | 小丑盒子爆炸后有4%概率在原地生成一个小丑盒子 | {"nested_chance":0.04} | true | {} |
| w_nested_box | 2 | 套娃II | 3 | 小丑盒子爆炸后有12%概率在原地生成一个小丑盒子 | {"nested_chance":0.12} | true | {} |
| w_nested_box | 3 | 套娃III | 4 | 套娃触发时有25%概率改为生成两个小丑盒子 | {"nested_chance":0.12,"nested_double_chance":0.25} | true | {} |
| w_thermobaric | 1 | 温压I | 2 | 小丑盒子爆炸使范围内的敌人和爆炸中心的我方单位浮空2秒 | {"lift_seconds":2} | true | {} |
| w_thermobaric | 2 | 温压II | 3 | 被小丑盒子浮空的敌人在浮空结束时受到相当于W攻击力的伤害 | {"lift_seconds":2,"landing_attack_scale":1} | true | {} |
| w_minds_eye | 1 | 心眼I | 1 | W的爆炸无视敌人0.5点防御 | {"blast_defense_ignore":0.5} | true | {} |
| w_minds_eye | 2 | 心眼II | 3 | W的爆炸无视敌人1点防御 | {"blast_defense_ignore":1} | true | {} |
| w_wacky_gun | 1 | 妙妙枪 | 4 | W随机发射投射物，包括陈的剑气龙及星熊的旋转盾牌。保留弹体基础伤害并叠加W的效果及藏品加成；小丑盒子存在上限为1 | {"random_projectiles":1,"box_limit":1} | true | {} |
| w_sprint | 1 | 疾走I | 1 | 移动速度+5% | {"move_speed_bonus":0.05} | true | {} |
| w_sprint | 2 | 疾走II | 2 | 移动速度+10% | {"move_speed_bonus":0.1} | true | {} |
| w_sprint | 3 | 疾走III | 4 | 移动速度+20% | {"move_speed_bonus":0.2} | true | {} |
| ks_sprint | 1 | 疾走I | 1 | 移动速度+5% | {"move_speed_bonus":0.05} | true | {} |
| ks_sprint | 2 | 疾走II | 2 | 移动速度+10% | {"move_speed_bonus":0.1} | true | {} |
| ks_sprint | 3 | 疾走III | 4 | 移动速度+20% | {"move_speed_bonus":0.2} | true | {} |
| sk_sprint | 1 | 疾走I | 1 | 移动速度+5% | {"move_speed_bonus":0.05} | true | {} |
| sk_sprint | 2 | 疾走II | 2 | 移动速度+10% | {"move_speed_bonus":0.1} | true | {} |
| sk_sprint | 3 | 疾走III | 4 | 移动速度+20% | {"move_speed_bonus":0.2} | true | {} |
| misha_bone | 1 | 骨肉I | 2 | 米莎可以救援倒地队员 | {} | false | {} |
| misha_bone | 2 | 骨肉II | 3 | 米莎同时拾取附近掉落物交给主控 | {} | false | {} |
| misha_bone | 3 | 骨肉III | 4 | 米莎同时用榴弹炮辅助战斗，榴弹等同碎骨打出 | {} | false | {} |
| ks_thorns | 1 | 荆棘I | 3 | 免疫低于防御力的物理伤害，并向攻击者反弹0.5法术伤害 | {"thorns_spell":0,"thorns_damage":0.5} | true | {} |
| ks_thorns | 2 | 荆棘II | 4 | 低于防御力的法术伤害也可免疫，反弹伤害提高至1 | {"thorns_spell":1,"thorns_damage":1} | true | {} |
