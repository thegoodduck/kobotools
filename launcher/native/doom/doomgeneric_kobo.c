// Doom on the Kobo Clara Colour: doomgeneric front end drawing with FBInk, played with an on-screen
// multitouch gamepad (portrait: game on top, pad below).
// Usage: kt-doom <font.ttf> [doom args, e.g. -iwad doom1.wad]
// Display: each frame is the game scaled 320x200 -> 1072x670, sent as A2 + HW Floyd-Steinberg dither
// (the "Turbo colour" recipe from kt_youtube); a non-flashing GCC16 pass every CLEAN_EVERY frames
// and the ◐ button clear the ghosts. Built with -DKT_HOST it runs on the PC without screen or touch,
// plays a scripted key sequence and writes PPM screenshots (see build-doom.sh).
#include "doomgeneric.h"
#include <errno.h>
#include <fcntl.h>
#include <linux/input.h>
#include <stdarg.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/ioctl.h>
#include <sys/time.h>
#include <unistd.h>
// linux/input.h has its own KEY_ENTER (28), KEY_TAB, ...: drop them so Doom's codes win (else OK/MAP
// send keys Doom ignores)
#undef KEY_ENTER
#undef KEY_TAB
#undef KEY_BACKSPACE
#undef KEY_MINUS
#undef KEY_EQUALS
#undef KEY_PAUSE
#undef KEY_CAPSLOCK
#undef KEY_NUMLOCK
#undef KEY_HOME
#undef KEY_END
#undef KEY_PAGEUP
#undef KEY_PAGEDOWN
#undef KEY_F1
#undef KEY_F2
#undef KEY_F3
#undef KEY_F4
#undef KEY_F5
#undef KEY_F6
#undef KEY_F7
#undef KEY_F8
#undef KEY_F9
#undef KEY_F10
#undef KEY_F11
#undef KEY_F12
#include "doomkeys.h"
#ifndef KT_HOST
#include "fbink.h"
#endif
#define STB_TRUETYPE_IMPLEMENTATION
#include "stb_truetype.h"

#define W 1072
#define H 1448
#define GAME_H 670                 // 320x200 * 3.35
#define FRAME_MS 80                // min time between panel updates (~12 fps; A2 takes ~120 ms)
#define CLEAN_EVERY 90             // frames between automatic ghost-cleaning refreshes
#define MAX_DEV 16
#define NSLOT 10
#define BIT(arr, b) ((arr[(b) / (8 * sizeof(long))] >> ((b) % (8 * sizeof(long)))) & 1)

static unsigned char canvas[W * H * 3];
static int xmap[W];

// ---- gamepad -------------------------------------------------------------------------------------
enum { A_KEY, A_KEY2, A_WEAPON, A_QUIT, A_CLEAN };
typedef struct {
    int x, y, w, h;
    const char *label;
    int act, k1, k2;     // action, doom keys
    int held;            // keys currently pressed by this button (for A_WEAPON: the digit sent)
} Btn;

