-- ============================================================================
-- 背包右键整理核心模块：分类引擎、单容器堆叠合并与原地安全重排
-- 严格遵守容器隔离：只读写目标容器自身槽位，绝不触碰装备栏、手持物品或其他容器
-- ============================================================================

local OrganizerSort = {}

-- 人类常规可食用食物类型（排除 WOOD/ROUGHAGE/ELEMENTAL/HORRIBLE/BONE/GEARS 等非人类常规食物）
local HUMAN_FOOD_TYPES = {
    MEAT = true,
    VEGGIE = true,
    INSECT = true,
    SEEDS = true,
    GENERIC = true,
    RAW = true,
    TASTY = true,
}

-- 可在篝火/火坑燃烧的燃料类型
local BURNABLE_FUEL_TYPES = {
    BURNABLE = true,
    CORK = true,
    TAR = true,
    PIGTORCH = true,
}

-- 额外作业工具 Prefab 白名单（原版未挂 tool 组件但属于随身工具）
local EXTRA_TOOL_PREFABS = {
    compass = true,
    sewing_kit = true,
    boatrepairkit = true,
    telescope = true,
    supertelescope = true,
    magnifying_glass = true,
    razor = true,
    pitchfork = true,
    fishingrod = true,
    bugnet = true,
    shears = true,
    saddlehorn = true,
    brush = true,
    featherpencil = true,
    diviningrod = true,
    cane = true,
    walkingstick = true,
    sail_stick = true,
    wind_conch = true,
    panflute = true,
    onemanband = true,
}

-- 照明工具 Prefab 白名单
local LIGHT_TOOL_PREFABS = {
    torch = true,
    lighter = true,
    lantern = true,
    bottlelantern = true,
    minerhat = true,
    molehat = true,
    candlehat = true,
    pumpkin_lantern = true,
    tarlamp = true,
    cork_bat = false,
}

-- 食物细分子序（让食物类内部也井井有条：料理/肉 > 蔬果 > 种子 > 花瓣等）
local FOOD_SUBORDER = {
    MEAT = 1,
    VEGGIE = 2,
    GENERIC = 3,
    TASTY = 3,
    RAW = 4,
    INSECT = 5,
    SEEDS = 6,
}

-- 判断容器是否是玩家主物品栏（components.inventory）
function OrganizerSort.IsPlayerInventory(container)
    return container ~= nil and container.itemslots ~= nil and container.maxslots ~= nil
end

-- 判断目标容器是否允许被整理
function OrganizerSort.CanOrganizeContainer(container, support_other_containers)
    if container == nil then
        return false
    end

    if OrganizerSort.IsPlayerInventory(container) then
        local num = container.GetNumSlots and container:GetNumSlots() or container.maxslots or 0
        return num > 1
    end

    -- Container 组件校验
    if container.slots == nil then
        return false
    end

    if container.isshelf then
        return false
    end

    if container.type == "cooker" then
        return false
    end

    if container.acceptsstacks == false then
        return false
    end

    local num = container.GetNumSlots and container:GetNumSlots() or container.numslots or 0
    if num <= 1 then
        return false
    end

    -- 如果用户只启用“主物品栏 + 穿戴背包”，则仅放行 type == "pack" 的背包类容器
    if not support_other_containers then
        return container.type == "pack"
    end

    return true
end

-- 获取当前容器的可读标题名称（用于右键菜单标题栏，避免误整理）
function OrganizerSort.GetContainerTitle(container)
    if OrganizerSort.IsPlayerInventory(container) then
        return "主物品栏"
    end

    local inst = container and container.inst
    if inst ~= nil and inst:IsValid() then
        local name = inst.GetDisplayName and inst:GetDisplayName() or nil
        if type(name) == "string" and name ~= "" then
            return name
        end
    end

    if container and container.type == "pack" then
        return "背包"
    elseif container and container.type == "boat" then
        return "船舱"
    end
    return "容器"
end

