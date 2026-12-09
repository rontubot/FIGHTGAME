using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.Drawing.Text;
using System.Globalization;
using System.IO;
using System.IO.Compression;
using System.Net;
using System.Reflection;
using System.Runtime.InteropServices;
using System.Text;
using System.Threading;
using System.Web.Script.Serialization;
using System.Windows.Forms;

namespace TheLastManStandingLauncher
{
    public class LauncherConfig
    {
        public string Resolution = "1920x1080";
        public string WindowMode = "fullscreen"; // fullscreen, borderless, windowed
        public int Quality = 2;                  // 0 = Rendimiento, 1 = Equilibrado, 2 = Alto
    }

    public class LocalVersionInfo
    {
        public string commit = "";
        public string short_commit = "";
        public string built_at = "";
        public string message = "";
        public string exe = "TheLastManStanding.exe";
    }

    public class CommitEntry
    {
        public string Sha = "";
        public string ShortSha = "";
        public string Message = "";
        public DateTime DateLocal = DateTime.MinValue;
    }

    public class RemoteCheckResult
    {
        public bool OnlineOk = false;
        public string ErrorText = "";
        public string MainCommitSha = "";
        public string MainCommitShort = "";
        public string MainCommitMessage = "";
        public DateTime MainCommitDate = DateTime.MinValue;
        public List<CommitEntry> RecentCommits = new List<CommitEntry>();
        public string ReleaseCommitSha = "";
        public string ReleaseCommitShort = "";
        public string ZipDownloadUrl = "";
        public long ZipSizeBytes = 0;
        public bool HasReleaseAsset = false;
    }

    internal static class DrawUtil
    {
        public static GraphicsPath RoundedRect(Rectangle bounds, int radius)
        {
            GraphicsPath path = new GraphicsPath();
            int d = radius * 2;
            if (radius <= 0)
            {
                path.AddRectangle(bounds);
                return path;
            }
            path.AddArc(bounds.X, bounds.Y, d, d, 180, 90);
            path.AddArc(bounds.Right - d, bounds.Y, d, d, 270, 90);
            path.AddArc(bounds.Right - d, bounds.Bottom - d, d, d, 0, 90);
            path.AddArc(bounds.X, bounds.Bottom - d, d, d, 90, 90);
            path.CloseFigure();
            return path;
        }
    }

    public class GamePillButton : Control
    {
        public bool Selected = false;
        public bool IsPrimary = false;
        public bool IsDanger = false;
        public int CornerRadius = 6;
        private bool _hover = false;
        private bool _pressed = false;

        public GamePillButton()
        {
            SetStyle(ControlStyles.AllPaintingInWmPaint | ControlStyles.UserPaint | ControlStyles.OptimizedDoubleBuffer | ControlStyles.ResizeRedraw | ControlStyles.SupportsTransparentBackColor, true);
            BackColor = Color.Transparent;
            Cursor = Cursors.Hand;
            Font = new Font("Segoe UI Semibold", 8.8F, FontStyle.Regular);
        }

        protected override void OnMouseEnter(EventArgs e) { base.OnMouseEnter(e); _hover = true; Invalidate(); }
        protected override void OnMouseLeave(EventArgs e) { base.OnMouseLeave(e); _hover = false; _pressed = false; Invalidate(); }
        protected override void OnMouseDown(MouseEventArgs e) { base.OnMouseDown(e); if (e.Button == MouseButtons.Left) { _pressed = true; Invalidate(); } }
        protected override void OnMouseUp(MouseEventArgs e) { base.OnMouseUp(e); _pressed = false; Invalidate(); }

        protected override void OnPaint(PaintEventArgs e)
        {
            Graphics g = e.Graphics;
            g.SmoothingMode = SmoothingMode.AntiAlias;
            g.TextRenderingHint = TextRenderingHint.ClearTypeGridFit;

            Rectangle r = new Rectangle(1, 1, Width - 3, Height - 3);
            using (GraphicsPath path = DrawUtil.RoundedRect(r, CornerRadius))
            {
                if (IsPrimary)
                {
                    Color c1, c2, border, txt;
                    if (!Enabled)
                    {
                        c1 = Color.FromArgb(24, 32, 36);
                        c2 = Color.FromArgb(18, 24, 28);
                        border = Color.FromArgb(52, 64, 70);
                        txt = Color.FromArgb(124, 138, 146);
                    }
                    else if (_pressed)
                    {
                        c1 = Color.FromArgb(12, 132, 68);
                        c2 = Color.FromArgb(10, 102, 54);
                        border = Color.FromArgb(90, 255, 162);
                        txt = Color.White;
                    }
                    else if (_hover)
                    {
                        c1 = Color.FromArgb(28, 224, 118);
                        c2 = Color.FromArgb(16, 168, 86);
                        border = Color.FromArgb(148, 255, 194);
                        txt = Color.FromArgb(5, 18, 11);
                    }
                    else
                    {
                        c1 = Color.FromArgb(22, 198, 102);
                        c2 = Color.FromArgb(14, 144, 74);
                        border = Color.FromArgb(88, 246, 156);
                        txt = Color.FromArgb(6, 20, 12);
                    }

                    using (LinearGradientBrush lgb = new LinearGradientBrush(r, c1, c2, LinearGradientMode.Vertical))
                    {
                        g.FillPath(lgb, path);
                    }
                    // Sutil brillo superior tipo botón AAA
                    if (Enabled)
                    {
                        Rectangle hi = new Rectangle(r.X + 4, r.Y + 1, r.Width - 8, 2);
                        using (SolidBrush hb = new SolidBrush(Color.FromArgb(90, 255, 255, 255)))
                        {
                            g.FillRectangle(hb, hi);
                        }
                    }
                    using (Pen bp = new Pen(border, 1.4f))
                    {
                        g.DrawPath(bp, path);
                    }
                    TextRenderer.DrawText(g, Text, Font, ClientRectangle, txt, TextFormatFlags.HorizontalCenter | TextFormatFlags.VerticalCenter | TextFormatFlags.EndEllipsis);
                }
                else if (IsDanger)
                {
                    Color bg = !Enabled ? Color.FromArgb(110, 24, 24, 28)
                        : (_hover ? Color.FromArgb(200, 122, 24, 34) : Color.FromArgb(150, 48, 16, 22));
                    Color border = !Enabled ? Color.FromArgb(64, 52, 56)
                        : (_hover ? Color.FromArgb(245, 90, 100) : Color.FromArgb(148, 48, 58));
                    Color txt = !Enabled ? Color.FromArgb(120, 110, 114)
                        : (_hover ? Color.White : Color.FromArgb(236, 148, 154));

                    using (SolidBrush br = new SolidBrush(bg)) g.FillPath(br, path);
                    using (Pen bp = new Pen(border, 1.15f)) g.DrawPath(bp, path);
                    TextRenderer.DrawText(g, Text, Font, ClientRectangle, txt, TextFormatFlags.HorizontalCenter | TextFormatFlags.VerticalCenter | TextFormatFlags.EndEllipsis);
                }
                else
                {
                    Color bg, border, txt;
                    if (!Enabled)
                    {
                        bg = Color.FromArgb(130, 16, 22, 28);
                        border = Color.FromArgb(38, 48, 56);
                        txt = Color.FromArgb(100, 114, 124);
                    }
                    else if (Selected)
                    {
                        bg = _hover ? Color.FromArgb(220, 18, 66, 42) : Color.FromArgb(210, 14, 52, 34);
                        border = Color.FromArgb(38, 232, 126);
                        txt = Color.FromArgb(236, 255, 244);
                    }
                    else
                    {
                        bg = _hover ? Color.FromArgb(195, 24, 34, 44) : Color.FromArgb(165, 14, 20, 28);
                        border = _hover ? Color.FromArgb(72, 118, 96) : Color.FromArgb(40, 54, 66);
                        txt = _hover ? Color.FromArgb(232, 244, 238) : Color.FromArgb(168, 184, 194);
                    }
                    using (SolidBrush br = new SolidBrush(bg)) g.FillPath(br, path);
                    using (Pen bp = new Pen(border, Selected ? 1.5f : 1.1f)) g.DrawPath(bp, path);
                    TextRenderer.DrawText(g, Text, Font, ClientRectangle, txt, TextFormatFlags.HorizontalCenter | TextFormatFlags.VerticalCenter | TextFormatFlags.EndEllipsis);
                }
            }
        }
    }

    public class SlimProgressBar : Control
    {
        private float _value = 0f;
        public float Value
        {
            get { return _value; }
            set
            {
                float c = value;
                if (c < 0f) c = 0f;
                if (c > 100f) c = 100f;
                _value = c;
                Invalidate();
            }
        }

