#include "SkyLightBridge.h"
#include <CoreFoundation/CoreFoundation.h>
#include <string.h>

// --- Private SkyLight / CoreGraphicsServices prototypes ---
// Weakly imported (and SkyLight weakly linked, Package.swift): a symbol a macOS update removes
// becomes NULL instead of dyld refusing to start RetroMac at all. Every entry point below
// checks the symbols it needs and does nothing without them; skb_available() tells the Swift
// side whether borders and title bars can run.
#define SKB_WEAK __attribute__((weak_import))
#define HAVE(f) ((void *)(f) != NULL)
SKB_WEAK extern int SLSMainConnectionID(void);
SKB_WEAK extern CGError CGSNewRegionWithRect(CGRect *rect, CFTypeRef *outRegion);
SKB_WEAK extern CGError CGSNewRegionWithRectList(const CGRect *rects, int count, CFTypeRef *outRegion);

SKB_WEAK extern CGError SLSNewWindow(int cid, int type, float x, float y, CFTypeRef region, uint32_t *wid);
SKB_WEAK extern CGError SLSReleaseWindow(int cid, uint32_t wid);
SKB_WEAK extern CGContextRef SLWindowContextCreate(int cid, uint32_t wid, CFDictionaryRef options);
SKB_WEAK extern CGError SLSSetWindowShape(int cid, uint32_t wid, float x, float y, CFTypeRef shape);
SKB_WEAK extern CGError SLSSetWindowResolution(int cid, uint32_t wid, double res);
SKB_WEAK extern CGError SLSSetWindowOpacity(int cid, uint32_t wid, bool isOpaque);
SKB_WEAK extern CGError SLSSetWindowTags(int cid, uint32_t wid, uint64_t *tags, int tag_size);
SKB_WEAK extern CGError SLSClearWindowTags(int cid, uint32_t wid, uint64_t *tags, int tag_size);
SKB_WEAK extern CGError SLSFlushWindowContentRegion(int cid, uint32_t wid, void *dirty);

SKB_WEAK extern CFTypeRef SLSTransactionCreate(int cid);
SKB_WEAK extern CGError SLSTransactionCommit(CFTypeRef transaction, int synchronous);
SKB_WEAK extern CGError SLSTransactionMoveWindowWithGroup(CFTypeRef transaction, uint32_t wid, CGPoint origin);
SKB_WEAK extern CGError SLSTransactionSetWindowLevel(CFTypeRef transaction, uint32_t wid, int level);
SKB_WEAK extern CGError SLSTransactionSetWindowSubLevel(CFTypeRef transaction, uint32_t wid, int level);
SKB_WEAK extern CGError SLSTransactionOrderWindow(CFTypeRef transaction, uint32_t wid, int order, uint32_t rel_wid);

SKB_WEAK extern CGError SLSWindowThaw(int cid, uint32_t wid);
SKB_WEAK extern CGError SLSWindowSetShadowProperties(uint32_t wid, CFDictionaryRef properties);
SKB_WEAK extern CFArrayRef SLSCopySpacesForWindows(int cid, int selector, CFArrayRef window_list);
SKB_WEAK extern CGError SLSMoveWindowsToManagedSpace(int cid, CFArrayRef window_list, uint64_t sid);
SKB_WEAK extern CFArrayRef SLSCopyWindowsWithOptionsAndTags(int cid, uint32_t owner, CFArrayRef spaces,
                                                   uint32_t options, uint64_t *set_tags, uint64_t *clear_tags);
SKB_WEAK extern CFTypeRef SLSWindowQueryWindows(int cid, CFArrayRef windows, int count);
SKB_WEAK extern CFTypeRef SLSWindowQueryResultCopyWindows(CFTypeRef query);
SKB_WEAK extern int  SLSWindowIteratorGetCount(CFTypeRef iterator);
SKB_WEAK extern bool SLSWindowIteratorAdvance(CFTypeRef iterator);
SKB_WEAK extern uint32_t SLSWindowIteratorGetWindowID(CFTypeRef iterator);
SKB_WEAK extern uint64_t SLSWindowIteratorGetTags(CFTypeRef iterator);
SKB_WEAK extern uint64_t SLSWindowIteratorGetAttributes(CFTypeRef iterator);
SKB_WEAK extern uint32_t SLSWindowIteratorGetParentID(CFTypeRef iterator);
SKB_WEAK extern int  SLSWindowIteratorGetLevel(CFTypeRef iterator);

