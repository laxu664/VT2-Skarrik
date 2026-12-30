-- VMF formats each localized string once. Write ordinary percent signs in source.
local function escape_label(text)
    return (text:gsub("%%", "%%%%"))
end
local function label(en, zh)
    zh = escape_label(zh)
    return {en=escape_label(en),zh=zh}
end
local labels={
    skarrik_text_language = label("Mod language / Language","模组语言 / Language"),
    skarrik_text_language_desc = label("Affects Skarrik only. Auto uses the game language if available, otherwise English. Reopen any hero menu already on screen.","只更改沙瑞克的文字。自动跟随游戏语言，其他语言显示英文。已打开的角色菜单请关闭后重新打开。"),
    skarrik_lang_auto = label("Auto (game language)","自动（跟随游戏）"),
    skarrik_lang_zh = label("Simplified Chinese","简体中文 / Chinese"),
    skarrik_lang_en = label("English","English"),
    skarrik_lang_ru = label("Русский / Russian","Русский / Russian"),
    skarrik_body_paint = label("Skarrik's warcoat","沙瑞克战袍配色"),
    skarrik_body_paint_desc = label("Choose your warcoat colour. Teammates also see it in battle.","调整沙瑞克的战袍颜色，联机时队友也能看见。"),
    skarrik_guard_paint = label("Clan Guard colours","氏族亲军配色"),
    skarrik_guard_paint_desc = label("Choose the clothing and outline colour of your Clan Guard, including reinforcements when downed. Teammates see your choice.","调整你召唤的亲军和倒地援军的衣料与轮廓颜色，联机时队友也能看见。"),
    skarrik_paint_original = label("Original","原色"),
    skarrik_paint_blood = label("Blood Red","血红"),
    skarrik_paint_iron = label("Black Iron","黑铁"),
    skarrik_paint_bone = label("Bone White","骨白"),
    skarrik_paint_plague = label("Plague Green","瘟疫绿"),
    skarrik_paint_blue = label("Deep Blue","深蓝"),
    skarrik_paint_purple = label("Purple","紫色"),
    skarrik_paint_bronze = label("Bronze","古铜"),
    skarrik_paint_pink = label("Pink","粉色"),
    skarrik_faction = label("Skaven","斯卡文鼠人"),
    skarrik_roster = label("Skaven","斯卡文鼠人"),
    skarrik_hidden_career = label("Unavailable career","职业未解锁"),
    skarrik_trophy = label("Trophy Rack","猎首战旗"),
    skarrik_trophy_progress = label("Trophy Rack","猎首战旗"),
    skarrik_critical_bleed = label("Raking Claws","血爪"),
    skarrik_critical_bleed_desc = label("Critical hits cause bleeding. All bleeds you inflict last 5s.","暴击使敌人流血。你造成的流血持续5秒。"),
    skarrik_muster = label("Clan Guard","氏族亲军"),
    skarrik_muster_desc = label("Complete team duties to unlock squads. Issue an order to summon them for 25s. Cooldown 60s. Press C to focus a target.","全队完成任务解锁亲军。发令时征召已解锁的亲军，持续25秒，冷却60秒。按 C 指挥集火。"),
    skarrik_muster_timer = label("Clan Guard","氏族亲军"),
    skarrik_duty_1 = label("Slay enemies","鼠潮集结 · 击杀敌人"),
    skarrik_duty_2 = label("Slay enemies","氏族动员 · 击杀敌人"),
    skarrik_duty_3 = label("Slay elites","强者为尊 · 击杀精英"),
    skarrik_duty_4 = label("Slay specials","铲除异己 · 击杀特感"),
    skarrik_duty_5 = label("Slay a monster","巨兽献祭 · 击杀怪物"),
    skarrik_squad_1 = label("6 Skavenslaves","征召6只奴隶鼠"),
    skarrik_squad_2 = label("30% shorter cooldown","征召冷却缩短30%"),
    skarrik_squad_3 = label("2 Plague Monks","征召2只瘟疫僧"),
    skarrik_squad_4 = label("2 Shielded Stormvermin","征召2只持盾风暴鼠"),
    skarrik_squad_5 = label("3 Stormvermin","征召3只长戟风暴鼠"),
    skarrik_forge_unavailable = label("Skarrik has no Weave loadout. The Athanor is unavailable.","沙瑞克没有织网配装，无法使用织网熔炉。"),
    skarrik_last_stand = label("Guard the Warlord","护主死士"),
    skarrik_last_stand_desc = label("Each time you are knocked down, summon 3 shielded Stormvermin for 20s. No cooldown.","每次倒地召唤3只持盾风暴鼠，持续20秒，无冷却。"),
    skarrik_gas = label("Poison Wind Immunity","毒气免疫"),
    skarrik_gas_desc = label("Immune to poison gas.","免疫毒气。"),
    skarrik_rescue_gas = label("Poison Wind Immunity / Guard the Warlord","毒气免疫·护主死士"),
    skarrik_rescue_gas_desc = label("Immune to poison gas. Each knockdown summons 3 shielded Stormvermin for 20s. No cooldown.","免疫毒气。每次倒地召唤3只持盾风暴鼠，持续20秒，无冷却。"),
    skarrik_mute_voice = label("Mute Skarrik's voice","关闭沙瑞克语音"),
    skarrik_mute_voice_desc = label("Mute playable Skarrik's speech and battle cries on this device. Weapon and ability sounds stay on.","只在本机关闭可玩角色沙瑞克的台词和战斗喊声。保留武器和技能音效。"),
    skarrik_swap_weapons = label("Swap weapon slots","互换武器栏位"),
    skarrik_swap_weapons_desc = label("Slot 1: paired blades. Slot 2: halberd. Applies in the Keep with a melee weapon drawn. Active expeditions keep their loadout.","开启后，1号位为双刀，2号位为长戟。在据点持近战武器时生效，当前远征的装备保持不变。"),
    skarrik_halberd_trait = label("Halberd trait","长戟特性"),
    skarrik_blades_trait = label("Paired blades trait","双刀特性"),
    skarrik_trait_note = label("Choose one trait per weapon. Changes apply in the Keep. Chaos Wastes weapons keep their expedition traits.","每把武器可选一项，在据点生效。混沌荒原使用远征中获得的特性。"),
    skarrik_halberd_property_1 = label("Halberd property 1","长戟属性 1"),
    skarrik_halberd_property_2 = label("Halberd property 2","长戟属性 2"),
    skarrik_blades_property_1 = label("Paired blades property 1","双刀属性 1"),
    skarrik_blades_property_2 = label("Paired blades property 2","双刀属性 2"),
    skarrik_property_note = label("Choose up to two properties at maximum strength. Duplicates and competing faction bonuses clear the other slot. Applies when idle in the Keep. Chaos Wastes weapons keep their own properties.","每把武器可选两条满值属性。重复属性或两种阵营加成冲突时，保留最后选择。在据点空闲时生效，混沌荒原沿用远征属性。"),
    skarrik_property_none = label("None","无属性"),
    skarrik_property_attack_speed = label("Attack speed +5%","攻击速度 +5%"),
    skarrik_property_crit_chance = label("Crit chance +5%","暴击几率 +5%"),
    skarrik_property_crit_boost = label("Crit power +20%","暴击威力 +20%"),
    skarrik_property_stamina = label("Stamina +2","体力 +2"),
    skarrik_property_block_cost = label("Block cost -30%","格挡消耗 -30%"),
    skarrik_property_push_block_arc = label("Push/block angle +30%","推搡与格挡角度 +30%"),
    skarrik_property_power_vs_skaven = label("Power vs Skaven +10%","对斯卡文战力 +10%"),
    skarrik_property_power_vs_chaos = label("Power vs Chaos +10%","对混沌战力 +10%"),
    skarrik_trait_none = label("None","无特性"),
    skarrik_trait_swift = label("Swift Slaying","迅捷杀戮（暴击加攻速）"),
    skarrik_trait_parry = label("Parry","招架（适时格挡）"),
    skarrik_trait_push = label("Opportunist","机会主义者（反推）"),
    skarrik_trait_block = label("Off Balance","失去平衡（格挡易伤）"),
    skarrik_trait_cooldown = label("Resourceful Combatant","足智多谋的战斗者（暴击回能）"),
    skarrik_trait_assist = label("Heroic Intervention","英勇干预（援助队友）"),
    skarrik_order_key = label("Issue order instantly","一键发令"),
    skarrik_order_key_desc = label("Spend 1 trophy to issue or refresh an order without changing weapons. Bind a key other than Career Skill.","消耗1枚首级，立即发令或刷新军令，不切换武器。请与职业技能分开绑键。"),
    skarrik_focus_key = label("Order guards to focus target","命令亲军集火"),
    skarrik_war_order = label("Warlord’s Edict","猎首军令"),
    skarrik_trophy_desc = label("Team kills build trophy progress. Gain 1 trophy at 100%. Base limit 3. With 3 or more trophies, gain 10% movement speed, attack speed and power.","全队击杀敌人可累积首级进度。每满100%获得1枚首级，基础上限为3枚。持有至少3枚首级时，移动速度、攻击速度和战力各提高10%。"),
    skarrik_warlord = label("Skarrik Spinemanglr","沙瑞克·碎脊者"),
    skarrik_halberd = label("Skarrik's Halberd","碎脊长戟"),
    skarrik_halberd_desc = label("Weapon Special spins, damaging and staggering enemies within 4.25m, including bosses. Both weapons share an 8s cooldown.","旋风斩（默认 V）伤害并踉跄4.25米内的敌人，包括怪物和领主。两把武器共用8秒冷却。"),
    skarrik_blades = label("Skarrik's Paired Blades","军阀双刀"),
    skarrik_blades_desc = label("Chain 4 light strikes. Hold Attack after a push to thrust.\nWeapon Special spins, damaging and staggering enemies within 4.25m, including bosses. Both weapons share an 8s cooldown.","轻击可连斩4次。推击后按住攻击键突刺。\n旋风斩（默认 V）伤害并踉跄4.25米内的敌人，包括怪物和领主。两把武器共用8秒冷却。"),
    skarrik_spike_name = label("Headtaker’s Spike","猎首尖桩"),
    skarrik_spike_desc = label("Tap F to equip a spear. Each throw costs 25% of the ability bar.\nHold F to spend 1 trophy and issue an order for 8s. Melee attacks deal 3x damage. Spears deal 2x damage and pierce armour and enemies.","短按 F 使用投矛，每次投掷消耗25%技能能量。\n长按 F 消耗1枚首级，发动持续8秒的军令。军令期间，近战伤害变为3倍，投矛伤害变为2倍，并可穿透护甲和敌人。"),
    skarrik_desc = label("Collect trophies to empower melee attacks and throws. Complete duties to muster your guard. Immune to poison gas.","收集首级，发令强化近战和投矛。完成任务，发令征召亲军。免疫毒气。"),
}

