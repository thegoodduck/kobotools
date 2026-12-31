// conv_test: speed and quality check of ktv_conv against swscale (what ktvdec used before), on raw
// yuv420p frames (make them with: ffmpeg -i clip -frames:v 30 -f rawvideo -pix_fmt yuv420p out.yuv).
//   conv_test --selftest       (checks on made-up pictures; exits 1 on a failure)
//   conv_test [--sws] [--rep N] [--hyst H] [--dump FILE] [--ref FILE] IN.yuv SW SH FW FH ROT FMT(bgrx|rgbx|y8|y8d|y8d16|y1)
// --sws (builds with -DWITH_SWS, linked to libswscale): also convert with swscale as ktvdec did
// (SWS_FAST_BILINEAR, rotation done afterwards) and report max abs diff and PSNR new vs swscale.
// --no-new: skip the new converter (--frames N: read at most N frames), for counting instructions.
// --dump / --sdump: write the new / swscale pictures (packed rows); --ref: compare the new pictures with such a file.
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <math.h>
#include <time.h>
#include "ktv_conv.h"
#ifdef WITH_SWS
#include <libswscale/swscale.h>
#endif

static double now_s(void) {
    struct timespec ts;
    clock_gettime(CLOCK_MONOTONIC, &ts);
    return ts.tv_sec + ts.tv_nsec / 1e9;
}
static int cmpd(const void *a, const void *b) { double x = *(const double *)a, y = *(const double *)b; return x < y ? -1 : x > y; }

#ifdef WITH_SWS
// ktvdec's old publish(): swscale into the output (rot 0) or into tmp, then rotate pixel by pixel
static struct SwsContext *sws;
__attribute__((noinline)) static void old_conv(const uint8_t *const src[3], const int srcs[3], int sw, int sh, uint8_t *dst, int dsts,
                     int fw, int fh, int rot, int fmt, uint8_t *tmp) {
    enum AVPixelFormat opix = fmt == 2 ? AV_PIX_FMT_GRAY8 : (fmt == 1 ? AV_PIX_FMT_RGB0 : AV_PIX_FMT_BGR0);
    int obpp = fmt == 2 ? 1 : 4;
    sws = sws_getCachedContext(sws, sw, sh, AV_PIX_FMT_YUV420P, fw, fh, opix,
                               (fw == sw && fh == sh) ? SWS_POINT : SWS_FAST_BILINEAR, NULL, NULL, NULL);
    if (!rot) {
        uint8_t *d[4] = { dst };
        int ds[4] = { dsts };
        sws_scale(sws, src, srcs, 0, sh, d, ds);
    } else {
        int ts = fw * obpp;
        uint8_t *d[4] = { tmp };
        int ds[4] = { ts };
        sws_scale(sws, src, srcs, 0, sh, d, ds);
        for (int y = 0; y < fw; y++) {
            uint8_t *orow = dst + (size_t)y * dsts;
            for (int x = 0; x < fh; x++) {
                int sx = rot == 90 ? y : fw - 1 - y;
                int sy = rot == 90 ? fh - 1 - x : x;
                if (obpp == 4) ((uint32_t *)orow)[x] = *(const uint32_t *)(tmp + (size_t)sy * ts + sx * 4);
                else orow[x] = tmp[(size_t)sy * ts + sx];
            }
        }
    }
}
#endif


