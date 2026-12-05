// Claude Apps native launcher: layout, text rendering (stb_truetype) and hit-testing.
// Everything is drawn into an RGB canvas; the platform layer blits it (FBInk on the Kobo, PNG on the PC).
// Colours are 0xRRGGBB; categories get their own accent colours (Kaleido colour screen).
#include "ui.h"
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#define STB_TRUETYPE_IMPLEMENTATION
#include "stb_truetype.h"

static stbtt_fontinfo font_reg, font_bold;
static unsigned char *font_data[2];

static unsigned char *slurp(const char *path)
{
    FILE *f = fopen(path, "rb");
    if (!f) return NULL;
    fseek(f, 0, SEEK_END);
    long n = ftell(f);
    fseek(f, 0, SEEK_SET);
    unsigned char *b = malloc(n);
    if (b && fread(b, 1, n, f) != (size_t)n) { free(b); b = NULL; }
    fclose(f);
    return b;
}

int ui_fonts(const char *regular, const char *bold)
{
    font_data[0] = slurp(regular);
    font_data[1] = slurp(bold);
    if (!font_data[0] || !font_data[1]) return -1;
    if (!stbtt_InitFont(&font_reg, font_data[0], stbtt_GetFontOffsetForIndex(font_data[0], 0))) return -1;
    if (!stbtt_InitFont(&font_bold, font_data[1], stbtt_GetFontOffsetForIndex(font_data[1], 0))) return -1;
    return 0;
}

// --- UTF-8 ---------------------------------------------------------------------------------

static int utf8_next(const char **s)
{
    const unsigned char *p = (const unsigned char *)*s;
    int c = *p, n = 0;
    if (c < 0x80) n = 0;
    else if ((c & 0xE0) == 0xC0) { c &= 0x1F; n = 1; }
    else if ((c & 0xF0) == 0xE0) { c &= 0x0F; n = 2; }
    else if ((c & 0xF8) == 0xF0) { c &= 0x07; n = 3; }
    else { *s += 1; return '?'; }
    p++;
    for (int i = 0; i < n; i++, p++) {
        if ((*p & 0xC0) != 0x80) { *s = (const char *)p; return '?'; }
        c = (c << 6) | (*p & 0x3F);
    }
    *s = (const char *)p;
    return c;
}

// --- drawing primitives ----------------------------------------------------------------------

typedef uint32_t Col;
#define RGB(r, g, b) ((Col)(((r) << 16) | ((g) << 8) | (b)))
#define GREY(v) RGB(v, v, v)
#define WHITE GREY(255)
#define BLACK GREY(0)

static inline void put(Canvas *c, int x, int y, Col v)
{
    uint8_t *d = c->px + ((size_t)y * c->w + x) * CANVAS_BPP;
    d[0] = v >> 16; d[1] = v >> 8; d[2] = v;
}

// accent colour per category (saturated, readable as dark grey on b/w screens too)
static Col cat_color(const char *cat)
{
    if (!strcmp(cat, "Games")) return RGB(0xD0, 0x20, 0x20);
    if (!strcmp(cat, "Tools")) return RGB(0x00, 0x88, 0x88);
    if (!strcmp(cat, "Productivity")) return RGB(0x20, 0x50, 0xD0);
    if (!strcmp(cat, "Network")) return RGB(0x80, 0x30, 0xC0);
    if (!strcmp(cat, "Creative")) return RGB(0xE0, 0x70, 0x00);
    if (!strcmp(cat, "Recent")) return RGB(0xA0, 0x70, 0x00);
    if (!strcmp(cat, "Continue")) return RGB(0x18, 0x80, 0x38);
    if (!strcmp(cat, "New")) return RGB(0xD0, 0x30, 0x88);
    return RGB(0x30, 0x30, 0x30);
}
// light tint of an accent colour
static Col tint(Col c, int keep) // keep: 0..255 share of the colour
{
    int r = (c >> 16) & 255, g = (c >> 8) & 255, b = c & 255;
    return RGB(255 - (255 - r) * keep / 255, 255 - (255 - g) * keep / 255, 255 - (255 - b) * keep / 255);
}