local russian={
    skarrik_text_language="Язык мода / Language",
    skarrik_text_language_desc="Язык текстов Скаррика. В режиме «Авто» используется язык игры, а если перевода нет — английский. Чтобы обновить открытое меню героя, закройте его и откройте снова.",
    skarrik_lang_auto="Авто (язык игры)",
    skarrik_lang_zh="Китайский / Chinese",
    skarrik_lang_en="English",
    skarrik_lang_ru="Русский / Russian",
    skarrik_body_paint="Цвет одежды Скаррика",
    skarrik_body_paint_desc="Выберите цвет одежды Скаррика. Союзники тоже увидят его в бою.",
    skarrik_guard_paint="Цвет клановой гвардии",
    skarrik_guard_paint_desc="Цвет одежды и контуров гвардии, в том числе отряда, который приходит на помощь, когда вас сбивают с ног. Цвет виден союзникам.",
    skarrik_paint_original="Исходный",
    skarrik_paint_blood="Кровавый",
    skarrik_paint_iron="Чёрное железо",
    skarrik_paint_bone="Белая кость",
    skarrik_paint_plague="Чумная зелень",
    skarrik_paint_blue="Тёмно-синий",
    skarrik_paint_purple="Пурпурный",
    skarrik_paint_bronze="Бронзовый",
    skarrik_paint_pink="Розовый",
    skarrik_faction="Скавены",
    skarrik_roster="Скавены",
    skarrik_hidden_career="Карьера недоступна",
    skarrik_trophy="Знамя трофеев",
    skarrik_trophy_progress="Знамя трофеев",
    skarrik_critical_bleed="Кровавые когти",
    skarrik_critical_bleed_desc="Критические удары вызывают кровотечение. Ваши кровотечения длятся 5 с.",
    skarrik_muster="Клановая гвардия",
    skarrik_muster_desc="Задания группы открывают отряды. Приказ призывает их на 25 с раз в 60 с. C — указать цель.",
    skarrik_muster_timer="Клановая гвардия",
    skarrik_duty_1="Зов стаи · Убить врагов",
    skarrik_duty_2="Сбор клана · Убить врагов",
    skarrik_duty_3="Право силы · Убить элиту",
    skarrik_duty_4="Чистка · Убить особых врагов",
    skarrik_duty_5="Жертва · Убить чудовище",
    skarrik_squad_1="6 скавенов-рабов",
    skarrik_squad_2="Перезарядка призыва -30%",
    skarrik_squad_3="2 чумных монаха",
    skarrik_squad_4="2 штормокрыса со щитами",
    skarrik_squad_5="3 штормокрыса с алебардами",
    skarrik_forge_unavailable="У Скаррика нет снаряжения для Сплетений. Атанор недоступен.",
    skarrik_last_stand="Защита военачальника",
    skarrik_last_stand_desc="Вас сбили с ног — на 20 с приходят 3 штормокрыса со щитами. Без перезарядки.",
    skarrik_gas="Иммунитет к яду",
    skarrik_gas_desc="Ядовитый газ вам не вредит.",
    skarrik_rescue_gas="Иммунитет к яду и защита военачальника",
    skarrik_rescue_gas_desc="Вы невосприимчивы к ядовитому газу. Каждый раз, когда вас сбивают с ног, на 20 сек. появляются 3 штормокрыса со щитами. Без перезарядки.",
    skarrik_mute_voice="Отключить голос Скаррика",
    skarrik_mute_voice_desc="Только у вас отключает реплики и боевые крики Скаррика в роли героя. Звуки оружия и способностей сохраняются.",
    skarrik_swap_weapons="Поменять оружие местами",
    skarrik_swap_weapons_desc="В первом слоте — парные клинки, во втором — алебарда. Применяется в крепости с оружием ближнего боя в руках. Текущая экспедиция не изменится.",
    skarrik_halberd_trait="Свойство алебарды",
    skarrik_blades_trait="Свойство парных клинков",
    skarrik_trait_note="Выберите по одному свойству для каждого оружия. Изменения вступают в силу в крепости. В Пустошах Хаоса действуют свойства, полученные в экспедиции.",
    skarrik_halberd_property_1="Параметр алебарды 1",
    skarrik_halberd_property_2="Параметр алебарды 2",
    skarrik_blades_property_1="Параметр клинков 1",
    skarrik_blades_property_2="Параметр клинков 2",
    skarrik_property_note="До двух параметров с максимальными значениями. При повторе или выборе двух бонусов против фракций остаётся последний выбор. Действует после выхода из боя в крепости. Не влияет на оружие экспедиции.",
    skarrik_property_none="Без параметра",
    skarrik_property_attack_speed="Скорость атаки +5%",
    skarrik_property_crit_chance="Шанс крит. удара +5%",
    skarrik_property_crit_boost="Сила крит. удара +20%",
    skarrik_property_stamina="Выносливость +2",
    skarrik_property_block_cost="Затраты на блок -30%",
    skarrik_property_push_block_arc="Угол толчка и блока +30%",
    skarrik_property_power_vs_skaven="Мощь против скавенов +10%",
    skarrik_property_power_vs_chaos="Мощь против Хаоса +10%",
    skarrik_trait_none="Без свойства",
    skarrik_trait_swift="Быстрое истребление",
    skarrik_trait_parry="Парирование",
    skarrik_trait_push="Готовность к удару",
    skarrik_trait_block="Вывод из равновесия",
    skarrik_trait_cooldown="Находчивый боец",
    skarrik_trait_assist="Героическое вмешательство",
    skarrik_order_key="Отдать приказ сразу",
    skarrik_order_key_desc="Потратьте 1 трофей, чтобы отдать или обновить приказ без смены оружия. Назначьте клавишу, отличную от клавиши навыка карьеры.",
    skarrik_focus_key="Приказать гвардии атаковать цель",
    skarrik_war_order="Приказ военачальника",
    skarrik_trophy_desc="Убийства группы заполняют шкалу. 100% = 1 трофей (до 3). При 3+ трофеях +10% к скорости движения, атаки и мощи.",
    skarrik_warlord="Скаррик Хребтолом",
    skarrik_halberd="Алебарда Скаррика",
    skarrik_halberd_desc="Вихрь (V) наносит урон и ошеломляет всех врагов в радиусе 4,25 м, включая чудовищ и лордов. Общая перезарядка — 8 сек.",
    skarrik_blades="Парные клинки Скаррика",
    skarrik_blades_desc="Серия из 4 лёгких ударов. После толчка удерживайте кнопку атаки для выпада.\nВихрь (V) наносит урон и ошеломляет всех врагов в радиусе 4,25 м, включая чудовищ и лордов. Общая перезарядка — 8 сек.",
    skarrik_spike_name="Копьё охотника",
    skarrik_spike_desc="F — взять копьё. Бросок стоит 25% заряда.\nЗажмите F для приказа (1 трофей, 8 с). Урон вблизи x3, копьём x2. Копьё пробивает броню и врагов.",
    skarrik_desc="Собирайте трофеи и отдавайте приказы, чтобы усилить удары и броски копья. Выполняйте задания для призыва гвардии. Вы невосприимчивы к ядовитому газу.",
}
local ru_talents={
    {
        {"Жажда крови","Убийства в ближнем бою дают временное здоровье. Количество зависит от типа врага."},
        {"Награда за голову","Каждый полученный трофей даёт 10 ед. временного здоровья."},
        {"Кровопийца","Нанося урон истекающему кровью врагу, вы получаете 1 ед. временного здоровья."},
    },{
        {"Рваные раны","Любой нанесённый вами урон вызывает кровотечение."},
        {"Смертельный удар","При каждом попадании и каждом срабатывании кровотечения есть очень малый шанс мгновенно убить врага."},
        {"Азарт охоты","Каждый трофей повышает скорость передвижения и атаки на 5%."},
    },{
        {"Вспарывание","Попадание сильным ударом вызывает кровотечение и немедленно наносит урон от него 3 раза."},
        {"Власть клана","На каждой карте вы получаете дополнительное задание клановой гвардии."},
        {"Не упускать добычу","Пока действует приказ, каждое ваше убийство элитного или особого врага продлевает его на 2 сек., но не более чем на 6 сек. за приказ."},
    },{
        {"Кровопотеря","Истекающие кровью враги наносят вам на 60% меньше урона."},
        {"Открытые раны","Вызванное вами кровотечение длится 10 сек."},
        {"Прорыв строя","При попадании копьё с силой отбрасывает врагов в пределах 2 м от траектории полёта и вызывает у них кровотечение."},
    },{
        {"Добить слабых","Вы наносите на 50% больше урона врагам, у которых осталось меньше половины здоровья."},
        {"Охота на элиту","Убийство элитного или особого врага в ближнем бою даёт 1 дополнительный трофей. Предел трофеев увеличен до 4."},
        {"Элитная гвардия","Призванная вами клановая гвардия наносит на 50% больше урона."},
    },{
        {"Кровавый взрыв","Попадание копьём в истекающего кровью врага вызывает взрыв радиусом 3 м. Задетые взрывом враги начинают истекать кровью."},
        {"Неустанная охота","Каждый враг, поражённый брошенным копьём, восстанавливает 4% заряда навыка."},
        {"Тройная охота","Вы бросаете сразу 3 копья. Каждое наносит полный урон."},
    },
}
local mod=get_mod("skarrik")
for row,columns in ipairs(mod:dofile("scripts/mods/skarrik/talent_list")) do
    for col,spec in ipairs(columns) do
        local key="skarrik_warlord_t"..row.."_"..col
        labels[key]=label(spec.en,spec.zh)
        labels[key.."_desc"]=label(spec.desc,spec.cn)
        local ru=ru_talents[row][col]
        russian[key],russian[key.."_desc"]=ru[1],ru[2]
    end