// --selftest: checks on made-up pictures (no files, no swscale), exits 1 on a failure
static int fails, checks;
static uint32_t fnv = 2166136261u;   // hash of every picture made: NEON and plain C builds must agree
static void hash(const uint8_t *p, size_t n) { for (size_t i = 0; i < n; i++) fnv = (fnv ^ p[i]) * 16777619u; }
static void check(int ok, const char *what) { checks++; if (!ok) { fails++; printf("FAIL: %s\n", what); } }
static double clampd(double v) { return v < 0 ? 0 : v > 255 ? 255 : v; }
// Dithered formats against a reference written like tools/ktv-prerender.py's Ditherer (floats, the
// recursive Bayer matrix, the same keep rule), on 4 frames of a moving picture with noise, so the
// hysteresis sees previous levels; Y1 must be Y8D2 packed. All outputs go into the hash too.
static void bayer_ref(double T[8][8]) {
    int m[8][8] = { { 0 } }, k = 1;
    while (k < 8) {
        for (int y = 0; y < k; y++)
            for (int x = 0; x < k; x++) {
                int v = m[y][x];
                m[y][x] = 4 * v; m[y][x + k] = 4 * v + 2; m[y + k][x] = 4 * v + 3; m[y + k][x + k] = 4 * v + 1;
            }
        k *= 2;
    }
    for (int y = 0; y < 8; y++) for (int x = 0; x < 8; x++) T[y][x] = (m[y][x] + 0.5) / 64;
}
static void dither_ref(const uint8_t *g, int gs, uint8_t *lv, int w, int h, int levels, double hyst, int ax, int ay, int have_prev) {
    double T[8][8];
    bayer_ref(T);
    int q = levels - 1;
    for (int y = 0; y < h; y++)
        for (int x = 0; x < w; x++) {
            double t = T[(ay + y) & 7][(ax + x) & 7], v = g[(size_t)y * gs + x] / 255.0 * q, base = floor(v);
            int out = (int)base + (v - base > t);
            if (out > q) out = q;
            if (out < 0) out = 0;
            int pv = lv[(size_t)y * w + x];
            if (have_prev && hyst > 0) {
                double boundary = (out < pv ? out : pv) + t;
                if (abs(out - pv) == 1 && fabs(v - boundary) < hyst / 255.0) out = pv;
            }
            lv[(size_t)y * w + x] = (uint8_t)out;
        }
}
static void dither_tests(KtvConv **kc) {
    struct { int sw, sh, fw, fh, rot, ax, ay; } G[] = {
        { 854, 480, 1072, 604, 0, 0, 0 }, { 100, 50, 100, 50, 0, 3, 5 }, { 120, 68, 98, 54, 90, 8, 7 }, { 40, 24, 34, 18, 270, 16, 1 } };
    for (unsigned gi = 0; gi < sizeof G / sizeof G[0]; gi++) {
        int sw = G[gi].sw, sh = G[gi].sh, cw = (sw + 1) / 2, ch = (sh + 1) / 2;
        int ow = G[gi].rot ? G[gi].fh : G[gi].fw, oh = G[gi].rot ? G[gi].fw : G[gi].fh;
        uint8_t *Y = malloc((size_t)sw * sh), *U = malloc((size_t)cw * ch), *V = malloc((size_t)cw * ch);
        memset(U, 128, (size_t)cw * ch); memset(V, 128, (size_t)cw * ch);
        const uint8_t *src[3] = { Y, U, V };
        int srcs[3] = { sw, cw, cw };
        int gs = ow + 5, ds = ow + 3, bs = (ow + 7) / 8 + 2;
        uint8_t *g = malloc((size_t)gs * oh), *lv2 = calloc((size_t)ow, oh), *lv16 = calloc((size_t)ow, oh);
        for (int hy = 0; hy <= 8; hy += 8) {
            uint8_t *d2 = calloc((size_t)ds, oh), *d16 = calloc((size_t)ds, oh), *d1 = calloc((size_t)bs, oh), *e16 = malloc((size_t)ds * oh);
            memset(lv2, 0, (size_t)ow * oh); memset(lv16, 0, (size_t)ow * oh);
            int ok2 = 1, ok16 = 1, ok1 = 1;
            uint32_t rs = 99 + gi;
            for (int f = 0; f < 4; f++) {
                // a gradient that slides a little each frame, plus noise (what hysteresis is for)
                for (int y = 0; y < sh; y++)
                    for (int x = 0; x < sw; x++) {
                        rs = rs * 1103515245 + 12345;
                        int v = 16 + ((x + 2 * f) * 219) / sw + (int)((rs >> 16) % 7) - 3 + (y * 37 % 11);
                        Y[(size_t)y * sw + x] = (uint8_t)(v < 0 ? 0 : v > 255 ? 255 : v);
                    }
                int hh = f ? hy : 0;   // the first picture has no previous one
                ktv_convert(kc, src, srcs, sw, sh, g, gs, G[gi].fw, G[gi].fh, G[gi].rot, KTV_Y8);
                memcpy(e16, d16, (size_t)ds * oh);   // ktv_dither on the grey picture must match
                int r2 = ktv_convert_dither(kc, src, srcs, sw, sh, d2, ds, G[gi].fw, G[gi].fh, G[gi].rot, KTV_Y8D2, G[gi].ax, G[gi].ay, hh);
                int r16 = ktv_convert_dither(kc, src, srcs, sw, sh, d16, ds, G[gi].fw, G[gi].fh, G[gi].rot, KTV_Y8D16, G[gi].ax, G[gi].ay, hh);
                int y1ok = !(G[gi].ax & 7);   // Y1 starts on a byte
                int r1 = y1ok ? ktv_convert_dither(kc, src, srcs, sw, sh, d1, bs, G[gi].fw, G[gi].fh, G[gi].rot, KTV_Y1, G[gi].ax, G[gi].ay, hh) : 0;
                check(r2 == 0 && r16 == 0 && r1 == 0, "dither convert");
                check(ktv_dither(g, gs, ow, oh, e16, ds, KTV_Y8D16, G[gi].ax, G[gi].ay, hh) == 0 && !memcmp(e16, d16, (size_t)ds * oh),
                      "ktv_dither = ktv_convert_dither (Y8D16)");
                dither_ref(g, gs, lv2, ow, oh, 2, hh, G[gi].ax, G[gi].ay, f > 0);
                dither_ref(g, gs, lv16, ow, oh, 16, hh, G[gi].ax, G[gi].ay, f > 0);
                for (int y = 0; y < oh; y++) {
                    for (int x = 0; x < ow; x++) {
                        uint8_t a = d2[(size_t)y * ds + x], b = d16[(size_t)y * ds + x];
                        int bit = (d1[(size_t)y * bs + x / 8] >> (7 - (x & 7))) & 1;
                        if (a != (lv2[(size_t)y * ow + x] ? 255 : 0)) ok2 = 0;
                        if (b != lv16[(size_t)y * ow + x] * 17) ok16 = 0;
                        if (y1ok && bit != (a == 255)) ok1 = 0;
                    }
                    if (y1ok && (ow & 7) && (d1[(size_t)y * bs + ow / 8] & (0xff >> (ow & 7)))) ok1 = 0;   // bits past the row stay 0
                    hash(d2 + (size_t)y * ds, ow); hash(d16 + (size_t)y * ds, ow); hash(d1 + (size_t)y * bs, (ow + 7) / 8);
                }
            }
            char msg[128];
            snprintf(msg, sizeof msg, "Y8D2 = reference dither (%dx%d->%dx%d rot %d, hyst %d)", sw, sh, G[gi].fw, G[gi].fh, G[gi].rot, hy);
            check(ok2, msg);
            snprintf(msg, sizeof msg, "Y8D16 = reference dither (%dx%d->%dx%d rot %d, hyst %d)", sw, sh, G[gi].fw, G[gi].fh, G[gi].rot, hy);
            check(ok16, msg);
            snprintf(msg, sizeof msg, "Y1 = Y8D2 packed (%dx%d->%dx%d rot %d, hyst %d)", sw, sh, G[gi].fw, G[gi].fh, G[gi].rot, hy);
            check(ok1, msg);
            free(d2); free(d16); free(d1); free(e16);
        }
        free(Y); free(U); free(V); free(g); free(lv2); free(lv16);
    }
    // hysteresis holds pixels: a static noisy picture flips fewer pixels with hyst 8 than without
    {
        int sw = 320, sh = 180, cw = 160, ch = 90;
        uint8_t *Y = malloc(sw * sh), *U = malloc(cw * ch), *V = malloc(cw * ch), *d = calloc(sw, sh), *prev = malloc(sw * sh);
        memset(U, 128, cw * ch); memset(V, 128, cw * ch);
        const uint8_t *src[3] = { Y, U, V };
        int srcs[3] = { sw, cw, cw };
        long flips[2] = { 0, 0 };
        for (int hy = 0; hy < 2; hy++) {
            uint32_t rs = 5;
            memset(d, 0, sw * sh);
            for (int f = 0; f < 6; f++) {
                for (int i = 0; i < sw * sh; i++) { rs = rs * 1103515245 + 12345; Y[i] = (uint8_t)(60 + (i % sw) / 3 + (rs >> 16) % 5); }
                memcpy(prev, d, sw * sh);
                ktv_convert_dither(kc, src, srcs, sw, sh, d, sw, sw, sh, 0, KTV_Y8D2, 0, 0, f ? hy * 8 : 0);
                if (f) for (int i = 0; i < sw * sh; i++) flips[hy] += d[i] != prev[i];
            }
        }
        char msg[96]; snprintf(msg, sizeof msg, "hysteresis 8 flips fewer pixels (%ld vs %ld)", flips[1], flips[0]);
        printf("static noisy picture, 5 frames: %ld pixel flips with hysteresis 8, %ld without\n", flips[1], flips[0]);
        check(flips[1] * 2 < flips[0], msg);
        free(Y); free(U); free(V); free(d); free(prev);
    }
    check(ktv_convert_dither(kc, (const uint8_t *const[3]){ 0, 0, 0 }, (int[3]){ 0, 0, 0 }, 64, 32, NULL, 8, 64, 32, 0, KTV_Y1, 3, 0, 0) == -1, "Y1 needs ax % 8 == 0");
}

