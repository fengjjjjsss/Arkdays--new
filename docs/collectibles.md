# 藏品：唯一维护表

本文是藏品名称、说明、数值、投放开关及目录字段的唯一维护源；[运行时 JSON](../resources/config/collectibles.json)由本表生成，不手改。正式目录 C001–C081；C019停用，C062设计阶段取消、编号空缺不复用，另有可重复的兜底热水壶。来源字段空缺表示沿用运行时默认通用来源；“最低层 JSON”列实际生成 `min_chapter`，剧情模式按章节判断，战斗模式优先读取其他字段中的 `min_layer`，未设时由 `min_chapter` 换算。最低层空缺表示不设置该字段；空缺与显式值严格区分。

修改下表后运行 `python _tools/data/build_collectibles_json.py`，检查一致性用 `python _tools/data/build_collectibles_json.py --check`（只读）。先检查 `git diff`，再按开发指南运行回归。参数和说明各自独立，修改数值时同步玩家说明。表格机器列使用合法 JSON；`—`仅表示“未设置来源/最低层字段”，其余字段须保留。JSON 内竖线写成 `\u007c`，名称/说明内不要直接写竖线或换行。其他字段列完整保存图标、唯一性、阶段、背景小字、危机门槛、Boss身份与兜底标记等；禁止在列间重复同一字段。

删除一行会从新生成目录移除定义，**不等于停用**；暂缓投放优先将启用列设为 `false`，保留 ID 和旧档识别。ID 是存档身份，不因改名而改 ID，不复用旧 ID。删除前检查旧档藏品、永久解锁与脚本固定引用；若 Boss 固定掉落仍引用此 ID，生成器拒绝，必须同时明确修改下方 `boss_drops`。停用保留固定引用，其实际发放需运行时回归验证。生成器仅转换和检查目录，不提供存档迁移。新增效果类型/参数不能凭本表自动实现行为，仍需代码接线与相应回归。

## 全局配置

此 JSON 块不含藏品行；保留版本、稀有度权重和 Boss 掉落概率/速度阈值。Boss 引用必须指向下表现存 ID。

<!-- collectible-metadata -->

```json
{
  "version": 1,
  "development_values": true,
  "rarity_weights": {
    "普通": 1.0,
    "稀有": 0.5,
    "特殊": 0.2
  },
  "boss_drops": {
    "min_chance": 0.2,
    "max_chance": 0.95,
    "fast_seconds": 30.0,
    "slow_seconds": 180.0,
    "bosses": {
      "pompeii": {
        "collectible_ids": [
          "C034"
        ],
        "fast_seconds": 30.0,
        "slow_seconds": 150.0
      },
      "rabid_hound_promax": {
        "collectible_ids": [
          "C072"
        ],
        "fast_seconds": 30.0,
        "slow_seconds": 150.0
      },
      "skullshatterer": {
        "collectible_ids": [
          "C035"
        ],
        "fast_seconds": 45.0,
        "slow_seconds": 210.0
      },
      "sarkaz_centurion": {
        "collectible_ids": [
          "C036"
        ],
        "fast_seconds": 60.0,
        "slow_seconds": 240.0
      },
      "sarkaz_sentinel": {
        "collectible_ids": [
          "C037"
        ],
        "fast_seconds": 120.0,
        "slow_seconds": 300.0
      },
      "sarkaz_piercer": {
        "collectible_ids": [
          "C071"
        ],
        "fast_seconds": 60.0,
        "slow_seconds": 240.0
      },
      "chen_hoshiguma": {
        "collectible_ids": [
          "C066"
        ],
        "fast_seconds": 150.0,
        "slow_seconds": 420.0
      },
      "hoshiguma": {
        "collectible_ids": [
          "C073"
        ],
        "fast_seconds": 60.0,
        "slow_seconds": 240.0
      },
      "exusiai": {
        "collectible_ids": [
          "C067"
        ],
        "fast_seconds": 60.0,
        "slow_seconds": 240.0
      },
      "texas": {
        "collectible_ids": [
          "C068"
        ],
        "fast_seconds": 60.0,
        "slow_seconds": 240.0
      },
      "eyjafjalla": {
        "collectible_ids": [
          "C069"
        ],
        "fast_seconds": 60.0,
        "slow_seconds": 240.0
      },
      "angelina": {
        "collectible_ids": [
          "C070"
        ],
        "fast_seconds": 60.0,
        "slow_seconds": 240.0
      }
    }
  }
}
```

## 藏品列表

