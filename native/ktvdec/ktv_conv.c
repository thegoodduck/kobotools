// ktv_conv: YUV 4:2:0 -> BGRX / RGBX / Y8 with bilinear scaling and rotation in one pass (see ktv_conv.h).
//
// Each output row: blend the two nearest source rows (vertical bilinear), scale the line to the output
// width (horizontal bilinear), then convert to colour and store. When the output is taller than the
// source, source lines are scaled horizontally first (each once, two kept) and blended at the output
// width. For rot 90 / 270 the source planes are rotated first (8x8 byte transposes), then scaled the
// same way. Chroma is scaled to half the output width, as swscale does for packed RGB output, and each
// U/V pair serves two pixels.
//
// Fixed point, the same in the NEON and the C code (both give identical bytes):
//   bilinear weights are 7-bit (0..128): v = (a * (128 - w) + b * w + 64) >> 7
//   colour, BT.601 limited range (what swscale uses for yuv420p when nobody sets the colorspace):
//     yq = ((Y * 149) >> 1) - 1192                 (1.164 * 64 * (Y - 16))
//     R = yq + 102 V'   G = yq - 25 U' - 52 V'   B = yq + 129 U'   (U' = U - 128, V' = V - 128; x 64)
//     out = clamp((x + 32) >> 6)
//   grey: out = clamp(((Y - 16) * 149 + 64) >> 7)   (limited -> full range, like swscale's gray8)
// Horizontal scaling with NEON uses table lookups (vtbl) per 16 (or 8) outputs: they must come from one
// 16-byte window, true for 8 outputs at scale factors up to 2 (ktv_conv_supported() checks), and for 16
// when enlarging or shrinking by less than about 7%.
#include "ktv_conv.h"

#include <stdlib.h>
#include <string.h>

#if defined(__ARM_NEON) || defined(__ARM_NEON__)
#include <arm_neon.h>
#define KTV_NEON 1
#endif

#define PAD 48

typedef struct {
    int fmt, hyst;                   // the tables are for this format and hysteresis (hyst -1: none yet)
    uint8_t dt[64], da[64], db[64];  // per Bayer cell: Y8D2 thresholds A, B; Y8D16 t, up, dn + 17 (dither_tables)
} KtvDither;

struct KtvConv {
    int sw, sh, fw, fh, rot, fmt;
    int cw, ch, fcw;                 // chroma source width / height, chroma output width (fw / 2)
    // horizontal: per output (padded to a multiple of 16) source index and weight; per block of 16
    // (or 8) outputs the window start and their offsets in it
    int *xy, *xc, *by, *bc;
    uint8_t *wxy, *wxc, *ry, *rc;
    int vt_y, vt_c;                  // vtbl block: 16 or 8 outputs whose sources fit 16 bytes (0: none)
    int hid_y, hid_c;                // horizontal size unchanged (no horizontal scaling)
    int hf_y, hf_c;                  // scale source lines horizontally first, keep 2, then blend (taller output)
    int ck[3][2];                    // source line held in each of those 2 slots per plane (-1 none)
    uint8_t *cb[3][2];
    // vertical: per output row source row and weight (luma, chroma)
    int *yy, *yc;
    uint8_t *wyy, *wyc;
    uint8_t *vy, *vu, *vv;           // vertically blended source lines (+ PAD)
    uint8_t *hy, *hu, *hv;           // horizontally scaled lines (+ PAD)
    uint8_t *rot_y, *rot_u, *rot_v;  // the source planes rotated (rot 90 / 270)
    uint8_t *gl;                     // dithered formats: the grey line before dithering (+ PAD)
    KtvDither dq;                    // dither tables
};

int ktv_conv_supported(int sw, int sh, int fw, int fh) {
    if (sw < 2 || sh < 2 || fw < 2 || fh < 2 || (fw & 1) || (fh & 1)) return 0;
    if (sw > 2 * fw || sh > 2 * fh) return 0;     // downscaling more than 2x would need a box filter
    if (sw > 8192 || sh > 8192 || fw > 8192 || fh > 8192) return 0;
    return 1;
}

// output i of n_out <- source position (i + 0.5) * n_in / n_out - 0.5, as index + 7-bit weight
static void map_axis(int n_out, int n_in, int n_tab, int *idx, uint8_t *w) {
    for (int i = 0; i < n_tab; i++) {
        int k = i < n_out ? i : n_out - 1;
        int64_t pos = ((int64_t)(2 * k + 1) * n_in * 65536) / (2 * n_out) - 32768;
        int xi, f;
        if (pos <= 0) { xi = 0; f = 0; }
        else {
            xi = (int)(pos >> 16);
            f = (int)(((pos & 0xffff) + 256) >> 9);
            if (f >= 128) { xi++; f = 0; }
        }
        if (xi >= n_in - 1) { xi = n_in - 1; f = 0; }
        idx[i] = xi; w[i] = (uint8_t)f;
    }
}

// vtbl blocks: for each blk outputs the window start and offsets; 0 if a window is wider than 16
static int map_blocks1(int n_tab, const int *idx, int *base, uint8_t *rel, int blk) {
    for (int b = 0; b < n_tab / blk; b++) {
        int s = idx[b * blk];
        base[b] = s;
        for (int j = 0; j < blk; j++) {
            int r = idx[b * blk + j] - s;
            if (r < 0 || r > 14) return 0;
            rel[b * blk + j] = (uint8_t)r;
        }
    }
    return 1;
}
// 16 outputs a window when they fit (enlarging or shrinking a little), else 8; 0: plain C
static int map_blocks(int n_tab, const int *idx, int *base, uint8_t *rel) {
    return map_blocks1(n_tab, idx, base, rel, 16) ? 16 : (map_blocks1(n_tab, idx, base, rel, 8) ? 8 : 0);
}