static int selftest(void) {
    KtvConv *kc = NULL;
    // flat colour patches, enlarged: every patch centre within 1 of exact BT.601 limited range
    int sw = 320, sh = 180, cw = sw / 2, ch = sh / 2;
    uint8_t *Y = calloc(900 * 500, 1), *U = calloc(450 * 250, 1), *V = calloc(450 * 250, 1);   // room for the size tests
    uint32_t rs = 12345;
    int vals[40][3];
    for (int p = 0; p < 40; p++) {
        for (int k = 0; k < 3; k++) { rs = rs * 1103515245 + 12345; vals[p][k] = 16 + (rs >> 16) % 220; }
        int px = (p % 8) * 40, py = (p / 8) * 36;
        for (int y = py; y < py + 36; y++) for (int x = px; x < px + 40; x++) Y[y * sw + x] = vals[p][0];
        for (int y = py / 2; y < (py + 36) / 2; y++) for (int x = px / 2; x < (px + 40) / 2; x++) { U[y * cw + x] = vals[p][1]; V[y * cw + x] = vals[p][2]; }
    }
    const uint8_t *src[3] = { Y, U, V };
    int srcs[3] = { sw, cw, cw };
    int fw = 1072, fh = 604, os = fw * 4;
    uint8_t *o = malloc((size_t)os * fw), *o2 = malloc((size_t)os * fw);
    for (int fmt = 0; fmt < 3; fmt++) {
        int bpp = fmt == 2 ? 1 : 4;
        check(ktv_convert(&kc, src, srcs, sw, sh, o, fw * bpp, fw, fh, 0, fmt) == 0, "convert");
        hash(o, (size_t)fw * bpp * fh);
        int worst = 0;
        for (int p = 0; p < 40; p++) {
            int cx = ((p % 8) * 40 + 20) * fw / sw, cy = ((p / 8) * 36 + 18) * fh / sh;
            double yy = 1.164383 * (vals[p][0] - 16), u = vals[p][1] - 128, v = vals[p][2] - 128;
            double want[3] = { clampd(yy + 2.017232 * u), clampd(yy - 0.391762 * u - 0.812968 * v), clampd(yy + 1.596027 * v) }; // B G R
            const uint8_t *q = o + (size_t)cy * fw * bpp + (size_t)cx * bpp;
            if (fmt == 2) { int e = (int)fabs(q[0] - clampd(yy)); if (e > worst) worst = e; continue; }
            for (int k = 0; k < 3; k++) {
                int e = (int)fabs(q[fmt == 1 ? 2 - k : k] - (want[k] + 0.0));
                if (fabs(q[fmt == 1 ? 2 - k : k] - want[k]) > 1.0) e = 99;
                if (e > worst) worst = e;
            }
            if (bpp == 4) check(q[3] == 255, "X byte is 255");
        }
        char msg[96]; snprintf(msg, sizeof msg, "flat patches within 1 of BT.601 (fmt %d, worst %d)", fmt, worst);
        check(worst <= 1, msg);
    }
    // grey: 16 -> 0, 235 -> 255, 128 -> 130
    memset(Y, 16, sw * sh); memset(Y + sw * 10, 235, sw * 10); memset(Y + sw * 20, 128, sw * 10);
    ktv_convert(&kc, src, srcs, sw, sh, o, sw, sw, sh, 0, 2);
    check(o[0] == 0 && o[sw * 15] == 255 && o[sw * 25] == 130, "grey range");
    // rotation: rot 90 / 270 = rot 0 turned, on a detailed luma pattern and smooth chroma
    for (int i = 0; i < sw * sh; i++) Y[i] = (uint8_t)((i % sw) * 3 + (i / sw) * 5 + ((i * 7919) % 23));
    for (int i = 0; i < cw * ch; i++) { U[i] = (uint8_t)(40 + i % cw); V[i] = (uint8_t)(40 + 2 * (i / cw)); }   // smooth chroma
    int gw = 700, gh = 394;
    for (int fmt = 0; fmt < 3; fmt += 2) {
        int bpp = fmt == 2 ? 1 : 4, worst = 0;
        ktv_convert(&kc, src, srcs, sw, sh, o, gw * bpp, gw, gh, 0, fmt);
        for (int rot = 90; rot <= 270; rot += 180) {
            ktv_convert(&kc, src, srcs, sw, sh, o2, gh * bpp, gw, gh, rot, fmt);
            hash(o2, (size_t)gh * bpp * gw);
            for (int y = 0; y < gw; y++)
                for (int x = 0; x < gh; x++) {
                    int sx = rot == 90 ? y : gw - 1 - y, sy = rot == 90 ? gh - 1 - x : x;
                    for (int k = 0; k < (bpp == 4 ? 3 : 1); k++) {
                        int e = abs(o2[(size_t)y * gh * bpp + x * bpp + k] - o[(size_t)sy * gw * bpp + sx * bpp + k]);
                        if (fmt == 2 && e > worst) worst = e;
                        if (fmt == 0 && x > 2 && x < gh - 3 && y > 2 && y < gw - 3 && e > worst) worst = e;
                    }
                }
        }
        char msg[96]; snprintf(msg, sizeof msg, "rotated = turned (fmt %d, worst %d)", fmt, worst);
        // within 2: each way rounds twice, in the other order; colour: chroma is halved along the other axis
        check(worst <= (fmt == 2 ? 2 : 4), msg);
    }
    // odd and small sizes, supported() limits
    check(!ktv_conv_supported(1920, 1080, 536, 302), "no >2x shrink");
    check(ktv_conv_supported(1920, 1080, 1072, 604), "1.8x shrink ok");
    check(!ktv_conv_supported(320, 180, 101, 60), "odd output refused");
    int sizes[][4] = { { 3, 3, 2, 2 }, { 17, 9, 30, 18 }, { 853, 479, 1072, 602 }, { 2, 2, 400, 4 }, { 31, 7, 16, 4 } };
    for (unsigned i = 0; i < sizeof sizes / sizeof sizes[0]; i++)
        for (int rot = 0; rot <= 270; rot += 90) {
            if (rot == 180) continue;
            int a = sizes[i][0], b = sizes[i][1], c = sizes[i][2], d = sizes[i][3];
            const uint8_t *sp[3] = { Y, U, V };
            int ss[3] = { a, (a + 1) / 2, (a + 1) / 2 };
            int ow = rot ? d : c, oh = rot ? c : d;
            memset(o, 0x5a, (size_t)os * fw);
            int r = ktv_convert(&kc, sp, ss, a, b, o + 64, ow * 4 + 8, c, d, rot, 0);
            hash(o, (size_t)(ow * 4 + 8) * oh + 128);
            int ok = r == 0 && o[63] == 0x5a && o[64 + (size_t)(oh - 1) * (ow * 4 + 8) + ow * 4] == 0x5a;
            char msg[96]; snprintf(msg, sizeof msg, "size %dx%d -> %dx%d rot %d stays in place", a, b, c, d, rot);
            check(ok, msg);
        }
    // exact size (the PC transcode makes the picture the output size): every format and rotation, on a
    // busy picture with odd line sizes; the hash ties these bytes to the general path's (recorded before
    // the exact-size path was added: test-conv.sh's EXACT_HASH)
    {
        uint32_t f0 = fnv;
        fnv = 2166136261u;
        int ex[][2] = { { 1072, 604 }, { 854, 480 }, { 98, 54 }, { 18, 6 } };
        for (unsigned i = 0; i < sizeof ex / sizeof ex[0]; i++) {
            int a = ex[i][0], b = ex[i][1], ys = a + 13, cs = (a + 1) / 2 + 7;
            uint8_t *EY = malloc((size_t)ys * b), *EU = malloc((size_t)cs * (b / 2)), *EV = malloc((size_t)cs * (b / 2));
            uint32_t q = 777 + i;
            for (int k = 0; k < ys * b; k++) { q = q * 1103515245 + 12345; EY[k] = (uint8_t)(q >> 16); }
            for (int k = 0; k < cs * (b / 2); k++) { q = q * 1103515245 + 12345; EU[k] = (uint8_t)(q >> 16); q = q * 1103515245 + 12345; EV[k] = (uint8_t)(q >> 17); }
            const uint8_t *sp[3] = { EY, EU, EV };
            int ss[3] = { ys, cs, cs };
            for (int fmt = 0; fmt < 3; fmt++)
                for (int rot = 0; rot <= 270; rot += 90) {
                    if (rot == 180) continue;
                    int bpp = fmt == 2 ? 1 : 4, ow = rot ? b : a, oh = rot ? a : b, st = ow * bpp + 4;
                    uint8_t *eo = malloc((size_t)st * oh);
                    int r = ktv_convert(&kc, sp, ss, a, b, eo, st, a, b, rot, fmt);
                    char msg[96]; snprintf(msg, sizeof msg, "exact size %dx%d fmt %d rot %d", a, b, fmt, rot);
                    check(r == 0, msg);
                    for (int y = 0; y < oh; y++) hash(eo + (size_t)y * st, (size_t)ow * bpp);
                    free(eo);
                }
            free(EY); free(EU); free(EV);
        }
        printf("exact-size hash %08x\n", fnv);
        fnv ^= f0;
    }
    dither_tests(&kc);
    // grey curve (a mode's brightness / contrast before dithering): y8 with the curve = the curve of plain y8
    {
        int w = 200, h = 20;
        uint8_t *gy = malloc(w * h), *cu = malloc(w * h), *gu = malloc(w * h);
        for (int i = 0; i < w * h; i++) gy[i] = (uint8_t)(i * 7 + i / w);
        memset(gu, 128, w * h);
        const uint8_t *sp[3] = { gy, gu, gu };
        int ss[3] = { w, w / 2, w / 2 };
        double A[] = { 1.4175, 0.8, 2.5 }, D[] = { -0.1838, 0.15, -1.2 };
        for (int k = 0; k < 3; k++) {
            uint8_t *plain = malloc(w * h);
            ktv_grey_curve(1, 0);
            ktv_convert(&kc, sp, ss, w, h, plain, w, w, h, 0, KTV_Y8);
            ktv_grey_curve(A[k], D[k]);
            ktv_convert(&kc, sp, ss, w, h, cu, w, w, h, 0, KTV_Y8);
            hash(cu, w * h);
            int qa = (int)(A[k] * 64 + 0.5), qd = (int)lround(D[k] * 255 * 64), ok = 1;
            for (int i = 0; i < w * h; i++) {
                int x = plain[i] * qa + qd;
                x = x < 0 ? 0 : x > 65535 ? 65535 : x;
                x = (x + 32) >> 6;
                if (cu[i] != (x > 255 ? 255 : x)) ok = 0;
            }
            char msg[80]; snprintf(msg, sizeof msg, "grey curve a %.3f d %.3f", A[k], D[k]);
            check(ok, msg);
            free(plain);
        }
        ktv_grey_curve(1, 0);
        free(gy); free(cu); free(gu);
    }
    ktv_conv_free(&kc);
    free(Y); free(U); free(V); free(o); free(o2);
    printf("picture hash %08x\n%d checks, %d failed\n", fnv, checks, fails);
    return fails ? 1 : 0;
}

