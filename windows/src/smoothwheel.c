// SmoothWheel for Windows — smooth scrolling and mouse gestures for Windows 10/11.
// Author: chillboizz
// A low-level mouse hook swallows wheel notches and replays them as a stream of small
// wheel deltas with ease-out, mirroring the macOS SmoothWheel app.

#define UNICODE
#define _UNICODE
#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include <shellapi.h>
#include <commctrl.h>
#include <dwmapi.h>
#include <math.h>
#include <stdio.h>
#include <wchar.h>

#define APP_NAME L"SmoothWheel"
#ifndef APP_VERSION
#define APP_VERSION L"1.1.0" // windows/build.sh passes the real version in
#endif
#define REG_KEY L"Software\\chillboizz\\SmoothWheel"
#define RUN_KEY L"Software\\Microsoft\\Windows\\CurrentVersion\\Run"
#define IDI_APP 1

/// Tag written into input we inject, so our own hook lets it through.
#define SW_MAGIC ((ULONG_PTR)0x5357484C) // "SWHL"

#define STREAK_WINDOW 0.09        // notches closer than this (s) count as a fast streak
#define ACCELERATION 0.35         // extra multiplier per notch in a fast streak
#define MAX_MULTIPLIER 6.0        // acceleration cap
#define GESTURE_COOLDOWN_MS 450   // one Ctrl + wheel flick fires one shortcut

enum {
    WM_APP_TRAY = WM_APP + 1,
    WM_APP_GESTURE, // wParam = Gesture
    WM_APP_KEY,     // wParam = virtual key to tap
    WM_APP_LOCK,
};

enum { // tray menu commands
    ID_ENABLED = 100, ID_REVERSE, ID_SETTINGS, ID_CTRL_DESKTOPS, ID_CTRL_SIDE, ID_CTRL_REVERSE,
    ID_SIDE_BUTTONS, ID_MIDDLE_LOCK, ID_LANG_VI, ID_LANG_EN, ID_AUTOSTART, ID_ABOUT, ID_QUIT,
};

enum { // settings window controls
    IDC_SLIDER = 200, // + slider index
    IDC_LABEL = 300,  // + slider index
    IDC_GROUP_V = 400, IDC_GROUP_H, IDC_RESET,
};

typedef enum { G_LEFT, G_RIGHT, G_UP, G_DOWN } Gesture;

// MARK: - Settings (HKCU\Software\chillboizz\SmoothWheel)

typedef struct {
    DWORD enabled, reverse;
    DWORD speed[2];  // percent of a normal notch; 0 = vertical, 1 = horizontal
    DWORD smooth[2]; // ease-out time constant in ms (bigger = longer glide)
    DWORD ctrlDesktops, ctrlSideButtons, ctrlReverse;
    DWORD sideButtons, middleLock;
    DWORD vietnamese;
} Settings;

static Settings S;

#define DEFAULT_SPEED 100
#define DEFAULT_SMOOTH 70
#define FOLLOW_SYSTEM 2 // "Vietnamese" default: follow the Windows display language

static const struct { const wchar_t *name; DWORD *value; DWORD def; } SETTINGS[] = {
    { L"Enabled", &S.enabled, 1 },
    { L"Reverse", &S.reverse, 0 },               // reverse wheel direction
    { L"SpeedV", &S.speed[0], DEFAULT_SPEED },
    { L"SpeedH", &S.speed[1], DEFAULT_SPEED },   // tilt wheel / Shift + wheel
    { L"SmoothV", &S.smooth[0], DEFAULT_SMOOTH },
    { L"SmoothH", &S.smooth[1], DEFAULT_SMOOTH },
    { L"CtrlDesktops", &S.ctrlDesktops, 1 },     // Ctrl + horizontal wheel = switch virtual desktop
    // Renamed from L"CtrlVertical" (the old Ctrl + vertical wheel gesture) so an upgrading
    // user who had switched that one off does not inherit it switched off here.
    { L"CtrlSideButtons", &S.ctrlSideButtons, 1 }, // Ctrl + mouse side buttons = Task View / show desktop
    { L"CtrlReverse", &S.ctrlReverse, 0 },       // flip the Ctrl + desktop / wheel gestures
    { L"SideButtons", &S.sideButtons, 1 },       // side buttons -> Back keys in apps listed below
    { L"MiddleLock", &S.middleLock, 1 },         // double middle click locks the screen
    { L"Vietnamese", &S.vietnamese, FOLLOW_SYSTEM },
};

/// Apps that ignore the mouse side buttons, with the keys they use for Back / Forward
/// (0 = leave that button alone). Browsers and Explorer handle the buttons natively.
static const struct { const wchar_t *exe; WORD back, forward; } SIDE_BUTTON_APPS[] = {
    { L"Telegram.exe", VK_ESCAPE, 0 },
};

static DWORD reg_get(const wchar_t *name, DWORD def) {
    DWORD v, size = sizeof v;
    return RegGetValueW(HKEY_CURRENT_USER, REG_KEY, name, RRF_RT_REG_DWORD, NULL, &v, &size) == ERROR_SUCCESS ? v : def;
}

