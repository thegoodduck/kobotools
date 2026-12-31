// Claude Apps native launcher (kt-home 2): layout, text rendering (stb_truetype, cached glyphs),
// vector icons and hit-testing. Everything is drawn into an RGB canvas; the platform layer blits
// it (FBInk on the Kobo, PNG on the PC). Colours are 0xRRGGBB; categories get their own accent
// colours (Kaleido colour screen), and every theme still reads well on black-and-white panels.
#include "ui.h"
#include <ctype.h>
#include <dirent.h>
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <strings.h>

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
    unsigned char *b = n > 0 ? malloc(n) : NULL;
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

// --- colours and themes ----------------------------------------------------------------------

typedef uint32_t Col;
#define RGB(r, g, b) ((Col)(((r) << 16) | ((g) << 8) | (b)))
#define GREY(v) RGB(v, v, v)
#define WHITE GREY(255)
#define BLACK GREY(0)

// light tint of a colour (keep: 0..255 share of the colour, the rest white)
static Col tint(Col c, int keep)
{
    int r = (c >> 16) & 255, g = (c >> 8) & 255, b = c & 255;
    return RGB(255 - (255 - r) * keep / 255, 255 - (255 - g) * keep / 255, 255 - (255 - b) * keep / 255);
}
// dark shade of a colour (keep: 0..255 share of the colour, the rest black)
static Col shade(Col c, int keep)
{
    return RGB(((c >> 16) & 255) * keep / 255, ((c >> 8) & 255) * keep / 255, (c & 255) * keep / 255);
}
static int luma(Col c) { return (((c >> 16) & 255) * 299 + ((c >> 8) & 255) * 587 + (c & 255) * 114) / 1000; }

typedef struct {
    const char *name;
    Col bar, bar_ink;     // status bar
    Col head, head_ink;   // header band
    Col bg, ink, sub;     // page background, text, secondary text
    Col card, line;       // neutral card fill and outlines
    int night, mono;      // dark page; accents become greys
} Theme;

static const Theme themes[NTHEMES] = {
    { "Claude", GREY(20), WHITE, RGB(0xD9, 0x77, 0x57), WHITE, WHITE, GREY(20), GREY(90), GREY(246), GREY(200), 0, 0 },
    { "Ocean", RGB(0x0B, 0x25, 0x3A), WHITE, RGB(0x1F, 0x5F, 0x8B), WHITE, WHITE, GREY(20), GREY(90), RGB(0xF0, 0xF6, 0xFA), RGB(0xB8, 0xCC, 0xDA), 0, 0 },
    { "Forest", RGB(0x14, 0x2A, 0x18), WHITE, RGB(0x2E, 0x6B, 0x3A), WHITE, WHITE, GREY(20), GREY(90), RGB(0xF2, 0xF7, 0xF0), RGB(0xBD, 0xD3, 0xBF), 0, 0 },
    { "Ink", BLACK, WHITE, BLACK, WHITE, WHITE, BLACK, GREY(70), WHITE, BLACK, 0, 1 },
    { "Night", BLACK, GREY(230), GREY(28), WHITE, GREY(8), GREY(235), GREY(170), GREY(30), GREY(80), 1, 0 },
};
static const Theme *T = &themes[0];

const char *ui_theme_name(int t) { return t >= 0 && t < NTHEMES ? themes[t].name : "?"; }
const char *ui_layout_name(int l)
{
    static const char *n[NLAYOUTS] = { "Cards", "Grid", "List", "Compact" };
    return l >= 0 && l < NLAYOUTS ? n[l] : "?";
}

// accent colour per category (saturated, readable as dark grey on b/w screens too)
static Col cat_color_raw(const char *cat)
{
    if (!strcmp(cat, "Games")) return RGB(0xD0, 0x20, 0x20);
    if (!strcmp(cat, "Tools")) return RGB(0x00, 0x88, 0x88);
    if (!strcmp(cat, "Productivity")) return RGB(0x20, 0x50, 0xD0);
    if (!strcmp(cat, "Network")) return RGB(0x80, 0x30, 0xC0);
    if (!strcmp(cat, "Creative")) return RGB(0xE0, 0x70, 0x00);
    if (!strcmp(cat, "Recent")) return RGB(0xA0, 0x70, 0x00);
    if (!strcmp(cat, "Continue")) return RGB(0x18, 0x80, 0x38);
    if (!strcmp(cat, "New")) return RGB(0xD0, 0x30, 0x88);
    if (!strcmp(cat, "Favorites")) return RGB(0xC8, 0x90, 0x00);
    return RGB(0x30, 0x30, 0x30);
}
static Col cat_color(const char *cat)
{
    Col c = cat_color_raw(cat);
    if (T->mono) return GREY(luma(c) / 3); // dark greys: crisp on a b/w panel
    if (T->night) return tint(c, 200);     // a little lighter, to read on black
    return c;
}
// fill of a card in a category colour
static Col card_fill(Col ac)
{
    if (T->mono) return WHITE;
    if (T->night) return shade(ac, 50);
    return tint(ac, 40);
}

// --- drawing primitives ----------------------------------------------------------------------

static inline void put(Canvas *c, int x, int y, Col v)
{
    uint8_t *d = c->px + ((size_t)y * c->w + x) * CANVAS_BPP;
    d[0] = v >> 16; d[1] = v >> 8; d[2] = v;
}

static inline void blend(Canvas *c, int x, int y, Col v, int a)
{
    if (x < 0 || y < 0 || x >= c->w || y >= c->h || a <= 0) return;
    if (a >= 255) { put(c, x, y, v); return; }
    uint8_t *d = c->px + ((size_t)y * c->w + x) * CANVAS_BPP;
    d[0] = (d[0] * (255 - a) + ((v >> 16) & 255) * a) / 255;
    d[1] = (d[1] * (255 - a) + ((v >> 8) & 255) * a) / 255;
    d[2] = (d[2] * (255 - a) + (v & 255) * a) / 255;
}

static void fill(Canvas *c, int x, int y, int w, int h, Col v)
{
    if (x < 0) { w += x; x = 0; }
    if (y < 0) { h += y; y = 0; }
    if (x + w > c->w) w = c->w - x;
    if (y + h > c->h) h = c->h - y;
    if (w <= 0 || h <= 0) return;
    static uint8_t row[3 * 4096];
    int rw = w > 4096 ? 4096 : w;
    for (int i = 0; i < rw; i++) { row[3 * i] = v >> 16; row[3 * i + 1] = v >> 8; row[3 * i + 2] = v; }
    for (int j = 0; j < h; j++) {
        uint8_t *d = c->px + ((size_t)(y + j) * c->w + x) * CANVAS_BPP;
        for (int done = 0; done < w; done += rw) memcpy(d + 3 * done, row, 3 * (w - done < rw ? w - done : rw));
    }
}

// Rounded rectangle: filled with `bg`, `t`-pixel border in `fg` (t = 0: no border). Anti-aliased corners.
static void rrect(Canvas *c, int x, int y, int w, int h, int r, int t, Col fg, Col bg)
{
    if (w <= 0 || h <= 0) return;
    if (r * 2 > h) r = h / 2;
    if (r * 2 > w) r = w / 2;
    if (r < 0) r = 0;
    // straight parts
    fill(c, x + r, y, w - 2 * r, h, t ? fg : bg);
    fill(c, x, y + r, w, h - 2 * r, t ? fg : bg);
    if (t) {
        fill(c, x + r, y + t, w - 2 * r, h - 2 * t, bg);
        fill(c, x + t, y + r, w - 2 * t, h - 2 * r, bg);
    }
    // corners
    for (int k = 0; k < 4; k++) {
        int ox = k & 1 ? x + w - r : x, oy = k & 2 ? y + h - r : y;
        float cx = k & 1 ? x + w - r : x + r, cy = k & 2 ? y + h - r : y + r; // circle centre (pixel corner)
        for (int j = 0; j < r; j++)
            for (int i = 0; i < r; i++) {
                float px = ox + i + 0.5f, py = oy + j + 0.5f;
                float d = sqrtf((px - cx) * (px - cx) + (py - cy) * (py - cy));
                float out = r - d + 0.5f; // coverage of the outer edge
                if (out <= 0) continue;
                int a = out >= 1 ? 255 : (int)(out * 255);
                if (t) {
                    float in = d - (r - t) + 0.5f; // how far into the border
                    if (in <= 0) blend(c, ox + i, oy + j, bg, a);
                    else if (in >= 1) blend(c, ox + i, oy + j, fg, a);
                    else { blend(c, ox + i, oy + j, bg, a); blend(c, ox + i, oy + j, fg, (int)(in * a)); }
                } else blend(c, ox + i, oy + j, bg, a);
            }
    }
}

static void disc(Canvas *c, float cx, float cy, float r, Col v)
{
    for (int y = (int)(cy - r - 1); y <= (int)(cy + r + 1); y++)
        for (int x = (int)(cx - r - 1); x <= (int)(cx + r + 1); x++) {
            float d = sqrtf((x + 0.5f - cx) * (x + 0.5f - cx) + (y + 0.5f - cy) * (y + 0.5f - cy));
            float a = r - d + 0.5f;
            if (a > 0) blend(c, x, y, v, a >= 1 ? 255 : (int)(a * 255));
        }
}

#define PI_F 3.14159265f

// Arc (or full ring when a0 == a1) of radius r and thickness t; angles in radians, 0 = right, y down.
static void arc(Canvas *c, float cx, float cy, float r, float t, float a0, float a1, Col v)
{
    float ro = r + t / 2, ri = r - t / 2;
    for (int y = (int)(cy - ro - 1); y <= (int)(cy + ro + 1); y++)
        for (int x = (int)(cx - ro - 1); x <= (int)(cx + ro + 1); x++) {
            float dx = x + 0.5f - cx, dy = y + 0.5f - cy, d = sqrtf(dx * dx + dy * dy);
            float a = fminf(ro - d + 0.5f, d - ri + 0.5f);
            if (a <= 0) continue;
            if (a0 != a1) {
                float ang = atan2f(dy, dx);
                while (ang < a0) ang += 2 * PI_F;
                while (ang > a0 + 2 * PI_F) ang -= 2 * PI_F;
                if (ang > a1) continue;
            }
            blend(c, x, y, v, a >= 1 ? 255 : (int)(a * 255));
        }
}

// Thick line with round caps.
static void seg(Canvas *c, float x0, float y0, float x1, float y1, float w, Col v)
{
    float r = w / 2, vx = x1 - x0, vy = y1 - y0, l2 = vx * vx + vy * vy;
    int xa = (int)(fminf(x0, x1) - r - 1), xb = (int)(fmaxf(x0, x1) + r + 1);
    int ya = (int)(fminf(y0, y1) - r - 1), yb = (int)(fmaxf(y0, y1) + r + 1);
    for (int y = ya; y <= yb; y++)
        for (int x = xa; x <= xb; x++) {
            float px = x + 0.5f - x0, py = y + 0.5f - y0;
            float t = l2 > 0 ? (px * vx + py * vy) / l2 : 0;
            if (t < 0) t = 0;
            if (t > 1) t = 1;
            float dx = px - t * vx, dy = py - t * vy, d = sqrtf(dx * dx + dy * dy);
            float a = r - d + 0.5f;
            if (a > 0) blend(c, x, y, v, a >= 1 ? 255 : (int)(a * 255));
        }
}

// Filled polygon (even-odd), 4x4 supersampled. Scanline version: for each of the 4 sample rows
// of a pixel row, the edge crossings are found once and sorted, and the samples between each pair
// are counted per pixel (the same samples and coverage as testing every sample against every edge,
// about ten times faster for the stars on Home).
#define POLY_MAX 16
static void poly(Canvas *c, const float *p, int n, Col v)
{
    if (n < 3 || n > POLY_MAX) return;
    float xa = p[0], xb = p[0], ya = p[1], yb = p[1];
    for (int i = 1; i < n; i++) {
        xa = fminf(xa, p[2 * i]); xb = fmaxf(xb, p[2 * i]);
        ya = fminf(ya, p[2 * i + 1]); yb = fmaxf(yb, p[2 * i + 1]);
    }
    int x0 = (int)xa, x1 = (int)xb, w = x1 - x0 + 1;
    if (w <= 0 || w > 4096) return;
    static unsigned char cov[4096];
    for (int y = (int)ya; y <= (int)yb; y++) {
        memset(cov, 0, (size_t)w);
        int any = 0;
        for (int sy = 0; sy < 4; sy++) {
            float qy = y + (sy + 0.5f) / 4, xs[POLY_MAX];
            int k = 0;
            for (int i = 0, j = n - 1; i < n; j = i++) {
                float xi = p[2 * i], yi = p[2 * i + 1], xj = p[2 * j], yj = p[2 * j + 1];
                if ((yi > qy) != (yj > qy)) xs[k++] = (xj - xi) * (qy - yi) / (yj - yi) + xi;
            }
            for (int i = 1; i < k; i++) // insertion sort: a handful of crossings
                for (int j = i; j > 0 && xs[j - 1] > xs[j]; j--) { float t = xs[j]; xs[j] = xs[j - 1]; xs[j - 1] = t; }
            // sample at qx = x + (m + 0.5) / 4 (m = 0..3) is inside when xs[2i] <= qx < xs[2i+1]
            for (int i = 0; i + 1 < k; i += 2) {
                int s0 = (int)ceilf(4 * (xs[i] - x0) - 0.5f), s1 = (int)ceilf(4 * (xs[i + 1] - x0) - 0.5f);
                if (s0 < 0) s0 = 0;
                if (s1 > 4 * w) s1 = 4 * w;
                for (int s = s0; s < s1; s++) cov[s >> 2]++;
                any |= s1 > s0;
            }
        }
        if (!any) continue;
        for (int i = 0; i < w; i++)
            if (cov[i]) blend(c, x0 + i, y, v, cov[i] * 255 / 16);
    }
}

// --- text (with a glyph cache: the same few hundred glyphs are drawn on every screen) ---------

typedef struct {
    int key_cp, key_px, key_bold, used;
    unsigned char *bm;
    int w, h, ox, oy;
    float adv;
} Glyph;
#define GCACHE 4096
static Glyph gcache[GCACHE];
static int gcache_n;

static stbtt_fontinfo *font(int bold) { return bold ? &font_bold : &font_reg; }

static Glyph *glyph(int cp, int px, int bold)
{
    unsigned h = ((unsigned)cp * 2654435761u) ^ ((unsigned)px * 40503u) ^ (unsigned)bold * 977u;
    for (int probe = 0; probe < 32; probe++) {
        Glyph *g = &gcache[(h + probe) % GCACHE];
        if (g->used && g->key_cp == cp && g->key_px == px && g->key_bold == bold) return g;
        if (!g->used) {
            if (gcache_n > GCACHE * 3 / 4) break;
            stbtt_fontinfo *f = font(bold);
            float sc = stbtt_ScaleForPixelHeight(f, px);
            int adv, lsb;
            stbtt_GetCodepointHMetrics(f, cp, &adv, &lsb);
            g->bm = stbtt_GetCodepointBitmap(f, sc, sc, cp, &g->w, &g->h, &g->ox, &g->oy);
            g->adv = adv * sc;
            g->key_cp = cp; g->key_px = px; g->key_bold = bold; g->used = 1;
            gcache_n++;
            return g;
        }
    }
    // cache full (or a long probe chain): drop everything and start again
    for (int i = 0; i < GCACHE; i++) if (gcache[i].used) { stbtt_FreeBitmap(gcache[i].bm, NULL); gcache[i].used = 0; }
    gcache_n = 0;
    return glyph(cp, px, bold);
}

