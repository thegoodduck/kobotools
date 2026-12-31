// conv_test: speed and quality check of ktv_conv against swscale (what ktvdec used before), on raw
// yuv420p frames (make them with: ffmpeg -i clip -frames:v 30 -f rawvideo -pix_fmt yuv420p out.yuv).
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

int main(int argc, char **argv) {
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