static void reg_set(const wchar_t *name, DWORD v) {
    HKEY k;
    if (RegCreateKeyExW(HKEY_CURRENT_USER, REG_KEY, 0, NULL, 0, KEY_SET_VALUE, NULL, &k, NULL) != ERROR_SUCCESS) return;
    RegSetValueExW(k, name, 0, REG_DWORD, (const BYTE *)&v, sizeof v);
    RegCloseKey(k);
}

static DWORD clamp(DWORD v, DWORD lo, DWORD hi) { return v < lo ? lo : v > hi ? hi : v; }

static void load_settings(void) {
    for (size_t i = 0; i < ARRAYSIZE(SETTINGS); i++) *SETTINGS[i].value = reg_get(SETTINGS[i].name, SETTINGS[i].def);
    if (S.vietnamese == FOLLOW_SYSTEM) S.vietnamese = PRIMARYLANGID(GetUserDefaultUILanguage()) == LANG_VIETNAMESE;
    for (int axis = 0; axis < 2; axis++) {
        S.speed[axis] = clamp(S.speed[axis], 25, 500);
        S.smooth[axis] = clamp(S.smooth[axis], 10, 350);
    }
}

static void save_setting(DWORD *value) {
    for (size_t i = 0; i < ARRAYSIZE(SETTINGS); i++)
        if (SETTINGS[i].value == value) reg_set(SETTINGS[i].name, *value);
}

static void toggle(DWORD *value) { *value = !*value; save_setting(value); }

/// Picks the Vietnamese or English text for the current UI language.
#define TR(vi, en) (S.vietnamese ? (vi) : (en))

// MARK: - Input helpers

static BOOL key_down(int vk) { return (GetAsyncKeyState(vk) & 0x8000) != 0; }

static BOOL win_down(void) { return key_down(VK_LWIN) || key_down(VK_RWIN); }

static BOOL any_modifier(void) {
    return key_down(VK_SHIFT) || key_down(VK_CONTROL) || key_down(VK_MENU) || win_down();
}

static INPUT key_input(WORD vk, BOOL up) {
    BOOL extended = vk == VK_LEFT || vk == VK_RIGHT || vk == VK_UP || vk == VK_DOWN ||
                    vk == VK_LWIN || vk == VK_RCONTROL;
    INPUT in = { .type = INPUT_KEYBOARD };
    in.ki.wVk = vk;
    in.ki.dwFlags = (up ? KEYEVENTF_KEYUP : 0) | (extended ? KEYEVENTF_EXTENDEDKEY : 0);
    in.ki.dwExtraInfo = SW_MAGIC;
    return in;
}

static void tap_key(WORD vk) {
    INPUT in[2] = { key_input(vk, FALSE), key_input(vk, TRUE) };
    SendInput(2, in, sizeof(INPUT));
}

static INPUT wheel_input(DWORD flag, int delta) {
    INPUT in = { .type = INPUT_MOUSE };
    in.mi.dwFlags = flag;
    in.mi.mouseData = (DWORD)delta;
    in.mi.dwExtraInfo = SW_MAGIC;
    return in;
}

/// Ctrl + wheel shortcuts. Runs on the UI thread (posted from the hook).
static void run_gesture(Gesture g) {
    INPUT in[10];
    UINT n = 0;
    if (g == G_LEFT || g == G_RIGHT) {
        // Win+Ctrl+Left/Right switches virtual desktop. The gesture runs here on the UI thread,
        // one message later than the wheel tick, so the user may already have let Ctrl go — and
        // a bare Win+Left would snap the window instead. Hold Ctrl ourselves when it is not down.
        WORD arrow = g == G_LEFT ? VK_LEFT : VK_RIGHT;
        BOOL ctrl = key_down(VK_CONTROL);
        if (!ctrl) in[n++] = key_input(VK_LCONTROL, FALSE);
        in[n++] = key_input(VK_LWIN, FALSE);
        in[n++] = key_input(arrow, FALSE);
        in[n++] = key_input(arrow, TRUE);
        in[n++] = key_input(VK_LWIN, TRUE);
        if (!ctrl) in[n++] = key_input(VK_LCONTROL, TRUE);
    } else {
        // Win+Tab (Task View) / Win+D (show desktop). Ctrl is released around it,
        // because Win+Ctrl+D would create a new virtual desktop instead.
        WORD key = g == G_UP ? VK_TAB : 'D';
        BOOL lctrl = key_down(VK_LCONTROL), rctrl = key_down(VK_RCONTROL);
        if (lctrl) in[n++] = key_input(VK_LCONTROL, TRUE);
        if (rctrl) in[n++] = key_input(VK_RCONTROL, TRUE);
        in[n++] = key_input(VK_LWIN, FALSE);
        in[n++] = key_input(key, FALSE);
        in[n++] = key_input(key, TRUE);
        in[n++] = key_input(VK_LWIN, TRUE);
        if (lctrl) in[n++] = key_input(VK_LCONTROL, FALSE);
        if (rctrl) in[n++] = key_input(VK_RCONTROL, FALSE);
    }
    SendInput(n, in, sizeof(INPUT));
}