// What the window functions (borders, title-bar riders) need.
static bool windows_ok(void) {
    static int ok = -1;
    if (ok < 0) {
        ok = HAVE(SLSMainConnectionID) && HAVE(CGSNewRegionWithRect) && HAVE(CGSNewRegionWithRectList)
          && HAVE(SLSNewWindow) && HAVE(SLSReleaseWindow) && HAVE(SLWindowContextCreate) && HAVE(SLSSetWindowShape)
          && HAVE(SLSSetWindowResolution) && HAVE(SLSSetWindowOpacity) && HAVE(SLSSetWindowTags)
          && HAVE(SLSClearWindowTags) && HAVE(SLSFlushWindowContentRegion) && HAVE(SLSTransactionCreate)
          && HAVE(SLSTransactionCommit) && HAVE(SLSTransactionMoveWindowWithGroup) && HAVE(SLSTransactionSetWindowLevel)
          && HAVE(SLSTransactionSetWindowSubLevel) && HAVE(SLSTransactionOrderWindow) && HAVE(SLSWindowThaw)
          && HAVE(SLSWindowSetShadowProperties) && HAVE(SLSCopySpacesForWindows) && HAVE(SLSMoveWindowsToManagedSpace)
          && HAVE(SLSWindowQueryWindows) && HAVE(SLSWindowQueryResultCopyWindows) && HAVE(SLSWindowIteratorAdvance)
          && HAVE(SLSWindowIteratorGetWindowID) && HAVE(SLSWindowIteratorGetTags) && HAVE(SLSWindowIteratorGetAttributes)
          && HAVE(SLSWindowIteratorGetParentID) && HAVE(SLSWindowIteratorGetLevel);
    }
    return ok;
}

bool skb_available(void) { return windows_ok(); }

// Window tag bits (yabai/JankyBorders naming).
#define WINDOW_TAG_DOCUMENT      (1ULL << 0)
#define WINDOW_TAG_FLOATING      (1ULL << 1)
#define WINDOW_TAG_ATTACHED      (1ULL << 7)
#define WINDOW_TAG_IGNORES_CYCLE (1ULL << 18)
#define WINDOW_TAG_MODAL         (1ULL << 31)

// A window is border-worthy if it is a real, top-level document (or a modal floating panel):
// no parent, standard attributes, not attached/ignored, and document- or modal-floating-tagged.
// This is what excludes menus, tooltips, sheets and sub-windows.
static bool window_suitable(CFTypeRef it) {
    uint64_t tags       = SLSWindowIteratorGetTags(it);
    uint64_t attributes = SLSWindowIteratorGetAttributes(it);
    uint32_t parent     = SLSWindowIteratorGetParentID(it);
    return (parent == 0)
        && ((attributes & 0x2) || (tags & 0x0400000000000000ULL))
        && !(tags & WINDOW_TAG_ATTACHED)
        && !(tags & WINDOW_TAG_IGNORES_CYCLE)
        && ((tags & WINDOW_TAG_DOCUMENT)
            || ((tags & WINDOW_TAG_FLOATING) && (tags & WINDOW_TAG_MODAL)));
}

int skb_filter_windows(const uint32_t *candidates, int n,
                       uint32_t *out_wid, int *out_level, int cap) {
    if (!windows_ok()) return 0;
    if (n <= 0) return 0;
    int cid = SLSMainConnectionID();
    CFMutableArrayRef arr = CFArrayCreateMutable(NULL, n, &kCFTypeArrayCallBacks);
    for (int i = 0; i < n; i++) {
        CFNumberRef num = CFNumberCreate(NULL, kCFNumberSInt32Type, &candidates[i]);
        CFArrayAppendValue(arr, num);
        CFRelease(num);
    }
    int out = 0;
    CFTypeRef query = SLSWindowQueryWindows(cid, arr, 0);
    if (query) {
        CFTypeRef it = SLSWindowQueryResultCopyWindows(query);
        if (it) {
            while (out < cap && SLSWindowIteratorAdvance(it)) {
                if (window_suitable(it)) {
                    out_wid[out]   = SLSWindowIteratorGetWindowID(it);
                    out_level[out] = SLSWindowIteratorGetLevel(it);
                    out++;
                }
            }
            CFRelease(it);
        }
        CFRelease(query);
    }
    CFRelease(arr);
    return out;
}

