/* examples/nanogui-cpp-interop/app.cy
 *
 * Interactive ClassyC + NanoGUI2 (C++17) desktop app using auto-generated
 * bindings from src/cpp2classyc (libclang -> _shim.cpp + .cyh).
 *
 * Modes:
 *   app             open the interactive NanoGUI window (JIT or AOT)
 *   app --smoke     non-blocking self-test of NanoGUI C++ objects, layouts,
 *                   properties, std::string, ref-counting, and callbacks
 */

#include <stdio.h>
#include <string.h>
#include <math.h>
#include <assert.h>
#include "nanogui_gen.cyh"

/* Shared UI state updated by ClassyC lambda callbacks invoked from C++ NanoGUI. */
static int          g_clicks = 0;
static Label       *g_count_lbl = null;
static Label       *g_slider_lbl = null;
static Label       *g_check_lbl = null;
static ProgressBar *g_progress = null;
static Slider      *g_slider = null;

static int run_smoke_test(void) {
    printf("[smoke] exercising NanoGUI2 C++ library from ClassyC...\n");

    /* 1. Value-like math & color C++ types (Array<int,2> alias & Color) */
    Vector2i sz = nanogui.vec2i(520, 400);
    assert(nanogui.vec2i_x(&sz) == 520);
    assert(nanogui.vec2i_y(&sz) == 400);

    Color accent = Color(0.25f, 0.65f, 0.95f, 1.0f);
    assert(!accent.IsNull());

    /* 2. Build a real NanoGUI C++ widget tree + layouts + intrusive ref-counting */
    Widget root = Widget((Widget *) null);
    assert(root.ref_count() == 1);

    GroupLayout glay = GroupLayout(15, 8, 14, 20);
    Layout glay_as = glay.AsLayout();
    root.set_layout(&glay_as);
    /* root took a ref to glay, so ref_count == 2 (ClassyC local + root) */
    assert(glay.ref_count() == 2);

    Label title = Label(&root, "ClassyC <-> NanoGUI2", "sans-bold", 20);
    assert(title.caption() == "ClassyC <-> NanoGUI2");
    title.set_caption("Updated from ClassyC!");
    assert(title.caption() == "Updated from ClassyC!");

    Button btn = Button(&root, "Click Me");
    btn.set_background_color(&accent);
    btn.set_tooltip("Auto-generated C++ binding via cpp2classyc");
    assert(btn.caption() == "Click Me");
    assert(btn.tooltip() == "Auto-generated C++ binding via cpp2classyc");

    /* Pass a ClassyC lambda straight into C++ std::function<void()> */
    btn.set_callback(() => {
        g_clicks++;
    });

    CheckBox chk = CheckBox(&root, "Enable turbo mode");
    assert(!chk.checked());
    chk.set_checked(true);
    assert(chk.checked());
    chk.set_callback((bool on) => {
        printf("checkbox -> %s\n", on ? "on" : "off");
    });

    Slider sld = Slider(&root);
    sld.set_value(0.75f);
    assert(fabsf(sld.value() - 0.75f) < 1e-5f);

    ProgressBar bar = ProgressBar(&root);
    bar.set_value(sld.value());
    assert(fabsf(bar.value() - 0.75f) < 1e-5f);

    TextBox box = TextBox(&root, "hello", "type here...");
    box.set_editable(true);
    assert(box.editable());
    assert(box.value() == "hello");
    box.set_value("ClassyC + C++17");
    assert(box.value() == "ClassyC + C++17");

    /* Verify child count managed inside C++ NanoGUI */
    assert(root.child_count() == 6);

    /* Verify nanogui::utf8 free function */
    String u = nanogui.utf8(0x2605);
    assert(!u.Empty());

    printf("[smoke] root children=%d, title='%s', box='%s', slider=%.2f, star=%s\n",
           root.child_count(), title.caption(), box.value(), sld.value(), u);
    printf("[smoke] ALL NANOGUI2 C++ INTEROP CHECKS PASSED!\n");
    return 0;
}