// MARK: - Scroll animation

typedef struct {
    double remaining; // wheel units (120 = one notch) still to be scrolled
    double carry;     // sub-unit remainder carried between frames
    double lastTick, lastDir;
    double streak;    // consecutive fast notches
} Axis;

static Axis axes[2]; // 0 = vertical (positive = up), 1 = horizontal (positive = right)
static CRITICAL_SECTION animLock;
static HANDLE animWake; // auto-reset: signalled when there is something to scroll
static double qpcFreq;

static double now_s(void) {
    LARGE_INTEGER t;
    QueryPerformanceCounter(&t);
    return (double)t.QuadPart / qpcFreq;
}

/// amount: signed notches, normally ±1.
static void add_tick(int axis, double amount) {
    double t = now_s();
    EnterCriticalSection(&animLock);
    Axis *a = &axes[axis];
    double dir = amount > 0 ? 1 : -1;
    if (dir != a->lastDir) {
        // Direction change: stop the current glide immediately so it feels responsive.
        a->remaining = a->carry = a->streak = 0;
    } else if (t - a->lastTick < STREAK_WINDOW) {
        a->streak += fabs(amount);
    } else {
        a->streak = 0;
    }
    a->lastTick = t;
    a->lastDir = dir;
    double mult = fmin(MAX_MULTIPLIER, 1 + ACCELERATION * a->streak);
    a->remaining += amount * WHEEL_DELTA * S.speed[axis] / 100.0 * mult;
    LeaveCriticalSection(&animLock);
    SetEvent(animWake);
}

/// Replays queued scrolling once per display frame until both axes have settled.
static DWORD WINAPI anim_thread(LPVOID unused) {
    (void)unused;
    for (;;) {
        WaitForSingleObject(animWake, INFINITE);
        double last = now_s();
        BOOL active = TRUE;
        while (active) {
            HRESULT hr = DwmFlush(); // wait for the next compositor frame
            double t = now_s();
            if (FAILED(hr) || t - last < 0.002) { Sleep(4); t = now_s(); }
            double dt = fmin(t - last, 0.05);
            last = t;

            int out[2] = { 0, 0 };
            active = FALSE;
            EnterCriticalSection(&animLock);
            for (int i = 0; i < 2; i++) {
                Axis *a = &axes[i];
                if (a->remaining == 0) continue;
                double k = 1 - exp(-dt / fmax(S.smooth[i] / 1000.0, 0.005));
                double step = a->remaining * k;
                a->remaining -= step;
                double total = step + a->carry;
                double whole = trunc(total);
                a->carry = total - whole;
                out[i] = (int)whole;
                if (fabs(a->remaining) < 1) a->remaining = a->carry = 0;
                else active = TRUE;
            }
            LeaveCriticalSection(&animLock);

            INPUT in[2];
            UINT n = 0;
            if (out[0]) in[n++] = wheel_input(MOUSEEVENTF_WHEEL, out[0]);
            if (out[1]) in[n++] = wheel_input(MOUSEEVENTF_HWHEEL, out[1]);
            if (n) SendInput(n, in, sizeof(INPUT));
        }
    }
}

// MARK: - Mouse hook

static HWND g_hwnd; // hidden tray window: receives work posted from the hook
static HHOOK g_hook;
static ULONGLONG lastGesture;
static DWORD lastMiddleClick; // hook time (ms) of the last plain middle click, 0 = none
static BOOL swallowMiddleUp;
static WORD swallowedX;       // XBUTTON1/XBUTTON2 bits whose down we swallowed

static void post_gesture(Gesture g) {
    ULONGLONG t = GetTickCount64();
    if (t - lastGesture < GESTURE_COOLDOWN_MS) return;
    lastGesture = t;
    PostMessageW(g_hwnd, WM_APP_GESTURE, g, 0);
}

/// Same, without the cooldown: a button click is one deliberate gesture already, unlike a wheel
/// flick that arrives as a burst of notches. It also leaves lastGesture alone — the cooldown
/// belongs to the wheel, and a button press must not mute the next flick.
static void post_gesture_now(Gesture g) {
    PostMessageW(g_hwnd, WM_APP_GESTURE, g, 0);
}