static void fill(Canvas *c, int x, int y, int w, int h, Col v)
{
    if (x < 0) { w += x; x = 0; }
    if (y < 0) { h += y; y = 0; }
    if (x + w > c->w) w = c->w - x;
    if (y + h > c->h) h = c->h - y;
    for (int j = 0; j < h; j++)
        for (int i = 0; i < w; i++) put(c, x + i, y + j, v);
}

// Rounded rectangle: filled with `bg`, `t`-pixel border in `fg` (t = 0: no border).
static void rrect(Canvas *c, int x, int y, int w, int h, int r, int t, Col fg, Col bg)
{
    for (int j = 0; j < h; j++) {
        int yy = y + j;
        if (yy < 0 || yy >= c->h) continue;
        for (int i = 0; i < w; i++) {
            int xx = x + i;
            if (xx < 0 || xx >= c->w) continue;
            // distance into the nearest corner circle, if we're in a corner square
            int cx = i < r ? r - i : (i >= w - r ? i - (w - r - 1) : 0);
            int cy = j < r ? r - j : (j >= h - r ? j - (h - r - 1) : 0);
            int d2 = cx * cx + cy * cy;
            if (cx && cy && d2 > r * r) continue; // outside the rounded corner
            int border = i < t || j < t || i >= w - t || j >= h - t;
            if (cx && cy) {
                int ri = r - t;
                border = d2 > ri * ri;
            }
            put(c, xx, yy, border ? fg : bg);
        }
    }
}

static stbtt_fontinfo *font(int bold) { return bold ? &font_bold : &font_reg; }

static int text_w(const char *s, int px, int bold)
{
    stbtt_fontinfo *f = font(bold);
    float sc = stbtt_ScaleForPixelHeight(f, px);
    float w = 0;
    int prev = 0;
    while (*s) {
        int cp = utf8_next(&s), adv, lsb;
        if (prev) w += stbtt_GetCodepointKernAdvance(f, prev, cp) * sc;
        stbtt_GetCodepointHMetrics(f, cp, &adv, &lsb);
        w += adv * sc;
        prev = cp;
    }
    return (int)(w + 0.999f);
}

// Draw text with its baseline at y; `ink` is the text colour, blended over the canvas.
static int text(Canvas *c, int x, int y, const char *s, int px, int bold, Col ink)
{
    stbtt_fontinfo *f = font(bold);
    float sc = stbtt_ScaleForPixelHeight(f, px);
    float pen = x;
    int prev = 0;
    while (*s) {
        int cp = utf8_next(&s), adv, lsb, gw, gh, ox, oy;
        if (prev) pen += stbtt_GetCodepointKernAdvance(f, prev, cp) * sc;
        stbtt_GetCodepointHMetrics(f, cp, &adv, &lsb);
        unsigned char *g = stbtt_GetCodepointBitmap(f, sc, sc, cp, &gw, &gh, &ox, &oy);
        int gx = (int)(pen + 0.5f) + ox, gy = y + oy;
        for (int j = 0; g && j < gh; j++) {
            int yy = gy + j;
            if (yy < 0 || yy >= c->h) continue;
            for (int i = 0; i < gw; i++) {
                int xx = gx + i, a = g[j * gw + i];
                if (xx < 0 || xx >= c->w || !a) continue;
                uint8_t *d = c->px + ((size_t)yy * c->w + xx) * CANVAS_BPP;
                d[0] = (d[0] * (255 - a) + ((ink >> 16) & 255) * a) / 255;
                d[1] = (d[1] * (255 - a) + ((ink >> 8) & 255) * a) / 255;
                d[2] = (d[2] * (255 - a) + (ink & 255) * a) / 255;
            }
        }
        stbtt_FreeBitmap(g, NULL);
        pen += adv * sc;
        prev = cp;
    }
    return (int)pen - x;
}

// Copy as much of s as fits in max_w (with "…" when cut) into out.
static void fit(char *out, size_t n, const char *s, int px, int bold, int max_w)
{
    snprintf(out, n, "%s", s);
    if (text_w(out, px, bold) <= max_w) return;
    size_t len = strlen(out);
    while (len > 0) {
        do len--; while (len > 0 && (out[len] & 0xC0) == 0x80); // back up one UTF-8 char
        char tmp[256];
        snprintf(tmp, sizeof tmp, "%.*s…", (int)len, out);
        if (text_w(tmp, px, bold) <= max_w) { snprintf(out, n, "%s", tmp); return; }
    }
    out[0] = 0;
}

