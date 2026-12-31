// ktv_raw.c: reference decoder for KTVR "panel-ready" video (tools/ktv-prerender.py writes it).
//
// A KTVR frame is already scaled, colour-corrected, dithered and diffed on the PC: it is a list of update
// rectangles (picture coordinates, 16-px aligned, each with the waveform to send) and their pixels, LZ4-
// compressed, in 1 bit, 4 bit grey or RGB565. Showing one costs the Kobo an LZ4 decode of a few KB and
// writing the changed rectangles into the framebuffer, then the HWTCON_SEND_UPDATE ioctls it already sends.
// Format: tools/ktv-prerender.py (FORMAT) and research_notes/Kobo eink video quality and fps/
// prerender_panel_ready.md.
//
// Library part (no allocation, no libc beyond memcpy/memset):
//   ktvr_open(&v, data, len)         parse the header of a file held in memory (mmap it)
//   ktvr_frame(&v, i, &f)            frame i's header, rectangles and payload pointers
//   ktvr_draw(&v, &f, scratch, dst, stride, fmt, ox, oy)   decompress + write the rectangles into a buffer
//                                     (fmt KTVR_BGRX / KTVR_RGBX: 32 bit framebuffer, KTVR_Y8: 8 bit)
//   ktvr_open_head / ktvr_record      the same without the index: a file read front to back (ktvdec)
// ktvdec plays KTVR files into its shared memory (ktvdec.c, raw_play).
//
// Test / speed program (cc -DKTV_RAW_MAIN): ktv_raw --bench FILE [-f bgrx|y8] [--loops N] [--split]
//                                          ktv_raw --dump FILE N OUT.pnm   (picture after frame N)
//   ARM: arm-linux-gnueabihf-gcc -O2 -mcpu=cortex-a53 -mfpu=neon-fp-armv8 -mfloat-abi=hard -static
//        -DKTV_RAW_MAIN ktv_raw.c -o ktv_raw
#include <stdint.h>
#include <string.h>
#if defined(__ARM_NEON) || defined(__ARM_NEON__)
#include <arm_neon.h>
#define KTVR_NEON 1
#endif

#include "ktv_raw.h"

static uint32_t rd32(const uint8_t *p) { uint32_t v; memcpy(&v, p, 4); return v; }
static uint16_t rd16(const uint8_t *p) { uint16_t v; memcpy(&v, p, 2); return v; }

int ktvr_open(ktvr *v, const uint8_t *data, size_t len) {
    if (len < 64 || memcmp(data, "KTVR", 4) || rd16(data + 4) != 1) return -1;
    v->data = data; v->len = len;
    v->w = rd16(data + 8); v->h = rd16(data + 10);
    v->pixfmt = data[12]; v->block = data[13]; v->codec = data[14]; v->half = data[15] & 1;
    v->fps_num = rd32(data + 16); v->fps_den = rd32(data + 20); v->nframes = rd32(data + 24);
    uint32_t idx = rd32(data + 28);
    v->wfm = data[32]; v->full = data[33]; v->dither = rd16(data + 34); v->hw_flags = rd32(data + 36);
    v->key_every = rd32(data + 40);
    if (v->pixfmt != 1 && v->pixfmt != 4 && v->pixfmt != 16) return -2;
    if ((uint64_t)idx + 4ull * v->nframes > len) return -3;
    v->index = data + idx;
    return 0;
}

// The header alone (no frame index needed: a file still being written, or read as a stream).
int ktvr_open_head(ktvr *v, const uint8_t *data, size_t len) {
    if (len < 64 || memcmp(data, "KTVR", 4) || rd16(data + 4) != 1 || rd16(data + 6) < 64) return -1;
    v->data = data; v->len = len;
    v->w = rd16(data + 8); v->h = rd16(data + 10);
    v->pixfmt = data[12]; v->block = data[13]; v->codec = data[14]; v->half = data[15] & 1;
    v->fps_num = rd32(data + 16); v->fps_den = rd32(data + 20); v->nframes = rd32(data + 24);
    v->wfm = data[32]; v->full = data[33]; v->dither = rd16(data + 34); v->hw_flags = rd32(data + 36);
    v->key_every = rd32(data + 40);
    v->index = NULL;
    if (v->pixfmt != 1 && v->pixfmt != 4 && v->pixfmt != 16) return -2;
    if (v->w < 1 || v->h < 1) return -2;
    return 0;
}