static BOOL on_wheel(BOOL horizontal, short delta) {
    // Precision touchpads and hi-res wheels send fractions of a notch; they are smooth already.
    if (delta == 0 || delta % WHEEL_DELTA != 0) return FALSE;
    double notches = (double)delta / WHEEL_DELTA; // vertical: + = up, horizontal: + = right

    BOOL ctrl = key_down(VK_CONTROL);
    if (ctrl && !key_down(VK_SHIFT) && !key_down(VK_MENU) && !win_down()) {
        // Task View / show desktop lives on Ctrl + the side buttons (see on_xbutton).
        BOOL positive = (notches > 0) != (S.ctrlReverse != 0);
        if (horizontal && S.ctrlDesktops) { post_gesture(positive ? G_RIGHT : G_LEFT); return TRUE; }
    }

    if (!S.enabled) return FALSE;
    // Ctrl/Alt/Win + wheel is usually zoom or an app shortcut: pass through untouched.
    if (ctrl || key_down(VK_MENU) || win_down()) return FALSE;
    if (S.reverse) notches = -notches;
    int axis = horizontal ? 1 : 0;
    if (!horizontal && key_down(VK_SHIFT)) { axis = 1; notches = -notches; } // Shift = horizontal
    add_tick(axis, notches);
    return TRUE; // swallow the original notch
}

/// Back/Forward key for a side button in the foreground app, or 0 to leave it alone.
static WORD side_button_key(WORD button) {
    HWND fg = GetForegroundWindow();
    DWORD pid = 0;
    if (!fg || !GetWindowThreadProcessId(fg, &pid)) return 0;
    HANDLE p = OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION, FALSE, pid);
    if (!p) return 0;
    wchar_t path[MAX_PATH];
    DWORD len = MAX_PATH;
    BOOL ok = QueryFullProcessImageNameW(p, 0, path, &len);
    CloseHandle(p);
    if (!ok) return 0;
    const wchar_t *exe = wcsrchr(path, L'\\');
    exe = exe ? exe + 1 : path;
    for (size_t i = 0; i < ARRAYSIZE(SIDE_BUTTON_APPS); i++)
        if (_wcsicmp(exe, SIDE_BUTTON_APPS[i].exe) == 0)
            return button == XBUTTON1 ? SIDE_BUTTON_APPS[i].back : SIDE_BUTTON_APPS[i].forward;
    return 0;
}

static BOOL on_xbutton(BOOL down, WORD button) {
    if (!down) {
        if (!(swallowedX & button)) return FALSE;
        swallowedX &= ~button;
        return TRUE;
    }
    // Ctrl + side button: XBUTTON1 = Task View, XBUTTON2 = show desktop.
    if (key_down(VK_CONTROL) && !key_down(VK_SHIFT) && !key_down(VK_MENU) && !win_down()) {
        if (!S.ctrlSideButtons) return FALSE;
        BOOL up = (button == XBUTTON1) != (S.ctrlReverse != 0);
        swallowedX |= button;
        post_gesture_now(up ? G_UP : G_DOWN);
        return TRUE;
    }
    if (!S.sideButtons || any_modifier()) return FALSE;
    WORD vk = side_button_key(button);
    if (!vk) return FALSE;
    swallowedX |= button;
    PostMessageW(g_hwnd, WM_APP_KEY, vk, 0);
    return TRUE;
}

/// A double middle click locks the screen. The first click reaches the app as usual;
/// only the second one, within the system double-click time, is swallowed.
static BOOL on_middle(BOOL down, DWORD time) {
    if (!down) {
        if (!swallowMiddleUp) return FALSE;
        swallowMiddleUp = FALSE;
        return TRUE;
    }
    if (!S.middleLock || any_modifier()) return FALSE;
    if (lastMiddleClick && time - lastMiddleClick <= GetDoubleClickTime()) {
        lastMiddleClick = 0; // a third click starts a new pair
        swallowMiddleUp = TRUE;
        PostMessageW(g_hwnd, WM_APP_LOCK, 0, 0);
        return TRUE;
    }
    lastMiddleClick = time ? time : 1;
    return FALSE;
}

static DWORD lastHookCall; // GetTickCount() of the last mouse_hook call (see check_hook)

static LRESULT CALLBACK mouse_hook(int code, WPARAM wp, LPARAM lp) {
    lastHookCall = GetTickCount();
    const MSLLHOOKSTRUCT *m = (const MSLLHOOKSTRUCT *)lp;
    // Leave our own input and other tools' injected input (e.g. touchpad drivers) alone.
    if (code == HC_ACTION && m->dwExtraInfo != SW_MAGIC && !(m->flags & LLMHF_INJECTED)) {
        BOOL swallow = FALSE;
        switch (wp) {
        case WM_MOUSEWHEEL: swallow = on_wheel(FALSE, (short)HIWORD(m->mouseData)); break;
        case WM_MOUSEHWHEEL: swallow = on_wheel(TRUE, (short)HIWORD(m->mouseData)); break;
        case WM_XBUTTONDOWN: swallow = on_xbutton(TRUE, HIWORD(m->mouseData)); break;
        case WM_XBUTTONUP: swallow = on_xbutton(FALSE, HIWORD(m->mouseData)); break;
        case WM_MBUTTONDOWN: swallow = on_middle(TRUE, m->time); break;
        case WM_MBUTTONUP: swallow = on_middle(FALSE, m->time); break;
        }
        if (swallow) return 1;
    }
    return CallNextHookEx(NULL, code, wp, lp);
}