// kerning pairs, cached (GPOS lookups are slow)
typedef struct { int a, b, bold, k, used; } Kern;
#define KCACHE 4096
static Kern kcache[KCACHE];
static float kern(int a, int b, int px, int bold)
{
    unsigned h = ((unsigned)a * 2654435761u ^ (unsigned)b * 40503u ^ (unsigned)bold) % KCACHE;
    Kern *k = &kcache[h];
    if (!k->used || k->a != a || k->b != b || k->bold != bold) {
        k->a = a; k->b = b; k->bold = bold; k->used = 1;
        k->k = stbtt_GetCodepointKernAdvance(font(bold), a, b);
    }
    return k->k ? k->k * stbtt_ScaleForPixelHeight(font(bold), px) : 0;
}

static int text_w(const char *s, int px, int bold)
{
    float w = 0;
    int prev = 0;
    while (*s) {
        int cp = utf8_next(&s);
        if (prev) w += kern(prev, cp, px, bold);
        w += glyph(cp, px, bold)->adv;
        prev = cp;
    }
    return (int)(w + 0.999f);
}

// Draw text with its baseline at y; `ink` is the text colour, blended over the canvas.
static int text(Canvas *c, int x, int y, const char *s, int px, int bold, Col ink)
{
    float pen = x;
    int prev = 0;
    while (*s) {
        int cp = utf8_next(&s);
        if (prev) pen += kern(prev, cp, px, bold);
        Glyph *g = glyph(cp, px, bold);
        int gx = (int)(pen + 0.5f) + g->ox, gy = y + g->oy;
        for (int j = 0; g->bm && j < g->h; j++) {
            int yy = gy + j;
            if (yy < 0 || yy >= c->h) continue;
            const unsigned char *row = g->bm + j * g->w;
            for (int i = 0; i < g->w; i++)
                if (row[i]) blend(c, gx + i, yy, ink, row[i]);
        }
        pen += g->adv;
        prev = cp;
    }
    return (int)pen - x;
}

static void text_c(Canvas *c, int cx, int y, const char *s, int px, int bold, Col ink)
{
    text(c, cx - text_w(s, px, bold) / 2, y, s, px, bold, ink);
}
static void text_r(Canvas *c, int rx, int y, const char *s, int px, int bold, Col ink)
{
    text(c, rx - text_w(s, px, bold), y, s, px, bold, ink);
}

// Copy as much of s as fits in max_w (with "…" when cut) into out.
static void fit(char *out, size_t n, const char *s, int px, int bold, int max_w)
{
    snprintf(out, n, "%s", s);
    if (text_w(out, px, bold) <= max_w) return;
    size_t len = strlen(out);
    while (len > 0) {
        do len--; while (len > 0 && (out[len] & 0xC0) == 0x80); // back up one UTF-8 char
        char tmp[160];
        snprintf(tmp, sizeof tmp, "%.*s…", (int)len, out);
        if (text_w(tmp, px, bold) <= max_w) { snprintf(out, n, "%s", tmp); return; }
    }
    out[0] = 0;
}

// Word-wrap s into up to `lines` lines of max_w; the last line is ellipsised. Returns lines used.
static int wrap(char out[][160], int lines, const char *s, int px, int bold, int max_w)
{
    int n = 0;
    while (*s && n < lines) {
        while (*s == ' ') s++;
        if (!*s) break;
        if (n == lines - 1) { fit(out[n++], 160, s, px, bold, max_w); break; }
        const char *best = NULL, *p = s;
        char buf[160];
        while (1) {
            const char *sp = strchr(p, ' ');
            const char *end = sp ? sp : s + strlen(s);
            snprintf(buf, sizeof buf, "%.*s", (int)(end - s), s);
            if (text_w(buf, px, bold) > max_w) break;
            best = end;
            if (!sp) break;
            p = sp + 1;
        }
        if (!best) { fit(out[n++], 160, s, px, bold, max_w); break; } // one long word
        snprintf(out[n++], 160, "%.*s", (int)(best - s), s);
        s = best;
    }
    return n;
}

// --- icons (NotoSans has no symbol glyphs, so these are drawn) ---------------------------------

static void icon_search(Canvas *c, float cx, float cy, float s, Col v)
{
    arc(c, cx - 0.08f * s, cy - 0.08f * s, 0.22f * s, 0.085f * s, 0, 0, v);
    seg(c, cx + 0.09f * s, cy + 0.09f * s, cx + 0.3f * s, cy + 0.3f * s, 0.12f * s, v);
}

static void icon_gear(Canvas *c, float cx, float cy, float s, Col v, Col bg)
{
    for (int k = 0; k < 8; k++) {
        float a = k * PI_F / 4;
        seg(c, cx + cosf(a) * 0.2f * s, cy + sinf(a) * 0.2f * s, cx + cosf(a) * 0.31f * s, cy + sinf(a) * 0.31f * s, 0.12f * s, v);
    }
    disc(c, cx, cy, 0.25f * s, v);
    disc(c, cx, cy, 0.1f * s, bg);
}

static void icon_power(Canvas *c, float cx, float cy, float s, Col v)
{
    arc(c, cx, cy + 0.03f * s, 0.25f * s, 0.085f * s, -PI_F / 2 + 0.75f, 3 * PI_F / 2 - 0.75f, v);
    seg(c, cx, cy - 0.32f * s, cx, cy - 0.04f * s, 0.095f * s, v);
}

static void icon_back(Canvas *c, float cx, float cy, float s, Col v)
{
    seg(c, cx + 0.1f * s, cy - 0.25f * s, cx - 0.15f * s, cy, 0.11f * s, v);
    seg(c, cx - 0.15f * s, cy, cx + 0.1f * s, cy + 0.25f * s, 0.11f * s, v);
}

static void icon_star(Canvas *c, float cx, float cy, float r, Col v)
{
    float p[20];
    for (int i = 0; i < 10; i++) {
        float a = -PI_F / 2 + i * PI_F / 5, rr = i & 1 ? r * 0.42f : r;
        p[2 * i] = cx + cosf(a) * rr;
        p[2 * i + 1] = cy + sinf(a) * rr;
    }
    poly(c, p, 10, v);
}

static void icon_bolt(Canvas *c, float cx, float cy, float s, Col v)
{
    float p[] = { cx + 0.08f * s, cy - 0.5f * s, cx - 0.3f * s, cy + 0.08f * s, cx - 0.02f * s, cy + 0.08f * s,
                  cx - 0.1f * s, cy + 0.5f * s, cx + 0.3f * s, cy - 0.1f * s, cx + 0.02f * s, cy - 0.1f * s };
    poly(c, p, 6, v);
}

// battery: w x h body at (x,y); pct < 0 = unknown
static void icon_battery(Canvas *c, int x, int y, int w, int h, int pct, int charging, Col v, Col bg, Col fillc)
{
    int t = h / 9 > 2 ? h / 9 : 2, nub = h / 5 > 2 ? h / 5 : 2;
    rrect(c, x, y, w - nub, h, h / 5, t, v, bg);
    fill(c, x + w - nub, y + h / 4, nub, h / 2, v);
    if (pct > 0) {
        int iw = (w - nub - 4 * t) * (pct > 100 ? 100 : pct) / 100;
        fill(c, x + 2 * t, y + 2 * t, iw < 1 ? 1 : iw, h - 4 * t, fillc);
    }
    if (charging) {
        icon_bolt(c, x + (w - nub) / 2.0f, y + h / 2.0f, h * 1.05f, bg);
        icon_bolt(c, x + (w - nub) / 2.0f, y + h / 2.0f, h * 0.8f, v);
    }
}

// wifi: fan of three arcs above a dot; q = 0..100 signal, wifi = -1/0/1
static void icon_wifi(Canvas *c, float cx, float by, float s, int wifi, int q, Col v, Col off)
{
    int lit = wifi == 1 ? (q >= 60 ? 3 : q >= 30 ? 2 : 1) : 0;
    disc(c, cx, by - 0.06f * s, 0.08f * s, wifi == 1 ? v : off);
    for (int k = 0; k < 3; k++)
        arc(c, cx, by - 0.06f * s, (0.26f + 0.2f * k) * s, 0.1f * s, -PI_F / 2 - 0.75f, -PI_F / 2 + 0.75f, k < lit ? v : off);
    if (wifi == 0) seg(c, cx - 0.4f * s, by - 0.7f * s, cx + 0.4f * s, by + 0.02f * s, 0.08f * s, v);
}

// App monogram: a rounded square in the category colour with up to two initials.
static void initials(const char *label, char out[8])
{
    int n = 0;
    const char *p = label;
    while (*p && !isalnum((unsigned char)*p)) p++;
    if (!*p) { snprintf(out, 8, "?"); return; }
    out[n++] = toupper((unsigned char)*p);
    const char *sp = p;
    while (*sp && *sp != ' ' && *sp != '-' && *sp != '/') sp++;
    while (*sp && !isalnum((unsigned char)*sp)) sp++;
    if (*sp) out[n++] = toupper((unsigned char)*sp);
    else if (isalnum((unsigned char)p[1])) out[n++] = isdigit((unsigned char)p[1]) ? p[1] : tolower((unsigned char)p[1]);
    out[n] = 0;
}

static void monogram(Canvas *c, int x, int y, int s, const App *a, int saved_badge)
{
    Col ac = cat_color(a->cat);
    if (T->mono) rrect(c, x, y, s, s, s / 4, s / 16 > 2 ? s / 16 : 2, BLACK, WHITE);
    else rrect(c, x, y, s, s, s / 4, 0, ac, T->night ? shade(ac, 160) : ac);
    char in[8];
    initials(a->label, in);
    int px = s * (strlen(in) > 1 ? 42 : 52) / 100;
    Col ink = T->mono ? BLACK : WHITE;
    text_c(c, x + s / 2, y + s / 2 + px * 7 / 20, in, px, 1, ink);
    if (a->fav) {
        icon_star(c, x + s - s / 7.0f, y + s / 7.0f, s / 5.5f, T->mono ? WHITE : (T->night ? BLACK : WHITE));
        icon_star(c, x + s - s / 7.0f, y + s / 7.0f, s / 7.5f, T->mono ? BLACK : RGB(0xFF, 0xC4, 0x20));
    }
    if (saved_badge && a->saved) {
        disc(c, x + s - s / 8.0f, y + s - s / 8.0f, s / 8.0f, T->mono ? WHITE : WHITE);
        disc(c, x + s - s / 8.0f, y + s - s / 8.0f, s / 11.0f, T->mono ? BLACK : RGB(0x20, 0xB0, 0x50));
    }
}

// --- model -------------------------------------------------------------------------------------

static int is_pseudo(const char *cat)
{
    return cat[0] == '@' || !strcmp(cat, "Favorites") || !strcmp(cat, "Recent") || !strcmp(cat, "Continue") || !strcmp(cat, "New") || !strcmp(cat, "Hidden");
}
// group views are the categories named "@<group name>"
static int group_of_cat(const UI *ui, const char *cn)
{
    if (cn[0] != '@') return -1;
    for (int g = 0; g < ui->ngroups; g++) if (!strcmp(ui->groups[g], cn + 1)) return g;
    return -1;
}

static const UI *sort_ui;
static int cmp_used(const void *a, const void *b);
static int cmp_fav(const void *a, const void *b);
static const UI *fav_ui;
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

void ui_defaults(Settings *s)
{
    memset(s, 0, sizeof *s);
    s->theme = THEME_CLAUDE;
    s->layout = LAYOUT_CARDS;
    s->start = START_HOME;
    s->clock24 = 1;
    s->descs = 1;
    s->idle_min = 10;
    s->home = HOME_ALL;
    s->try_today = 1;
}

static const char *home_keys[NHOMESECS] = { "gauges", "light", "pinned", "continue", "recent", "new" };

static const int idle_choices[] = { 5, 10, 30, 60 };

void ui_settings_parse(Settings *s, const char *t)
{
    while (t && *t) {
        char k[32], v[128]; // v: "home=" with every section is 39 characters
        if (sscanf(t, " %31[a-z0-9_] = %127[^\n]", k, v) == 2) {
            int n = atoi(v);
            if (!strcmp(k, "theme")) for (int i = 0; i < NTHEMES; i++) { if (!strcasecmp(v, themes[i].name)) s->theme = i; }
            if (!strcmp(k, "layout")) for (int i = 0; i < NLAYOUTS; i++) { if (!strcasecmp(v, ui_layout_name(i))) s->layout = i; }
            if (!strcmp(k, "start")) s->start = !strcasecmp(v, "all") ? START_ALL : !strcasecmp(v, "last") ? START_LAST : START_HOME;
            if (!strcmp(k, "clock24")) s->clock24 = n != 0;
            if (!strcmp(k, "descs")) s->descs = n != 0;
            if (!strcmp(k, "idle")) for (int i = 0; i < 4; i++) { if (n == idle_choices[i]) s->idle_min = n; }
            if (!strcmp(k, "sort")) s->sort = !strcasecmp(v, "used") ? SORT_USED : SORT_AZ;
            if (!strcmp(k, "night_auto")) s->night_auto = n != 0;
            if (!strcmp(k, "try")) s->try_today = n != 0;
            if (!strcmp(k, "text")) s->large = !strcasecmp(v, "large");
            if (!strcmp(k, "home")) { // comma-separated section names, or "none"
                int m = 0;
                for (int i = 0; i < NHOMESECS; i++) {
                    size_t l = strlen(home_keys[i]);
                    for (const char *q = v; (q = strstr(q, home_keys[i])); q += l)
                        if ((q == v || q[-1] == ',' || q[-1] == ' ') && (!q[l] || q[l] == ',' || q[l] == ' ')) { m |= 1 << i; break; }
                }
                s->home = m;
            }
        }
        t = strchr(t, '\n');
        if (t) t++;
    }
}

int ui_settings_format(const Settings *s, char *out, int n)
{
    static const char *st[] = { "home", "all", "last" };
    int start = s->start >= 0 && s->start < NSTARTS ? s->start : 0;
    char hs[64] = "";
    for (int i = 0; i < NHOMESECS; i++)
        if (s->home & (1 << i)) { if (hs[0]) strcat(hs, ","); strcat(hs, home_keys[i]); }
    return snprintf(out, n, "theme=%s\nlayout=%s\nstart=%s\nclock24=%d\ndescs=%d\nidle=%d\nhome=%s\nsort=%s\nnight_auto=%d\ntry=%d\ntext=%s\n", ui_theme_name(s->theme),
                    ui_layout_name(s->layout), st[start], s->clock24, s->descs, s->idle_min, hs[0] ? hs : "none",
                    s->sort == SORT_USED ? "used" : "az", s->night_auto, s->try_today, s->large ? "large" : "normal");
}

int ui_load(UI *ui, const char *apps_txt, int (*keep)(const char *name))
{
    memset(ui, 0, sizeof *ui);
    ui_defaults(&ui->set);
    ui->st.batt = ui->st.mem_total_mb = ui->st.disk_total_mb = ui->st.cpu_pct = ui->st.wifi = ui->st.light = -1;
    ui->st.temp_c = -1000;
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
        if (!fld[3] || !fld[0][0] || !strcmp(fld[0], "hello") || !strcmp(fld[0], "apps")) continue;
        if (is_pseudo(fld[3]) || !strcmp(fld[3], "All")) continue;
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
            if (ui->ncats >= MAX_CATS - 5 - MAX_GROUPS) continue; // keep room for the pseudo views and groups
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
    ui->mode = MODE_HOME;
    return ui->napps;
}