// Word-wrap s into up to `lines` lines of max_w; the last line is ellipsised. Returns lines used.
static int wrap(char out[][160], int lines, const char *s, int px, int max_w)
{
    int n = 0;
    while (*s && n < lines) {
        while (*s == ' ') s++;
        if (n == lines - 1) { fit(out[n++], 160, s, px, 0, max_w); break; }
        const char *best = NULL, *p = s;
        char buf[160];
        while (1) {
            const char *sp = strchr(p, ' ');
            const char *end = sp ? sp : s + strlen(s);
            snprintf(buf, sizeof buf, "%.*s", (int)(end - s), s);
            if (text_w(buf, px, 0) > max_w) break;
            best = end;
            if (!sp) break;
            p = sp + 1;
        }
        if (!best) { fit(out[n++], 160, s, px, 0, max_w); break; } // one long word
        snprintf(out[n++], 160, "%.*s", (int)(best - s), s);
        s = best;
    }
    return n;
}

// --- model -------------------------------------------------------------------------------------

static const UI *sort_ui;
static int cmp_label(const void *a, const void *b)
{
    return strcasecmp(sort_ui->apps[*(const int *)a].label, sort_ui->apps[*(const int *)b].label);
}

static int cmp_app(const void *a, const void *b)
{
    const App *x = a, *y = b;
    int c = strcmp(x->cat, y->cat);
    return c ? c : strcasecmp(x->label, y->label);
}

int ui_load(UI *ui, const char *apps_txt, int (*keep)(const char *name))
{
    memset(ui, 0, sizeof *ui);
    FILE *f = fopen(apps_txt, "r");
    if (!f) return -1;
    char line[512];
    while (fgets(line, sizeof line, f) && ui->napps < MAX_APPS) {
        if (line[0] == '#' || line[0] == '\n') continue;
        line[strcspn(line, "\r\n")] = 0;
        char *fld[5] = {0}, *p = line;
        for (int i = 0; i < 5 && p; i++) {
            fld[i] = p;
            p = strchr(p, '|');
            if (p) *p++ = 0;
        }
        if (!fld[3] || !strcmp(fld[0], "hello") || !strcmp(fld[0], "apps")) continue;
        if (keep && !keep(fld[0])) continue;
        App *a = &ui->apps[ui->napps++];
        snprintf(a->name, sizeof a->name, "%s", fld[0]);
        snprintf(a->label, sizeof a->label, "%s", fld[1]);
        snprintf(a->desc, sizeof a->desc, "%s", fld[2]);
        snprintf(a->cat, sizeof a->cat, "%s", fld[3]);
        if (fld[4] && strlen(fld[4]) == 10) snprintf(a->added, sizeof a->added, "%s", fld[4]);
    }
    fclose(f);
    qsort(ui->apps, ui->napps, sizeof(App), cmp_app);
    // Categories, biggest first, after "All".
    snprintf(ui->cats[ui->ncats++], 32, "All");
    int count[MAX_CATS] = {0};
    for (int i = 0; i < ui->napps; i++) {
        int k;
        for (k = 1; k < ui->ncats; k++)
            if (!strcmp(ui->cats[k], ui->apps[i].cat)) break;
        if (k == ui->ncats) {
            if (ui->ncats == MAX_CATS) continue;
            snprintf(ui->cats[ui->ncats++], 32, "%s", ui->apps[i].cat);
        }
        count[k]++;
    }
    for (int i = 1; i < ui->ncats; i++)
        for (int j = i + 1; j < ui->ncats; j++)
            if (count[j] > count[i]) {
                char t[32];
                int tc = count[i];
                memcpy(t, ui->cats[i], 32); memcpy(ui->cats[i], ui->cats[j], 32); memcpy(ui->cats[j], t, 32);
                count[i] = count[j]; count[j] = tc;
            }
    ui_set_cat(ui, 0);
    return ui->napps;
}