CGContextRef skb_create(float w, float h, bool hidpi, uint32_t *out_wid) {
    if (!windows_ok()) { *out_wid = 0; return NULL; }
    int cid = SLSMainConnectionID();
    CGRect frame = CGRectMake(0, 0, w, h);
    CFTypeRef region = NULL;
    CGSNewRegionWithRect(&frame, &region);
    if (!region) { *out_wid = 0; return NULL; }

    uint64_t set_tags = (1ULL << 1) | (1ULL << 9);   // floating + no-shadow (JankyBorders' set)
    uint64_t clear_tags = 0;
    uint32_t wid = 0;
    SLSNewWindow(cid, 2 /* kCGBackingStoreBuffered */, -9999, -9999, region, &wid);
    CFRelease(region);
    if (wid == 0) { *out_wid = 0; return NULL; }

    SLSSetWindowResolution(cid, wid, hidpi ? 2.0 : 1.0);
    SLSSetWindowTags(cid, wid, &set_tags, 64);
    SLSClearWindowTags(cid, wid, &clear_tags, 64);
    SLSSetWindowOpacity(cid, wid, false);

    // Kill the window shadow — otherwise the ring casts a shadow inward over the target window.
    CFIndex density = 0;
    CFNumberRef density_cf = CFNumberCreate(NULL, kCFNumberCFIndexType, &density);
    const void *keys[1] = { CFSTR("com.apple.WindowShadowDensity") };
    const void *vals[1] = { density_cf };
    CFDictionaryRef shadow = CFDictionaryCreate(NULL, keys, vals, 1,
                                                &kCFTypeDictionaryKeyCallBacks, &kCFTypeDictionaryValueCallBacks);
    SLSWindowSetShadowProperties(wid, shadow);
    CFRelease(density_cf);
    CFRelease(shadow);

    CGContextRef ctx = SLWindowContextCreate(cid, wid, NULL);
    if (ctx) CGContextSetInterpolationQuality(ctx, kCGInterpolationNone);
    *out_wid = wid;
    return ctx;   // retained (create rule); released by ARC on the Swift side
}

/// Like skb_set_frame, but the window only covers a ring `edge` wide (and a `corner` square in
/// each corner, for rounded frames): the inside of the frame is not ours. A full rectangle, even
/// transparent, sat over the whole framed window, and drag-and-drop took it as the drop target —
/// files dropped into a framed Finder window went nowhere (reported on 3.0.3).
void skb_set_ring(uint32_t wid, float x, float y, float w, float h, float edge, float corner) {
    if (!windows_ok()) return;
    if (wid == 0) return;
    int cid = SLSMainConnectionID();
    if (edge * 2 >= w || edge * 2 >= h) { skb_set_frame(wid, x, y, w, h); return; }
    float c = corner < edge ? edge : corner;
    if (c * 2 > w) c = w / 2;
    if (c * 2 > h) c = h / 2;
    CGRect rects[8] = {
        CGRectMake(0, 0, w, edge),              // top
        CGRectMake(0, h - edge, w, edge),       // bottom
        CGRectMake(0, 0, edge, h),              // left
        CGRectMake(w - edge, 0, edge, h),       // right
        CGRectMake(0, 0, c, c),                 // the four corners
        CGRectMake(w - c, 0, c, c),
        CGRectMake(0, h - c, c, c),
        CGRectMake(w - c, h - c, c, c),
    };
    CFTypeRef region = NULL;
    CGSNewRegionWithRectList(rects, 8, &region);
    if (!region) { skb_set_frame(wid, x, y, w, h); return; }
    SLSSetWindowShape(cid, wid, x, y, region);
    CFRelease(region);
}

void skb_set_frame(uint32_t wid, float x, float y, float w, float h) {
    if (!windows_ok()) return;
    if (wid == 0) return;
    int cid = SLSMainConnectionID();
    CGRect frame = CGRectMake(0, 0, w, h);
    CFTypeRef region = NULL;
    CGSNewRegionWithRect(&frame, &region);
    if (!region) return;
    SLSSetWindowShape(cid, wid, x, y, region);
    CFRelease(region);
}

void skb_move(uint32_t wid, float x, float y) {
    if (!windows_ok()) return;
    if (wid == 0) return;
    int cid = SLSMainConnectionID();
    CFTypeRef t = SLSTransactionCreate(cid);
    if (!t) return;
    SLSTransactionMoveWindowWithGroup(t, wid, CGPointMake(x, y));
    SLSTransactionCommit(t, 0);
    CFRelease(t);
}