// MARK: - Settings window (speed & smoothness sliders)

static HINSTANCE g_inst;
static HWND g_settings;
static HFONT g_font;
static HICON g_iconSmall, g_iconLarge;
static int g_dpi = 96;

static const struct { DWORD *value; DWORD def, min, max, step; BOOL isSpeed; } SLIDERS[] = {
    { &S.speed[0], DEFAULT_SPEED, 25, 500, 5, TRUE },
    { &S.smooth[0], DEFAULT_SMOOTH, 10, 350, 5, FALSE },
    { &S.speed[1], DEFAULT_SPEED, 25, 500, 5, TRUE },
    { &S.smooth[1], DEFAULT_SMOOTH, 10, 350, 5, FALSE },
};

static int px(int v) { return MulDiv(v, g_dpi, 96); }

static HWND add_control(HWND parent, const wchar_t *cls, DWORD style, int id, int x, int y, int w, int h) {
    HWND c = CreateWindowExW(0, cls, L"", WS_CHILD | WS_VISIBLE | style, px(x), px(y), px(w), px(h),
                             parent, (HMENU)(INT_PTR)id, g_inst, NULL);
    SendMessageW(c, WM_SETFONT, (WPARAM)g_font, TRUE);
    return c;
}

static void update_slider_label(HWND w, int i) {
    wchar_t text[64];
    if (SLIDERS[i].isSpeed) _snwprintf(text, 63, TR(L"Tốc độ: %lu%%", L"Speed: %lu%%"), *SLIDERS[i].value);
    else _snwprintf(text, 63, TR(L"Độ mượt: %lu ms", L"Smoothness: %lu ms"), *SLIDERS[i].value);
    text[63] = 0;
    SetDlgItemTextW(w, IDC_LABEL + i, text);
}

/// Re-applies texts (current language) and slider positions.
static void settings_refresh(HWND w) {
    SetWindowTextW(w, TR(L"SmoothWheel – Tốc độ & độ mượt", L"SmoothWheel – Speed & smoothness"));
    SetDlgItemTextW(w, IDC_GROUP_V, TR(L"Cuộn dọc", L"Vertical scrolling"));
    SetDlgItemTextW(w, IDC_GROUP_H, TR(L"Cuộn ngang (nghiêng con lăn, Shift + lăn)",
                                       L"Horizontal scrolling (tilt wheel, Shift + wheel)"));
    SetDlgItemTextW(w, IDC_RESET, TR(L"Đặt lại mặc định", L"Reset to defaults"));
    SetDlgItemTextW(w, IDCANCEL, TR(L"Đóng", L"Close"));
    for (int i = 0; i < (int)ARRAYSIZE(SLIDERS); i++) {
        SendDlgItemMessageW(w, IDC_SLIDER + i, TBM_SETPOS, TRUE, (LPARAM)*SLIDERS[i].value);
        update_slider_label(w, i);
    }
}

static LRESULT CALLBACK settings_proc(HWND w, UINT msg, WPARAM wp, LPARAM lp) {
    switch (msg) {
    case WM_CREATE:
        for (int i = 0; i < (int)ARRAYSIZE(SLIDERS); i++) {
            int y = (i / 2) * 134 + (i % 2) * 48; // two sliders per group, two groups
            add_control(w, L"STATIC", SS_LEFT, IDC_LABEL + i, 26, 32 + y, 320, 18);
            HWND t = add_control(w, TRACKBAR_CLASSW, TBS_HORZ | TBS_NOTICKS | WS_TABSTOP,
                                 IDC_SLIDER + i, 20, 52 + y, 332, 26);
            SendMessageW(t, TBM_SETRANGEMIN, FALSE, (LPARAM)SLIDERS[i].min);
            SendMessageW(t, TBM_SETRANGEMAX, FALSE, (LPARAM)SLIDERS[i].max);
            SendMessageW(t, TBM_SETLINESIZE, 0, (LPARAM)SLIDERS[i].step);
            SendMessageW(t, TBM_SETPAGESIZE, 0, (LPARAM)(SLIDERS[i].step * 5));
        }
        // Group boxes after their contents so they sit below them in the z-order.
        add_control(w, L"BUTTON", BS_GROUPBOX, IDC_GROUP_V, 12, 8, 348, 124);
        add_control(w, L"BUTTON", BS_GROUPBOX, IDC_GROUP_H, 12, 142, 348, 124);
        add_control(w, L"BUTTON", BS_PUSHBUTTON | WS_TABSTOP, IDC_RESET, 12, 280, 180, 30);
        add_control(w, L"BUTTON", BS_PUSHBUTTON | WS_TABSTOP, IDCANCEL, 260, 280, 100, 30);
        settings_refresh(w);
        return 0;
    case WM_HSCROLL: {
        int i = GetDlgCtrlID((HWND)lp) - IDC_SLIDER;
        if (i < 0 || i >= (int)ARRAYSIZE(SLIDERS)) break;
        DWORD pos = (DWORD)SendMessageW((HWND)lp, TBM_GETPOS, 0, 0);
        pos = clamp((pos + SLIDERS[i].step / 2) / SLIDERS[i].step * SLIDERS[i].step, SLIDERS[i].min, SLIDERS[i].max);
        *SLIDERS[i].value = pos;
        save_setting(SLIDERS[i].value);
        update_slider_label(w, i);
        return 0;
    }
    case WM_COMMAND:
        if (LOWORD(wp) == IDC_RESET) {
            for (int i = 0; i < (int)ARRAYSIZE(SLIDERS); i++) {
                *SLIDERS[i].value = SLIDERS[i].def;
                save_setting(SLIDERS[i].value);
            }
            settings_refresh(w);
        } else if (LOWORD(wp) == IDCANCEL) {
            DestroyWindow(w);
        }
        return 0;
    case WM_DESTROY:
        g_settings = NULL;
        return 0;
    }
    return DefWindowProcW(w, msg, wp, lp);
}