        public SlimProgressBar()
        {
            SetStyle(ControlStyles.AllPaintingInWmPaint | ControlStyles.UserPaint | ControlStyles.OptimizedDoubleBuffer | ControlStyles.ResizeRedraw | ControlStyles.SupportsTransparentBackColor, true);
            BackColor = Color.Transparent;
        }

        protected override void OnPaint(PaintEventArgs e)
        {
            Graphics g = e.Graphics;
            g.SmoothingMode = SmoothingMode.AntiAlias;
            Rectangle r = new Rectangle(0, 0, Width - 1, Height - 1);
            using (GraphicsPath track = DrawUtil.RoundedRect(r, Height / 2))
            {
                using (SolidBrush bg = new SolidBrush(Color.FromArgb(180, 16, 24, 32)))
                {
                    g.FillPath(bg, track);
                }
                int fw = (int)((Width - 2) * (_value / 100f));
                if (fw > 4)
                {
                    Rectangle fr = new Rectangle(1, 1, fw, Height - 3);
                    using (GraphicsPath fp = DrawUtil.RoundedRect(fr, Math.Max(2, (Height - 2) / 2)))
                    using (LinearGradientBrush lgb = new LinearGradientBrush(fr, Color.FromArgb(18, 178, 92), Color.FromArgb(62, 248, 148), LinearGradientMode.Horizontal))
                    {
                        g.FillPath(lgb, fp);
                    }
                }
                using (Pen bp = new Pen(Color.FromArgb(46, 74, 62), 1.0f))
                {
                    g.DrawPath(bp, track);
                }
            }
        }
    }

    public class ChangelogFeedControl : Control
    {
        public List<CommitEntry> Commits = new List<CommitEntry>();
        public string InstalledCommitSha = "";
        public string EmptyMessage = "Conectando con GitHub para obtener novedades...";
        private int _scrollOffset = 0;

        public ChangelogFeedControl()
        {
            SetStyle(ControlStyles.AllPaintingInWmPaint | ControlStyles.UserPaint | ControlStyles.OptimizedDoubleBuffer | ControlStyles.ResizeRedraw | ControlStyles.SupportsTransparentBackColor, true);
            BackColor = Color.Transparent;
        }

        protected override void OnMouseWheel(MouseEventArgs e)
        {
            base.OnMouseWheel(e);
            int maxScroll = Math.Max(0, Commits.Count * 54 - Height + 8);
            _scrollOffset -= e.Delta / 3;
            if (_scrollOffset < 0) _scrollOffset = 0;
            if (_scrollOffset > maxScroll) _scrollOffset = maxScroll;
            Invalidate();
        }

        protected override void OnPaint(PaintEventArgs e)
        {
            Graphics g = e.Graphics;
            g.SmoothingMode = SmoothingMode.AntiAlias;
            g.TextRenderingHint = TextRenderingHint.ClearTypeGridFit;

            if (Commits == null || Commits.Count == 0)
            {
                using (Font f = new Font("Segoe UI", 9.0F, FontStyle.Regular))
                {
                    TextRenderer.DrawText(g, EmptyMessage, f, new Rectangle(8, 14, Width - 16, 40), Color.FromArgb(142, 160, 172), TextFormatFlags.WordBreak);
                }
                return;
            }

            // Línea vertical de timeline
            using (Pen linePen = new Pen(Color.FromArgb(64, 42, 118, 78), 1.5f))
            {
                g.DrawLine(linePen, 11, 14, 11, Height - 10);
            }

            int y = 6 - _scrollOffset;
            bool passedInstalled = false;

            using (Font fDate = new Font("Segoe UI Semibold", 8.0F, FontStyle.Regular))
            using (Font fSha = new Font("Consolas", 8.0F, FontStyle.Bold))
            using (Font fMsg = new Font("Segoe UI", 9.0F, FontStyle.Regular))
            using (Font fBadge = new Font("Segoe UI", 7.0F, FontStyle.Bold))
            {
                for (int i = 0; i < Commits.Count; i++)
                {
                    CommitEntry c = Commits[i];
                    bool isInstalled = !string.IsNullOrEmpty(InstalledCommitSha) &&
                        string.Equals(c.Sha, InstalledCommitSha, StringComparison.OrdinalIgnoreCase);
                    bool isNew = !string.IsNullOrEmpty(InstalledCommitSha) && !passedInstalled && !isInstalled;
                    if (isInstalled) passedInstalled = true;

                    if (y + 52 >= 0 && y < Height)
                    {
                        Color dotCol = (i == 0)
                            ? Color.FromArgb(38, 240, 130)
                            : (isInstalled ? Color.FromArgb(62, 200, 255) : Color.FromArgb(72, 102, 92));

                        // Nodo del timeline
                        using (SolidBrush db = new SolidBrush(dotCol))
                        {
                            g.FillEllipse(db, 7, y + 6, 9, 9);
                        }

                        // Fecha + hash + badge (espaciado limpio incluso en DPI 125%-150%)
                        string dateText = (c.DateLocal != DateTime.MinValue)
                            ? c.DateLocal.ToString("dd MMM · HH:mm", CultureInfo.GetCultureInfo("es-ES"))
                            : "Reciente";

                        TextRenderer.DrawText(g, dateText, fDate, new Rectangle(24, y + 2, 132, 18), Color.FromArgb(144, 166, 178), TextFormatFlags.Left | TextFormatFlags.VerticalCenter);

                        Rectangle shaRect = new Rectangle(160, y + 2, 78, 18);
                        using (GraphicsPath sp = DrawUtil.RoundedRect(shaRect, 4))
                        using (SolidBrush sb = new SolidBrush(Color.FromArgb(170, 18, 30, 38)))
                        {
                            g.FillPath(sb, sp);
                        }
                        TextRenderer.DrawText(g, "#" + c.ShortSha, fSha, shaRect, Color.FromArgb(96, 224, 162), TextFormatFlags.HorizontalCenter | TextFormatFlags.VerticalCenter);

                        if (isInstalled)
                        {
                            Rectangle bRect = new Rectangle(246, y + 2, 82, 18);
                            using (GraphicsPath bp = DrawUtil.RoundedRect(bRect, 4))
                            using (SolidBrush bb = new SolidBrush(Color.FromArgb(185, 16, 62, 86)))
                            {
                                g.FillPath(bb, bp);
                            }
                            TextRenderer.DrawText(g, "INSTALADO", fBadge, bRect, Color.FromArgb(148, 232, 255), TextFormatFlags.HorizontalCenter | TextFormatFlags.VerticalCenter);
                        }
                        else if (isNew || (i == 0 && string.IsNullOrEmpty(InstalledCommitSha)))
                        {
                            Rectangle bRect = new Rectangle(246, y + 2, 64, 18);
                            using (GraphicsPath bp = DrawUtil.RoundedRect(bRect, 4))
                            using (SolidBrush bb = new SolidBrush(Color.FromArgb(185, 14, 72, 42)))
                            {
                                g.FillPath(bb, bp);
                            }
                            TextRenderer.DrawText(g, "NUEVO", fBadge, bRect, Color.FromArgb(118, 255, 176), TextFormatFlags.HorizontalCenter | TextFormatFlags.VerticalCenter);
                        }

                        // Mensaje del cambio
                        Color msgCol = (i == 0) ? Color.FromArgb(242, 250, 246) : Color.FromArgb(196, 210, 218);
                        TextRenderer.DrawText(
                            g,
                            c.Message,
                            fMsg,
                            new Rectangle(24, y + 21, Width - 32, 26),
                            msgCol,
                            TextFormatFlags.Left | TextFormatFlags.Top | TextFormatFlags.EndEllipsis
                        );

                        // Separador sutil
                        if (i < Commits.Count - 1)
                        {
                            using (Pen div = new Pen(Color.FromArgb(32, 255, 255, 255), 1.0f))
                            {
                                g.DrawLine(div, 24, y + 48, Width - 10, y + 48);
                            }
                        }
                    }
                    y += 54;
                }
            }
        }
    }

    public class MainForm : Form
    {
        private const string REPO_OWNER = "rontubot";
        private const string REPO_NAME = "FIGHTGAME";
        private const string BRANCH_NAME = "main";
        private const string RELEASE_TAG = "latest";
        private const string GAME_EXE_NAME = "TheLastManStanding.exe";
        private const string ZIP_ASSET_NAME = "TheLastManStanding-Windows.zip";
        private const string VERSION_FILE_NAME = "version.json";
        private const string CONFIG_FILE_NAME = "launcher_config.json";

        private string _launcherExePath;
        private string _gameDir;      // %APPDATA%\TheLastManStanding (Roaming)
        private string _configPath;   // %APPDATA%\TheLastManStanding\launcher_config.json
        private string _previewShotPath = "";

        private LauncherConfig _config = new LauncherConfig();
        private LocalVersionInfo _localVersion = null;
        private RemoteCheckResult _remoteResult = null;
        private bool _isBusy = false;

