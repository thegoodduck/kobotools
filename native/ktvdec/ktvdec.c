// ktvdec: the Kobo's own video player engine (no browser). Used by kt_youtube's "Native" engine and by
// Old Reddit's videos, through apps/kt_video.koplugin/ktvideo.lua.
//
// It plays one video stream (file or http(s) URL: MP4/WebM/HLS with H.264 or VP9) and optionally a
// separate audio stream (AAC/Opus) and hands the picture to KOReader through a shared-memory file:
//
//   ktvdec --shm PATH [-w W -h H] [-f bgrx|rgbx|y8|y8d|y8d16|y1] [--hyst H] [--curve A,D] [--rot 0|90|270] [--conv ktv|sws] [--start SEC]
//          [--audio URL --pcm FIFO [--alat SEC]] [--ua UA] [--ca FILE] [--timeout SEC] URL
//   ktvdec --bench [-w W -h H] [-f ...] [--every N | --fps N] [-t THREADS] [--dump F] FILE   (speed test)
// A prerendered KTVR file (tools/ktv-prerender.py) plays the same way (see "KTVR playback"); --raw forces it.
// Decoder: [-t THREADS (2)] [--tt frame|slice] [--fast 1|2 (deblock less, changes the picture)] [--noskip]
//
// Picture: scaled to fit W x H (aspect kept, black bars), rotated if asked, written at the pace of the
// clock; frames that are late are decoded but not converted. The newest frame is always in the file.
// Conversion: ktv_conv.c (bilinear, NEON, scaling and rotation in one pass) for 8-bit 4:2:0 video; swscale
// for anything else, or always with --conv sws (FFmpeg's 32-bit ARM swscale has no fast path to BGRX/RGBX).
// Dithered grey (for the mono modes, so the panel's own dither can be off): -f y8d (2 levels, 0 / 255),
// y8d16 (16 levels, multiples of 17), y1 (2 levels packed 8 pixels a byte, MSB = leftmost, 1 = white; the
// picture's left edge is put on a byte, so it may sit up to 7 px left of centre). 8x8 Bayer anchored to
// the shared picture, --hyst H (default 4, 0 = off): a pixel keeps its level while the picture stays within
// H/255 of a level step of its threshold (fewer flips, less ghosting, a small brightness lag); the same
// levels as tools/ktv-prerender.py --dither bayer --hyst H. --curve A,D: grey v' = A v + D (v on 0..1) first,
// a mode's CSS brightness / contrast folded as kt_youtube does (E.parseCSS), since the Lua side can't
// change a picture that is already dithered.
// Clock: the audio written to the PCM FIFO (S16LE 48 kHz stereo, kt_youtube's Bluetooth pipe) minus
// --alat, or the wall clock when there is no audio.
// Commands, one per line on stdin: "p" pause, "r" resume, "s SEC" seek to SEC, "v N" volume %, "q" quit. stdin closing
// (KOReader gone) also quits.
//
// Shared-memory layout v2 (little endian; header 128 bytes, then stride * height pixel bytes).
// A seqlock guards the picture: seq odd = being written. Reader: s1 = seq; if odd retry; copy; if seq
// != s1 retry.
//    0 u32 magic 'KTVF'   4 u32 version 2   8 u32 width   12 u32 height   16 u32 stride
//   20 u32 format (0 bgrx, 1 rgbx, 2 y8, 3 y8d, 4 y8d16, 5 y1)   24 u32 seq    28 u32 frames dropped
//   32 i64 pts of the picture (us)           40 u32 eof (video ended)
//   44 u32 state: 0 opening, 1 playing, 2 paused, 3 seeking/buffering, 4 ended, 5 error
//   48 i64 duration (us, 0 = unknown)        56 i64 clock / position (us)
//   64 u32 source width   68 u32 source height   72 u32 frames shown   76 u32 audio (1 = playing to FIFO)
//   80 char[48] error text (when state 5)
#define _GNU_SOURCE
#include <errno.h>
#include <fcntl.h>
#include <pthread.h>
#include <signal.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <time.h>
#include <unistd.h>

#include <libavcodec/avcodec.h>
#include <libavformat/avformat.h>
#include <libavutil/channel_layout.h>
#include <libavutil/imgutils.h>
#include <libswresample/swresample.h>
#include <libswscale/swscale.h>

#include "ktv_conv.h"
#include "ktv_raw.h"

#define HDR 128
enum { ST_OPEN, ST_PLAY, ST_PAUSE, ST_SEEK, ST_END, ST_ERR };

static double now_s(void) {
    struct timespec ts;
    clock_gettime(CLOCK_MONOTONIC, &ts);
    return ts.tv_sec + ts.tv_nsec / 1e9;
}

// ------------------------------------------------------------------ options / shared state
static const char *o_ua, *o_ca, *o_pcm;
static double o_timeout = 20, o_alat = 0.45;
static volatile int o_vol = 100;
static double o_fps = 0; // --fps: most pictures a second to convert (0: all)
static int o_maxh = 0; // --maxh: tallest video rendition to pick (HLS)
// decoder tuning (see "decode less" below): -t threads, --tt thread type, --fast picture-changing speedups,
// --noskip turns off skipping frames that won't be shown, --copt KEY=VAL any FFmpeg decoder option (tests)
static int o_threads = 2, o_tt = 0, o_fast = 0, o_skip = 1;
static AVDictionary *o_copt;

static pthread_mutex_t mu = PTHREAD_MUTEX_INITIALIZER;
static volatile int quit, paused, seek_gen;
static double seek_to;
// clock: wall (base_pts + now - base_t) or audio (a_pts - alat, frozen while paused)
static int use_audio;           // audio thread drives the clock
static double base_pts, base_t; // wall clock
static double a_pts = -1;       // pts just after the last audio sample written
static double pause_pos;

static uint8_t *map; // shared memory
static void hdr32(int off, uint32_t v) { memcpy(map + off, &v, 4); }
static void hdr64(int off, int64_t v) { memcpy(map + off, &v, 8); }
static void set_state(int s) { hdr32(44, s); }
static void set_error(const char *what, int err) {
    char buf[48] = "", e[64] = "";
    if (err < 0) av_strerror(err, e, sizeof e);
    snprintf(buf, sizeof buf, "%s%s%s", what, *e ? ": " : "", e);
    memcpy(map + 80, buf, sizeof buf);
    set_state(ST_ERR);
    fprintf(stderr, "ktvdec: %s\n", buf);
}

static double clock_now(void) {
    pthread_mutex_lock(&mu);
    double c;
    if (paused) c = pause_pos;
    else if (use_audio) {
        // The audio position moves in jumps (the reader takes the FIFO 64 KB = 0.33 s at a time), which
        // made frames look late and get dropped: run a wall clock that follows the audio gently.
        static double sb = -1, st = 0;
        if (a_pts < 0) { sb = -1; c = base_pts; } // no sound yet / reconnecting: hold
        else {
            double n = now_s(), target = a_pts - o_alat;
            if (sb < 0) { sb = target; st = n; }
            double w = sb + (n - st), err = target - w;
            if (err > 0.8 || err < -0.8) { sb = target; st = n; w = target; } // jumped (seek, stall): follow
            else { sb += err * 0.02; w += err * 0.02; }
            c = w;
        }
    }
    else c = base_pts + (now_s() - base_t);
    pthread_mutex_unlock(&mu);
    return c;
}
// restart the wall clock at pts (after a seek, or when audio stops driving it)
static void clock_set(double pts) {
    pthread_mutex_lock(&mu);
    base_pts = pts; base_t = now_s(); pause_pos = pts;
    if (use_audio) a_pts = -1;
    pthread_mutex_unlock(&mu);
}