-- 判断是否为作业工具（不含纯照明与纯武器）
local function IsWorkTool(item)
    local cmp = item.components
    if cmp == nil then
        return false
    end
    if cmp.tool ~= nil
        or cmp.terraformer ~= nil
        or cmp.shaver ~= nil
        or cmp.fishingrod ~= nil
        or cmp.sewing ~= nil
        or cmp.drawingtool ~= nil
        or cmp.brush ~= nil
        or cmp.boatrepairer ~= nil
    then
        return true
    end
    if item.prefab and EXTRA_TOOL_PREFABS[item.prefab] then
        return true
    end
    return false
end

-- 判断是否为照明工具
local function IsLightTool(item)
    if item.prefab and LIGHT_TOOL_PREFABS[item.prefab] then
        return true
    end
    local cmp = item.components
    if cmp == nil then
        return false
    end
    if cmp.lighter ~= nil then
        return true
    end
    if item:HasTag("light") and cmp.equippable ~= nil then
        return true
    end
    return false
end

-- 判断是否为武器（排除普通食物/材料，仅限可装备武器或法杖/远程武器）
local function IsWeaponTool(item)
    local cmp = item.components
    if cmp == nil then
        return false
    end
    if cmp.weapon ~= nil and cmp.equippable ~= nil then
        return true
    end
    if cmp.spellcaster ~= nil and cmp.equippable ~= nil then
        return true
    end
    return false
end

-- 判断是否为人类常规食物（已通过全 DLC 源码验证：绝不误判木头/草/树枝/矿石/腐烂物）
local function IsFoodItem(item)
    local cmp = item.components
    if cmp == nil or cmp.edible == nil then
        return false
    end
    -- 排除可装备物品（例如火腿棒 hambat 带有 edible(MEAT)，实为武器）
    if cmp.equippable ~= nil then
        return false
    end
    local foodtype = cmp.edible.foodtype or "GENERIC"
    if not HUMAN_FOOD_TYPES[foodtype] then
        return false
    end
    return true
end

-- 判断是否为可燃烧材料（能投入篝火/火坑燃烧的燃料材料，排除防具与背包等装备）
local function IsBurnableMaterial(item)
    local cmp = item.components
    if cmp == nil then
        return false
    end
    -- 防具、容器背包、穿戴保暖/防雨衣物不归入可燃烧材料
    if cmp.armor ~= nil or cmp.container ~= nil or cmp.insulator ~= nil or cmp.waterproofer ~= nil then
        return false
    end
    if cmp.fuel ~= nil then
        local fueltype = cmp.fuel.fueltype or "BURNABLE"
        if BURNABLE_FUEL_TYPES[fueltype] then
            return true
        end
    end
    return false
end

-- 判断是否为穿戴类物品（护甲、头盔/帽子、衣物/护符/背包、雨伞、船只装备等）
-- 排除可堆叠的投掷消耗品（如海难/哈姆雷特的 poop 便便带有 equippable + stackable）
local function IsWearableItem(item)
    local cmp = item.components
    if cmp == nil or cmp.equippable == nil then
        return false
    end
    if cmp.stackable ~= nil then
        return false
    end
    return true
end

-- 计算物品的主分类 (1=工具, 2=穿戴, 3=食物, 4=可燃烧材料, 5=其余物品) 与类内细分子序
function OrganizerSort.ClassifyItem(item, tool_scope)
    tool_scope = tool_scope or "all"

    -- 1. 工具类（优先级最高）
    if IsWorkTool(item) then
        return 1, 1
    end
    if (tool_scope == "all" or tool_scope == "tools_and_light") and IsLightTool(item) then
        return 1, 2
    end
    if tool_scope == "all" and IsWeaponTool(item) then
        return 1, 3
    end

    -- 2. 穿戴类物品（护甲 > 头部 > 身体/护符/背包 > 手持非工具穿戴如雨伞 > 船只装备）
    if IsWearableItem(item) then
        local cmp = item.components
        local eslot = cmp.equippable.equipslot
        if cmp.armor ~= nil then
            return 2, 1
        elseif eslot == "head" then
            return 2, 2
        elseif eslot == "body" or eslot == "back" or eslot == "neck" then
            return 2, 3
        elseif eslot == "hands" then
            return 2, 4
        else
            return 2, 5
        end
    end

    -- 3. 食物类
    if IsFoodItem(item) then
        local foodtype = item.components.edible.foodtype or "GENERIC"
        local sub = FOOD_SUBORDER[foodtype] or 4
        -- 烹饪锅成品料理排在生食材前面
        if item:HasTag("preparedfood") then
            sub = 0
        elseif item.prefab == "petals" or item.prefab == "petals_evil" then
            sub = 7
        end
        return 3, sub
    end

    -- 4. 可燃烧材料类
    if IsBurnableMaterial(item) then
        -- 常用燃料按燃料值降序聚类（木板/木头/木炭 > 树枝/干草 > 其他）
        local fuelval = item.components.fuel and item.components.fuel.fuelvalue or 0
        if fuelval >= 45 then
            return 4, 1
        elseif fuelval >= 15 then
            return 4, 2
        else
            return 4, 3
        end
    end

    -- 5. 其余物品（内部按：矿石/元素 > 宝石 > 其他杂物）
    local cmp = item.components
    if cmp then
        if cmp.edible ~= nil and cmp.edible.foodtype == "ELEMENTAL" then
            return 5, 1
        elseif item:HasTag("gem") then
            return 5, 2
        end
    end
    return 5, 3
