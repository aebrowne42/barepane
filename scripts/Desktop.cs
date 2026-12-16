// The barepane desktop: a slim bar on every screen, a launcher and the hotkeys.
// komorebi does the tiling. This starts it, sends it commands and shows its workspaces.
// Desktop.ps1 compiles this file with the C# compiler built into Windows (C# 5).
//   barepane-desktop.exe         start
//   barepane-desktop.exe --exit  stop it and bring the normal taskbar back
using System;
using System.Collections;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.IO.Pipes;
using System.Linq;
using System.Net.NetworkInformation;
using System.Reflection;
using System.Runtime.InteropServices;
using System.Runtime.Versioning;
using System.Text;
using System.Text.RegularExpressions;
using System.Threading;
using System.Web.Script.Serialization;
using System.Windows;
using System.Windows.Automation;
using System.Windows.Controls;
using System.Windows.Input;
using System.Windows.Interop;
using System.Windows.Markup;
using System.Windows.Media;
using System.Windows.Threading;
using Forms = System.Windows.Forms;

[assembly: AssemblyTitle("barepane desktop")]
[assembly: TargetFramework(".NETFramework,Version=v4.8")]

namespace Barepane
{
    static class Program
    {
        [STAThread]
        static int Main(string[] args)
        {
            if (args.Contains("--exit")) return Exit();
            bool first;
            using (var one = new Mutex(true, "barepane-desktop", out first))
            {
                if (!first) return 0;
                new Desktop().Run();
                return 0;
            }
        }

        static int Exit()
        {
            EventWaitHandle stop;
            if (EventWaitHandle.TryOpenExisting("barepane-desktop-exit", out stop))
            {
                stop.Set();
                for (int i = 0; i < 60; i++)
                {
                    Thread.Sleep(250);
                    Mutex m;
                    if (!Mutex.TryOpenExisting("barepane-desktop", out m)) return 0;
                    m.Dispose();
                }
                return 1;
            }
            Native.HideTaskbar(false);
            return 0;
        }
    }