#define PAD_Y 680
#define TOP_H 120
#define GRID_Y (PAD_Y + TOP_H + 10)
#define CELL_W 200
#define CELL_H ((H - GRID_Y) / 3)
#define RX 610
static Btn btns[] = {
    // top strip
    { 0 * 153, PAD_Y, 153, TOP_H, "QUIT", A_QUIT, 0, 0, 0 },
    { 1 * 153, PAD_Y, 153, TOP_H, "MENU", A_KEY, KEY_ESCAPE, 0, 0 },
    { 2 * 153, PAD_Y, 153, TOP_H, "OK", A_KEY, KEY_ENTER, 0, 0 },
    { 3 * 153, PAD_Y, 153, TOP_H, "YES", A_KEY, 'y', 0, 0 },
    { 4 * 153, PAD_Y, 153, TOP_H, "MAP", A_KEY, KEY_TAB, 0, 0 },
    { 5 * 153, PAD_Y, 153, TOP_H, "GUN", A_WEAPON, 0, 0, 0 },
    { 6 * 153, PAD_Y, W - 6 * 153, TOP_H, "CLEAN", A_CLEAN, 0, 0, 0 },
    // d-pad
    { 0 * CELL_W, GRID_Y + 0 * CELL_H, CELL_W, CELL_H, "FWD L", A_KEY2, KEY_UPARROW, KEY_LEFTARROW, 0 },
    { 1 * CELL_W, GRID_Y + 0 * CELL_H, CELL_W, CELL_H, "FWD", A_KEY, KEY_UPARROW, 0, 0 },
    { 2 * CELL_W, GRID_Y + 0 * CELL_H, CELL_W, CELL_H, "FWD R", A_KEY2, KEY_UPARROW, KEY_RIGHTARROW, 0 },
    { 0 * CELL_W, GRID_Y + 1 * CELL_H, CELL_W, CELL_H, "TURN L", A_KEY, KEY_LEFTARROW, 0, 0 },
    { 1 * CELL_W, GRID_Y + 1 * CELL_H, CELL_W, CELL_H, "USE", A_KEY, KEY_USE, 0, 0 },
    { 2 * CELL_W, GRID_Y + 1 * CELL_H, CELL_W, CELL_H, "TURN R", A_KEY, KEY_RIGHTARROW, 0, 0 },
    { 0 * CELL_W, GRID_Y + 2 * CELL_H, CELL_W, CELL_H, "BACK L", A_KEY2, KEY_DOWNARROW, KEY_LEFTARROW, 0 },
    { 1 * CELL_W, GRID_Y + 2 * CELL_H, CELL_W, CELL_H, "BACK", A_KEY, KEY_DOWNARROW, 0, 0 },
    { 2 * CELL_W, GRID_Y + 2 * CELL_H, CELL_W, CELL_H, "BACK R", A_KEY2, KEY_DOWNARROW, KEY_RIGHTARROW, 0 },
    // right side
    { RX, GRID_Y, W - RX, 2 * CELL_H, "FIRE", A_KEY, KEY_FIRE, 0, 0 },
    { RX, GRID_Y + 2 * CELL_H, (W - RX) / 3, CELL_H, "SIDE L", A_KEY, KEY_STRAFE_L, 0, 0 },
    { RX + (W - RX) / 3, GRID_Y + 2 * CELL_H, (W - RX) / 3, CELL_H, "USE", A_KEY, KEY_USE, 0, 0 },
    { RX + 2 * (W - RX) / 3, GRID_Y + 2 * CELL_H, W - RX - 2 * (W - RX) / 3, CELL_H, "SIDE R", A_KEY, KEY_STRAFE_R, 0, 0 },
};
#define NBTN ((int)(sizeof btns / sizeof btns[0]))

static stbtt_fontinfo font;
static int have_font;

static void fill(int x, int y, int w, int h, int r, int g, int b)
{
    for (int j = y; j < y + h; j++)
        for (int i = x; i < x + w; i++) {
            unsigned char *p = canvas + ((size_t)j * W + i) * 3;
            p[0] = r; p[1] = g; p[2] = b;
        }
}