static void add_view(UI *ui, const char *name)
{
    if (ui_find_cat(ui, name) >= 0 || ui->ncats >= MAX_CATS) return;
    snprintf(ui->cats[ui->ncats++], 32, "%s", name);
}

int ui_find_cat(const UI *ui, const char *name)
{
    for (int i = 0; i < ui->ncats; i++) if (!strcmp(ui->cats[i], name)) return i;
    return -1;
}

int ui_find_app(const UI *ui, const char *name)
{
    for (int i = 0; i < ui->napps; i++) if (!strcmp(ui->apps[i].name, name)) return i;
    return -1;
}

void ui_set_cat(UI *ui, int cat)
{
    if (cat < 0 || cat >= ui->ncats) cat = 0;
    ui->cat = cat;
    ui->page = 0;
    ui->index_mode = 0;
    ui->nview = 0;
    const char *cn = ui->cats[cat];
    if (!strcmp(cn, "Recent")) {
        for (int i = 0; i < ui->nrecent; i++) if (!ui->apps[ui->recent[i]].hidden) ui->view[ui->nview++] = ui->recent[i];
        return;
    }
    if (!strcmp(cn, "Continue")) { // games in progress: recently played first, then A-Z
        static unsigned char taken[MAX_APPS];
        memset(taken, 0, sizeof taken);
        for (int i = 0; i < ui->nrecent; i++)
            if (ui->apps[ui->recent[i]].saved && !ui->apps[ui->recent[i]].hidden) { ui->view[ui->nview++] = ui->recent[i]; taken[ui->recent[i]] = 1; }
        int from = ui->nview;
        for (int i = 0; i < ui->napps; i++)
            if (ui->apps[i].saved && !ui->apps[i].hidden && !taken[i]) ui->view[ui->nview++] = i;
        sort_ui = ui;
        qsort(ui->view + from, ui->nview - from, sizeof ui->view[0], cmp_label);
        return;
    }
    int want_new = !strcmp(cn, "New"), want_fav = !strcmp(cn, "Favorites"), want_hidden = !strcmp(cn, "Hidden");
    int grp = group_of_cat(ui, cn), want_grp = cn[0] == '@';
    for (int i = 0; i < ui->napps; i++) {
        const App *a = &ui->apps[i];
        if (a->hidden != want_hidden) continue; // hidden apps show only in the Hidden view
        if (want_grp) { if (grp >= 0 && (a->grp >> grp & 1)) ui->view[ui->nview++] = i; continue; }
        if (want_hidden || (want_new ? a->isnew : want_fav ? a->fav : (cat == 0 || !strcmp(a->cat, cn)))) ui->view[ui->nview++] = i;
    }
    sort_ui = ui;
    if (want_fav) { // pin order, as on Home
        fav_ui = ui;
        qsort(ui->view, ui->nview, sizeof ui->view[0], cmp_fav);
    } else if (ui->set.sort == SORT_USED && !want_new && !want_hidden) // most opened first, then A-Z
        qsort(ui->view, ui->nview, sizeof ui->view[0], cmp_used);
    else if (cat == 0 || want_new || want_hidden || want_grp) // alphabetical so the A-Z index works across categories
        qsort(ui->view, ui->nview, sizeof ui->view[0], cmp_label);
}

static int cmp_used(const void *a, const void *b)
{
    int d = sort_ui->apps[*(const int *)b].uses - sort_ui->apps[*(const int *)a].uses;
    return d ? d : cmp_label(a, b);
}

void ui_set_uses(UI *ui, const char *t)
{
    for (int i = 0; i < ui->napps; i++) ui->apps[i].uses = 0;
    while (t && *t) {
        char name[48];
        int n;
        if (sscanf(t, " %47s %d", name, &n) == 2 && n > 0) {
            int i = ui_find_app(ui, name);
            if (i >= 0) ui->apps[i].uses = n;
        }
        t = strchr(t, '\n');
        if (t) t++;
    }
}

int ui_uses_format(const UI *ui, char *out, int n)
{
    int len = 0;
    if (n > 0) out[0] = 0;
    for (int i = 0; i < ui->napps; i++) {
        if (ui->apps[i].uses <= 0) continue;
        int w = snprintf(out + len, n - len, "%s %d\n", ui->apps[i].name, ui->apps[i].uses);
        if (w < 0 || w >= n - len) break; // full: keep what fits
        len += w;
    }
    return len;
}

void ui_set_mode(UI *ui, int mode)
{
    ui->mode = mode;
    ui->menu = ui->menu_groups = 0;
    ui->index_mode = 0;
    if (mode == MODE_NAME) ui->gname[0] = 0;
    if (mode == MODE_SEARCH) { ui->query[0] = 0; ui_search(ui); }
    if (mode == MODE_APPS) ui_set_cat(ui, ui->cat);
}

void ui_mark_saved(UI *ui, const char *datadir)
{
    // One directory listing instead of opening two files for every app (~1600 opens on the Kobo).
    for (int i = 0; i < ui->napps; i++) ui->apps[i].saved = 0;
    DIR *d = opendir(datadir);
    if (!d) return;
    struct dirent *e;
    char path[512];
    while ((e = readdir(d))) {
        if (e->d_name[0] == '.') continue;
        int i = ui_find_app(ui, e->d_name);
        if (i < 0) continue;
        snprintf(path, sizeof path, "%s/%s/game.lua", datadir, e->d_name);
        FILE *f = fopen(path, "r");
        if (f) { fclose(f); ui->apps[i].saved = 1; continue; }
        // older apps keep the game under a "game" key in state.lua
        snprintf(path, sizeof path, "%s/%s/state.lua", datadir, e->d_name);
        f = fopen(path, "r");
        if (!f) continue;
        static char buf[65536];
        size_t n = fread(buf, 1, sizeof buf - 1, f);
        fclose(f);
        buf[n] = 0;
        ui->apps[i].saved = strstr(buf, "[\"game\"] = {") != NULL;
    }
    closedir(d);
    for (int i = 0; i < ui->napps; i++) if (ui->apps[i].saved) { add_view(ui, "Continue"); break; }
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
    if (any) add_view(ui, "New");
}

void ui_set_recent(UI *ui, char names[][48], int n)
{
    ui->nrecent = 0;
    for (int k = 0; k < n && ui->nrecent < MAX_RECENT; k++) {
        int i = ui_find_app(ui, names[k]);
        if (i >= 0) ui->recent[ui->nrecent++] = i;
    }
    if (ui->nrecent) add_view(ui, "Recent");
}

void ui_set_favs(UI *ui, char names[][48], int n)
{
    for (int i = 0; i < ui->napps; i++) ui->apps[i].fav = 0;
    for (int k = 0; k < n; k++) {
        int i = ui_find_app(ui, names[k]);
        if (i >= 0 && !ui->apps[i].fav) ui->apps[i].fav = k + 1; // favorites.txt order = Home order
    }
    add_view(ui, "Favorites"); // always there: Home's "Pinned" row links to it
}

static int cmp_fav(const void *a, const void *b)
{
    return fav_ui->apps[*(const int *)a].fav - fav_ui->apps[*(const int *)b].fav;
}

// pinned apps (indices into apps) in pin order; returns how many
static int fav_list(const UI *ui, int *out, int max)
{
    int n = 0;
    for (int i = 0; i < ui->napps && n < max; i++) if (ui->apps[i].fav) out[n++] = i;
    fav_ui = ui;
    qsort(out, n, sizeof out[0], cmp_fav);
    return n;
}

int ui_fav_names(const UI *ui, char names[][48], int max)
{
    static int list[MAX_APPS];
    int n = fav_list(ui, list, max < MAX_APPS ? max : MAX_APPS);
    for (int k = 0; k < n; k++) snprintf(names[k], 48, "%s", ui->apps[list[k]].name);
    return n;
}

void ui_set_hidden(UI *ui, char names[][48], int n)
{
    for (int i = 0; i < ui->napps; i++) ui->apps[i].hidden = 0;
    int any = 0;
    for (int k = 0; k < n; k++) {
        int i = ui_find_app(ui, names[k]);
        if (i >= 0) { ui->apps[i].hidden = 1; ui->apps[i].fav = 0; any = 1; }
    }
    if (any) add_view(ui, "Hidden");
    ui_set_cat(ui, ui->cat);
}

int ui_hidden_names(const UI *ui, char names[][48], int max)
{
    int n = 0;
    for (int i = 0; i < ui->napps && n < max; i++) if (ui->apps[i].hidden) snprintf(names[n++], 48, "%s", ui->apps[i].name);
    return n;
}

static int count_hidden(const UI *ui)
{
    int n = 0;
    for (int i = 0; i < ui->napps; i++) n += ui->apps[i].hidden;
    return n;
}

// --- groups (user-named sets of apps) ---------------------------------------------------------

// a group name as shown and saved: letters, digits, spaces and a few marks, no '|' or control
// characters, no spaces at the ends or twice in a row, first letter upper case, at most 24 bytes
static void clean_group_name(char *out, const char *in)
{
    int n = 0;
    for (const unsigned char *p = (const unsigned char *)in; *p && n < GROUP_NAME - 1; p++) {
        int ch = *p;
        if (!(isalnum(ch) || ch == ' ' || ch == '-' || ch == '\'' || ch == '&' || ch == '.' || ch == '!')) continue;
        if (ch == ' ' && (n == 0 || out[n - 1] == ' ')) continue;
        out[n++] = (char)ch;
    }
    while (n && out[n - 1] == ' ') n--;
    out[n] = 0;
    if (n) out[0] = (char)toupper((unsigned char)out[0]);
}

static int find_group(const UI *ui, const char *name)
{
    for (int g = 0; g < ui->ngroups; g++) if (!strcasecmp(ui->groups[g], name)) return g;
    return -1;
}

int ui_group_count(const UI *ui, int g)
{
    int n = 0;
    if (g < 0 || g >= ui->ngroups) return 0;
    for (int i = 0; i < ui->napps; i++) n += !ui->apps[i].hidden && (ui->apps[i].grp >> g & 1);
    return n;
}

static int group_members(const UI *ui, int g) // hidden ones too: a group goes when its last app leaves
{
    int n = 0;
    for (int i = 0; i < ui->napps; i++) n += ui->apps[i].grp >> g & 1;
    return n;
}

// the "@<name>" views follow ui->groups; the current view is kept when it still exists
static void sync_group_views(UI *ui)
{
    char cur[32];
    snprintf(cur, sizeof cur, "%s", ui->cats[ui->cat]);
    int k = 0;
    for (int i = 0; i < ui->ncats; i++)
        if (ui->cats[i][0] != '@') { if (k != i) memcpy(ui->cats[k], ui->cats[i], 32); k++; }
    ui->ncats = k;
    for (int g = 0; g < ui->ngroups && ui->ncats < MAX_CATS; g++) snprintf(ui->cats[ui->ncats++], 32, "@%s", ui->groups[g]);
    int c = ui_find_cat(ui, cur);
    ui->cat = c >= 0 ? c : 0;
}

static void drop_group(UI *ui, int g)
{
    for (int i = 0; i < ui->napps; i++) {
        unsigned m = ui->apps[i].grp, low = m & ((1u << g) - 1);
        ui->apps[i].grp = low | ((m >> (g + 1)) << g);
    }
    memmove(ui->groups[g], ui->groups[g + 1], (size_t)(ui->ngroups - g - 1) * GROUP_NAME);
    ui->ngroups--;
}

// a new group (or the one with that name); -1 when the name is empty or every group is taken
static int add_group(UI *ui, const char *name)
{
    char cl[GROUP_NAME];
    clean_group_name(cl, name);
    if (!cl[0]) return -1;
    int g = find_group(ui, cl);
    if (g >= 0) return g;
    if (ui->ngroups >= MAX_GROUPS) return -1;
    snprintf(ui->groups[ui->ngroups], GROUP_NAME, "%s", cl);
    return ui->ngroups++;
}

void ui_set_groups(UI *ui, const char *t)
{
    for (int i = 0; i < ui->napps; i++) ui->apps[i].grp = 0;
    ui->ngroups = 0;
    while (t && *t) {
        const char *eol = strchr(t, '\n'), *bar = strchr(t, '|');
        if (!eol) eol = t + strlen(t);
        if (bar && bar < eol) {
            char name[64];
            snprintf(name, sizeof name, "%.*s", (int)(bar - t) < 63 ? (int)(bar - t) : 63, t);
            int g = add_group(ui, name);
            for (const char *p = bar + 1; g >= 0 && p < eol;) {
                const char *e = p;
                while (e < eol && *e != ',') e++;
                char app[48];
                snprintf(app, sizeof app, "%.*s", (int)(e - p) < 47 ? (int)(e - p) : 47, p);
                int i = ui_find_app(ui, app);
                if (i >= 0) ui->apps[i].grp |= 1u << g;
                p = e + 1;
            }
        }
        t = *eol ? eol + 1 : eol;
    }
    for (int g = ui->ngroups - 1; g >= 0; g--) if (!group_members(ui, g)) drop_group(ui, g);
    sync_group_views(ui);
}

int ui_groups_format(const UI *ui, char *out, int n)
{
    int len = 0;
    if (n > 0) out[0] = 0;
    for (int g = 0; g < ui->ngroups; g++) {
        int start = len, w = snprintf(out + len, n - len, "%s|", ui->groups[g]), first = 1;
        if (w < 0 || w >= n - len) { if (n > 0) out[start] = 0; return start; }
        len += w;
        for (int i = 0; i < ui->napps; i++) {
            if (!(ui->apps[i].grp >> g & 1)) continue;
            w = snprintf(out + len, n - len, "%s%s", first ? "" : ",", ui->apps[i].name);
            if (w < 0 || w >= n - len) { out[start] = 0; return start; } // full: drop this group's line
            len += w;
            first = 0;
        }
        if (len + 1 >= n) { out[start] = 0; return start; }
        out[len++] = '\n';
        out[len] = 0;
    }
    return len;
}

// --- search ------------------------------------------------------------------------------------

static const char *stristr(const char *h, const char *n)
{
    size_t ln = strlen(n);
    if (!ln) return h;
    for (; *h; h++)
        if (!strncasecmp(h, n, ln)) return h;
    return NULL;
}

// edit distance between a and b (lower case, at most 31 chars each), counting a swap of two
// neighbouring letters as one edit; stops early once it is sure to exceed max
static int typo_dist(const char *a, int la, const char *b, int lb, int max)
{
    int d[33][33];
    if (la > 31 || lb > 31 || abs(la - lb) > max) return max + 1;
    for (int i = 0; i <= la; i++) d[i][0] = i;
    for (int j = 0; j <= lb; j++) d[0][j] = j;
    for (int i = 1; i <= la; i++) {
        int rowmin = 1 << 20;
        for (int j = 1; j <= lb; j++) {
            int cost = a[i - 1] != b[j - 1];
            int v = d[i - 1][j] + 1;
            if (d[i][j - 1] + 1 < v) v = d[i][j - 1] + 1;
            if (d[i - 1][j - 1] + cost < v) v = d[i - 1][j - 1] + cost;
            if (i > 1 && j > 1 && a[i - 1] == b[j - 2] && a[i - 2] == b[j - 1] && d[i - 2][j - 2] + 1 < v) v = d[i - 2][j - 2] + 1;
            d[i][j] = v;
            if (v < rowmin) rowmin = v;
        }
        if (rowmin > max) return max + 1;
    }
    return d[la][lb];
}

