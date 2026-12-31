// conv_test: speed and quality check of ktv_conv against swscale (what ktvdec used before), on raw
// yuv420p frames (make them with: ffmpeg -i clip -frames:v 30 -f rawvideo -pix_fmt yuv420p out.yuv).
//   conv_test --selftest       (checks on made-up pictures; exits 1 on a failure)
//   conv_test [--sws] [--rep N] [--dump FILE] [--ref FILE] IN.yuv SW SH FW FH ROT FMT(bgrx|rgbx|y8)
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
    ktv_conv_free(&kc);
    free(Y); free(U); free(V); free(o); free(o2);
    printf("picture hash %08x\n%d checks, %d failed\n", fnv, checks, fails);
    return fails ? 1 : 0;
}

int main(int argc, char **argv) {
    if (argc > 1 && !strcmp(argv[1], "--selftest")) return selftest();
    int use_sws = 0, rep = 3, run_new = 1, maxf = 60;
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
        else if (!strcmp(argv[i], "--sdump") && i + 1 < argc) sdump = argv[++i];
        else if (np < 8) pos[np++] = argv[i];
    }
    if (np < 7) { fprintf(stderr, "usage: conv_test [--sws] [--rep N] [--dump F] [--ref F] IN.yuv SW SH FW FH ROT FMT\n"); return 2; }
    int sw = atoi(pos[1]), sh = atoi(pos[2]), fw = atoi(pos[3]), fh = atoi(pos[4]), rot = atoi(pos[5]);
    int fmt = !strcmp(pos[6], "y8") ? 2 : (!strcmp(pos[6], "rgbx") ? 1 : 0);
    int bpp = fmt == 2 ? 1 : 4;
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
            if (run_new && ktv_convert(&kc, src, srcs, sw, sh, o1, os, fw, fh, rot, fmt) < 0) { fprintf(stderr, "not supported\n"); return 1; }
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