void skb_move_many(const uint32_t *wids, const CGPoint *pts, int n) {
    if (!windows_ok()) return;
    if (n <= 0) return;
    CFTypeRef t = SLSTransactionCreate(SLSMainConnectionID());
    if (!t) return;
    for (int i = 0; i < n; i++) if (wids[i]) SLSTransactionMoveWindowWithGroup(t, wids[i], pts[i]);
    SLSTransactionCommit(t, 0);
    CFRelease(t);
}

uint64_t skb_send_to_space(uint32_t wid, uint32_t target) {
    if (!windows_ok()) return 0;
    if (wid == 0 || target == 0) return 0;
    int cid = SLSMainConnectionID();
    uint64_t sid = 0;
    CFNumberRef tn = CFNumberCreate(NULL, kCFNumberSInt32Type, &target);
    const void *tvals[1] = { tn };
    CFArrayRef tlist = CFArrayCreate(NULL, tvals, 1, &kCFTypeArrayCallBacks);
    CFArrayRef spaces = SLSCopySpacesForWindows(cid, 0x7, tlist);
    if (spaces) {
        if (CFArrayGetCount(spaces) > 0) {
            CFNumberRef sn = (CFNumberRef)CFArrayGetValueAtIndex(spaces, 0);
            CFNumberGetValue(sn, CFNumberGetType(sn), &sid);
        }
        CFRelease(spaces);
    }
    CFRelease(tlist);
    CFRelease(tn);
    if (sid == 0) return 0;
    CFNumberRef bn = CFNumberCreate(NULL, kCFNumberSInt32Type, &wid);
    const void *bvals[1] = { bn };
    CFArrayRef blist = CFArrayCreate(NULL, bvals, 1, &kCFTypeArrayCallBacks);
    // Return the space id ONLY if the move actually landed the window on it. Otherwise report
    // failure (0) so the caller keeps retrying — else a border can stay on no visible space
    // (the "frame briefly there, then gone" symptom).
    CGError moveErr = SLSMoveWindowsToManagedSpace(cid, blist, sid);
    CFRelease(blist);
    CFRelease(bn);
    return (moveErr == kCGErrorSuccess) ? sid : 0;
}

// Take any window of ours off the screen, from any thread. The boot-screen watchdog uses this
// when the main thread has stopped answering with a full-screen cover up: AppKit's orderOut
// needs the main thread, this does not.
SKB_WEAK extern CGError SLSOrderWindow(int cid, uint32_t wid, int mode, uint32_t relative);
void skb_order_out(uint32_t wid) {
    if (!HAVE(SLSOrderWindow) || !HAVE(SLSMainConnectionID)) return;
    if (wid == 0) return;
    SLSOrderWindow(SLSMainConnectionID(), wid, 0 /* out */, 0);
}

void skb_order(uint32_t wid, int level, uint32_t target) {
    if (!windows_ok()) return;
    if (wid == 0) return;
    int cid = SLSMainConnectionID();
    CFTypeRef t = SLSTransactionCreate(cid);
    if (!t) return;
    SLSTransactionSetWindowLevel(t, wid, level);
    SLSTransactionSetWindowSubLevel(t, wid, 0);
    SLSTransactionOrderWindow(t, wid, 1 /* above */, target);
    SLSTransactionCommit(t, 0);
    CFRelease(t);
}

void skb_flush(uint32_t wid, CGContextRef ctx) {
    if (!windows_ok()) return;
    if (ctx) CGContextFlush(ctx);
    if (wid) {
        int cid = SLSMainConnectionID();
        SLSFlushWindowContentRegion(cid, wid, NULL);
        SLSWindowThaw(cid, wid);
    }
}

void skb_destroy(uint32_t wid) {
    if (!windows_ok()) return;
    if (!wid) return;
    int cid = SLSMainConnectionID();
    // Order the window OUT with a SYNCHRONOUS commit first, so it vanishes from the screen this
    // frame (a bare SLSReleaseWindow can leave the border visible for a beat — e.g. trailing over
    // a minimize animation). Then release it.
    CFTypeRef t = SLSTransactionCreate(cid);
    if (t) {
        SLSTransactionOrderWindow(t, wid, 0 /* out */, 0);
        SLSTransactionCommit(t, 1 /* synchronous */);
        CFRelease(t);
    }
    SLSReleaseWindow(cid, wid);
}