static int utf8(const char **s)
{
    const unsigned char *p = (const unsigned char *)*s;
    int c = *p++, n = c >= 0xf0 ? 3 : c >= 0xe0 ? 2 : c >= 0xc0 ? 1 : 0;
    if (n) c &= 0x3f >> n;
    while (n-- && (*p & 0xc0) == 0x80) c = (c << 6) | (*p++ & 0x3f);
    *s = (const char *)p;
    return c;
}
static void text(const char *s, int cx, int cy, int px, int r, int g, int b)
{
    if (!have_font) return;
    float sc = stbtt_ScaleForPixelHeight(&font, px);
    int asc, desc, gap, tw = 0;
    stbtt_GetFontVMetrics(&font, &asc, &desc, &gap);
    for (const char *c = s; *c;) { int cp = utf8(&c), aw, lsb; stbtt_GetCodepointHMetrics(&font, cp, &aw, &lsb); tw += (int)(aw * sc); }
    int x = cx - tw / 2, base = cy + (int)((asc + desc) * sc / 2);
    for (const char *c = s; *c;) {
        int cp = utf8(&c), aw, lsb, x0, y0, x1, y1, bw, bh;
        stbtt_GetCodepointHMetrics(&font, cp, &aw, &lsb);
        stbtt_GetCodepointBitmapBox(&font, cp, sc, sc, &x0, &y0, &x1, &y1);
        unsigned char *bm = stbtt_GetCodepointBitmap(&font, sc, sc, cp, &bw, &bh, 0, 0);
        for (int j = 0; j < bh; j++)
            for (int i = 0; i < bw; i++) {
                int a = bm[j * bw + i], X = x + x0 + i, Y = base + y0 + j;
                if (!a || X < 0 || X >= W || Y < 0 || Y >= H) continue;
                unsigned char *p = canvas + ((size_t)Y * W + X) * 3;
                p[0] = (p[0] * (255 - a) + r * a) / 255;
                p[1] = (p[1] * (255 - a) + g * a) / 255;
                p[2] = (p[2] * (255 - a) + b * a) / 255;
            }
        stbtt_FreeBitmap(bm, NULL);
        x += (int)(aw * sc);
    }
}

static void draw_pad(void)
{
    fill(0, GAME_H, W, H - GAME_H, 255, 255, 255);
    for (int i = 0; i < NBTN; i++) {
        Btn *b = &btns[i];
        int quit = b->act == A_QUIT, fire = b->k1 == KEY_FIRE;
        fill(b->x + 4, b->y + 4, b->w - 8, b->h - 8, 0, 0, 0);
        if (quit) fill(b->x + 8, b->y + 8, b->w - 16, b->h - 16, 200, 30, 30);
        else if (fire) fill(b->x + 8, b->y + 8, b->w - 16, b->h - 16, 220, 90, 20);
        else fill(b->x + 8, b->y + 8, b->w - 16, b->h - 16, 235, 235, 235);
        int fg = (quit || fire) ? 255 : 0;
        text(b->label, b->x + b->w / 2, b->y + b->h / 2, b->h > 300 ? 64 : (b->w < 170 ? 36 : 44), fg, fg, fg);
    }
}

// ---- key queue -----------------------------------------------------------------------------------
#define KQ 64
static unsigned short kq[KQ];
static int kq_r, kq_w;
static void push_key(int pressed, int key)
{
    kq[kq_w] = (unsigned short)((pressed << 8) | (key & 0xff));
    kq_w = (kq_w + 1) % KQ;
}
int DG_GetKey(int *pressed, unsigned char *key)
{
    if (kq_r == kq_w) return 0;
    unsigned short d = kq[kq_r];
    kq_r = (kq_r + 1) % KQ;
    *pressed = d >> 8;
    *key = d & 0xff;
    return 1;
}

static int clean_req;
static void quit_now(void);

static void btn_down(Btn *b)
{
    static int weapon = 1;
    switch (b->act) {
    case A_KEY: push_key(1, b->k1); break;
    case A_KEY2: push_key(1, b->k1); push_key(1, b->k2); break;
    case A_WEAPON: weapon = weapon % 7 + 1; b->held = '0' + weapon; push_key(1, b->held); break;
    case A_QUIT: quit_now(); break;
    case A_CLEAN: clean_req = 1; break;
    }
}
static void btn_up(Btn *b)
{
    switch (b->act) {
    case A_KEY: push_key(0, b->k1); break;
    case A_KEY2: push_key(0, b->k1); push_key(0, b->k2); break;
    case A_WEAPON: if (b->held) push_key(0, b->held); b->held = 0; break;
    }
}