// ------------------------------------------------------------------ inputs
typedef struct {
    AVFormatContext *fc;
    AVCodecContext *cc;
    int si;
    double tb;
    double dur; // video: frame period in s (0 = unknown)
} Input;

// Decoder options. Threads: frame threading (FFmpeg's default when the codec has it, as H.264 and VP9
// do) decodes the next frame while this one finishes, which is the only kind that helps the usual
// one-slice H.264; slice threading (--tt slice) only helps VP9 streams with tile columns. Two threads
// for the Kobo's two cores. FLAG2_FAST is on as before. --fast 1 skips H.264's deblocking filter on
// non-reference frames (changes only those frames, no drift); --fast 2 skips it on every frame (blockier,
// errors carry on until the next keyframe). FFmpeg's VP9 decoder ignores skip_loop_filter (same picture).
static void tune_decoder(AVCodecContext *cc, enum AVMediaType type, int threads) {
    cc->thread_count = threads;
    if (type != AVMEDIA_TYPE_VIDEO) return;
    if (o_tt == 1) cc->thread_type = FF_THREAD_FRAME;
    else if (o_tt == 2) cc->thread_type = FF_THREAD_SLICE;
    cc->flags2 |= AV_CODEC_FLAG2_FAST;
    if (o_fast >= 2) cc->skip_loop_filter = AVDISCARD_ALL;
    else if (o_fast == 1) cc->skip_loop_filter = AVDISCARD_NONREF;
}

static int open_input(Input *in, const char *url, enum AVMediaType type, int threads) {
    AVDictionary *opt = NULL;
    if (o_ua) av_dict_set(&opt, "user_agent", o_ua, 0);
    av_dict_set_int(&opt, "rw_timeout", (int64_t)(o_timeout * 1e6), 0);
    av_dict_set(&opt, "reconnect", "1", 0);
    av_dict_set(&opt, "reconnect_on_network_error", "1", 0);
    av_dict_set(&opt, "reconnect_delay_max", "4", 0);
    if (o_ca) { av_dict_set(&opt, "ca_file", o_ca, 0); av_dict_set(&opt, "tls_verify", "1", 0); }
    int r = avformat_open_input(&in->fc, !strcmp(url, "-") ? "pipe:0" : url, NULL, &opt);
    av_dict_free(&opt);
    if (r < 0) return r;
    if ((r = avformat_find_stream_info(in->fc, NULL)) < 0) return r;
    const AVCodec *dec = NULL;
    in->si = av_find_best_stream(in->fc, type, -1, -1, &dec, 0);
    if (in->si < 0) return in->si;
    if (type == AVMEDIA_TYPE_VIDEO && o_maxh > 0) {
        // HLS / several renditions: the tallest one up to --maxh (else the smallest), not the best
        int pick = -1, ph = 0;
        for (unsigned i = 0; i < in->fc->nb_streams; i++) {
            AVCodecParameters *cp = in->fc->streams[i]->codecpar;
            if (cp->codec_type != AVMEDIA_TYPE_VIDEO || !avcodec_find_decoder(cp->codec_id) || cp->height <= 0) continue;
            int ok = cp->height <= o_maxh, pok = pick >= 0 && ph <= o_maxh;
            if (pick < 0 || (ok && (!pok || cp->height > ph)) || (!ok && !pok && cp->height < ph)) { pick = i; ph = cp->height; }
        }
        if (pick >= 0) { in->si = pick; dec = avcodec_find_decoder(in->fc->streams[pick]->codecpar->codec_id); }
    }
    for (unsigned i = 0; i < in->fc->nb_streams; i++)
        if ((int)i != in->si) in->fc->streams[i]->discard = AVDISCARD_ALL; // HLS: don't fetch other renditions
    in->cc = avcodec_alloc_context3(dec);
    avcodec_parameters_to_context(in->cc, in->fc->streams[in->si]->codecpar);
    tune_decoder(in->cc, type, threads);
    AVDictionary *copt = NULL;
    if (type == AVMEDIA_TYPE_VIDEO) av_dict_copy(&copt, o_copt, 0);
    r = avcodec_open2(in->cc, dec, &copt);
    av_dict_free(&copt);
    if (r < 0) return r;
    AVStream *st = in->fc->streams[in->si];
    in->tb = av_q2d(st->time_base);
    AVRational fr = st->avg_frame_rate.num > 0 ? st->avg_frame_rate : st->r_frame_rate;
    in->dur = fr.num > 0 && fr.den > 0 ? av_q2d(av_inv_q(fr)) : 0;
    if (in->dur > 0.5 || in->dur < 0.002) in->dur = 0;
    return 0;
}
static void seek_input(Input *in, double t) {
    av_seek_frame(in->fc, -1, (int64_t)(t * AV_TIME_BASE), AVSEEK_FLAG_BACKWARD);
    avcodec_flush_buffers(in->cc);
}
static double frame_pts(Input *in, AVFrame *f) {
    int64_t p = f->best_effort_timestamp;
    if (p == AV_NOPTS_VALUE) p = f->pts;
    double t = p == AV_NOPTS_VALUE ? 0 : p * in->tb;
    int64_t st = in->fc->streams[in->si]->start_time;
    if (st != AV_NOPTS_VALUE) t -= st * in->tb; // HLS / TS streams don't start at 0
    return t;
}

// ------------------------------------------------------------------ decode less
// The panel shows ~8 pictures a second and --fps converts at most N a second, so most decoded frames are
// never shown. A frame that no other frame refers to (H.264's non-reference B frames, about half of a
// usual stream; VP9 streams rarely have any) needn't be decoded at all when it won't be shown: for that
// packet the decoder is told to skip non-reference frames (skip_frame = AVDISCARD_NONREF), so a reference
// frame in it is still decoded. No picture that is shown changes. A packet is left undecoded when:
//  - its time is before the seek target (frames decoded from the keyframe up to it are never shown);
//  - --fps would not convert it: the convert rule keeps one frame in every `stride` (frames of the stream's
//    own period, counted from the last converted one), and the packet's time is not on that grid;
//  - the picture is behind the clock (the last frame came too late to show): catch up. When it is more
//    than BEHIND_FAR behind and not catching up by half a second a second (the decoder can't keep up),
//    packets up to the next keyframe are not sent to the decoder at all (FFmpeg's VP9 decoder has no
//    skip_frame): the picture waits there and goes on in time, with the sound. A decoder that is only
//    behind after a stall catches up by decoding, so the picture doesn't wait for a keyframe seconds away.
static int pace_stride; // convert one frame in this many (1: all), from --fps and the frame period
static long pace_sent, pace_got; // video packets sent to the decoder, frames it gave back (difference: left undecoded)
static int stride_for(double dur) {
    if (o_fps <= 0 || dur <= 0) return 1;
    int n = 1; // same test as the convert rule: pts - last < 1/fps - 4 ms is not converted
    while (n < 64 && n * dur < 1.0 / o_fps - 0.004) n++;
    return n;
}
static double pkt_time(Input *in, AVPacket *pkt) {
    if (pkt->pts == AV_NOPTS_VALUE) return -1e9;
    double t = pkt->pts * in->tb;
    int64_t st = in->fc->streams[in->si]->start_time;
    if (st != AV_NOPTS_VALUE) t -= st * in->tb;
    return t;
}
// will a frame at time t (s) be converted, going by the convert rule? last: time of the last converted frame
static int pace_want(Input *in, double t, double last) {
    if (pace_stride <= 1 || last < 0 || in->dur <= 0) return 1;
    long i = lround((t - last) / in->dur);
    return i <= 0 ? 0 : i % pace_stride == 0;
}
#define BEHIND_FAR 2.0 // s
// returns 0 when the packet is not to be sent to the decoder at all (far behind)
static int pace_packet(Input *in, AVPacket *pkt, double skip_until, double last, int behind) {
    pace_sent++;
    if (!o_skip) return 1;
    int skip = 0, key = pkt->flags & AV_PKT_FLAG_KEY;
    if (behind >= 2 && !key) return 0;
    if (pkt->pts != AV_NOPTS_VALUE && !key) {
        double t = pkt_time(in, pkt);
        skip = behind || (skip_until >= 0 && t < skip_until - 0.001) || (skip_until < 0 && !pace_want(in, t, last));
    }
    in->cc->skip_frame = skip ? AVDISCARD_NONREF : AVDISCARD_DEFAULT;
    return 1;
}