// Spaces: the current Space of a display and its type (0 user desktop, 4 full-screen app).
SKB_WEAK extern uint64_t SLSManagedDisplayGetCurrentSpace(int cid, CFStringRef display_uuid);
SKB_WEAK extern int SLSSpaceGetType(int cid, uint64_t sid);

bool skb_display_shows_fullscreen_space(CFStringRef display_uuid) {
    if (!HAVE(SLSMainConnectionID) || !HAVE(SLSManagedDisplayGetCurrentSpace) || !HAVE(SLSSpaceGetType)) return false;
    if (!display_uuid) return false;
    int cid = SLSMainConnectionID();
    uint64_t sid = SLSManagedDisplayGetCurrentSpace(cid, display_uuid);
    return sid != 0 && SLSSpaceGetType(cid, sid) == 4;
}

// Every display's Spaces as the Dock keeps them: one dictionary per display ("Display Identifier"
// is the display's uuid, or "Main" while all displays share one set of Spaces), with its
// "Current Space" and all "Spaces", each carrying the "uuid" that survives a restart.
SKB_WEAK extern CFArrayRef SLSCopyManagedDisplaySpaces(int cid);

SKB_WEAK extern CFStringRef SLSCopyActiveMenuBarDisplayIdentifier(int cid);

CFStringRef skb_copy_active_menu_bar_display(void) {
    if (!HAVE(SLSMainConnectionID) || !HAVE(SLSCopyActiveMenuBarDisplayIdentifier)) return NULL;
    return SLSCopyActiveMenuBarDisplayIdentifier(SLSMainConnectionID());
}

CFStringRef skb_copy_current_space_uuid(CFStringRef display_uuid) {
    if (!HAVE(SLSMainConnectionID) || !HAVE(SLSCopyManagedDisplaySpaces)) return NULL;
    if (!display_uuid) return NULL;
    CFArrayRef displays = SLSCopyManagedDisplaySpaces(SLSMainConnectionID());
    if (!displays) return NULL;
    CFStringRef result = NULL;
    CFIndex n = CFArrayGetCount(displays);
    for (CFIndex i = 0; i < n && !result; i++) {
        CFDictionaryRef d = CFArrayGetValueAtIndex(displays, i);
        if (CFGetTypeID(d) != CFDictionaryGetTypeID()) continue;
        CFStringRef ident = CFDictionaryGetValue(d, CFSTR("Display Identifier"));
        // One entry means the displays share their Spaces ("Main"); otherwise match the display.
        bool match = n == 1 || (ident && CFGetTypeID(ident) == CFStringGetTypeID()
                                && CFStringCompare(ident, display_uuid, kCFCompareCaseInsensitive) == kCFCompareEqualTo);
        if (!match) continue;
        CFDictionaryRef cur = CFDictionaryGetValue(d, CFSTR("Current Space"));
        if (!cur || CFGetTypeID(cur) != CFDictionaryGetTypeID()) continue;
        CFStringRef uuid = CFDictionaryGetValue(cur, CFSTR("uuid"));
        if (uuid && CFGetTypeID(uuid) == CFStringGetTypeID()) result = CFStringCreateCopy(NULL, uuid);
    }
    CFRelease(displays);
    return result;
}

CFArrayRef skb_copy_space_uuids(void) {
    if (!HAVE(SLSMainConnectionID) || !HAVE(SLSCopyManagedDisplaySpaces)) return NULL;
    CFArrayRef displays = SLSCopyManagedDisplaySpaces(SLSMainConnectionID());
    if (!displays) return NULL;
    CFMutableArrayRef out = CFArrayCreateMutable(NULL, 0, &kCFTypeArrayCallBacks);
    for (CFIndex i = 0; i < CFArrayGetCount(displays); i++) {
        CFDictionaryRef d = CFArrayGetValueAtIndex(displays, i);
        if (CFGetTypeID(d) != CFDictionaryGetTypeID()) continue;
        CFArrayRef spaces = CFDictionaryGetValue(d, CFSTR("Spaces"));
        if (!spaces || CFGetTypeID(spaces) != CFArrayGetTypeID()) continue;
        for (CFIndex j = 0; j < CFArrayGetCount(spaces); j++) {
            CFDictionaryRef s = CFArrayGetValueAtIndex(spaces, j);
            if (CFGetTypeID(s) != CFDictionaryGetTypeID()) continue;
            CFStringRef uuid = CFDictionaryGetValue(s, CFSTR("uuid"));
            if (uuid && CFGetTypeID(uuid) == CFStringGetTypeID()) CFArrayAppendValue(out, uuid);
        }
    }
    CFRelease(displays);
    return out;
}

