-- Keyboard Shortcuts: Offline cheat sheet of everyday shortcuts for Windows, macOS, Linux desktops, browsers and text editing
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.shortcuts = function(on_close)
    local K = require("ktkit")
    K.reference("Keyboard Shortcuts", {
        { name = "Windows", items = {
            { "Essentials", "Ctrl+C / X / V — copy, cut, paste\nCtrl+Z / Y — undo, redo\nCtrl+A — select all\nCtrl+S — save\nCtrl+F — find\nCtrl+P — print\nAlt+Tab — switch windows\nAlt+F4 — close window" },
            { "Windows key", "Win — Start menu\nWin+E — File Explorer\nWin+D — show desktop\nWin+L — lock\nWin+V — clipboard history\nWin+Shift+S — screenshot snip\nWin+. — emoji panel\nWin+←/→ — snap window\nWin+Tab — task view" },
            { "System", "Ctrl+Shift+Esc — Task Manager\nCtrl+Alt+Del — security screen\nF2 — rename\nShift+Delete — delete without Recycle Bin\nWin+I — Settings" } } },
        { name = "macOS", items = {
            { "Essentials", "Cmd+C / Cmd+X / Cmd+V — copy, cut, paste\nCmd+Z / Shift+Cmd+Z — undo, redo\nCmd+A — select all\nCmd+S — save\nCmd+F — find\nCmd+Q — quit app\nCmd+W — close window\nCmd+Tab — switch apps" },
            { "Finder & system", "Cmd+Space — Spotlight\nCmd+Shift+3 / Cmd+Shift+4 / Cmd+Shift+5 — screenshots\nOpt+Cmd+Esc — force quit\nCtrl+Cmd+Q — lock screen\nCmd+⌫ — move to Trash\nSpace — Quick Look\nCmd+Shift+. — show hidden files" },
            { "Text", "Opt+← / Opt+→ — word left/right\nCmd+← / Cmd+→ — line start/end\nCmd+↑ / Cmd+↓ — document start/end\nCtrl+K — delete to end of line" } } },
        { name = "Linux (GNOME/KDE)", items = {
            { "Desktop", "Super — activities / launcher\nAlt+Tab — switch windows\nSuper+L — lock\nCtrl+Alt+T — terminal (most distros)\nPrint — screenshot\nSuper+↑ — maximise" },
            { "Terminal", "Ctrl+Shift+C / V — copy, paste\nCtrl+C — interrupt\nCtrl+D — end input / exit\nCtrl+L — clear\nCtrl+R — search history\nCtrl+A / E — line start/end\nCtrl+W — delete word\nTab — complete" } } },
        { name = "Browsers", items = {
            { "Tabs & windows", "Ctrl/Cmd++T — new tab\nCtrl/Cmd++W — close tab\nCtrl/Cmd++Shift+T — reopen closed tab\nCtrl+Tab — next tab\nCtrl/Cmd++1…8 — go to tab\nCtrl/Cmd++Shift+N — private window" },
            { "Page", "Ctrl/Cmd++L — address bar\nCtrl/Cmd++R / F5 — reload\nCtrl/Cmd++F — find\nCtrl/Cmd++ +/−/0 — zoom\nSpace / Shift+Space — page down/up\nAlt+← / Cmd+[ — back" } } },
    }, on_close, { font_size = 28 })
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_shortcuts", is_doc_only = false }