// ------------------------------------------------------------------ picture output
static int ow, oh, ostride, obpp, orot, fmt_id;
static enum AVPixelFormat opix;
static uint8_t *pix, *tmp;
static struct SwsContext *sws;
static long shown, dropped;
static volatile int video_done;
static void on_term(int sig) { (void)sig; quit = 1; }
static KtvConv *kconv;
static int o_sws = 1;  // swscale by default (the path measured on the Kobo); --conv ktv: own NEON converter (faster in instruction counts, not yet measured on a Kobo)
static int last_geo[5] = { -1 };
static int o_hyst = 4;   // --hyst (dithered formats)
static int prev_ok;      // the shared picture holds the last dithered picture (hysteresis may use it)
static uint8_t *tmp2;    // dithered formats after swscale + rotation: the turned grey picture
// bytes a row of w pixels takes in format f
static int row_bytes(int w, int f) { return f == KTV_Y1 ? (w + 7) / 8 : w * (f >= KTV_Y8 ? 1 : 4); }

static void publish(AVFrame *fr, double pts) {
    // fit (aspect kept) into the output, before rotation
    int bw = orot ? oh : ow, bh = orot ? ow : oh; // box in unrotated orientation
    int sw = fr->width, sh = fr->height;
    double sar = fr->sample_aspect_ratio.num > 0 ? av_q2d(fr->sample_aspect_ratio) : 1.0;
    double sa = sw * sar / sh;
    int fw = bw, fh = (int)(bw / sa + 0.5);
    if (fh > bh) { fh = bh; fw = (int)(bh * sa + 0.5); }
    fw &= ~1; fh &= ~1;
    if (fw < 2 || fh < 2) return;
    // ktv_conv (NEON, scales and rotates in one pass) for 8-bit 4:2:0 at up to 2x smaller; else swscale
    int fast = !o_sws && fr->format == AV_PIX_FMT_YUV420P &&
               (orot ? ktv_conv_supported(sh, sw, fh, fw) : ktv_conv_supported(sw, sh, fw, fh));
    if (!fast) {
        sws = sws_getCachedContext(sws, sw, sh, fr->format, fw, fh, opix,
                                   (fw == sw && fh == sh) ? SWS_POINT : SWS_FAST_BILINEAR, NULL, NULL, NULL);
        if (!sws) return;
    }
    // where the picture goes (centred: black bars around it)
    int x0 = orot ? (ow - fh) / 2 : (ow - fw) / 2, y0 = orot ? (oh - fw) / 2 : (oh - fh) / 2;
    if (fmt_id == KTV_Y1) x0 &= ~7; // packed bits: the picture starts on a byte
    int dith = fmt_id > KTV_Y8;
    volatile uint32_t *seq = (volatile uint32_t *)(map + 24);
    *seq = *seq + 1;
    __sync_synchronize();
    // a new size or place (HLS switched rendition, other aspect): clear the old picture out of the bars
    int geo[5] = { x0, y0, fw, fh, orot };
    if (memcmp(geo, last_geo, sizeof geo)) {
        if (last_geo[0] != -1) memset(pix, 0, (size_t)ostride * oh);
        memcpy(last_geo, geo, sizeof geo);
        prev_ok = 0;
    }
    uint8_t *at = pix + (size_t)y0 * ostride + (fmt_id == KTV_Y1 ? (size_t)x0 / 8 : (size_t)x0 * obpp);
    int hyst = prev_ok ? o_hyst : 0;
    if (fast && ktv_convert_dither(&kconv, (const uint8_t *const *)fr->data, fr->linesize, sw, sh, at, ostride,
                                   fw, fh, orot, fmt_id, x0, y0, hyst) == 0) {
        // done
    } else if (!fast && dith) {
        // swscale to grey (fw x fh), turned if asked, then dithered into place
        uint8_t *dst[4] = { tmp };
        int dsts[4] = { fw };
        sws_scale(sws, (const uint8_t *const *)fr->data, fr->linesize, 0, sh, dst, dsts);
        const uint8_t *g = tmp;
        int gw = fw, gh = fh;
        if (orot) {
            for (int y = 0; y < fw; y++)
                for (int x = 0; x < fh; x++)
                    tmp2[(size_t)y * fh + x] = tmp[(size_t)(orot == 90 ? fh - 1 - x : x) * fw + (orot == 90 ? y : fw - 1 - y)];
            g = tmp2; gw = fh; gh = fw;
        }
        if (g == tmp) for (int y = 0; y < gh; y++) ktv_apply_curve(tmp + (size_t)y * gw, gw);
        else ktv_apply_curve(tmp2, gw * gh);
        ktv_dither(g, gw, gw, gh, at, ostride, fmt_id, x0, y0, hyst);
    } else if (!fast && !orot) {
        uint8_t *dst[4] = { at };
        int dsts[4] = { ostride };
        sws_scale(sws, (const uint8_t *const *)fr->data, fr->linesize, 0, sh, dst, dsts);
    } else if (!fast) {
        int ts = fw * obpp;
        uint8_t *dst[4] = { tmp };
        int dsts[4] = { ts };
        sws_scale(sws, (const uint8_t *const *)fr->data, fr->linesize, 0, sh, dst, dsts);
        // rotated size fh x fw, centred in ow x oh
        for (int y = 0; y < fw; y++) {          // output row
            uint8_t *orow = at + (size_t)y * ostride;
            for (int x = 0; x < fh; x++) {      // output column
                // 90 (clockwise): out(x, y) = in(col y, row fh-1-x); 270: in(col fw-1-y, row x)
                int sx = orot == 90 ? y : fw - 1 - y;
                int sy = orot == 90 ? fh - 1 - x : x;
                if (obpp == 4) ((uint32_t *)orow)[x] = *(const uint32_t *)(tmp + (size_t)sy * ts + sx * 4);
                else orow[x] = tmp[(size_t)sy * ts + sx];
            }
        }
    }
    prev_ok = dith;
    hdr64(32, (int64_t)(pts * 1e6));
    hdr32(28, (uint32_t)dropped);
    hdr32(64, sw); hdr32(68, sh);
    hdr32(72, (uint32_t)++shown);
    __sync_synchronize();
    *seq = *seq + 1;
}

