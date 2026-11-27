local TheInput = GLOBAL.TheInput
local TheFrontEnd = GLOBAL.TheFrontEnd
local GetPlayer = GLOBAL.GetPlayer
local CONTROL_PRIMARY = GLOBAL.CONTROL_PRIMARY
local CONTROL_ACCEPT = GLOBAL.CONTROL_ACCEPT
local CONTROL_SECONDARY = GLOBAL.CONTROL_SECONDARY
local CONTROL_CANCEL = GLOBAL.CONTROL_CANCEL
local CONTROL_PAUSE = GLOBAL.CONTROL_PAUSE
local KEY_ALT = GLOBAL.KEY_ALT
local KEY_SHIFT = GLOBAL.KEY_SHIFT
local KEY_CTRL = GLOBAL.KEY_CTRL

local OrganizerSort = GLOBAL.require("organizer_sort")
local OrganizerMenu = GLOBAL.require("widgets/organizer_menu")

-- 读取 Mod 配置项
local MODIFIER_KEY = GetModConfigData("modifier_key")
if MODIFIER_KEY == nil then
    MODIFIER_KEY = "none"
end

local SUPPORT_OTHER_CONTAINERS = GetModConfigData("support_other_containers")
if SUPPORT_OTHER_CONTAINERS == nil then
    SUPPORT_OTHER_CONTAINERS = true
end

local MERGE_STACKS = GetModConfigData("merge_stacks")
if MERGE_STACKS == nil then
    MERGE_STACKS = true
end

local TOOL_SCOPE = GetModConfigData("tool_scope") or "all"
local PERISHABLE_ORDER = GetModConfigData("perishable_order") or "low_first"

local CONFIG = {
    modifier_key = MODIFIER_KEY,
    support_other_containers = SUPPORT_OTHER_CONTAINERS,
    merge_stacks = MERGE_STACKS,
    tool_scope = TOOL_SCOPE,
    perishable_order = PERISHABLE_ORDER,
}

-- 判断当前是否按下了配置的触发修饰键（仅当用户在配置中主动开启修饰键时生效）
local function IsModifierPressed()
    if MODIFIER_KEY == "alt" then
        return TheInput:IsKeyDown(KEY_ALT)
    elseif MODIFIER_KEY == "shift" then
        return TheInput:IsKeyDown(KEY_SHIFT)
    elseif MODIFIER_KEY == "ctrl" then
        return TheInput:IsKeyDown(KEY_CTRL)
    end
    return false
end

-- 判断玩家鼠标上是否正拿着悬空物品（避免手持物品右键操作误触发）
local function HasActiveItem()
    local player = GetPlayer and GetPlayer() or nil
    if player and player.components and player.components.inventory then
        return player.components.inventory:GetActiveItem() ~= nil
    end
    return false
end

-- 严格判断一个 InvSlot 当前是否放有物品（同时校验 UI tile 与底层容器数据，防止动画期间误判为空）
local function InvSlotHasItem(slot)
    if slot == nil then
        return false
    end
    if slot.tile ~= nil and slot.tile.item ~= nil then
        return true
    end
    if slot.container ~= nil and slot.num ~= nil and slot.container.GetItemInSlot ~= nil then
        if slot.container:GetItemInSlot(slot.num) ~= nil then
            return true
        end
    end
    return false
end

-- 严格判断一个 EquipSlot / BoatEquipSlot 当前是否放有装备
local function EquipSlotHasItem(slot)
    if slot == nil then
        return false
    end
    if slot.tile ~= nil and slot.tile.item ~= nil then
        return true
    end
    if slot.equipslot ~= nil and slot.owner ~= nil and slot.owner.components and slot.owner.components.inventory then
        if slot.owner.components.inventory:GetEquippedItem(slot.equipslot) ~= nil then
            return true
        end
    end
    return false
end

-- 实时检查当前鼠标指针下最顶层的真实 HUD 控件
-- 返回：hover_widget, slot_widget, slot_has_item
local function InspectHoverHUDWidget()
    local ent = TheInput.GetHUDEntityUnderMouse and TheInput:GetHUDEntityUnderMouse() or nil
    if ent == nil or ent.widget == nil then
        return nil, nil, false
    end

    local hover_widget = ent.widget
    local cur = hover_widget
    while cur ~= nil do
        -- 命中 InvSlot（主物品栏 / 整合背包 / 独立背包 / 箱子 / 船舱格子）
        if cur.container ~= nil and cur.num ~= nil then
            return hover_widget, cur, InvSlotHasItem(cur)
        end
        -- 命中 EquipSlot / BoatEquipSlot
        if cur.equipslot ~= nil then
            return hover_widget, cur, EquipSlotHasItem(cur)
        end
        -- 命中其他带 ItemTile 的特殊格子（例如哈姆雷特 SpecialSlot）
        if cur.tile ~= nil and cur.tile.item ~= nil then
            return hover_widget, cur, true
        end
        cur = cur.parent
    end

    return hover_widget, nil, false