// The frame record at p (avail bytes there): its size (> 0), 0 if it is not all there yet, -1 if corrupt.
long ktvr_record(const uint8_t *p, size_t avail, ktvr_frame_t *f) {
    if (avail < 16) return 0;
    uint32_t size = rd32(p);
    if (size < 16 || size > (64u << 20)) return -1;
    if (avail < size) return 0;
    f->pts_ms = rd32(p + 4);
    f->nrects = rd16(p + 8);
    f->key = p[10] & 1;
    f->codec = p[11];
    f->raw_size = rd32(p + 12);
    if (16u + 12u * f->nrects > size || f->raw_size > (64u << 20)) return -1;
    f->rects = p + 16;
    f->payload = p + 16 + 12 * f->nrects;
    f->comp_size = size - 16 - 12 * f->nrects;
    return (long)size;
}

int ktvr_frame(const ktvr *v, uint32_t i, ktvr_frame_t *f) {
    if (i >= v->nframes) return -1;
    uint32_t o = rd32(v->index + 4 * i);
    if ((uint64_t)o + 16 > v->len) return -2;
    const uint8_t *p = v->data + o;
    uint32_t size = rd32(p);
    if (size < 16 || (uint64_t)o + size > v->len) return -2;
    f->pts_ms = rd32(p + 4);
    f->nrects = rd16(p + 8);
    f->key = p[10] & 1;
    f->codec = p[11];
    f->raw_size = rd32(p + 12);
    if (16u + 12u * f->nrects > size) return -3;
    f->rects = p + 16;
    f->payload = p + 16 + 12 * f->nrects;
    f->comp_size = size - 16 - 12 * f->nrects;
    return 0;
}

void ktvr_rect_at(const ktvr_frame_t *f, int k, ktvr_rect *r) {
    const uint8_t *p = f->rects + 12 * k;
    r->x = rd16(p); r->y = rd16(p + 2); r->w = rd16(p + 4); r->h = rd16(p + 6);
    r->wfm = p[8]; r->full = p[9]; r->dither = rd16(p + 10);
}

// Highest frame index <= i that is a key frame (to seek: draw it and the frames after it).
uint32_t ktvr_key_before(const ktvr *v, uint32_t i) {
    for (;; i--) {
        ktvr_frame_t f;
        if (ktvr_frame(v, i, &f) == 0 && f.key) return i;
        if (i == 0) return 0;
    }
}

// LZ4 block decoder (bounds-checked). Returns bytes written or -1.
int ktvr_lz4(const uint8_t *src, int slen, uint8_t *dst, int dlen) {
    const uint8_t *ip = src, *iend = src + slen;
    uint8_t *op = dst, *oend = dst + dlen;
    while (ip < iend) {
        unsigned t = *ip++;
        size_t ll = t >> 4;
        if (ll == 15) { unsigned b; do { if (ip >= iend) return -1; b = *ip++; ll += b; } while (b == 255); }
        if ((size_t)(iend - ip) < ll || (size_t)(oend - op) < ll) return -1;
        memcpy(op, ip, ll); op += ll; ip += ll;
        if (ip >= iend) break;
        if (iend - ip < 2) return -1;
        size_t off = ip[0] | (ip[1] << 8); ip += 2;
        size_t ml = t & 15;
        if (ml == 15) { unsigned b; do { if (ip >= iend) return -1; b = *ip++; ml += b; } while (b == 255); }
        ml += 4;
        if (off == 0 || off > (size_t)(op - dst) || (size_t)(oend - op) < ml) return -1;
        const uint8_t *m = op - off;
        if (off >= 8) { // non-overlapping in 8-byte steps
            while (ml >= 8) { memcpy(op, m, 8); op += 8; m += 8; ml -= 8; }
            while (ml--) *op++ = *m++;
        } else {
            while (ml--) *op++ = *m++;
        }
    }
    return (int)(op - dst);
}

// ------------------------------------------------------------------ pixel expansion
// 1 bit -> 8 pixels of 32 bit (white 0xFFFFFFFF, black 0xFF000000: byte 3 is the fb's unused X byte)
static uint32_t lut1_32[256][8];
static uint8_t lut1_8[256][8];
static uint32_t lut4_32[256][2];
static uint8_t lut4_8[256][2];
static int luts_ready;
static void init_luts(void) {
    if (luts_ready) return;
    for (int b = 0; b < 256; b++) {
        for (int i = 0; i < 8; i++) {
            int on = (b >> (7 - i)) & 1;
            lut1_32[b][i] = on ? 0xFFFFFFFFu : 0xFF000000u;
            lut1_8[b][i] = on ? 255 : 0;
        }
        for (int i = 0; i < 2; i++) {
            unsigned g = ((i ? b : b >> 4) & 15) * 17;
            lut4_32[b][i] = 0xFF000000u | g << 16 | g << 8 | g;
            lut4_8[b][i] = (uint8_t)g;
        }
    }
    luts_ready = 1;
}