// ------------------------------------------------------------------ video thread
static Input vin;
static void *video_thread(void *arg) {
    (void)arg;
    AVPacket *pkt = av_packet_alloc();
    AVFrame *fr = av_frame_alloc();
    int my_seek = seek_gen, eof = 0, preview = 1; // preview: show the first frame even when paused
    int behind = 0; // the last frame came too late to show: 1 leave non-reference frames undecoded, 2 skip to a keyframe
    double skip_until = -1, bad_since = 0, last_pub = -1;
    double far_t = 0, far_late = 0; // when the picture went more than BEHIND_FAR behind, and how far
    pace_stride = stride_for(vin.dur);
    while (!quit) {
        if (my_seek != seek_gen) {
            pthread_mutex_lock(&mu);
            my_seek = seek_gen;
            double t = seek_to;
            pthread_mutex_unlock(&mu);
            set_state(ST_SEEK);
            seek_input(&vin, t);
            skip_until = t - 0.02;
            eof = 0; preview = 1; last_pub = -1; behind = 0; far_t = 0;
            prev_ok = 0; // a new scene: no hysteresis on the first picture
            hdr32(40, 0);
        }
        if (eof || (paused && !preview)) {
            if (!eof && paused) set_state(ST_PAUSE);
            hdr64(56, (int64_t)(clock_now() * 1e6));
            usleep(20000);
            continue;
        }
        int r = av_read_frame(vin.fc, pkt);
        if (r == AVERROR_EOF || (r < 0 && vin.fc->pb && avio_feof(vin.fc->pb))) avcodec_send_packet(vin.cc, NULL);
        else if (r < 0) { // network hiccup: FFmpeg reconnects; a stream that stays gone is an error
            double n = now_s();
            if (!bad_since) bad_since = n;
            else if (n - bad_since > o_timeout) { set_error("stream lost", r); while (!quit && my_seek == seek_gen) usleep(50000); bad_since = 0; continue; }
            usleep(50000);
            continue;
        }
        else if ((bad_since = 0), pkt->stream_index != vin.si) { av_packet_unref(pkt); continue; }
        else { if (pace_packet(&vin, pkt, skip_until, last_pub, behind)) avcodec_send_packet(vin.cc, pkt); av_packet_unref(pkt); }
        for (;;) {
            int d = avcodec_receive_frame(vin.cc, fr);
            if (d == AVERROR_EOF) { eof = 1; hdr32(40, 1); set_state(ST_END); break; }
            if (d < 0) break;
            pace_got++;
            double pts = frame_pts(&vin, fr);
            if (pts < skip_until) { av_frame_unref(fr); continue; }
            if (skip_until >= 0) { skip_until = -1; clock_set(pts); }
            if (preview) {
                // first picture after open / seek: show it at once (also while paused)
                preview = 0;
                publish(fr, pts); last_pub = pts;
                set_state(paused ? ST_PAUSE : ST_PLAY);
                av_frame_unref(fr);
                continue;
            }
            // wait for the clock
            int convert = 1;
            for (;;) {
                if (quit || my_seek != seek_gen) { convert = 0; break; }
                if (paused) { set_state(ST_PAUSE); usleep(20000); continue; }
                double c = clock_now();
                hdr64(56, (int64_t)(c * 1e6));
                if (pts <= c + 0.004) {
                    double late = c - pts, n = now_s();
                    int far = behind == 2 && !(fr->flags & AV_FRAME_FLAG_KEY); // still on the way to a keyframe
                    behind = far ? 2 : late > 0.1;
                    if (far) ;
                    else if (late <= BEHIND_FAR) far_t = 0;
                    else if (!far_t) { far_t = n; far_late = late; }
                    else if (n - far_t > 1.0) { // a second later: not catching up? go to the next keyframe
                        if (late > far_late - 0.5) behind = 2;
                        far_t = n; far_late = late;
                    }
                    // late: not shown, unless nothing was for half a second (a decoder that can't keep up
                    // would otherwise never show a picture again)
                    if (behind && pts >= last_pub && pts - last_pub < 0.5) { convert = 0; dropped++; }
                    break;
                }
                double w = pts - c;
                usleep((useconds_t)((w > 0.02 ? 0.02 : w) * 1e6));
            }
            // --fps: the panel shows ~8 a second, so converting all 30 only takes CPU from the player
            if (convert && o_fps > 0 && last_pub >= 0 && pts >= last_pub && pts - last_pub < 1.0 / o_fps - 0.004) convert = 0;
            if (convert) { set_state(ST_PLAY); publish(fr, pts); last_pub = pts; }
            av_frame_unref(fr);
            if (my_seek != seek_gen || quit) break;
        }
    }
    av_packet_free(&pkt);
    av_frame_free(&fr);
    video_done = 1;
    return NULL;
}

// ------------------------------------------------------------------ KTVR (prerendered, panel-ready) playback
// A KTVR file (tools/ktv-prerender.py; format in research_notes/.../prerender_panel_ready.md) is already
// scaled, dithered and diffed on the PC: each frame is the changed rectangles' pixels. ktvdec plays it into
// the same shared picture with the same clock, commands and seqlock as a video, so the player needs no
// change: the picture is drawn centred in W x H (the file must fit), in the format asked for (1-bit / 4-bit
// files give 0/255 / 17*v grey bytes for y8, y8d and y8d16; y1 is shown as y8, which the header says).
// Frames are deltas, so none is skipped: frames that are late are drawn back to back and published once.
// The file is read front to back through FFmpeg's I/O (file or http(s), so a file still being downloaded
// plays as far as it is there), keeping only what is not drawn yet; frame offsets are remembered, so a
// seek goes back to the key frame at or before the target and draws forward from it.
// Used when the input is a local file that starts with "KTVR", a URL whose path ends in .ktvr, or --raw.
static double cpu_s(clockid_t id);
typedef struct {
    AVIOContext *io;
    uint8_t *buf; size_t cap, len; int64_t base;    // bytes [base, base + len) of the file
    int eof;
    ktvr v;
    uint8_t hdr[64];
    uint8_t *scratch; size_t scap;
    int64_t *off; uint32_t *pts; uint8_t *key; long n, ncap;   // frames walked so far
    int64_t next_at;                                            // where the record after them starts
    int x0, y0, dfmt;
} Raw;
static Raw rw;
static int o_raw;