end

-- 获取物品的稳定比较辅助值：堆叠数量、耐久/新鲜度百分比、显示名称
local function GetItemSortMetrics(item, orig_slot, config)
    local stacksize = 1
    if item.components and item.components.stackable then
        stacksize = item.components.stackable:StackSize() or 1
    end

    local percent = 1
    local is_perishable = false
    if item.components then
        if item.components.perishable and item.components.perishable.GetPercent then
            percent = item.components.perishable:GetPercent() or 1
            is_perishable = true
        elseif item.components.finiteuses and item.components.finiteuses.GetPercent then
            percent = item.components.finiteuses:GetPercent() or 1
        elseif item.components.fueled and item.components.fueled.GetPercent then
            percent = item.components.fueled:GetPercent() or 1
        elseif item.components.armor and item.components.armor.GetPercent then
            percent = item.components.armor:GetPercent() or 1
        end
    end

    local cat, subcat = OrganizerSort.ClassifyItem(item, config.tool_scope)
    local display_name = ""
    if item.GetDisplayName then
        local ok, n = pcall(item.GetDisplayName, item)
        if ok and type(n) == "string" then
            display_name = n
        end
    end

    return {
        item = item,
        prefab = item.prefab or "",
        display_name = display_name,
        category = cat,
        subcategory = subcat,
        stacksize = stacksize,
        percent = percent,
        is_perishable = is_perishable,
        orig_slot = orig_slot,
    }
end

-- 严格单容器内堆叠合并（仅合并传入列表中的物品，绝不触碰任何其他容器）
local function MergeStacksInList(entries)
    local result = {}
    local open_stacks = {} -- prefab -> entry (尚未满堆的堆叠)
    local merged_any = false

    for _, entry in ipairs(entries) do
        local item = entry.item
        if item ~= nil and item:IsValid() then
            local stackable = item.components and item.components.stackable or nil
            if stackable ~= nil and item.prefab ~= nil then
                local target_entry = open_stacks[item.prefab]
                while target_entry ~= nil and item ~= nil and item:IsValid() do
                    local target_item = target_entry.item
                    if target_item == nil or not target_item:IsValid()
                        or target_item.components == nil
                        or target_item.components.stackable == nil
                        or target_item.components.stackable:IsFull()
                    then
                        open_stacks[item.prefab] = nil
                        target_entry = nil
                    else
                        -- 使用原生 Stackable:Put 合并（自动按比例稀释腐烂度与潮湿度）
                        local leftovers = target_item.components.stackable:Put(item)
                        merged_any = true
                        target_entry.stacksize = target_item.components.stackable:StackSize()
                        if target_item.components.perishable and target_item.components.perishable.GetPercent then
                            target_entry.percent = target_item.components.perishable:GetPercent() or target_entry.percent
                        end

                        if target_item.components.stackable:IsFull() then
                            open_stacks[item.prefab] = nil
                            target_entry = nil
                        end

                        if leftovers == nil or not leftovers:IsValid() then
                            item = nil
                        else
                            item = leftovers
                            entry.item = leftovers
                            entry.stacksize = leftovers.components.stackable:StackSize()
                        end
                    end
                end

                if item ~= nil and item:IsValid() then
                    table.insert(result, entry)
                    if not item.components.stackable:IsFull() then
                        open_stacks[item.prefab] = entry
                    end
                end
            else
                table.insert(result, entry)
            end
        end
    end

    return result, merged_any
