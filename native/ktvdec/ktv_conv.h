// ktv_conv: ktvdec's own picture converter: YUV 4:2:0 (8-bit, limited range) to BGRX / RGBX / grey,
// scaled (bilinear) and rotated (0/90/270) in one pass, with ARM NEON (plain C elsewhere).
// It replaces swscale on the Kobo, whose 32-bit ARM build has no fast path to BGRX/RGBX.
#ifndef KTV_CONV_H
#define KTV_CONV_H
#include <stdint.h>

// Y8D2 / Y8D16: grey dithered on the CPU to 2 levels (0 / 255) or 16 (multiples of 17), with an 8x8
// Bayer matrix anchored to the output buffer and optional hysteresis (see ktv_convert_dither);
// Y1: the 2-level picture packed 8 pixels a byte (MSB = leftmost pixel, 1 = white).
enum { KTV_BGRX = 0, KTV_RGBX = 1, KTV_Y8 = 2, KTV_Y8D2 = 3, KTV_Y8D16 = 4, KTV_Y1 = 5 };

typedef struct KtvConv KtvConv;

// Can ktv_convert() do this? (else use swscale). Needs both scale factors <= 2 (no box filter here).
int ktv_conv_supported(int sw, int sh, int fw, int fh);

// Convert one picture. src: Y, U, V planes and their line sizes; sw x sh source size.
// The picture is scaled to fw x fh (both even), then rotated by rot (0, 90 clockwise, 270); dst points at
// the top-left of where it goes (fw x fh for rot 0, fh x fw rotated), dsts is the output line size.
// *ctx holds tables for the last geometry (free with ktv_conv_free). Returns 0, or -1 (not supported).
int ktv_convert(KtvConv **ctx, const uint8_t *const src[3], const int srcs[3], int sw, int sh,
                uint8_t *dst, int dsts, int fw, int fh, int rot, int fmt);
void ktv_conv_free(KtvConv **ctx);

// ktv_convert for any format, the dithered ones too. ax, ay: where dst's first pixel is in the whole
// output picture (the dither matrix is anchored there, so it stays put when the picture moves); for KTV_Y1
// dst points at a byte and ax must be a multiple of 8. hyst (0..255, 1/255ths of one level step): a pixel
// keeps its previous level while the input stays that close to the threshold between the two (cuts
// pixel flips, so less e-ink ghosting, at a small brightness lag). The previous levels are read from dst
// itself (the last picture written there), so hyst needs dst to hold that picture: pass 0 for the first
// picture after a seek or a move. Same levels as tools/ktv-prerender.py's Ditherer("bayer", ...).
int ktv_convert_dither(KtvConv **ctx, const uint8_t *const src[3], const int srcs[3], int sw, int sh,
                       uint8_t *dst, int dsts, int fw, int fh, int rot, int fmt, int ax, int ay, int hyst);

// Grey formats (y8 and the dithered ones): apply v' = a v + d (v on 0..1, as kt_youtube folds a mode's CSS
// brightness / contrast: tools/ktv-prerender.py parse_css) before dithering. a 0..3.98 in 1/64ths, d in
// 1/64ths of a grey level. (1, 0): off. Process-wide.
void ktv_grey_curve(double a, double d);
void ktv_apply_curve(uint8_t *grey, int n);   // that curve on n grey bytes (nothing when off)

// The dither of ktv_convert_dither alone, on a grey picture (w x h, line size gs) already at the output
// size: ktvdec's fallback after swscale. Not thread-safe (one set of tables).
int ktv_dither(const uint8_t *grey, int gs, int w, int h, uint8_t *dst, int dsts, int fmt, int ax, int ay, int hyst);

#endif