// 1 if a word of text (or its start, as long as the query) is within a typo or two of q
static int typo_match(const char *text, const char *q)
{
    char lq[32];
    int lqn = 0;
    for (const char *p = q; *p && lqn < 31; p++) lq[lqn++] = (char)tolower((unsigned char)*p);
    if (lqn < 4) return 0; // too short to guess what was meant
    int max = lqn >= 7 ? 2 : 1;
    const char *t = text;
    while (*t) {
        while (*t && !isalnum((unsigned char)*t)) t++;
        char w[32];
        int wn = 0;
        while (*t && isalnum((unsigned char)*t)) { if (wn < 31) w[wn++] = (char)tolower((unsigned char)*t); t++; }
        if (!wn) continue;
        if (typo_dist(lq, lqn, w, wn, max) <= max) return 1;
        if (wn > lqn && typo_dist(lq, lqn, w, lqn, max) <= max) return 1; // still typing the word
    }
    return 0;
}

// 1 if a word of s starts with w (case-insensitive)
static int word_start(const char *s, const char *w)
{
    for (const char *p = s; (p = stristr(p, w)); p++)
        if (p == s || !isalnum((unsigned char)p[-1])) return 1;
    return 0;
}

// 1 if q (2+ letters or digits, no spaces) is the initials of the label's words: "gol" = Game of Life
static int initials_match(const char *label, const char *q)
{
    size_t lq = strlen(q);
    if (lq < 2) return 0;
    char ini[32];
    size_t n = 0;
    for (const char *p = label; *p && n < sizeof ini - 1; p++)
        if (isalnum((unsigned char)*p) && (p == label || !isalnum((unsigned char)p[-1]))) ini[n++] = (char)tolower((unsigned char)*p);
    ini[n] = 0;
    if (n != lq || n < 2) return 0;
    for (size_t i = 0; i < lq; i++) if (ini[i] != tolower((unsigned char)q[i])) return 0;
    return 1;
}

// Lower is better; -1 = no match. Within a rank, apps opened more often come first, then A to Z.
//   0 the label starts with the query      1 a word of the label starts with it (every word, for several)
//   2 the label's initials ("gol")          3 inside the label
//   4 a word of the name, description or category starts with it (every word, for several)
//   5 every word somewhere                   6 a typo in a word of the label
//   7 inside a word of the description, name or category
static int search_rank(const App *a, const char *q)
{
    const char *p = stristr(a->label, q);
    if (p == a->label) return 0;
    if (p && !isalnum((unsigned char)p[-1])) return 1;
    int multi = strchr(q, ' ') != NULL;
    if (!multi && initials_match(a->label, q)) return 2;
    if (p) return 3;
    if (!multi && (word_start(a->name, q) || word_start(a->desc, q) || word_start(a->cat, q))) return 4;
    if (multi) { // several words: each one somewhere in the label, name, description or category
        char buf[MAX_QUERY];
        snprintf(buf, sizeof buf, "%s", q);
        int words = 0, found = 0, in_label = 0, starts = 0;
        for (char *w = strtok(buf, " "); w; w = strtok(NULL, " ")) {
            words++;
            int lab = word_start(a->label, w), ws = lab || word_start(a->name, w) || word_start(a->desc, w) || word_start(a->cat, w);
            in_label += lab;
            starts += ws;
            if (ws || stristr(a->label, w) || stristr(a->name, w) || stristr(a->desc, w) || stristr(a->cat, w)) found++;
        }
        if (words > 1 && found == words) return in_label == words ? 1 : starts == words ? 4 : 5;
        return -1;
    }
    if (typo_match(a->label, q)) return 6;
    if (stristr(a->name, q) || stristr(a->desc, q) || stristr(a->cat, q)) return 7;
    return -1;
}

static int rank_of[MAX_APPS];
static int cmp_rank(const void *a, const void *b)
{
    int x = *(const int *)a, y = *(const int *)b;
    if (rank_of[x] != rank_of[y]) return rank_of[x] - rank_of[y];
    if (sort_ui->apps[x].uses != sort_ui->apps[y].uses) return sort_ui->apps[y].uses - sort_ui->apps[x].uses;
    return strcasecmp(sort_ui->apps[x].label, sort_ui->apps[y].label);
}

void ui_search(UI *ui)
{
    ui->nview = 0;
    ui->page = 0;
    // spaces at either end don't count ("chess " while starting a second word still finds Chess)
    char q[MAX_QUERY];
    const char *qs = ui->query;
    while (*qs == ' ') qs++;
    snprintf(q, sizeof q, "%s", qs);
    for (size_t n = strlen(q); n && q[n - 1] == ' '; n--) q[n - 1] = 0;
    if (!q[0]) return;
    for (int i = 0; i < ui->napps; i++) {
        if (ui->apps[i].hidden) continue;
        int r = search_rank(&ui->apps[i], q);
        if (r < 0) continue;
        rank_of[i] = r;
        ui->view[ui->nview++] = i;
    }
    sort_ui = ui;
    qsort(ui->view, ui->nview, sizeof ui->view[0], cmp_rank);
}

// --- layout ------------------------------------------------------------------------------------

// columns and rows of each layout, with Normal text and with Large text (fewer, bigger tiles)
static const int layout_cols[2][NLAYOUTS] = { { 2, 4, 1, 3 }, { 2, 3, 1, 2 } };
static const int layout_rows[2][NLAYOUTS] = { { 6, 5, 11, 10 }, { 5, 4, 9, 8 } };
static int lcols(const UI *ui) { int l = ui->set.layout; return layout_cols[ui->set.large != 0][l >= 0 && l < NLAYOUTS ? l : 0]; }
static int lrows(const UI *ui) { int l = ui->set.layout; return layout_rows[ui->set.large != 0][l >= 0 && l < NLAYOUTS ? l : 0]; }

int ui_per_page(const UI *ui) { return lcols(ui) * lrows(ui); }

int ui_pages(const UI *ui) { int pp = ui_per_page(ui); return ui->nview ? (ui->nview + pp - 1) / pp : 1; }

static void add_hit(UI *ui, int x, int y, int w, int h, int kind, int arg)
{
    if (ui->nhits < MAX_HITS) ui->hits[ui->nhits++] = (Hit){ x, y, w, h, kind, arg };
}

static float S = 1; // layout scale: designed for the Clara Colour's 1072x1448
#define P(v) ((int)((v) * S + 0.5f))
static float TX = 1; // text scale of app names and descriptions: 1.25 with Large text
#define FP(v) ((int)((v) * S * TX + 0.5f))

static void button(Canvas *c, int x, int y, int w, int h, const char *label, int px, int on, int enabled, Col accent)
{
    Col fg = enabled ? accent : (T->night ? GREY(90) : GREY(170));
    rrect(c, x, y, w, h, h / 2 < P(24) ? h / 2 : P(24), P(4) > 2 ? P(4) : 2, fg, on ? accent : T->bg);
    int tw = text_w(label, px, 1);
    Col ink = on ? (luma(accent) > 160 ? BLACK : WHITE) : fg;
    text(c, x + (w - tw) / 2, y + h / 2 + px * 7 / 20, label, px, 1, ink);
}

static Col head_accent(void) { return T->mono ? BLACK : T->night ? GREY(220) : T->head; }

static void fmt_clock(const UI *ui, char *out, int n, int with_ampm)
{
    const struct tm *t = &ui->st.now;
    if (ui->set.clock24) snprintf(out, n, "%02d:%02d", t->tm_hour, t->tm_min);
    else snprintf(out, n, "%d:%02d%s", (t->tm_hour + 11) % 12 + 1, t->tm_min, with_ampm ? (t->tm_hour < 12 ? " AM" : " PM") : "");
}

static const char *wday[] = { "Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday" };
static const char *mon[] = { "January", "February", "March", "April", "May", "June", "July", "August", "September", "October", "November", "December" };

static void fmt_mb(char *out, int n, int mb)
{
    if (mb >= 10240) snprintf(out, n, "%d GB", (mb + 512) / 1024);
    else if (mb >= 1024) snprintf(out, n, "%.1f GB", mb / 1024.0);
    else snprintf(out, n, "%d MB", mb);
}

// Status bar: clock, date, and on the right battery, Wi-Fi, temperature and memory.
static int render_status(UI *ui, Canvas *c)
{
    const int W = c->w, M = P(28), h = P(60);
    char buf[64];
    fill(c, 0, 0, W, h, T->bar);
    Col ink = T->bar_ink, dim = luma(T->bar) > 128 ? GREY(110) : GREY(150);
    int base = h / 2 + P(12);
    int x = M;
    if (ui->st.have_time) {
        fmt_clock(ui, buf, sizeof buf, 1);
        x += text(c, x, base, buf, P(34), 1, ink) + P(18);
        snprintf(buf, sizeof buf, "%.3s %d %.3s", wday[ui->st.now.tm_wday % 7], ui->st.now.tm_mday, mon[ui->st.now.tm_mon % 12]);
        x += text(c, x, base, buf, P(28), 0, dim);
    }
    int rx = W - M;
    if (ui->st.batt >= 0) {
        snprintf(buf, sizeof buf, "%d%%", ui->st.batt);
        int tw = text_w(buf, P(30), 1);
        text(c, rx - tw, base, buf, P(30), 1, ink);
        rx -= tw + P(12);
        Col bc = ui->st.batt <= 15 && !T->mono ? RGB(0xE0, 0x40, 0x30) : ink;
        icon_battery(c, rx - P(58), h / 2 - P(13), P(58), P(26), ui->st.batt, ui->st.charging, ink, T->bar, bc);
        rx -= P(58) + P(26);
    }
    if (ui->st.wifi >= 0) {
        icon_wifi(c, rx - P(22), h / 2 + P(16), P(40), ui->st.wifi, ui->st.wifi_q, ink, dim);
        rx -= P(44) + P(22);
    }
    if (ui->st.temp_c > -1000) {
        snprintf(buf, sizeof buf, "%d°C", ui->st.temp_c);
        int tw = text_w(buf, P(28), 0);
        text(c, rx - tw, base, buf, P(28), 0, ink);
        rx -= tw + P(24);
    }
    if (ui->st.mem_total_mb > 0) {
        snprintf(buf, sizeof buf, "RAM %d%%", 100 - ui->st.mem_avail_mb * 100 / ui->st.mem_total_mb);
        if (rx - text_w(buf, P(28), 0) > x + P(20)) text_r(c, rx, base, buf, P(28), 0, ink);
    }
    return h;
}

// Header band: title + subtitle on the left, round icon buttons (search, settings, power) on the right.
static int render_header(UI *ui, Canvas *c, int y, const char *title, const char *sub, int back)
{
    const int W = c->w, M = P(32), h = P(132);
    fill(c, 0, y, W, h, T->head);
    Col ink = T->head_ink;
    int tx = M;
    if (back) {
        float r = P(40);
        disc(c, M + r, y + h / 2.0f, r, T->mono ? WHITE : (T->night ? GREY(70) : shade(T->head, 175)));
        icon_back(c, M + r, y + h / 2.0f, P(70), T->mono ? BLACK : WHITE);
        add_hit(ui, 0, y, M + 2 * (int)r + P(16), h, HIT_BACK, 0);
        tx += 2 * (int)r + P(22);
    }
    int d = P(88), gap = P(18), bx = W - M - d;
    int kinds[3] = { HIT_EXIT, HIT_SETTINGS, HIT_SEARCH };
    for (int k = 0; k < 3; k++) {
        float cx = bx + d / 2.0f, cy = y + h / 2.0f;
        Col disc_c = T->mono ? WHITE : (T->night ? GREY(70) : shade(T->head, 175));
        Col fg = T->mono ? BLACK : WHITE;
        disc(c, cx, cy, d / 2.0f, disc_c);
        if (kinds[k] == HIT_EXIT) icon_power(c, cx, cy, d * 0.9f, fg);
        if (kinds[k] == HIT_SETTINGS) icon_gear(c, cx, cy, d * 0.9f, fg, disc_c);
        if (kinds[k] == HIT_SEARCH) icon_search(c, cx, cy, d * 0.9f, fg);
        add_hit(ui, bx - gap / 2, y, d + gap, h, kinds[k], 0);
        bx -= d + gap;
    }
    char buf[96];
    int maxw = bx + d - gap - tx;
    fit(buf, sizeof buf, title, P(56), 1, maxw);
    text(c, tx, y + P(72), buf, P(56), 1, ink);
    if (sub) {
        fit(buf, sizeof buf, sub, P(27), 0, maxw);
        text(c, tx, y + P(112), buf, P(27), 0, T->mono ? GREY(220) : tint(ink, 225));
    }
    return h;
}

// Tab row: Home, All and the real categories (Favorites / Recent / Continue / New live on Home).
static int render_tabs(UI *ui, Canvas *c, int ty)
{
    const int W = c->w, M = P(32), th = P(80), gap = P(10);
    int idx[MAX_CATS + 1], n = 0;
    idx[n++] = -1; // Home
    for (int i = 0; i < ui->ncats; i++) if (!is_pseudo(ui->cats[i])) idx[n++] = i;
    int tw_total = W - 2 * M - gap * (n - 1);
    int px = P(30), pad = P(22), lw[MAX_CATS + 1], need;
    char buf[64];
    for (;;) {
        need = 0;
        for (int i = 0; i < n; i++) { lw[i] = text_w(idx[i] < 0 ? "Home" : ui->cats[idx[i]], px, 1) + pad; need += lw[i]; }
        if (need <= tw_total || px <= P(20)) break;
        px--;
    }
    int spare = need <= tw_total ? (tw_total - need) / n : 0;
    int tx = M;
    for (int i = 0; i < n; i++) {
        const char *name = idx[i] < 0 ? "Home" : ui->cats[idx[i]];
        int tw = need <= tw_total ? lw[i] + spare : tw_total / n;
        if (i == n - 1 && need <= tw_total) tw = M + (W - 2 * M) - tx;
        int on = idx[i] < 0 ? ui->mode == MODE_HOME : (ui->mode == MODE_APPS && ui->cat == idx[i]);
        Col ac = idx[i] < 0 ? head_accent() : (idx[i] == 0 ? (T->night ? GREY(220) : GREY(40)) : cat_color(name));
        fit(buf, sizeof buf, name, px, 1, tw - P(12));
        button(c, tx, ty, tw, th, buf, px, on, 1, ac);
        add_hit(ui, tx, ty - gap, tw + gap, th + 2 * gap, idx[i] < 0 ? HIT_HOME : HIT_CAT, idx[i] < 0 ? 0 : idx[i]);
        tx += tw + gap;
    }
    return th;
}

static int tag(Canvas *c, int rx, int y, const char *label, Col col, int px)
{
    int tw = text_w(label, px, 1) + px;
    rrect(c, rx - tw, y, tw, px * 7 / 4, px * 7 / 12, 0, col, col);
    text(c, rx - tw + px / 2, y + px * 5 / 4, label, px, 1, luma(col) > 160 ? BLACK : WHITE);
    return tw;
}