        private Image _backdropImg = null;
        private Image _logoImg = null;

        // UI controls
        private Label _lblVersionBadge;
        private Label _lblLastUpdated;
        private ChangelogFeedControl _changelogFeed;
        private GamePillButton _btnRefresh;

        private List<GamePillButton> _resButtons = new List<GamePillButton>();
        private List<GamePillButton> _modeButtons = new List<GamePillButton>();
        private List<GamePillButton> _qualityButtons = new List<GamePillButton>();
        private Label _lblQualityDesc;

        private Label _lblStatusLine;
        private Label _lblProgressPct;
        private SlimProgressBar _progressBar;
        private GamePillButton _btnPlay;
        private GamePillButton _btnOpenFolder;
        private GamePillButton _btnUninstall;

        [DllImport("user32.dll")]
        private static extern bool ReleaseCapture();
        [DllImport("user32.dll")]
        private static extern IntPtr SendMessage(IntPtr hWnd, int msg, int wParam, int lParam);

        private static readonly string[] RESOLUTIONS = new string[]
        {
            "1280x720",
            "1600x900",
            "1920x1080",
            "2560x1440"
        };

        private static readonly string[] MODE_VALUES = new string[]
        {
            "fullscreen",
            "borderless",
            "windowed"
        };

        private static readonly string[] MODE_LABELS = new string[]
        {
            "COMPLETA",
            "SIN BORDES",
            "VENTANA"
        };

        private static readonly string[] QUALITY_LABELS = new string[]
        {
            "RENDIMIENTO",
            "EQUILIBRADO",
            "ALTO"
        };

        private static readonly string[] QUALITY_DESCS = new string[]
        {
            "Prioriza máximos FPS en equipos ligeros o integrados.",
            "Balance sólido entre iluminación nocturna y fluidez.",
            "Forward+ completo: reflejos SSR, SSAO, niebla y sombras."
        };

        public MainForm(string previewShotPath)
        {
            _previewShotPath = previewShotPath ?? "";
            ServicePointManager.SecurityProtocol = (SecurityProtocolType)3072 | SecurityProtocolType.Tls12;
            ServicePointManager.Expect100Continue = false;

            _launcherExePath = Assembly.GetExecutingAssembly().Location;

            // Almacenamiento limpio en %APPDATA%\TheLastManStanding (Roaming), nunca junto al launcher
            string roaming = Environment.GetFolderPath(Environment.SpecialFolder.ApplicationData);
            _gameDir = Path.Combine(roaming, "TheLastManStanding");
            _configPath = Path.Combine(_gameDir, CONFIG_FILE_NAME);

            _backdropImg = LoadEmbeddedImage("backdrop.jpg");
            _logoImg = LoadEmbeddedImage("logo_clean.png");
            if (_logoImg == null) _logoImg = LoadEmbeddedImage("logo.jpg");

            LoadConfig();
            LoadLocalVersion();
            BuildUI();
            SyncSettingPills();
            ApplyInitialStatusUI();

            Shown += delegate(object sender, EventArgs e)
            {
                StartGitHubCheckAsync();
            };
        }

        private Image LoadEmbeddedImage(string resName)
        {
            try
            {
                Assembly asm = Assembly.GetExecutingAssembly();
                Stream stream = asm.GetManifestResourceStream(resName);
                if (stream != null)
                {
                    return Image.FromStream(stream);
                }
            }
            catch { }
            return null;
        }

        private void BuildUI()
        {
            Text = "THE LAST MAN STANDING";
            FormBorderStyle = FormBorderStyle.None;
            StartPosition = FormStartPosition.CenterScreen;
            ClientSize = new Size(1040, 620);
            BackColor = Color.FromArgb(6, 9, 13);
            ForeColor = Color.FromArgb(236, 245, 240);
            DoubleBuffered = true;

            try { Icon = Icon.ExtractAssociatedIcon(_launcherExePath); } catch { }

            MouseDown += OnDragMouseDown;
            Paint += OnCanvasPaint;

            // Botones superiores de ventana (minimalistas, integrados al fondo)
            Button btnMin = CreateCaptionButton("—", ClientSize.Width - 82);
            btnMin.Click += delegate { WindowState = FormWindowState.Minimized; };
            Controls.Add(btnMin);

            Button btnClose = CreateCaptionButton("✕", ClientSize.Width - 42);
            btnClose.Click += delegate { Close(); };
            btnClose.MouseEnter += delegate { btnClose.BackColor = Color.FromArgb(185, 36, 44); btnClose.ForeColor = Color.White; };
            btnClose.MouseLeave += delegate { btnClose.BackColor = Color.FromArgb(140, 12, 18, 24); btnClose.ForeColor = Color.FromArgb(182, 198, 194); };
            Controls.Add(btnClose);

            // =========================================================================
            // COLUMNA IZQUIERDA: LOGO GRANDE + VERSIÓN + QUÉ HAY DE NUEVO (CHANGELOG)
            // =========================================================================

            // Badge de versión instalada + fecha de actualización (debajo del logo grande pintado en OnCanvasPaint)
            _lblVersionBadge = new Label();
            _lblVersionBadge.BackColor = Color.Transparent;
            _lblVersionBadge.Font = new Font("Segoe UI Semibold", 9.0F, FontStyle.Regular);
            _lblVersionBadge.ForeColor = Color.FromArgb(62, 242, 142);
            _lblVersionBadge.Bounds = new Rectangle(38, 286, 520, 22);
            _lblVersionBadge.Text = "Verificando versión en GitHub...";
            _lblVersionBadge.MouseDown += OnDragMouseDown;
            Controls.Add(_lblVersionBadge);

            _lblLastUpdated = new Label();
            _lblLastUpdated.BackColor = Color.Transparent;
            _lblLastUpdated.Font = new Font("Segoe UI", 8.4F, FontStyle.Regular);
            _lblLastUpdated.ForeColor = Color.FromArgb(152, 174, 184);
            _lblLastUpdated.Bounds = new Rectangle(38, 308, 520, 18);
            _lblLastUpdated.Text = "Almacenado en %APPDATA%\\TheLastManStanding";
            _lblLastUpdated.MouseDown += OnDragMouseDown;
            Controls.Add(_lblLastUpdated);

            // Botón refrescar changelog
            _btnRefresh = new GamePillButton();
            _btnRefresh.Text = "↻ VERIFICAR";
            _btnRefresh.Font = new Font("Segoe UI Semibold", 7.6F, FontStyle.Regular);
            _btnRefresh.Bounds = new Rectangle(456, 344, 110, 24);
            _btnRefresh.CornerRadius = 5;
            _btnRefresh.Click += delegate { if (!_isBusy) StartGitHubCheckAsync(); };
            Controls.Add(_btnRefresh);

            // Feed de novedades de GitHub (Qué se actualizó y cuándo)
            _changelogFeed = new ChangelogFeedControl();
            _changelogFeed.Bounds = new Rectangle(42, 378, 524, 212);
            Controls.Add(_changelogFeed);

            // =========================================================================
            // COLUMNA DERECHA: CONFIGURACIÓN PREVIA + JUGAR + DESINSTALAR
            // =========================================================================
            int rx = 626;
            int rw = 374;

            // 1. Resolución (grid 2x2 de pills modernas)
            AddSectionHeader("RESOLUCIÓN DE VIDEO", rx, 98);
            int resW = (rw - 10) / 2;
            for (int i = 0; i < RESOLUTIONS.Length; i++)
            {
                int col = i % 2;
                int row = i / 2;
                int idx = i;
                GamePillButton rb = new GamePillButton();
                rb.Text = RESOLUTIONS[i].Replace("x", " × ");
                rb.Bounds = new Rectangle(rx + col * (resW + 10), 120 + row * 38, resW, 32);
                rb.Click += delegate
                {
                    if (_isBusy) return;
                    _config.Resolution = RESOLUTIONS[idx];
                    SaveConfig();
                    SyncSettingPills();
                    UpdateReadyStatusLine();
                };
                _resButtons.Add(rb);
                Controls.Add(rb);
            }

            // 2. Modo de pantalla (3 pills en fila)
            AddSectionHeader("MODO DE PANTALLA", rx, 208);
            int modeW = (rw - 16) / 3;
            for (int i = 0; i < MODE_LABELS.Length; i++)
            {
                int idx = i;
                GamePillButton mb = new GamePillButton();
                mb.Text = MODE_LABELS[i];
                mb.Font = new Font("Segoe UI Semibold", 7.6F, FontStyle.Regular);
                mb.Bounds = new Rectangle(rx + i * (modeW + 8), 230, modeW, 32);
                mb.Click += delegate
                {
                    if (_isBusy) return;
                    _config.WindowMode = MODE_VALUES[idx];
                    SaveConfig();
                    SyncSettingPills();
                    UpdateReadyStatusLine();
                };
                _modeButtons.Add(mb);
                Controls.Add(mb);
            }

            // 3. Calidad Gráfica (3 pills en fila + descripción)
            AddSectionHeader("CALIDAD GRÁFICA", rx, 278);
            int qW = (rw - 16) / 3;
            for (int i = 0; i < QUALITY_LABELS.Length; i++)
            {
                int idx = i;
                GamePillButton qb = new GamePillButton();
                qb.Text = QUALITY_LABELS[i];
                qb.Font = new Font("Segoe UI Semibold", 8.0F, FontStyle.Regular);
                qb.Bounds = new Rectangle(rx + i * (qW + 8), 300, qW, 34);
                qb.Click += delegate
                {
                    if (_isBusy) return;
                    _config.Quality = idx;
                    SaveConfig();
                    SyncSettingPills();
                    UpdateReadyStatusLine();
                };
                _qualityButtons.Add(qb);
                Controls.Add(qb);
            }

            _lblQualityDesc = new Label();
            _lblQualityDesc.BackColor = Color.Transparent;
            _lblQualityDesc.Font = new Font("Segoe UI", 8.0F, FontStyle.Regular);
            _lblQualityDesc.ForeColor = Color.FromArgb(148, 170, 180);
            _lblQualityDesc.Bounds = new Rectangle(rx, 342, rw, 44);
            Controls.Add(_lblQualityDesc);

            // 4. Barra de progreso + estado de descarga / lanzamiento
            _lblStatusLine = new Label();
            _lblStatusLine.BackColor = Color.Transparent;
            _lblStatusLine.Font = new Font("Segoe UI Semibold", 8.5F, FontStyle.Regular);
            _lblStatusLine.ForeColor = Color.FromArgb(204, 222, 214);
            _lblStatusLine.Bounds = new Rectangle(rx, 418, rw - 54, 18);
            _lblStatusLine.Text = "Comprobando última versión...";
            Controls.Add(_lblStatusLine);

            _lblProgressPct = new Label();
            _lblProgressPct.BackColor = Color.Transparent;
            _lblProgressPct.Font = new Font("Consolas", 8.5F, FontStyle.Bold);
            _lblProgressPct.ForeColor = Color.FromArgb(62, 242, 142);
            _lblProgressPct.TextAlign = ContentAlignment.MiddleRight;
            _lblProgressPct.Bounds = new Rectangle(rx + rw - 52, 418, 52, 18);
            _lblProgressPct.Text = "";
            Controls.Add(_lblProgressPct);

            _progressBar = new SlimProgressBar();
            _progressBar.Bounds = new Rectangle(rx, 442, rw, 9);
            _progressBar.Value = 0;
            Controls.Add(_progressBar);

            // 5. Botón HERO principal JUGAR / ACTUALIZAR Y JUGAR
            _btnPlay = new GamePillButton();
            _btnPlay.IsPrimary = true;
            _btnPlay.CornerRadius = 8;
            _btnPlay.Text = "▶   JUGAR";
            _btnPlay.Font = new Font("Segoe UI", 13.5F, FontStyle.Bold);
            _btnPlay.Bounds = new Rectangle(rx, 464, rw, 60);
            _btnPlay.Click += OnPlayButtonClick;
            Controls.Add(_btnPlay);

            // 6. Acciones secundarias al pie derecho: Abrir carpeta Roaming + Desinstalar app
            _btnOpenFolder = new GamePillButton();
            _btnOpenFolder.Text = "ABRIR CARPETA";
            _btnOpenFolder.Font = new Font("Segoe UI Semibold", 8.0F, FontStyle.Regular);
            _btnOpenFolder.CornerRadius = 6;
            _btnOpenFolder.Bounds = new Rectangle(rx, 540, 180, 32);
            _btnOpenFolder.Click += OnOpenGameFolderClick;
            Controls.Add(_btnOpenFolder);

            _btnUninstall = new GamePillButton();
            _btnUninstall.IsDanger = true;
            _btnUninstall.Text = "DESINSTALAR APP";
            _btnUninstall.Font = new Font("Segoe UI Semibold", 8.0F, FontStyle.Regular);
            _btnUninstall.CornerRadius = 6;
            _btnUninstall.Bounds = new Rectangle(rx + 190, 540, 184, 32);
            _btnUninstall.Click += OnUninstallClick;
            Controls.Add(_btnUninstall);
        }