<!-- collectible-table -->
| ID | 名称 | 稀有度 | 说明 | 效果类型 | 参数 JSON | 启用 | 来源 JSON | 最低层 JSON | 其他字段 JSON |
|---|---|---|---|---|---|---|---|---|---|
| C001 | 旧车票 | 普通 | 清空战斗房间后，全队各恢复0.5生命值。 | clear_heal | {"clear_heal":0.5} | true | — | — | {"icon_path":"res://resources/texture/collectibles/c001.tres","unique":true,"phase":1} |
| C002 | 交通罚单 | 普通 | 当前主控攻击力+0.5。 | controlled_attack | {"attack_bonus":0.5} | true | — | — | {"icon_path":"res://resources/texture/collectibles/c002.tres","unique":true,"phase":1} |
| C003 | 红色臂章 | 普通 | 敌人掉落即时道具的概率增加4个百分点。 | drop_chance | {"drop_chance_bonus":0.04} | true | — | — | {"icon_path":"res://resources/texture/collectibles/c003.tres","unique":true,"phase":1} |
| C004 | 旧军饷 | 稀有 | 困难地图的基础与据点源石锭合计后额外+10%，高难地图+20%。 | base_ingots | {"hard_multiplier_bonus":0.1,"extreme_multiplier_bonus":0.2} | true | — | — | {"icon_path":"res://resources/texture/collectibles/c004.tres","unique":true,"phase":1} |
| C005 | 近卫局徽章 | 稀有 | 全队护盾被击破时，免受该次溢出伤害。 | shield_guard | {} | true | — | — | {"icon_path":"res://resources/texture/collectibles/c005.tres","unique":true,"phase":1} |
| C006 | 叉烧饭 | 普通 | 每次治疗量+0.5。 | healing | {"heal_bonus":0.5} | true | "shop" | — | {"icon_path":"res://resources/texture/collectibles/c006.tres","unique":true,"phase":1} |
| C007 | 医疗记录 | 普通 | 清空困难或高难战斗地图后，全队各恢复0.5生命值。 | hard_clear_heal | {"hard_clear_heal":0.5} | true | — | — | {"icon_path":"res://resources/texture/collectibles/c007.tres","unique":true,"phase":1} |
| C008 | 旧式护甲 | 普通 | 全队最大护盾+1。 | shield_capacity | {"shield_capacity_bonus":1} | true | — | — | {"icon_path":"res://resources/texture/collectibles/c008.tres","unique":true,"phase":1} |
| C009 | 佣兵磨刀石 | 普通 | 全队攻击力+0.5。 | attack | {"attack_bonus":0.5} | true | — | — | {"icon_path":"res://resources/texture/collectibles/c009.tres","unique":true,"phase":1} |
| C010 | 破旧军靴 | 普通 | 全队移动速度+10%。 | movement | {"move_speed_bonus":0.1} | true | — | — | {"icon_path":"res://resources/texture/collectibles/c010.tres","unique":true,"phase":1} |
| C011 | 医疗补给 | 普通 | 全队最大生命值+1。 | health_capacity | {"max_health_bonus":1} | true | — | — | {"icon_path":"res://resources/texture/collectibles/c011.tres","unique":true,"phase":1} |
| C012 | 战地电池 | 普通 | 全队主动技能冷却时间缩短10%。 | skill_cooldown | {"skill_cooldown_reduction":0.1} | true | — | — | {"icon_path":"res://resources/texture/collectibles/c012.tres","unique":true,"phase":1} |
| C013 | 夜市零钱 | 普通 | 每次进入商店时额外获得5源石锭。 | store_entry | {"ingots":5} | true | — | — | {"icon_path":"res://resources/texture/collectibles/c013.tres","unique":true,"phase":3} |
| C014 | 乌萨斯旧报 | 稀有 | 击杀精英敌人时有75%概率额外获得1源石锭。 | elite_kill | {"elite_kill_ingots":1,"elite_kill_chance":0.75} | true | "shop" | — | {"icon_path":"res://resources/texture/collectibles/c014.tres","unique":true,"phase":1} |
| C015 | 地下账本 | 稀有 | 每清空一个战斗房间，额外获得5源石锭。 | clear_ingots | {"clear_ingots":5} | true | — | — | {"icon_path":"res://resources/texture/collectibles/c015.tres","unique":true,"phase":1} |
| C016 | 购物券 | 普通 | 商店角色效果价格降低10%。 | effect_discount | {"discount":0.1} | true | "shop" | — | {"icon_path":"res://resources/texture/collectibles/c016.tres","unique":true,"phase":3} |
| C017 | 罗德岛通行证 | 普通 | 商店藏品价格降低10%。 | collectible_discount | {"discount":0.1} | true | "shop" | — | {"icon_path":"res://resources/texture/collectibles/c017.tres","unique":true,"phase":3} |
| C018 | 旧地图 | 普通 | 每占领一个据点，结算时额外获得1源石锭。 | point_ingots | {"point_ingots":1} | true | — | — | {"icon_path":"res://resources/texture/collectibles/c018.tres","unique":true,"phase":1,"min_crisis":3} |
| C019 | 战利品清单 | 稀有 | 全据点占领奖励出现藏品的概率提高。 | collectible_weight | {"weight_multiplier":1.5} | false | — | — | {"icon_path":"res://resources/texture/collectibles/c019.tres","unique":true,"phase":3} |
| C020 | 萨卡兹钱币 | 普通 | 清空战斗房间后，有25%概率额外获得5源石锭。 | clear_lottery | {"chance":0.25,"ingots":5} | true | — | — | {"icon_path":"res://resources/texture/collectibles/c020.tres","unique":true,"phase":1} |
| C021 | 博士终端 | 普通 | 切换主控后，新主控技能冷却减少1秒。 | switch_cooldown | {"seconds":1} | true | — | — | {"icon_path":"res://resources/texture/collectibles/c021.tres","unique":true,"phase":2} |
| C022 | 无名骨笛 | 稀有 | 击杀精英敌人后，附近敌人进入3秒虚弱。 | elite_weakness | {"seconds":3,"radius":96,"weakness_tier":1} | true | — | — | {"icon_path":"res://resources/texture/collectibles/c022.tres","unique":true,"phase":2} |
| C023 | 交接指令 | 普通 | 切换主控后，原主控下一次攻击伤害+1。 | switch_attack | {"damage":1} | true | — | — | {"icon_path":"res://resources/texture/collectibles/c023.tres","unique":true,"phase":2} |
| C024 | 战场共鸣 | 稀有 | 三名角色在3秒内攻击同一敌人，额外造成2点伤害；每个目标冷却3秒。 | team_resonance | {"window":3,"damage":2,"cooldown":3} | true | — | — | {"icon_path":"res://resources/texture/collectibles/c024.tres","unique":true,"phase":2} |
| C025 | 残缺名单 | 稀有 | 主控命中敌人后，另外两名角色对其伤害提高10%，持续3秒。 | team_mark | {"seconds":3,"damage_bonus":0.1} | true | — | — | {"icon_path":"res://resources/texture/collectibles/c025.tres","unique":true,"phase":2} |
| C026 | 旧式引信 | 普通 | 全队爆炸范围扩大15%。 | explosion_radius | {"radius_bonus":0.15} | true | — | — | {"icon_path":"res://resources/texture/collectibles/c026.tres","unique":true,"phase":2} |
| C027 | 灰烬王冠 | 特殊 | 主控攻击力+1；非主控防御力-0.5。 | dual_control | {"attack_bonus":1,"uncontrolled_defense_penalty":0.5} | true | — | — | {"icon_path":"res://resources/texture/collectibles/c027.tres","unique":true,"phase":3,"min_crisis":5} |
| C028 | 血色合同 | 特殊 | 高难地图基础源石锭翻倍；普通地图不提供基础源石锭。 | dual_base_ingots | {"extreme_multiplier":2,"normal_multiplier":0} | true | — | — | {"icon_path":"res://resources/texture/collectibles/c028.tres","unique":true,"phase":3,"min_crisis":5} |
| C029 | 破损药箱 | 特殊 | 清空战斗房间后全队各恢复1生命；战斗中治疗量减半。 | dual_healing | {"clear_heal":1,"combat_heal_multiplier":0.5} | true | — | — | {"icon_path":"res://resources/texture/collectibles/c029.tres","unique":true,"phase":3} |
| C030 | 过载核心 | 特殊 | 全队攻击力+1；最大护盾-1。 | dual_attack | {"attack_bonus":1,"shield_capacity_bonus":-1} | true | — | — | {"icon_path":"res://resources/texture/collectibles/c030.tres","unique":true,"phase":3,"min_crisis":3} |
| C031 | 危险协议 | 特殊 | 全据点占领后额外一次三选一角色效果；据点占领速度降低25%。 | dual_capture | {"effect_size":3,"capture_speed_penalty":0.25} | true | — | — | {"icon_path":"res://resources/texture/collectibles/c031.tres","unique":true,"phase":3} |
| C032 | 战争遗物 | 特殊 | 即时道具掉落概率增加8个百分点；精英敌人生命值提高25%。 | dual_drop | {"drop_chance_bonus":0.08,"elite_health_bonus":0.25} | true | — | — | {"icon_path":"res://resources/texture/collectibles/c032.tres","unique":true,"phase":3} |
| C033 | 钱袋 | 稀有 | 持有的每枚源石锭使全队攻速+0.4%，最高16%。 | ingot_attack_speed | {"attack_speed_per_ingot":0.004,"attack_speed_cap":0.16} | true | "general" | — | {"icon_path":"res://resources/texture/collectibles/c033.tres","unique":true,"phase":4} |
| C034 | 不熄余烬 | 特殊 | 全队攻击有30%概率附加法术燃烧，燃烧随敌人死亡传播给附近敌人。 | spreading_burn | {"chance":0.3,"seconds":3.0,"tick_seconds":1.0,"damage":0.5,"spread_radius":64.0,"max_seconds":6.0} | true | "boss" | — | {"icon_path":"res://resources/texture/collectibles/c034.tres","unique":true,"phase":4,"boss_id":"pompeii"} |
| C035 | 破碎面罩 | 特殊 | 碎骨榴弹命中破防敌人时有25%概率留下延时爆炸，W与弑君者攻击可提前引爆。 | secondary_explosion | {"chance":0.25,"fuse_seconds":2.0,"radius":40.0,"damage":1.5} | true | "boss" | — | {"icon_path":"res://resources/texture/collectibles/c035.tres","unique":true,"phase":4,"boss_id":"skullshatterer"} |
| C036 | 萨卡兹魔剑 | 特殊 | 主控攻击有15%概率生成魔剑；队友攻击同一目标时触发法术追击。 | sarkaz_sword | {"chance":0.15,"seconds":4.0,"damage":1.5,"speed":240.0,"cooldown":1.0} | true | "boss" | — | {"icon_path":"res://resources/texture/collectibles/c036.tres","unique":true,"phase":4,"boss_id":"sarkaz_centurion"} |
| C037 | 断旗 | 特殊 | 队伍击杀敌人有15%概率在原地留下战旗4秒，吸引附近敌人；当前主控攻击战旗范围内的敌人时，战旗发出冲击，对范围内敌人造成1点伤害（每面旗冷却2秒）。 | battle_standard | {"chance":0.15,"seconds":4.0,"radius":64.0,"damage":1.0,"cooldown":2.0} | true | "boss" | — | {"icon_path":"res://resources/texture/collectibles/c037.tres","unique":true,"phase":4,"boss_id":"sarkaz_sentinel"} |
| C038 | 黑市会员卡 | 稀有 | 商店额外提供1个更容易出现稀有商品的槽位。 | shop_membership | {"extra_slots":1} | true | "shop" | — | {"icon_path":"res://resources/texture/collectibles/c038.tres","unique":true,"phase":4} |
| C039 | 空弹匣 | 稀有 | 全队攻速提高15%，攻击力降低0.25。 | dual_attack_speed | {"attack_speed_bonus":0.15,"attack_bonus":-0.25} | true | "shop" | — | {"icon_path":"res://resources/texture/collectibles/c039.tres","unique":true,"phase":4} |
| C040 | 怀表 | 普通 | 切换主控后，新主控无敌0.6秒。 | switch_invulnerability | {"invulnerability_duration":0.6} | true | "shop" | — | {"icon_path":"res://resources/texture/collectibles/c040.tres","unique":true,"phase":4} |
| C041 | 旧式军号 | 稀有 | 三名角色在2秒内攻击同一敌人，使其受到的伤害提高10%，持续2秒。 | team_vulnerability | {"window":2.0,"seconds":2.0,"damage_bonus":0.1} | true | "shop" | — | {"icon_path":"res://resources/texture/collectibles/c041.tres","unique":true,"phase":4,"min_crisis":2} |
| C042 | 源石吊坠 | 稀有 | 全队技能冷却缩短10%，受到的法术伤害提高10%。 | dual_skill_cooldown | {"skill_cooldown_reduction":0.1,"arts_damage_taken_bonus":0.1} | true | "shop" | — | {"icon_path":"res://resources/texture/collectibles/c042.tres","unique":true,"phase":4,"min_crisis":3} |
| C043 | 保险凭证 | 普通 | 首次进入战斗房间时，全队获得0.5护盾。 | room_shield | {"room_shield":0.5} | true | "shop" | — | {"icon_path":"res://resources/texture/collectibles/c043.tres","unique":true,"phase":4} |
| C044 | 调兵密令 | 稀有 | 支援轮次间隔减少2秒。 | support_interval_reduction | {"support_interval_reduction":2} | true | "shop" | 4 | {"icon_path":"res://resources/texture/collectibles/c044.png","unique":true,"phase":5} |
| C045 | 扩编名册 | 稀有 | 每支支援小队增加1名基础兵。 | support_squad_extra_members | {"support_squad_extra_members":1} | true | "general" | 4 | {"icon_path":"res://resources/texture/collectibles/c045.png","unique":true,"phase":5} |
| C046 | 战地止血带 | 普通 | 救援倒地队友所需时间减少1秒。 | rescue_duration_reduction | {"rescue_duration_reduction":1.0} | true | "general" | — | {"icon_path":"res://resources/texture/collectibles/c046.tres","unique":true,"phase":5} |
| C047 | 应急保温毯 | 稀有 | 队友起身后的无敌时间延长1.5秒。 | revive_invulnerability_bonus | {"revive_invulnerability_bonus":1.5} | true | "general" | — | {"icon_path":"res://resources/texture/collectibles/c047.tres","unique":true,"phase":5,"min_crisis":2} |
| C048 | 未被接受的停火书 | 普通 | 敌方实体弹飞行速度降低15%。 | hostile_projectile_speed_reduction | {"hostile_projectile_speed_reduction":0.15} | true | "general" | — | {"flavor_text":"送信人没有回来，信却退回来了。","icon_path":"res://resources/texture/collectibles/c048.tres","unique":true,"phase":5} |
| C049 | 切尔诺伯格路障牌 | 普通 | 普通敌人移动速度降低10%，精英降低5%。 | enemy_move_slow | {"enemy_move_slow":0.1,"elite_move_slow":0.05} | true | "general" | — | {"flavor_text":"禁止通行。禁令背面，刻着另一条出城的路。","icon_path":"res://resources/texture/collectibles/c049.tres","unique":true,"phase":5} |
| C050 | 断裂的镣铐 | 普通 | 弑君者近战或碎骨刺刀命中未破防敌人时，施加1级破防。 | melee_initial_break | {"melee_initial_break_levels":1} | true | "general" | — | {"flavor_text":"锁已经断了，手腕上的痕迹还在。","icon_path":"res://resources/texture/collectibles/c050.tres","unique":true,"phase":5} |
| C051 | 整合运动旧调令 | 稀有 | 自然援军有7%概率额外增加一支小队。 | natural_support_duplicate | {"natural_support_duplicate_chance":0.07} | true | "general" | 4 | {"flavor_text":"没有印章。约定的地方，仍有人赶来。","icon_path":"res://resources/texture/collectibles/c051.tres","unique":true,"phase":5,"min_crisis":3} |
| C052 | 感染者互助名册 | 稀有 | 医疗道具的溢出治疗转给附近一名受伤队友。 | medkit_overflow_share | {"medkit_overflow_share_radius":96.0} | true | "general" | — | {"flavor_text":"名单上没有健康的人，只有暂时还能照顾别人的人。","icon_path":"res://resources/texture/collectibles/c052.tres","unique":true,"phase":5} |
| C053 | 乌萨斯镇暴背心 | 特殊 | 全队防御+1，移动速度降低15%。 | riot_vest | {"defense_bonus":1.0,"normal_move_multiplier":0.85} | true | "general" | — | {"flavor_text":"它保护过谁，又被谁穿着举起盾牌？","icon_path":"res://resources/texture/collectibles/c053.tres","unique":true,"phase":5,"min_crisis":2} |
| C054 | 萨卡兹改装电容 | 特殊 | 全队技能充能时间减少20%，防御-0.5。 | modified_capacitor | {"skill_cooldown_reduction":0.2,"defense_penalty":0.5} | true | "general" | — | {"flavor_text":"雇主只付一次钱，佣兵得让它多撑几场。","icon_path":"res://resources/texture/collectibles/c054.tres","unique":true,"phase":5,"min_crisis":3} |
| C055 | 佣兵改装匣 | 稀有 | 扳机过载、状态强化与穿甲弹持续时间延长50%；震荡弹伤害提高50%。 | pickup_armament | {"armament_duration_bonus":0.5,"shockwave_damage_bonus":0.5} | true | "general" | — | {"icon_path":"res://resources/texture/collectibles/c055.tres","unique":true,"phase":6} |
| C056 | 罗德岛急救挎包 | 稀有 | 应急再生、急救支援的治疗量+0.5；战术力场、协同护盾的护盾恢复量+0.5。 | pickup_medical | {"medical_pickup_bonus":0.5,"shield_pickup_bonus":0.5} | true | "general" | — | {"icon_path":"res://resources/texture/collectibles/c056.tres","unique":true,"phase":6} |
| C057 | 战术接线盘 | 稀有 | 疾行注射、滞缓力场与静默领域持续时间延长50%；紧急增援信标增加1名基础援兵；战术电池额外恢复1格技能。 | pickup_tactical | {"tactical_duration_bonus":0.5,"beacon_extra_members":1,"battery_extra_charges":1} | true | "general" | — | {"icon_path":"res://resources/texture/collectibles/c057.tres","unique":true,"phase":6,"min_crisis":3} |
| C058 | 最后的集合哨 | 特殊 | 全员倒地时，全队以1生命复活并无敌3秒，随后本藏品损坏。 | team_wipe_revive | {"team_revive_hp":1,"team_revive_invulnerability":3} | true | "general" | — | {"flavor_text":"哨声响起的时候，不许有人掉队。","icon_path":"res://resources/texture/collectibles/c058.tres","unique":true,"phase":7,"min_crisis":4} |
| C059 | 备用身份牌 | 稀有 | 主控免疫致命伤害并无敌3秒，每个房间限1次。 | controlled_lethal_guard | {"lethal_guard_invulnerability":3,"lethal_guard_per_room":1} | true | "general" | — | {"flavor_text":"这一块，还用不上。","icon_path":"res://resources/texture/collectibles/c059.tres","unique":true,"phase":7,"min_crisis":5} |
| C060 | 缝补过的担架 | 普通 | 救起倒地队友时，其恢复至1.5生命。 | rescue_revive_health | {"rescue_revive_hp":1.5} | true | "general" | — | {"flavor_text":"抬过多少人，已经数不清了。","icon_path":"res://resources/texture/collectibles/c060.tres","unique":true,"phase":7} |
| C061 | 卸甲急救包 | 特殊 | 全队生命上限和当前生命+1，护盾上限-1。 | health_shield_trade | {"max_health_bonus":1,"shield_capacity_bonus":-1,"acquire_current_hp":1} | true | "general" | — | {"flavor_text":"把挡住伤口的铁片先卸下来。","icon_path":"res://resources/texture/collectibles/c061.tres","unique":true,"phase":7,"min_crisis":2} |
| C063 | 惩戒线圈 | 稀有 | 晕眩中的敌人每秒受到1点法术伤害。 | stun_shock | {"stun_shock_damage":1,"stun_shock_interval":1} | true | "general" | — | {"flavor_text":"等电流停下，再试着站起来。","icon_path":"res://resources/texture/collectibles/c063.tres","unique":true,"phase":7,"min_crisis":2} |
| C064 | 同袍警报器 | 稀有 | 有队友倒地时，对场上所有敌人造成5点真实伤害；触发冷却10秒。 | downed_alarm | {"downed_alarm_damage":5,"downed_alarm_cooldown":10} | true | "general" | — | {"flavor_text":"不是撤退，是回头。","icon_path":"res://resources/texture/collectibles/c064.tres","unique":true,"phase":7} |
| C065 | 复写纸 | 特殊 | 获得时，复制本局上一次获得的藏品。 | copy_previous | {} | true | "general" | — | {"flavor_text":"上一页留下的压痕，也能成为新的凭据。","icon_path":"res://resources/texture/collectibles/c065.tres","unique":true,"phase":7} |
| C066 | 赤霄·鞘 | 特殊 | 全队攻击力+0.5。主控角色对敌人造成弱点伤害，取物理与法术两种结算中伤害较高的一种。 | weakpoint_damage | {"attack_bonus":0.5} | true | "boss" | — | {"flavor_text":"有人在前面挡着，剑才拔得出来。","icon_path":"res://resources/texture/collectibles/c066.tres","unique":true,"phase":4,"boss_id":"chen_hoshiguma"} |
| C067 | 快速扩容弹夹 | 特殊 | 当前主控攻速+25%。 | controlled_attack_speed | {"attack_speed_bonus":0.25} | true | "boss" | — | {"icon_path":"res://resources/texture/collectibles/c067.png","unique":true,"phase":8,"boss_id":"exusiai"} |
| C068 | 先锋光剑 | 特殊 | 当前主控攻击有15%概率附加1点法术伤害，并使敌人晕眩0.5秒。 | vanguard_blade | {"chance":0.15,"damage":1.0,"stun_seconds":0.5} | true | "boss" | — | {"icon_path":"res://resources/texture/collectibles/c068.png","unique":true,"phase":8,"boss_id":"texas"} |
| C069 | 火山灰 | 特殊 | 主控每出手10次普攻，额外发射一枚大火球：爆炸造成2.5点法术伤害并使法抗-0.5，持续3秒，原地燃烧3秒。切换主控不清空计数。 | volcanic_fireball | {"every":10,"speed":80.0,"max_distance":200.0,"fuse_radius":12.0,"blast_radius":28.0,"damage":2.5,"burn_seconds":3.0,"burn_damage":0.5,"resist_amount":0.5,"resist_seconds":3.0} | true | "boss" | — | {"icon_path":"res://resources/texture/collectibles/c069.png","unique":true,"phase":8,"boss_id":"eyjafjalla"} |
| C070 | 轻飘飘信封 | 特殊 | 当前主控攻击有15%概率使敌人浮空2.5秒：浮空期间不能移动，地面近战无法命中。 | airborne_letter | {"chance":0.15,"airborne_seconds":2.5} | true | "boss" | — | {"icon_path":"res://resources/texture/collectibles/c070.png","unique":true,"phase":8,"boss_id":"angelina"} |
| C071 | 前进号 | 特殊 | 切换主控后，新主控的移速加成在5秒内逐渐升至25%并保持。达到满速后撞到敌人时，造成等同当前攻击力的伤害并结束加速。 | forward_charge | {"seconds":5.0,"move_bonus":0.25,"reach":10.0} | true | "boss" | — | {"icon_path":"res://resources/texture/collectibles/c071.png","unique":true,"phase":4,"boss_id":"sarkaz_piercer"} |
| C072 | 狂犬疫苗 | 特殊 | 小队全员法抗+1。场上有存活的猎犬类敌人时，小队全员额外防御+1。 | hound_vaccine | {"magic_resistance_bonus":1.0,"hound_defense_bonus":1.0} | true | "boss" | — | {"icon_path":"res://resources/texture/collectibles/c072.png","unique":true,"phase":4,"boss_id":"rabid_hound_promax"} |
| C073 | 般若之角 | 特殊 | 全队防御力+1。伤害低于主控角色防御力的敌方子弹命中主控时，有50%概率免伤并反弹。 | hannya_reflection | {"defense_bonus":1.0,"reflection_chance":0.5} | true | "boss" | — | {"icon_path":"res://resources/texture/collectibles/c073.tres","unique":true,"phase":4,"boss_id":"hoshiguma"} |
| C074 | 擦净的护目镜 | 普通 | 全队受到的减速效果持续时间缩短25%。 | slow_duration | {"slow_duration_reduction":0.25} | true | — | — | {"icon_path":"res://resources/texture/collectibles/c074.tres","unique":true,"phase":4} |
| C075 | 缓冲鞋垫 | 普通 | 全队被敌人击退的距离缩短25%。 | knockback_resistance | {"knockback_distance_reduction":0.25} | true | — | — | {"icon_path":"res://resources/texture/collectibles/c075.tres","unique":true,"phase":4} |
| C076 | 防爆衬片 | 普通 | 每场战斗中，主控首次受到爆炸伤害时，伤害降低0.5。 | first_blast_guard | {"first_blast_reduction":0.5} | true | — | — | {"icon_path":"res://resources/texture/collectibles/c076.tres","unique":true,"phase":4} |
| C077 | 开口帆布包 | 普通 | 主控拾取即时道具的范围扩大25%。 | pickup_reach | {"pickup_reach_bonus":0.25} | true | — | — | {"icon_path":"res://resources/texture/collectibles/c077.tres","unique":true,"phase":4} |
| C078 | 轮值袖章 | 普通 | 主控护盾全满且有至少1点护盾时，攻击速度提高10%。 | full_shield_attack_rate | {"full_shield_attack_speed":0.1} | true | — | — | {"icon_path":"res://resources/texture/collectibles/c078.tres","unique":true,"phase":4} |
| C079 | 急救训练证 | 普通 | 每场战斗第一次手动救起队友时，施救者恢复0.5护盾。 | first_manual_rescue | {"rescue_shield":0.5} | true | — | — | {"icon_path":"res://resources/texture/collectibles/c079.tres","unique":true,"phase":4} |
| C080 | 空白收据 | 普通 | 离开一家从未消费过的商店时，获得3源石锭。每家商店限一次。 | shop_exit_income | {"shop_exit_ingots":3} | true | — | — | {"icon_path":"res://resources/texture/collectibles/c080.tres","unique":true,"phase":4} |
| C081 | 折角战报 | 普通 | 清空战斗房间时，若本场没有队员倒地，额外获得2源石锭。 | clean_clear_income | {"clean_clear_ingots":2} | true | — | — | {"icon_path":"res://resources/texture/collectibles/c081.tres","unique":true,"phase":4} |
| hot_water_kettle | 热水壶 | 普通 | 暂无实际效果。 | placeholder | {} | true | — | — | {"icon_path":"res://resources/texture/rewards/hot_water_kettle.png","unique":false,"fallback_only":true,"phase":0} |
<!-- /collectible-table -->