// One app tile in the given layout; adds its hit.
static void app_tile(UI *ui, Canvas *c, int ai, int x, int y, int w, int h, int layout)
{
    const App *a = &ui->apps[ai];
    Col ac = cat_color(a->cat);
    Col txt = T->mono ? BLACK : (T->night ? tint(ac, 230) : ac);
    char buf[160], lines[2][160];
    const char *tg = a->saved ? "Continue" : a->isnew ? "New" : NULL;
    Col tgc = T->mono ? BLACK : cat_color(a->saved ? "Continue" : "New");
    if (layout == LAYOUT_GRID) {
        rrect(c, x, y, w, h, P(22), T->mono ? 2 : 0, T->line, T->mono ? WHITE : (T->night ? GREY(24) : T->card));
        int s = P(112);
        monogram(c, x + (w - s) / 2, y + P(18), s, a, 1);
        int n = wrap(lines, 2, a->label, FP(26), 1, w - P(16));
        for (int i = 0; i < n; i++) text_c(c, x + w / 2, y + P(18) + s + FP(38) + i * FP(30), lines[i], FP(26), 1, T->ink);
        if (a->isnew && !a->saved) tag(c, x + w - P(6), y + P(6), "New", tgc, P(20));
    } else if (layout == LAYOUT_COMPACT) { // small icon and the name only: 30 apps a page
        rrect(c, x, y, w, h, P(16), T->mono ? 2 : P(2), T->mono ? BLACK : ac, T->mono ? WHITE : card_fill(ac));
        int s = h - P(20) < P(64) ? h - P(20) : P(64);
        if (s < P(36)) s = P(36);
        monogram(c, x + P(10), y + (h - s) / 2, s, a, 1);
        int tx = x + P(10) + s + P(12), lw = x + w - tx - P(8);
        if (a->isnew && !a->saved) { // a dot in place of the "New" tag
            float r = P(9);
            disc(c, x + w - P(8) - r, y + P(8) + r, r, tgc);
            lw -= 2 * (int)r + P(4);
        }
        int ln = wrap(lines, 2, a->label, FP(25), 1, lw);
        int ly = y + h / 2 + FP(9) - (ln - 1) * FP(15);
        for (int i = 0; i < ln; i++) text(c, tx, ly + i * FP(30), lines[i], FP(25), 1, txt);
    } else if (layout == LAYOUT_LIST) {
        if (!T->mono) rrect(c, x, y, w, h, P(16), 0, ac, T->night ? GREY(22) : T->card);
        else fill(c, x, y + h - 2, w, 2, GREY(160));
        int s = h - P(16);
        monogram(c, x + P(8), y + P(8), s, a, 1);
        int tx = x + s + P(28), tagw = 0;
        if (tg) tagw = tag(c, x + w - P(14), y + (h - P(38)) / 2, tg, tgc, P(22)) + P(16);
        int maxw = x + w - tx - P(14) - tagw;
        if (ui->set.descs && a->desc[0]) {
            fit(buf, sizeof buf, a->label, FP(32), 1, maxw);
            text(c, tx, y + h / 2 - FP(4), buf, FP(32), 1, txt);
            fit(buf, sizeof buf, a->desc, FP(23), 0, maxw);
            text(c, tx, y + h / 2 + FP(28), buf, FP(23), 0, T->sub);
        } else {
            fit(buf, sizeof buf, a->label, FP(34), 1, maxw);
            text(c, tx, y + h / 2 + FP(12), buf, FP(34), 1, txt);
        }
    } else { // cards: icon on the left, label and description beside it
        rrect(c, x, y, w, h, P(22), P(3), T->mono ? BLACK : ac, card_fill(ac));
        int s = h - P(36) < P(84) ? h - P(36) : P(84), pad = P(16);
        if (s < P(40)) s = P(40);
        monogram(c, x + pad, y + (h - s) / 2, s, a, 0);
        int tx = x + pad + s + P(18), tagw = 0;
        if (tg) tagw = tag(c, x + w - P(10), y + P(10), tg, tgc, P(20)) + P(8);
        int lw = x + w - tx - P(12);
        if (ui->set.descs && a->desc[0]) {
            int dn = (h - P(30) - FP(40)) / FP(29);
            if (dn > 2) dn = 2;
            if (dn < 1) dn = 1;
            int top = y + (h - (FP(38) + dn * FP(29))) / 2;
            fit(buf, sizeof buf, a->label, FP(31), 1, lw - tagw);
            text(c, tx, top + FP(30), buf, FP(31), 1, txt);
            dn = wrap(lines, dn, a->desc, FP(23), 0, lw);
            for (int i = 0; i < dn; i++) text(c, tx, top + FP(38) + FP(25) + i * FP(29), lines[i], FP(23), 0, T->sub);
        } else {
            int ln = wrap(lines, 2, a->label, FP(34), 1, lw - tagw);
            int ly = y + h / 2 + FP(12) - (ln - 1) * FP(20);
            for (int i = 0; i < ln; i++) text(c, tx, ly + i * FP(40), lines[i], FP(34), 1, txt);
        }
    }
    add_hit(ui, x, y, w, h, HIT_APP, ai);
}

static void toast_draw(UI *ui, Canvas *c, int y)
{
    if (!ui->toast[0]) return;
    int px = P(30), w = text_w(ui->toast, px, 1) + P(60), h = P(76);
    if (w > c->w - P(40)) w = c->w - P(40);
    int x = (c->w - w) / 2;
    Col bg = T->night ? GREY(230) : GREY(25);
    rrect(c, x, y, w, h, h / 2, 0, bg, bg);
    char buf[96];
    fit(buf, sizeof buf, ui->toast, px, 1, w - P(40));
    text_c(c, c->w / 2, y + h / 2 + px * 7 / 20, buf, px, 1, T->night ? BLACK : WHITE);
    ui->toast[0] = 0;
}

static void render_footer(UI *ui, Canvas *c, Col acc)
{
    const int W = c->w, H = c->h, M = P(32);
    char buf[64];
    int fy = H - P(140);
    int pages = ui_pages(ui), fbw = P(250), fbh = P(100), fby = fy + P(10);
    button(c, M, fby, fbw, fbh, "‹ Prev", P(36), 0, ui->page > 0, acc);
    button(c, W - M - fbw, fby, fbw, fbh, "Next ›", P(36), 0, ui->page < pages - 1, acc);
    add_hit(ui, 0, fby - P(10), M + fbw + P(20), H - fby + P(10), HIT_PREV, 0);
    add_hit(ui, W - M - fbw - P(20), fby - P(10), M + fbw + P(20), H - fby + P(10), HIT_NEXT, 0);
    add_hit(ui, M + fbw + P(20), fby - P(10), W - 2 * (M + fbw + P(20)), fbh + P(20), HIT_INDEX, 0);
    snprintf(buf, sizeof buf, "Page %d of %d", ui->page + 1, pages);
    text_c(c, W / 2, fby + fbh / 2 - P(4), buf, P(32), 0, acc);
    if (pages > 1) {
        const char *hint = ui->index_mode ? "tap a letter" : "tap for A–Z";
        text_c(c, W / 2, fby + fbh / 2 + P(30), hint, P(24), 0, T->night ? GREY(150) : GREY(120));
    }
}

// Grid of tiles for ui->view (current page) in the content box y0..y1.
static void render_grid(UI *ui, Canvas *c, int y0, int y1)
{
    const int W = c->w, M = P(32);
    int l = ui->set.layout, cols = lcols(ui), rows = lrows(ui), pp = cols * rows;
    int cgap = l == LAYOUT_COMPACT ? P(14) : P(18), rgap = l == LAYOUT_LIST || l == LAYOUT_COMPACT ? P(10) : P(18);
    int cw = (W - 2 * M - cgap * (cols - 1)) / cols;
    int ch = (y1 - y0 - rgap * (rows - 1)) / rows;
    int first = ui->page * pp;
    for (int k = 0; k < pp && first + k < ui->nview; k++)
        app_tile(ui, c, ui->view[first + k], M + (k % cols) * (cw + cgap), y0 + (k / cols) * (ch + rgap), cw, ch, l);
}

static void render_index(UI *ui, Canvas *c, int gy, int gh, Col acc)
{
    const int W = c->w, M = P(32), LC = 6, LR = 5, cgap = P(18), rgap = P(18);
    int pp = ui_per_page(ui);
    int lw = (W - 2 * M - cgap * (LC - 1)) / LC, lh = (gh - P(20) - rgap * (LR - 1)) / LR;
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
        int on = pos >= 0 && pos / pp == ui->page;
        button(c, x, y, lw, lh - P(10), lb, P(56), on, pos >= 0, acc);
        if (pos >= 0) add_hit(ui, x, y, lw, lh, HIT_LETTER, pos / pp);
    }
    int x = M + (26 % LC) * (lw + cgap), y = gy + P(20) + (26 / LC) * (lh + rgap);
    button(c, x, y, lw * 2 + cgap, lh - P(10), "Close", P(40), 0, 1, acc);
    add_hit(ui, x, y, lw * 2 + cgap, lh, HIT_INDEX, 0);
}

// A labelled bar gauge (Home dashboard). frac < 0 = no bar.
static void gauge(UI *ui, Canvas *c, int x, int y, int w, int h, const char *label, const char *value, const char *sub, float frac, Col col)
{
    rrect(c, x, y, w, h, P(20), 2, T->line, T->card);
    int pad = P(18);
    text(c, x + pad, y + P(36), label, P(22), 1, T->sub);
    char buf[64];
    fit(buf, sizeof buf, value, P(42), 1, w - 2 * pad);
    text(c, x + pad, y + P(84), buf, P(42), 1, T->ink);
    if (sub) { fit(buf, sizeof buf, sub, P(22), 0, w - 2 * pad); text(c, x + pad, y + P(110), buf, P(22), 0, T->sub); }
    if (frac >= 0) {
        int bw = w - 2 * pad, bh = P(12), by = y + h - P(14) - bh;
        rrect(c, x + pad, by, bw, bh, bh / 2, 0, T->line, T->night ? GREY(60) : GREY(225));
        int fw = (int)(bw * (frac > 1 ? 1 : frac));
        if (fw >= bh) rrect(c, x + pad, by, fw, bh, bh / 2, 0, col, col);
    }
    add_hit(ui, x, y, w, h, HIT_MONITOR, 0);
}

// Row of up to n icon tiles from a list of app indices; returns the height used.
static int row_n(const UI *ui) { return ui->set.large ? 4 : 5; } // apps in a Home row
static int row_hgt(const UI *ui) { return ui->set.large ? P(176) : P(150); }

static int app_row(UI *ui, Canvas *c, int y, const int *list, int count, int n)
{
    const int W = c->w, M = P(32), gap = P(16);
    int w = (W - 2 * M - gap * (n - 1)) / n, h = row_hgt(ui), s = P(84);
    for (int k = 0; k < n && k < count; k++) {
        const App *a = &ui->apps[list[k]];
        int x = M + k * (w + gap);
        rrect(c, x, y, w, h, P(20), T->mono ? 2 : 0, T->line, T->night ? GREY(24) : T->card);
        monogram(c, x + (w - s) / 2, y + P(12), s, a, 1);
        char lines[2][160];
        int ln = wrap(lines, 2, a->label, FP(22), 1, w - P(12));
        for (int i = 0; i < ln; i++) text_c(c, x + w / 2, y + P(12) + s + FP(28) + i * FP(25), lines[i], FP(22), 1, T->ink);
        add_hit(ui, x, y, w, h, HIT_APP, list[k]);
    }
    return h;
}

static int section_title(UI *ui, Canvas *c, int y, const char *title, int total, int shown, const char *view)
{
    const int W = c->w, M = P(32);
    char buf[64];
    char tb[96];
    fit(tb, sizeof tb, title, FP(32), 1, W - 2 * M - P(230));
    text(c, M, y + P(36), tb, FP(32), 1, T->ink);
    if (total > shown && view) {
        snprintf(buf, sizeof buf, "See all %d ›", total);
        int tw = text_w(buf, P(26), 1);
        text(c, W - M - tw, y + P(36), buf, P(26), 1, head_accent());
        int vi = ui_find_cat(ui, view);
        if (vi >= 0) add_hit(ui, W - M - tw - P(30), y - P(6), tw + P(30) + M, P(56), HIT_CAT, vi);
    }
    return P(52);
}