        private void OnCanvasPaint(object sender, PaintEventArgs e)
        {
            Graphics g = e.Graphics;
            g.SmoothingMode = SmoothingMode.AntiAlias;
            g.InterpolationMode = InterpolationMode.HighQualityBicubic;
            g.TextRenderingHint = TextRenderingHint.ClearTypeGridFit;

            // 1. Fondo atmosférico del callejón nocturno bajo la luna
            if (_backdropImg != null)
            {
                g.DrawImage(_backdropImg, 0, 0, ClientSize.Width, ClientSize.Height);
            }
            else
            {
                using (LinearGradientBrush bg = new LinearGradientBrush(ClientRectangle, Color.FromArgb(7, 11, 16), Color.FromArgb(4, 7, 10), LinearGradientMode.ForwardDiagonal))
                {
                    g.FillRectangle(bg, ClientRectangle);
                }
            }

            // Sutil aura verde esmeralda detrás del logo a la izquierda
            using (GraphicsPath gp = new GraphicsPath())
            {
                gp.AddEllipse(-40, 10, 620, 310);
                using (PathGradientBrush pgb = new PathGradientBrush(gp))
                {
                    pgb.CenterColor = Color.FromArgb(44, 24, 212, 106);
                    pgb.SurroundColors = new Color[] { Color.FromArgb(0, 0, 0, 0) };
                    g.FillPath(pgb, gp);
                }
            }

            // 2. Cabecera superior limpia
            using (SolidBrush topBar = new SolidBrush(Color.FromArgb(148, 5, 8, 12)))
            {
                g.FillRectangle(topBar, 0, 0, ClientSize.Width, 40);
            }
            using (SolidBrush dot = new SolidBrush(Color.FromArgb(34, 240, 128)))
            {
                g.FillEllipse(dot, 20, 15, 9, 9);
            }
            using (Font fTop = new Font("Segoe UI Semibold", 8.8F, FontStyle.Regular))
            using (Font fTag = new Font("Consolas", 7.5F, FontStyle.Bold))
            {
                TextRenderer.DrawText(g, "THE LAST MAN STANDING", fTop, new Rectangle(36, 10, 246, 20), Color.FromArgb(228, 242, 234), TextFormatFlags.Left | TextFormatFlags.VerticalCenter);
                Rectangle tagRect = new Rectangle(288, 11, 146, 18);
                using (GraphicsPath tp = DrawUtil.RoundedRect(tagRect, 4))
                using (SolidBrush tb = new SolidBrush(Color.FromArgb(140, 16, 62, 38)))
                {
                    g.FillPath(tb, tp);
                }
                TextRenderer.DrawText(g, "LAUNCHER PORTABLE", fTag, tagRect, Color.FromArgb(118, 246, 174), TextFormatFlags.HorizontalCenter | TextFormatFlags.VerticalCenter);
            }

            // 3. LOGO GRANDE OFICIAL A LA IZQUIERDA (sin recuadro negro, flotando sobre la atmósfera!)
            if (_logoImg != null)
            {
                int maxW = 510;
                int maxH = 224;
                float scale = Math.Min((float)maxW / _logoImg.Width, (float)maxH / _logoImg.Height);
                int dw = (int)(_logoImg.Width * scale);
                int dh = (int)(_logoImg.Height * scale);
                int dx = 36 + (maxW - dw) / 2;
                int dy = 54 + (maxH - dh) / 2;
                g.DrawImage(_logoImg, dx, dy, dw, dh);
            }

            // 4. Tarjeta translúcida izquierda: "QUÉ HAY DE NUEVO"
            Rectangle leftCard = new Rectangle(28, 336, 552, 260);
            using (GraphicsPath lp = DrawUtil.RoundedRect(leftCard, 10))
            {
                using (SolidBrush lb = new SolidBrush(Color.FromArgb(204, 8, 12, 18)))
                {
                    g.FillPath(lb, lp);
                }
                using (Pen lpen = new Pen(Color.FromArgb(72, 48, 118, 84), 1.2f))
                {
                    g.DrawPath(lpen, lp);
                }
            }
            using (Font fSec = new Font("Segoe UI", 9.6F, FontStyle.Bold))
            {
                TextRenderer.DrawText(g, "QUÉ HAY DE NUEVO", fSec, new Rectangle(42, 345, 390, 22), Color.FromArgb(234, 246, 240), TextFormatFlags.Left | TextFormatFlags.VerticalCenter);
            }
            using (Pen sepL = new Pen(Color.FromArgb(46, 255, 255, 255), 1.0f))
            {
                g.DrawLine(sepL, 42, 374, 566, 374);
            }

            // 5. Tarjeta translúcida derecha: CONFIGURACIÓN + BOTÓN JUGAR
            Rectangle rightCard = new Rectangle(602, 54, 412, 542);
            using (GraphicsPath rp = DrawUtil.RoundedRect(rightCard, 12))
            {
                using (SolidBrush rb = new SolidBrush(Color.FromArgb(214, 9, 14, 20)))
                {
                    g.FillPath(rb, rp);
                }
                using (Pen rpen = new Pen(Color.FromArgb(88, 38, 146, 88), 1.3f))
                {
                    g.DrawPath(rpen, rp);
                }
            }

            using (Font fPanel = new Font("Segoe UI", 10.5F, FontStyle.Bold))
            {
                TextRenderer.DrawText(g, "CONFIGURACIÓN", fPanel, new Rectangle(626, 66, 240, 24), Color.FromArgb(238, 250, 244), TextFormatFlags.Left | TextFormatFlags.VerticalCenter);
            }
            using (Pen sepR = new Pen(Color.FromArgb(42, 255, 255, 255), 1.0f))
            {
                g.DrawLine(sepR, 626, 92, 994, 92);
                g.DrawLine(sepR, 626, 398, 994, 398);
            }

            // 6. Borde exterior sutil neón esmeralda
            using (Pen outer = new Pen(Color.FromArgb(140, 28, 212, 112), 1.5f))
            {
                g.DrawRectangle(outer, 0, 0, ClientSize.Width - 1, ClientSize.Height - 1);
            }
        }