void ui_set_cat(UI *ui, int cat)
{
    if (cat < 0 || cat >= ui->ncats) cat = 0;
    ui->cat = cat;
    ui->page = 0;
    ui->index_mode = 0;
    ui->nview = 0;
    if (!strcmp(ui->cats[cat], "Recent")) {
        for (int i = 0; i < ui->nrecent; i++) ui->view[ui->nview++] = ui->recent[i];
        return;
    }
    if (!strcmp(ui->cats[cat], "Continue")) { // games in progress: recently played first, then A-Z
        static unsigned char taken[MAX_APPS];
        memset(taken, 0, sizeof taken);
        for (int i = 0; i < ui->nrecent; i++)
            if (ui->apps[ui->recent[i]].saved) { ui->view[ui->nview++] = ui->recent[i]; taken[ui->recent[i]] = 1; }
        int from = ui->nview;
        for (int i = 0; i < ui->napps; i++)
            if (ui->apps[i].saved && !taken[i]) ui->view[ui->nview++] = i;
        sort_ui = ui;
        qsort(ui->view + from, ui->nview - from, sizeof ui->view[0], cmp_label);
        return;
    }
    if (!strcmp(ui->cats[cat], "New")) { // recently added, not opened yet: A-Z
        for (int i = 0; i < ui->napps; i++) if (ui->apps[i].isnew) ui->view[ui->nview++] = i;
        sort_ui = ui;
        qsort(ui->view, ui->nview, sizeof ui->view[0], cmp_label);
        return;
    }
    for (int i = 0; i < ui->napps; i++)
        if (cat == 0 || !strcmp(ui->apps[i].cat, ui->cats[cat])) ui->view[ui->nview++] = i;
    if (cat == 0) { // "All" is alphabetical so the A-Z index works across categories
        sort_ui = ui;
        qsort(ui->view, ui->nview, sizeof ui->view[0], cmp_label);
    }
}

void ui_mark_saved(UI *ui, const char *datadir)
{
    char path[512];
    for (int i = 0; i < ui->napps; i++) {
        snprintf(path, sizeof path, "%s/%s/game.lua", datadir, ui->apps[i].name);
        FILE *f = fopen(path, "r");
        ui->apps[i].saved = f != NULL;
        if (f) { fclose(f); continue; }
        // older apps keep the game under a "game" key in state.lua
        snprintf(path, sizeof path, "%s/%s/state.lua", datadir, ui->apps[i].name);
        f = fopen(path, "r");
        if (!f) continue;
        static char buf[65536];
        size_t n = fread(buf, 1, sizeof buf - 1, f);
        fclose(f);
        buf[n] = 0;
        ui->apps[i].saved = strstr(buf, "[\"game\"] = {") != NULL;
    }
    // a "Continue" tab (after "All") when any game is in progress
    int any = 0;
    for (int i = 0; i < ui->napps; i++) any |= ui->apps[i].saved;
    if (!any || ui->ncats >= MAX_CATS || ui_find_cat(ui, "Continue") >= 0) return;
    for (int i = ui->ncats; i > 1; i--) memcpy(ui->cats[i], ui->cats[i - 1], 32);
    snprintf(ui->cats[1], 32, "Continue");
    ui->ncats++;
}

// days since 1970-01-01 of "YYYY-MM-DD" (civil calendar), or -1
static long day_number(const char *d)
{
    int y, m, dd;
    if (!d || sscanf(d, "%4d-%2d-%2d", &y, &m, &dd) != 3 || m < 1 || m > 12 || dd < 1 || dd > 31) return -1;
    y -= m <= 2;
    long era = (y >= 0 ? y : y - 399) / 400;
    long yoe = y - era * 400;
    long doy = (153 * (m + (m > 2 ? -3 : 9)) + 2) / 5 + dd - 1;
    long doe = yoe * 365 + yoe / 4 - yoe / 100 + doy;
    return era * 146097 + doe - 719468;
}

void ui_mark_new(UI *ui, const char *today, int (*opened)(const char *name))
{
    long t = day_number(today);
    int any = 0;
    for (int i = 0; i < ui->napps; i++) {
        App *a = &ui->apps[i];
        long d = a->added[0] ? day_number(a->added) : -1;
        a->isnew = t >= 0 && d >= 0 && t - d >= 0 && t - d <= NEW_DAYS && !(opened && opened(a->name));
        any |= a->isnew;
    }
    if (!any || ui->ncats >= MAX_CATS || ui_find_cat(ui, "New") >= 0) return;
    for (int i = ui->ncats; i > 1; i--) memcpy(ui->cats[i], ui->cats[i - 1], 32);
    snprintf(ui->cats[1], 32, "New");
    ui->ncats++;
}

