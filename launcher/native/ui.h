// Claude Apps native launcher: platform-independent UI (renders into an RGB canvas).
#pragma once
#include <stdint.h>

typedef struct {
    char name[48], label[64], desc[160], cat[32];
    int saved; // 1 = a game in progress is saved (<data>/<name>/game.lua): the tile says "Continue"
    char added[11]; // optional 5th field of apps.txt: the day the app was added, YYYY-MM-DD
    int isnew;      // 1 = added in the last NEW_DAYS days and not opened yet: the tile says "New"
} App;

typedef struct {
    int w, h;
    uint8_t *px; // w*h*3 RGB (CANVAS_BPP bytes per pixel)
} Canvas;

enum { HIT_NONE, HIT_EXIT, HIT_CAT, HIT_APP, HIT_PREV, HIT_NEXT, HIT_JUMP, HIT_INDEX, HIT_LETTER };

typedef struct {
    int x, y, w, h, kind, arg;
} Hit;

#define MAX_APPS 1024
#define CANVAS_BPP 3
#define MAX_CATS 16
#define MAX_HITS 64
#define MAX_RECENT 24

typedef struct {
    App apps[MAX_APPS];
    int napps;
    char cats[MAX_CATS][32]; // cats[0] = "All"
    int ncats;
    int cat, page;
    int view[MAX_APPS]; // indices into apps for the current category
    int recent[MAX_RECENT]; // most recently launched apps (indices into apps), newest first
    int nrecent;
    int nview;
    int index_mode; // 1 = showing the A-Z jump grid instead of tiles
    Hit hits[MAX_HITS];
    int nhits;
} UI;

// Fonts are TTF/OTF files (regular, bold). Returns 0 on success.
int ui_fonts(const char *regular, const char *bold);
// Load "name|Label|desc|Category" lines; skip names for which keep(name) returns 0.
int ui_load(UI *ui, const char *apps_txt, int (*keep)(const char *name));
void ui_set_cat(UI *ui, int cat);
// Recently launched app names (newest first); adds a "Recent" tab after "All" when non-empty.
void ui_set_recent(UI *ui, char names[][48], int n);
// Mark apps that have <datadir>/<name>/game.lua (a saved game in progress).
void ui_mark_saved(UI *ui, const char *datadir);
int ui_find_cat(const UI *ui, const char *name); // index of a category tab, or -1
// Mark apps added in the last NEW_DAYS days (today = "YYYY-MM-DD") that opened(name) says were never
// opened; adds a "New" tab after "All" when there are any.
#define NEW_DAYS 30
void ui_mark_new(UI *ui, const char *today, int (*opened)(const char *name));
int ui_pages(const UI *ui);
void ui_render(UI *ui, Canvas *c);
const Hit *ui_hit(const UI *ui, int x, int y);
// Draw the pressed state of a hit target (inverted), for tap feedback.
void ui_press(const UI *ui, Canvas *c, const Hit *h);
// Apply a tap on hit target h (may be NULL). On UI_LAUNCH, h->arg indexes ui->apps.
enum { UI_IGNORED, UI_REDRAW, UI_EXIT, UI_LAUNCH };
int ui_apply(UI *ui, const Hit *h);