void ktv_conv_free(KtvConv **pc) {
    KtvConv *c = *pc;
    if (!c) return;
    free(c->xy); free(c->xc); free(c->by); free(c->bc); free(c->wxy); free(c->wxc); free(c->ry); free(c->rc);
    free(c->yy); free(c->yc); free(c->wyy); free(c->wyc);
    free(c->vy); free(c->vu); free(c->vv); free(c->hy); free(c->hu); free(c->hv);
    free(c->rot_y); free(c->rot_u); free(c->rot_v); free(c->gl);
    for (int p = 0; p < 3; p++) { free(c->cb[p][0]); free(c->cb[p][1]); }
    free(c);
    *pc = NULL;
}

static KtvConv *setup(int sw, int sh, int fw, int fh, int rot, int fmt) {
    KtvConv *c = calloc(1, sizeof *c);
    if (!c) return NULL;
    int grey = fmt >= KTV_Y8;        // grey and the dithered greys: luma only
    c->sw = sw; c->sh = sh; c->fw = fw; c->fh = fh; c->rot = rot; c->fmt = fmt;
    c->cw = (sw + 1) / 2; c->ch = (sh + 1) / 2; c->fcw = fw / 2;
    int ny = (fw + 15) & ~15, nc = (c->fcw + 15) & ~15;
    c->xy = malloc(ny * sizeof(int)); c->wxy = malloc(ny); c->by = malloc(ny / 8 * sizeof(int)); c->ry = malloc(ny);
    c->xc = malloc(nc * sizeof(int)); c->wxc = malloc(nc); c->bc = malloc(nc / 8 * sizeof(int)); c->rc = malloc(nc);
    c->yy = malloc(fh * sizeof(int)); c->wyy = malloc(fh); c->yc = malloc(fh * sizeof(int)); c->wyc = malloc(fh);
    c->vy = malloc(sw + PAD); c->vu = malloc(c->cw + PAD); c->vv = malloc(c->cw + PAD);
    c->hy = malloc(ny + PAD); c->hu = malloc(nc + PAD); c->hv = malloc(nc + PAD);
    if (rot) {   // sw x sh here is the rotated source: planes of sw x sh and cw x ch
        c->rot_y = malloc((size_t)sw * sh + PAD);
        c->rot_u = grey ? NULL : malloc((size_t)c->cw * c->ch + PAD);
        c->rot_v = grey ? NULL : malloc((size_t)c->cw * c->ch + PAD);
    }
    if (!c->xy || !c->wxy || !c->by || !c->ry || !c->xc || !c->wxc || !c->bc || !c->rc || !c->yy || !c->wyy ||
        !c->yc || !c->wyc || !c->vy || !c->vu || !c->vv || !c->hy || !c->hu || !c->hv ||
        (rot && (!c->rot_y || (!grey && (!c->rot_u || !c->rot_v)))) ||
        (fmt > KTV_Y8 && !(c->gl = malloc(fw + PAD)))) {
        ktv_conv_free(&c);
        return NULL;
    }
    map_axis(fw, sw, ny, c->xy, c->wxy);
    map_axis(c->fcw, c->cw, nc, c->xc, c->wxc);
    map_axis(fh, sh, fh, c->yy, c->wyy);
    map_axis(fh, c->ch, fh, c->yc, c->wyc);
    c->vt_y = map_blocks(ny, c->xy, c->by, c->ry);
    c->vt_c = map_blocks(nc, c->xc, c->bc, c->rc);
    c->hid_y = fw == sw; c->hid_c = c->fcw == c->cw;
    // a taller output reuses each source line for several output lines: scaling the source lines
    // horizontally once each, then blending vertically at the output width, does less work
    c->hf_y = !c->hid_y && fh > sh;
    c->hf_c = !grey && !c->hid_c && fh > c->ch;
    c->dq.hyst = -1;
    for (int p = 0; p < 3; p++)
        for (int k = 0; k < 2; k++) {
            int need = p == 0 ? c->hf_y : c->hf_c;
            c->ck[p][k] = -1;
            if (need && !(c->cb[p][k] = malloc((p ? nc : ny) + PAD))) { ktv_conv_free(&c); return NULL; }
        }
    return c;
}

// ---------------------------------------------------------------- line kernels
// d[0..n) = blend of rows a and b with weight w (0..128); pad: then PAD bytes copying the last one.
// over: a and b are our own padded lines, so the NEON loop may run up to 15 bytes past n.
static void vblend(uint8_t *d, const uint8_t *a, const uint8_t *b, int w, int n, int pad, int over) {
#ifndef KTV_NEON
    (void)over;
#endif
    if (w == 0) memcpy(d, a, n);
    else {
        int i = 0;
#ifdef KTV_NEON
        int m = over ? (n + 15) & ~15 : n;
        uint8x8_t wa = vdup_n_u8((uint8_t)(128 - w)), wb = vdup_n_u8((uint8_t)w);
        for (; i + 16 <= m; i += 16) {
            uint8x16_t x = vld1q_u8(a + i), y = vld1q_u8(b + i);
            uint16x8_t lo = vmlal_u8(vmull_u8(vget_low_u8(x), wa), vget_low_u8(y), wb);
            uint16x8_t hi = vmlal_u8(vmull_u8(vget_high_u8(x), wa), vget_high_u8(y), wb);
            vst1q_u8(d + i, vcombine_u8(vrshrn_n_u16(lo, 7), vrshrn_n_u16(hi, 7)));
        }
#endif
        for (; i < n; i++) d[i] = (uint8_t)((a[i] * (128 - w) + b[i] * w + 64) >> 7);
    }
    if (pad) memset(d + n, d[n - 1], PAD);
}