static void open_settings(void) {
    if (g_settings) {
        ShowWindow(g_settings, SW_SHOWNORMAL);
        SetForegroundWindow(g_settings);
        return;
    }
    DWORD style = WS_OVERLAPPED | WS_CAPTION | WS_SYSMENU | WS_MINIMIZEBOX;
    RECT r = { 0, 0, px(372), px(322) };
    AdjustWindowRectEx(&r, style, FALSE, 0);
    g_settings = CreateWindowExW(0, L"SmoothWheelSettings", APP_NAME, style, CW_USEDEFAULT, CW_USEDEFAULT,
                                 r.right - r.left, r.bottom - r.top, NULL, NULL, g_inst, NULL);
    ShowWindow(g_settings, SW_SHOWNORMAL);
    SetForegroundWindow(g_settings);
}

// MARK: - Tray icon and menu

static NOTIFYICONDATAW nid;
static UINT g_taskbarCreated;

static void tray_update(DWORD action) {
    nid.cbSize = sizeof nid;
    nid.hWnd = g_hwnd;
    nid.uID = 1;
    nid.uFlags = NIF_ICON | NIF_MESSAGE | NIF_TIP;
    nid.uCallbackMessage = WM_APP_TRAY;
    nid.hIcon = g_iconSmall;
    lstrcpynW(nid.szTip, S.enabled ? APP_NAME : TR(L"SmoothWheel (đang tắt)", L"SmoothWheel (off)"),
              ARRAYSIZE(nid.szTip));
    Shell_NotifyIconW(action, &nid);
}

static BOOL autostart_enabled(void) {
    return RegGetValueW(HKEY_CURRENT_USER, RUN_KEY, APP_NAME, RRF_RT_REG_SZ, NULL, NULL, NULL) == ERROR_SUCCESS;
}

static void set_autostart(BOOL on) {
    HKEY k;
    if (RegOpenKeyExW(HKEY_CURRENT_USER, RUN_KEY, 0, KEY_SET_VALUE, &k) != ERROR_SUCCESS) return;
    if (on) {
        wchar_t cmd[MAX_PATH + 3] = L"\"";
        DWORD len = GetModuleFileNameW(NULL, cmd + 1, MAX_PATH);
        wcscpy(cmd + 1 + len, L"\"");
        RegSetValueExW(k, APP_NAME, 0, REG_SZ, (const BYTE *)cmd, (DWORD)((wcslen(cmd) + 1) * sizeof(wchar_t)));
    } else {
        RegDeleteValueW(k, APP_NAME);
    }
    RegCloseKey(k);
}

static void add_item(HMENU m, UINT id, const wchar_t *text, DWORD checked) {
    AppendMenuW(m, MF_STRING | (checked ? MF_CHECKED : 0), id, text);
}