// have bytes [abs, abs + need) in the buffer (reads more, dropping what lies before abs); 1 ok, 0 not (end)
static int raw_have(int64_t abs, size_t need) {
    if (abs < rw.base || abs > rw.base + (int64_t)rw.len) { // outside the window: start a new one there
        if (avio_seek(rw.io, abs, SEEK_SET) < 0) return 0;
        rw.base = abs; rw.len = 0; rw.eof = 0;
    } else if (abs - rw.base > (1 << 22)) { // drop what is behind us (keeps memory small on long files)
        size_t d = (size_t)(abs - rw.base);
        memmove(rw.buf, rw.buf + d, rw.len - d);
        rw.len -= d; rw.base = abs;
    }
    size_t want = (size_t)(abs - rw.base) + need;
    while (rw.len < want) {
        if (rw.eof) return 0;
        if (rw.cap < want) {
            size_t nc = rw.cap ? rw.cap : 1 << 20;
            while (nc < want) nc *= 2;
            uint8_t *nb = realloc(rw.buf, nc);
            if (!nb) return 0;
            rw.buf = nb; rw.cap = nc;
        }
        int r = avio_read_partial(rw.io, rw.buf + rw.len, (int)(rw.cap - rw.len > (1 << 20) ? 1 << 20 : rw.cap - rw.len));
        if (r == AVERROR_EOF || (r <= 0 && avio_feof(rw.io))) { rw.eof = 1; return 0; }
        if (r <= 0) { if (quit) return 0; usleep(20000); continue; } // network hiccup: FFmpeg reconnects
        rw.len += r;
    }
    return 1;
}
static uint32_t le32(const uint8_t *q) { return (uint32_t)q[0] | (uint32_t)q[1] << 8 | (uint32_t)q[2] << 16 | (uint32_t)q[3] << 24; }
// frame i's record (walking the file up to it if needed): 1 ok, 0 not there (end), -1 corrupt
static int raw_frame(long i, ktvr_frame_t *f) {
    while (rw.n <= i) {
        int64_t at = rw.n ? rw.next_at : (rw.hdr[6] | rw.hdr[7] << 8);
        if (rw.v.nframes && rw.n >= (long)rw.v.nframes) return 0; // (the frame index follows the last record)
        if (!raw_have(at, 16)) return 0;
        const uint8_t *q = rw.buf + (at - rw.base);
        uint32_t sz = le32(q);
        if (sz < 16 || sz > (64u << 20)) return -1;
        if (rw.n == rw.ncap) {
            long nc = rw.ncap ? rw.ncap * 2 : 1024;
            int64_t *o = realloc(rw.off, nc * sizeof *o);
            if (o) rw.off = o;
            uint32_t *p = realloc(rw.pts, nc * sizeof *p);
            if (p) rw.pts = p;
            uint8_t *k = realloc(rw.key, nc);
            if (k) rw.key = k;
            if (!o || !p || !k) return -1;
            rw.ncap = nc;
        }
        rw.off[rw.n] = at;
        rw.pts[rw.n] = le32(q + 4);
        rw.key[rw.n] = q[10] & 1;
        rw.n++;
        rw.next_at = at + sz;
    }
    int64_t at = rw.off[i];
    if (!raw_have(at, 16)) return 0;
    uint32_t sz = le32(rw.buf + (at - rw.base));
    if (!raw_have(at, sz)) return 0;
    return ktvr_record(rw.buf + (at - rw.base), rw.len - (size_t)(at - rw.base), f) > 0 ? 1 : -1;
}
// draw frame i into the shared picture (inside the caller's seqlock write)
static int raw_draw(long i, uint32_t *pts_ms) {
    ktvr_frame_t f;
    int r = raw_frame(i, &f);
    if (r <= 0) return r;
    if (rw.scap < f.raw_size + 16) {
        uint8_t *s2 = realloc(rw.scratch, f.raw_size + 16);
        if (!s2) return -1;
        rw.scratch = s2; rw.scap = f.raw_size + 16;
    }
    if (ktvr_draw(&rw.v, &f, rw.scratch, pix, ostride, rw.dfmt, rw.x0, rw.y0)) return -1;
    *pts_ms = f.pts_ms;
    return 1;
}
static int raw_open(const char *url) {
    AVDictionary *opt = NULL;
    if (o_ua) av_dict_set(&opt, "user_agent", o_ua, 0);
    av_dict_set_int(&opt, "rw_timeout", (int64_t)(o_timeout * 1e6), 0);
    av_dict_set(&opt, "reconnect", "1", 0);
    if (o_ca) { av_dict_set(&opt, "ca_file", o_ca, 0); av_dict_set(&opt, "tls_verify", "1", 0); }
    int r = avio_open2(&rw.io, url, AVIO_FLAG_READ, NULL, &opt);
    av_dict_free(&opt);
    if (r < 0) return r;
    if (!raw_have(0, 64)) return AVERROR_INVALIDDATA;
    memcpy(rw.hdr, rw.buf, 64);
    if (ktvr_open_head(&rw.v, rw.hdr, 64)) return AVERROR_INVALIDDATA;
    return 0;
}
// is this input a KTVR file? (a local file is peeked at; a URL only by its name, so no extra request)
static int is_raw(const char *url) {
    if (o_raw) return 1;
    if (strstr(url, "://")) {
        const char *q = strchr(url, '?'), *e = q ? q : url + strlen(url);
        return e - url > 5 && !strncasecmp(e - 5, ".ktvr", 5);
    }
    FILE *f = fopen(url, "rb");
    char m[4] = { 0 };
    int ok = f && fread(m, 1, 4, f) == 4 && !memcmp(m, "KTVR", 4);
    if (f) fclose(f);
    return ok;
}
// where the picture goes, and in which format ktvr_draw writes it
static int raw_place(void) {
    if (rw.v.w > ow || rw.v.h > oh) return -1;
    rw.x0 = (ow - rw.v.w) / 2; rw.y0 = (oh - rw.v.h) / 2;
    rw.dfmt = fmt_id >= KTV_Y8 ? KTVR_Y8 : (fmt_id == KTV_RGBX ? KTVR_RGBX : KTVR_BGRX);
    return 0;
}
static void raw_publish_begin(void) { volatile uint32_t *seq = (volatile uint32_t *)(map + 24); *seq = *seq + 1; __sync_synchronize(); }
static void raw_publish_end(double pts) {
    volatile uint32_t *seq = (volatile uint32_t *)(map + 24);
    hdr64(32, (int64_t)(pts * 1e6));
    hdr32(28, (uint32_t)dropped);
    hdr32(64, rw.v.w); hdr32(68, rw.v.h);
    hdr32(72, (uint32_t)++shown);
    __sync_synchronize();
    *seq = *seq + 1;
}
// key frame at or before frame i (frames walked so far)
static long raw_key_before(long i) { while (i > 0 && !rw.key[i]) i--; return i; }

static void *raw_thread(void *arg) {
    (void)arg;
    int my_seek = seek_gen - 1, eof = 0; // a "seek" to the start (or --start) shows the first picture
    long next = 0;
    while (!quit) {
        if (my_seek != seek_gen) {
            pthread_mutex_lock(&mu);
            my_seek = seek_gen;
            double t = seek_to;
            pthread_mutex_unlock(&mu);
            set_state(ST_SEEK);
            // the last frame at or before t (walk on if t is past the frames seen so far)
            long i = 0;
            ktvr_frame_t f;
            while (raw_frame(i + 1, &f) == 1 && rw.pts[i + 1] <= t * 1000 + 0.5) i++;
            if (raw_frame(i, &f) != 1) { set_error("KTVR: no frames", 0); break; }
            long k = raw_key_before(i);
            uint32_t pm = 0;
            raw_publish_begin();
            memset(pix, 0, (size_t)ostride * oh); // the key frame redraws the picture; bars stay black
            for (long j = k; j <= i; j++) if (raw_draw(j, &pm) < 0) { fprintf(stderr, "ktvdec: KTVR frame %ld corrupt\n", j); break; }
            raw_publish_end(pm / 1000.0);
            clock_set(pm / 1000.0);
            next = i + 1; eof = 0;
            hdr32(40, 0);
            set_state(paused ? ST_PAUSE : ST_PLAY);
        }
        if (eof || paused) {
            if (!eof && paused) set_state(ST_PAUSE);
            hdr64(56, (int64_t)(clock_now() * 1e6));
            usleep(20000);
            continue;
        }
        ktvr_frame_t f;
        int r = raw_frame(next, &f);
        if (r < 0) { set_error("KTVR: corrupt file", 0); break; }
        if (r == 0) { eof = 1; hdr32(40, 1); set_state(ST_END); continue; }
        double pts = rw.pts[next] / 1000.0, c = clock_now();
        hdr64(56, (int64_t)(c * 1e6));
        if (pts > c + 0.004) { double w = pts - c; usleep((useconds_t)((w > 0.02 ? 0.02 : w) * 1e6)); continue; }
        // due: draw it and every later frame that is due too, publish once
        uint32_t pm = 0;
        raw_publish_begin();
        int bad = 0;
        do {
            if (raw_draw(next, &pm) < 0) { bad = 1; break; }
            next++;
            if (next - 1 > 0 && pm / 1000.0 < c - 0.004) dropped++; // late (drawn, but not shown on its own)
        } while (!quit && my_seek == seek_gen && raw_frame(next, &f) == 1 && rw.pts[next] / 1000.0 <= c + 0.004);
        raw_publish_end(pm / 1000.0);
        if (bad) { set_error("KTVR: corrupt frame", 0); break; }
        set_state(ST_PLAY);
    }
    video_done = 1;
    return NULL;
}