int ui_find_cat(const UI *ui, const char *name)
{
    for (int i = 0; i < ui->ncats; i++) if (!strcmp(ui->cats[i], name)) return i;
    return -1;
}

void ui_set_recent(UI *ui, char names[][48], int n)
{
    ui->nrecent = 0;
    for (int k = 0; k < n && ui->nrecent < MAX_RECENT; k++)
        for (int i = 0; i < ui->napps; i++)
            if (!strcmp(ui->apps[i].name, names[k])) { ui->recent[ui->nrecent++] = i; break; }
    if (ui->nrecent == 0 || ui->ncats >= MAX_CATS) return;
    for (int i = 1; i < ui->ncats; i++) if (!strcmp(ui->cats[i], "Recent")) return;
    for (int i = ui->ncats; i > 1; i--) memcpy(ui->cats[i], ui->cats[i - 1], 32);
    snprintf(ui->cats[1], 32, "Recent");
    ui->ncats++;
}

// --- layout ------------------------------------------------------------------------------------

#define COLS 2
#define ROWS 6
#define PER_PAGE (COLS * ROWS)

int ui_pages(const UI *ui) { return ui->nview ? (ui->nview + PER_PAGE - 1) / PER_PAGE : 1; }

static void add_hit(UI *ui, int x, int y, int w, int h, int kind, int arg)
{
    if (ui->nhits < MAX_HITS) ui->hits[ui->nhits++] = (Hit){ x, y, w, h, kind, arg };
}

static void button(Canvas *c, int x, int y, int w, int h, const char *label, int px, int on, int enabled, Col accent)
{
    Col fg = enabled ? accent : GREY(170);
    rrect(c, x, y, w, h, h / 2 < 24 ? h / 2 : 24, 4, fg, on ? accent : WHITE);
    int tw = text_w(label, px, 1);
    text(c, x + (w - tw) / 2, y + h / 2 + px * 7 / 20, label, px, 1, on ? WHITE : fg);
}

