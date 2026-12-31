// ktv_conv: ktvdec's own picture converter: YUV 4:2:0 (8-bit, limited range) to BGRX / RGBX / grey,
// scaled (bilinear) and rotated (0/90/270) in one pass, with ARM NEON (plain C elsewhere).
// It replaces swscale on the Kobo, whose 32-bit ARM build has no fast path to BGRX/RGBX.
#ifndef KTV_CONV_H
#define KTV_CONV_H
#include <stdint.h>

enum { KTV_BGRX = 0, KTV_RGBX = 1, KTV_Y8 = 2 };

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

#endif
