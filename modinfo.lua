name = "背包右键整理 (Inventory Organizer)"
description = "在背包、主物品栏或打开的箱子/冰箱/切斯特/船舱区域右键弹出快捷菜单，一键单独整理当前容器内的物品。\n\n默认整理顺序：工具（含照明/武器）→ 食物 → 可燃烧材料 → 其余物品，同时自动合并当前容器内的同类未满堆叠。\n严格隔离不同容器：整理下方主物品栏绝不影响穿戴背包，整理背包也绝不影响主物品栏或其他容器。\n\n兼容版本：饥荒本体、巨人国（RoG）、海难（SW）、哈姆雷特（Hamlet），同时兼容独立背包与整合背包模式。"
author = "fuliez"
version = "1.0.0"
forumthread = ""

-- 饥荒单机版（含 WeGame / Steam 全 DLC）固定为 API Version 6
api_version = 6

dont_starve_compatible = true
reign_of_giants_compatible = true
shipwrecked_compatible = true
hamlet_compatible = true

icon_atlas = "modicon.xml"
icon = "modicon.tex"

configuration_options =
{
    {
        name = "modifier_key",
        label = "有物品格子触发快捷键",
        options =
        {
            { description = "Alt + 右键（推荐，不与丢弃冲突）", data = "alt" },
            { description = "Shift + 右键", data = "shift" },
            { description = "Ctrl + 右键", data = "ctrl" },
            { description = "禁用（仅空格子与背景右键）", data = "none" },
        },
        default = "alt",
    },
    {
        name = "support_other_containers",
        label = "支持箱子/冰箱/切斯特/船舱",
        options =
        {
            { description = "开启（所有普通容器各自独立整理）", data = true },
            { description = "关闭（仅主物品栏与穿戴背包）", data = false },
        },
        default = true,
    },
    {
        name = "merge_stacks",
        label = "整理时自动合并同类堆叠",
        options =
        {
            { description = "开启（仅在当前容器内合并）", data = true },
            { description = "关闭（仅重排位置）", data = false },
        },
        default = true,
    },
    {
        name = "tool_scope",
        label = "「工具」类别包含范围",
        options =
        {
            { description = "工具 + 照明 + 武器（推荐）", data = "all" },
            { description = "工具 + 照明（不含纯武器）", data = "tools_and_light" },
            { description = "仅作业工具（不含照明与武器）", data = "tools_only" },
        },
        default = "all",
    },
    {
        name = "perishable_order",
        label = "同类易腐物品排序",
        options =
        {
            { description = "新鲜度低的在前（提醒先吃）", data = "low_first" },
            { description = "新鲜度高的在前", data = "high_first" },
        },
        default = "low_first",
    },
}