void ui_render(UI *ui, Canvas *c)
{
    const int W = c->w, H = c->h;
    const float S = W / 1072.0f; // layout is designed for the Clara Colour's 1072x1448
#define P(v) ((int)((v) * S + 0.5f))
    const int M = P(32);
    char buf[256];

    memset(c->px, 255, (size_t)W * H * CANVAS_BPP);
    ui->nhits = 0;
    Col claude = RGB(0xD9, 0x77, 0x57); // header band
    Col acc = cat_color(ui->cats[ui->cat]);

    // Header: coloured band with title, app count, Exit.
    fill(c, 0, 0, W, P(186), claude);
    for (int k = 0; k < 5; k++) // category colour strip under the band
        fill(c, k * W / 5, P(180), W / 5 + 1, P(8), cat_color((const char *[]){ "Games", "Tools", "Productivity", "Network", "Creative" }[k]));
    text(c, M, P(108), "Claude Apps", P(68), 1, WHITE);
    snprintf(buf, sizeof buf, "%d apps · %s", ui->napps, ui->cats[ui->cat]);
    text(c, M, P(160), buf, P(30), 0, GREY(250));
    int bw = P(190), bh = P(92), bx = W - M - bw, by = P(38);
    rrect(c, bx, by, bw, bh, P(24), 4, WHITE, WHITE);
    text(c, bx + (bw - text_w("Exit", P(38), 1)) / 2, by + bh / 2 + P(38) * 7 / 20, "Exit", P(38), 1, claude);
    add_hit(ui, bx - P(16), 0, bw + P(16) + M, by + bh + P(16), HIT_EXIT, 0);

    // Category tabs: each as wide as its label (+ padding), the spare width shared out evenly;
    // the font shrinks a little when there are many tabs (Recent and Continue come and go).
    int ty = P(204), th = P(84), gap = P(12);
    int tw_total = W - 2 * M - gap * (ui->ncats - 1);
    int tx = M;
    int px = P(30), pad = P(22), lw[MAX_CATS], need = 0;
    for (;;) {
        need = 0;
        for (int i = 0; i < ui->ncats; i++) { lw[i] = text_w(ui->cats[i], px, 1) + pad; need += lw[i]; }
        if (need <= tw_total || px <= P(22)) break;
        px--;
    }
    int spare = need <= tw_total ? (tw_total - need) / ui->ncats : 0;
    for (int i = 0; i < ui->ncats; i++) {
        int tw = need <= tw_total ? lw[i] + spare : tw_total / ui->ncats;
        if (i == ui->ncats - 1 && need <= tw_total) tw = M + (W - 2 * M) - tx; // last one ends at the margin
        fit(buf, sizeof buf, ui->cats[i], px, 1, tw - P(12));
        button(c, tx, ty, tw, th, buf, px, i == ui->cat, 1, cat_color(ui->cats[i]));
        add_hit(ui, tx, ty - gap, tw, th + 2 * gap, HIT_CAT, i);
        tx += tw + gap;
    }

    // App tiles.
    int fy = H - P(140); // footer top
    int gy = ty + th + P(32), gh = fy - P(24) - gy;
    int cgap = P(20), rgap = P(18);
    int cw = (W - 2 * M - cgap * (COLS - 1)) / COLS;
    int ch = (gh - rgap * (ROWS - 1)) / ROWS;
    int first = ui->page * PER_PAGE;
    if (ui->index_mode) {
        // A-Z grid: each letter jumps to the page holding the first app starting with it
        const int LC = 6, LR = 5;
        int lw = (W - 2 * M - cgap * (LC - 1)) / LC, lh = (gh - rgap * (LR - 1)) / LR;
        text(c, M, gy - P(6), "Jump to letter", P(28), 1, acc);
        for (int L = 0; L < 26; L++) {
            int pos = -1;
            for (int i = 0; i < ui->nview; i++) {
                char ch = ui->apps[ui->view[i]].label[0];
                if (ch >= 'a' && ch <= 'z') ch -= 32;
                if (ch == 'A' + L) { pos = i; break; }
            }
            int x = M + (L % LC) * (lw + cgap), y = gy + P(20) + (L / LC) * (lh + rgap);
            char lb[2] = { (char)('A' + L), 0 };
            int on = pos >= 0 && pos / PER_PAGE == ui->page;
            button(c, x, y, lw, lh - P(10), lb, P(56), on, pos >= 0, acc);
            if (pos >= 0) add_hit(ui, x, y, lw, lh, HIT_LETTER, pos / PER_PAGE);
        }
        int x = M + (26 % LC) * (lw + cgap), y = gy + P(20) + (26 / LC) * (lh + rgap);
        button(c, x, y, lw * 2 + cgap, lh - P(10), "Close", P(40), 0, 1, acc);
        add_hit(ui, x, y, lw * 2 + cgap, lh, HIT_INDEX, 0);
    }
    for (int k = 0; !ui->index_mode && k < PER_PAGE && first + k < ui->nview; k++) {
        const App *a = &ui->apps[ui->view[first + k]];
        int x = M + (k % COLS) * (cw + cgap), y = gy + (k / COLS) * (ch + rgap);
        Col ac = cat_color(a->cat);
        rrect(c, x, y, cw, ch, P(22), 3, ac, tint(ac, 40));
        fill(c, x + P(3), y + P(18), P(12), ch - P(36), ac); // accent stripe
        int pad = P(28);
        int tagw = 0;
        if (a->saved) { // "Continue" tag in the top-right corner: a game in progress is saved
            tagw = text_w("Continue", P(24), 1) + P(28);
            rrect(c, x + cw - tagw - P(14), y + P(14), tagw, P(44), P(14), 0, ac, ac);
            text(c, x + cw - tagw - P(14) + P(14), y + P(14) + P(31), "Continue", P(24), 1, GREY(255));
            tagw += P(20);
        } else if (a->isnew) { // "New" tag: added recently, not opened yet
            Col nc = cat_color("New");
            tagw = text_w("New", P(24), 1) + P(28);
            rrect(c, x + cw - tagw - P(14), y + P(14), tagw, P(44), P(14), 0, nc, nc);
            text(c, x + cw - tagw - P(14) + P(14), y + P(14) + P(31), "New", P(24), 1, GREY(255));
            tagw += P(20);
        }
        fit(buf, sizeof buf, a->label, P(40), 1, cw - 2 * pad - tagw);
        text(c, x + pad, y + pad + P(30), buf, P(40), 1, ac);
        char lines[2][160];
        int n = wrap(lines, 2, a->desc, P(26), cw - 2 * pad);
        for (int i = 0; i < n; i++) text(c, x + pad, y + pad + P(74) + i * P(32), lines[i], P(26), 0, GREY(60));
        add_hit(ui, x, y, cw, ch, HIT_APP, ui->view[first + k]);
    }
    if (!ui->nview) text(c, M, gy + P(60), "No apps installed.", P(36), 0, GREY(90));

    // Footer: Prev, page n/m, Next.
    int pages = ui_pages(ui), fbw = P(250), fbh = P(100), fby = fy + P(10);
    button(c, M, fby, fbw, fbh, "‹ Prev", P(36), 0, ui->page > 0, acc);
    button(c, W - M - fbw, fby, fbw, fbh, "Next ›", P(36), 0, ui->page < pages - 1, acc);
    add_hit(ui, 0, fby - P(10), M + fbw + P(20), H - fby + P(10), HIT_PREV, 0);
    add_hit(ui, W - M - fbw - P(20), fby - P(10), M + fbw + P(20), H - fby + P(10), HIT_NEXT, 0);
    // the page label opens the A-Z index (vertical swipes still jump 5 pages)
    add_hit(ui, M + fbw + P(20), fby - P(10), W - 2 * (M + fbw + P(20)), fbh + P(20), HIT_INDEX, 0);
    snprintf(buf, sizeof buf, "Page %d of %d", ui->page + 1, pages);
    text(c, (W - text_w(buf, P(32), 0)) / 2, fby + fbh / 2 - P(4), buf, P(32), 0, acc);
    const char *hint = ui->index_mode ? "tap a letter" : "tap for A–Z";
    text(c, (W - text_w(hint, P(24), 0)) / 2, fby + fbh / 2 + P(30), hint, P(24), 0, GREY(120));
#undef P
}