end

-- 检查 widget 是否是 target（或其后代）
local function IsWidgetOrDescendant(widget, target)
    if widget == nil or target == nil then
        return false
    end
    local cur = widget
    while cur ~= nil do
        if cur == target then
            return true
        end
        cur = cur.parent
    end
    return false
end

-- 在 PlayerHud 上获取或懒加载右键菜单实例（位于 HUD 顶层，不被背包/箱子遮挡）
local function GetOrCreateOrganizerMenu(owner)
    local player = owner or (GetPlayer and GetPlayer() or nil)
    if player == nil or player.HUD == nil or player.HUD.controls == nil then
        return nil
    end

    local controls = player.HUD.controls
    if controls._inventory_organizer_menu == nil then
        local menu = controls:AddChild(OrganizerMenu(player, CONFIG))
        if controls.hover and controls.hover.MoveToFront then
            controls.hover:MoveToFront()
        end
        controls._inventory_organizer_menu = menu
    end
    return controls._inventory_organizer_menu
end

-- 尝试针对指定容器弹出整理菜单
local function TryOpenOrganizerMenu(owner, container)
    if container == nil then
        return false
    end
    if not OrganizerSort.CanOrganizeContainer(container, SUPPORT_OTHER_CONTAINERS) then
        return false
    end
    if TheInput:ControllerAttached() then
        return false
    end
    local menu = GetOrCreateOrganizerMenu(owner)
    if menu == nil then
        return false
    end
    menu:Open(container, TheInput:GetScreenPosition())
    return true
end

-- ============================================================================
-- Hook 1：InvSlot（主物品栏格子、整合背包格子、独立背包格子、箱子/冰箱/切斯特/船舱格子）
-- 规则：
--   1. 右键「空格子」（且手里未拿物品）→ 弹出该格子所属容器的整理菜单
--   2. 右键「有物品的格子」→ 默认 100% 保留原版互动（吃/装备/使用/丢弃）；仅在配置开启修饰键且按下时弹菜单
-- ============================================================================
AddClassPostConstruct("widgets/invslot", function(self)
    local old_oncontrol = self.OnControl
    self.OnControl = function(slot, control, down)
        if down and control == CONTROL_SECONDARY and slot.focus and slot.container ~= nil then
            if not HasActiveItem() then
                local has_item = InvSlotHasItem(slot)
                if (not has_item) or IsModifierPressed() then
                    if TryOpenOrganizerMenu(slot.owner, slot.container) then
                        return true
                    end
                end
            end
        end
        return old_oncontrol(slot, control, down)
    end
end)