static void show_menu(void) {
    HMENU m = CreatePopupMenu();
    add_item(m, ID_ENABLED, TR(L"Bật smooth scroll", L"Smooth scrolling"), S.enabled);
    add_item(m, ID_REVERSE, TR(L"Đảo chiều cuộn", L"Reverse scroll direction"), S.reverse);
    add_item(m, ID_SETTINGS, TR(L"Tốc độ && độ mượt…", L"Speed && smoothness…"), 0);
    AppendMenuW(m, MF_SEPARATOR, 0, NULL);
    add_item(m, ID_CTRL_DESKTOPS, TR(L"Ctrl + cuộn ngang: chuyển desktop", L"Ctrl + horizontal scroll: switch desktops"),
             S.ctrlDesktops);
    add_item(m, ID_CTRL_SIDE, TR(L"Ctrl + nút sườn chuột: Task View / Desktop", L"Ctrl + mouse side buttons: Task View / Desktop"),
             S.ctrlSideButtons);
    add_item(m, ID_CTRL_REVERSE, TR(L"Đảo chiều Ctrl + cuộn / nút sườn", L"Reverse Ctrl + scroll / side button direction"), S.ctrlReverse);
    add_item(m, ID_SIDE_BUTTONS, TR(L"Nút hông: Back cho Telegram", L"Side buttons: Back in Telegram"), S.sideButtons);
    add_item(m, ID_MIDDLE_LOCK, TR(L"Click giữa 2 lần: khoá màn hình", L"Double middle click: lock screen"), S.middleLock);
    AppendMenuW(m, MF_SEPARATOR, 0, NULL);
    // Language names stay in their own language so either is recognisable.
    HMENU lang = CreatePopupMenu();
    add_item(lang, ID_LANG_VI, L"Tiếng Việt", S.vietnamese);
    add_item(lang, ID_LANG_EN, L"English", !S.vietnamese);
    AppendMenuW(m, MF_POPUP, (UINT_PTR)lang, TR(L"Ngôn ngữ", L"Language"));
    add_item(m, ID_AUTOSTART, TR(L"Mở cùng Windows", L"Start with Windows"), autostart_enabled());
    add_item(m, ID_ABOUT, TR(L"Giới thiệu SmoothWheel", L"About SmoothWheel"), 0);
    add_item(m, ID_QUIT, TR(L"Thoát", L"Quit"), 0);

    POINT pt;
    GetCursorPos(&pt);
    SetForegroundWindow(g_hwnd); // so the menu closes when clicking elsewhere
    TrackPopupMenu(m, TPM_RIGHTBUTTON | TPM_BOTTOMALIGN, pt.x, pt.y, 0, g_hwnd, NULL);
    PostMessageW(g_hwnd, WM_NULL, 0, 0);
    DestroyMenu(m); // also destroys the language submenu
}

static void show_about(void) {
    MSGBOXPARAMSW p = { .cbSize = sizeof p, .hInstance = g_inst, .lpszCaption = APP_NAME,
                        .dwStyle = MB_OK | MB_USERICON, .lpszIcon = MAKEINTRESOURCEW(IDI_APP) };
    p.lpszText = TR(L"SmoothWheel " APP_VERSION L" cho Windows\nCuộn chuột mượt và cử chỉ chuột.\n\nTác giả: chillboizz",
                    L"SmoothWheel " APP_VERSION L" for Windows\nSmooth mouse scrolling and mouse gestures.\n\nAuthor: chillboizz");
    MessageBoxIndirectW(&p);
}

static void on_command(UINT id) {
    switch (id) {
    case ID_ENABLED: toggle(&S.enabled); tray_update(NIM_MODIFY); break;
    case ID_REVERSE: toggle(&S.reverse); break;
    case ID_SETTINGS: open_settings(); break;
    case ID_CTRL_DESKTOPS: toggle(&S.ctrlDesktops); break;
    case ID_CTRL_SIDE: toggle(&S.ctrlSideButtons); break;
    case ID_CTRL_REVERSE: toggle(&S.ctrlReverse); break;
    case ID_SIDE_BUTTONS: toggle(&S.sideButtons); break;
    case ID_MIDDLE_LOCK: toggle(&S.middleLock); break;
    case ID_LANG_VI:
    case ID_LANG_EN:
        S.vietnamese = id == ID_LANG_VI;
        save_setting(&S.vietnamese);
        tray_update(NIM_MODIFY);
        if (g_settings) settings_refresh(g_settings);
        break;
    case ID_AUTOSTART: set_autostart(!autostart_enabled()); break;
    case ID_ABOUT: show_about(); break;
    case ID_QUIT: DestroyWindow(g_hwnd); break;
    }
}

// MARK: - Hook health
//
// Windows removes a low-level hook without telling anyone when its callback runs past
// LowLevelHooksTimeout; the handle stays valid and the hook is simply never called again.
// The hook runs on this thread and sees every mouse event, movement included, so: if the
// pointer moved during a whole check period and the hook was not called once, it is gone.

#define HOOK_CHECK_MS 2000
#define HOOK_REINSTALL_GAP_MS 10000
enum { TIMER_HOOK_CHECK = 1 };
static POINT lastCursor;
static DWORD lastReinstall;

static BOOL install_hook(void) {
    if (g_hook) UnhookWindowsHookEx(g_hook);
    g_hook = SetWindowsHookExW(WH_MOUSE_LL, mouse_hook, g_inst, 0);
    lastHookCall = lastReinstall = GetTickCount();
    // Clicks may have gone missing while the hook was gone: an up we never saw would leave its
    // button marked as swallowed and eat the next, unrelated up.
    swallowedX = 0;
    swallowMiddleUp = FALSE;
    lastMiddleClick = 0;
    return g_hook != NULL;
}

static void check_hook(void) {
    POINT p;
    if (!GetCursorPos(&p)) return; // e.g. the secure desktop is showing
    BOOL moved = p.x != lastCursor.x || p.y != lastCursor.y;
    lastCursor = p;
    DWORD now = GetTickCount();
    if (moved && now - lastHookCall > HOOK_CHECK_MS && now - lastReinstall > HOOK_REINSTALL_GAP_MS)
        install_hook();
}

