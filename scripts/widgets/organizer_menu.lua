-- ============================================================================
-- 饥荒手绘风格右键上下文菜单 Widget
-- 支持：自动屏幕边缘防溢出定位、标题显示当前目标容器、点击外部或按 ESC 关闭
-- ============================================================================

local Widget = require "widgets/widget"
local Image = require "widgets/image"
local ImageButton = require "widgets/imagebutton"
local Text = require "widgets/text"
local OrganizerSort = require "organizer_sort"

local MENU_WIDTH = 228
local HEADER_HEIGHT = 36
local BUTTON_HEIGHT = 44
local BUTTON_GAP = 6
local PAD_X = 14
local PAD_TOP = 10
local PAD_BOTTOM = 12
local SCREEN_MARGIN = 12

local MENU_ITEMS = {
    {
        mode = "smart",
        label = "智能整理",
        tip = "工具 → 穿戴 → 食物 → 可燃材料 → 其余",
    },
    {
        mode = "merge",
        label = "仅合并堆叠",
        tip = "仅合并本容器内同类未满堆叠",
    },
    {
        mode = "name",
        label = "按名称排序",
        tip = "按物品名称依次归类整理",
    },
}

local OrganizerMenu = Class(Widget, function(self, owner, config)
    Widget._ctor(self, "InventoryOrganizerMenu")
    self.owner = owner
    self.config = config or {}
    self.target_container = nil
    self.is_open = false

    -- 使用屏幕左下角绝对像素坐标，与 TheInput:GetScreenPosition() 完全一致
    self:SetHAnchor(ANCHOR_LEFT)
    self:SetVAnchor(ANCHOR_BOTTOM)

    local total_h = PAD_TOP + HEADER_HEIGHT + (#MENU_ITEMS * BUTTON_HEIGHT) + ((#MENU_ITEMS - 1) * BUTTON_GAP) + PAD_BOTTOM
    self.menu_width = MENU_WIDTH
    self.menu_height = total_h

    self.panel = self:AddChild(Widget("MenuPanel"))

    -- 外层柔和阴影
    self.shadow = self.panel:AddChild(Image("images/global.xml", "square.tex"))
    self.shadow:SetSize(MENU_WIDTH + 8, total_h + 8)
    self.shadow:SetPosition(3, -3, 0)
    self.shadow:SetTint(0, 0, 0, 0.45)
    self.shadow:SetClickable(false)

    -- 复古暗金边框
    self.border = self.panel:AddChild(Image("images/global.xml", "square.tex"))
    self.border:SetSize(MENU_WIDTH + 4, total_h + 4)
    self.border:SetTint(140 / 255, 112 / 255, 76 / 255, 0.96)

    -- 深木褐底板
    self.bg = self.panel:AddChild(Image("images/global.xml", "square.tex"))
    self.bg:SetSize(MENU_WIDTH, total_h)
    self.bg:SetTint(28 / 255, 22 / 255, 17 / 255, 0.95)

    -- 顶部标题（清晰标明当前右键的是哪个背包/容器，防止误整理）
    local top_y = total_h * 0.5
    self.title = self.panel:AddChild(Text(UIFONT, 25))
    self.title:SetColour(238 / 255, 212 / 255, 165 / 255, 1)
    self.title:SetPosition(0, top_y - PAD_TOP - HEADER_HEIGHT * 0.42, 0)
    self.title:SetRegionSize(MENU_WIDTH - PAD_X * 2, HEADER_HEIGHT)
    self.title:SetHAlign(ANCHOR_MIDDLE)
    self.title:SetVAlign(ANCHOR_MIDDLE)

    -- 标题下分割线
    self.divider = self.panel:AddChild(Image("images/global.xml", "square.tex"))
    self.divider:SetSize(MENU_WIDTH - PAD_X * 2, 2)
    self.divider:SetPosition(0, top_y - PAD_TOP - HEADER_HEIGHT + 3, 0)
    self.divider:SetTint(140 / 255, 112 / 255, 76 / 255, 0.65)
    self.divider:SetClickable(false)

    -- 创建菜单按钮（使用饥荒原生手绘按钮贴图）
    self.buttons = {}
    local first_btn_y = top_y - PAD_TOP - HEADER_HEIGHT - BUTTON_HEIGHT * 0.5 - 2
    for idx, item_def in ipairs(MENU_ITEMS) do
        local btn = self.panel:AddChild(ImageButton(
            "images/ui.xml",
            "button_long.tex",
            "button_long_over.tex",
            "button_long_disabled.tex"
        ))
        local bw, bh = btn:GetSize()
        local target_w = MENU_WIDTH - PAD_X * 2
        if bw > 0 and bh > 0 then
            btn.image:SetScale(target_w / bw, BUTTON_HEIGHT / bh, 1)
        end
        btn:SetPosition(0, first_btn_y - (idx - 1) * (BUTTON_HEIGHT + BUTTON_GAP), 0)
        btn:SetFont(BUTTONFONT)
        btn:SetText(item_def.label)
        btn:SetTextSize(26)
        btn:SetTextColour(25 / 255, 18 / 255, 12 / 255, 1)
        btn:SetTextFocusColour(0, 0, 0, 1)
        btn:SetTooltip(item_def.tip)
        btn:SetOnClick(function()
            self:ExecuteMode(item_def.mode)
        end)
        self.buttons[idx] = btn
    end

    self:Hide()
end)

function OrganizerMenu:IsMenuOpen()
    return self.is_open and self.shown
end

function OrganizerMenu:IsPointInsidePanel(x, y)
    if not self:IsMenuOpen() then
        return false
    end
    local pos = self:GetPosition()
    local scale = self:GetScale()
    local sx = (scale and scale.x) or 1
    local sy = (scale and scale.y) or 1
    local half_w = self.menu_width * 0.5 * sx + 4
    local half_h = self.menu_height * 0.5 * sy + 4
    return x >= (pos.x - half_w) and x <= (pos.x + half_w)
        and y >= (pos.y - half_h) and y <= (pos.y + half_h)
end

function OrganizerMenu:ExecuteMode(mode)
    local target = self.target_container
    self:Close()

    if target == nil then
        return
    end

    -- 校验目标容器依然有效且打开
    if not OrganizerSort.IsPlayerInventory(target) then
        if target.inst == nil or not target.inst:IsValid() or not target:IsOpen() then
            return
        end
    end

    local ok = OrganizerSort.Organize(target, mode, self.config)
    local player = GetPlayer and GetPlayer() or self.owner
    if player and player.SoundEmitter then
        if ok then
            player.SoundEmitter:PlaySound("dontstarve/HUD/click_object")
        else
            player.SoundEmitter:PlaySound("dontstarve/HUD/click_move")
        end
    elseif TheFrontEnd and TheFrontEnd.GetSound then
        TheFrontEnd:GetSound():PlaySound("dontstarve/HUD/click_move")
    end
end

function OrganizerMenu:Open(container, screen_pos)
    if container == nil then
        return
    end

    self:Close()

    self.target_container = container
    self.is_open = true

    local title_str = OrganizerSort.GetContainerTitle(container)
    self.title:SetString("整理 · " .. title_str)

    -- 根据当前 HUD 缩放比例适配菜单尺寸
    local hud_scale = (TheFrontEnd and TheFrontEnd.GetHUDScale) and TheFrontEnd:GetHUDScale() or 1
    local menu_scale = math.max(0.75, math.min(1.1, hud_scale * 0.9))
    self:SetScale(menu_scale, menu_scale, 1)

    local pos = screen_pos or TheInput:GetScreenPosition()
    local scr_w, scr_h = TheSim:GetScreenSize()
    local half_w = self.menu_width * 0.5 * menu_scale
    local half_h = self.menu_height * 0.5 * menu_scale

    -- 优先向鼠标右上方弹出（适配底部主物品栏）；靠近右边缘时自动翻到左侧
    local target_x = pos.x + half_w + 10
    if target_x + half_w + SCREEN_MARGIN > scr_w then
        target_x = pos.x - half_w - 10
    end
    local target_y = pos.y + half_h + 10
    if target_y + half_h + SCREEN_MARGIN > scr_h then
        target_y = pos.y - half_h - 10
    end

    -- 严格裁剪在屏幕可视范围内
    target_x = math.max(half_w + SCREEN_MARGIN, math.min(scr_w - half_w - SCREEN_MARGIN, target_x))
    target_y = math.max(half_h + SCREEN_MARGIN, math.min(scr_h - half_h - SCREEN_MARGIN, target_y))

    self:SetPosition(target_x, target_y, 0)
    self:MoveToFront()
    -- 保持悬浮提示文字与鼠标跟随物在菜单上方，确保按钮 Tooltip 清晰可见
    if self.owner and self.owner.HUD and self.owner.HUD.controls then
        local controls = self.owner.HUD.controls
        if controls.mousefollow and controls.mousefollow.MoveToFront then
            controls.mousefollow:MoveToFront()
        end
        if controls.hover and controls.hover.MoveToFront then
            controls.hover:MoveToFront()
        end
    end
    self:Show()
    self:StartUpdating()

    if TheFrontEnd and TheFrontEnd.GetSound then
        TheFrontEnd:GetSound():PlaySound("dontstarve/HUD/click_mouseover")
    end
end

function OrganizerMenu:Close()
    self.is_open = false
    self.target_container = nil
    self:StopUpdating()
    if self.shown then
        self:Hide()
    end
end

function OrganizerMenu:OnUpdate(dt)
    if not self.is_open then
        return
    end

    -- 屏幕切换（如打开地图/暂停页）时自动关闭
    if TheFrontEnd and self.owner and self.owner.HUD and TheFrontEnd:GetActiveScreen() ~= self.owner.HUD then
        self:Close()
        return
    end

    -- 目标容器被关闭或失效时自动关闭
    local target = self.target_container
    if target == nil then
        self:Close()
        return
    end
    if not OrganizerSort.IsPlayerInventory(target) then
        if target.inst == nil or not target.inst:IsValid() or not target:IsOpen() then
            self:Close()
            return
        end
    end
end

function OrganizerMenu:Kill()
    self:Close()
    OrganizerMenu._base.Kill(self)
end

return OrganizerMenu