// d[0..n_tab) = s scaled horizontally (n_tab is a multiple of 16)
static void hscale(uint8_t *d, const uint8_t *s, int n_tab, const int *idx, const uint8_t *w,
                   const int *base, const uint8_t *rel, int vt) {
#ifdef KTV_NEON
    if (vt == 16) {
        const uint8x16_t one = vdupq_n_u8(1), full = vdupq_n_u8(128);
        for (int b = 0; b < n_tab / 16; b++) {
            uint8x8x2_t t;
            t.val[0] = vld1_u8(s + base[b]);
            t.val[1] = vld1_u8(s + base[b] + 8);
            uint8x16_t ia = vld1q_u8(rel + b * 16), wb = vld1q_u8(w + b * 16);
            uint8x16_t ib = vaddq_u8(ia, one), wa = vsubq_u8(full, wb);
            uint16x8_t lo = vmlal_u8(vmull_u8(vtbl2_u8(t, vget_low_u8(ia)), vget_low_u8(wa)), vtbl2_u8(t, vget_low_u8(ib)), vget_low_u8(wb));
            uint16x8_t hi = vmlal_u8(vmull_u8(vtbl2_u8(t, vget_high_u8(ia)), vget_high_u8(wa)), vtbl2_u8(t, vget_high_u8(ib)), vget_high_u8(wb));
            vst1q_u8(d + b * 16, vcombine_u8(vrshrn_n_u16(lo, 7), vrshrn_n_u16(hi, 7)));
        }
        return;
    }
    if (vt == 8) {
        const uint8x8_t one = vdup_n_u8(1), full = vdup_n_u8(128);
        for (int b = 0; b < n_tab / 8; b++) {
            uint8x8x2_t t;
            t.val[0] = vld1_u8(s + base[b]);
            t.val[1] = vld1_u8(s + base[b] + 8);
            uint8x8_t ia = vld1_u8(rel + b * 8), wb = vld1_u8(w + b * 8);
            uint8x8_t pa = vtbl2_u8(t, ia), pb = vtbl2_u8(t, vadd_u8(ia, one));
            uint16x8_t acc = vmlal_u8(vmull_u8(pa, vsub_u8(full, wb)), pb, wb);
            vst1_u8(d + b * 8, vrshrn_n_u16(acc, 7));
        }
        return;
    }
#else
    (void)base; (void)rel; (void)vt;
#endif
    for (int i = 0; i < n_tab; i++) {
        int x = idx[i], f = w[i];
        d[i] = (uint8_t)((s[x] * (128 - f) + s[x + 1] * f + 64) >> 7);
    }
}

static inline uint8_t clamp8(int v) { return v < 0 ? 0 : (v > 255 ? 255 : (uint8_t)v); }