end

-- 比较函数：智能整理（工具 -> 食物 -> 可燃烧材料 -> 其余）
local function MakeSmartComparator(perishable_order)
    return function(a, b)
        if a.category ~= b.category then
            return a.category < b.category
        end
        if a.subcategory ~= b.subcategory then
            return a.subcategory < b.subcategory
        end
        if a.prefab ~= b.prefab then
            return a.prefab < b.prefab
        end
        if a.stacksize ~= b.stacksize then
            return a.stacksize > b.stacksize
        end
        if a.percent ~= b.percent then
            if a.is_perishable and perishable_order == "low_first" then
                return a.percent < b.percent
            else
                return a.percent > b.percent
            end
        end
        return a.orig_slot < b.orig_slot
    end
end

-- 比较函数：按名称排序
local function MakeNameComparator(perishable_order)
    return function(a, b)
        local na = a.display_name ~= "" and a.display_name or a.prefab
        local nb = b.display_name ~= "" and b.display_name or b.prefab
        if na ~= nb then
            return na < nb
        end
        if a.prefab ~= b.prefab then
            return a.prefab < b.prefab
        end
        if a.stacksize ~= b.stacksize then
            return a.stacksize > b.stacksize
        end
        if a.percent ~= b.percent then
            if a.is_perishable and perishable_order == "low_first" then
                return a.percent < b.percent
            else
                return a.percent > b.percent
            end
        end
        return a.orig_slot < b.orig_slot
    end
end

-- 检查当前容器是否真的发生了变化（零变动时无需重刷 UI）
local function HasLayoutChanged(numslots, slot_table, sorted_entries)
    local count = #sorted_entries
    for i = 1, numslots do
        local old_item = slot_table[i]
        local new_item = i <= count and sorted_entries[i].item or nil
        if old_item ~= new_item then
            return true
        end
    end
    return false
end