## 结算与实现边界

- 藏品归本局队伍，跨房及入房检查点继续保留，新局清空；正式全员倒地结束本局。C002随当前主控切换；伤害加成沿用角色既有倍率。唯一藏品不重复获得，热水壶仅池耗尽兜底。
- 正式存档局的永久解锁资格、奖励/商店/事件来源限制仍由运行时筛选；目录启用不等于无条件发放。Boss首杀解锁及掉落资格走现有流程；开发测试不代表正式资格。
- 危机门槛 `min_crisis`（0—5，缺省0）：本局危机等级低于门槛时，该藏品不进入奖励、搜刮、商店、事件交换与Boss掉落，`grant` 入账也改发热水壶；只有开发工具直接写入不受限。门槛按本局等级判断，不写永久档案，F1／F6直达沿用默认等级。现行门槛：2级 C041、C047、C053、C061、C063；3级 C018、C030、C042、C051、C054、C057；4级 C058；5级 C027、C028、C059。
- 清场效果仅战斗房结算，队伍救援后合并治疗一次。C006只增强真实治疗事件，不凭空产生治疗；C029按战斗治疗口径减半。C004在基础币（已含C028倍率与危机缩放）与据点币合计后另给一笔并向下取整，全占领特殊、清房与精英击杀不计；C014仅真实精英死亡，按出生身份防重复，先登记身份再按本局随机盐判定概率，重试不重掷；C018按结算时我方据点数。C020按房间种子保存结果，不因重开界面或继续而重掷；清场币受房间结算账本保护。
- C048只减敌方实体弹速、相应延长寿命以保持射程；发射时快照，反射恢复原速，不影响激光、落点轰炸或友弹。C049与现有外部减速取更强者，不改Boss/技能位移。C050只在真实近战伤害受理后对原未破防且仍存活目标施加一次破防。
- C051仅自然援军请求掷骰，复制本轮一支完整小队，信标不触发且不递归。C052医疗主包只算一次加成，先自疗，再在帧末转交余量给范围内缺血最多的存活队友；广域半包不再次转交，不救倒地、不转护盾。
- C053只降低正常移速，不改变翻滚与技能位移；C054沿用技能冷却加法与既有下限，防御扣减允许负数，碎骨上下台冷却排除C054。
- C055/C056/C057在独立道具副本上增强一次，广域随后按角色原规则减半。C056先提高基础治疗/护盾，C006随后加成、C029再减半；不增加清房治疗。C057信标整轮仅增加一名基础援兵，与C045每队扩编分开；电池保留已有进度并满格截断。
- 藏品统一经 `CollectibleCatalog.grant` 入账（奖励、商店、Boss掉落），登记本局获得顺序。C065 复制本件之前最后获得的一件（不含热水壶，不读上局、不复制自己，无前一件时无效果），复制品使计数+1：经全队数值汇总的参数按份数叠加，C058/C059 次数随份数增加，其余触发、倍率与概率类不重复触发；复制已损坏的 C058 得到一次新次数。
- C058 在正式全员倒地结束本局之前结算：先处理本次倒地的 C064，再全队以1生命复起并获得3秒无敌，只复活本队成员，不补护盾与技能储能；已用次数记入运行账本，换房、重试与继续游戏不恢复。事件决斗不触发 C058/C059/C064。
- C059 只保护当前主控，免疫整次致命伤害并还原受击前生命、护盾与血盾；按房间身份每份每房一次，队伍共享，切人与同房重进不刷新；先于孤注等角色保命判断，失败才倒地。C060 只作用于队友救援完成，1.5为起身基础生命，不吃治疗增益、不超上限，清场起身与 C058 仍为1血。
- C061 只改上限，获得时站立队员当前生命直接+1（非治疗事件），倒地与零血行动者不变；护盾上限沿用既有下限1，超出截断。C063 按每名敌人实际晕眩时间每满1秒结算1点法术伤害，刚晕眩不立即结算，晕眩结束清空不足1秒的进度。C064 仅在新发生倒地的瞬间触发（含主控），冷却由全队共享、换房清零，同帧多人倒地只触发一次；伤害无视防御与法抗，不算队伍攻击事件。
- C066 弱点伤害在命中时按当前主控归属判定，取物理减防与法术减抗后较高的伤害，保留攻击原本的归因。第四层Boss以整场陈／星熊用时结算掉率，并在共享血池归零时判定。
- C037 是战斗模式第二层萨卡兹哨兵（不灭旗帜）的专属掉落：首次击败最后的哨兵永久解锁，掉率按第一名哨兵出现到最后的哨兵阵亡的整场用时计算。战旗只由队伍真实击杀留下（追加伤害、支援与战旗冲击本身的击杀不算），挂在房间内、换房清除；吸引冲击半径两倍内的敌方普通单位（Boss不受吸引）。只有当前主控的队伍攻击命中战旗半径内的敌人才触发冲击，立旗的那一击不算；冲击伤害归属攻击者但不算队伍攻击事件，多面旗各自冷却。
- C071 是战斗模式第二层“冠军”穿刺手（马拉松大赛）的专属掉落：首次击败穿刺手永久解锁，掉率按穿刺手出场到阵亡的用时计算。每次真实切换主控（含主控倒地自动转交）让新主控开始冲锋，移速加成在5秒内从0线性升至25%并保持，再次切人时原主控的冲锋立即结束，三人轮切也只有一人加速。满速后迎面撞上地面敌人（移动中、朝向敌人，距离不超过敌人碰撞半径+10）时，按该队员当前普攻伤害造成一次物理伤害（计防御），迸出穿刺手的火星并结束冲锋；台上、浮空与飞行目标不算。撞击伤害归属该队员但不算队伍攻击事件；倒地、离场或换房即结束冲锋。
- C067–C070 是第五层四名干员Boss的专属掉落：首次击败对应干员永久解锁，掉率按该干员自身激活后的用时计算（集团内每名干员各自结算），本局每名干员至多一次。C067 只加当前主控攻速，切人随身份转移。C068／C070 只认当前主控的队伍攻击事件，目标命中后仍存活才判定；C068 追加法伤不算队伍攻击，晕眩与 Boss 晕眩衰减沿用既有规则。C070 浮空沿用干员Boss浮空：不能移动，仍可攻击，弑君者近战、碎骨刺刀与支援近战打不到，强化突刺可命中；Boss 浮空时长按晕眩衰减比例缩短，换房清除。C069 计数当前主控每次普攻出手（射击一次、近战起手一刀均计1次，不论命中），切人保留、换房清零；大火球数值同艾雅法拉，只伤敌方，伤害与燃烧领域归属发射者但不算队伍攻击事件。
- 背景小字由其他字段的 `flavor_text` 保存，当前不在任何界面显示。图标从 `icon_path` 引用，世界像素采样与现有 Atlas/独立图资源保持。