// n pixels of colour (n even) from y[n] and chroma lines blended vertically on the fly: u = blend of ua and
// ub with weight w (0..128), same for v (w == 0: ua / va as they are), to d (4 bytes a pixel). Blending
// here instead of into a line buffer first (vblend) saves a store and a load of every chroma byte; the
// bytes are the same as vblend + convert. The U/V terms fold in the -1192 luma offset (multiply-accumulate
// onto a constant): no sum can saturate 16 bits, so this too gives the same bytes.
static inline __attribute__((always_inline)) void yuv2rgbx_t(uint8_t *d, const uint8_t *y, const uint8_t *ua,
                                                             const uint8_t *ub, const uint8_t *va, const uint8_t *vb,
                                                             int w, int n, const int rgb, const int blend) {
    int i = 0;
#ifdef KTV_NEON
    const uint8x8_t k149 = vdup_n_u8(149), k128 = vdup_n_u8(128), xff = vdup_n_u8(255);
    const uint8x8_t wa = vdup_n_u8((uint8_t)(128 - w)), wb = vdup_n_u8((uint8_t)w);
    const int16x8_t km1192 = vdupq_n_s16(-1192), kp1192 = vdupq_n_s16(1192);
    for (; i + 16 <= n; i += 16) {
        uint8x8x2_t yv = vld2_u8(y + i);
        uint8x8_t u8 = vld1_u8(ua + i / 2), v8 = vld1_u8(va + i / 2);
        if (blend) {
            u8 = vrshrn_n_u16(vmlal_u8(vmull_u8(u8, wa), vld1_u8(ub + i / 2), wb), 7);
            v8 = vrshrn_n_u16(vmlal_u8(vmull_u8(v8, wa), vld1_u8(vb + i / 2), wb), 7);
        }
        int16x8_t us = vreinterpretq_s16_u16(vsubl_u8(u8, k128));
        int16x8_t vs = vreinterpretq_s16_u16(vsubl_u8(v8, k128));
        // U/V terms once per chroma sample (with the luma offset); the luma comes as even and odd pixels
        // (vld2), so each term serves both halves of its pixel pair as it is, and the 8-bit results are
        // zipped back into pixel order
        int16x8_t tr = vmlaq_s16(km1192, vs, vdupq_n_s16(102)), tb = vmlaq_s16(km1192, us, vdupq_n_s16(129));
        int16x8_t tg = vmlaq_s16(vmlaq_s16(kp1192, us, vdupq_n_s16(25)), vs, vdupq_n_s16(52));
        int16x8_t ye = vreinterpretq_s16_u16(vshrq_n_u16(vmull_u8(yv.val[0], k149), 1));
        int16x8_t yo = vreinterpretq_s16_u16(vshrq_n_u16(vmull_u8(yv.val[1], k149), 1));
        uint8x8x2_t R = vzip_u8(vqrshrun_n_s16(vqaddq_s16(ye, tr), 6), vqrshrun_n_s16(vqaddq_s16(yo, tr), 6));
        uint8x8x2_t G = vzip_u8(vqrshrun_n_s16(vqsubq_s16(ye, tg), 6), vqrshrun_n_s16(vqsubq_s16(yo, tg), 6));
        uint8x8x2_t B = vzip_u8(vqrshrun_n_s16(vqaddq_s16(ye, tb), 6), vqrshrun_n_s16(vqaddq_s16(yo, tb), 6));
        uint8x8x4_t p0, p1;
        p0.val[0] = rgb ? R.val[0] : B.val[0]; p0.val[2] = rgb ? B.val[0] : R.val[0];
        p1.val[0] = rgb ? R.val[1] : B.val[1]; p1.val[2] = rgb ? B.val[1] : R.val[1];
        p0.val[1] = G.val[0]; p1.val[1] = G.val[1];
        p0.val[3] = p1.val[3] = xff;
        vst4_u8(d + i * 4, p0);
        vst4_u8(d + i * 4 + 32, p1);
    }
#endif
    for (; i < n; i += 2) {
        int u = ua[i / 2], v = va[i / 2];
        if (blend) { u = (u * (128 - w) + ub[i / 2] * w + 64) >> 7; v = (v * (128 - w) + vb[i / 2] * w + 64) >> 7; }
        int us = u - 128, vs = v - 128;
        int cr = 102 * vs, cg = 25 * us + 52 * vs, cb = 129 * us;
        for (int k = 0; k < 2; k++) {
            int yq = ((y[i + k] * 149) >> 1) - 1192;
            uint8_t R = clamp8((yq + cr + 32) >> 6), G = clamp8((yq - cg + 32) >> 6), B = clamp8((yq + cb + 32) >> 6);
            uint8_t *p = d + (i + k) * 4;
            p[0] = rgb ? R : B; p[1] = G; p[2] = rgb ? B : R; p[3] = 255;
        }
    }
}
// (blend 0: one chroma line as it is, the usual case when chroma was scaled into a line buffer)
static void yuv2bgrx(uint8_t *d, const uint8_t *y, const uint8_t *ua, const uint8_t *ub, const uint8_t *va,
                     const uint8_t *vb, int w, int n) { yuv2rgbx_t(d, y, ua, ub, va, vb, w, n, 0, 0); }
static void yuv2rgbx(uint8_t *d, const uint8_t *y, const uint8_t *ua, const uint8_t *ub, const uint8_t *va,
                     const uint8_t *vb, int w, int n) { yuv2rgbx_t(d, y, ua, ub, va, vb, w, n, 1, 0); }
static void yuv2bgrx_b(uint8_t *d, const uint8_t *y, const uint8_t *ua, const uint8_t *ub, const uint8_t *va,
                       const uint8_t *vb, int w, int n) { yuv2rgbx_t(d, y, ua, ub, va, vb, w, n, 0, 1); }
static void yuv2rgbx_b(uint8_t *d, const uint8_t *y, const uint8_t *ua, const uint8_t *ub, const uint8_t *va,
                       const uint8_t *vb, int w, int n) { yuv2rgbx_t(d, y, ua, ub, va, vb, w, n, 1, 1); }

// limited -> full range grey
static void y2grey(uint8_t *d, const uint8_t *y, int n) {
    int i = 0;
#ifdef KTV_NEON
    const uint8x16_t k16 = vdupq_n_u8(16);
    const uint8x8_t k149 = vdup_n_u8(149);
    for (; i + 16 <= n; i += 16) {
        uint8x16_t t = vqsubq_u8(vld1q_u8(y + i), k16);
        uint16x8_t lo = vmull_u8(vget_low_u8(t), k149), hi = vmull_u8(vget_high_u8(t), k149);
        vst1q_u8(d + i, vcombine_u8(vqrshrn_n_u16(lo, 7), vqrshrn_n_u16(hi, 7)));
    }
#endif
    for (; i < n; i++) {
        int t = y[i] > 16 ? y[i] - 16 : 0;
        int g = (t * 149 + 64) >> 7;
        d[i] = g > 255 ? 255 : (uint8_t)g;
    }
}