        private Button CreateCaptionButton(string symbol, int x)
        {
            Button btn = new Button();
            btn.Text = symbol;
            btn.FlatStyle = FlatStyle.Flat;
            btn.FlatAppearance.BorderSize = 0;
            btn.BackColor = Color.FromArgb(140, 12, 18, 24);
            btn.ForeColor = Color.FromArgb(182, 198, 194);
            btn.Font = new Font("Segoe UI", 9.5F, FontStyle.Bold);
            btn.Bounds = new Rectangle(x, 4, 34, 30);
            btn.Cursor = Cursors.Hand;
            btn.MouseEnter += delegate { btn.BackColor = Color.FromArgb(210, 28, 40, 48); };
            btn.MouseLeave += delegate { btn.BackColor = Color.FromArgb(140, 12, 18, 24); };
            return btn;
        }

        private void AddSectionHeader(string title, int x, int y)
        {
            Label lbl = new Label();
            lbl.Text = title;
            lbl.BackColor = Color.Transparent;
            lbl.Font = new Font("Segoe UI", 7.8F, FontStyle.Bold);
            lbl.ForeColor = Color.FromArgb(128, 158, 146);
            lbl.Bounds = new Rectangle(x, y, 360, 18);
            Controls.Add(lbl);
        }

        private void OnDragMouseDown(object sender, MouseEventArgs e)
        {
            if (e.Button == MouseButtons.Left)
            {
                ReleaseCapture();
                SendMessage(Handle, 0xA1, 0x2, 0);
            }
        }

        private void SyncSettingPills()
        {
            for (int i = 0; i < _resButtons.Count; i++)
            {
                _resButtons[i].Selected = string.Equals(RESOLUTIONS[i], _config.Resolution, StringComparison.OrdinalIgnoreCase);
                _resButtons[i].Invalidate();
            }
            for (int i = 0; i < _modeButtons.Count; i++)
            {
                _modeButtons[i].Selected = string.Equals(MODE_VALUES[i], _config.WindowMode, StringComparison.OrdinalIgnoreCase);
                _modeButtons[i].Invalidate();
            }
            int q = _config.Quality;
            if (q < 0 || q > 2) q = 2;
            for (int i = 0; i < _qualityButtons.Count; i++)
            {
                _qualityButtons[i].Selected = (i == q);
                _qualityButtons[i].Invalidate();
            }
            if (_lblQualityDesc != null)
            {
                _lblQualityDesc.Text = QUALITY_DESCS[q];
            }
        }

        private void LoadConfig()
        {
            try
            {
                if (File.Exists(_configPath))
                {
                    JavaScriptSerializer ser = new JavaScriptSerializer();
                    LauncherConfig loaded = ser.Deserialize<LauncherConfig>(File.ReadAllText(_configPath, Encoding.UTF8));
                    if (loaded != null) _config = loaded;
                }
            }
            catch { }
        }

        private void SaveConfig()
        {
            try
            {
                if (!Directory.Exists(_gameDir)) Directory.CreateDirectory(_gameDir);
                JavaScriptSerializer ser = new JavaScriptSerializer();
                File.WriteAllText(_configPath, ser.Serialize(_config), Encoding.UTF8);
            }
            catch { }
        }

        private void LoadLocalVersion()
        {
            _localVersion = null;
            string vPath = Path.Combine(_gameDir, VERSION_FILE_NAME);
            if (!File.Exists(vPath)) return;
            try
            {
                JavaScriptSerializer ser = new JavaScriptSerializer();
                _localVersion = ser.Deserialize<LocalVersionInfo>(File.ReadAllText(vPath, Encoding.UTF8));
            }
            catch { _localVersion = null; }
        }

        private string GetGameExePath()
        {
            string exeName = (_localVersion != null && !string.IsNullOrEmpty(_localVersion.exe))
                ? _localVersion.exe
                : GAME_EXE_NAME;
            string p = Path.Combine(_gameDir, exeName);
            if (File.Exists(p)) return p;
            return Path.Combine(_gameDir, GAME_EXE_NAME);
        }

        private bool IsGameInstalledLocally()
        {
            return File.Exists(GetGameExePath());
        }

        private string GetLocalShortCommit()
        {
            if (_localVersion == null || string.IsNullOrEmpty(_localVersion.commit))
            {
                return IsGameInstalledLocally() ? "local" : "no instalado";
            }
            return _localVersion.commit.Length >= 7 ? _localVersion.commit.Substring(0, 7) : _localVersion.commit;
        }

        private bool NeedsUpdateOrDownload()
        {
            if (!IsGameInstalledLocally()) return true;
            if (_remoteResult == null || !_remoteResult.OnlineOk || !_remoteResult.HasReleaseAsset) return false;

            string localSha = (_localVersion != null && _localVersion.commit != null) ? _localVersion.commit.Trim() : "";
            string targetSha = !string.IsNullOrEmpty(_remoteResult.ReleaseCommitSha)
                ? _remoteResult.ReleaseCommitSha.Trim()
                : _remoteResult.MainCommitSha.Trim();

            if (string.IsNullOrEmpty(targetSha)) return false;
            return !string.Equals(localSha, targetSha, StringComparison.OrdinalIgnoreCase);
        }

        private void ApplyInitialStatusUI()
        {
            _btnPlay.Text = IsGameInstalledLocally() ? "▶   JUGAR" : "⬇   DESCARGAR Y JUGAR";
            _changelogFeed.InstalledCommitSha = (_localVersion != null) ? _localVersion.commit : "";
        }

        private void SetBusy(bool busy)
        {
            _isBusy = busy;
            _btnPlay.Enabled = !busy;
            _btnRefresh.Enabled = !busy;
            _btnUninstall.Enabled = !busy;
            for (int i = 0; i < _resButtons.Count; i++) _resButtons[i].Enabled = !busy;
            for (int i = 0; i < _modeButtons.Count; i++) _modeButtons[i].Enabled = !busy;
            for (int i = 0; i < _qualityButtons.Count; i++) _qualityButtons[i].Enabled = !busy;
        }

        private void StartGitHubCheckAsync()
        {
            SetBusy(true);
            _lblVersionBadge.Text = "Consultando últimas actualizaciones en GitHub...";
            _lblVersionBadge.ForeColor = Color.FromArgb(108, 214, 255);
            _lblStatusLine.Text = "Verificando repositorio oficial...";
            _lblProgressPct.Text = "...";
            _progressBar.Value = 22;

            Thread worker = new Thread(delegate()
            {
                RemoteCheckResult res = FetchRemoteGitHubInfo();
                BeginInvoke((MethodInvoker)delegate()
                {
                    _remoteResult = res;
                    LoadLocalVersion();
                    SetBusy(false);
                    RenderCheckResult();
                    TryCapturePreviewShot();
                });
            });
            worker.IsBackground = true;
            worker.Start();
        }

        private void TryCapturePreviewShot()
        {
            if (string.IsNullOrEmpty(_previewShotPath)) return;
            string outPath = _previewShotPath;
            _previewShotPath = "";
            System.Windows.Forms.Timer t = new System.Windows.Forms.Timer();
            t.Interval = 350;
            t.Tick += delegate
            {
                t.Stop();
                t.Dispose();
                try
                {
                    Refresh();
                    using (Bitmap bmp = new Bitmap(Width, Height))
                    {
                        DrawToBitmap(bmp, new Rectangle(0, 0, Width, Height));
                        bmp.Save(outPath, System.Drawing.Imaging.ImageFormat.Png);
                    }
                }
                catch { }
                Close();
            };
            t.Start();
        }

