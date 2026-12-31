// ktv_raw.h: KTVR "panel-ready" video decoder (ktv_raw.c); used by ktvdec to play prerendered files.
#ifndef KTV_RAW_H
#define KTV_RAW_H
#include <stddef.h>
#include <stdint.h>

enum { KTVR_BGRX = 0, KTVR_RGBX = 1, KTVR_Y8 = 2 };

typedef struct {
    uint16_t x, y, w, h;
    uint8_t wfm, full;
    uint16_t dither;
} ktvr_rect;

typedef struct {
    const uint8_t *data;
    size_t len;
    int w, h, pixfmt, block, codec, half;
    uint32_t fps_num, fps_den, nframes, key_every, hw_flags;
    int wfm, full, dither;
    const uint8_t *index;
} ktvr;

typedef struct {
    uint32_t pts_ms, raw_size, comp_size;
    int nrects, key, codec;
    const uint8_t *rects; // 12 bytes each
    const uint8_t *payload;
} ktvr_frame_t;

int ktvr_open(ktvr *v, const uint8_t *data, size_t len);
int ktvr_open_head(ktvr *v, const uint8_t *data, size_t len);
int ktvr_frame(const ktvr *v, uint32_t i, ktvr_frame_t *f);
long ktvr_record(const uint8_t *p, size_t avail, ktvr_frame_t *f);
void ktvr_rect_at(const ktvr_frame_t *f, int k, ktvr_rect *r);
uint32_t ktvr_key_before(const ktvr *v, uint32_t i);
int ktvr_lz4(const uint8_t *src, int slen, uint8_t *dst, int dlen);
int ktvr_draw(const ktvr *v, const ktvr_frame_t *f, uint8_t *scratch, uint8_t *dst, int stride, int fmt, int ox, int oy);

#endif