// grey curve v' = A v + D (ktv_grey_curve), A in 1/64ths (0..255), D in 1/64ths of a grey level
static int curve_on, curve_a, curve_d;
void ktv_grey_curve(double a, double d) {
    curve_on = !(a == 1 && d == 0);
    curve_a = (int)(a * 64 + 0.5);
    if (curve_a < 0) curve_a = 0;
    if (curve_a > 255) curve_a = 255;
    double dd = d * 255 * 64;
    curve_d = (int)(dd < 0 ? dd - 0.5 : dd + 0.5);
    if (curve_d > 65535) curve_d = 65535;
    if (curve_d < -65535) curve_d = -65535;
}
// out = clamp((g * A + D + 32) >> 6), the same in NEON (saturating 16-bit steps) and C
void ktv_apply_curve(uint8_t *g, int n) {
    if (!curve_on) return;
    int i = 0;
#ifdef KTV_NEON
    const uint8x8_t a = vdup_n_u8((uint8_t)curve_a);
    const uint16x8_t dp = vdupq_n_u16((uint16_t)(curve_d > 0 ? curve_d : 0)), dm = vdupq_n_u16((uint16_t)(curve_d < 0 ? -curve_d : 0));
    for (; i + 16 <= n; i += 16) {
        uint8x16_t v = vld1q_u8(g + i);
        uint16x8_t lo = vqsubq_u16(vqaddq_u16(vmull_u8(vget_low_u8(v), a), dp), dm);
        uint16x8_t hi = vqsubq_u16(vqaddq_u16(vmull_u8(vget_high_u8(v), a), dp), dm);
        vst1q_u8(g + i, vcombine_u8(vqrshrn_n_u16(lo, 6), vqrshrn_n_u16(hi, 6)));
    }
#endif
    for (; i < n; i++) {
        int x = g[i] * curve_a + curve_d;   // (the 16-bit steps saturate at 0 and 65535: same result)
        if (x < 0) x = 0;
        if (x > 65535) x = 65535;
        x = (x + 32) >> 6;
        g[i] = x > 255 ? 255 : (uint8_t)x;
    }
}

// source line k of plane p, scaled horizontally (cached: lines come in order, two are kept)
static const uint8_t *hline(KtvConv *c, int p, const uint8_t *const src[3], const int srcs[3], int k) {
    if (c->ck[p][0] == k) return c->cb[p][0];
    if (c->ck[p][1] == k) return c->cb[p][1];
    int v = c->ck[p][0] > c->ck[p][1];          // replace the older (lower) line
    uint8_t *t = p ? c->vu : c->vy;            // padded copy: the vtbl window reads past the line end
    int n = p ? c->cw : c->sw;
    memcpy(t, src[p] + (size_t)k * srcs[p], n);
    memset(t + n, t[n - 1], PAD);
    if (p) hscale(c->cb[p][v], t, (c->fcw + 15) & ~15, c->xc, c->wxc, c->bc, c->rc, c->vt_c);
    else hscale(c->cb[p][v], t, (c->fw + 15) & ~15, c->xy, c->wxy, c->by, c->ry, c->vt_y);
    c->ck[p][v] = k;
    return c->cb[p][v];
}

// plane p's line for output row r (vertical index / weight from yi, wi); buf: blend buffers
static const uint8_t *pline(KtvConv *c, int p, const uint8_t *const src[3], const int srcs[3], int si, int w) {
    int n_in = p ? c->ch : c->sh, hid = p ? c->hid_c : c->hid_y, hf = p ? c->hf_c : c->hf_y;
    int nout = p ? (c->fcw + 15) & ~15 : (c->fw + 15) & ~15;
    uint8_t *vl = p == 0 ? c->vy : (p == 1 ? c->vu : c->vv);
    uint8_t *hl = p == 0 ? c->hy : (p == 1 ? c->hu : c->hv);
    int sj = si + 1 < n_in ? si + 1 : si;
    if (hf) {   // horizontal first, then blend at the output width
        const uint8_t *a = hline(c, p, src, srcs, si);
        if (w == 0) return a;
        const uint8_t *b = hline(c, p, src, srcs, sj);
        vblend(hl, a, b, w, p ? c->fcw : c->fw, 0, 1);
        return hl;
    }
    const uint8_t *a = src[p] + (size_t)si * srcs[p];
    if (w == 0 && hid) return a;                // same size: the source line as it is
    vblend(vl, a, src[p] + (size_t)sj * srcs[p], w, p ? c->cw : c->sw, !hid, 0);
    if (hid) return vl;
    if (p) hscale(hl, vl, nout, c->xc, c->wxc, c->bc, c->rc, c->vt_c);
    else hscale(hl, vl, nout, c->xy, c->wxy, c->by, c->ry, c->vt_y);
    return hl;
}

// one output row r into d
static void do_row(KtvConv *c, const uint8_t *const src[3], const int srcs[3], int r, uint8_t *d) {
    const uint8_t *ly = pline(c, 0, src, srcs, c->yy[r], c->wyy[r]);
    if (c->fmt >= KTV_Y8) {
        uint8_t *g = c->fmt == KTV_Y8 ? d : c->gl;
        y2grey(g, ly, c->fw);
        ktv_apply_curve(g, c->fw);
        return;
    }
    const uint8_t *ua, *ub, *va, *vb;
    int w = 0;
    if (c->hid_c) {
        // chroma at its own width (the usual case for exact-size pictures, where chroma only needs
        // its 2x vertical upsampling): blend the two source lines inside the colour loop
        int si = c->yc[r], sj = si + 1 < c->ch ? si + 1 : si;
        w = c->wyc[r];
        ua = src[1] + (size_t)si * srcs[1]; ub = src[1] + (size_t)sj * srcs[1];
        va = src[2] + (size_t)si * srcs[2]; vb = src[2] + (size_t)sj * srcs[2];
    } else {
        ua = ub = pline(c, 1, src, srcs, c->yc[r], c->wyc[r]);
        va = vb = pline(c, 2, src, srcs, c->yc[r], c->wyc[r]);
    }
    if (c->fmt == KTV_RGBX) (w ? yuv2rgbx_b : yuv2rgbx)(d, ly, ua, ub, va, vb, w, c->fw);
    else (w ? yuv2bgrx_b : yuv2bgrx)(d, ly, ua, ub, va, vb, w, c->fw);
}

