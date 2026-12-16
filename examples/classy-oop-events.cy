/* classy-oop-events.cy — a toy widget toolkit wired up with Events and Funcs.
 *
 *   Event<void(A...)>       a widget's signal: += subscribe, -= unsubscribe,
 *                           Clicked (x) fires the handlers in order
 *   Func<R(A...)>           a storable callable: function, lambda, closure,
 *                           or bound method (obj.M)
 *   closures                lambdas capture copies of the locals they use
 *                           (Strings too); inside a method, members mean this's
 *
 * A form holds widgets (a virtual Widget base); a scripted list of input
 * events is dispatched to them.  A settings model is bound to the widgets
 * both ways, every change is recorded as an undo/redo pair of Func<void()>
 * commands, and a status line subscribes and unsubscribes as it goes.
 *
 * Build & run (JIT):  classyc -I include examples/classy-oop-events.cy -eg
 */
#include <stdio.h>
#include <string.h>
#include "list.h"

typedef Func<void()> Action;

/* ---- the model ------------------------------------------------------ */
class Settings {
    int Volume;
    int Muted;
    String Theme;
    Event<void(String)> Changed;          /* the name of what changed */
    void SetVolume(int v) { if (v != Volume) { Volume = v; Changed("volume"); } }
    void SetMuted(int m)  { if (m != Muted)  { Muted = m;  Changed("muted"); } }
    void SetTheme(String t) { if (strcmp(t, Theme) != 0) { Theme = t; Changed("theme"); } }
};

/* ---- undo / redo: each edit is a pair of closures ------------------- */
class History {
    List<Action> *Undos;
    List<Action> *Redos;
    int Replaying;
    History() { Undos = new List<Action>(); Redos = new List<Action>(); }
    void Record(Action undo, Action redo) {
        if (Replaying) return;
        Undos.Add(undo);
        Redos.Add(redo);
    }
    int Undo() {
        if (Undos.Count() == 0) return 0;
        Action u = Undos.Pop();
        Action r = Redos.Pop();
        Replaying = 1;
        u();
        Replaying = 0;
        return 1;
    }
    ~History() { delete Undos; delete Redos; }
};

/* ---- widgets -------------------------------------------------------- */
class Widget {
    String Id;
    int Enabled;
    Widget(String id) { Id = id; Enabled = 1; }
    /* input routed by the form; returns 1 if handled */
    virtual int OnInput(String verb, int arg) { return 0; }
    abstract String Render();
    virtual ~Widget() { }
};

class Button : Widget {
    String Label;
    Event<void()> Clicked;
    Button(String id, String label) : base(id) { Label = label; }
    override int OnInput(String verb, int arg) {
        if (!Enabled || strcmp(verb, "click") != 0) return 0;
        Clicked();
        return 1;
    }
    override String Render() { return Enabled ? "[ " + Label + " ]" : "( " + Label + " )"; }
};

class Checkbox : Widget {
    String Label;
    int Checked;
    Event<void(int)> Toggled;
    Checkbox(String id, String label) : base(id) { Label = label; }
    void Set(int on) { if (on != Checked) { Checked = on; Toggled(on); } }
    override int OnInput(String verb, int arg) {
        if (strcmp(verb, "click") != 0) return 0;
        Set(!Checked);
        return 1;
    }
    override String Render() { return (Checked ? "[x] " : "[ ] ") + Label; }
};

class Slider : Widget {
    int Value, Min, Max;
    Event<void(int, int)> Moved;                /* old, new */
    Slider(String id, int min, int max) : base(id) { Min = min; Max = max; }
    void Set(int v) {
        if (v < Min) v = Min;
        if (v > Max) v = Max;
        if (v == Value) return;
        int old = Value;
        Value = v;
        Moved(old, v);
    }
    override int OnInput(String verb, int arg) {
        if (!Enabled) return 0;
        if (strcmp(verb, "drag") == 0) { Set(arg); return 1; }
        if (strcmp(verb, "nudge") == 0) { Set(Value + arg); return 1; }
        return 0;
    }
    override String Render() {
        String bar = "";
        for (int i = Min; i < Max; i += 10) bar = bar + (i < Value ? "#" : "-");
        return bar + " " + Value;
    }
};