        private RemoteCheckResult FetchRemoteGitHubInfo()
        {
            RemoteCheckResult res = new RemoteCheckResult();
            JavaScriptSerializer ser = new JavaScriptSerializer();

            try
            {
                // 1. Obtener los últimos 8 commits de main para mostrar historial "Qué hay de nuevo"
                string commitsUrl = string.Format("https://api.github.com/repos/{0}/{1}/commits?sha={2}&per_page=8", REPO_OWNER, REPO_NAME, BRANCH_NAME);
                string commitsJson = HttpGetString(commitsUrl);
                object[] list = ser.DeserializeObject(commitsJson) as object[];
                if (list != null && list.Length > 0)
                {
                    for (int i = 0; i < list.Length; i++)
                    {
                        Dictionary<string, object> item = list[i] as Dictionary<string, object>;
                        if (item == null || !item.ContainsKey("sha")) continue;
                        CommitEntry ce = new CommitEntry();
                        ce.Sha = Convert.ToString(item["sha"]);
                        ce.ShortSha = ce.Sha.Length >= 7 ? ce.Sha.Substring(0, 7) : ce.Sha;
                        if (item.ContainsKey("commit"))
                        {
                            Dictionary<string, object> inner = item["commit"] as Dictionary<string, object>;
                            if (inner != null)
                            {
                                if (inner.ContainsKey("message"))
                                {
                                    string msg = Convert.ToString(inner["message"]);
                                    int nl = msg.IndexOf('\n');
                                    ce.Message = nl > 0 ? msg.Substring(0, nl).Trim() : msg.Trim();
                                }
                                if (inner.ContainsKey("committer"))
                                {
                                    Dictionary<string, object> committer = inner["committer"] as Dictionary<string, object>;
                                    if (committer != null && committer.ContainsKey("date"))
                                    {
                                        DateTime dt;
                                        if (DateTime.TryParse(Convert.ToString(committer["date"]), CultureInfo.InvariantCulture, DateTimeStyles.AdjustToUniversal, out dt))
                                        {
                                            ce.DateLocal = dt.ToLocalTime();
                                        }
                                    }
                                }
                            }
                        }
                        res.RecentCommits.Add(ce);
                    }

                    if (res.RecentCommits.Count > 0)
                    {
                        CommitEntry head = res.RecentCommits[0];
                        res.MainCommitSha = head.Sha;
                        res.MainCommitShort = head.ShortSha;
                        res.MainCommitMessage = head.Message;
                        res.MainCommitDate = head.DateLocal;
                    }
                }
                res.OnlineOk = true;
            }
            catch (Exception ex)
            {
                res.OnlineOk = false;
                res.ErrorText = ex.Message;
                return res;
            }

            // 2. Consultar Release `latest` con el paquete Windows
            try
            {
                string relUrl = string.Format("https://api.github.com/repos/{0}/{1}/releases/tags/{2}", REPO_OWNER, REPO_NAME, RELEASE_TAG);
                string relJson = HttpGetString(relUrl);
                Dictionary<string, object> relDict = ser.DeserializeObject(relJson) as Dictionary<string, object>;
                if (relDict != null)
                {
                    string versionAssetUrl = "";
                    object assetsObj;
                    if (relDict.TryGetValue("assets", out assetsObj) && assetsObj is object[])
                    {
                        object[] assets = (object[])assetsObj;
                        for (int i = 0; i < assets.Length; i++)
                        {
                            Dictionary<string, object> a = assets[i] as Dictionary<string, object>;
                            if (a == null) continue;
                            string aName = a.ContainsKey("name") ? Convert.ToString(a["name"]) : "";
                            string dlUrl = a.ContainsKey("browser_download_url") ? Convert.ToString(a["browser_download_url"]) : "";
                            if (string.Equals(aName, ZIP_ASSET_NAME, StringComparison.OrdinalIgnoreCase))
                            {
                                res.ZipDownloadUrl = dlUrl;
                                res.HasReleaseAsset = !string.IsNullOrEmpty(dlUrl);
                                if (a.ContainsKey("size"))
                                {
                                    long sz = 0;
                                    long.TryParse(Convert.ToString(a["size"]), out sz);
                                    res.ZipSizeBytes = sz;
                                }
                            }
                            else if (string.Equals(aName, VERSION_FILE_NAME, StringComparison.OrdinalIgnoreCase))
                            {
                                versionAssetUrl = dlUrl;
                            }
                        }
                    }

                    if (!string.IsNullOrEmpty(versionAssetUrl))
                    {
                        try
                        {
                            string vJson = HttpGetString(versionAssetUrl);
                            LocalVersionInfo rv = ser.Deserialize<LocalVersionInfo>(vJson);
                            if (rv != null && !string.IsNullOrEmpty(rv.commit))
                            {
                                res.ReleaseCommitSha = rv.commit.Trim();
                                res.ReleaseCommitShort = res.ReleaseCommitSha.Length >= 7 ? res.ReleaseCommitSha.Substring(0, 7) : res.ReleaseCommitSha;
                            }
                        }
                        catch { }
                    }

                    if (string.IsNullOrEmpty(res.ReleaseCommitSha) && relDict.ContainsKey("body"))
                    {
                        string body = Convert.ToString(relDict["body"]);
                        int idx = body.IndexOf("COMMIT:", StringComparison.OrdinalIgnoreCase);
                        if (idx >= 0)
                        {
                            string tail = body.Substring(idx + 7).Trim();
                            string[] parts = tail.Split(new char[] { ' ', '\r', '\n', '\t' }, StringSplitOptions.RemoveEmptyEntries);
                            if (parts.Length > 0 && parts[0].Length >= 7)
                            {
                                res.ReleaseCommitSha = parts[0];
                                res.ReleaseCommitShort = parts[0].Substring(0, 7);
                            }
                        }
                    }

                    if (string.IsNullOrEmpty(res.ReleaseCommitSha))
                    {
                        res.ReleaseCommitSha = res.MainCommitSha;
                        res.ReleaseCommitShort = res.MainCommitShort;
                    }
                }
            }
            catch
            {
                res.HasReleaseAsset = false;
            }

            return res;
        }

        private string HttpGetString(string url)
        {
            HttpWebRequest req = (HttpWebRequest)WebRequest.Create(url);
            req.Method = "GET";
            req.UserAgent = "TheLastManStanding-Launcher/2.0";
            req.Accept = "application/vnd.github+json";
            req.Timeout = 15000;
            req.ReadWriteTimeout = 15000;
            using (HttpWebResponse resp = (HttpWebResponse)req.GetResponse())
            using (Stream s = resp.GetResponseStream())
            using (StreamReader sr = new StreamReader(s, Encoding.UTF8))
            {
                return sr.ReadToEnd();
            }
        }