// rotate plane s (w x h) by rot into d (h x w, line size h): 90 clockwise d(x, y) = s(y, h-1-x),
// 270: d(x, y) = s(w-1-y, x). Rotating the source (small, 1 byte a sample) and then scaling is much
// cheaper than scaling and then rotating the 4-byte output, and gives the same picture.
static void rotate_plane(uint8_t *d, const uint8_t *s, int ss, int w, int h, int rot) {
    int y = 0;
#ifdef KTV_NEON
    // 8x8 blocks: 8 source rows -> 8 output columns
    for (; y + 8 <= w; y += 8) {          // output rows y..y+7 = source columns
        int x = 0;
        for (; x + 8 <= h; x += 8) {      // output columns x..x+7 = source rows
            uint8x8_t r[8];
            for (int k = 0; k < 8; k++) {
                // output column x+k: 90 -> source row h-1-(x+k), columns y..y+7; 270 -> source row x+k, columns w-8-y..w-1-y (reversed below)
                int sr = rot == 90 ? h - 1 - (x + k) : x + k;
                int sc = rot == 90 ? y : w - 8 - y;
                r[k] = vld1_u8(s + (size_t)sr * ss + sc);
                if (rot != 90) r[k] = vrev64_u8(r[k]);
            }
            // transpose 8x8: r[k][j] -> out row j, column k
            uint8x8x2_t a0 = vtrn_u8(r[0], r[1]), a1 = vtrn_u8(r[2], r[3]), a2 = vtrn_u8(r[4], r[5]), a3 = vtrn_u8(r[6], r[7]);
            uint16x4x2_t b0 = vtrn_u16(vreinterpret_u16_u8(a0.val[0]), vreinterpret_u16_u8(a1.val[0]));
            uint16x4x2_t b1 = vtrn_u16(vreinterpret_u16_u8(a0.val[1]), vreinterpret_u16_u8(a1.val[1]));
            uint16x4x2_t b2 = vtrn_u16(vreinterpret_u16_u8(a2.val[0]), vreinterpret_u16_u8(a3.val[0]));
            uint16x4x2_t b3 = vtrn_u16(vreinterpret_u16_u8(a2.val[1]), vreinterpret_u16_u8(a3.val[1]));
            uint32x2x2_t c0 = vtrn_u32(vreinterpret_u32_u16(b0.val[0]), vreinterpret_u32_u16(b2.val[0]));
            uint32x2x2_t c1 = vtrn_u32(vreinterpret_u32_u16(b1.val[0]), vreinterpret_u32_u16(b3.val[0]));
            uint32x2x2_t c2 = vtrn_u32(vreinterpret_u32_u16(b0.val[1]), vreinterpret_u32_u16(b2.val[1]));
            uint32x2x2_t c3 = vtrn_u32(vreinterpret_u32_u16(b1.val[1]), vreinterpret_u32_u16(b3.val[1]));
            uint8_t *o = d + (size_t)y * h + x;
            vst1_u8(o + 0 * (size_t)h, vreinterpret_u8_u32(c0.val[0]));
            vst1_u8(o + 1 * (size_t)h, vreinterpret_u8_u32(c1.val[0]));
            vst1_u8(o + 2 * (size_t)h, vreinterpret_u8_u32(c2.val[0]));
            vst1_u8(o + 3 * (size_t)h, vreinterpret_u8_u32(c3.val[0]));
            vst1_u8(o + 4 * (size_t)h, vreinterpret_u8_u32(c0.val[1]));
            vst1_u8(o + 5 * (size_t)h, vreinterpret_u8_u32(c1.val[1]));
            vst1_u8(o + 6 * (size_t)h, vreinterpret_u8_u32(c2.val[1]));
            vst1_u8(o + 7 * (size_t)h, vreinterpret_u8_u32(c3.val[1]));
        }
        for (; x < h; x++)
            for (int j = 0; j < 8; j++)
                d[(size_t)(y + j) * h + x] = rot == 90 ? s[(size_t)(h - 1 - x) * ss + y + j] : s[(size_t)x * ss + w - 1 - (y + j)];
    }
#endif
    for (; y < w; y++) {
        uint8_t *o = d + (size_t)y * h;
        if (rot == 90) for (int x = 0; x < h; x++) o[x] = s[(size_t)(h - 1 - x) * ss + y];
        else for (int x = 0; x < h; x++) o[x] = s[(size_t)x * ss + w - 1 - y];
    }
}