static LRESULT CALLBACK main_proc(HWND w, UINT msg, WPARAM wp, LPARAM lp) {
    switch (msg) {
    case WM_APP_TRAY:
        if (lp == WM_LBUTTONUP || lp == WM_RBUTTONUP) show_menu();
        return 0;
    case WM_APP_GESTURE: run_gesture((Gesture)wp); return 0;
    case WM_APP_KEY: tap_key((WORD)wp); return 0;
    case WM_APP_LOCK: LockWorkStation(); return 0;
    case WM_COMMAND: on_command(LOWORD(wp)); return 0;
    case WM_TIMER:
        if (wp == TIMER_HOOK_CHECK) check_hook();
        return 0;
    case WM_POWERBROADCAST:
        // Back from sleep: hooks often die across it, so put ours back without waiting.
        if (wp == PBT_APMRESUMEAUTOMATIC) install_hook();
        return TRUE;
    case WM_DESTROY:
        Shell_NotifyIconW(NIM_DELETE, &nid);
        PostQuitMessage(0);
        return 0;
    }
    if (msg == g_taskbarCreated) { tray_update(NIM_ADD); return 0; } // Explorer restarted
    return DefWindowProcW(w, msg, wp, lp);
}

// MARK: - Entry point

int WINAPI WinMain(HINSTANCE inst, HINSTANCE prev, LPSTR cmdLine, int show) {
    (void)prev; (void)cmdLine; (void)show;

    // Only one instance.
    CreateMutexW(NULL, TRUE, L"Local\\SmoothWheel-chillboizz");
    if (GetLastError() == ERROR_ALREADY_EXISTS) return 0;

    g_inst = inst;
    load_settings();

    INITCOMMONCONTROLSEX icc = { sizeof icc, ICC_BAR_CLASSES | ICC_STANDARD_CLASSES };
    InitCommonControlsEx(&icc);
    HDC screen = GetDC(NULL);
    g_dpi = GetDeviceCaps(screen, LOGPIXELSY);
    ReleaseDC(NULL, screen);
    NONCLIENTMETRICSW ncm = { .cbSize = sizeof ncm };
    SystemParametersInfoW(SPI_GETNONCLIENTMETRICS, sizeof ncm, &ncm, 0);
    g_font = CreateFontIndirectW(&ncm.lfMessageFont);
    g_iconSmall = LoadImageW(inst, MAKEINTRESOURCEW(IDI_APP), IMAGE_ICON,
                             GetSystemMetrics(SM_CXSMICON), GetSystemMetrics(SM_CYSMICON), 0);
    g_iconLarge = LoadImageW(inst, MAKEINTRESOURCEW(IDI_APP), IMAGE_ICON,
                             GetSystemMetrics(SM_CXICON), GetSystemMetrics(SM_CYICON), 0);

    WNDCLASSEXW wc = { .cbSize = sizeof wc, .lpfnWndProc = main_proc, .hInstance = inst,
                       .lpszClassName = L"SmoothWheelTray", .hIcon = g_iconLarge, .hIconSm = g_iconSmall };
    RegisterClassExW(&wc);
    wc.lpfnWndProc = settings_proc;
    wc.lpszClassName = L"SmoothWheelSettings";
    wc.hCursor = LoadCursorW(NULL, IDC_ARROW);
    wc.hbrBackground = (HBRUSH)(COLOR_BTNFACE + 1);
    RegisterClassExW(&wc);
    g_hwnd = CreateWindowExW(0, L"SmoothWheelTray", APP_NAME, WS_OVERLAPPED, 0, 0, 0, 0, NULL, NULL, inst, NULL);

    LARGE_INTEGER f;
    QueryPerformanceFrequency(&f);
    qpcFreq = (double)f.QuadPart;
    InitializeCriticalSection(&animLock);
    animWake = CreateEventW(NULL, FALSE, FALSE, NULL);
    HANDLE anim = CreateThread(NULL, 0, anim_thread, NULL, 0, NULL);
    SetThreadPriority(anim, THREAD_PRIORITY_ABOVE_NORMAL);

    g_taskbarCreated = RegisterWindowMessageW(L"TaskbarCreated");
    tray_update(NIM_ADD);

    if (install_hook()) {
        GetCursorPos(&lastCursor);
        SetTimer(g_hwnd, TIMER_HOOK_CHECK, HOOK_CHECK_MS, NULL);
    } else {
        MessageBoxW(NULL, TR(L"Không cài được mouse hook, SmoothWheel sẽ thoát.",
                             L"Could not install the mouse hook. SmoothWheel will quit."),
                    APP_NAME, MB_ICONERROR);
        DestroyWindow(g_hwnd);
    }

    MSG msg;
    while (GetMessageW(&msg, NULL, 0, 0) > 0) {
        if (g_settings && IsDialogMessageW(g_settings, &msg)) continue; // Tab / Esc in the settings window
        TranslateMessage(&msg);
        DispatchMessageW(&msg);
    }
    if (g_hook) UnhookWindowsHookEx(g_hook);
    return 0;
}