        private void RenderCheckResult()
        {
            bool installed = IsGameInstalledLocally();
            string localShort = GetLocalShortCommit();

            _changelogFeed.InstalledCommitSha = (_localVersion != null) ? _localVersion.commit : "";
            if (_remoteResult != null && _remoteResult.RecentCommits != null && _remoteResult.RecentCommits.Count > 0)
            {
                _changelogFeed.Commits = _remoteResult.RecentCommits;
            }
            else
            {
                _changelogFeed.Commits = new List<CommitEntry>();
                _changelogFeed.EmptyMessage = "Sin conexión a GitHub. Presiona ↻ cuando tengas internet para ver las novedades.";
            }
            _changelogFeed.Invalidate();

            if (_remoteResult == null || !_remoteResult.OnlineOk)
            {
                if (installed)
                {
                    _lblVersionBadge.Text = string.Format("●  MODO SIN CONEXIÓN  ·  Build local #{0}", localShort);
                    _lblVersionBadge.ForeColor = Color.FromArgb(245, 198, 76);
                    _lblLastUpdated.Text = "Guardado en %APPDATA%\\TheLastManStanding";
                    _progressBar.Value = 100;
                    _lblProgressPct.Text = "OFFLINE";
                    _btnPlay.Text = "▶   JUGAR (SIN CONEXIÓN)";
                }
                else
                {
                    _lblVersionBadge.Text = "●  SIN CONEXIÓN A GITHUB";
                    _lblVersionBadge.ForeColor = Color.FromArgb(242, 92, 98);
                    _lblLastUpdated.Text = "Conéctate a internet para descargar la última versión.";
                    _progressBar.Value = 0;
                    _lblProgressPct.Text = "ERROR";
                    _btnPlay.Text = "↻   REINTENTAR CONEXIÓN";
                }
                UpdateReadyStatusLine();
                return;
            }

            string lastDateStr = (_remoteResult.MainCommitDate != DateTime.MinValue)
                ? _remoteResult.MainCommitDate.ToString("dd MMM yyyy · HH:mm", CultureInfo.GetCultureInfo("es-ES"))
                : "reciente";

            if (!_remoteResult.HasReleaseAsset)
            {
                _lblVersionBadge.Text = installed
                    ? string.Format("●  INSTALADO (#{0})  ·  Nueva compilación en curso", localShort)
                    : string.Format("●  COMPILANDO EN GITHUB (#{0})...", _remoteResult.MainCommitShort);
                _lblVersionBadge.ForeColor = Color.FromArgb(245, 198, 76);
                _lblLastUpdated.Text = string.Format("Último commit: {0}  ·  Reintenta en ~1-2 min", lastDateStr);
                _progressBar.Value = installed ? 100 : 0;
                _lblProgressPct.Text = installed ? "LISTO" : "CI...";
                _btnPlay.Text = installed ? "▶   JUGAR VERSIÓN LOCAL" : "↻   COMPROBAR DE NUEVO";
                UpdateReadyStatusLine();
                return;
            }

            double mb = _remoteResult.ZipSizeBytes / (1024.0 * 1024.0);
            if (!installed)
            {
                _lblVersionBadge.Text = string.Format("●  LISTO PARA DESCARGAR  ·  Build #{0} ({1:0.0} MB)", _remoteResult.ReleaseCommitShort, mb);
                _lblVersionBadge.ForeColor = Color.FromArgb(62, 242, 142);
                _lblLastUpdated.Text = string.Format("Última actualización en GitHub: {0}", lastDateStr);
                _progressBar.Value = 0;
                _lblProgressPct.Text = "0%";
                _btnPlay.Text = "⬇   DESCARGAR Y JUGAR";
            }
            else if (NeedsUpdateOrDownload())
            {
                _lblVersionBadge.Text = string.Format("●  ACTUALIZACIÓN DISPONIBLE  ·  #{0}  →  #{1}", localShort, _remoteResult.ReleaseCommitShort);
                _lblVersionBadge.ForeColor = Color.FromArgb(72, 224, 255);
                _lblLastUpdated.Text = string.Format("Actualizado el {0}  ·  Paquete: {1:0.0} MB", lastDateStr, mb);
                _progressBar.Value = 0;
                _lblProgressPct.Text = "NUEVO";
                _btnPlay.Text = "⬇   ACTUALIZAR Y JUGAR";
            }
            else
            {
                bool behindMain = !string.Equals(_remoteResult.MainCommitSha, _remoteResult.ReleaseCommitSha, StringComparison.OrdinalIgnoreCase);
                _lblVersionBadge.Text = behindMain
                    ? string.Format("●  INSTALADO (#{0})  ·  Commit #{1} compilándose", localShort, _remoteResult.MainCommitShort)
                    : string.Format("●  ACTUALIZADO AL DÍA  ·  Build #{0}", localShort);
                _lblVersionBadge.ForeColor = behindMain ? Color.FromArgb(245, 198, 76) : Color.FromArgb(62, 242, 142);
                _lblLastUpdated.Text = string.Format("Última actualización: {0}  ·  %APPDATA%\\TheLastManStanding", lastDateStr);
                _progressBar.Value = 100;
                _lblProgressPct.Text = "100%";
                _btnPlay.Text = "▶   JUGAR";
            }
            UpdateReadyStatusLine();
        }

        private void UpdateReadyStatusLine()
        {
            if (_isBusy) return;
            string qName = (_config.Quality == 0) ? "Rendimiento" : (_config.Quality == 1 ? "Equilibrado" : "Alto");
            string mName = (_config.WindowMode == "fullscreen") ? "Completa" : (_config.WindowMode == "borderless" ? "Sin Bordes" : "Ventana");
            _lblStatusLine.Text = string.Format("{0}  ·  {1}  ·  {2}", _config.Resolution.Replace("x", "×"), mName, qName);
        }

        private void OnPlayButtonClick(object sender, EventArgs e)
        {
            if (_isBusy) return;

            if (_remoteResult == null || (!_remoteResult.OnlineOk && !IsGameInstalledLocally()))
            {
                StartGitHubCheckAsync();
                return;
            }
            if (!_remoteResult.HasReleaseAsset && !IsGameInstalledLocally())
            {
                StartGitHubCheckAsync();
                return;
            }

            if (NeedsUpdateOrDownload() && _remoteResult.HasReleaseAsset)
            {
                StartDownloadAndInstallAsync();
            }
            else
            {
                LaunchInstalledGameAndWait();
            }
        }

        private void StartDownloadAndInstallAsync()
        {
            SetBusy(true);
            bool isUpdate = IsGameInstalledLocally();
            _lblStatusLine.Text = isUpdate ? "Descargando actualización..." : "Descargando THE LAST MAN STANDING...";
            _lblProgressPct.Text = "0%";
            _progressBar.Value = 2;

            string zipUrl = _remoteResult.ZipDownloadUrl;
            long expectedBytes = _remoteResult.ZipSizeBytes;
            string commitSha = !string.IsNullOrEmpty(_remoteResult.ReleaseCommitSha) ? _remoteResult.ReleaseCommitSha : _remoteResult.MainCommitSha;
            string commitShort = commitSha.Length >= 7 ? commitSha.Substring(0, 7) : commitSha;
            string commitMsg = _remoteResult.MainCommitMessage;

            Thread worker = new Thread(delegate()
            {
                string zipTempPath = Path.Combine(Path.GetTempPath(), "TLMS_Update_" + Guid.NewGuid().ToString("N") + ".zip");
                string stageDir = Path.Combine(_gameDir, "_update_staging");

                try
                {
                    KillRunningGameProcesses();
                    Directory.CreateDirectory(_gameDir);

                    HttpWebRequest req = (HttpWebRequest)WebRequest.Create(zipUrl);
                    req.UserAgent = "TheLastManStanding-Launcher/2.0";
                    req.AllowAutoRedirect = true;
                    req.Timeout = 30000;
                    req.ReadWriteTimeout = 60000;

                    using (HttpWebResponse resp = (HttpWebResponse)req.GetResponse())
                    using (Stream inStream = resp.GetResponseStream())
                    using (FileStream outStream = new FileStream(zipTempPath, FileMode.Create, FileAccess.Write, FileShare.None))
                    {
                        long totalBytes = resp.ContentLength > 0 ? resp.ContentLength : expectedBytes;
                        byte[] buffer = new byte[65536];
                        long readTotal = 0;
                        int read;
                        DateTime lastUi = DateTime.UtcNow;

                        while ((read = inStream.Read(buffer, 0, buffer.Length)) > 0)
                        {
                            outStream.Write(buffer, 0, read);
                            readTotal += read;

                            if ((DateTime.UtcNow - lastUi).TotalMilliseconds >= 80)
                            {
                                lastUi = DateTime.UtcNow;
                                long cur = readTotal;
                                long tot = totalBytes;
                                BeginInvoke((MethodInvoker)delegate()
                                {
                                    double curMb = cur / (1024.0 * 1024.0);
                                    if (tot > 0)
                                    {
                                        float pct = (float)(cur * 82.0 / tot);
                                        double totMb = tot / (1024.0 * 1024.0);
                                        _progressBar.Value = pct;
                                        _lblStatusLine.Text = string.Format("Descargando {0:0.0} / {1:0.0} MB...", curMb, totMb);
                                        _lblProgressPct.Text = string.Format("{0:0}%", cur * 100.0 / tot);
                                    }
                                    else
                                    {
                                        _progressBar.Value = 45;
                                        _lblStatusLine.Text = string.Format("Descargando {0:0.0} MB...", curMb);
                                        _lblProgressPct.Text = "...";
                                    }
                                });
                            }
                        }
                    }

                    BeginInvoke((MethodInvoker)delegate()
                    {
                        _lblStatusLine.Text = "Extrayendo archivos en Roaming...";
                        _lblProgressPct.Text = "88%";
                        _progressBar.Value = 88;
                    });

                    if (Directory.Exists(stageDir)) Directory.Delete(stageDir, true);
                    Directory.CreateDirectory(stageDir);
                    ZipFile.ExtractToDirectory(zipTempPath, stageDir);

                    CopyDirectoryOverwrite(stageDir, _gameDir);

                    LocalVersionInfo newVer = new LocalVersionInfo();
                    newVer.commit = commitSha;
                    newVer.short_commit = commitShort;
                    newVer.built_at = DateTime.UtcNow.ToString("o");
                    newVer.message = commitMsg;
                    newVer.exe = GAME_EXE_NAME;

                    JavaScriptSerializer ser = new JavaScriptSerializer();
                    File.WriteAllText(Path.Combine(_gameDir, VERSION_FILE_NAME), ser.Serialize(newVer), Encoding.UTF8);

                    try { if (Directory.Exists(stageDir)) Directory.Delete(stageDir, true); } catch { }
                    try { if (File.Exists(zipTempPath)) File.Delete(zipTempPath); } catch { }

                    BeginInvoke((MethodInvoker)delegate()
                    {
                        LoadLocalVersion();
                        _progressBar.Value = 100;
                        _lblProgressPct.Text = "100%";
                        SetBusy(false);
                        RenderCheckResult();
                        LaunchInstalledGameAndWait();
                    });
                }
                catch (Exception ex)
                {
                    try { if (Directory.Exists(stageDir)) Directory.Delete(stageDir, true); } catch { }
                    try { if (File.Exists(zipTempPath)) File.Delete(zipTempPath); } catch { }

                    BeginInvoke((MethodInvoker)delegate()
                    {
                        SetBusy(false);
                        _lblStatusLine.Text = "Error en descarga: " + ex.Message;
                        _lblProgressPct.Text = "ERR";
                        _progressBar.Value = 0;
                        MessageBox.Show(
                            "No se pudo completar la descarga/actualización:\n\n" + ex.Message,
                            "THE LAST MAN STANDING",
                            MessageBoxButtons.OK,
                            MessageBoxIcon.Error
                        );
                    });
                }
            });
            worker.IsBackground = true;
            worker.Start();
        }