static void render_home(UI *ui, Canvas *c, int y0, int y1)
{
    const int W = c->w, M = P(32), gap = P(16);
    char buf[96], sub[96];
    int y = y0;
    // Clock card
    int ch = P(184);
    if (T->mono) rrect(c, M, y, W - 2 * M, ch, P(26), 3, BLACK, WHITE);
    else rrect(c, M, y, W - 2 * M, ch, P(26), 0, T->line, T->card);
    ui->clock_y0 = y; ui->clock_y1 = y + ch;
    if (ui->st.have_time) {
        int hr = ui->st.now.tm_hour;
        const char *greet = hr < 5 ? "Good night" : hr < 12 ? "Good morning" : hr < 18 ? "Good afternoon" : "Good evening";
        text(c, M + P(30), y + P(48), greet, P(28), 1, T->sub);
        fmt_clock(ui, buf, sizeof buf, 0);
        int tw = text(c, M + P(26), y + P(156), buf, P(120), 1, T->ink);
        if (!ui->set.clock24) text(c, M + P(40) + tw, y + P(156), hr < 12 ? "AM" : "PM", P(36), 1, T->sub);
        snprintf(buf, sizeof buf, "%s, %s %d", wday[ui->st.now.tm_wday % 7], mon[ui->st.now.tm_mon % 12], ui->st.now.tm_mday);
        text_r(c, W - M - P(30), y + P(48), buf, P(28), 1, T->sub);
    } else text(c, M + P(30), y + P(130), "Claude Apps", P(72), 1, T->ink);
    int nsaved = 0;
    for (int i = 0; i < ui->napps; i++) nsaved += ui->apps[i].saved;
    snprintf(buf, sizeof buf, "%d apps", ui->napps - count_hidden(ui));
    text_r(c, W - M - P(30), y + P(112), buf, P(40), 1, T->ink);
    if (nsaved) { snprintf(sub, sizeof sub, "%d game%s in progress", nsaved, nsaved == 1 ? "" : "s"); text_r(c, W - M - P(30), y + P(154), sub, P(26), 0, T->sub); }
    y += ch + gap;
    const Status *s = &ui->st;
    const int hs = ui->set.home;

    // Low battery banner
    if (s->batt >= 0 && s->batt <= LOW_BATT && !s->charging) {
        int bh = P(76);
        Col bc = T->mono ? BLACK : RGB(0xD8, 0x30, 0x30);
        rrect(c, M, y, W - 2 * M, bh, P(20), 0, bc, bc);
        icon_battery(c, M + P(26), y + bh / 2 - P(15), P(64), P(30), s->batt, 0, WHITE, bc, WHITE);
        snprintf(buf, sizeof buf, "Battery low (%d%%). Charge your Kobo soon.", s->batt);
        text(c, M + P(116), y + bh / 2 + P(11), buf, P(30), 1, WHITE);
        y += bh + gap;
    }

    // Gauges
    int gh = P(150), gw = (W - 2 * M - 3 * gap) / 4, gx = M;
    Col ok = T->mono ? BLACK : RGB(0x20, 0x9A, 0x50), warn = T->mono ? GREY(60) : RGB(0xE0, 0x90, 0x10), bad = T->mono ? BLACK : RGB(0xD8, 0x30, 0x30);
    if (hs & HOME_GAUGES) {
    if (s->batt >= 0) snprintf(buf, sizeof buf, "%d%%", s->batt); else snprintf(buf, sizeof buf, "–");
    gauge(ui, c, gx, y, gw, gh, "BATTERY", buf, s->charging ? "charging" : (s->batt >= 0 ? "on battery" : NULL), s->batt >= 0 ? s->batt / 100.0f : -1,
          s->batt > 50 ? ok : s->batt > 20 ? warn : bad);
    gx += gw + gap;
    if (s->mem_total_mb > 0) {
        int used = s->mem_total_mb - s->mem_avail_mb;
        snprintf(buf, sizeof buf, "%d%%", used * 100 / s->mem_total_mb);
        char fr[32];
        fmt_mb(fr, sizeof fr, s->mem_avail_mb);
        snprintf(sub, sizeof sub, "%s free", fr);
        float f = (float)used / s->mem_total_mb;
        gauge(ui, c, gx, y, gw, gh, "MEMORY", buf, sub, f, f < 0.7f ? ok : f < 0.9f ? warn : bad);
    } else gauge(ui, c, gx, y, gw, gh, "MEMORY", "–", NULL, -1, ok);
    gx += gw + gap;
    if (s->disk_total_mb > 0) {
        fmt_mb(buf, sizeof buf, s->disk_free_mb);
        char tot[32];
        fmt_mb(tot, sizeof tot, s->disk_total_mb);
        snprintf(sub, sizeof sub, "free of %s", tot);
        float f = 1 - (float)s->disk_free_mb / s->disk_total_mb;
        gauge(ui, c, gx, y, gw, gh, "STORAGE", buf, sub, f, f < 0.8f ? ok : f < 0.95f ? warn : bad);
    } else gauge(ui, c, gx, y, gw, gh, "STORAGE", "–", NULL, -1, ok);
    gx += gw + gap;
    if (s->cpu_pct >= 0) snprintf(buf, sizeof buf, "%d%%", s->cpu_pct); else snprintf(buf, sizeof buf, "–");
    if (s->temp_c > -1000) snprintf(sub, sizeof sub, "%d°C", s->temp_c); else sub[0] = 0;
    gauge(ui, c, gx, y, gw, gh, "CPU", buf, sub[0] ? sub : NULL, s->cpu_pct >= 0 ? s->cpu_pct / 100.0f : -1,
          s->cpu_pct < 60 ? ok : s->cpu_pct < 90 ? warn : bad);
    y += gh + gap;
    }

    // Front light
    if ((hs & HOME_LIGHT) && s->light >= 0 && s->light_max > 0) {
        int lh = P(86);
        rrect(c, M, y, W - 2 * M, lh, P(20), 2, T->line, T->card);
        text(c, M + P(24), y + lh / 2 + P(11), "Light", P(30), 1, T->ink);
        int bw = P(110), bx1 = M + P(140), bx2 = W - M - P(14) - bw;
        button(c, bx1, y + P(12), bw, lh - P(24), "–", P(44), 0, s->light > 0, head_accent());
        button(c, bx2, y + P(12), bw, lh - P(24), "+", P(44), 0, s->light < s->light_max, head_accent());
        add_hit(ui, bx1 - P(10), y, bw + P(20), lh, HIT_LIGHT, -1);
        add_hit(ui, bx2 - P(10), y, bw + P(24), lh, HIT_LIGHT, 1);
        int sx = bx1 + bw + P(30), sw = bx2 - P(30) - sx, sh = P(16), sy = y + lh / 2 + P(8);
        rrect(c, sx, sy, sw, sh, sh / 2, 0, T->line, T->night ? GREY(60) : GREY(225));
        int fw = sw * s->light / s->light_max;
        Col lc = T->mono ? BLACK : RGB(0xF0, 0xB0, 0x20);
        if (fw >= sh) rrect(c, sx, sy, fw, sh, sh / 2, 0, lc, lc);
        if (s->light) snprintf(buf, sizeof buf, "%d%%", s->light * 100 / s->light_max); else snprintf(buf, sizeof buf, "Off");
        text_c(c, sx + sw / 2, sy - P(12), buf, P(24), 1, T->sub);
        // tap along the bar to jump there: five zones, Off / 25 / 50 / 75 / 100 %
        for (int k = 0; k <= 4; k++) {
            int tx = sx + sw * k / 4;
            fill(c, tx - 1, sy + sh + P(4), 2, P(8), T->sub);
            int zx = k == 0 ? sx - P(14) : sx + sw * (2 * k - 1) / 8, zx1 = k == 4 ? sx + sw + P(14) : sx + sw * (2 * k + 1) / 8;
            add_hit(ui, zx, y, zx1 - zx, lh, HIT_LIGHTSET, k * 25);
        }
        y += lh + gap;
    }

    // Sections: Pinned, Continue playing, Recent, New apps — as many as fit
    static int fav[MAX_APPS], cont[MAX_APPS], newl[MAX_APPS];
    int nfav = 0, ncont = 0, nnew = 0;
    nfav = fav_list(ui, fav, MAX_APPS);
    for (int i = 0; i < ui->napps; i++) if (ui->apps[i].isnew && !ui->apps[i].hidden) newl[nnew++] = i;
    sort_ui = ui;
    qsort(newl, nnew, sizeof newl[0], cmp_label);
    static int rec[MAX_RECENT];
    int nrec = 0;
    for (int i = 0; i < ui->nrecent; i++) if (!ui->apps[ui->recent[i]].hidden) rec[nrec++] = ui->recent[i];
    for (int i = 0; i < nrec; i++) if (ui->apps[rec[i]].saved) cont[ncont++] = rec[i];
    for (int i = 0; i < ui->napps; i++) {
        if (!ui->apps[i].saved || ui->apps[i].hidden) continue;
        int dup = 0;
        for (int k = 0; k < ncont; k++) dup |= cont[k] == i;
        if (!dup) cont[ncont++] = i;
    }
    const int row_h = P(52) + row_hgt(ui) + gap, RN = row_n(ui);
    if ((hs & HOME_PINNED) && y + P(52) + P(110) <= y1) {
        y += section_title(ui, c, y, "Pinned", nfav, RN, "Favorites");
        if (nfav) y += app_row(ui, c, y, fav, nfav, RN) + gap;
        else {
            int hh = P(110);
            rrect(c, M, y, W - 2 * M, hh, P(20), 2, T->line, T->bg);
            icon_star(c, M + P(60), y + hh / 2.0f, P(30), T->mono ? BLACK : RGB(0xE0, 0xA8, 0x10));
            text(c, M + P(110), y + hh / 2 + P(10), "Press and hold any app, then Pin to Home.", P(28), 0, T->sub);
            y += hh + gap;
        }
    }
    // the user's groups, right after the pins: one row each, while there is room
    int grows = 0;
    for (int g = 0; g < ui->ngroups; g++) {
        static int gl[MAX_APPS];
        int ng = 0;
        for (int i = 0; i < ui->napps; i++) if (!ui->apps[i].hidden && (ui->apps[i].grp >> g & 1)) gl[ng++] = i;
        if (!ng || y + row_h - gap > y1) continue;
        sort_ui = ui;
        qsort(gl, ng, sizeof gl[0], cmp_label);
        char view[32];
        snprintf(view, sizeof view, "@%s", ui->groups[g]);
        y += section_title(ui, c, y, ui->groups[g], ng, RN, view);
        y += app_row(ui, c, y, gl, ng, RN) + gap;
        grows++;
    }
    struct { const char *title, *view; int *list, n, bit; } secs[3] = {
        { "Continue playing", "Continue", cont, ncont, HOME_CONT }, { "Recent", "Recent", rec, nrec, HOME_RECENT },
        { "New apps", "New", newl, nnew, HOME_NEW },
    };
    for (int k = 0; k < 3; k++) {
        if (!(hs & secs[k].bit) || !secs[k].n || y + row_h - gap > y1) continue;
        y += section_title(ui, c, y, secs[k].title, secs[k].n, RN, secs[k].view);
        y += app_row(ui, c, y, secs[k].list, secs[k].n, RN) + gap;
    }
    if (ui->set.try_today && ui->ntries && y + row_h - gap <= y1) {
        y += section_title(ui, c, y, "Try something new today", ui->ntries, RN, NULL);
        y += app_row(ui, c, y, ui->tries, ui->ntries, RN) + gap;
    }
    if (!(hs & (HOME_PINNED | HOME_CONT | HOME_RECENT | HOME_NEW)) && !grows && !(ui->set.try_today && ui->ntries) && y + P(80) <= y1)
        text(c, M, y + P(50), "Choose what Home shows in Settings (the gear above).", P(26), 0, T->sub);
    else if (!nrec && !nfav && y + P(80) <= y1)
        text(c, M, y + P(50), "Tip: tap a category above, or the magnifier to search every app.", P(26), 0, T->sub);
}

// Search: query box, results (list rows), on-screen keyboard.
static const char *kb_rows[] = { "1234567890", "qwertyuiop", "asdfghjkl", "zxcvbnm" };

static int kb_top(const Canvas *c) { return c->h - P(24) - 5 * P(98) - 4 * P(12); }

static void render_keyboard(UI *ui, Canvas *c, const char *ok, int ok_kind, int ok_arg);

static void render_search(UI *ui, Canvas *c, int y0)
{
    const int W = c->w, M = P(32);
    char buf[96];
    int qh = P(96);
    rrect(c, M, y0, W - 2 * M, qh, qh / 2, P(3), head_accent(), T->bg);
    icon_search(c, M + P(50), y0 + qh / 2.0f, P(60), T->sub);
    if (ui->query[0]) {
        snprintf(buf, sizeof buf, "%s|", ui->query);
        text(c, M + P(96), y0 + qh / 2 + P(14), buf, P(40), 1, T->ink);
        snprintf(buf, sizeof buf, "%d found", ui->nview);
        text_r(c, W - M - P(36), y0 + qh / 2 + P(10), buf, P(26), 0, T->sub);
    } else text(c, M + P(96), y0 + qh / 2 + P(12), "Type to search apps…", P(34), 0, T->sub);
    int ry = y0 + qh + P(18), ky = kb_top(c);
    int rh = ui->set.large ? P(116) : P(96), rgap = P(8), nrows = (ky - P(20) - ry + rgap) / (rh + rgap);
    if (!ui->query[0]) {
        if (ui->nrecent) {
            text(c, M, ry + P(34), "Recent", P(28), 1, T->sub);
            ry += P(50);
            nrows = (ky - P(20) - ry + rgap) / (rh + rgap);
            for (int k = 0, shown = 0; k < ui->nrecent && shown < nrows; k++)
                if (!ui->apps[ui->recent[k]].hidden) { app_tile(ui, c, ui->recent[k], M, ry + shown * (rh + rgap), W - 2 * M, rh, LAYOUT_LIST); shown++; }
        }
    } else if (!ui->nview) {
        text(c, M, ry + P(60), "No app matches. Try fewer letters.", P(30), 0, T->sub);
    } else {
        int show = ui->nview > nrows ? nrows - 1 : nrows; // leave a row for Prev / More
        int pages = (ui->nview + show - 1) / show;
        if (ui->page >= pages) ui->page = pages - 1;
        if (ui->page < 0) ui->page = 0;
        int first = ui->page * show;
        for (int k = 0; k < show && first + k < ui->nview; k++)
            app_tile(ui, c, ui->view[first + k], M, ry + k * (rh + rgap), W - 2 * M, rh, LAYOUT_LIST);
        if (pages > 1) {
            int by = ry + show * (rh + rgap), bw = P(220);
            button(c, M, by, bw, rh - P(10), "‹ Prev", P(30), 0, ui->page > 0, head_accent());
            button(c, W - M - bw, by, bw, rh - P(10), "More ›", P(30), 0, ui->page < pages - 1, head_accent());
            add_hit(ui, M, by, bw, rh, HIT_PREV, 0);
            add_hit(ui, W - M - bw, by, bw, rh, HIT_NEXT, 0);
            snprintf(buf, sizeof buf, "%d–%d of %d", first + 1, first + show < ui->nview ? first + show : ui->nview, ui->nview);
            text_c(c, W / 2, by + rh / 2 + P(6), buf, P(28), 0, T->sub);
        }
    }
    render_keyboard(ui, c, "Done", HIT_HOME, 0);
}

// On-screen keyboard at the bottom (search and the group name): digits, letters, backspace, and a
// last row of Clear, space and the ok button.
static void render_keyboard(UI *ui, Canvas *c, const char *ok, int ok_kind, int ok_arg)
{
    const int W = c->w, M = P(32);
    int ky = kb_top(c);
    int kgap = P(12), kh = P(98), kw = (W - 2 * M - 9 * kgap) / 10;
    fill(c, 0, ky - P(14), W, c->h - ky + P(14), T->night ? GREY(18) : T->mono ? WHITE : GREY(238));
    if (T->mono) fill(c, 0, ky - P(14), W, 3, BLACK);
    Col kfg = T->ink, kbg = T->night ? GREY(45) : WHITE, kline = T->mono ? BLACK : T->night ? GREY(80) : GREY(190);
    Col kmod = T->night ? GREY(70) : T->mono ? WHITE : GREY(215);
    for (int r = 0; r < 4; r++) {
        int n = (int)strlen(kb_rows[r]);
        int rowx = M + (10 - n) * (kw + kgap) / 2;
        if (r == 3) rowx = M + (kw + kgap) / 2;
        for (int i = 0; i < n; i++) {
            int x = rowx + i * (kw + kgap), y = ky + r * (kh + kgap);
            rrect(c, x, y, kw, kh, P(14), 2, kline, kbg);
            char k[2] = { kb_rows[r][i], 0 };
            text_c(c, x + kw / 2, y + kh / 2 + P(14), k, P(40), 1, kfg);
            add_hit(ui, x - kgap / 2, y - kgap / 2, kw + kgap, kh + kgap, HIT_KEY, kb_rows[r][i]);
        }
        if (r == 3) { // backspace at the end of the last letter row
            int x = rowx + n * (kw + kgap), y = ky + r * (kh + kgap), w = W - M - x;
            rrect(c, x, y, w, kh, P(14), 2, kline, kmod);
            icon_back(c, x + w / 2.0f - P(14), y + kh / 2.0f, P(56), kfg);
            seg(c, x + w / 2.0f - P(14), y + kh / 2.0f, x + w / 2.0f + P(26), y + kh / 2.0f, P(6), kfg);
            add_hit(ui, x - kgap / 2, y - kgap / 2, w + M, kh + kgap, HIT_KEY, KEY_BKSP);
        }
    }
    int y = ky + 4 * (kh + kgap), bw = (W - 2 * M - 3 * kgap) / 4;
    struct { const char *l; int w, kind, arg; } last[3] = { { "Clear", bw, HIT_KEY, KEY_CLEAR }, { "space", 2 * bw + kgap, HIT_KEY, KEY_SPACE }, { ok, bw, ok_kind, ok_arg } };
    int x = M;
    for (int i = 0; i < 3; i++) {
        Col bg = i == 2 ? head_accent() : kmod;
        rrect(c, x, y, last[i].w, kh, P(14), 2, kline, bg);
        text_c(c, x + last[i].w / 2, y + kh / 2 + P(12), last[i].l, P(32), 1, i == 2 ? (luma(bg) > 160 ? BLACK : WHITE) : kfg);
        add_hit(ui, x - kgap / 2, y - kgap / 2, last[i].w + kgap, kh + kgap, last[i].kind, last[i].arg);
        x += last[i].w + kgap;
    }
}

void ui_search_rect(const UI *ui, const Canvas *c, int *y0, int *y1)
{
    (void)ui;
    S = c->w / 1072.0f;
    *y0 = P(60) + P(132);  // below the status bar and header
    *y1 = kb_top(c) - P(14); // above the keyboard
}