static int btn_at(int x, int y)
{
    for (int i = 0; i < NBTN; i++)
        if (x >= btns[i].x && x < btns[i].x + btns[i].w && y >= btns[i].y && y < btns[i].y + btns[i].h) return i;
    return -1;
}

static unsigned char pressed_now[NBTN];
// Given which button each finger is on, press/release the difference.
static void apply_fingers(const int *on, int n)
{
    unsigned char want[NBTN] = {0};
    for (int i = 0; i < n; i++) if (on[i] >= 0) want[on[i]] = 1;
    for (int i = 0; i < NBTN; i++) {
        if (want[i] && !pressed_now[i]) { pressed_now[i] = 1; btn_down(&btns[i]); }
        else if (!want[i] && pressed_now[i]) { pressed_now[i] = 0; btn_up(&btns[i]); }
    }
}

// ---- time ----------------------------------------------------------------------------------------
uint32_t DG_GetTicksMs(void)
{
    struct timeval tv;
    gettimeofday(&tv, NULL);
    return (uint32_t)(tv.tv_sec * 1000 + tv.tv_usec / 1000);
}
void DG_SleepMs(uint32_t ms) { usleep(ms * 1000); }
void DG_SetWindowTitle(const char *t) { (void)t; }

static void scale_game(void)
{
    for (int y = 0; y < GAME_H; y++) {
        const pixel_t *src = DG_ScreenBuffer + (size_t)(y * DOOMGENERIC_RESY / GAME_H) * DOOMGENERIC_RESX;
        unsigned char *d = canvas + (size_t)y * W * 3;
        for (int x = 0; x < W; x++, d += 3) {
            uint32_t p = src[xmap[x]];
            d[0] = (p >> 16) & 0xff; d[1] = (p >> 8) & 0xff; d[2] = p & 0xff;
        }
    }
}

static int frames;

#ifdef KT_HOST
// ---- PC test driver ------------------------------------------------------------------------------
static const char *shot_dir = ".";
static void quit_now(void) { exit(0); }
static void save_ppm(const char *name)
{
    char p[512];
    snprintf(p, sizeof p, "%s/%s", shot_dir, name);
    FILE *f = fopen(p, "wb");
    if (!f) return;
    fprintf(f, "P6\n%d %d\n255\n", W, H);
    fwrite(canvas, 1, sizeof canvas, f);
    fclose(f);
}
void DG_Init(void) { draw_pad(); }
void DG_DrawFrame(void)
{
    frames++;
    scale_game();
    // scripted play: menus -> new game -> walk + shoot
    static const struct { int f, down, key; } script[] = {
        { 40, 1, KEY_ESCAPE }, { 50, 0, KEY_ESCAPE }, // title -> menu
        { 80, 1, KEY_ENTER }, { 90, 0, KEY_ENTER },   // New game
        { 120, 1, KEY_ENTER }, { 130, 0, KEY_ENTER }, // episode
        { 160, 1, KEY_ENTER }, { 170, 0, KEY_ENTER }, // skill
        { 260, 1, KEY_UPARROW }, { 330, 0, KEY_UPARROW },
        { 340, 1, KEY_FIRE }, { 380, 0, KEY_FIRE },
    };
    for (size_t i = 0; i < sizeof script / sizeof script[0]; i++)
        if (script[i].f == frames) push_key(script[i].down, script[i].key);
    if (frames == 30) save_ppm("doom-title.ppm");
    if (getenv("KT_DBG") && frames % 20 == 0) { char n[32]; snprintf(n, sizeof n, "dbg-%03d.ppm", frames); save_ppm(n); }
    if (frames == 370) save_ppm("doom-play.ppm");
    if (frames == 400) exit(0);
}
int main(int argc, char **argv)
{
    if (argc > 1) {
        FILE *f = fopen(argv[1], "rb");
        static unsigned char ttf[4 << 20];
        if (f) { size_t n = fread(ttf, 1, sizeof ttf, f); fclose(f); have_font = n > 0 && stbtt_InitFont(&font, ttf, 0); }
    }
    if (getenv("KT_SHOTS")) shot_dir = getenv("KT_SHOTS");
    for (int x = 0; x < W; x++) xmap[x] = x * DOOMGENERIC_RESX / W;
    doomgeneric_Create(argc - 1, argv + 1);
    for (;;) doomgeneric_Tick();
}
#else
// ---- Kobo ----------------------------------------------------------------------------------------
typedef struct { int fd, touch, max_x, max_y; } Dev;
static Dev devs[MAX_DEV];
static int ndevs, fbfd = -1;
static FBInkConfig cfg;
static int color_panel;
static uint32_t last_blit;