// --bench FILE.ktvr: draw every frame as fast as possible (no clock), times per frame
static int raw_bench(const char *in) {
    int r = raw_open(in);
    if (r < 0) { fprintf(stderr, "ktvdec: not a KTVR file\n"); return 1; }
    if (!ow) ow = rw.v.w;
    if (!oh) oh = rw.v.h;
    ostride = (row_bytes(ow, fmt_id) + 15) & ~15;
    map = av_mallocz(HDR + (size_t)ostride * oh);
    pix = map + HDR;
    if (raw_place()) { fprintf(stderr, "ktvdec: KTVR picture %dx%d is larger than %dx%d\n", rw.v.w, rw.v.h, ow, oh); return 1; }
    double t0 = now_s(), c0 = cpu_s(CLOCK_PROCESS_CPUTIME_ID);
    long n = 0;
    uint32_t pm;
    while ((r = raw_draw(n, &pm)) == 1) n++;
    double wall = now_s() - t0, cpu = cpu_s(CLOCK_PROCESS_CPUTIME_ID) - c0;
    if (r < 0) { fprintf(stderr, "ktvdec: KTVR frame %ld corrupt\n", n); return 1; }
    fprintf(stderr, "ktvdec: KTVR %dx%d pixfmt %d, %ld frames -> %dx%d\n", rw.v.w, rw.v.h, rw.v.pixfmt, n, ow, oh);
    printf("frames %ld, draw %.3f ms/frame (read + LZ4 + write), wall %.2f s\n", n, n ? wall / n * 1000 : 0, wall);
    printf("cpu %.2f s: %.3f ms per frame\n", cpu, n ? cpu / n * 1000 : 0);
    return 0;
}

// ------------------------------------------------------------------ audio thread
static Input ain;
static int pcm_fd = -1;
static int open_pcm(const char *path);
// The Bluetooth pipeline (kt_youtube's ktyt_audio.lua) plays the FIFO from the moment it is opened and
// restarts when the writer closes it, like Chromium's ALSA output does on pause: so on pause / seek
// the FIFO is closed (nothing stale or late is played) and reopened when the sound goes on.
static void drop_pcm(void) {
    if (pcm_fd >= 0) { close(pcm_fd); pcm_fd = -1; }
    pthread_mutex_lock(&mu);
    a_pts = -1;
    pthread_mutex_unlock(&mu);
}
static int ensure_pcm(void) {
    if (pcm_fd < 0) pcm_fd = open_pcm(o_pcm);
    return pcm_fd >= 0;
}
static void *audio_thread(void *arg) {
    (void)arg;
    AVPacket *pkt = av_packet_alloc();
    AVFrame *fr = av_frame_alloc();
    SwrContext *swr = NULL;
    AVChannelLayout stereo = AV_CHANNEL_LAYOUT_STEREO;
    if (swr_alloc_set_opts2(&swr, &stereo, AV_SAMPLE_FMT_S16, 48000, &ain.cc->ch_layout, ain.cc->sample_fmt,
                            ain.cc->sample_rate, 0, NULL) < 0 || swr_init(swr) < 0) {
        fprintf(stderr, "ktvdec: audio resampler failed\n");
        goto off;
    }
    uint8_t *out = av_malloc(48000 * 4); // 1 s
    int my_seek = seek_gen;
    double skip_until = -1;
    while (!quit) {
        if (my_seek != seek_gen) {
            pthread_mutex_lock(&mu);
            my_seek = seek_gen;
            double t = seek_to;
            pthread_mutex_unlock(&mu);
            drop_pcm();
            seek_input(&ain, t);
            swr_init(swr);
            skip_until = t;
        }
        if (paused) { drop_pcm(); usleep(20000); continue; }
        int r = av_read_frame(ain.fc, pkt);
        if (r == AVERROR_EOF) break;
        if (r < 0) { usleep(50000); continue; }
        if (pkt->stream_index != ain.si) { av_packet_unref(pkt); continue; }
        avcodec_send_packet(ain.cc, pkt);
        av_packet_unref(pkt);
        while (!quit && avcodec_receive_frame(ain.cc, fr) == 0) {
            double pts = frame_pts(&ain, fr);
            double dur = (double)fr->nb_samples / fr->sample_rate;
            if (pts + dur < skip_until || my_seek != seek_gen) { av_frame_unref(fr); continue; }
            skip_until = -1;
            int n = swr_convert(swr, &out, 48000, (const uint8_t **)fr->extended_data, fr->nb_samples);
            av_frame_unref(fr);
            if (n <= 0) continue;
            int vol = o_vol;
            if (vol != 100) {
                int16_t *s16 = (int16_t *)out;
                for (int i = 0; i < n * 2; i++) s16[i] = (int16_t)((s16[i] * vol) / 100);
            }
            size_t len = (size_t)n * 4, off = 0;
            while (off < len && !quit && my_seek == seek_gen) {
                if (paused) { drop_pcm(); usleep(20000); continue; } // keep the rest for after the pause
                if (!ensure_pcm()) { fprintf(stderr, "ktvdec: sound gone (nobody reads the pipe)\n"); goto off; }
                ssize_t w = write(pcm_fd, out + off, len - off > 8192 ? 8192 : len - off); // blocks: real time
                if (w < 0) { if (errno == EINTR) continue; drop_pcm(); continue; } // reader restarted: reopen
                off += w;
                pthread_mutex_lock(&mu);
                if (my_seek == seek_gen) a_pts = pts + (double)off / (48000 * 4);
                pthread_mutex_unlock(&mu);
            }
        }
    }
off:
    // no more audio: the wall clock takes over from where the sound was
    {
        double c = clock_now();
        pthread_mutex_lock(&mu);
        use_audio = 0;
        base_pts = c; base_t = now_s();
        pthread_mutex_unlock(&mu);
        hdr32(76, 0);
    }
    av_packet_free(&pkt);
    av_frame_free(&fr);
    return NULL;
}

static int open_pcm(const char *path) {
    // a reader (the Bluetooth pipeline) must be there; don't wait forever for one
    for (int i = 0; i < 60 && !quit; i++) {
        int fd = open(path, O_WRONLY | O_NONBLOCK);
        if (fd >= 0) { fcntl(fd, F_SETFL, fcntl(fd, F_GETFL) & ~O_NONBLOCK); return fd; }
        if (errno != ENXIO && errno != ENOENT) break;
        usleep(100000);
    }
    return -1;
}

// ------------------------------------------------------------------ commands
static void *cmd_thread(void *arg) {
    (void)arg;
    char line[128];
    while (fgets(line, sizeof line, stdin)) {
        pthread_mutex_lock(&mu);
        if (line[0] == 'q') { quit = 1; }
        else if (line[0] == 'p' && !paused) { pause_pos = use_audio && a_pts >= 0 ? a_pts - o_alat : base_pts + (now_s() - base_t); paused = 1; }
        else if (line[0] == 'r' && paused) { paused = 0; base_pts = pause_pos; base_t = now_s(); if (use_audio) a_pts = -1; }
        else if (line[0] == 'v') { int v = atoi(line + 1); o_vol = v < 0 ? 0 : (v > 100 ? 100 : v); }
        else if (line[0] == 's') {
            double t = atof(line + 1);
            seek_to = t < 0 ? 0 : t;
            pause_pos = base_pts = seek_to; base_t = now_s();
            if (use_audio) a_pts = -1;
            seek_gen++;
        }
        pthread_mutex_unlock(&mu);
        if (quit) break;
    }
    quit = 1; // stdin closed: KOReader is gone
    return NULL;
}