static void row1(const uint8_t *s, uint8_t *d, int w, int fmt) {
    int nb = w >> 3, i;
    if (fmt == KTVR_Y8) {
        for (i = 0; i < nb; i++) memcpy(d + 8 * i, lut1_8[s[i]], 8);
        for (int x = nb * 8; x < w; x++) d[x] = (s[x >> 3] >> (7 - (x & 7)) & 1) ? 255 : 0;
    } else {
        uint32_t *d32 = (uint32_t *)d;
        for (i = 0; i < nb; i++) memcpy(d32 + 8 * i, lut1_32[s[i]], 32);
        for (int x = nb * 8; x < w; x++) d32[x] = lut1_32[s[x >> 3]][x & 7];
    }
}

static void row4(const uint8_t *s, uint8_t *d, int w, int fmt) {
    int nb = w >> 1, i;
    if (fmt == KTVR_Y8) {
        for (i = 0; i < nb; i++) memcpy(d + 2 * i, lut4_8[s[i]], 2);
        if (w & 1) d[w - 1] = lut4_8[s[nb]][0];
    } else {
        uint32_t *d32 = (uint32_t *)d;
        for (i = 0; i < nb; i++) memcpy(d32 + 2 * i, lut4_32[s[i]], 8);
        if (w & 1) d32[w - 1] = lut4_32[s[nb]][0];
    }
}

// RGB565 -> 8 bit per channel, the same rounding as the Python reference: (v * 527 + 23) >> 6 for 5 bits,
// (v * 259 + 33) >> 6 for 6 bits (exact 255/31 and 255/63 scaling, rounded).
// `rep` = 2 writes every pixel twice (half-size pictures).
static void row565(const uint8_t *s, uint8_t *d, int w, int fmt, int rep) {
    int x = 0;
    if (fmt == KTVR_Y8) {
        for (; x < w; x++) {
            uint16_t v = rd16(s + 2 * x);
            unsigned r = ((v >> 11) * 527 + 23) >> 6, g = (((v >> 5) & 63) * 259 + 33) >> 6, b = ((v & 31) * 527 + 23) >> 6;
            uint8_t y = (uint8_t)((r * 54 + g * 183 + b * 19) >> 8);
            if (rep) { d[2 * x] = y; d[2 * x + 1] = y; } else d[x] = y;
        }
        return;
    }
#ifdef KTVR_NEON
    {
        const uint16x8_t m5 = vdupq_n_u16(31), m6 = vdupq_n_u16(63);
        const uint16x8_t k527 = vdupq_n_u16(527), k259 = vdupq_n_u16(259), c23 = vdupq_n_u16(23), c33 = vdupq_n_u16(33);
        const uint8x8_t ff = vdup_n_u8(255);
        for (; x + 8 <= w; x += 8) {
            uint16x8_t v = vld1q_u16((const uint16_t *)(s + 2 * x));
            uint16x8_t r = vshrq_n_u16(v, 11), g = vandq_u16(vshrq_n_u16(v, 5), m6), b = vandq_u16(v, m5);
            uint8x8_t r8 = vshrn_n_u16(vmlaq_u16(c23, r, k527), 6);
            uint8x8_t g8 = vshrn_n_u16(vmlaq_u16(c33, g, k259), 6);
            uint8x8_t b8 = vshrn_n_u16(vmlaq_u16(c23, b, k527), 6);
            uint8x8x4_t o;
            if (fmt == KTVR_BGRX) { o.val[0] = b8; o.val[1] = g8; o.val[2] = r8; }
            else { o.val[0] = r8; o.val[1] = g8; o.val[2] = b8; }
            o.val[3] = ff;
            if (!rep) vst4_u8(d + 4 * x, o);
            else { // each pixel twice: interleave the pixel list with itself
                uint8x8x2_t z0 = vzip_u8(o.val[0], o.val[0]), z1 = vzip_u8(o.val[1], o.val[1]);
                uint8x8x2_t z2 = vzip_u8(o.val[2], o.val[2]);
                uint8x8x4_t a = { { z0.val[0], z1.val[0], z2.val[0], ff } }, c = { { z0.val[1], z1.val[1], z2.val[1], ff } };
                vst4_u8(d + 8 * x, a);
                vst4_u8(d + 8 * x + 32, c);
            }
        }
    }
#endif
    uint32_t *d32 = (uint32_t *)d;
    for (; x < w; x++) {
        uint16_t v = rd16(s + 2 * x);
        uint32_t r = ((v >> 11) * 527 + 23) >> 6, g = (((v >> 5) & 63) * 259 + 33) >> 6, b = ((v & 31) * 527 + 23) >> 6;
        uint32_t px = fmt == KTVR_BGRX ? (0xFF000000u | r << 16 | g << 8 | b) : (0xFF000000u | b << 16 | g << 8 | r);
        if (rep) { d32[2 * x] = px; d32[2 * x + 1] = px; } else d32[x] = px;
    }
}