static int run_gui_app(void) {
    nanogui.init();

    {
        Vector2i sz = nanogui.vec2i(460, 420);
        Screen screen = Screen(&sz, "ClassyC <-> NanoGUI2 (C++ Interop)");
        Widget screen_w = screen.AsWidget();

        Window win = Window(&screen_w, "ClassyC Controls");
        Vector2i pos = nanogui.vec2i(24, 24);
        win.set_position(&pos);

        GroupLayout glay = GroupLayout(16, 10, 14, 16);
        Layout glay_as = glay.AsLayout();
        win.set_layout(&glay_as);

        Widget win_w = win.AsWidget();

        Label hdr = Label(&win_w, "Live C++ NanoGUI2 driven from ClassyC", "sans-bold", 18);
        (void) hdr;

        Label count_lbl = Label(&win_w, "Button clicks: 0");
        g_count_lbl = &count_lbl;

        /* Horizontal row of buttons using BoxLayout */
        Widget row = Widget(&win_w);
        BoxLayout hlay = BoxLayout(Orientation_Horizontal, Alignment_Middle, 0, 8);
        Layout hlay_as = hlay.AsLayout();
        row.set_layout(&hlay_as);

        Button inc_btn = Button(&row, "Click Me (+1)");
        Color blue = Color(0.18f, 0.48f, 0.85f, 1.0f);
        inc_btn.set_background_color(&blue);
        inc_btn.set_callback(() => {
            g_clicks++;
            if (g_count_lbl) g_count_lbl.set_caption(f"Button clicks: {g_clicks}");
            if (g_progress) {
                float p = (float) (g_clicks % 11) / 10.0f;
                g_progress.set_value(p);
                if (g_slider) g_slider.set_value(p);
                if (g_slider_lbl) g_slider_lbl.set_caption(f"Progress: {(int)(p * 100.0f)}%");
            }
        });

        Button rst_btn = Button(&row, "Reset");
        rst_btn.set_callback(() => {
            g_clicks = 0;
            if (g_count_lbl) g_count_lbl.set_caption("Button clicks: 0");
            if (g_progress) g_progress.set_value(0.0f);
            if (g_slider) g_slider.set_value(0.0f);
            if (g_slider_lbl) g_slider_lbl.set_caption("Progress: 0%");
        });

        /* Slider + ProgressBar wired together via ClassyC lambda */
        Label slider_lbl = Label(&win_w, "Progress: 35%");
        g_slider_lbl = &slider_lbl;

        Slider sld = Slider(&win_w);
        sld.set_value(0.35f);
        sld.set_min_width(360);
        g_slider = &sld;

        ProgressBar bar = ProgressBar(&win_w);
        bar.set_value(0.35f);
        bar.set_min_width(360);
        g_progress = &bar;

        sld.set_callback((float v) => {
            if (g_progress) g_progress.set_value(v);
            if (g_slider_lbl) g_slider_lbl.set_caption(f"Progress: {(int)(v * 100.0f)}%");
        });

        /* CheckBox */
        Label chk_lbl = Label(&win_w, "Feature flag: OFF");
        g_check_lbl = &chk_lbl;
        CheckBox chk = CheckBox(&win_w, "Enable ClassyC superpowers", (bool checked) => {
            if (g_check_lbl) {
                g_check_lbl.set_caption(checked ? "Feature flag: ON" : "Feature flag: OFF");
            }
        });
        (void) chk;

        /* Editable TextBox */
        Label tb_lbl = Label(&win_w, "Text input:");
        (void) tb_lbl;
        TextBox tb = TextBox(&win_w, "Hello from ClassyC!", "Enter text...");
        tb.set_editable(true);
        tb.set_min_width(360);

        /* Quit button */
        Button quit_btn = Button(&win_w, "Quit");
        Color red = Color(0.75f, 0.22f, 0.22f, 1.0f);
        quit_btn.set_background_color(&red);
        quit_btn.set_callback(() => {
            nanogui.leave();
        });

        screen.perform_layout();
        screen.set_visible(true);
        screen.draw_all();

        nanogui.mainloop();

        /* Clear static pointers before local C++ ref-counted wrappers drop at scope exit */
        g_count_lbl = null;
        g_slider_lbl = null;
        g_check_lbl = null;
        g_progress = null;
        g_slider = null;
    }

    nanogui.shutdown();
    return 0;
}

int main(int argc, char **argv) {
    for (int i = 1; i < argc; i++) {
        if (strcmp(argv[i], "--smoke") == 0) {
            return run_smoke_test();
        }
    }
    return run_gui_app();
}