end
local zh_keys={"zh","zh-cn","zh_cn","schinese","cn","zh-tw","zh_tw","tchinese","zh-hans","zh-hant"}
local ru_keys={"ru","ru-ru","ru_ru","russian","ru-RU"}
local ru_owned=mod.sk_russian_strings or {}
mod.sk_russian_strings=ru_owned
local function own(s)
    if s:find("[\208\209][\128-\191]") then
        ru_owned[s]=true
        for line in s:gmatch("[^\n]+") do ru_owned[line]=true end
    end
end
-- VMF holds this exact table. Swap translations in place, leaving the
-- source tables intact so repeated switches never re-escape percentages.
local result={}
for id,row in pairs(labels) do
    local ru=russian[id] or row.en
    own(ru)
    row.ru=escape_label(ru)
    result[id]={}
end
function mod.sk_apply_language()
    local choice=mod.get and mod:get("skarrik_text_language")
    if choice~="zh" and choice~="en" and choice~="ru" then choice="auto" end
    for id,row in pairs(labels) do
        local text=result[id]
        local override=row[choice]
        text.en=override or row.en
        for _,key in ipairs(zh_keys) do text[key]=override or row.zh end
        for _,key in ipairs(ru_keys) do text[key]=override or row.ru end
    end
    mod.sk_language_revision=(mod.sk_language_revision or 0)+1
end
mod.sk_apply_language()
return result