// Decompress frame f and write its rectangles into dst (stride bytes per row, fmt KTVR_*), the picture's
// top-left corner at (ox, oy). scratch must hold f->raw_size bytes. Returns 0, or <0 on a corrupt frame
// (nothing outside the rectangles of dst is ever written).
int ktvr_draw(const ktvr *v, const ktvr_frame_t *f, uint8_t *scratch, uint8_t *dst, int stride, int fmt, int ox, int oy) {
    init_luts();
    const uint8_t *src;
    if (f->codec == 1) {
        if (ktvr_lz4(f->payload, (int)f->comp_size, scratch, (int)f->raw_size) != (int)f->raw_size) return -1;
        src = scratch;
    } else {
        if (f->comp_size != f->raw_size) return -1;
        src = f->payload;
    }
    const uint8_t *end = src + f->raw_size;
    int bpp = fmt == KTVR_Y8 ? 1 : 4;
    for (int k = 0; k < f->nrects; k++) {
        ktvr_rect r;
        ktvr_rect_at(f, k, &r);
        if (r.x + r.w > v->w || r.y + r.h > v->h) return -2;
        int sw = r.w, sh = r.h, rep = 0;
        size_t rowb;
        if (v->pixfmt == 1) rowb = (sw + 7) >> 3;
        else if (v->pixfmt == 4) rowb = (sw + 1) >> 1;
        else {
            if (v->half) { sw = (r.w + 1) >> 1; sh = (r.h + 1) >> 1; rep = 1; }
            rowb = 2 * (size_t)sw;
        }
        if ((size_t)(end - src) < rowb * sh) return -3;
        uint8_t *d = dst + (size_t)(oy + r.y) * stride + (size_t)(ox + r.x) * bpp;
        for (int y = 0; y < sh; y++, src += rowb) {
            if (v->pixfmt == 1) { row1(src, d, r.w, fmt); d += stride; }
            else if (v->pixfmt == 4) { row4(src, d, r.w, fmt); d += stride; }
            else if (!rep) { row565(src, d, r.w, fmt, 0); d += stride; }
            else {
                // half size: one stored row -> two picture rows (the second a copy); odd widths/heights clip
                int full_w = r.w;
                int w2 = (full_w + 1) >> 1;
                if (full_w & 1) w2--; // keep the doubled row inside the rectangle
                row565(src, d, w2, fmt, 1);
                if (full_w & 1) row565(src + 2 * w2, d + (size_t)2 * w2 * bpp, 1, fmt, 0);
                if (2 * y + 1 < r.h) memcpy(d + stride, d, (size_t)full_w * bpp);
                d += 2 * (size_t)stride;
            }
        }
    }
    return src == end ? 0 : -4;
}

#ifdef KTV_RAW_MAIN
// ------------------------------------------------------------------ test / speed program
#include <fcntl.h>
#include <stdio.h>
#include <stdlib.h>
#include <sys/mman.h>
#include <sys/stat.h>
#include <time.h>
#include <unistd.h>

static double now_s(void) {
    struct timespec ts;
    clock_gettime(CLOCK_MONOTONIC, &ts);
    return ts.tv_sec + ts.tv_nsec / 1e9;
}

static const uint8_t *map_file(const char *path, size_t *len) {
    int fd = open(path, O_RDONLY);
    if (fd < 0) { perror(path); exit(1); }
    struct stat st;
    fstat(fd, &st);
    *len = st.st_size;
    void *p = mmap(NULL, *len, PROT_READ, MAP_PRIVATE, fd, 0);
    close(fd);
    if (p == MAP_FAILED) { perror("mmap"); exit(1); }
    return p;
}