    public class Desktop : Application
    {
        public static readonly string Settings = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.UserProfile), ".config", "barepane");
        readonly List<Bar> bars = new List<Bar>();
        readonly Tiling tiling = new Tiling();
        readonly Stats stats = new Stats();
        Launcher launcher;
        Hotkeys keys;
        DispatcherTimer rebuild;
        bool loggingOff;

        protected override void OnStartup(StartupEventArgs e)
        {
            base.OnStartup(e);
            ShutdownMode = ShutdownMode.OnExplicitShutdown;
            DispatcherUnhandledException += (s, a) => { Log(a.Exception); a.Handled = true; };
            SessionEnding += (s, a) => loggingOff = true;

            var stop = new EventWaitHandle(false, EventResetMode.AutoReset, "barepane-desktop-exit");
            ThreadPool.RegisterWaitForSingleObject(stop, (s, t) => Dispatcher.BeginInvoke(new Action(Shutdown)), null, -1, true);

            launcher = new Launcher();
            keys = new Hotkeys(Do);
            // Screens changed, or Explorer restarted: put everything back once it has settled.
            rebuild = new DispatcherTimer { Interval = TimeSpan.FromSeconds(1) };
            rebuild.Tick += (s, a) => { rebuild.Stop(); BuildBars(); };
            keys.Rebuild += () => { rebuild.Stop(); rebuild.Start(); };

            BuildBars();
            keys.Load(Path.Combine(Settings, "keys.txt"));
            ShowProblems();

            tiling.Changed += s => Dispatcher.BeginInvoke(new Action(() => { foreach (var b in bars) b.ShowState(s); }));
            tiling.Begin();

            var clock = new DispatcherTimer { Interval = TimeSpan.FromSeconds(2) };
            clock.Tick += (s, a) => { var now = stats.Read(); foreach (var b in bars) b.ShowStats(now); };
            clock.Start();
        }

        protected override void OnExit(ExitEventArgs e)
        {
            foreach (var b in bars) b.Close();
            keys.Clear();
            if (!loggingOff) { tiling.End(); Native.HideTaskbar(false); }
            base.OnExit(e);
        }

        void BuildBars()
        {
            foreach (var b in bars) b.Close();
            bars.Clear();
            Native.HideTaskbar(true);
            foreach (var screen in Native.Monitors())
            {
                var b = new Bar(screen, Do, () => { rebuild.Stop(); rebuild.Start(); });
                b.Show();
                b.ShowState(tiling.Last);
                b.ShowStats(stats.Read());
                bars.Add(b);
            }
            ShowProblems();
        }

        void ShowProblems() { foreach (var b in bars) b.ShowProblems(keys.Problems); }

        // What a hotkey or a click on the bar does. Anything else is a komorebic command.
        void Do(string what)
        {
            if (what == "launcher") launcher.Toggle();
            else if (what == "tiling") tiling.Toggle();
            else if (what == "reload") { keys.Load(Path.Combine(Settings, "keys.txt")); ShowProblems(); tiling.Reload(); }
            else if (what.StartsWith("run ")) { try { Start(what.Substring(4), false); } catch (Exception x) { Log(x); } }
            else tiling.Send(what);
        }

        // Works like the Run box: a program with arguments, a file, a folder or an address.
        public static void Start(string text, bool admin)
        {
            text = Environment.ExpandEnvironmentVariables(text.Trim());
            string file = text, rest = "";
            if (!File.Exists(text) && !Directory.Exists(text))
            {
                var m = Regex.Match(text, "^(?:\"([^\"]+)\"|(\\S+))\\s*(.*)$");
                if (m.Success) { file = m.Groups[1].Success ? m.Groups[1].Value : m.Groups[2].Value; rest = m.Groups[3].Value; }
            }
            Open(file, rest, admin);
        }

        public static void Open(string file, string arguments, bool admin)
        {
            var p = new ProcessStartInfo(file, arguments) { UseShellExecute = true, WorkingDirectory = Environment.GetFolderPath(Environment.SpecialFolder.UserProfile) };
            if (admin) p.Verb = "runas";
            using (Process.Start(p)) { }
        }

        public static void Log(Exception x)
        {
            try
            {
                var folder = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "barepane");
                Directory.CreateDirectory(folder);
                File.AppendAllText(Path.Combine(folder, "desktop.log"), DateTime.Now.ToString("s") + "  " + x + "\r\n");
            }
            catch (IOException) { }
            catch (UnauthorizedAccessException) { }
        }
    }

    // ---- komorebi ----

    public class Space { public int Number; public string Name; public bool Shown; public bool Empty; }
    public class ScreenState { public long Id; public bool HasFocus; public string Title = ""; public List<Space> Spaces = new List<Space>(); }
    public class TilingState { public bool Paused; public List<ScreenState> Screens = new List<ScreenState>(); }

    public class Tiling
    {
        static readonly string Folder = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.ProgramFiles), @"komorebi\bin");
        static readonly string Config = Path.Combine(Desktop.Settings, "komorebi.json");
        readonly int session = Process.GetCurrentProcess().SessionId;
        volatile bool ending;
        public TilingState Last;                      // null when komorebi isn't running
        public event Action<TilingState> Changed;

        public void Begin()
        {
            Launch();
            new Thread(Listen) { IsBackground = true }.Start();
        }
        public void End()
        {
            ending = true;
            if (Running()) Run("stop", 10000);
        }
        public void Toggle() { if (Running()) Send("stop"); else Launch(); }
        public void Reload() { if (Running()) Send("replace-configuration \"" + Config + "\""); else Launch(); }
        public void Send(string command) { ThreadPool.QueueUserWorkItem(_ => Run(command, 0)); }

        bool Running()
        {
            var found = Process.GetProcessesByName("komorebi");
            try { return found.Any(p => p.SessionId == session); }
            finally { foreach (var p in found) p.Dispose(); }
        }
        void Launch() { if (!Running()) Start("komorebi.exe", "--config \"" + Config + "\"", 0); }
        void Run(string command, int wait) { Start("komorebic.exe", command, wait); }
        void Start(string exe, string arguments, int wait)
        {
            try
            {
                var info = new ProcessStartInfo(Path.Combine(Folder, exe), arguments) { UseShellExecute = false, CreateNoWindow = true };
                using (var p = Process.Start(info)) if (wait > 0) p.WaitForExit(wait);
            }
            catch (Exception x) { Desktop.Log(x); }
        }

        // komorebi writes one line of JSON to our pipe whenever something changes.
        void Listen()
        {
            string name = "barepane-" + session;
            bool connected = false;
            while (!ending)
            {
                try
                {
                    if (!Running())
                    {
                        if (connected) { connected = false; Publish(null); Run("restore-windows", 5000); }    // in case it crashed with windows hidden
                        Thread.Sleep(1000);
                        continue;
                    }
                    using (var pipe = new NamedPipeServerStream(name, PipeDirection.InOut, NamedPipeServerStream.MaxAllowedServerInstances, PipeTransmissionMode.Byte, PipeOptions.Asynchronous))
                    {
                        var wait = pipe.BeginWaitForConnection(null, null);
                        Run("subscribe-pipe " + name, 5000);
                        if (!wait.AsyncWaitHandle.WaitOne(1000)) continue;
                        pipe.EndWaitForConnection(wait);
                        connected = true;
                        var reader = new StreamReader(pipe, Encoding.UTF8);
                        string line;
                        while ((line = reader.ReadLine()) != null) if (line.Length > 0) Publish(Parse(line));
                    }
                }
                catch (Exception x) { Desktop.Log(x); Thread.Sleep(2000); }
            }
        }
        void Publish(TilingState s) { Last = s; if (Changed != null) Changed(s); }

        public static TilingState Parse(string json)
        {
            var all = (IDictionary)new JavaScriptSerializer { MaxJsonLength = int.MaxValue, RecursionLimit = 500 }.DeserializeObject(json);
            var state = (IDictionary)all["state"];
            var result = new TilingState { Paused = (bool)state["is_paused"] };
            var monitors = (IDictionary)state["monitors"];
            int focusedScreen = Convert.ToInt32(monitors["focused"]), m = 0;
            foreach (IDictionary monitor in (IEnumerable)monitors["elements"])
            {
                var screen = new ScreenState { Id = Convert.ToInt64(monitor["id"]), HasFocus = m++ == focusedScreen };
                var spaces = (IDictionary)monitor["workspaces"];
                int shown = Convert.ToInt32(spaces["focused"]), n = 0;
                foreach (IDictionary w in (IEnumerable)spaces["elements"])
                {
                    var windows = List(w["containers"]);
                    var floating = List(w["floating_windows"]);
                    var space = new Space { Number = n, Name = w["name"] as string ?? (n + 1).ToString(), Shown = n == shown };
                    space.Empty = windows.Count + floating.Count == 0 && w["monocle_container"] == null && w["maximized_window"] == null;
                    screen.Spaces.Add(space);
                    if (space.Shown) screen.Title = Title(w);
                    n++;
                }
                result.Screens.Add(screen);
            }
            return result;
        }
        static IList List(object ring) { return (IList)((IDictionary)ring)["elements"]; }
        static IDictionary Focused(object ring)
        {
            var list = List(ring);
            int at = Convert.ToInt32(((IDictionary)ring)["focused"]);
            return at < list.Count ? (IDictionary)list[at] : null;
        }
        static string Title(IDictionary w)
        {
            IDictionary window = (IDictionary)w["maximized_window"];
            if (window == null && (w["layer"] as string) == "Floating") window = Focused(w["floating_windows"]);
            if (window == null)
            {
                var c = (IDictionary)w["monocle_container"] ?? Focused(w["containers"]);
                window = c != null ? Focused(c["windows"]) : Focused(w["floating_windows"]);
            }
            return window == null ? "" : window["title"] as string ?? "";
        }
    }

    // ---- Hotkeys ----

    public class Hotkeys
    {
        readonly Action<string> run;
        readonly HwndSource window;
        readonly Dictionary<int, string> actions = new Dictionary<int, string>();
        readonly int taskbarCreated = Native.RegisterWindowMessage("TaskbarCreated");
        public readonly List<string> Problems = new List<string>();
        public event Action Rebuild;

        public Hotkeys(Action<string> run)
        {
            this.run = run;
            // A hidden ordinary window, because message-only windows don't hear about screen changes.
            window = new HwndSource(new HwndSourceParameters("barepane keys") { WindowStyle = unchecked((int)0x80000000), ExtendedWindowStyle = Native.ToolWindow, Width = 0, Height = 0 });
            window.AddHook(Hook);
        }
        IntPtr Hook(IntPtr h, int msg, IntPtr w, IntPtr l, ref bool handled)
        {
            string what;
            if (msg == 0x0312 && actions.TryGetValue(w.ToInt32(), out what)) { handled = true; run(what); }    // WM_HOTKEY
            else if ((msg == 0x007E || msg == taskbarCreated) && Rebuild != null) Rebuild();                  // WM_DISPLAYCHANGE
            return IntPtr.Zero;
        }
        public void Clear() { foreach (int id in actions.Keys) Native.UnregisterHotKey(window.Handle, id); actions.Clear(); }

        public void Load(string file)
        {
            Clear();
            Problems.Clear();
            if (!File.Exists(file)) { Problems.Add("Missing: " + file); return; }
            int line = 0;
            foreach (string raw in File.ReadAllLines(file))
            {
                line++;
                string text = raw.Trim();
                if (text.Length == 0 || text[0] == '#') continue;
                var m = Regex.Match(text, @"^(\S+)\s+(\S.*)$");
                uint mods, key;
                if (!m.Success || !Read(m.Groups[1].Value, out mods, out key)) { Problems.Add("Line " + line + " isn't a key and an action: " + text); continue; }
                string what = m.Groups[2].Value;
                if (!what.StartsWith("resize")) mods |= 0x4000;    // only resizing repeats while held
                int id = actions.Count + 1;
                if (Native.RegisterHotKey(window.Handle, id, mods, key)) actions[id] = what;
                else Problems.Add(m.Groups[1].Value + " is already used by another program");
            }
        }

        static readonly Dictionary<string, Forms.Keys> Names = new Dictionary<string, Forms.Keys> {
            { "enter", Forms.Keys.Return }, { "minus", Forms.Keys.OemMinus }, { "plus", Forms.Keys.Oemplus }, { "comma", Forms.Keys.Oemcomma },
            { "period", Forms.Keys.OemPeriod }, { "backspace", Forms.Keys.Back }, { "printscreen", Forms.Keys.PrintScreen } };

        public static bool Read(string text, out uint mods, out uint key)
        {
            mods = 0; key = 0;
            var parts = text.ToLowerInvariant().Split('+');
            for (int i = 0; i < parts.Length - 1; i++)
            {
                if (parts[i] == "alt") mods |= 1;
                else if (parts[i] == "ctrl") mods |= 2;
                else if (parts[i] == "shift") mods |= 4;
                else if (parts[i] == "win") mods |= 8;
                else return false;
            }
            string name = parts[parts.Length - 1];
            Forms.Keys k;
            if (name.Length == 1 && char.IsLetterOrDigit(name[0]) && name[0] < 128) key = char.ToUpperInvariant(name[0]);
            else if (Names.TryGetValue(name, out k)) key = (uint)k;
            else if (name.Length > 1 && char.IsLetter(name[0]) && Enum.TryParse(name, true, out k)) key = (uint)k;
            return key != 0 && key < 256 && mods != 0;
        }
    }

    // ---- Bar ----

    public class Reading { public int Cpu, Memory; public int? Battery; public bool Offline; }

    public class Stats
    {
        long idle, total;
        public Reading Read()
        {
            var r = new Reading();
            long i, k, u;
            if (Native.GetSystemTimes(out i, out k, out u))    // kernel time includes idle time
            {
                long all = k + u, spent = all - total;
                if (total != 0 && spent > 0) r.Cpu = (int)Math.Round(100.0 * (spent - (i - idle)) / spent);
                idle = i; total = all;
            }
            var m = new Native.MEMORYSTATUSEX { Length = 64 };
            if (Native.GlobalMemoryStatusEx(ref m)) r.Memory = (int)m.Load;
            var power = Forms.SystemInformation.PowerStatus;
            if ((power.BatteryChargeStatus & (Forms.BatteryChargeStatus.NoSystemBattery | Forms.BatteryChargeStatus.Unknown)) == 0) r.Battery = (int)Math.Round(power.BatteryLifePercent * 100);
            r.Offline = !NetworkInterface.GetIsNetworkAvailable();
            return r;
        }
    }

    public class Bar : Window
    {
        const int Tall = 30;
        readonly Native.Screen screen;
        readonly Action<string> run;
        readonly Action stale;
        readonly StackPanel spaces = new StackPanel { Orientation = Orientation.Horizontal };
        readonly TextBlock title = new TextBlock { TextTrimming = TextTrimming.CharacterEllipsis, VerticalAlignment = VerticalAlignment.Center, Margin = new Thickness(12, 0, 12, 0), Foreground = Look.Dim };
        readonly TextBlock numbers = new TextBlock(), clock = new TextBlock();
        readonly Button problem;
        IntPtr handle;
        bool docked;

        public Bar(Native.Screen screen, Action<string> run, Action stale)
        {
            this.screen = screen;
            this.run = run;
            this.stale = stale;
            Title = "barepane bar";
            WindowStyle = WindowStyle.None; ResizeMode = ResizeMode.NoResize; ShowInTaskbar = false; ShowActivated = false;
            WindowStartupLocation = WindowStartupLocation.Manual; Height = Tall; Width = 800;
            Resources = Look.Styles;
            Look.Apply(this);

            var left = new StackPanel { Orientation = Orientation.Horizontal };
            left.Children.Add(Press(new TextBlock { Text = "bp", FontWeight = FontWeights.Bold }, "Open the launcher (Alt+Space)", () => run("launcher")));
            left.Children.Add(spaces);

            var right = new StackPanel { Orientation = Orientation.Horizontal };
            problem = Press(new TextBlock { Text = "Hotkey problem", Foreground = Look.Warn }, "", () => run("run notepad \"" + Path.Combine(Desktop.Settings, "keys.txt") + "\""));
            problem.Visibility = Visibility.Collapsed;
            right.Children.Add(problem);
            right.Children.Add(Press(numbers, "Open Task Manager", () => run("run taskmgr")));
            right.Children.Add(Press(Look.Icon("\uE70E"), "Show tray icons", () => Native.WinKey('B')));
            right.Children.Add(Press(Look.Icon("\uE767"), "Sound, network and quick settings", () => Native.WinKey('A')));
            right.Children.Add(Press(clock, "Calendar and notifications", () => Native.WinKey('N')));

            var row = new Grid();
            row.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
            row.ColumnDefinitions.Add(new ColumnDefinition());
            row.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
            Grid.SetColumn(title, 1); Grid.SetColumn(right, 2);
            row.Children.Add(left); row.Children.Add(title); row.Children.Add(right);
            Content = row;

            SourceInitialized += (s, e) => Dock();
            Closed += (s, e) => Undock();
        }

        static Button Press(UIElement content, string says, Action click)
        {
            var b = new Button { Content = content, ToolTip = says };
            AutomationProperties.SetName(b, says);
            b.Click += (s, e) => click();
            return b;
        }

        public void ShowState(TilingState s)
        {
            spaces.Children.Clear();
            title.Text = "";
            if (s == null)
            {
                spaces.Children.Add(Press(new TextBlock { Text = "Start tiling" }, "Start komorebi", () => run("tiling")));
                return;
            }
            var mine = s.Screens.FirstOrDefault(x => x.Id == screen.Handle.ToInt64());
            if (mine == null) return;
            foreach (var w in mine.Spaces.Where(x => x.Shown || !x.Empty))
            {
                int number = w.Number;
                int at = s.Screens.IndexOf(mine);
                var b = Press(new TextBlock { Text = w.Name }, "Workspace " + w.Name, () => run("focus-monitor-workspace " + at + " " + number));
                b.MinWidth = 28;
                if (w.Shown) b.Background = mine.HasFocus ? Look.Accent : Look.Quiet;
                spaces.Children.Add(b);
            }
            if (s.Paused) spaces.Children.Add(Press(new TextBlock { Text = "Paused", Foreground = Look.Warn }, "Tiling is paused. Click to continue", () => run("toggle-pause")));
            title.Text = mine.Title;
        }

        public void ShowStats(Reading r)
        {
            string text = "CPU " + r.Cpu + "%   RAM " + r.Memory + "%";
            if (r.Battery != null) text += "   BAT " + r.Battery + "%";
            if (r.Offline) text += "   Offline";
            numbers.Text = text;
            clock.Text = DateTime.Now.ToString("ddd d MMM") + "   " + DateTime.Now.ToShortTimeString();
        }

        public void ShowProblems(List<string> list)
        {
            problem.Visibility = list.Count > 0 ? Visibility.Visible : Visibility.Collapsed;
            problem.ToolTip = string.Join("\n", list.ToArray()) + "\n\nClick to open keys.txt. Alt+Shift+R loads it again.";
        }

        // Reserves the top of the screen, the way the taskbar does, so other windows stay below it.
        void Dock()
        {
            var source = (HwndSource)PresentationSource.FromVisual(this);
            handle = source.Handle;
            Native.SetWindowLong(handle, -20, Native.GetWindowLong(handle, -20) | Native.ToolWindow | Native.NoActivate);
            source.AddHook(Hook);
            var d = Data();
            docked = Native.SHAppBarMessage(0, ref d) != IntPtr.Zero;    // ABM_NEW; fails if Explorer isn't up yet
            Place();
            // Moving to its own screen can cause this too. Anything else means the scaling setting changed.
            DpiChanged += (s, e) => { if ((int)Math.Round(e.NewDpi.PixelsPerInchX) == screen.Dpi) Dispatcher.BeginInvoke(new Action(Place)); else stale(); };
        }
        void Place()
        {
            int tall = (int)Math.Round(Tall * screen.Dpi / 96.0);
            var d = Data();
            d.Edge = 1;    // top
            d.Area = screen.Area;
            d.Area.Bottom = d.Area.Top + tall;
            if (docked)
            {
                Native.SHAppBarMessage(2, ref d);    // ABM_QUERYPOS
                d.Area.Bottom = d.Area.Top + tall;
                Native.SHAppBarMessage(3, ref d);    // ABM_SETPOS
            }
            Native.SetWindowPos(handle, IntPtr.Zero, d.Area.Left, d.Area.Top, d.Area.Right - d.Area.Left, tall, 0x0014);    // no z-order change, no activation
        }
        void Undock() { if (docked) { docked = false; var d = Data(); Native.SHAppBarMessage(1, ref d); } }
        Native.APPBARDATA Data() { return new Native.APPBARDATA { Size = Marshal.SizeOf(typeof(Native.APPBARDATA)), Window = handle, Message = 0x8001 }; }
        IntPtr Hook(IntPtr h, int msg, IntPtr w, IntPtr l, ref bool handled)
        {
            if (msg == 0x8001 && w.ToInt32() == 1) Place();    // ABN_POSCHANGED
            return IntPtr.Zero;
        }
    }

    // ---- Launcher ----

    public class Entry { public string Name, Target; public bool Typed; public override string ToString() { return Name; } }

    public class Launcher : Window
    {
        readonly TextBox box = new TextBox { FontSize = 20, Padding = new Thickness(12, 10, 12, 10), BorderThickness = new Thickness(0), Background = Brushes.Black, Foreground = Look.Text, CaretBrush = Look.Text };
        readonly ListBox list = new ListBox { BorderThickness = new Thickness(0), Background = Brushes.Black, Foreground = Look.Text };
        readonly TextBlock note = new TextBlock { Margin = new Thickness(14, 6, 14, 10), Foreground = Look.Dim, FontSize = 12, TextWrapping = TextWrapping.Wrap };
        const string Help = "Enter opens   Ctrl+Shift+Enter opens as administrator   Esc closes";
        List<Entry> apps = new List<Entry>();

        static readonly Entry[] Power = {
            new Entry { Name = "Lock", Target = "lock" }, new Entry { Name = "Sleep", Target = "sleep" }, new Entry { Name = "Sign out", Target = "/l" },
            new Entry { Name = "Restart", Target = "/r /t 0" }, new Entry { Name = "Shut down", Target = "/s /t 0" } };

        public Launcher()
        {
            Title = "barepane launcher";
            WindowStyle = WindowStyle.None; ResizeMode = ResizeMode.NoResize; ShowInTaskbar = false; Topmost = true;
            WindowStartupLocation = WindowStartupLocation.Manual; Width = 620; SizeToContent = SizeToContent.Height;
            Resources = Look.Styles;
            Look.Apply(this);
            AutomationProperties.SetName(box, "Search apps or type a command");
            AutomationProperties.SetName(list, "Results");
            ScrollViewer.SetHorizontalScrollBarVisibility(list, ScrollBarVisibility.Disabled);
            var stack = new StackPanel();
            stack.Children.Add(box); stack.Children.Add(list); stack.Children.Add(note);
            Content = new Border { BorderBrush = Look.Accent, BorderThickness = new Thickness(1), Child = stack };

            box.TextChanged += (s, e) => Search();
            PreviewKeyDown += OnKey;
            list.PreviewMouseLeftButtonUp += (s, e) => { if (ItemsControl.ContainerFromElement(list, (DependencyObject)e.OriginalSource) != null) Choose(false); };
            Deactivated += (s, e) => Hide();
            SourceInitialized += (s, e) => { var h = new WindowInteropHelper(this).Handle; Native.SetWindowLong(h, -20, Native.GetWindowLong(h, -20) | Native.ToolWindow); };
            LoadApps();
        }

        public void Toggle()
        {
            if (IsVisible) { Hide(); return; }
            LoadApps();    // new apps show up the next time
            box.Text = "";
            Search();
            var screen = Native.ScreenAtMouse();
            double scale = screen.Dpi / 96.0;
            Show();
            Native.SetWindowPos(new WindowInteropHelper(this).Handle, IntPtr.Zero, screen.Area.Left + (int)((screen.Area.Right - screen.Area.Left - Width * scale) / 2),
                screen.Area.Top + (screen.Area.Bottom - screen.Area.Top) / 5, 0, 0, 0x0005);    // keep size and z-order
            Activate();
            box.Focus();
        }

        // Everything in the Start menu, read in the background.
        void LoadApps()
        {
            var t = new Thread(() =>
            {
                try { var found = FindApps(); Dispatcher.BeginInvoke(new Action(() => { apps = found; if (IsVisible) Search(); })); }
                catch (Exception x) { Desktop.Log(x); }
            }) { IsBackground = true };
            t.SetApartmentState(ApartmentState.STA);
            t.Start();
        }
        public static List<Entry> FindApps()
        {
            var found = new List<Entry>();
            dynamic shell = Activator.CreateInstance(Type.GetTypeFromProgID("Shell.Application"));
            foreach (dynamic i in shell.NameSpace("shell:AppsFolder").Items())
            {
                string name = i.Name, path = i.Path;
                if (string.IsNullOrEmpty(name) || string.IsNullOrEmpty(path) || path.StartsWith("http", StringComparison.OrdinalIgnoreCase) || name.StartsWith("Uninstall", StringComparison.OrdinalIgnoreCase)) continue;
                found.Add(new Entry { Name = name, Target = @"shell:AppsFolder\" + path });
            }
            return found;
        }

        // Lower is better, -1 is no match.
        public static int Score(string name, string typed)
        {
            int at = name.IndexOf(typed, StringComparison.CurrentCultureIgnoreCase);
            if (at == 0) return name.Length == typed.Length ? 0 : 1;
            if (at > 0)
            {
                for (int i = at; i > 0; i = name.IndexOf(typed, i + 1, StringComparison.CurrentCultureIgnoreCase)) if (!char.IsLetterOrDigit(name[i - 1])) return 2;
                return 3;
            }
            int next = 0;    // letters in order: "vsc" finds Visual Studio Code
            foreach (char c in name) if (next < typed.Length && char.ToUpperInvariant(c) == char.ToUpperInvariant(typed[next])) next++;
            return next == typed.Length ? 4 : -1;
        }
        public static List<Entry> Find(List<Entry> apps, string typed)
        {
            typed = typed.Trim();
            if (typed.Length == 0) return new List<Entry>();
            var found = apps.Select(a => new { App = a, Score = Score(a.Name, typed) }).Where(x => x.Score >= 0)
                .OrderBy(x => x.Score).ThenBy(x => x.App.Name.Length).ThenBy(x => x.App.Name).Take(7).ToList();
            var all = found.Select(x => x.App).ToList();
            // Four letters, and below apps that start the same way, so a quick "re" or "sign" and Enter can't restart the PC or sign you out.
            if (typed.Length >= 4) all.InsertRange(found.Count(x => x.Score <= 1), Power.Where(p => p.Name.StartsWith(typed, StringComparison.CurrentCultureIgnoreCase)));
            all.Add(new Entry { Name = "Run: " + typed, Target = typed, Typed = true });
            return all;
        }
        void Search()
        {
            note.Text = Help;
            list.ItemsSource = Find(apps, box.Text);
            list.SelectedIndex = 0;
        }

        void OnKey(object sender, KeyEventArgs e)
        {
            if (e.Key == Key.Escape) Hide();
            else if (e.Key == Key.Enter) Choose((Keyboard.Modifiers & (ModifierKeys.Control | ModifierKeys.Shift)) == (ModifierKeys.Control | ModifierKeys.Shift));
            else if (e.Key == Key.Down) Move(1);
            else if (e.Key == Key.Up) Move(-1);
            else return;
            e.Handled = true;
        }
        void Move(int by)
        {
            if (list.Items.Count == 0) return;
            list.SelectedIndex = (list.SelectedIndex + by + list.Items.Count) % list.Items.Count;
            list.ScrollIntoView(list.SelectedItem);
        }
        void Choose(bool admin)
        {
            var e = list.SelectedItem as Entry;
            if (e == null) return;
            try
            {
                if (e.Typed) Desktop.Start(e.Target, admin);
                else if (!Power.Contains(e)) Desktop.Open(e.Target, "", admin);
                else if (e.Target == "lock") Native.LockWorkStation();
                else if (e.Target == "sleep") Forms.Application.SetSuspendState(Forms.PowerState.Suspend, false, false);
                else using (Process.Start(new ProcessStartInfo("shutdown.exe", e.Target) { UseShellExecute = false, CreateNoWindow = true })) { }
                Hide();
            }
            catch (System.ComponentModel.Win32Exception x) { note.Text = x.Message; }    // not found, or you said no to the admin prompt
        }
    }

    // ---- Look ----

    public static class Look
    {
        public static readonly Brush Text = Paint("#F3F3F3"), Dim = Paint("#B0B0B0"), Accent = Paint("#0067B8"), Quiet = Paint("#3A3A3A"), Warn = Paint("#FFC83D");
        public static readonly ResourceDictionary Styles = (ResourceDictionary)XamlReader.Parse(@"
<ResourceDictionary xmlns='http://schemas.microsoft.com/winfx/2006/xaml/presentation' xmlns:x='http://schemas.microsoft.com/winfx/2006/xaml'>
  <Style TargetType='Button'>
    <Setter Property='Background' Value='Transparent'/><Setter Property='Foreground' Value='#F3F3F3'/><Setter Property='Focusable' Value='False'/>
    <Setter Property='Template'><Setter.Value><ControlTemplate TargetType='Button'>
      <Grid><Border Background='{TemplateBinding Background}'/><Border x:Name='over' Background='#FFFFFF' Opacity='0'/>
        <ContentPresenter Margin='10,0' HorizontalAlignment='Center' VerticalAlignment='Center'/></Grid>
      <ControlTemplate.Triggers><Trigger Property='IsMouseOver' Value='True'><Setter TargetName='over' Property='Opacity' Value='0.15'/></Trigger></ControlTemplate.Triggers>
    </ControlTemplate></Setter.Value></Setter>
  </Style>
  <Style TargetType='ListBoxItem'>
    <Setter Property='Focusable' Value='False'/>
    <Setter Property='Template'><Setter.Value><ControlTemplate TargetType='ListBoxItem'>
      <Border x:Name='row' Background='Transparent' Padding='12,7'><ContentPresenter/></Border>
      <ControlTemplate.Triggers>
        <Trigger Property='IsMouseOver' Value='True'><Setter TargetName='row' Property='Background' Value='#1F1F1F'/></Trigger>
        <Trigger Property='IsSelected' Value='True'><Setter TargetName='row' Property='Background' Value='#0067B8'/></Trigger>
      </ControlTemplate.Triggers>
    </ControlTemplate></Setter.Value></Setter>
  </Style>
  <Style TargetType='ToolTip'><Setter Property='Background' Value='#1F1F1F'/><Setter Property='Foreground' Value='#F3F3F3'/><Setter Property='BorderBrush' Value='#3A3A3A'/></Style>
</ResourceDictionary>");
        static Brush Paint(string c) { var b = (Brush)new BrushConverter().ConvertFromString(c); b.Freeze(); return b; }
        public static void Apply(Window w)
        {
            w.Background = Brushes.Black; w.Foreground = Text; w.FontFamily = new FontFamily("Segoe UI"); w.FontSize = 13; w.UseLayoutRounding = true;
            TextOptions.SetTextFormattingMode(w, TextFormattingMode.Display);
        }
        public static TextBlock Icon(string glyph) { return new TextBlock { Text = glyph, FontFamily = new FontFamily("Segoe Fluent Icons"), FontSize = 14 }; }
    }

    // ---- Windows ----

    public static class Native
    {
        public const int ToolWindow = 0x80, NoActivate = 0x08000000;
        [StructLayout(LayoutKind.Sequential)] public struct RECT { public int Left, Top, Right, Bottom; }
        [StructLayout(LayoutKind.Sequential)] public struct POINT { public int X, Y; }
        [StructLayout(LayoutKind.Sequential)] public struct APPBARDATA { public int Size; public IntPtr Window; public int Message, Edge; public RECT Area; public IntPtr Param; }
        [StructLayout(LayoutKind.Sequential)] public struct MEMORYSTATUSEX { public uint Length, Load; public ulong A, B, C, D, E, F, G; }
        // INPUT for a key press, 64-bit layout.
        [StructLayout(LayoutKind.Explicit, Size = 40)] struct KEYINPUT { [FieldOffset(0)] public int Type; [FieldOffset(8)] public ushort Key; [FieldOffset(12)] public int Flags; }
        delegate bool MonitorProc(IntPtr m, IntPtr dc, ref RECT area, IntPtr data);

        [DllImport("user32.dll")] static extern bool EnumDisplayMonitors(IntPtr dc, IntPtr clip, MonitorProc each, IntPtr data);
        [DllImport("user32.dll")] static extern bool GetCursorPos(out POINT p);
        [DllImport("user32.dll", SetLastError = true)] static extern uint SendInput(uint n, KEYINPUT[] keys, int size);
        [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern IntPtr FindWindow(string cls, string name);
        [DllImport("shcore.dll")] static extern int GetDpiForMonitor(IntPtr m, int type, out int x, out int y);
        [DllImport("shell32.dll")] public static extern IntPtr SHAppBarMessage(int msg, ref APPBARDATA d);
        [DllImport("user32.dll")] public static extern bool SetWindowPos(IntPtr h, IntPtr after, int x, int y, int w, int t, int flags);
        [DllImport("user32.dll")] public static extern int GetWindowLong(IntPtr h, int index);
        [DllImport("user32.dll")] public static extern int SetWindowLong(IntPtr h, int index, int value);
        [DllImport("user32.dll")] public static extern bool RegisterHotKey(IntPtr h, int id, uint mods, uint key);
        [DllImport("user32.dll")] public static extern bool UnregisterHotKey(IntPtr h, int id);
        [DllImport("user32.dll", CharSet = CharSet.Unicode)] public static extern int RegisterWindowMessage(string name);
        [DllImport("user32.dll")] public static extern bool LockWorkStation();
        [DllImport("kernel32.dll")] public static extern bool GetSystemTimes(out long idle, out long kernel, out long user);
        [DllImport("kernel32.dll")] public static extern bool GlobalMemoryStatusEx(ref MEMORYSTATUSEX m);

        public class Screen { public IntPtr Handle; public RECT Area; public int Dpi = 96; }
        public static List<Screen> Monitors()
        {
            var all = new List<Screen>();
            MonitorProc each = (IntPtr m, IntPtr dc, ref RECT area, IntPtr data) =>
            {
                int x, y;
                var s = new Screen { Handle = m, Area = area };
                if (GetDpiForMonitor(m, 0, out x, out y) == 0) s.Dpi = x;
                all.Add(s);
                return true;
            };
            EnumDisplayMonitors(IntPtr.Zero, IntPtr.Zero, each, IntPtr.Zero);
            return all;
        }
        public static Screen ScreenAtMouse()
        {
            POINT p;
            GetCursorPos(out p);
            var all = Monitors();
            return all.FirstOrDefault(s => p.X >= s.Area.Left && p.X < s.Area.Right && p.Y >= s.Area.Top && p.Y < s.Area.Bottom) ?? all[0];
        }
        // Auto-hide rather than gone: touch the bottom of the screen and it's there.
        public static void HideTaskbar(bool hide)
        {
            var d = new APPBARDATA { Size = Marshal.SizeOf(typeof(APPBARDATA)), Window = FindWindow("Shell_TrayWnd", null), Param = new IntPtr(hide ? 1 : 2) };
            if (d.Window != IntPtr.Zero) SHAppBarMessage(10, ref d);    // ABM_SETSTATE
        }
        // Presses Win and a letter, for the Windows panels that have no other way in.
        public static void WinKey(char letter)
        {
            var k = new KEYINPUT[4];
            for (int i = 0; i < 4; i++) { k[i].Type = 1; k[i].Key = (ushort)(i == 0 || i == 3 ? 0x5B : letter); k[i].Flags = i > 1 ? 2 : 0; }
            SendInput(4, k, Marshal.SizeOf(typeof(KEYINPUT)));
        }
    }
}