// New group: a name box, what happens next, and the keyboard; the ok key makes the group with the app in it.
static void render_name(UI *ui, Canvas *c, int y0)
{
    const int W = c->w, M = P(32);
    char buf[96];
    int qh = P(96);
    rrect(c, M, y0, W - 2 * M, qh, qh / 2, P(3), head_accent(), T->bg);
    char cl[GROUP_NAME];
    clean_group_name(cl, ui->gname);
    if (ui->gname[0]) {
        snprintf(buf, sizeof buf, "%s|", cl);
        text(c, M + P(40), y0 + qh / 2 + P(14), buf, P(40), 1, T->ink);
        snprintf(buf, sizeof buf, "%d / %d", (int)strlen(ui->gname), GROUP_NAME - 1);
        text_r(c, W - M - P(36), y0 + qh / 2 + P(10), buf, P(26), 0, T->sub);
    } else text(c, M + P(40), y0 + qh / 2 + P(12), "Type a name, e.g. Puzzles", P(34), 0, T->sub);
    int y = y0 + qh + P(56);
    const App *a = ui->gname_app >= 0 && ui->gname_app < ui->napps ? &ui->apps[ui->gname_app] : NULL;
    if (a) {
        snprintf(buf, sizeof buf, "%s goes in the new group.", a->label);
        char f[160];
        fit(f, sizeof f, buf, P(30), 1, W - 2 * M);
        text(c, M, y, f, P(30), 1, T->ink);
        y += P(46);
    }
    char ln[3][160];
    int n = wrap(ln, 3, "The group gets a row on Home. Add more apps to it with press and hold, then Groups. A group goes when its last app leaves it.", P(28), 0, W - 2 * M);
    for (int i = 0; i < n; i++) text(c, M, y + i * P(40), ln[i], P(28), 0, T->sub);
    y += n * P(40) + P(20);
    if (cl[0] && find_group(ui, cl) >= 0) {
        fit(buf, sizeof buf, "A group with this name exists: the app joins it.", P(28), 1, W - 2 * M);
        text(c, M, y, buf, P(28), 1, head_accent());
    }
    render_keyboard(ui, c, "Make", HIT_GROUP, GROUP_CREATE);
}

// Settings: one row per option, each a row of choice buttons.
enum { OPT_THEME, OPT_LAYOUT, OPT_SORT, OPT_START, OPT_CLOCK, OPT_DESCS, OPT_IDLE, OPT_HOME, OPT_TEXT, NOPTS };
// the order on screen; Sort and Text size share a row, as do Clock and App descriptions
static const int opt_order[NOPTS] = { OPT_THEME, OPT_LAYOUT, OPT_SORT, OPT_TEXT, OPT_START, OPT_CLOCK, OPT_DESCS, OPT_IDLE, OPT_HOME };
#define SETTINGS_ROWS 8 // 7 rows of options and the Hidden apps row

static void render_settings(UI *ui, Canvas *c, int y0, int y1)
{
    const int W = c->w, M = P(32), gap = P(14);
    static const char *th[] = { "Claude", "Ocean", "Forest", "Ink", "Night", "Auto" };
    static const char *ly[] = { "Cards", "Grid", "List", "Compact" };
    static const char *stt[] = { "Home", "All apps", "Last place" };
    static const char *clk[] = { "24-hour", "12-hour" };
    static const char *dsc[] = { "Show", "Hide" };
    static const char *idl[] = { "5 min", "10 min", "30 min", "1 hour" };
    static const char *hms[] = { "Gauges", "Light", "Pinned", "Playing", "Recent", "New", "Try" };
    static const char *srt[] = { "A to Z", "Most used first" };
    static const char *tsz[] = { "Normal", "Large" };
    struct { const char *title, **choices; int n, cur; } opts[NOPTS] = {
        { ui->set.night_auto ? "Theme (Auto: Night from 8 PM to 7 AM)" : "Theme", th, 6, ui->set.night_auto ? 5 : ui->set.theme },
        { "App layout", ly, NLAYOUTS, ui->set.layout },
        { "Sort apps", srt, 2, ui->set.sort == SORT_USED },
        { "Start on", stt, 3, ui->set.start },
        { "Clock", clk, 2, ui->set.clock24 ? 0 : 1 },
        { "App descriptions", dsc, 2, ui->set.descs ? 0 : 1 },
        { "Back to the Kobo home after", idl, 4, ui->set.idle_min == 5 ? 0 : ui->set.idle_min == 30 ? 2 : ui->set.idle_min == 60 ? 3 : 1 },
        { "Home shows (tap to turn on or off)", hms, NHOMESECS + 1, -1 },
        { "Text size", tsz, 2, ui->set.large ? 1 : 0 },
    };
    // Clock and App descriptions share a row; the last row lists hidden apps
    int rh = (y1 - y0 - P(110)) / SETTINGS_ROWS;
    if (rh > P(170)) rh = P(170);
    int y = y0;
    for (int k = 0; k < NOPTS; k++) {
        int o = opt_order[k];
        int half = o == OPT_CLOCK || o == OPT_DESCS || o == OPT_SORT || o == OPT_TEXT, x0 = o == OPT_DESCS || o == OPT_TEXT ? W / 2 + gap / 2 : M;
        int rw = half ? (W - 2 * M - gap) / 2 : W - 2 * M;
        text(c, x0, y + P(38), opts[o].title, P(30), 1, T->ink);
        int bh = rh - P(70), n = opts[o].n, bw = (rw - gap * (n - 1)) / n;
        for (int i = 0; i < n; i++) {
            int x = x0 + i * (bw + gap);
            Col bc = head_accent();
            if (o == OPT_THEME) bc = i >= NTHEMES ? GREY(T->night ? 200 : 40) : themes[i].night ? GREY(T->night ? 200 : 40) : themes[i].head;
            int on = o == OPT_HOME ? (i < NHOMESECS ? (ui->set.home >> i) & 1 : ui->set.try_today) : i == opts[o].cur;
            button(c, x, y + P(56), bw, bh, opts[o].choices[i], n > 5 ? P(27) : P(30), on, 1, bc);
            add_hit(ui, x, y + P(50), bw + gap, bh + P(12), HIT_OPT, o * 16 + i);
        }
        if (o != OPT_CLOCK && o != OPT_SORT) y += rh;
    }
    { // Hidden apps
        int nh = count_hidden(ui), hv = ui_find_cat(ui, "Hidden");
        char hb[64];
        text(c, M, y + P(38), "Hidden apps", P(30), 1, T->ink);
        if (nh && hv >= 0) {
            int bw = (W - 2 * M - gap) / 2, bh = rh - P(70);
            snprintf(hb, sizeof hb, "Show %d hidden ›", nh);
            button(c, M, y + P(56), bw, bh, hb, P(30), 0, 1, head_accent());
            add_hit(ui, M, y + P(50), bw + gap, bh + P(12), HIT_CAT, hv);
            text(c, M + bw + 2 * gap, y + P(56) + bh / 2 + P(10), "Hold one to unhide it.", P(26), 0, T->sub);
        } else text(c, M, y + P(56) + (rh - P(70)) / 2 + P(10), "None. Press and hold an app, then Hide, to keep it out of the lists.", P(26), 0, T->sub);
        y += rh;
    }
    char buf[128];
    snprintf(buf, sizeof buf, "kt-home 2 · %d apps · built %s", ui->napps, __DATE__);
    text(c, M, y + P(40), buf, P(24), 0, T->sub);
    text(c, M, y + P(76), "Press and hold an app to open it, pin it to Home or hide it. Swipe sideways to turn pages.", P(22), 0, T->sub);
}

void ui_pick_tries(UI *ui, int daynum)
{
    static int cand[MAX_APPS];
    int n = 0;
    for (int i = 0; i < ui->napps; i++) {
        const App *a = &ui->apps[i];
        if (a->uses || a->fav || a->saved || a->hidden) continue;
        int rec = 0;
        for (int k = 0; k < ui->nrecent; k++) rec |= ui->recent[k] == i;
        if (!rec) cand[n++] = i;
    }
    ui->ntries = 0;
    unsigned s = (unsigned)daynum * 2654435761u + 12345u;
    for (int k = 0; k < 5 && n > 0; k++) { // a partial shuffle seeded by the day
        s = s * 1103515245u + 12345u;
        int j = (int)((s >> 8) % (unsigned)n);
        ui->tries[ui->ntries++] = cand[j];
        cand[j] = cand[--n];
    }
}

int ui_theme_now(const UI *ui)
{
    int t = ui->set.theme >= 0 && ui->set.theme < NTHEMES ? ui->set.theme : 0;
    if (ui->set.night_auto && ui->st.have_time && (ui->st.now.tm_hour >= 20 || ui->st.now.tm_hour < 7)) t = THEME_NIGHT;
    return t;
}

// App menu (press and hold an app): a sheet at the bottom with the app's name, category and
// description, and Open / Pin / Groups / Hide / Cancel. The screen behind it is inert; a tap above
// closes it. "Groups…" turns the sheet into the group list: tap a group to add the app to it or take
// it out, or New group to name one.
static void render_menu(UI *ui, Canvas *c)
{
    const App *a = &ui->apps[ui->menu - 1];
    const int W = c->w, H = c->h, pad = P(36), gap = P(16);
    char lines[3][160], buf[192];
    int sheet = ui->menu_groups;
    int dn = !sheet && a->desc[0] ? wrap(lines, 3, a->desc, FP(28), 0, W - 2 * pad) : 0;
    int ic = P(116), bh = P(104);
    int grows = (ui->ngroups + 1) / 2;
    int body = sheet ? P(56) + grows * (bh + gap) + bh : dn * FP(40) + (dn ? P(16) : 0) + bh;
    int sh = P(36) + ic + P(26) + body + P(44);
    int y0 = H - sh;
    if (y0 < 0) y0 = 0;
    ui->nhits = 0;
    add_hit(ui, 0, 0, W, y0 > 0 ? y0 : 1, HIT_MENU, MENU_CLOSE);
    Col acc = head_accent(), bg = T->night ? GREY(22) : WHITE;
    rrect(c, -P(4), y0, W + P(8), sh + P(60), P(40), P(5), acc, bg);
    int y = y0 + P(36);
    monogram(c, pad, y, ic, a, 1);
    int tx = pad + ic + P(26);
    fit(buf, sizeof buf, a->label, P(46), 1, W - pad - tx);
    text(c, tx, y + P(54), buf, P(46), 1, T->ink);
    const char *st = a->hidden ? "hidden" : a->saved ? "game in progress" : a->isnew ? "new" : NULL;
    int ing = 0;
    for (int g = 0; g < ui->ngroups; g++) ing += a->grp >> g & 1;
    if (sheet) snprintf(buf, sizeof buf, "%s · in %d group%s", a->cat, ing, ing == 1 ? "" : "s");
    else if (a->uses > 0 && !st) snprintf(buf, sizeof buf, "%s · opened %d time%s", a->cat, a->uses, a->uses == 1 ? "" : "s");
    else if (st) snprintf(buf, sizeof buf, "%s · %s", a->cat, st);
    else snprintf(buf, sizeof buf, "%s", a->cat);
    char sub[192];
    fit(sub, sizeof sub, buf, P(28), 0, W - pad - tx);
    text(c, tx, y + P(98), sub, P(28), 0, T->mono ? BLACK : cat_color(a->cat));
    y += ic + P(26);
    if (sheet) {
        text(c, pad, y + P(34), ui->ngroups ? "Tap a group to add this app or take it out:" : "No groups yet. Make one, and it gets a row on Home:", P(28), 0, T->sub);
        y += P(56);
        int gw = (W - 2 * pad - gap) / 2;
        for (int g = 0; g < ui->ngroups; g++) {
            int x = pad + (g % 2) * (gw + gap), gy = y + (g / 2) * (bh + gap);
            int in = a->grp >> g & 1;
            fit(buf, sizeof buf, ui->groups[g], P(32), 1, gw - P(150));
            button(c, x, gy, gw, bh, buf, P(32), in, 1, acc);
            if (in) { // a tick: this app is in the group
                Col tk = luma(acc) > 160 ? BLACK : WHITE;
                float tx0 = x + P(34), ty0 = gy + bh / 2.0f;
                seg(c, tx0, ty0, tx0 + P(14), ty0 + P(14), P(7), tk);
                seg(c, tx0 + P(14), ty0 + P(14), tx0 + P(40), ty0 - P(16), P(7), tk);
            }
            add_hit(ui, x - gap / 2, gy - gap / 2, gw + gap, bh + gap, HIT_GROUP, g);
        }
        y += grows * (bh + gap);
        int full = ui->ngroups >= MAX_GROUPS;
        button(c, pad, y, gw, bh, full ? "8 groups (the most)" : "+ New group", P(32), 0, !full, acc);
        if (!full) add_hit(ui, pad - gap / 2, y - gap / 2, gw + gap, bh + gap, HIT_GROUP, GROUP_NEW);
        button(c, pad + gw + gap, y, gw, bh, "Done", P(32), 0, 1, acc);
        add_hit(ui, pad + gw + gap / 2, y - gap / 2, gw + gap, bh + gap, HIT_MENU, MENU_CLOSE);
        return;
    }
    for (int i = 0; i < dn; i++) text(c, pad, y + FP(30) + i * FP(40), lines[i], FP(28), 0, T->sub);
    y += dn * FP(40) + (dn ? P(16) : 0);
    struct { const char *l; int arg, on; } b[5] = {
        { "Open", MENU_OPEN, 1 }, { a->fav ? "Unpin" : "Pin to Home", MENU_PIN, 0 }, { "Groups…", MENU_GROUPS, 0 },
        { a->hidden ? "Unhide" : "Hide", MENU_HIDE, 0 }, { "Cancel", MENU_CLOSE, 0 },
    };
    int bw = (W - 2 * pad - 4 * gap) / 5;
    for (int i = 0; i < 5; i++) {
        int x = pad + i * (bw + gap);
        fit(buf, sizeof buf, b[i].l, P(29), 1, bw - P(16));
        button(c, x, y, bw, bh, buf, P(29), b[i].on, 1, acc);
        add_hit(ui, x - gap / 2, y - gap / 2, bw + gap, bh + gap, HIT_MENU, b[i].arg);
    }
}

static void render_screen(UI *ui, Canvas *c);

void ui_render(UI *ui, Canvas *c)
{
    if (ui->menu < 0 || ui->menu > ui->napps) ui->menu = 0;
    render_screen(ui, c);
    if (ui->menu) render_menu(ui, c);
}