uint64_t skb_space_id_for_uuid(CFStringRef uuid) {
    if (!HAVE(SLSMainConnectionID) || !HAVE(SLSCopyManagedDisplaySpaces)) return 0;
    if (!uuid) return 0;
    CFArrayRef displays = SLSCopyManagedDisplaySpaces(SLSMainConnectionID());
    if (!displays) return 0;
    uint64_t sid = 0;
    for (CFIndex i = 0; i < CFArrayGetCount(displays) && !sid; i++) {
        CFDictionaryRef d = CFArrayGetValueAtIndex(displays, i);
        if (CFGetTypeID(d) != CFDictionaryGetTypeID()) continue;
        CFArrayRef spaces = CFDictionaryGetValue(d, CFSTR("Spaces"));
        if (!spaces || CFGetTypeID(spaces) != CFArrayGetTypeID()) continue;
        for (CFIndex j = 0; j < CFArrayGetCount(spaces); j++) {
            CFDictionaryRef s = CFArrayGetValueAtIndex(spaces, j);
            if (CFGetTypeID(s) != CFDictionaryGetTypeID()) continue;
            CFStringRef u = CFDictionaryGetValue(s, CFSTR("uuid"));
            CFNumberRef n = CFDictionaryGetValue(s, CFSTR("ManagedSpaceID"));
            if (u && n && CFGetTypeID(u) == CFStringGetTypeID() && CFEqual(u, uuid)) {
                CFNumberGetValue(n, kCFNumberSInt64Type, &sid);
                break;
            }
        }
    }
    CFRelease(displays);
    return sid;
}

bool skb_move_window_to_space(uint32_t wid, uint64_t sid) {
    if (!HAVE(SLSMainConnectionID) || !HAVE(SLSMoveWindowsToManagedSpace)) return false;
    if (!wid || !sid) return false;
    CFNumberRef n = CFNumberCreate(NULL, kCFNumberSInt32Type, &wid);
    const void *vals[1] = { n };
    CFArrayRef list = CFArrayCreate(NULL, vals, 1, &kCFTypeArrayCallBacks);
    CGError err = SLSMoveWindowsToManagedSpace(SLSMainConnectionID(), list, sid);
    CFRelease(list);
    CFRelease(n);
    return err == kCGErrorSuccess;
}

// MARK: - Focus another app's window

#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wdeprecated-declarations"
#include <ApplicationServices/ApplicationServices.h>

SKB_WEAK extern CGError _SLPSSetFrontProcessWithOptions(ProcessSerialNumber *psn, uint32_t wid, uint32_t mode);
SKB_WEAK extern CGError SLPSPostEventRecordTo(ProcessSerialNumber *psn, uint8_t *bytes);

// The front-process call alone activates the app but leaves its key window as it was; these two
// event records (as the window server sends them on a click) make this window key.
// After AltTab's makeKeyWindow (github.com/lwouis/alt-tab-macos, GPL-3.0).
static void make_key_window(ProcessSerialNumber *psn, uint32_t wid) {
    uint8_t bytes[0xf8] = {0};
    bytes[0x04] = 0xf8;
    bytes[0x3a] = 0x10;
    memcpy(bytes + 0x3c, &wid, sizeof(uint32_t));
    memset(bytes + 0x20, 0xff, 0x10);
    bytes[0x08] = 0x01;
    SLPSPostEventRecordTo(psn, bytes);
    bytes[0x08] = 0x02;
    SLPSPostEventRecordTo(psn, bytes);
}

bool skb_focus_window(pid_t pid, uint32_t wid) {
    if (!HAVE(_SLPSSetFrontProcessWithOptions) || !HAVE(SLPSPostEventRecordTo)) return false;
    ProcessSerialNumber psn = {0, 0};
    if (GetProcessForPID(pid, &psn) != noErr) return false;
    _SLPSSetFrontProcessWithOptions(&psn, wid, 0x200 /* kCPSUserGenerated */);
    make_key_window(&psn, wid);
    return true;
}
#pragma clang diagnostic pop