-- ============================================================================
-- Hook 2：InventoryBar（下方横栏背景空白区域与空的装备栏格子）
-- 严格防误触：
--   - 仅当鼠标真实悬停在背景（bg/bgcover）或「空的装备栏格子」上时才触发
--   - 只要鼠标下是任意有物品的格子（或焦点链不同步），一律绝不拦截，避免抢占正常物品右键互动
--   - 整合背包模式下自动区分上排主物品栏 vs 下排穿戴背包
-- ============================================================================
AddClassPostConstruct("widgets/inventorybar", function(self)
    local old_oncontrol = self.OnControl
    self.OnControl = function(inv, control, down)
        -- 先交给子控件（InvSlot / EquipSlot 等）处理
        if old_oncontrol(inv, control, down) then
            return true
        end

        if down and control == CONTROL_SECONDARY and inv.focus and not HasActiveItem() then
            local hover_widget, slot_widget, slot_has_item = InspectHoverHUDWidget()

            -- 只要鼠标下是任意有物品的格子，绝对不弹出整理菜单
            if slot_has_item then
                return false
            end

            -- 仅允许在背景板（bg / bgcover）或空的装备槽（EquipSlot）上右键触发
            local allowed = false
            if slot_widget ~= nil then
                -- 空的 EquipSlot（空的 InvSlot 已在 Hook 1 处理）
                if slot_widget.equipslot ~= nil and IsWidgetOrDescendant(slot_widget, inv) then
                    allowed = true
                end
            elseif hover_widget ~= nil then
                if IsWidgetOrDescendant(hover_widget, inv.bg) or IsWidgetOrDescendant(hover_widget, inv.bgcover) then
                    allowed = true
                end
            end

            if not allowed then
                return false
            end

            local target_container = inv.owner and inv.owner.components and inv.owner.components.inventory or nil

            -- 整合背包展开时，根据鼠标 Y 坐标判断点击在上排（主物品栏）还是下排（穿戴背包）
            -- 注：空的装备槽位于上排，始终归属主物品栏
            if slot_widget == nil
                and inv.backpack ~= nil
                and inv.backpack.components ~= nil
                and inv.backpack.components.container ~= nil
                and inv.backpackinv ~= nil
                and #inv.backpackinv > 0
                and inv.toprow ~= nil
                and inv.bottomrow ~= nil
            then
                local mouse_pos = TheInput:GetScreenPosition()
                local top_y = inv.toprow:GetWorldPosition().y
                local bottom_y = inv.bottomrow:GetWorldPosition().y
                local mid_y = (top_y + bottom_y) * 0.5
                if mouse_pos.y < mid_y then
                    target_container = inv.backpack.components.container
                end
            end

            if TryOpenOrganizerMenu(inv.owner, target_container) then
                return true
            end
        end

        return false
    end
end)

-- ============================================================================
-- Hook 3：ContainerWidget（独立背包、箱子、冰箱、切斯特、船舱的背景空白区域）
-- 严格防误触：仅当鼠标真实悬停在容器背景（bgimage / bganim）上且不在有物品格子上时触发
-- ============================================================================
AddClassPostConstruct("widgets/containerwidget", function(self)
    local old_oncontrol = self.OnControl
    self.OnControl = function(cw, control, down)
        -- 先交给子控件（InvSlot / 按钮 / 船装备槽）处理
        if old_oncontrol(cw, control, down) then
            return true
        end

        if down and control == CONTROL_SECONDARY and cw.focus and cw.isopen and not HasActiveItem() then
            local hover_widget, slot_widget, slot_has_item = InspectHoverHUDWidget()

            -- 只要鼠标下是任意有物品的格子，绝对不弹出整理菜单
            if slot_has_item then
                return false
            end

            -- 仅允许在容器背景图（bgimage / bganim）上右键触发
            local allowed = false
            if slot_widget == nil and hover_widget ~= nil then
                if IsWidgetOrDescendant(hover_widget, cw.bgimage) or IsWidgetOrDescendant(hover_widget, cw.bganim) then
                    allowed = true
                end
            end

            if not allowed then
                return false
            end

            local target_container = cw.container and cw.container.components and cw.container.components.container or nil
            if TryOpenOrganizerMenu(cw.owner, target_container) then
                return true
            end
        end

        return false
    end
end)

-- ============================================================================
-- Hook 4：PlayerHud
--   1. 菜单打开时点击外部自动关闭（左键点外部关闭并吞掉本次点击防止误走；右键点外部先关旧菜单，再交给下方继续响应新背包菜单）
--   2. 菜单打开时按 ESC（CONTROL_PAUSE / CONTROL_CANCEL）优先关闭菜单，不误弹暂停界面
-- ============================================================================
AddClassPostConstruct("screens/playerhud", function(self)
    local old_oncontrol = self.OnControl
    self.OnControl = function(hud, control, down)
        local menu = hud.controls and hud.controls._inventory_organizer_menu or nil
        if menu ~= nil and menu:IsMenuOpen() then
            -- ESC 优先关闭菜单
            if (control == CONTROL_PAUSE or control == CONTROL_CANCEL) then
                if not down then
                    menu:Close()
                end
                return true
            end

            -- 鼠标按下时检测是否点在菜单外部
            if down and (control == CONTROL_ACCEPT or control == CONTROL_PRIMARY or control == CONTROL_SECONDARY) then
                local mp = TheInput:GetScreenPosition()
                if not menu:IsPointInsidePanel(mp.x, mp.y) then
                    menu:Close()
                    if control ~= CONTROL_SECONDARY then
                        -- 左键点外部仅关闭菜单，避免角色误向点击处移动
                        return true
                    end
                    -- 右键点外部不拦截，允许一步在另一个背包/容器上弹出新菜单
                end
            end
        end
        return old_oncontrol(hud, control, down)
    end
end)