int main(int argc, char **argv) {
    if (argc < 3) {
        fprintf(stderr, "usage: ktv_raw --bench FILE [-f bgrx|rgbx|y8] [--loops N] [--split (time LZ4 alone too)]\n       ktv_raw --dump FILE N OUT.pnm\n");
        return 2;
    }
    size_t len;
    const uint8_t *data = map_file(argv[2], &len);
    ktvr v;
    int e = ktvr_open(&v, data, len);
    if (e) { fprintf(stderr, "ktv_raw: not a KTVR v1 file (%d)\n", e); return 1; }
    int fmt = KTVR_BGRX, loops = 1, split = 0;
    for (int i = 3; i + 1 < argc; i++) {
        if (!strcmp(argv[i], "-f")) { fmt = !strcmp(argv[i + 1], "y8") ? KTVR_Y8 : !strcmp(argv[i + 1], "rgbx") ? KTVR_RGBX : KTVR_BGRX; i++; }
        else if (!strcmp(argv[i], "--loops")) { loops = atoi(argv[i + 1]); i++; }
    }
    for (int i = 3; i < argc; i++) if (!strcmp(argv[i], "--split")) split = 1;
    // a Clara Colour sized framebuffer (1072 x 1448), the picture at y = 200 like the player's video rectangle
    int fbw = 1072, fbh = 1448, bpp = fmt == KTVR_Y8 ? 1 : 4;
    if (v.w > fbw) fbw = v.w;
    if (v.h + 200 > fbh) fbh = v.h + 200;
    int stride = fbw * bpp;
    uint8_t *fb = calloc((size_t)stride, fbh);
    uint32_t maxraw = 0;
    for (uint32_t i = 0; i < v.nframes; i++) {
        ktvr_frame_t f;
        if (ktvr_frame(&v, i, &f)) { fprintf(stderr, "frame %u: bad record\n", i); return 1; }
        if (f.raw_size > maxraw) maxraw = f.raw_size;
    }
    uint8_t *scratch = malloc(maxraw + 16);
    if (!strcmp(argv[1], "--dump")) {
        if (argc < 5) return 2;
        uint32_t upto = (uint32_t)atoi(argv[3]);
        fmt = v.pixfmt == 16 ? KTVR_RGBX : KTVR_Y8;
        bpp = fmt == KTVR_Y8 ? 1 : 4;
        stride = fbw * bpp;
        free(fb);
        fb = calloc((size_t)stride, fbh);
        for (uint32_t i = 0; i <= upto && i < v.nframes; i++) {
            ktvr_frame_t f;
            ktvr_frame(&v, i, &f);
            if ((e = ktvr_draw(&v, &f, scratch, fb, stride, fmt, 0, 0))) { fprintf(stderr, "frame %u: corrupt (%d)\n", i, e); return 1; }
        }
        FILE *o = fopen(argv[4], "wb");
        fprintf(o, "P%d %d %d 255\n", bpp == 1 ? 5 : 6, v.w, v.h);
        for (int y = 0; y < v.h; y++) {
            if (bpp == 1) fwrite(fb + (size_t)y * stride, 1, v.w, o);
            else for (int x = 0; x < v.w; x++) fwrite(fb + (size_t)y * stride + 4 * x, 1, 3, o);
        }
        fclose(o);
        free(fb); free(scratch);
        return 0;
    }
    double t_lz = 0, t_all = 0;
    uint64_t px = 0, comp = 0, rects = 0;
    for (int l = 0; l < loops; l++) {
        for (uint32_t i = 0; i < v.nframes; i++) {
            ktvr_frame_t f;
            ktvr_frame(&v, i, &f);
            double a = now_s();
            if (split && f.codec == 1) ktvr_lz4(f.payload, (int)f.comp_size, scratch, (int)f.raw_size);
            double b = now_s();
            if ((e = ktvr_draw(&v, &f, scratch, fb, stride, fmt, 0, 200))) { fprintf(stderr, "frame %u: corrupt (%d)\n", i, e); return 1; }
            double c = now_s();
            t_lz += b - a;
            t_all += c - b; // the full per-frame cost (with --split the LZ4 work is done twice, timed apart)
            for (int k = 0; k < f.nrects; k++) { ktvr_rect r; ktvr_rect_at(&f, k, &r); px += (uint64_t)r.w * r.h; }
            comp += f.comp_size;
            rects += f.nrects;
        }
    }
    double n = (double)v.nframes * loops;
    printf("%ux%u pixfmt %d%s, %u frames x %d: draw (lz4 + write) %.3f ms/frame, lz4 alone %.3f ms/frame (--split), "
           "%.0f px written/frame, %.0f compressed bytes/frame, %.1f rects/frame\n",
           v.w, v.h, v.pixfmt, v.half ? " half" : "", v.nframes, loops, t_all / n * 1000, t_lz / n * 1000,
           px / n, comp / n, rects / n);
    free(fb); free(scratch);
    return 0;
}
#endif