// ---------------------------------------------------------------- dithering (Y8D2, Y8D16, Y1)
// Ordered dither with an 8x8 Bayer matrix (cell value m = 0..63, threshold T = (m + 0.5) / 64 of a level
// step) and optional hysteresis h, the same levels as tools/ktv-prerender.py's Ditherer("bayer", levels, h),
// in integers:
//   2 levels: out = y > t, t = floor(255 (2m+1) / 128). With h, the previous level p decides:
//     p white: out = y >= A, A = ceil((255 (2m+1) - 128 h) / 128); p black: out = y > B,
//     B = floor((255 (2m+1) + 128 h) / 128) (|128 y - 255 (2m+1)| < 128 h keeps p; h = 0 gives A = t + 1, B = t).
//   16 levels (byte = 17 x level): q = y / 17, r = y % 17, level O = q + (r > t), t = floor(255 (2m+1) / 1920).
//     With h and previous level P (only a step of one is held, as in the Python):
//     O = P + 1 is held while y - 17 P <= up,      up = floor((255 (2m+1) + 128 h - 1) / 1920);
//     O = P - 1 is held while y - 17 (P-1) >= dn,  dn = floor((255 (2m+1) - 128 h) / 1920) + 1.
//     (y - 17 (P-1) is -16..16 there and dn >= -16, so both are compared plus 17: y - 17 P + 34 >= dn + 17,
//     and y - 17 P + 34 is computed modulo 256, exact because the true value is 1..33.)
// The NEON and C code give the same bytes (test-conv.sh builds both).
static const uint8_t bayer8[64] = {
    0, 32, 8, 40, 2, 34, 10, 42, 48, 16, 56, 24, 50, 18, 58, 26, 12, 44, 4, 36, 14, 46, 6, 38,
    60, 28, 52, 20, 62, 30, 54, 22, 3, 35, 11, 43, 1, 33, 9, 41, 51, 19, 59, 27, 49, 17, 57, 25,
    15, 47, 7, 39, 13, 45, 5, 37, 63, 31, 55, 23, 61, 29, 53, 21 };
static int fdiv(int a, int b) { return a >= 0 ? a / b : -((-a + b - 1) / b); }   // floor(a / b), b > 0
static uint8_t clampu8(int v) { return v < 0 ? 0 : (v > 255 ? 255 : (uint8_t)v); }
static void dither_tables(KtvDither *c, int fmt, int h) {
    for (int k = 0; k < 64; k++) {
        int m = bayer8[k], o = 255 * (2 * m + 1);
        if (fmt == KTV_Y8D16) {
            c->dt[k] = (uint8_t)(o / 1920);
            c->da[k] = clampu8(fdiv(o + 128 * h - 1, 1920));
            c->db[k] = clampu8(fdiv(o - 128 * h, 1920) + 1 + 17);   // dn + 17 (dn >= -16)
        } else {
            c->dt[k] = 0;
            c->da[k] = clampu8(-fdiv(-(o - 128 * h), 128));   // ceil
            c->db[k] = clampu8(fdiv(o + 128 * h, 128));
        }
    }
    c->hyst = h; c->fmt = fmt;
}

// one row: g (grey, n pixels) -> d, the dither cells of row ay at columns ax.. (so a moved picture keeps
// the screen's pattern). d holds the previous picture's row (read for the hysteresis when h > 0).
static void dither_row(const KtvDither *c, uint8_t *d, const uint8_t *g, int n, int ax, int ay) {
    uint8_t A[16], B[16], T[16];
    const uint8_t *ra = c->da + (ay & 7) * 8, *rb = c->db + (ay & 7) * 8, *rt = c->dt + (ay & 7) * 8;
    for (int i = 0; i < 16; i++) { A[i] = ra[(ax + i) & 7]; B[i] = rb[(ax + i) & 7]; T[i] = rt[(ax + i) & 7]; }
    int i = 0, fmt = c->fmt;
#ifdef KTV_NEON
    const uint8x16_t va = vld1q_u8(A), vb = vld1q_u8(B), vt = vld1q_u8(T);
    if (fmt == KTV_Y8D2) {
        const uint8x16_t k127 = vdupq_n_u8(127);
        for (; i + 16 <= n; i += 16) {
            uint8x16_t y = vld1q_u8(g + i), p = vcgtq_u8(vld1q_u8(d + i), k127);
            vst1q_u8(d + i, vbslq_u8(p, vcgeq_u8(y, va), vcgtq_u8(y, vb)));
        }
    } else if (fmt == KTV_Y1) {
        static const uint8_t bits[16] = { 128, 64, 32, 16, 8, 4, 2, 1, 128, 64, 32, 16, 8, 4, 2, 1 };
        const uint8x16_t vbits = vld1q_u8(bits);
        for (; i + 16 <= n; i += 16) {
            uint8x16_t y = vld1q_u8(g + i);
            uint8x16_t p = vtstq_u8(vcombine_u8(vdup_n_u8(d[i / 8]), vdup_n_u8(d[i / 8 + 1])), vbits);
            uint8x16_t o = vandq_u8(vbslq_u8(p, vcgeq_u8(y, va), vcgtq_u8(y, vb)), vbits);
            uint8x8_t s = vpadd_u8(vget_low_u8(o), vget_high_u8(o));
            s = vpadd_u8(s, s);
            s = vpadd_u8(s, s);
            vst1_lane_u16((uint16_t *)(void *)(d + i / 8), vreinterpret_u16_u8(s), 0);
        }
    } else {
        const uint8x8_t k241 = vdup_n_u8(241);
        const uint8x16_t k17 = vdupq_n_u8(17), k34 = vdupq_n_u8(34);
        for (; i + 16 <= n; i += 16) {
            uint8x16_t y = vld1q_u8(g + i), pv = vld1q_u8(d + i);
            uint8x16_t q = vcombine_u8(vshr_n_u8(vshrn_n_u16(vmull_u8(vget_low_u8(y), k241), 8), 4),
                                       vshr_n_u8(vshrn_n_u16(vmull_u8(vget_high_u8(y), k241), 8), 4));
            uint8x16_t r = vmlsq_u8(y, q, k17);
            uint8x16_t ov = vmulq_u8(vsubq_u8(q, vcgtq_u8(r, vt)), k17);   // (q + (r > t)) * 17
            uint8x16_t up = vandq_u8(vceqq_u8(ov, vaddq_u8(pv, k17)), vcleq_u8(vsubq_u8(y, pv), va));
            uint8x16_t dn = vandq_u8(vceqq_u8(vaddq_u8(ov, k17), pv), vcgeq_u8(vaddq_u8(vsubq_u8(y, pv), k34), vb));
            vst1q_u8(d + i, vbslq_u8(vorrq_u8(up, dn), pv, ov));
        }
    }
#endif
    for (; i < n; i++) {
        int k = i & 15, y = g[i];
        if (fmt == KTV_Y8D2) d[i] = (d[i] > 127 ? y >= A[k] : y > B[k]) ? 255 : 0;
        else if (fmt == KTV_Y1) {
            uint8_t bit = (uint8_t)(128 >> (i & 7));
            int on = (d[i >> 3] & bit) ? y >= A[k] : y > B[k];
            d[i >> 3] = on ? (d[i >> 3] | bit) : (d[i >> 3] & ~bit);
        } else {
            int q = (y * 241) >> 12, r = y - 17 * q, pv = d[i];
            int ov = (q + (r > T[k])) * 17;
            int up = ov == pv + 17 && y - pv <= A[k];
            int dn = ov + 17 == pv && y - pv + 34 >= B[k];
            d[i] = (uint8_t)(up || dn ? pv : ov);
        }
    }
}