// ------------------------------------------------------------------ bench (decode speed test)
// Decodes the whole file as fast as it can and converts the frames the player would convert: one in
// --every N, or what --fps N lets through (the player's own rule), leaving the others undecoded when they
// are non-reference frames, as the player does (--noskip: decode every frame). Times are per stage:
// read (demux), decode (send + receive; with threads this includes waiting for the other threads), convert.
// CPU time counts every thread of the process, so it shows the cost of threading too.
// --dump FILE writes each converted frame as decoded (raw YUV, before conversion) to compare pictures.
static double cpu_s(clockid_t id) {
    struct timespec ts;
    clock_gettime(id, &ts);
    return ts.tv_sec + ts.tv_nsec / 1e9;
}
static void dump_frame(FILE *f, AVFrame *fr) {
    const AVPixFmtDescriptor *d = av_pix_fmt_desc_get(fr->format);
    if (!f || !d) return;
    for (int p = 0; p < 4 && fr->data[p]; p++) {
        int w = p ? AV_CEIL_RSHIFT(fr->width, d->log2_chroma_w) : fr->width;
        int h = p ? AV_CEIL_RSHIFT(fr->height, d->log2_chroma_h) : fr->height;
        if (d->comp[0].depth > 8) w *= 2;
        for (int y = 0; y < h; y++) fwrite(fr->data[p] + (size_t)y * fr->linesize[p], 1, w, f);
    }
}
static int bench(const char *in, int every, int threads, const char *dump) {
    Input b = { 0 };
    int r = open_input(&b, in, AVMEDIA_TYPE_VIDEO, threads);
    if (r < 0) { char e[64]; av_strerror(r, e, sizeof e); fprintf(stderr, "ktvdec: open %s\n", e); return 1; }
    if (!ow) ow = b.cc->width;
    if (!oh) oh = b.cc->height;
    ostride = (row_bytes(ow, fmt_id) + 15) & ~15;
    map = av_mallocz(HDR + (size_t)ostride * oh);
    pix = map + HDR;
    tmp = av_malloc((size_t)ow * oh * obpp + 64);
    tmp2 = av_malloc((size_t)ow * oh + 64);
    FILE *df = dump ? fopen(dump, "wb") : NULL;
    // the player's convert rule: a frame less than thr after the last converted one is not converted
    double thr = o_fps > 0 ? 1.0 / o_fps - 0.004 : (b.dur > 0 ? every * b.dur - 0.004 : 0);
    pace_stride = o_fps > 0 ? stride_for(b.dur) : (b.dur > 0 ? every : 1);
    fprintf(stderr, "ktvdec: %s %dx%d -> %dx%d, %d thread(s) (%s), %.2f fps, converting 1 in %d%s%s\n",
            b.cc->codec->name, b.cc->width, b.cc->height, ow, oh, threads,
            b.cc->active_thread_type == FF_THREAD_FRAME ? "frame" : b.cc->active_thread_type == FF_THREAD_SLICE ? "slice" : "none",
            b.dur > 0 ? 1 / b.dur : 0, pace_stride, o_skip ? "" : ", skipping nothing", o_fast ? ", fast" : "");
    AVPacket *pkt = av_packet_alloc();
    AVFrame *fr = av_frame_alloc();
    double t_rd = 0, t_dec = 0, t_cvt = 0, c_cvt = 0, t0 = now_s(), c0 = cpu_s(CLOCK_PROCESS_CPUTIME_ID), last = -1;
    long n = 0, nf = 0, nc = 0;
    int eof = 0;
    while (!eof) {
        double a = now_s();
        r = av_read_frame(b.fc, pkt);
        double a2 = now_s();
        t_rd += a2 - a;
        if (r < 0) { avcodec_send_packet(b.cc, NULL); eof = 1; }
        else if (pkt->stream_index != b.si) { av_packet_unref(pkt); continue; }
        else { n++; if (pace_packet(&b, pkt, -1, last, 0)) avcodec_send_packet(b.cc, pkt); av_packet_unref(pkt); }
        a = a2;
        while (avcodec_receive_frame(b.cc, fr) == 0) {
            double c = now_s();
            t_dec += c - a;
            nf++;
            double pts = frame_pts(&b, fr);
            int conv = thr > 0 ? (last < 0 || pts < last || pts - last >= thr) : nf % every == 0;
            if (conv) {
                double cc0 = cpu_s(CLOCK_THREAD_CPUTIME_ID);
                publish(fr, pts);
                c_cvt += cpu_s(CLOCK_THREAD_CPUTIME_ID) - cc0;
                t_cvt += now_s() - c;
                nc++;
                last = pts;
                dump_frame(df, fr);
            }
            av_frame_unref(fr);
            a = now_s();
        }
        t_dec += now_s() - a;
    }
    double wall = now_s() - t0, cpu = cpu_s(CLOCK_PROCESS_CPUTIME_ID) - c0;
    if (df) fclose(df);
    printf("frames %ld, decode %.2f ms/frame, convert %.2f ms/frame (%ld converted), dropped 0, wall %.1f s\n",
           n, n ? t_dec / n * 1000 : 0, nc ? t_cvt / nc * 1000 : 0, nc, wall);
    printf("decoded %ld, left undecoded %ld, read %.2f ms/frame\n", nf, n - nf, n ? t_rd / n * 1000 : 0);
    printf("cpu %.2f s: read+decode %.2f ms per source frame, %.2f ms per converted frame; convert %.2f ms per converted frame\n",
           cpu, n ? (cpu - c_cvt) / n * 1000 : 0, nc ? (cpu - c_cvt) / nc * 1000 : 0, nc ? c_cvt / nc * 1000 : 0);
    return 0;
}

