name = "背包右键整理"
description = "在背包、主物品栏或打开的箱子/冰箱/切斯特/船舱区域右键弹出快捷菜单，一键单独整理当前容器内的物品。\n\n默认顺序：工具（含照明/武器）→ 穿戴装备 → 食物 → 可燃烧材料 → 其余物品，并自动合并本容器内同类未满堆叠。\n严格隔离不同容器：整理下方横栏绝不影响穿戴背包，整理背包也绝不影响其他地方。\n满包时可按配置的快捷键（默认 Alt+右键，不与 Shift+右键 丢弃冲突）在任意格子上弹出菜单。\n\n兼容本体 / 巨人国 / 海难 / 哈姆雷特，支持独立背包与整合背包模式。"
author = "fuliez"
version = "1.0.2"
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
        label = "满包快捷键",
        options =
        {
            { description = "Alt+右键", data = "alt" },
            { description = "Shift右键", data = "shift" },
            { description = "Ctrl+右键", data = "ctrl" },
            { description = "仅空格右键", data = "none" },
        },
        default = "alt",
    },
    {
        name = "support_other_containers",
        label = "整理箱子容器",
        options =
        {
            { description = "全部支持", data = true },
            { description = "仅背包栏", data = false },
        },
        default = true,
    },
    {
        name = "merge_stacks",
        label = "自动合并堆叠",
        options =
        {
            { description = "开启", data = true },
            { description = "关闭", data = false },
        },
        default = true,
    },
    {
        name = "tool_scope",
        label = "工具类范围",
        options =
        {
            { description = "含照明武器", data = "all" },
            { description = "含照明工具", data = "tools_and_light" },
            { description = "仅作业工具", data = "tools_only" },
        },
        default = "all",
    },
    {
        name = "perishable_order",
        label = "易腐物排序",
        options =
        {
            { description = "低新鲜优先", data = "low_first" },
            { description = "高新鲜优先", data = "high_first" },
        },
        default = "low_first",
    },
}