typedef Widget *WidgetP;

class Form {
    List<owned WidgetP> *Widgets;
    Form() { Widgets = new List<owned WidgetP>(); }
    void Add(owned Widget *w) { Widgets.Add(move w); }
    Widget *Find(String id) {
        for (WidgetP w in Widgets) if (strcmp(w.Id, id) == 0) return w;
        return 0;
    }
    void Dispatch(String id, String verb, int arg) {
        Widget *w = Find(id);
        printf("  > %s %s %d\n", (char *) id, (char *) verb, arg);
        if (w == 0 || !w.OnInput(verb, arg)) printf("      (ignored)\n");
    }
    void Show() {
        for (WidgetP w in Widgets) printf("      %-7s %s\n", (char *) w.Id, (char *) w.Render());
    }
    ~Form() { delete Widgets; }
};

/* ---- a status line that counts what it hears ------------------------ */
class StatusLine {
    int Heard;
    String Last;
    void OnChanged(String what) { Heard++; Last = what; }
};

/* wiring lives in a function: the handlers outlive it (Events own them) */
void bind(Form *form, Settings *s, History *h) {
    Slider *vol = form.Find("volume") as Slider;
    Checkbox *mute = form.Find("mute") as Checkbox;
    Button *theme = form.Find("theme") as Button;
    Button *undo = form.Find("undo") as Button;
    String dark = "dark", light = "light";

    /* widget -> model, each change recorded as an undo/redo pair */
    vol.Moved += (old, now) => {
        s.SetVolume(now);
        h.Record(() => vol.Set(old), () => vol.Set(now));
    };
    mute.Toggled += on => {
        s.SetMuted(on);
        vol.Enabled = !on;                        /* muted: the slider greys out */
        h.Record(() => mute.Set(!on), () => mute.Set(on));
    };
    theme.Clicked += () => {
        String was = s.Theme;                   /* a copy: SetTheme may change Theme */
        String next = strcmp(was, dark) == 0 ? light : dark;
        s.SetTheme(next);
        theme.Label = "theme: " + next;
        h.Record(() => { s.SetTheme(was); theme.Label = "theme: " + was; },
                 () => { s.SetTheme(next); theme.Label = "theme: " + next; });
    };
    undo.Clicked += () => { if (!h.Undo()) printf("      (nothing to undo)\n"); };
}

int main() {
    Settings *settings = new Settings();
    settings.Theme = "light";
    History *history = new History();

    Form *form = new Form();
    form.Add(new Slider("volume", 0, 100));
    form.Add(new Checkbox("mute", "mute"));
    form.Add(new Button("theme", "theme: light"));
    form.Add(new Button("undo", "undo"));
    bind(form, settings, history);

    /* observers of the model: a bound method, and a closure with a prefix */
    StatusLine *status = new StatusLine();
    settings.Changed += status.OnChanged;
    String prefix = "    model: ";
    Func<void(String)> logger = what => printf("%s%s changed\n", (char *) prefix, (char *) what);
    settings.Changed += logger;

    printf("== initial form ==\n");
    form.Show();

    printf("\n== scripted input ==\n");
    form.Dispatch("volume", "drag", 70);
    form.Dispatch("volume", "nudge", -20);
    form.Dispatch("theme", "click", 0);
    form.Dispatch("mute", "click", 0);
    form.Dispatch("volume", "drag", 90);         /* ignored: the slider is disabled */
    form.Dispatch("nosuch", "click", 0);
    form.Show();

    printf("\n== the logger unsubscribes; undo everything ==\n");
    settings.Changed -= logger;                   /* same function, same captures */
    for (int i = 0; i < 5; i++) form.Dispatch("undo", "click", 0);
    form.Show();
    printf("    settings: volume %d, muted %d, theme %s\n",
           settings.Volume, settings.Muted, (char *) settings.Theme);
    printf("    status line heard %d changes, last \"%s\"; %d model handler(s) left\n",
           status.Heard, (char *) status.Last, settings.Changed.Count());

    delete form; delete settings; delete history; delete status;
    return 0;
}