- C072 是战斗模式第一层卡普阿（见利忘义）的专属掉落。首次击败解锁，按Boss出场至倒地的时长结算掉率。普通猎犬、精英猎犬与卡普阿均触发防御加成，多条猎犬同时在场时仍只按疫苗份数结算。
- C073 首次击败星熊解锁。第四层在最终共享血池归零时按整场战斗用时独立判定，第五层星熊空降战按可交战时长判定。掉落随清场搜刮领取。每颗符合条件的子弹独立判定一次，触发时同时免伤与反弹。反弹以危机倍率与敌方伤害加成结算后、扣除防御或法抗前的伤害为准，子弹沿来路飞回并保留危机倍率前的弹体伤害。
- C074 对持续领域按每名队员进入时的剩余时长缩短减速，易伤仍按领域原规则。C075 缩短冲击波与冲击炮的击退，牵引照常。
- C076 在防御、闪避和免伤判定后、扣除血盾前减伤，每场战斗全队共用一次。C079 同样每场全队共用一次，仅主控亲手完成的救援计入。
- C080 购买商品、洗效果和付费刷新均算消费，免费刷新与存钱罐存取不计。C081 记录整场倒地，救起后也不恢复奖励资格。

运行时入口是 `scene/items/collectible_catalog.gd`、`scene/items/collectible_combat.gd`，角色命中与切人由既有事件钩子接入。离线表测试：`python _tools/data/test_collectible_table.py`；数值一致不代表自然游玩平衡。功能回归见 `_tools/tests/items/test_collectibles.gd`、`test_collectible_links.gd`、`test_collectible_pools.gd`、`test_collectible_boss_drops.gd`、`test_p2_collectibles.gd`、`test_pickup_collectibles.gd`、`test_survival_collectibles.gd`、`test_operator_collectibles.gd`，统一验证流程见[开发指南](development_guide.md)。

美术打包器 `_tools/assets/pack_collectible_expansion.py`、`pack_rescue_collectibles.py`、`pack_p2_collectibles.py`、`pack_pickup_collectibles.py`、`pack_survival_collectibles.py`、`pack_crisis_collectibles.py`仅处理图集/Atlas及预览报告，不生成藏品目录，避免形成第二个数值源。