int main(int argc, char **argv) {
    if (argc > 1 && !strcmp(argv[1], "--selftest")) return selftest();
    int use_sws = 0, rep = 3, run_new = 1, maxf = 60, hyst = 0;
    const char *dump = NULL, *ref = NULL, *sdump = NULL;
    char *pos[8];
    int np = 0;
    for (int i = 1; i < argc; i++) {
        if (!strcmp(argv[i], "--sws")) use_sws = 1;
        else if (!strcmp(argv[i], "--rep") && i + 1 < argc) rep = atoi(argv[++i]);
        else if (!strcmp(argv[i], "--dump") && i + 1 < argc) dump = argv[++i];
        else if (!strcmp(argv[i], "--ref") && i + 1 < argc) ref = argv[++i];
        else if (!strcmp(argv[i], "--no-new")) run_new = 0;
        else if (!strcmp(argv[i], "--frames") && i + 1 < argc) maxf = atoi(argv[++i]);
        else if (!strcmp(argv[i], "--hyst") && i + 1 < argc) hyst = atoi(argv[++i]);
        else if (!strcmp(argv[i], "--sdump") && i + 1 < argc) sdump = argv[++i];
        else if (np < 8) pos[np++] = argv[i];
    }
    if (np < 7) { fprintf(stderr, "usage: conv_test [--sws] [--rep N] [--dump F] [--ref F] IN.yuv SW SH FW FH ROT FMT\n"); return 2; }
    int sw = atoi(pos[1]), sh = atoi(pos[2]), fw = atoi(pos[3]), fh = atoi(pos[4]), rot = atoi(pos[5]);
    const char *fn[] = { "bgrx", "rgbx", "y8", "y8d", "y8d16", "y1" };
    int fmt = 0;
    for (int k = 0; k < 6; k++) if (!strcmp(pos[6], fn[k])) fmt = k;
    int bpp = fmt >= 2 ? 1 : 4;   // (y1: 1/8, the buffer is just bigger than needed)
#ifndef WITH_SWS
    if (use_sws) { fprintf(stderr, "conv_test: built without swscale\n"); return 2; }
#endif
    int cw = (sw + 1) / 2, ch = (sh + 1) / 2;
    size_t fsz = (size_t)sw * sh + 2 * (size_t)cw * ch;
    FILE *f = fopen(pos[0], "rb");
    if (!f) { perror(pos[0]); return 1; }
    int nf = 0;
    uint8_t **fr = calloc(maxf, sizeof *fr);
    while (nf < maxf) {
        uint8_t *b = malloc(fsz + 64);
        if (fread(b, 1, fsz, f) != fsz) { free(b); break; }
        fr[nf++] = b;
    }
    fclose(f);
    if (!nf) { fprintf(stderr, "no frames\n"); return 1; }
    int ow = rot ? fh : fw, oh = rot ? fw : fh, os = (ow * bpp + 15) & ~15;
    uint8_t *o1 = calloc((size_t)os * oh, 1), *o2 = calloc((size_t)os * oh, 1), *tmp = malloc((size_t)fw * fh * bpp + 64);
    (void)tmp;
    uint8_t *rbuf = malloc((size_t)ow * bpp * oh);
    FILE *fsd = sdump ? fopen(sdump, "wb") : NULL, *fd = dump ? fopen(dump, "wb") : NULL, *fref = ref ? fopen(ref, "rb") : NULL;
    double *tn = calloc((size_t)nf * rep, sizeof(double)), *to = calloc((size_t)nf * rep, sizeof(double));
    KtvConv *kc = NULL;
    double se = 0; long cnt = 0; int maxd = 0; long refdiff = 0;
    long hist[4] = { 0 };
    for (int i = 0; i < nf; i++) {
        const uint8_t *src[3] = { fr[i], fr[i] + (size_t)sw * sh, fr[i] + (size_t)sw * sh + (size_t)cw * ch };
        int srcs[3] = { sw, cw, cw };
        for (int r = 0; r < rep; r++) {
            double t = now_s();
            if (run_new && ktv_convert_dither(&kc, src, srcs, sw, sh, o1, os, fw, fh, rot, fmt, 0, 0, i ? hyst : 0) < 0) { fprintf(stderr, "not supported\n"); return 1; }
            tn[i * rep + r] = now_s() - t;
#ifdef WITH_SWS
            if (use_sws) {
                t = now_s();
                old_conv(src, srcs, sw, sh, o2, os, fw, fh, rot, fmt, tmp);
                to[i * rep + r] = now_s() - t;
            }
#endif
        }
        if (use_sws) {
            for (int y = 0; y < oh; y++)
                for (int x = 0; x < ow * bpp; x++) {
                    if (bpp == 4 && (x & 3) == 3) continue;
                    int d = abs(o1[(size_t)y * os + x] - o2[(size_t)y * os + x]);
                    if (d > maxd) maxd = d;
                    hist[d == 0 ? 0 : d <= 2 ? 1 : d <= 8 ? 2 : 3]++;
                    se += d * d; cnt++;
                }
        }
        if (fsd) for (int y = 0; y < oh; y++) fwrite(o2 + (size_t)y * os, 1, (size_t)ow * bpp, fsd);
        if (fd) for (int y = 0; y < oh; y++) fwrite(o1 + (size_t)y * os, 1, (size_t)ow * bpp, fd);
        if (fref && fread(rbuf, 1, (size_t)ow * bpp * oh, fref) == (size_t)ow * bpp * oh)
            for (int y = 0; y < oh; y++)
                for (int x = 0; x < ow * bpp; x++) refdiff += o1[(size_t)y * os + x] != rbuf[(size_t)y * ow * bpp + x];
    }
    if (fd) fclose(fd);
    if (fsd) fclose(fsd);
    qsort(tn, (size_t)nf * rep, sizeof(double), cmpd);
    printf("%dx%d -> %dx%d rot %d %s, %d frames x %d: new %.2f ms (median)", sw, sh, fw, fh, rot, pos[6], nf, rep, tn[nf * rep / 2] * 1e3);
    if (use_sws) {
        qsort(to, (size_t)nf * rep, sizeof(double), cmpd);
        double mse = cnt ? se / cnt : 0;
        printf(", swscale %.2f ms; new vs swscale: max diff %d, PSNR %.2f dB, |d|=0 %.1f%% <=2 %.1f%% <=8 %.1f%% >8 %.2f%%",
               to[nf * rep / 2] * 1e3, maxd, mse > 0 ? 10 * log10(255.0 * 255.0 / mse) : 99.0,
               100.0 * hist[0] / cnt, 100.0 * hist[1] / cnt, 100.0 * hist[2] / cnt, 100.0 * hist[3] / cnt);
    }
    if (fref) printf(", bytes differing from ref: %ld", refdiff);
    printf("\n");
    ktv_conv_free(&kc);
    return 0;
}