        private void CopyDirectoryOverwrite(string sourceDir, string destDir)
        {
            Directory.CreateDirectory(destDir);
            string[] files = Directory.GetFiles(sourceDir);
            for (int i = 0; i < files.Length; i++)
            {
                File.Copy(files[i], Path.Combine(destDir, Path.GetFileName(files[i])), true);
            }
            string[] subDirs = Directory.GetDirectories(sourceDir);
            for (int i = 0; i < subDirs.Length; i++)
            {
                string dirName = Path.GetFileName(subDirs[i]);
                if (string.Equals(dirName, "_update_staging", StringComparison.OrdinalIgnoreCase)) continue;
                CopyDirectoryOverwrite(subDirs[i], Path.Combine(destDir, dirName));
            }
        }

        /// <summary>
        /// Ejecuta el juego desde %APPDATA%\TheLastManStanding, oculta/cierra visualmente el launcher
        /// mientras el juego está activo y vuelve a abrir el launcher automáticamente al cerrar el juego.
        /// </summary>
        private void LaunchInstalledGameAndWait()
        {
            string exePath = GetGameExePath();
            if (!File.Exists(exePath))
            {
                MessageBox.Show(
                    "No se encontró el ejecutable del juego en:\n" + exePath,
                    "THE LAST MAN STANDING",
                    MessageBoxButtons.OK,
                    MessageBoxIcon.Warning
                );
                return;
            }

            StringBuilder args = new StringBuilder();
            if (_config.WindowMode == "fullscreen")
            {
                args.Append("--fullscreen ");
            }
            else
            {
                args.Append("--windowed --resolution ");
                args.Append(_config.Resolution);
                args.Append(" ");
            }

            args.Append("-- ");
            args.AppendFormat("--quality={0} --resolution={1} --window-mode={2}",
                _config.Quality,
                _config.Resolution,
                _config.WindowMode);

            try
            {
                ProcessStartInfo psi = new ProcessStartInfo();
                psi.FileName = exePath;
                psi.WorkingDirectory = Path.GetDirectoryName(exePath);
                psi.Arguments = args.ToString();
                psi.UseShellExecute = false;

                Process gameProc = Process.Start(psi);
                if (gameProc == null) return;

                // Cerrar/ocultar completamente el launcher mientras el juego corre
                ShowInTaskbar = false;
                Hide();

                Thread waitThread = new Thread(delegate()
                {
                    try
                    {
                        gameProc.WaitForExit();
                    }
                    catch { }
                    finally
                    {
                        try { gameProc.Dispose(); } catch { }
                    }

                    // Cuando el juego se cierra, reabrir automáticamente el launcher y refrescar estado
                    if (!IsDisposed)
                    {
                        try
                        {
                            BeginInvoke((MethodInvoker)delegate()
                            {
                                ShowInTaskbar = true;
                                Show();
                                WindowState = FormWindowState.Normal;
                                Activate();
                                StartGitHubCheckAsync();
                            });
                        }
                        catch { }
                    }
                });
                waitThread.IsBackground = true;
                waitThread.Start();
            }
            catch (Exception ex)
            {
                ShowInTaskbar = true;
                Show();
                MessageBox.Show(
                    "No se pudo iniciar el juego:\n\n" + ex.Message,
                    "Error al ejecutar",
                    MessageBoxButtons.OK,
                    MessageBoxIcon.Error
                );
            }
        }

        private void OnOpenGameFolderClick(object sender, EventArgs e)
        {
            try
            {
                if (!Directory.Exists(_gameDir)) Directory.CreateDirectory(_gameDir);
                Process.Start("explorer.exe", _gameDir);
            }
            catch (Exception ex)
            {
                MessageBox.Show("No se pudo abrir la carpeta:\n" + ex.Message, "Carpeta del juego", MessageBoxButtons.OK, MessageBoxIcon.Warning);
            }
        }

        private void KillRunningGameProcesses()
        {
            string targetName = Path.GetFileNameWithoutExtension(GAME_EXE_NAME);
            try
            {
                Process[] procs = Process.GetProcessesByName(targetName);
                for (int i = 0; i < procs.Length; i++)
                {
                    try
                    {
                        procs[i].Kill();
                        procs[i].WaitForExit(3000);
                    }
                    catch { }
                }
            }
            catch { }
        }

        private void OnUninstallClick(object sender, EventArgs e)
        {
            DialogResult confirm = MessageBox.Show(
                "¿Seguro que deseas DESINSTALAR por completo THE LAST MAN STANDING?\n\n" +
                "Se eliminarán de tu PC:\n" +
                "• Carpeta del juego en Roaming: " + _gameDir + "\n" +
                "• Ajustes y datos guardados del juego\n" +
                "• Este ejecutable del Launcher (" + Path.GetFileName(_launcherExePath) + ")\n\n" +
                "No quedará ningún archivo residual.",
                "Desinstalar THE LAST MAN STANDING",
                MessageBoxButtons.YesNo,
                MessageBoxIcon.Warning
            );

            if (confirm != DialogResult.Yes) return;

            SetBusy(true);
            try
            {
                KillRunningGameProcesses();

                if (Directory.Exists(_gameDir))
                {
                    Directory.Delete(_gameDir, true);
                }

                string appData = Environment.GetFolderPath(Environment.SpecialFolder.ApplicationData);
                string[] userDataNames = new string[]
                {
                    "THE LAST MAN STANDING",
                    "Project Alleyway - Modular 3D Brawler"
                };
                for (int i = 0; i < userDataNames.Length; i++)
                {
                    string udPath = Path.Combine(Path.Combine(Path.Combine(appData, "Godot"), "app_userdata"), userDataNames[i]);
                    if (Directory.Exists(udPath))
                    {
                        try { Directory.Delete(udPath, true); } catch { }
                    }
                }

                string selfDel = string.Format("/C ping 127.0.0.1 -n 3 > nul & del /f /q \"{0}\"", _launcherExePath);
                ProcessStartInfo delPsi = new ProcessStartInfo("cmd.exe", selfDel);
                delPsi.CreateNoWindow = true;
                delPsi.UseShellExecute = false;
                delPsi.WindowStyle = ProcessWindowStyle.Hidden;
                Process.Start(delPsi);

                MessageBox.Show(
                    "THE LAST MAN STANDING y su launcher han sido desinstalados por completo.",
                    "Desinstalación completada",
                    MessageBoxButtons.OK,
                    MessageBoxIcon.Information
                );
                Application.Exit();
            }
            catch (Exception ex)
            {
                SetBusy(false);
                MessageBox.Show(
                    "Ocurrió un error al desinstalar:\n\n" + ex.Message,
                    "Error al desinstalar",
                    MessageBoxButtons.OK,
                    MessageBoxIcon.Error
                );
            }
        }
    }

    internal static class Program
    {
        [DllImport("user32.dll")]
        private static extern bool SetProcessDPIAware();

        [STAThread]
        private static void Main(string[] args)
        {
            string previewPath = "";
            if (args != null && args.Length >= 2 && string.Equals(args[0], "--preview-shot", StringComparison.OrdinalIgnoreCase))
            {
                previewPath = args[1];
            }
            try { SetProcessDPIAware(); } catch { }
            Application.EnableVisualStyles();
            Application.SetCompatibleTextRenderingDefault(false);
            Application.Run(new MainForm(previewPath));
        }
    }
}