static void render_screen(UI *ui, Canvas *c)
{
    const int W = c->w, H = c->h;
    S = W / 1072.0f;
    TX = ui->set.large ? 1.25f : 1;
    if (ui->set.theme < 0 || ui->set.theme >= NTHEMES) ui->set.theme = 0;
    if (ui->set.layout < 0 || ui->set.layout >= NLAYOUTS) ui->set.layout = 0;
    T = &themes[ui_theme_now(ui)];
    const int M = P(32);
    char title[96], sub[128];

    fill(c, 0, 0, W, H, T->bg);
    ui->nhits = 0;
    ui->clock_y0 = ui->clock_y1 = 0;
    int y = render_status(ui, c);
    ui->status_h = y;
    const char *cn = ui->cats[ui->cat];

    if (ui->mode == MODE_HOME) {
        snprintf(sub, sizeof sub, "%d apps · press and hold one to pin or hide it", ui->napps - count_hidden(ui));
        y += render_header(ui, c, y, "Claude Apps", sub, 0);
        y += P(16);
        y += render_tabs(ui, c, y) + P(22);
        render_home(ui, c, y, H - P(20));
        toast_draw(ui, c, H - P(120));
        return;
    }
    if (ui->mode == MODE_SETTINGS) {
        y += render_header(ui, c, y, "Settings", "Make the launcher yours", 1);
        render_settings(ui, c, y + P(24), H - P(20));
        toast_draw(ui, c, H - P(120));
        return;
    }
    if (ui->mode == MODE_NAME) {
        y += render_header(ui, c, y, "New group", "Name it, then tap Make", 1);
        render_name(ui, c, y + P(16));
        toast_draw(ui, c, kb_top(c) - P(110));
        return;
    }
    if (ui->mode == MODE_SEARCH) {
        snprintf(sub, sizeof sub, "Search %d apps by name or description", ui->napps - count_hidden(ui));
        y += render_header(ui, c, y, "Search", sub, 1);
        render_search(ui, c, y + P(16));
        toast_draw(ui, c, kb_top(c) - P(110));
        return;
    }
    // MODE_APPS
    Col acc = ui->cat == 0 ? (T->night ? GREY(220) : GREY(40)) : cat_color(cn);
    int pseudo = is_pseudo(cn);
    snprintf(title, sizeof title, "%s", !strcmp(cn, "All") ? "All apps" : !strcmp(cn, "Favorites") ? "Pinned" : !strcmp(cn, "Hidden") ? "Hidden apps" : cn[0] == '@' ? cn + 1 : cn);
    snprintf(sub, sizeof sub, "%d app%s · page %d of %d", ui->nview, ui->nview == 1 ? "" : "s", ui->page + 1, ui_pages(ui));
    y += render_header(ui, c, y, title, sub, pseudo);
    y += P(16);
    y += render_tabs(ui, c, y) + P(24);
    int fy = H - P(140);
    if (ui->index_mode) render_index(ui, c, y + P(10), fy - P(24) - y, acc);
    else render_grid(ui, c, y, fy - P(24));
    if (!ui->nview) text(c, M, y + P(60), !strcmp(cn, "Favorites") ? "Nothing pinned yet: press and hold any app, then Pin." : !strcmp(cn, "Hidden") ? "No hidden apps." : "No apps here.", P(32), 0, T->sub);
    else if (cn[0] == '@' && ui->page == ui_pages(ui) - 1 && ui->nview % ui_per_page(ui) && ui->nview % ui_per_page(ui) <= ui_per_page(ui) - lcols(ui))
        text(c, M, fy - P(50), "Press and hold an app, then Groups, to take it out of this group.", P(24), 0, T->sub);
    render_footer(ui, c, acc);
    toast_draw(ui, c, fy - P(100));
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

int ui_launch_index(const UI *ui, const Hit *h)
{
    if (!h) return -1;
    if (h->kind == HIT_MENU) return h->arg == MENU_OPEN && ui->menu > 0 && ui->menu <= ui->napps ? ui->menu - 1 : -1;
    if (h->kind == HIT_APP) return h->arg >= 0 && h->arg < ui->napps ? h->arg : -1;
    if (h->kind == HIT_MONITOR) {
        int i = ui_find_app(ui, "sysmon");
        return i >= 0 ? i : ui_find_app(ui, "sysinfo");
    }
    return -1;
}

// rebuild the current view after a pin or hide changed it, keeping the page when it still exists
static void refresh_view(UI *ui)
{
    int page = ui->page;
    if (ui->mode == MODE_SEARCH) ui_search(ui);
    else ui_set_cat(ui, ui->cat);
    if (page < ui_pages(ui)) ui->page = page;
}

static void toggle_pin(UI *ui, App *a)
{
    if (a->fav) a->fav = 0;
    else { // a new pin goes last
        int mx = 0;
        for (int i = 0; i < ui->napps; i++) if (ui->apps[i].fav > mx) mx = ui->apps[i].fav;
        a->fav = mx + 1;
    }
    ui->dirty_favs = 1;
    snprintf(ui->toast, sizeof ui->toast, a->fav ? "Pinned %s to Home" : "Unpinned %s", a->label);
    add_view(ui, "Favorites");
    if (ui->mode == MODE_APPS && !strcmp(ui->cats[ui->cat], "Favorites")) refresh_view(ui);
}

static void toggle_hidden(UI *ui, App *a)
{
    a->hidden = !a->hidden;
    ui->dirty_hidden = 1;
    if (a->hidden && a->fav) { a->fav = 0; ui->dirty_favs = 1; } // a hidden app is not pinned either
    if (a->hidden) {
        add_view(ui, "Hidden");
        snprintf(ui->toast, sizeof ui->toast, "Hid %s · Settings lists hidden apps", a->label);
    } else snprintf(ui->toast, sizeof ui->toast, "%s is back in the lists", a->label);
    // today's "Try something new" picks never include a hidden app
    for (int k = 0; k < ui->ntries; k++)
        if (ui->apps[ui->tries[k]].hidden) { memmove(ui->tries + k, ui->tries + k + 1, (ui->ntries - k - 1) * sizeof ui->tries[0]); ui->ntries--; k--; }
    refresh_view(ui);
}

int ui_longpress(UI *ui, const Hit *h)
{
    if (!h || h->kind != HIT_APP || h->arg < 0 || h->arg >= ui->napps) return UI_IGNORED;
    ui->menu = h->arg + 1;
    ui->menu_groups = 0;
    return UI_REDRAW;
}

// back from the name screen to where the group was asked for (search keeps its query)
static void leave_name(UI *ui)
{
    int prev = ui->gname_prev;
    if (prev < MODE_HOME || prev > MODE_SETTINGS) prev = MODE_HOME;
    ui->mode = prev;
    ui->gname[0] = 0;
    if (prev == MODE_SEARCH) ui_search(ui);
    if (prev == MODE_APPS) refresh_view(ui);
}

// add the app to group g, or take it out (a group with no apps left goes)
static void toggle_group(UI *ui, App *a, int g)
{
    char name[GROUP_NAME];
    snprintf(name, sizeof name, "%s", ui->groups[g]);
    a->grp ^= 1u << g;
    ui->dirty_groups = 1;
    if (a->grp >> g & 1) snprintf(ui->toast, sizeof ui->toast, "Added %s to %s", a->label, name);
    else if (group_members(ui, g)) snprintf(ui->toast, sizeof ui->toast, "Took %s out of %s", a->label, name);
    else {
        int viewing = ui->mode == MODE_APPS && group_of_cat(ui, ui->cats[ui->cat]) == g;
        drop_group(ui, g);
        sync_group_views(ui);
        snprintf(ui->toast, sizeof ui->toast, "%s had no apps left, so it is gone", name);
        if (viewing) { ui->mode = MODE_HOME; ui->menu = ui->menu_groups = 0; return; }
    }
    if (ui->mode == MODE_APPS && ui->cats[ui->cat][0] == '@') refresh_view(ui);
}

int ui_apply(UI *ui, const Hit *h)
{
    if (!h) return UI_IGNORED;
    if (ui->menu && h->kind != HIT_MENU && h->kind != HIT_GROUP) { ui->menu = ui->menu_groups = 0; return UI_REDRAW; } // a swipe or a stale target: just close the menu
    switch (h->kind) {
    case HIT_GROUP: {
        if (ui->mode == MODE_NAME && h->arg == GROUP_CREATE) {
            int ai = ui->gname_app;
            char cl[GROUP_NAME];
            clean_group_name(cl, ui->gname);
            if (!cl[0]) { snprintf(ui->toast, sizeof ui->toast, "Type a name for the group first"); return UI_REDRAW; }
            int existed = find_group(ui, cl) >= 0, g = add_group(ui, cl);
            if (g < 0 || ai < 0 || ai >= ui->napps) { leave_name(ui); return UI_REDRAW; }
            ui->apps[ai].grp |= 1u << g;
            ui->dirty_groups = 1;
            sync_group_views(ui);
            if (existed) snprintf(ui->toast, sizeof ui->toast, "Added %s to %s", ui->apps[ai].label, ui->groups[g]);
            else snprintf(ui->toast, sizeof ui->toast, "Made %s with %s in it", ui->groups[g], ui->apps[ai].label);
            leave_name(ui);
            return UI_REDRAW;
        }
        int ai = ui->menu - 1;
        if (!ui->menu_groups || ai < 0 || ai >= ui->napps) return UI_IGNORED;
        if (h->arg == GROUP_NEW) {
            if (ui->ngroups >= MAX_GROUPS) return UI_IGNORED;
            int prev = ui->mode;
            ui_set_mode(ui, MODE_NAME);
            ui->gname_app = ai;
            ui->gname_prev = prev;
            return UI_REDRAW;
        }
        if (h->arg < 0 || h->arg >= ui->ngroups) return UI_IGNORED;
        toggle_group(ui, &ui->apps[ai], h->arg);
        return UI_REDRAW;
    }
    case HIT_MENU: {
        int ai = ui->menu - 1;
        if (ai < 0 || ai >= ui->napps) { ui->menu = ui->menu_groups = 0; return UI_REDRAW; }
        if (h->arg == MENU_OPEN) return UI_LAUNCH;
        if (h->arg == MENU_GROUPS) { ui->menu_groups = 1; return UI_REDRAW; }
        ui->menu = ui->menu_groups = 0;
        if (h->arg == MENU_PIN) toggle_pin(ui, &ui->apps[ai]);
        if (h->arg == MENU_HIDE) toggle_hidden(ui, &ui->apps[ai]);
        return UI_REDRAW;
    }
    case HIT_EXIT: return UI_EXIT;
    case HIT_APP: return ui_launch_index(ui, h) >= 0 ? UI_LAUNCH : UI_IGNORED;
    case HIT_MONITOR: return ui_launch_index(ui, h) >= 0 ? UI_LAUNCH : UI_IGNORED;
    case HIT_HOME:
        if (ui->mode == MODE_HOME) return UI_IGNORED;
        ui_set_mode(ui, MODE_HOME);
        return UI_REDRAW;
    case HIT_BACK:
        if (ui->mode == MODE_NAME) { leave_name(ui); return UI_REDRAW; }
        ui_set_mode(ui, ui->mode == MODE_APPS && !strcmp(ui->cats[ui->cat], "Hidden") ? MODE_SETTINGS : MODE_HOME);
        return UI_REDRAW;
    case HIT_SEARCH:
        ui_set_mode(ui, MODE_SEARCH);
        return UI_REDRAW;
    case HIT_SETTINGS:
        ui_set_mode(ui, MODE_SETTINGS);
        return UI_REDRAW;
    case HIT_CAT:
        if (ui->mode == MODE_APPS && h->arg == ui->cat) return UI_IGNORED;
        ui->mode = MODE_APPS;
        ui_set_cat(ui, h->arg);
        return UI_REDRAW;
    case HIT_KEY: {
        if (ui->mode == MODE_NAME) {
            size_t n = strlen(ui->gname);
            if (h->arg == KEY_BKSP) { if (!n) return UI_IGNORED; ui->gname[n - 1] = 0; }
            else if (h->arg == KEY_CLEAR) { if (!n) return UI_IGNORED; ui->gname[0] = 0; }
            else if (n + 1 < sizeof ui->gname && !(h->arg == ' ' && (n == 0 || ui->gname[n - 1] == ' '))) { ui->gname[n] = (char)h->arg; ui->gname[n + 1] = 0; }
            else return UI_IGNORED;
            return UI_KEY;
        }
        if (ui->mode != MODE_SEARCH) return UI_IGNORED;
        size_t n = strlen(ui->query);
        if (h->arg == KEY_BKSP) { if (!n) return UI_IGNORED; ui->query[n - 1] = 0; }
        else if (h->arg == KEY_CLEAR) { if (!n) return UI_IGNORED; ui->query[0] = 0; }
        else if (n + 1 < sizeof ui->query && !(h->arg == ' ' && (n == 0 || ui->query[n - 1] == ' '))) { ui->query[n] = (char)h->arg; ui->query[n + 1] = 0; }
        else return UI_IGNORED;
        ui_search(ui);
        return UI_KEY;
    }
    case HIT_OPT: {
        int o = h->arg / 16, v = h->arg % 16;
        Settings *s = &ui->set;
        Settings old = *s;
        if (o == OPT_THEME && v < NTHEMES) { s->theme = v; s->night_auto = 0; }
        if (o == OPT_THEME && v == NTHEMES) { s->night_auto = 1; if (s->theme == THEME_NIGHT) s->theme = THEME_CLAUDE; }
        if (o == OPT_LAYOUT && v < NLAYOUTS) s->layout = v;
        if (o == OPT_START && v < NSTARTS) s->start = v;
        if (o == OPT_CLOCK) s->clock24 = v == 0;
        if (o == OPT_DESCS) s->descs = v == 0;
        if (o == OPT_IDLE) s->idle_min = idle_choices[v & 3];
        if (o == OPT_SORT && v < NSORTS) s->sort = v;
        if (o == OPT_TEXT && v < 2) s->large = v;
        if (o == OPT_HOME && v < NHOMESECS) s->home ^= 1 << v;
        if (o == OPT_HOME && v == NHOMESECS) s->try_today = !s->try_today;
        if (!memcmp(&old, s, sizeof old)) return UI_IGNORED;
        ui->dirty_settings = 1;
        return UI_REDRAW;
    }
    case HIT_LIGHTSET: {
        Status *s = &ui->st;
        if (s->light < 0 || s->light_max <= 0) return UI_IGNORED;
        int v = (s->light_max * h->arg + 50) / 100;
        if (v == s->light) return UI_IGNORED;
        s->light = v;
        ui->light_req = v + 1;
        return UI_REDRAW;
    }
    case HIT_LIGHT: {
        Status *s = &ui->st;
        if (s->light < 0 || s->light_max <= 0) return UI_IGNORED;
        int step = s->light_max / 10 > 0 ? s->light_max / 10 : 1;
        int v = s->light + h->arg * step;
        if (v < 0) v = 0;
        if (v > s->light_max) v = s->light_max;
        if (v == s->light) return UI_IGNORED;
        s->light = v;
        ui->light_req = v + 1;
        return UI_REDRAW;
    }
    case HIT_PREV:
        if (ui->page == 0) return UI_IGNORED;
        ui->page--;
        ui->index_mode = 0;
        return ui->mode == MODE_SEARCH ? UI_KEY : UI_REDRAW;
    case HIT_JUMP: {
        if (ui->mode != MODE_APPS) return UI_IGNORED;
        int pages = ui_pages(ui);
        if (pages <= 1) return UI_IGNORED;
        int p = ui->page + h->arg;
        if (p >= pages) p = (ui->page == pages - 1) ? 0 : pages - 1;
        if (p < 0) p = (ui->page == 0) ? pages - 1 : 0;
        ui->page = p;
        return UI_REDRAW;
    }
    case HIT_INDEX:
        if (ui->mode != MODE_APPS) return UI_IGNORED;
        if (ui->nview <= ui_per_page(ui) && !ui->index_mode) return UI_IGNORED;
        ui->index_mode = !ui->index_mode;
        return UI_REDRAW;
    case HIT_LETTER:
        ui->page = h->arg;
        ui->index_mode = 0;
        return UI_REDRAW;
    case HIT_NEXT:
        if (ui->mode == MODE_SEARCH) { ui->page++; return UI_KEY; } // the render clamps it
        if (ui->mode != MODE_APPS || ui->page >= ui_pages(ui) - 1) return UI_IGNORED;
        ui->page++;
        ui->index_mode = 0;
        return UI_REDRAW;
    }
    return UI_IGNORED;
}