static void open_inputs(void)
{
    for (int i = 0; i < 32 && ndevs < MAX_DEV; i++) {
        char p[64];
        snprintf(p, sizeof p, "/dev/input/event%d", i);
        int fd = open(p, O_RDONLY | O_NONBLOCK | O_CLOEXEC);
        if (fd < 0) continue;
        unsigned long ev[1] = {0}, abs[(ABS_MAX + 1) / (8 * sizeof(long)) + 1] = {0};
        unsigned long key[(KEY_MAX + 1) / (8 * sizeof(long)) + 1] = {0};
        ioctl(fd, EVIOCGBIT(0, sizeof ev), ev);
        ioctl(fd, EVIOCGBIT(EV_ABS, sizeof abs), abs);
        ioctl(fd, EVIOCGBIT(EV_KEY, sizeof key), key);
        Dev d = { fd, 0, 0, 0 };
        if (BIT(ev, EV_ABS) && (BIT(abs, ABS_MT_POSITION_X) || BIT(abs, ABS_X))) {
            struct input_absinfo ax = {0}, ay = {0};
            int mt = BIT(abs, ABS_MT_POSITION_X);
            ioctl(fd, EVIOCGABS(mt ? ABS_MT_POSITION_X : ABS_X), &ax);
            ioctl(fd, EVIOCGABS(mt ? ABS_MT_POSITION_Y : ABS_Y), &ay);
            d.touch = 1; d.max_x = ax.maximum; d.max_y = ay.maximum;
        } else if (!(BIT(ev, EV_KEY) && BIT(key, KEY_POWER))) {
            close(fd);
            continue;
        }
        ioctl(fd, EVIOCGRAB, 1);
        devs[ndevs++] = d;
    }
}

// raw panel coords -> screen (same transform as kt-home; KT_TOUCH=<swap><mirx><miry> overrides)
static int t_swap = 1, t_mirx = 1, t_miry = 0;
static void map_touch(const Dev *d, int rx, int ry, int *sx, int *sy)
{
    int ax = rx, ay = ry, amx = d->max_x, amy = d->max_y;
    if (t_swap) { ax = ry; ay = rx; amx = d->max_y; amy = d->max_x; }
    int x = amx > 0 && amx + 1 != W ? (int)((long)ax * (W - 1) / amx) : ax;
    int y = amy > 0 && amy + 1 != H ? (int)((long)ay * (H - 1) / amy) : ay;
    if (t_mirx) x = W - 1 - x;
    if (t_miry) y = H - 1 - y;
    *sx = x; *sy = y;
}

static struct { int x, y, on; } slot[NSLOT];
static int cur_slot;

