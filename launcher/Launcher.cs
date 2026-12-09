using System;
using System.Collections.Generic;
using System.ComponentModel;
using System.Diagnostics;
using System.Drawing;
using System.Drawing.Drawing2D;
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
        public string Resolution = "1280x720";
        public string WindowMode = "windowed"; // fullscreen, borderless, windowed
        public int Quality = 2;                // 0 = Rendimiento, 1 = Equilibrado, 2 = Alto
    }

    public class LocalVersionInfo
    {
        public string commit = "";
        public string short_commit = "";
        public string built_at = "";
        public string message = "";
        public string exe = "TheLastManStanding.exe";
    }

    public class RemoteCheckResult
    {
        public bool OnlineOk = false;
        public string ErrorText = "";
        public string MainCommitSha = "";
        public string MainCommitShort = "";
        public string MainCommitMessage = "";
        public string ReleaseCommitSha = "";
        public string ReleaseCommitShort = "";
        public string ZipDownloadUrl = "";
        public long ZipSizeBytes = 0;
        public bool HasReleaseAsset = false;
    }

    public class NeonButton : Button
    {
        public Color NormalBg = Color.FromArgb(14, 24, 20);
        public Color HoverBg = Color.FromArgb(20, 44, 34);
        public Color PressedBg = Color.FromArgb(10, 32, 24);
        public Color BorderColor = Color.FromArgb(22, 232, 114);
        public Color DisabledBg = Color.FromArgb(24, 28, 34);
        public Color DisabledBorder = Color.FromArgb(62, 70, 80);

        private bool _hovering = false;
        private bool _pressing = false;

        public NeonButton()
        {
            SetStyle(ControlStyles.AllPaintingInWmPaint | ControlStyles.UserPaint | ControlStyles.OptimizedDoubleBuffer | ControlStyles.ResizeRedraw, true);
            FlatStyle = FlatStyle.Flat;
            Cursor = Cursors.Hand;
            Font = new Font("Segoe UI", 10.5F, FontStyle.Bold);
            ForeColor = Color.FromArgb(238, 250, 244);
        }

        protected override void OnMouseEnter(EventArgs e)
        {
            base.OnMouseEnter(e);
            _hovering = true;
            Invalidate();
        }

        protected override void OnMouseLeave(EventArgs e)
        {
            base.OnMouseLeave(e);
            _hovering = false;
            _pressing = false;
            Invalidate();
        }

        protected override void OnMouseDown(MouseEventArgs mevent)
        {
            base.OnMouseDown(mevent);
            _pressing = true;
            Invalidate();
        }

        protected override void OnMouseUp(MouseEventArgs mevent)
        {
            base.OnMouseUp(mevent);
            _pressing = false;
            Invalidate();
        }

        protected override void OnPaint(PaintEventArgs pevent)
        {
            Graphics g = pevent.Graphics;
            g.SmoothingMode = SmoothingMode.AntiAlias;

            Color bg = !Enabled ? DisabledBg : (_pressing ? PressedBg : (_hovering ? HoverBg : NormalBg));
            Color border = !Enabled ? DisabledBorder : BorderColor;
            Color txt = !Enabled ? Color.FromArgb(128, 136, 146) : ForeColor;

            Rectangle rect = new Rectangle(1, 1, Width - 3, Height - 3);
            using (SolidBrush br = new SolidBrush(bg))
            {
                g.FillRectangle(br, rect);
            }
            using (Pen p = new Pen(border, _hovering && Enabled ? 2.0f : 1.4f))
            {
                g.DrawRectangle(p, rect);
            }

            // Esquinas estilo corchete neón del menú principal
            if (Enabled)
            {
                int c = 8;
                using (Pen glowPen = new Pen(Color.FromArgb(190, border), 2.2f))
                {
                    g.DrawLine(glowPen, 1, 1, 1 + c, 1);
                    g.DrawLine(glowPen, 1, 1, 1, 1 + c);
                    g.DrawLine(glowPen, Width - 2, 1, Width - 2 - c, 1);
                    g.DrawLine(glowPen, Width - 2, 1, Width - 2, 1 + c);
                    g.DrawLine(glowPen, 1, Height - 2, 1 + c, Height - 2);
                    g.DrawLine(glowPen, 1, Height - 2, 1, Height - 2 - c);
                    g.DrawLine(glowPen, Width - 2, Height - 2, Width - 2 - c, Height - 2);
                    g.DrawLine(glowPen, Width - 2, Height - 2, Width - 2, Height - 2 - c);
                }
            }

            TextRenderer.DrawText(
                g,
                Text,
                Font,
                ClientRectangle,
                txt,
                TextFormatFlags.HorizontalCenter | TextFormatFlags.VerticalCenter | TextFormatFlags.EndEllipsis
            );
        }
    }

    public class NeonProgressBar : Control
    {
        private float _value = 0.0f; // 0..100
        public string OverlayText = "";

        public float Value
        {
            get { return _value; }
            set
            {
                float clamped = value;
                if (clamped < 0f) clamped = 0f;
                if (clamped > 100f) clamped = 100f;
                _value = clamped;
                Invalidate();
            }
        }

        public NeonProgressBar()
        {
            SetStyle(ControlStyles.AllPaintingInWmPaint | ControlStyles.UserPaint | ControlStyles.OptimizedDoubleBuffer | ControlStyles.ResizeRedraw, true);
            Font = new Font("Segoe UI", 8.5F, FontStyle.Bold);
        }

        protected override void OnPaint(PaintEventArgs e)
        {
            Graphics g = e.Graphics;
            g.SmoothingMode = SmoothingMode.AntiAlias;

            Rectangle bgRect = new Rectangle(0, 0, Width - 1, Height - 1);
            using (SolidBrush bg = new SolidBrush(Color.FromArgb(14, 19, 25)))
            {
                g.FillRectangle(bg, bgRect);
            }

            int fillW = (int)((Width - 4) * (_value / 100.0f));
            if (fillW > 0)
            {
                Rectangle fillRect = new Rectangle(2, 2, fillW, Height - 4);
                using (LinearGradientBrush lgb = new LinearGradientBrush(
                    fillRect,
                    Color.FromArgb(12, 168, 84),
                    Color.FromArgb(40, 245, 134),
                    LinearGradientMode.Horizontal))
                {
                    g.FillRectangle(lgb, fillRect);
                }
            }

            using (Pen border = new Pen(Color.FromArgb(44, 72, 60), 1.2f))
            {
                g.DrawRectangle(border, bgRect);
            }

            if (!string.IsNullOrEmpty(OverlayText))
            {
                TextRenderer.DrawText(
                    g,
                    OverlayText,
                    Font,
                    ClientRectangle,
                    Color.FromArgb(236, 248, 242),
                    TextFormatFlags.HorizontalCenter | TextFormatFlags.VerticalCenter
                );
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
        private string _launcherDir;
        private string _gameDir;
        private string _configPath;

        private LauncherConfig _config = new LauncherConfig();
        private LocalVersionInfo _localVersion = null;
        private RemoteCheckResult _remoteResult = null;
        private bool _isBusy = false;
        private bool _inSettingsView = false;

        // UI controls
        private Panel _titleBar;
        private Panel _mainPanel;
        private Panel _settingsPanel;
        private PictureBox _logoBox;
        private Label _lblStatusTitle;
        private Label _lblStatusDetail;
        private Label _lblCommitInfo;
        private NeonProgressBar _progressBar;
        private NeonButton _btnPlay;
        private NeonButton _btnSettings;
        private NeonButton _btnRefresh;

        // Settings controls
        private ComboBox _cmbResolution;
        private ComboBox _cmbWindowMode;
        private ComboBox _cmbQuality;
        private Label _lblGamePath;
        private NeonButton _btnOpenFolder;
        private NeonButton _btnCheckUpdates;
        private NeonButton _btnUninstall;
        private NeonButton _btnSaveBack;

        // Drag window support
        [DllImport("user32.dll")]
        private static extern bool ReleaseCapture();
        [DllImport("user32.dll")]
        private static extern IntPtr SendMessage(IntPtr hWnd, int msg, int wParam, int lParam);

        private static readonly string[] RESOLUTIONS = new string[]
        {
            "1280x720",
            "1366x768",
            "1600x900",
            "1920x1080",
            "2560x1440"
        };

        private static readonly string[] WINDOW_MODE_LABELS = new string[]
        {
            "Pantalla Completa",
            "Ventana sin Bordes",
            "Modo Ventana"
        };

        private static readonly string[] WINDOW_MODE_VALUES = new string[]
        {
            "fullscreen",
            "borderless",
            "windowed"
        };

        private static readonly string[] QUALITY_LABELS = new string[]
        {
            "Rendimiento (Máximos FPS / PC ligero)",
            "Equilibrado (Balance visual y fluidez)",
            "Alto (Forward+ Completo: SSR, SSAO, Niebla)"
        };

        public MainForm()
        {
            // TLS 1.2 obligatorio para GitHub API en .NET Framework 4.x
            ServicePointManager.SecurityProtocol = (SecurityProtocolType)3072 | SecurityProtocolType.Tls12;
            ServicePointManager.Expect100Continue = false;

            _launcherExePath = Assembly.GetExecutingAssembly().Location;
            _launcherDir = Path.GetDirectoryName(_launcherExePath);
            if (string.IsNullOrEmpty(_launcherDir))
            {
                _launcherDir = AppDomain.CurrentDomain.BaseDirectory;
            }

            _gameDir = ResolvePortableGameDir(_launcherDir);
            _configPath = Path.Combine(Path.GetDirectoryName(_gameDir), CONFIG_FILE_NAME);
            if (!CanWriteToDirectory(Path.GetDirectoryName(_gameDir)))
            {
                _configPath = Path.Combine(_gameDir, CONFIG_FILE_NAME);
            }

            LoadConfig();
            LoadLocalVersion();
            BuildUI();
            ApplyLocalStateToUI();

            Shown += delegate(object sender, EventArgs e)
            {
                StartGitHubCheckAsync();
            };
        }

        private string ResolvePortableGameDir(string baseDir)
        {
            string candidate = Path.Combine(baseDir, "TheLastManStanding");
            if (CanWriteToDirectory(baseDir))
            {
                return candidate;
            }
            string fallbackRoot = Path.Combine(
                Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),
                "TheLastManStandingPortable"
            );
            try { Directory.CreateDirectory(fallbackRoot); } catch { }
            return Path.Combine(fallbackRoot, "TheLastManStanding");
        }

        private bool CanWriteToDirectory(string dir)
        {
            if (string.IsNullOrEmpty(dir)) return false;
            try
            {
                if (!Directory.Exists(dir)) Directory.CreateDirectory(dir);
                string probe = Path.Combine(dir, ".tlms_write_probe_" + Guid.NewGuid().ToString("N") + ".tmp");
                File.WriteAllText(probe, "ok");
                File.Delete(probe);
                return true;
            }
            catch
            {
                return false;
            }
        }

        private Image LoadEmbeddedLogo()
        {
            try
            {
                Assembly asm = Assembly.GetExecutingAssembly();
                Stream stream = asm.GetManifestResourceStream("logo.jpg");
                if (stream != null)
                {
                    return Image.FromStream(stream);
                }
            }
            catch { }

            string diskLogo = Path.Combine(_launcherDir, "logo.jpg");
            if (File.Exists(diskLogo))
            {
                try { return Image.FromFile(diskLogo); } catch { }
            }
            return null;
        }

        private void BuildUI()
        {
            Text = "THE LAST MAN STANDING — Launcher Portable";
            FormBorderStyle = FormBorderStyle.None;
            StartPosition = FormStartPosition.CenterScreen;
            ClientSize = new Size(680, 520);
            BackColor = Color.FromArgb(7, 10, 14);
            ForeColor = Color.FromArgb(236, 245, 240);
            DoubleBuffered = true;

            try
            {
                Icon = Icon.ExtractAssociatedIcon(_launcherExePath);
            }
            catch { }

            Paint += delegate(object s, PaintEventArgs e)
            {
                using (Pen borderPen = new Pen(Color.FromArgb(26, 198, 102), 1.6f))
                {
                    e.Graphics.DrawRectangle(borderPen, 0, 0, ClientSize.Width - 1, ClientSize.Height - 1);
                }
            };

            // Barra de título oscura arrastrable
            _titleBar = new Panel();
            _titleBar.Bounds = new Rectangle(1, 1, ClientSize.Width - 2, 34);
            _titleBar.BackColor = Color.FromArgb(10, 14, 19);
            _titleBar.MouseDown += OnTitleBarMouseDown;
            Controls.Add(_titleBar);

            Label lblTitle = new Label();
            lblTitle.Text = "THE LAST MAN STANDING  //  PORTABLE LAUNCHER";
            lblTitle.Font = new Font("Segoe UI", 8.8F, FontStyle.Bold);
            lblTitle.ForeColor = Color.FromArgb(146, 178, 162);
            lblTitle.Bounds = new Rectangle(14, 8, 440, 20);
            lblTitle.MouseDown += OnTitleBarMouseDown;
            _titleBar.Controls.Add(lblTitle);

            Button btnMin = CreateCaptionButton("—", ClientSize.Width - 74);
            btnMin.Click += delegate { WindowState = FormWindowState.Minimized; };
            _titleBar.Controls.Add(btnMin);

            Button btnClose = CreateCaptionButton("✕", ClientSize.Width - 38);
            btnClose.Click += delegate { Close(); };
            btnClose.MouseEnter += delegate { btnClose.BackColor = Color.FromArgb(170, 34, 38); };
            btnClose.MouseLeave += delegate { btnClose.BackColor = Color.FromArgb(10, 14, 19); };
            _titleBar.Controls.Add(btnClose);

            // Panel principal (Logo + Estado + Jugar + Configuración)
            _mainPanel = new Panel();
            _mainPanel.Bounds = new Rectangle(1, 36, ClientSize.Width - 2, ClientSize.Height - 37);
            _mainPanel.BackColor = Color.FromArgb(7, 10, 14);
            Controls.Add(_mainPanel);

            // Contenedor con borde neón para el logo
            Panel logoFrame = new Panel();
            logoFrame.Bounds = new Rectangle(24, 12, ClientSize.Width - 50, 232);
            logoFrame.BackColor = Color.Black;
            logoFrame.Paint += delegate(object s, PaintEventArgs e)
            {
                using (Pen p = new Pen(Color.FromArgb(24, 110, 62), 1.4f))
                {
                    e.Graphics.DrawRectangle(p, 0, 0, logoFrame.Width - 1, logoFrame.Height - 1);
                }
            };
            _mainPanel.Controls.Add(logoFrame);

            _logoBox = new PictureBox();
            _logoBox.Bounds = new Rectangle(2, 2, logoFrame.Width - 4, logoFrame.Height - 4);
            _logoBox.BackColor = Color.Black;
            _logoBox.SizeMode = PictureBoxSizeMode.Zoom;
            _logoBox.Image = LoadEmbeddedLogo();
            logoFrame.Controls.Add(_logoBox);

            // Tarjeta de estado de versión y GitHub
            Panel statusCard = new Panel();
            statusCard.Bounds = new Rectangle(24, 256, ClientSize.Width - 50, 118);
            statusCard.BackColor = Color.FromArgb(12, 16, 22);
            statusCard.Paint += delegate(object s, PaintEventArgs e)
            {
                using (Pen p = new Pen(Color.FromArgb(30, 44, 52), 1.2f))
                {
                    e.Graphics.DrawRectangle(p, 0, 0, statusCard.Width - 1, statusCard.Height - 1);
                }
            };
            _mainPanel.Controls.Add(statusCard);

            _lblStatusTitle = new Label();
            _lblStatusTitle.Text = "Verificando actualizaciones en GitHub...";
            _lblStatusTitle.Font = new Font("Segoe UI", 10.5F, FontStyle.Bold);
            _lblStatusTitle.ForeColor = Color.FromArgb(46, 236, 132);
            _lblStatusTitle.Bounds = new Rectangle(14, 10, statusCard.Width - 62, 22);
            statusCard.Controls.Add(_lblStatusTitle);

            _btnRefresh = new NeonButton();
            _btnRefresh.Text = "↻";
            _btnRefresh.Font = new Font("Segoe UI", 11F, FontStyle.Bold);
            _btnRefresh.Bounds = new Rectangle(statusCard.Width - 42, 8, 30, 26);
            _btnRefresh.NormalBg = Color.FromArgb(14, 20, 26);
            _btnRefresh.HoverBg = Color.FromArgb(20, 36, 30);
            _btnRefresh.BorderColor = Color.FromArgb(52, 120, 84);
            _btnRefresh.Click += delegate
            {
                if (!_isBusy) StartGitHubCheckAsync();
            };
            statusCard.Controls.Add(_btnRefresh);

            _lblStatusDetail = new Label();
            _lblStatusDetail.Text = "Repositorio: github.com/rontubot/FIGHTGAME (rama main)";
            _lblStatusDetail.Font = new Font("Segoe UI", 8.8F, FontStyle.Regular);
            _lblStatusDetail.ForeColor = Color.FromArgb(174, 188, 196);
            _lblStatusDetail.Bounds = new Rectangle(14, 34, statusCard.Width - 28, 20);
            statusCard.Controls.Add(_lblStatusDetail);

            _lblCommitInfo = new Label();
            _lblCommitInfo.Text = "Local: comprobando...  |  GitHub: comprobando...";
            _lblCommitInfo.Font = new Font("Consolas", 8.5F, FontStyle.Regular);
            _lblCommitInfo.ForeColor = Color.FromArgb(132, 152, 164);
            _lblCommitInfo.Bounds = new Rectangle(14, 56, statusCard.Width - 28, 18);
            statusCard.Controls.Add(_lblCommitInfo);

            _progressBar = new NeonProgressBar();
            _progressBar.Bounds = new Rectangle(14, 82, statusCard.Width - 28, 24);
            _progressBar.Value = 0;
            _progressBar.OverlayText = "Listo";
            statusCard.Controls.Add(_progressBar);

            // Botones principales inferiores
            _btnPlay = new NeonButton();
            _btnPlay.Text = "JUGAR";
            _btnPlay.Font = new Font("Segoe UI", 13.5F, FontStyle.Bold);
            _btnPlay.Bounds = new Rectangle(24, 392, 412, 58);
            _btnPlay.NormalBg = Color.FromArgb(12, 54, 32);
            _btnPlay.HoverBg = Color.FromArgb(18, 92, 52);
            _btnPlay.PressedBg = Color.FromArgb(8, 42, 24);
            _btnPlay.BorderColor = Color.FromArgb(30, 242, 126);
            _btnPlay.ForeColor = Color.White;
            _btnPlay.Click += OnPlayButtonClick;
            _mainPanel.Controls.Add(_btnPlay);

            _btnSettings = new NeonButton();
            _btnSettings.Text = "CONFIGURACIÓN";
            _btnSettings.Font = new Font("Segoe UI", 10.5F, FontStyle.Bold);
            _btnSettings.Bounds = new Rectangle(450, 392, 204, 58);
            _btnSettings.NormalBg = Color.FromArgb(16, 20, 26);
            _btnSettings.HoverBg = Color.FromArgb(24, 32, 40);
            _btnSettings.PressedBg = Color.FromArgb(12, 16, 22);
            _btnSettings.BorderColor = Color.FromArgb(92, 122, 110);
            _btnSettings.ForeColor = Color.FromArgb(224, 236, 230);
            _btnSettings.Click += delegate { ShowSettingsView(true); };
            _mainPanel.Controls.Add(_btnSettings);

            Label lblFooter = new Label();
            lblFooter.Text = "Portable — Sin instalador tradicional. Resolución y calidad aplicables antes de iniciar.";
            lblFooter.Font = new Font("Segoe UI", 8.0F, FontStyle.Regular);
            lblFooter.ForeColor = Color.FromArgb(100, 114, 122);
            lblFooter.TextAlign = ContentAlignment.MiddleCenter;
            lblFooter.Bounds = new Rectangle(24, 456, ClientSize.Width - 50, 18);
            _mainPanel.Controls.Add(lblFooter);

            // Panel de Configuración integrado
            BuildSettingsPanel();
        }

        private void BuildSettingsPanel()
        {
            _settingsPanel = new Panel();
            _settingsPanel.Bounds = new Rectangle(1, 36, ClientSize.Width - 2, ClientSize.Height - 37);
            _settingsPanel.BackColor = Color.FromArgb(7, 10, 14);
            _settingsPanel.Visible = false;
            Controls.Add(_settingsPanel);

            Label lblHeader = new Label();
            lblHeader.Text = "CONFIGURACIÓN DEL JUEGO Y LAUNCHER";
            lblHeader.Font = new Font("Segoe UI", 13.0F, FontStyle.Bold);
            lblHeader.ForeColor = Color.FromArgb(46, 236, 132);
            lblHeader.Bounds = new Rectangle(28, 18, 520, 28);
            _settingsPanel.Controls.Add(lblHeader);

            Label lblSub = new Label();
            lblSub.Text = "Ajusta resolución, pantalla y calidad gráfica antes de entrar al combate.";
            lblSub.Font = new Font("Segoe UI", 8.8F, FontStyle.Regular);
            lblSub.ForeColor = Color.FromArgb(150, 164, 174);
            lblSub.Bounds = new Rectangle(28, 46, 560, 20);
            _settingsPanel.Controls.Add(lblSub);

            // Caja de opciones de video
            Panel videoBox = new Panel();
            videoBox.Bounds = new Rectangle(28, 76, ClientSize.Width - 58, 184);
            videoBox.BackColor = Color.FromArgb(12, 16, 22);
            videoBox.Paint += delegate(object s, PaintEventArgs e)
            {
                using (Pen p = new Pen(Color.FromArgb(30, 44, 52), 1.2f))
                {
                    e.Graphics.DrawRectangle(p, 0, 0, videoBox.Width - 1, videoBox.Height - 1);
                }
            };
            _settingsPanel.Controls.Add(videoBox);

            // 1. Resolución
            AddSettingLabel(videoBox, "Resolución de Video", 18, 22);
            _cmbResolution = CreateDarkComboBox(230, 18, 368);
            for (int i = 0; i < RESOLUTIONS.Length; i++)
            {
                _cmbResolution.Items.Add(RESOLUTIONS[i]);
            }
            videoBox.Controls.Add(_cmbResolution);

            // 2. Modo de pantalla
            AddSettingLabel(videoBox, "Modo de Pantalla", 18, 76);
            _cmbWindowMode = CreateDarkComboBox(230, 72, 368);
            for (int i = 0; i < WINDOW_MODE_LABELS.Length; i++)
            {
                _cmbWindowMode.Items.Add(WINDOW_MODE_LABELS[i]);
            }
            videoBox.Controls.Add(_cmbWindowMode);

            // 3. Calidad gráfica
            AddSettingLabel(videoBox, "Calidad Gráfica", 18, 130);
            _cmbQuality = CreateDarkComboBox(230, 126, 368);
            for (int i = 0; i < QUALITY_LABELS.Length; i++)
            {
                _cmbQuality.Items.Add(QUALITY_LABELS[i]);
            }
            videoBox.Controls.Add(_cmbQuality);

            // Caja de almacenamiento portable y mantenimiento
            Panel storageBox = new Panel();
            storageBox.Bounds = new Rectangle(28, 274, ClientSize.Width - 58, 118);
            storageBox.BackColor = Color.FromArgb(12, 16, 22);
            storageBox.Paint += delegate(object s, PaintEventArgs e)
            {
                using (Pen p = new Pen(Color.FromArgb(30, 44, 52), 1.2f))
                {
                    e.Graphics.DrawRectangle(p, 0, 0, storageBox.Width - 1, storageBox.Height - 1);
                }
            };
            _settingsPanel.Controls.Add(storageBox);

            Label lblDirTitle = new Label();
            lblDirTitle.Text = "Carpeta Portable del Build en esta PC:";
            lblDirTitle.Font = new Font("Segoe UI", 9.0F, FontStyle.Bold);
            lblDirTitle.ForeColor = Color.FromArgb(206, 220, 214);
            lblDirTitle.Bounds = new Rectangle(18, 12, 400, 20);
            storageBox.Controls.Add(lblDirTitle);

            _lblGamePath = new Label();
            _lblGamePath.Text = _gameDir;
            _lblGamePath.Font = new Font("Consolas", 8.5F, FontStyle.Regular);
            _lblGamePath.ForeColor = Color.FromArgb(126, 152, 142);
            _lblGamePath.Bounds = new Rectangle(18, 34, storageBox.Width - 36, 20);
            storageBox.Controls.Add(_lblGamePath);

            _btnOpenFolder = new NeonButton();
            _btnOpenFolder.Text = "ABRIR CARPETA DEL JUEGO";
            _btnOpenFolder.Font = new Font("Segoe UI", 9.0F, FontStyle.Bold);
            _btnOpenFolder.Bounds = new Rectangle(18, 64, 214, 38);
            _btnOpenFolder.NormalBg = Color.FromArgb(16, 22, 28);
            _btnOpenFolder.HoverBg = Color.FromArgb(24, 36, 44);
            _btnOpenFolder.BorderColor = Color.FromArgb(72, 134, 108);
            _btnOpenFolder.Click += OnOpenGameFolderClick;
            storageBox.Controls.Add(_btnOpenFolder);

            _btnCheckUpdates = new NeonButton();
            _btnCheckUpdates.Text = "BUSCAR ACTUALIZACIONES";
            _btnCheckUpdates.Font = new Font("Segoe UI", 9.0F, FontStyle.Bold);
            _btnCheckUpdates.Bounds = new Rectangle(244, 64, 198, 38);
            _btnCheckUpdates.NormalBg = Color.FromArgb(16, 22, 28);
            _btnCheckUpdates.HoverBg = Color.FromArgb(24, 36, 44);
            _btnCheckUpdates.BorderColor = Color.FromArgb(72, 134, 108);
            _btnCheckUpdates.Click += delegate
            {
                SaveSettingsFromControls();
                ShowSettingsView(false);
                if (!_isBusy) StartGitHubCheckAsync();
            };
            storageBox.Controls.Add(_btnCheckUpdates);

            _btnUninstall = new NeonButton();
            _btnUninstall.Text = "DESINSTALAR";
            _btnUninstall.Font = new Font("Segoe UI", 9.0F, FontStyle.Bold);
            _btnUninstall.Bounds = new Rectangle(454, 64, 146, 38);
            _btnUninstall.NormalBg = Color.FromArgb(52, 14, 18);
            _btnUninstall.HoverBg = Color.FromArgb(92, 22, 28);
            _btnUninstall.PressedBg = Color.FromArgb(40, 10, 14);
            _btnUninstall.BorderColor = Color.FromArgb(228, 66, 76);
            _btnUninstall.ForeColor = Color.FromArgb(255, 224, 226);
            _btnUninstall.Click += OnUninstallClick;
            storageBox.Controls.Add(_btnUninstall);

            // Botón Guardar y Volver
            _btnSaveBack = new NeonButton();
            _btnSaveBack.Text = "GUARDAR Y VOLVER";
            _btnSaveBack.Font = new Font("Segoe UI", 11.0F, FontStyle.Bold);
            _btnSaveBack.Bounds = new Rectangle(28, 410, ClientSize.Width - 58, 50);
            _btnSaveBack.NormalBg = Color.FromArgb(12, 54, 32);
            _btnSaveBack.HoverBg = Color.FromArgb(18, 92, 52);
            _btnSaveBack.BorderColor = Color.FromArgb(30, 242, 126);
            _btnSaveBack.Click += delegate
            {
                SaveSettingsFromControls();
                ShowSettingsView(false);
            };
            _settingsPanel.Controls.Add(_btnSaveBack);

            SyncControlsFromConfig();
        }

        private Button CreateCaptionButton(string symbol, int x)
        {
            Button btn = new Button();
            btn.Text = symbol;
            btn.FlatStyle = FlatStyle.Flat;
            btn.FlatAppearance.BorderSize = 0;
            btn.BackColor = Color.FromArgb(10, 14, 19);
            btn.ForeColor = Color.FromArgb(186, 200, 194);
            btn.Font = new Font("Segoe UI", 9.5F, FontStyle.Bold);
            btn.Bounds = new Rectangle(x, 0, 36, 34);
            btn.Cursor = Cursors.Hand;
            btn.MouseEnter += delegate { btn.BackColor = Color.FromArgb(26, 36, 44); };
            btn.MouseLeave += delegate { btn.BackColor = Color.FromArgb(10, 14, 19); };
            return btn;
        }

        private void AddSettingLabel(Control parent, string text, int x, int y)
        {
            Label lbl = new Label();
            lbl.Text = text;
            lbl.Font = new Font("Segoe UI", 10.0F, FontStyle.Bold);
            lbl.ForeColor = Color.FromArgb(218, 230, 224);
            lbl.Bounds = new Rectangle(x, y, 200, 24);
            parent.Controls.Add(lbl);
        }

        private ComboBox CreateDarkComboBox(int x, int y, int width)
        {
            ComboBox cb = new ComboBox();
            cb.DropDownStyle = ComboBoxStyle.DropDownList;
            cb.FlatStyle = FlatStyle.Flat;
            cb.BackColor = Color.FromArgb(20, 26, 34);
            cb.ForeColor = Color.FromArgb(236, 246, 240);
            cb.Font = new Font("Segoe UI", 9.8F, FontStyle.Regular);
            cb.Bounds = new Rectangle(x, y, width, 28);
            return cb;
        }

        private void OnTitleBarMouseDown(object sender, MouseEventArgs e)
        {
            if (e.Button == MouseButtons.Left)
            {
                ReleaseCapture();
                SendMessage(Handle, 0xA1, 0x2, 0);
            }
        }

        private void ShowSettingsView(bool show)
        {
            if (_isBusy) return;
            _inSettingsView = show;
            if (show)
            {
                SyncControlsFromConfig();
                _lblGamePath.Text = Path.Combine(_gameDir, GAME_EXE_NAME);
            }
            _mainPanel.Visible = !show;
            _settingsPanel.Visible = show;
        }

        private void SyncControlsFromConfig()
        {
            int resIdx = Array.IndexOf(RESOLUTIONS, _config.Resolution);
            if (resIdx < 0) resIdx = 0;
            if (_cmbResolution != null && _cmbResolution.Items.Count > resIdx)
            {
                _cmbResolution.SelectedIndex = resIdx;
            }

            int modeIdx = Array.IndexOf(WINDOW_MODE_VALUES, _config.WindowMode);
            if (modeIdx < 0) modeIdx = 2;
            if (_cmbWindowMode != null && _cmbWindowMode.Items.Count > modeIdx)
            {
                _cmbWindowMode.SelectedIndex = modeIdx;
            }

            int qIdx = _config.Quality;
            if (qIdx < 0 || qIdx > 2) qIdx = 2;
            if (_cmbQuality != null && _cmbQuality.Items.Count > qIdx)
            {
                _cmbQuality.SelectedIndex = qIdx;
            }
        }

        private void SaveSettingsFromControls()
        {
            if (_cmbResolution != null && _cmbResolution.SelectedIndex >= 0)
            {
                _config.Resolution = RESOLUTIONS[_cmbResolution.SelectedIndex];
            }
            if (_cmbWindowMode != null && _cmbWindowMode.SelectedIndex >= 0)
            {
                _config.WindowMode = WINDOW_MODE_VALUES[_cmbWindowMode.SelectedIndex];
            }
            if (_cmbQuality != null && _cmbQuality.SelectedIndex >= 0)
            {
                _config.Quality = _cmbQuality.SelectedIndex;
            }
            SaveConfig();
        }

        private void LoadConfig()
        {
            try
            {
                if (File.Exists(_configPath))
                {
                    JavaScriptSerializer ser = new JavaScriptSerializer();
                    LauncherConfig loaded = ser.Deserialize<LauncherConfig>(File.ReadAllText(_configPath, Encoding.UTF8));
                    if (loaded != null)
                    {
                        _config = loaded;
                    }
                }
            }
            catch { }
        }

        private void SaveConfig()
        {
            try
            {
                string dir = Path.GetDirectoryName(_configPath);
                if (!string.IsNullOrEmpty(dir) && !Directory.Exists(dir))
                {
                    Directory.CreateDirectory(dir);
                }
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
            catch
            {
                _localVersion = null;
            }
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

        private void ApplyLocalStateToUI()
        {
            bool installed = IsGameInstalledLocally();
            _lblCommitInfo.Text = string.Format("Local: {0}  |  GitHub ({1}): verificando...", GetLocalShortCommit(), BRANCH_NAME);
            _btnPlay.Text = installed ? "JUGAR" : "DESCARGAR Y JUGAR";
        }

        private void SetBusy(bool busy)
        {
            _isBusy = busy;
            _btnPlay.Enabled = !busy;
            _btnSettings.Enabled = !busy;
            _btnRefresh.Enabled = !busy;
            if (_btnUninstall != null) _btnUninstall.Enabled = !busy;
            if (_btnCheckUpdates != null) _btnCheckUpdates.Enabled = !busy;
        }

        private void StartGitHubCheckAsync()
        {
            SetBusy(true);
            _lblStatusTitle.Text = "Verificando último commit en GitHub...";
            _lblStatusTitle.ForeColor = Color.FromArgb(110, 214, 255);
            _lblStatusDetail.Text = string.Format("Consultando github.com/{0}/{1} ({2})...", REPO_OWNER, REPO_NAME, BRANCH_NAME);
            _progressBar.Value = 18;
            _progressBar.OverlayText = "Conectando con GitHub...";

            Thread worker = new Thread(delegate()
            {
                RemoteCheckResult res = FetchRemoteGitHubInfo();
                BeginInvoke((MethodInvoker)delegate()
                {
                    _remoteResult = res;
                    LoadLocalVersion();
                    SetBusy(false);
                    RenderCheckResult();
                });
            });
            worker.IsBackground = true;
            worker.Start();
        }

        private RemoteCheckResult FetchRemoteGitHubInfo()
        {
            RemoteCheckResult res = new RemoteCheckResult();
            JavaScriptSerializer ser = new JavaScriptSerializer();

            try
            {
                // 1. Consultar el último commit en rama main
                string commitUrl = string.Format("https://api.github.com/repos/{0}/{1}/commits/{2}", REPO_OWNER, REPO_NAME, BRANCH_NAME);
                string commitJson = HttpGetString(commitUrl);
                Dictionary<string, object> commitDict = ser.DeserializeObject(commitJson) as Dictionary<string, object>;
                if (commitDict != null && commitDict.ContainsKey("sha"))
                {
                    res.MainCommitSha = Convert.ToString(commitDict["sha"]);
                    res.MainCommitShort = res.MainCommitSha.Length >= 7 ? res.MainCommitSha.Substring(0, 7) : res.MainCommitSha;
                    if (commitDict.ContainsKey("commit"))
                    {
                        Dictionary<string, object> inner = commitDict["commit"] as Dictionary<string, object>;
                        if (inner != null && inner.ContainsKey("message"))
                        {
                            string msg = Convert.ToString(inner["message"]);
                            int nl = msg.IndexOf('\n');
                            res.MainCommitMessage = nl > 0 ? msg.Substring(0, nl).Trim() : msg.Trim();
                        }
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

            // 2. Consultar el Release `latest` con el build Windows compilado automáticamente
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
            req.UserAgent = "TheLastManStanding-Launcher/1.0";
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

            if (_remoteResult == null || !_remoteResult.OnlineOk)
            {
                if (installed)
                {
                    _lblStatusTitle.Text = "Modo sin conexión — Build local lista";
                    _lblStatusTitle.ForeColor = Color.FromArgb(245, 198, 72);
                    _lblStatusDetail.Text = "No se pudo contactar con GitHub, pero puedes jugar la versión descargada.";
                    _lblCommitInfo.Text = string.Format("Local: {0}  |  GitHub: sin conexión", localShort);
                    _progressBar.Value = 100;
                    _progressBar.OverlayText = "Listo (Offline)";
                    _btnPlay.Text = "JUGAR (SIN CONEXIÓN)";
                    _btnPlay.Enabled = true;
                }
                else
                {
                    _lblStatusTitle.Text = "Sin conexión a GitHub";
                    _lblStatusTitle.ForeColor = Color.FromArgb(238, 86, 92);
                    _lblStatusDetail.Text = "Conéctate a internet y presiona ↻ para descargar la última versión del juego.";
                    _lblCommitInfo.Text = string.Format("Local: {0}  |  Error: {1}", localShort, _remoteResult != null ? _remoteResult.ErrorText : "red");
                    _progressBar.Value = 0;
                    _progressBar.OverlayText = "Sin conexión";
                    _btnPlay.Text = "REINTENTAR CONEXIÓN";
                    _btnPlay.Enabled = true;
                }
                return;
            }

            string msgClean = string.IsNullOrEmpty(_remoteResult.MainCommitMessage) ? "Último cambio en main" : _remoteResult.MainCommitMessage;
            if (msgClean.Length > 68) msgClean = msgClean.Substring(0, 65) + "...";

            if (!_remoteResult.HasReleaseAsset)
            {
                if (installed)
                {
                    _lblStatusTitle.Text = "Compilando nueva versión en GitHub...";
                    _lblStatusTitle.ForeColor = Color.FromArgb(245, 198, 72);
                    _lblStatusDetail.Text = string.Format("Último commit ({0}): {1}", _remoteResult.MainCommitShort, msgClean);
                    _lblCommitInfo.Text = string.Format("Local: {0}  |  GitHub main: {1} (build en proceso)", localShort, _remoteResult.MainCommitShort);
                    _progressBar.Value = 100;
                    _progressBar.OverlayText = "Puedes jugar la versión local";
                    _btnPlay.Text = "JUGAR VERSIÓN LOCAL";
                }
                else
                {
                    _lblStatusTitle.Text = "Esperando compilación en GitHub Actions...";
                    _lblStatusTitle.ForeColor = Color.FromArgb(245, 198, 72);
                    _lblStatusDetail.Text = "GitHub está generando el paquete Windows de este commit. Reintenta en ~1-2 min (↻).";
                    _lblCommitInfo.Text = string.Format("Local: no instalado  |  GitHub main: {0}", _remoteResult.MainCommitShort);
                    _progressBar.Value = 0;
                    _progressBar.OverlayText = "Build en progreso en GitHub";
                    _btnPlay.Text = "RECOMPROBAR GITHUB";
                }
                return;
            }

            bool buildBehindMain = !string.IsNullOrEmpty(_remoteResult.MainCommitSha)
                && !string.IsNullOrEmpty(_remoteResult.ReleaseCommitSha)
                && !string.Equals(_remoteResult.MainCommitSha, _remoteResult.ReleaseCommitSha, StringComparison.OrdinalIgnoreCase);

            if (!installed)
            {
                double mb = _remoteResult.ZipSizeBytes / (1024.0 * 1024.0);
                _lblStatusTitle.Text = "Listo para descargar THE LAST MAN STANDING";
                _lblStatusTitle.ForeColor = Color.FromArgb(46, 236, 132);
                _lblStatusDetail.Text = string.Format("Último commit: {0}", msgClean);
                _lblCommitInfo.Text = string.Format("Local: no instalado  |  Build GitHub: {0} ({1:0.0} MB)", _remoteResult.ReleaseCommitShort, mb);
                _progressBar.Value = 0;
                _progressBar.OverlayText = "Listo para descargar";
                _btnPlay.Text = "DESCARGAR Y JUGAR";
            }
            else if (NeedsUpdateOrDownload())
            {
                double mb = _remoteResult.ZipSizeBytes / (1024.0 * 1024.0);
                _lblStatusTitle.Text = "Actualización disponible en GitHub";
                _lblStatusTitle.ForeColor = Color.FromArgb(62, 224, 255);
                _lblStatusDetail.Text = string.Format("Novedad: {0}", msgClean);
                _lblCommitInfo.Text = string.Format("Local: {0}  ->  Nueva versión: {1} ({2:0.0} MB)", localShort, _remoteResult.ReleaseCommitShort, mb);
                _progressBar.Value = 0;
                _progressBar.OverlayText = "Actualización pendiente";
                _btnPlay.Text = "ACTUALIZAR Y JUGAR";
            }
            else
            {
                _lblStatusTitle.Text = buildBehindMain
                    ? "Instalado (commit más reciente compilándose en GitHub)"
                    : "Actualizado al último commit de GitHub";
                _lblStatusTitle.ForeColor = buildBehindMain ? Color.FromArgb(245, 198, 72) : Color.FromArgb(46, 236, 132);
                _lblStatusDetail.Text = string.Format("Commit activo: {0}", msgClean);
                _lblCommitInfo.Text = string.Format("Local: {0}  |  GitHub: {1}  |  {2} ({3})",
                    localShort,
                    _remoteResult.ReleaseCommitShort,
                    _config.Resolution,
                    GetQualityShortName(_config.Quality));
                _progressBar.Value = 100;
                _progressBar.OverlayText = "Actualizado — Listo para jugar";
                _btnPlay.Text = "JUGAR";
            }
        }

        private string GetQualityShortName(int q)
        {
            if (q == 0) return "Rendimiento";
            if (q == 1) return "Equilibrado";
            return "Alto";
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
                LaunchInstalledGame();
            }
        }

        private void StartDownloadAndInstallAsync()
        {
            SetBusy(true);
            bool isUpdate = IsGameInstalledLocally();
            _lblStatusTitle.Text = isUpdate ? "Descargando actualización desde GitHub..." : "Descargando juego desde GitHub...";
            _lblStatusTitle.ForeColor = Color.FromArgb(62, 224, 255);
            _progressBar.Value = 2;
            _progressBar.OverlayText = "Iniciando descarga...";

            string zipUrl = _remoteResult.ZipDownloadUrl;
            long expectedBytes = _remoteResult.ZipSizeBytes;
            string commitSha = !string.IsNullOrEmpty(_remoteResult.ReleaseCommitSha)
                ? _remoteResult.ReleaseCommitSha
                : _remoteResult.MainCommitSha;
            string commitShort = commitSha.Length >= 7 ? commitSha.Substring(0, 7) : commitSha;
            string commitMsg = _remoteResult.MainCommitMessage;

            Thread worker = new Thread(delegate()
            {
                string zipTempPath = Path.Combine(Path.GetTempPath(), "TLMS_Update_" + Guid.NewGuid().ToString("N") + ".zip");
                string stageDir = Path.Combine(_gameDir, "_update_staging");

                try
                {
                    // Cerrar cualquier proceso previo del juego antes de actualizar
                    KillRunningGameProcesses();

                    Directory.CreateDirectory(_gameDir);

                    // 1. Descarga por streaming con progreso real
                    HttpWebRequest req = (HttpWebRequest)WebRequest.Create(zipUrl);
                    req.UserAgent = "TheLastManStanding-Launcher/1.0";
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
                                        _progressBar.OverlayText = string.Format("Descargando {0:0.0} / {1:0.0} MB ({2:0}%)", curMb, totMb, (cur * 100.0 / tot));
                                    }
                                    else
                                    {
                                        _progressBar.Value = 45;
                                        _progressBar.OverlayText = string.Format("Descargando {0:0.0} MB...", curMb);
                                    }
                                });
                            }
                        }
                    }

                    // 2. Extracción limpia en carpeta temporal
                    BeginInvoke((MethodInvoker)delegate()
                    {
                        _lblStatusTitle.Text = "Instalando actualización portable...";
                        _progressBar.Value = 86;
                        _progressBar.OverlayText = "Extrayendo archivos del juego...";
                    });

                    if (Directory.Exists(stageDir))
                    {
                        Directory.Delete(stageDir, true);
                    }
                    Directory.CreateDirectory(stageDir);
                    ZipFile.ExtractToDirectory(zipTempPath, stageDir);

                    // Copiar archivos extraídos a la carpeta portable final
                    BeginInvoke((MethodInvoker)delegate()
                    {
                        _progressBar.Value = 94;
                        _progressBar.OverlayText = "Actualizando ejecutable...";
                    });

                    CopyDirectoryOverwrite(stageDir, _gameDir);

                    // Guardar version.json sincronizado con el commit exacto descargado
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
                        _progressBar.OverlayText = "Actualización completada — Iniciando juego...";
                        SetBusy(false);
                        RenderCheckResult();
                        LaunchInstalledGame();
                    });
                }
                catch (Exception ex)
                {
                    try { if (Directory.Exists(stageDir)) Directory.Delete(stageDir, true); } catch { }
                    try { if (File.Exists(zipTempPath)) File.Delete(zipTempPath); } catch { }

                    BeginInvoke((MethodInvoker)delegate()
                    {
                        SetBusy(false);
                        _lblStatusTitle.Text = "Error al descargar o instalar actualización";
                        _lblStatusTitle.ForeColor = Color.FromArgb(238, 86, 92);
                        _lblStatusDetail.Text = ex.Message;
                        _progressBar.Value = 0;
                        _progressBar.OverlayText = "Error de descarga";
                        MessageBox.Show(
                            "No se pudo completar la descarga/actualización:\n\n" + ex.Message,
                            "THE LAST MAN STANDING — Launcher",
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
                string fileName = Path.GetFileName(files[i]);
                string destFile = Path.Combine(destDir, fileName);
                File.Copy(files[i], destFile, true);
            }
            string[] subDirs = Directory.GetDirectories(sourceDir);
            for (int i = 0; i < subDirs.Length; i++)
            {
                string dirName = Path.GetFileName(subDirs[i]);
                if (string.Equals(dirName, "_update_staging", StringComparison.OrdinalIgnoreCase)) continue;
                CopyDirectoryOverwrite(subDirs[i], Path.Combine(destDir, dirName));
            }
        }

        private void LaunchInstalledGame()
        {
            string exePath = GetGameExePath();
            if (!File.Exists(exePath))
            {
                MessageBox.Show(
                    "No se encontró el ejecutable del juego en:\n" + exePath + "\n\nVuelve a buscar actualizaciones para descargarlo.",
                    "THE LAST MAN STANDING",
                    MessageBoxButtons.OK,
                    MessageBoxIcon.Warning
                );
                return;
            }

            // Construir argumentos de resolución, modo ventana y calidad gráfica para Godot + SettingsManager.gd
            StringBuilder args = new StringBuilder();
            if (_config.WindowMode == "fullscreen")
            {
                args.Append("--fullscreen ");
            }
            else if (_config.WindowMode == "borderless")
            {
                args.Append("--windowed --resolution ");
                args.Append(_config.Resolution);
                args.Append(" ");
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
                psi.UseShellExecute = true;
                Process.Start(psi);

                _lblStatusTitle.Text = "Ejecutando THE LAST MAN STANDING...";
                _lblStatusTitle.ForeColor = Color.FromArgb(46, 236, 132);
                _lblStatusDetail.Text = string.Format("Iniciado en {0} | Calidad: {1}", _config.Resolution, GetQualityShortName(_config.Quality));
                WindowState = FormWindowState.Minimized;
            }
            catch (Exception ex)
            {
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
                if (!Directory.Exists(_gameDir))
                {
                    Directory.CreateDirectory(_gameDir);
                }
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
                "• Carpeta del juego y ejecutable: " + _gameDir + "\n" +
                "• Configuración del launcher y ajustes guardados del juego\n" +
                "• Este ejecutable del Launcher (" + Path.GetFileName(_launcherExePath) + ")\n\n" +
                "Esta acción eliminará toda la aplicación sin dejar rastros.",
                "Desinstalar THE LAST MAN STANDING",
                MessageBoxButtons.YesNo,
                MessageBoxIcon.Warning
            );

            if (confirm != DialogResult.Yes) return;

            SetBusy(true);
            try
            {
                KillRunningGameProcesses();

                // 1. Eliminar carpeta del build descargado del juego
                if (Directory.Exists(_gameDir))
                {
                    Directory.Delete(_gameDir, true);
                }

                // 2. Eliminar configuración del launcher
                if (File.Exists(_configPath))
                {
                    File.Delete(_configPath);
                }

                // 3. Eliminar ajustes guardados de Godot en %APPDATA%\Godot\app_userdata
                string appData = Environment.GetFolderPath(Environment.SpecialFolder.ApplicationData);
                string[] userDataNames = new string[]
                {
                    "Project Alleyway - Modular 3D Brawler",
                    "THE LAST MAN STANDING"
                };
                for (int i = 0; i < userDataNames.Length; i++)
                {
                    string udPath = Path.Combine(Path.Combine(Path.Combine(appData, "Godot"), "app_userdata"), userDataNames[i]);
                    if (Directory.Exists(udPath))
                    {
                        try { Directory.Delete(udPath, true); } catch { }
                    }
                }

                // 4. Programar autolimpieza silenciosa del propio launcher .exe al cerrar
                string selfBat = string.Format(
                    "/C ping 127.0.0.1 -n 3 > nul & del /f /q \"{0}\"",
                    _launcherExePath
                );
                ProcessStartInfo delPsi = new ProcessStartInfo("cmd.exe", selfBat);
                delPsi.CreateNoWindow = true;
                delPsi.UseShellExecute = false;
                delPsi.WindowStyle = ProcessWindowStyle.Hidden;
                Process.Start(delPsi);

                MessageBox.Show(
                    "THE LAST MAN STANDING y su launcher han sido desinstalados completamente de tu PC.",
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
                    "Ocurrió un error al desinstalar algunos archivos:\n\n" + ex.Message,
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
        private static void Main()
        {
            try { SetProcessDPIAware(); } catch { }
            Application.EnableVisualStyles();
            Application.SetCompatibleTextRenderingDefault(false);
            Application.Run(new MainForm());
        }
    }
}