-- ============================================================================
-- 核心入口：整理单个指定容器
-- mode:
--   "smart" : 默认智能整理（工具 -> 食物 -> 可燃材料 -> 其余，按配置合并堆叠）
--   "merge" : 仅合并同类堆叠并左对齐紧缩空位（保持原有大致相对顺序）
--   "name"  : 按物品名称排序（按配置合并堆叠）
-- ============================================================================
function OrganizerSort.Organize(container, mode, config)
    config = config or {}
    mode = mode or "smart"

    if not OrganizerSort.CanOrganizeContainer(container, config.support_other_containers ~= false) then
        return false, "unsupported"
    end

    local is_player_inv = OrganizerSort.IsPlayerInventory(container)
    local slot_table = is_player_inv and container.itemslots or container.slots
    local numslots = is_player_inv and container:GetNumSlots() or container:GetNumSlots()
    local owner_inst = container.inst

    if owner_inst == nil or not owner_inst:IsValid() then
        return false, "invalid_owner"
    end

    -- 1. 收集当前容器内的物品（严格限定 1..numslots）
    local entries = {}
    for slot = 1, numslots do
        local item = slot_table[slot]
        if item ~= nil and item:IsValid() then
            -- 保护商店货架物品，遇到则中止
            if item.onshelf then
                return false, "shelf_protected"
            end
            table.insert(entries, GetItemSortMetrics(item, slot, config))
        end
    end

    if #entries == 0 then
        return false, "empty"
    end

    -- 检查是否需要合并堆叠
    local do_merge = (mode == "merge") or (config.merge_stacks ~= false)
    if container.acceptsstacks == false then
        do_merge = false
    end

    -- 先检测：如果不合并堆叠，直接预排序检查是否已完全有序，避免无谓刷新
    if not do_merge then
        local preview = {}
        for i, e in ipairs(entries) do
            preview[i] = e
        end
        if mode == "smart" then
            table.sort(preview, MakeSmartComparator(config.perishable_order or "low_first"))
        elseif mode == "name" then
            table.sort(preview, MakeNameComparator(config.perishable_order or "low_first"))
        end
        if not HasLayoutChanged(numslots, slot_table, preview) then
            return false, "already_sorted"
        end
    end

    -- 2. 先清空旧槽位并通知 UI 移除旧 ItemTile（不调用 OnRemoved，避免熄灭灯笼/触发掉落或硬币刷屏音效）
    local cleared_slots = {}
    for slot = 1, numslots do
        local old_item = slot_table[slot]
        if old_item ~= nil then
            slot_table[slot] = nil
            cleared_slots[slot] = old_item
            if is_player_inv then
                owner_inst:PushEvent("itemlose", { slot = slot, item = old_item })
            else
                owner_inst:PushEvent("itemlose", { slot = slot })
            end
        end
    end

    -- 3. 在 pcall 保护下执行合并与排序，确保即使出现意外也不会丢失任何物品
    local final_entries = entries
    local ok, err = pcall(function()
        if do_merge then
            final_entries = MergeStacksInList(entries)
        end

        -- 过滤掉合并过程中已销毁的空引用
        local valid_entries = {}
        for _, entry in ipairs(final_entries) do
            if entry.item ~= nil and entry.item:IsValid() then
                if entry.item.components and entry.item.components.stackable then
                    entry.stacksize = entry.item.components.stackable:StackSize() or 1
                end
                table.insert(valid_entries, entry)
            end
        end
        final_entries = valid_entries

        if mode == "smart" then
            table.sort(final_entries, MakeSmartComparator(config.perishable_order or "low_first"))
        elseif mode == "name" then
            table.sort(final_entries, MakeNameComparator(config.perishable_order or "low_first"))
        end
        -- mode == "merge" 保持原有 orig_slot 顺序并紧凑左对齐
    end)

    if not ok then
        print("[InventoryOrganizer] Sort error, restoring items safely:", err)
        -- 安全回退：把仍然有效的实体放回各自原槽位
        for slot, old_item in pairs(cleared_slots) do
            if old_item ~= nil and old_item:IsValid() then
                slot_table[slot] = old_item
                if is_player_inv then
                    owner_inst:PushEvent("itemget", { item = old_item, slot = slot, src_pos = nil })
                else
                    owner_inst:PushEvent("itemget", { slot = slot, item = old_item, src_pos = nil, owner = owner_inst })
                end
            end
        end
        return false, "error"
    end

    -- 4. 原子化写回本容器槽位（严格 1..numslots，绝不跨容器溢出）
    local placed = {}
    local unplaced = {}

    for _, entry in ipairs(final_entries) do
        local item = entry.item
        if item ~= nil and item:IsValid() then
            -- 寻找第一个该物品允许放入的空槽位
            local target_slot = nil
            for slot = 1, numslots do
                if slot_table[slot] == nil then
                    local can_take = true
                    if not is_player_inv and container.CanTakeItemInSlot then
                        can_take = container:CanTakeItemInSlot(item, slot)
                    end
                    if can_take then
                        target_slot = slot
                        break
                    end
                end
            end

            if target_slot ~= nil then
                slot_table[target_slot] = item
                item.prevslot = target_slot
                item.prevcontainer = is_player_inv and nil or container
                placed[target_slot] = item
            else
                table.insert(unplaced, item)
            end
        end
    end

    -- 极端兜底（例如特殊槽位约束导致未能放进前序空位）：强制填入剩余空位
    for _, item in ipairs(unplaced) do
        for slot = 1, numslots do
            if slot_table[slot] == nil then
                slot_table[slot] = item
                item.prevslot = slot
                item.prevcontainer = is_player_inv and nil or container
                placed[slot] = item
                break
            end
        end
    end

    -- 5. 通知 UI 同步重建 ItemTile（src_pos = nil，无多余飞入动画，瞬间干净就位）
    for slot = 1, numslots do
        local item = placed[slot]
        if item ~= nil and item:IsValid() then
            if is_player_inv then
                owner_inst:PushEvent("itemget", { item = item, slot = slot, src_pos = nil })
            else
                owner_inst:PushEvent("itemget", { slot = slot, item = item, src_pos = nil, owner = owner_inst })
            end
        end
    end

    return true, "ok"
end

return OrganizerSort