int main(int argc, char **argv) {
    const char *in = NULL, *shm = NULL, *fmt_s = "bgrx", *aurl = NULL;
    const char *dump = NULL;
    int bench_mode = 0, every = 1;
    double start = 0;
    for (int i = 1; i < argc; i++) {
        const char *a = argv[i];
        int more = i + 1 < argc;
        if (!strcmp(a, "--bench")) bench_mode = 1;
        else if (!strcmp(a, "--shm") && more) shm = argv[++i];
        else if (!strcmp(a, "-w") && more) ow = atoi(argv[++i]);
        else if (!strcmp(a, "-h") && more) oh = atoi(argv[++i]);
        else if (!strcmp(a, "-f") && more) fmt_s = argv[++i];
        else if (!strcmp(a, "--rot") && more) orot = atoi(argv[++i]);
        else if (!strcmp(a, "--conv") && more) o_sws = !strcmp(argv[++i], "sws");
        else if (!strcmp(a, "--every") && more) every = atoi(argv[++i]);
        else if (!strcmp(a, "-t") && more) { o_threads = atoi(argv[++i]); if (o_threads < 1) o_threads = 1; }
        else if (!strcmp(a, "--tt") && more) { a = argv[++i]; o_tt = !strcmp(a, "frame") ? 1 : !strcmp(a, "slice") ? 2 : 0; }
        else if (!strcmp(a, "--fast") && more) o_fast = atoi(argv[++i]);
        else if (!strcmp(a, "--noskip")) o_skip = 0;
        else if (!strcmp(a, "--raw")) o_raw = 1;
        else if (!strcmp(a, "--copt") && more) {
            char kv[128];
            snprintf(kv, sizeof kv, "%s", argv[++i]);
            char *eq = strchr(kv, '=');
            if (eq) { *eq = 0; av_dict_set(&o_copt, kv, eq + 1, 0); }
        }
        else if (!strcmp(a, "--dump") && more) dump = argv[++i];
        else if (!strcmp(a, "--start") && more) start = atof(argv[++i]);
        else if (!strcmp(a, "--audio") && more) aurl = argv[++i];
        else if (!strcmp(a, "--pcm") && more) o_pcm = argv[++i];
        else if (!strcmp(a, "--alat") && more) o_alat = atof(argv[++i]);
        else if (!strcmp(a, "--fps") && more) o_fps = atof(argv[++i]);
        else if (!strcmp(a, "--hyst") && more) o_hyst = atoi(argv[++i]);
        else if (!strcmp(a, "--curve") && more) { double ca = 1, cd = 0; sscanf(argv[++i], "%lf,%lf", &ca, &cd); ktv_grey_curve(ca, cd); }
        else if (!strcmp(a, "--maxh") && more) o_maxh = atoi(argv[++i]);
        else if (!strcmp(a, "--vol") && more) { int v = atoi(argv[++i]); o_vol = v < 0 ? 0 : (v > 100 ? 100 : v); }
        else if (!strcmp(a, "--ua") && more) o_ua = argv[++i];
        else if (!strcmp(a, "--ca") && more) o_ca = argv[++i];
        else if (!strcmp(a, "--timeout") && more) o_timeout = atof(argv[++i]);
        else in = a;
    }
    if (!in || (!bench_mode && !shm)) {
        fprintf(stderr, "usage: ktvdec --shm PATH|--bench [-w W -h H] [-f bgrx|rgbx|y8|y8d|y8d16|y1] [--hyst H] [--curve A,D] [--rot 0|90|270] [--conv ktv|sws] [--start S]\n"
                        "              [--audio URL --pcm FIFO [--alat S] [--vol 0-100]] [--maxh H] [--fps N] [--ua UA] [--ca FILE] [--timeout S]\n"
                        "              [-t THREADS] [--tt frame|slice] [--fast 0|1|2] [--noskip] [--copt KEY=VAL] [--every N] [--dump F] [--raw] URL\n");
        return 2;
    }
    if (orot != 90 && orot != 270) orot = 0;
    if (every < 1) every = 1;
    static const char *fmts[] = { "bgrx", "rgbx", "y8", "y8d", "y8d16", "y1" };
    fmt_id = -1;
    for (int k = 0; k < 6; k++) if (!strcmp(fmt_s, fmts[k])) fmt_id = k;
    if (fmt_id < 0) { fprintf(stderr, "ktvdec: unknown format %s\n", fmt_s); return 2; }
    opix = fmt_id >= KTV_Y8 ? AV_PIX_FMT_GRAY8 : (fmt_id == KTV_RGBX ? AV_PIX_FMT_RGB0 : AV_PIX_FMT_BGR0);
    obpp = fmt_id >= KTV_Y8 ? 1 : 4;
    avformat_network_init();
    if (bench_mode) return is_raw(in) ? raw_bench(in) : bench(in, every, o_threads, dump);

    signal(SIGPIPE, SIG_IGN);
    if (ow <= 0 || oh <= 0) { ow = 640; oh = 360; }
    ostride = (row_bytes(ow, fmt_id) + 15) & ~15;
    size_t mapsz = HDR + (size_t)ostride * oh;
    int fd = open(shm, O_RDWR | O_CREAT | O_TRUNC, 0600);
    if (fd < 0 || ftruncate(fd, mapsz) < 0) { perror("ktvdec: shm"); return 1; }
    map = mmap(NULL, mapsz, PROT_READ | PROT_WRITE, MAP_SHARED, fd, 0);
    close(fd);
    if (map == MAP_FAILED) { perror("ktvdec: mmap"); return 1; }
    memset(map, 0, mapsz); // black picture (BGR0 / grey 0)
    uint32_t h[6] = { 0x4656544b, 2, (uint32_t)ow, (uint32_t)oh, (uint32_t)ostride, (uint32_t)fmt_id };
    memcpy(map, h, sizeof h);
    pix = map + HDR;
    tmp = av_malloc((size_t)ow * oh * obpp + 64);
    tmp2 = av_malloc((size_t)ow * oh + 64);
    set_state(ST_OPEN);

    pthread_t tc, tv, ta;
    pthread_create(&tc, NULL, cmd_thread, NULL);
    int raw = is_raw(in), r;
    if (raw) {
        if ((r = raw_open(in)) < 0) { set_error("KTVR", r); return 1; }
        if (raw_place()) { set_error("KTVR picture larger than the output", 0); return 1; }
        if (rw.v.nframes && rw.v.fps_num) hdr64(48, (int64_t)((double)rw.v.nframes * rw.v.fps_den / rw.v.fps_num * 1e6));
        fprintf(stderr, "ktvdec: KTVR %dx%d pixfmt %d, %u frames\n", rw.v.w, rw.v.h, rw.v.pixfmt, rw.v.nframes);
    } else {
        r = open_input(&vin, in, AVMEDIA_TYPE_VIDEO, o_threads);
        if (r < 0) { set_error("video", r); return 1; }
        if (vin.fc->duration > 0) hdr64(48, vin.fc->duration);
        fprintf(stderr, "ktvdec: video %s %dx%d\n", vin.cc->codec->name, vin.cc->width, vin.cc->height);
    }
    if (aurl && o_pcm) {
        if ((r = open_input(&ain, aurl, AVMEDIA_TYPE_AUDIO, 1)) < 0) { char e[64]; av_strerror(r, e, sizeof e); fprintf(stderr, "ktvdec: no audio (%s)\n", e); }
        else if ((pcm_fd = open_pcm(o_pcm)) < 0) fprintf(stderr, "ktvdec: no audio (nobody reads %s)\n", o_pcm);
        else { use_audio = 1; hdr32(76, 1); fprintf(stderr, "ktvdec: audio %s\n", ain.cc->codec->name); }
    }
    if (start > 0) { seek_to = start; if (!raw) seek_gen++; } // (raw_thread starts with a seek to seek_to)
    clock_set(start);
    signal(SIGTERM, on_term);
    pthread_create(&tv, NULL, raw ? raw_thread : video_thread, NULL);
    if (use_audio) pthread_create(&ta, NULL, audio_thread, NULL);
    // a line every 10 s for the log (kobo-link log reads it off the device)
    double t0 = now_s(), next = t0 + 10;
    long last_shown = 0;
    while (!video_done) {
        usleep(100000);
        double n = now_s();
        if (n >= next) {
            next = n + 10;
            fprintf(stderr, "ktvdec: %.0f s: pos %.1f, %.1f fps shown, %ld dropped, %ld left undecoded%s\n", n - t0,
                    clock_now(), (shown - last_shown) / 10.0, dropped, pace_sent - pace_got, paused ? " (paused)" : "");
            last_shown = shown;
        }
    }
    pthread_join(tv, NULL);
    fprintf(stderr, "ktvdec: done after %.0f s, %ld shown, %ld dropped, %ld left undecoded\n", now_s() - t0, shown, dropped,
            pace_sent - pace_got);
    if (pcm_fd >= 0) close(pcm_fd);
    return 0;
}
