-- Git Cheat Sheet: Offline git reference: everyday commands, branching, undoing mistakes and remote work
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.gitcheat = function(on_close)
    local K = require("ktkit")
    K.reference("Git Cheat Sheet", { { name = "Git", items = {
        { "Start", "git init — new repository here\ngit clone URL — copy a repository\ngit config --global user.name \"Name\"\ngit config --global user.email you@example.com" },
        { "Everyday", "git status — what changed\ngit add FILE — stage a file (git add -p for hunks)\ngit commit -m \"message\" — record staged changes\ngit diff — unstaged changes\ngit diff --staged — staged changes\ngit log --oneline --graph — history" },
        { "Branches", "git branch — list\ngit switch -c NAME — create and switch\ngit switch NAME — switch\ngit merge NAME — merge into current\ngit rebase main — replay your commits on main\ngit branch -d NAME — delete merged branch" },
        { "Remotes", "git remote -v — list remotes\ngit fetch — download without merging\ngit pull — fetch + merge (or --rebase)\ngit push — upload\ngit push -u origin NAME — push a new branch and track it" },
        { "Undo safely", "git restore FILE — discard unstaged edits to FILE\ngit restore --staged FILE — unstage\ngit commit --amend — fix the last commit (before pushing)\ngit revert COMMIT — new commit that undoes COMMIT\ngit stash / git stash pop — shelve work in progress\ngit reflog — find 'lost' commits" },
        { "Inspect", "git show COMMIT — one commit\ngit blame FILE — who changed each line\ngit log -p FILE — history of a file\ngit log -S text — commits that added/removed text\ngit bisect — binary search for a bug" },
        { "Danger zone", "git reset --hard — throws away uncommitted work\ngit push --force — rewrites shared history (prefer --force-with-lease)\ngit clean -fd — deletes untracked files\nCheck git status first and make a backup branch: git branch backup" },
    } } }, on_close, { font_size = 26, mono = true })
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_gitcheat", is_doc_only = false }