static void poll_input(void)
{
    for (int i = 0; i < ndevs; i++) {
        struct input_event ev;
        while (read(devs[i].fd, &ev, sizeof ev) == sizeof ev) {
            if (!devs[i].touch) {
                if (ev.type == EV_KEY && ev.code == KEY_POWER && ev.value == 1) quit_now();
                continue;
            }
            if (ev.type == EV_ABS) {
                if (ev.code == ABS_MT_SLOT) cur_slot = ev.value >= 0 && ev.value < NSLOT ? ev.value : 0;
                else if (ev.code == ABS_MT_TRACKING_ID) slot[cur_slot].on = ev.value >= 0;
                else if (ev.code == ABS_MT_POSITION_X || ev.code == ABS_X) slot[cur_slot].x = ev.value;
                else if (ev.code == ABS_MT_POSITION_Y || ev.code == ABS_Y) slot[cur_slot].y = ev.value;
            } else if (ev.type == EV_KEY && ev.code == BTN_TOUCH) {
                if (ev.value) slot[cur_slot].on = 1;
                else for (int s = 0; s < NSLOT; s++) slot[s].on = 0; // "snow" panels: lift = everything up
            } else if (ev.type == EV_SYN && ev.code == SYN_REPORT) {
                int on[NSLOT];
                for (int s = 0; s < NSLOT; s++) {
                    on[s] = -1;
                    if (!slot[s].on) continue;
                    int x, y;
                    map_touch(&devs[i], slot[s].x, slot[s].y, &x, &y);
                    on[s] = btn_at(x, y);
                }
                apply_fingers(on, NSLOT);
            }
        }
    }
}

static void quit_now(void)
{
    for (int i = 0; i < ndevs; i++) { ioctl(devs[i].fd, EVIOCGRAB, 0); close(devs[i].fd); }
    ndevs = 0;
    if (fbfd >= 0) fbink_close(fbfd);
    fbfd = -1;
    _exit(0);
}

static void blit(int y, int h, int wfm, int flash, int dither)
{
    FBInkConfig k = cfg;
    k.wfm_mode = wfm;
    k.is_flashing = flash;
    k.dithering_mode = dither;
    fbink_print_raw_data(fbfd, canvas + (size_t)y * W * 3, W, h, (size_t)W * h * 3, 0, y, &k);
}

void DG_Init(void)
{
    fbfd = fbink_open();
    cfg.is_quiet = true;
    if (fbfd < 0 || fbink_init(fbfd, &cfg) < 0) { fprintf(stderr, "kt-doom: fbink init failed\n"); exit(3); }
    FBInkState st;
    fbink_get_state(&cfg, &st);
    color_panel = st.has_color_panel;
    fprintf(stderr, "kt-doom: screen %ux%u colour=%d\n", st.view_width, st.view_height, color_panel);
    const char *t = getenv("KT_TOUCH");
    if (t && strlen(t) == 3) { t_swap = t[0] == '1'; t_mirx = t[1] == '1'; t_miry = t[2] == '1'; }
    open_inputs();
    draw_pad();
    fill(0, 0, W, GAME_H, 0, 0, 0);
    blit(0, H, color_panel ? WFM_GCC16 : WFM_GC16, 1, HWD_PASSTHROUGH);
}

void DG_DrawFrame(void)
{
    poll_input();
    uint32_t now = DG_GetTicksMs();
    if (now - last_blit < FRAME_MS && !clean_req) return;
    last_blit = now;
    frames++;
    scale_game();
    if (clean_req) { // whole screen, flashing: clears all ghosts
        clean_req = 0;
        draw_pad();
        blit(0, H, color_panel ? WFM_GCC16 : WFM_GC16, 1, HWD_PASSTHROUGH);
    } else if (frames % CLEAN_EVERY == 0) {
        blit(0, GAME_H, color_panel ? WFM_GCC16 : WFM_GC16, 0, HWD_PASSTHROUGH);
    } else {
        blit(0, GAME_H, WFM_A2, 0, HWD_FLOYD_STEINBERG);
    }
}

int main(int argc, char **argv)
{
    if (argc > 1) {
        FILE *f = fopen(argv[1], "rb");
        static unsigned char ttf[4 << 20];
        if (f) { size_t n = fread(ttf, 1, sizeof ttf, f); fclose(f); have_font = n > 0 && stbtt_InitFont(&font, ttf, 0); }
    }
    for (int x = 0; x < W; x++) xmap[x] = x * DOOMGENERIC_RESX / W;
    doomgeneric_Create(argc - 1, argv + 1);
    for (;;) {
        doomgeneric_Tick();
        poll_input();
    }
}
#endif