const Hit *ui_hit(const UI *ui, int x, int y)
{
    for (int i = 0; i < ui->nhits; i++) {
        const Hit *h = &ui->hits[i];
        if (x >= h->x && x < h->x + h->w && y >= h->y && y < h->y + h->h) return h;
    }
    return NULL;
}

void ui_press(const UI *ui, Canvas *c, const Hit *h)
{
    (void)ui;
    for (int j = h->y; j < h->y + h->h && j < c->h; j++)
        for (int i = h->x; i < h->x + h->w && i < c->w; i++)
            if (j >= 0 && i >= 0) {
                uint8_t *d = c->px + ((size_t)j * c->w + i) * CANVAS_BPP;
                d[0] = 255 - d[0]; d[1] = 255 - d[1]; d[2] = 255 - d[2];
            }
}

int ui_apply(UI *ui, const Hit *h)
{
    if (!h) return UI_IGNORED;
    switch (h->kind) {
    case HIT_EXIT: return UI_EXIT;
    case HIT_APP: return UI_LAUNCH;
    case HIT_CAT:
        if (h->arg == ui->cat) return UI_IGNORED;
        ui_set_cat(ui, h->arg);
        return UI_REDRAW;
    case HIT_PREV:
        if (ui->page == 0) return UI_IGNORED;
        ui->page--;
        ui->index_mode = 0;
        return UI_REDRAW;
    case HIT_JUMP: {
        int pages = ui_pages(ui);
        if (pages <= 1) return UI_IGNORED;
        int p = ui->page + h->arg;
        if (p >= pages) p = (ui->page == pages - 1) ? 0 : pages - 1;
        if (p < 0) p = (ui->page == 0) ? pages - 1 : 0;
        ui->page = p;
        return UI_REDRAW;
    }
    case HIT_INDEX:
        if (ui->nview <= PER_PAGE && !ui->index_mode) return UI_IGNORED;
        ui->index_mode = !ui->index_mode;
        return UI_REDRAW;
    case HIT_LETTER:
        ui->page = h->arg;
        ui->index_mode = 0;
        return UI_REDRAW;
    case HIT_NEXT:
        if (ui->page >= ui_pages(ui) - 1) return UI_IGNORED;
        ui->page++;
        ui->index_mode = 0;
        return UI_REDRAW;
    }
    return UI_IGNORED;
}
