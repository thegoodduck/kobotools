-- Greek Alphabet: All 24 Greek letters with names, pronunciation and where you meet them in maths and science
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.greek = function(on_close)
    local K = require("ktkit")
    local L = { { "Α α", "Alpha", "a", "angles, alpha particles" }, { "Β β", "Beta", "b", "beta decay, coefficients" }, { "Γ γ", "Gamma", "g", "gamma rays, Lorentz factor" }, { "Δ δ", "Delta", "d", "change, small quantity" },
        { "Ε ε", "Epsilon", "e (short)", "tiny quantity, permittivity" }, { "Ζ ζ", "Zeta", "z", "Riemann zeta function" }, { "Η η", "Eta", "e (long)", "efficiency, viscosity" }, { "Θ θ", "Theta", "th", "angles, temperature" },
        { "Ι ι", "Iota", "i", "'not one iota'" }, { "Κ κ", "Kappa", "k", "curvature, conductivity" }, { "Λ λ", "Lambda", "l", "wavelength, eigenvalues" }, { "Μ μ", "Mu", "m", "micro-, mean, friction" },
        { "Ν ν", "Nu", "n", "frequency" }, { "Ξ ξ", "Xi", "x (ks)", "random variables" }, { "Ο ο", "Omicron", "o (short)", "big-O notation" }, { "Π π", "Pi", "p", "3.14159…, products" },
        { "Ρ ρ", "Rho", "r", "density, correlation" }, { "Σ σ", "Sigma", "s", "sum, standard deviation" }, { "Τ τ", "Tau", "t", "torque, time constant, 2π" }, { "Υ υ", "Upsilon", "u / y", "particle physics" },
        { "Φ φ", "Phi", "ph (f)", "golden ratio, angles, flux" }, { "Χ χ", "Chi", "kh", "chi-squared test" }, { "Ψ ψ", "Psi", "ps", "wave function, psychology" }, { "Ω ω", "Omega", "o (long)", "ohms, angular velocity, the end" } }
    local G
    local sel = 1
    local function paint(bb, x, y, w, h)
        local cols, rows = 6, 4
        local cw, ch = math.floor((w - 20) / cols), math.floor((h * 0.62) / rows)
        for i, l in ipairs(L) do
            local cx, cy = x + 10 + ((i - 1) % cols) * cw, y + 10 + math.floor((i - 1) / cols) * ch
            local c = K.SEQ[(i - 1) % #K.SEQ + 1]
            K.rbox(bb, cx + 4, cy + 4, cw - 8, ch - 8, i == sel and c or K.WHITE, c, 3, 14)
            K.drawText(bb, l[1], math.floor(ch * 0.34), cx, cy + 6, cw, ch * 0.6, i == sel and K.WHITE or K.BLACK, true)
            K.drawText(bb, l[2], 18, cx, cy + ch * 0.6, cw, ch * 0.3, i == sel and K.WHITE or K.DARK)
        end
        local l = L[sel]
        local ty = y + h * 0.62 + 40
        K.drawText(bb, l[1] .. "  " .. l[2], 60, x, ty, w, 80, K.SEQ[(sel - 1) % #K.SEQ + 1], true)
        K.drawText(bb, "sounds like: " .. l[3], 28, x, ty + 90, w, 40, K.DARK)
        K.drawWrapped(bb, "Used for: " .. l[4], 28, x + 40, ty + 150, w - 80, K.BLACK)
    end
    local function tap(tx, ty)
        local cols, rows = 6, 4
        local cw, ch = math.floor((G.bw - 20) / cols), math.floor((G.bh * 0.62) / rows)
        local c, r = math.floor((tx - 10) / cw), math.floor((ty - 10) / ch)
        local i = r * cols + c + 1
        if c >= 0 and c < cols and r >= 0 and r < rows and L[i] then sel = i; G.redraw() end
    end
    G = K.game{ title = "Greek Alphabet", color = K.C.blue, paint = paint, tap = tap, on_close = on_close, rows = {
        { { text = "◀", callback = function() sel = (sel - 2) % #L + 1; G.redraw() end }, { text = "▶", callback = function() sel = sel % #L + 1; G.redraw() end },
          { text = "Quiz", callback = function() K.seed(); local i = math.random(#L); K.input("What is the name of " .. L[i][1] .. "?", "", function(t) G.set((t:lower() == L[i][2]:lower()) and ("✓ Yes, " .. L[i][2]) or ("✗ It's " .. L[i][2])); sel = i; G.redraw() end) end } } } }
    G.set("Tap a letter"); G.show()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_greek", is_doc_only = false }