int ktv_convert_dither(KtvConv **pc, const uint8_t *const src[3], const int srcs[3], int sw, int sh,
                       uint8_t *dst, int dsts, int fw, int fh, int rot, int fmt, int ax, int ay, int hyst) {
    if (rot != 90 && rot != 270) rot = 0;
    if (fmt < KTV_BGRX || fmt > KTV_Y1 || (fmt == KTV_Y1 && (ax & 7))) return -1;
    if (hyst < 0) hyst = 0;
    if (hyst > 255) hyst = 255;
    // rotated: turn the source, then scale it to fh x fw as if nothing were rotated
    int iw = rot ? sh : sw, ih = rot ? sw : sh, ow = rot ? fh : fw, oh = rot ? fw : fh;
    if (!ktv_conv_supported(iw, ih, ow, oh)) return -1;
    KtvConv *c = *pc;
    if (!c || c->sw != iw || c->sh != ih || c->fw != ow || c->fh != oh || c->rot != rot || c->fmt != fmt) {
        ktv_conv_free(pc);
        if (!(c = *pc = setup(iw, ih, ow, oh, rot, fmt))) return -1;
    }
    const uint8_t *p[3] = { src[0], src[1], src[2] };
    int ps[3] = { srcs[0], srcs[1], srcs[2] };
    if (rot) {
        int scw = (sw + 1) / 2, sch = (sh + 1) / 2;
        rotate_plane(c->rot_y, src[0], srcs[0], sw, sh, rot);
        p[0] = c->rot_y; ps[0] = sh;
        if (fmt < KTV_Y8) {
            rotate_plane(c->rot_u, src[1], srcs[1], scw, sch, rot);
            rotate_plane(c->rot_v, src[2], srcs[2], scw, sch, rot);
            p[1] = c->rot_u; p[2] = c->rot_v; ps[1] = ps[2] = sch;
        }
    }
    for (int q = 0; q < 3; q++) c->ck[q][0] = c->ck[q][1] = -1;   // a new picture
    if (fmt > KTV_Y8) {
        if (c->dq.hyst != hyst || c->dq.fmt != fmt) dither_tables(&c->dq, fmt, hyst);
        for (int r = 0; r < oh; r++) {
            do_row(c, p, ps, r, NULL);
            dither_row(&c->dq, dst + (size_t)r * dsts, c->gl, ow, ax, ay + r);
        }
        return 0;
    }
    for (int r = 0; r < oh; r++) do_row(c, p, ps, r, dst + (size_t)r * dsts);
    return 0;
}

int ktv_convert(KtvConv **pc, const uint8_t *const src[3], const int srcs[3], int sw, int sh,
                uint8_t *dst, int dsts, int fw, int fh, int rot, int fmt) {
    return ktv_convert_dither(pc, src, srcs, sw, sh, dst, dsts, fw, fh, rot, fmt, 0, 0, 0);
}

int ktv_dither(const uint8_t *grey, int gs, int w, int h, uint8_t *dst, int dsts, int fmt, int ax, int ay, int hyst) {
    static KtvDither dq = { .hyst = -1 };
    if (fmt <= KTV_Y8 || fmt > KTV_Y1 || (fmt == KTV_Y1 && (ax & 7)) || w < 1 || h < 1) return -1;
    if (hyst < 0) hyst = 0;
    if (hyst > 255) hyst = 255;
    if (dq.hyst != hyst || dq.fmt != fmt) dither_tables(&dq, fmt, hyst);
    for (int r = 0; r < h; r++) dither_row(&dq, dst + (size_t)r * dsts, grey + (size_t)r * gs, w, ax, ay + r);
    return 0;
}
