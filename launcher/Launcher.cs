using System;
using System.Collections.Generic;
using System.ComponentModel;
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

    internal static class BrandStyle
    {
        public static readonly Color Obsidian = Color.FromArgb(4, 6, 8);
        public static readonly Color PanelDark = Color.FromArgb(10, 14, 18);
        public static readonly Color NeonGreen = Color.FromArgb(34, 242, 132);
        public static readonly Color NeonCore = Color.FromArgb(218, 255, 234);
        public static readonly Color TextPrimary = Color.FromArgb(236, 246, 240);
        public static readonly Color TextMuted = Color.FromArgb(148, 160, 156);
        public static readonly Color TextSubtle = Color.FromArgb(98, 114, 110);
        public static readonly Color AccentCyan = Color.FromArgb(72, 224, 255);
        public static readonly Color AccentAmber = Color.FromArgb(245, 198, 76);
        public static readonly Color DangerRed = Color.FromArgb(238, 86, 92);

        private static string _displayFamily = null;
        private static readonly Dictionary<string, Font> _fontCache = new Dictionary<string, Font>();

        public static string DisplayFontFamily
        {
            get
            {
                if (_displayFamily != null) return _displayFamily;
                string[] preferred = new string[]
                {
                    "Bahnschrift SemiCondensed",
                    "Bahnschrift Condensed",
                    "Bahnschrift",
                    "Segoe UI Semibold",
                    "Segoe UI"
                };
                using (InstalledFontCollection ifc = new InstalledFontCollection())
                {
                    for (int p = 0; p < preferred.Length; p++)
                    {
                        for (int i = 0; i < ifc.Families.Length; i++)
                        {
                            if (string.Equals(ifc.Families[i].Name, preferred[p], StringComparison.OrdinalIgnoreCase))
                            {
                                _displayFamily = ifc.Families[i].Name;
                                return _displayFamily;
                            }
                        }
                    }
                }
                _displayFamily = "Segoe UI";
                return _displayFamily;
            }
        }

        public static Font MakeDisplayFont(float size, FontStyle style)
        {
            float qSize = (float)(Math.Round(size * 2.0) / 2.0);
            string key = qSize.ToString("0.0", CultureInfo.InvariantCulture) + "|" + ((int)style).ToString();
            Font cached;
            if (_fontCache.TryGetValue(key, out cached) && cached != null)
            {
                return cached;
            }
            Font created = new Font(DisplayFontFamily, qSize, style);
            _fontCache[key] = created;
            return created;
        }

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

        /// <summary>
        /// Dibuja los corchetes vectoriales verde neón característicos de THE LAST MAN STANDING (`⌜ ⌝ ⌞ ⌟`).
        /// </summary>
        public static void DrawNeonCornerBrackets(Graphics g, Rectangle r, float intensity, Color glowColor)
        {
            if (r.Width < 14 || r.Height < 14 || intensity <= 0.01f) return;
            float arm = Math.Min(11f, Math.Min(r.Width * 0.18f, r.Height * 0.34f));
            float x0 = r.Left;
            float y0 = r.Top;
            float x1 = r.Right;
            float y1 = r.Bottom;

            Color[] passes = new Color[]
            {
                Color.FromArgb((int)(56 * intensity), glowColor),
                Color.FromArgb((int)(165 * intensity), glowColor),
                Color.FromArgb((int)(242 * intensity), NeonCore)
            };
            float[] widths = new float[] { 4.8f, 2.4f, 1.2f };

            for (int p = 0; p < 3; p++)
            {
                using (Pen pen = new Pen(passes[p], widths[p]))
                {
                    pen.LineJoin = LineJoin.Round;
                    pen.StartCap = LineCap.Round;
                    pen.EndCap = LineCap.Round;
                    // Superior izquierda
                    g.DrawLines(pen, new PointF[] { new PointF(x0, y0 + arm), new PointF(x0, y0), new PointF(x0 + arm, y0) });
                    // Superior derecha
                    g.DrawLines(pen, new PointF[] { new PointF(x1 - arm, y0), new PointF(x1, y0), new PointF(x1, y0 + arm) });
                    // Inferior izquierda
                    g.DrawLines(pen, new PointF[] { new PointF(x0, y1 - arm), new PointF(x0, y1), new PointF(x0 + arm, y1) });
                    // Inferior derecha
                    g.DrawLines(pen, new PointF[] { new PointF(x1 - arm, y1), new PointF(x1, y1), new PointF(x1, y1 - arm) });
                }
            }
        }

        /// <summary>
        /// Emblema vectorial geométrico de THE LAST MAN STANDING (rombo + silueta del luchador)
        /// en el rincón inferior derecho al estilo del sello Bethesda Game Studios.
        /// </summary>
        public static void DrawBrandDiamondEmblem(Graphics g, float cx, float cy, float radius)
        {
            PointF[] outerDia = new PointF[]
            {
                new PointF(cx, cy - radius),
                new PointF(cx + radius, cy),
                new PointF(cx, cy + radius),
                new PointF(cx - radius, cy)
            };
            PointF[] innerDia = new PointF[]
            {
                new PointF(cx, cy - radius * 0.74f),
                new PointF(cx + radius * 0.74f, cy),
                new PointF(cx, cy + radius * 0.74f),
                new PointF(cx - radius * 0.74f, cy)
            };

            // Resplandor suave detrás del rombo
            using (GraphicsPath glowPath = new GraphicsPath())
            {
                glowPath.AddEllipse(cx - radius * 1.35f, cy - radius * 1.35f, radius * 2.7f, radius * 2.7f);
                using (PathGradientBrush pgb = new PathGradientBrush(glowPath))
                {
                    pgb.CenterColor = Color.FromArgb(42, NeonGreen);
                    pgb.SurroundColors = new Color[] { Color.FromArgb(0, 0, 0, 0) };
                    g.FillPath(pgb, glowPath);
                }
            }

            using (SolidBrush fill = new SolidBrush(Color.FromArgb(225, 8, 14, 14)))
            {
                g.FillPolygon(fill, outerDia);
            }
            using (Pen outerPen = new Pen(Color.FromArgb(205, 168, 196, 182), 1.6f))
            {
                g.DrawPolygon(outerPen, outerDia);
            }
            using (Pen innerPen = new Pen(Color.FromArgb(170, NeonGreen), 1.15f))
            {
                g.DrawPolygon(innerPen, innerDia);
            }

            // Silueta vectorial minimalista del luchador en el centro del rombo
            using (SolidBrush fig = new SolidBrush(Color.FromArgb(236, 232, 246, 238)))
            {
                float s = radius * 0.055f;
                // Cabeza
                g.FillEllipse(fig, cx - 2.3f * s, cy - 8.6f * s, 4.6f * s, 4.6f * s);
                // Torso geométrico
                PointF[] torso = new PointF[]
                {
                    new PointF(cx - 4.4f * s, cy - 3.2f * s),
                    new PointF(cx + 4.4f * s, cy - 3.2f * s),
                    new PointF(cx + 2.8f * s, cy + 3.2f * s),
                    new PointF(cx - 2.8f * s, cy + 3.2f * s)
                };
                g.FillPolygon(fig, torso);
                // Piernas firmes
                using (Pen legPen = new Pen(Color.FromArgb(236, 232, 246, 238), 2.1f * s))
                {
                    legPen.StartCap = LineCap.Round;
                    legPen.EndCap = LineCap.Round;
                    g.DrawLine(legPen, cx - 1.5f * s, cy + 3.0f * s, cx - 2.7f * s, cy + 9.2f * s);
                    g.DrawLine(legPen, cx + 1.5f * s, cy + 3.0f * s, cx + 2.7f * s, cy + 9.2f * s);
                }
            }
        }
    }

    /// <summary>
    /// Botón tipográfico derecho al estilo Bethesda Launcher (PLAY / OPTIONS / SUPPORT / EXIT),
    /// fusionado con los corchetes vectoriales verde neón de THE LAST MAN STANDING.
    /// </summary>
    public enum CaptionIconKind
    {
        Minimize,
        Maximize,
        Restore,
        Close
    }

    /// <summary>
    /// Botón vectorial minimalista para la barra superior (Minimizar, Maximizar/Restaurar y Cerrar).
    /// </summary>
    public class CaptionIconButton : Control
    {
        public CaptionIconKind Kind;
        private bool _hover = false;
        private bool _pressed = false;

        public CaptionIconButton(CaptionIconKind kind)
        {
            Kind = kind;
            SetStyle(
                ControlStyles.AllPaintingInWmPaint |
                ControlStyles.UserPaint |
                ControlStyles.OptimizedDoubleBuffer |
                ControlStyles.ResizeRedraw |
                ControlStyles.SupportsTransparentBackColor,
                true
            );
            BackColor = Color.Transparent;
            Cursor = Cursors.Hand;
        }

        protected override void OnMouseEnter(EventArgs e) { base.OnMouseEnter(e); _hover = true; Invalidate(); }
        protected override void OnMouseLeave(EventArgs e) { base.OnMouseLeave(e); _hover = false; _pressed = false; Invalidate(); }
        protected override void OnMouseDown(MouseEventArgs e) { base.OnMouseDown(e); if (e.Button == MouseButtons.Left) { _pressed = true; Invalidate(); } }
        protected override void OnMouseUp(MouseEventArgs e) { base.OnMouseUp(e); _pressed = false; Invalidate(); }

        protected override void OnPaint(PaintEventArgs e)
        {
            Graphics g = e.Graphics;
            g.SmoothingMode = SmoothingMode.AntiAlias;

            if (_hover || _pressed)
            {
                Color bg = (Kind == CaptionIconKind.Close)
                    ? (_pressed ? Color.FromArgb(220, 150, 26, 34) : Color.FromArgb(205, 192, 38, 46))
                    : (_pressed ? Color.FromArgb(190, 26, 48, 38) : Color.FromArgb(150, 22, 34, 30));
                using (GraphicsPath p = BrandStyle.RoundedRect(new Rectangle(1, 1, Width - 3, Height - 3), 4))
                using (SolidBrush br = new SolidBrush(bg))
                {
                    g.FillPath(br, p);
                }
            }

            Color fg = _hover
                ? (Kind == CaptionIconKind.Close ? Color.White : BrandStyle.NeonCore)
                : Color.FromArgb(152, 166, 162);

            int cx = Width / 2;
            int cy = Height / 2;

            using (Pen pen = new Pen(fg, 1.55f))
            {
                pen.StartCap = LineCap.Round;
                pen.EndCap = LineCap.Round;
                if (Kind == CaptionIconKind.Minimize)
                {
                    g.DrawLine(pen, cx - 6, cy + 3, cx + 6, cy + 3);
                }
                else if (Kind == CaptionIconKind.Maximize)
                {
                    g.SmoothingMode = SmoothingMode.None;
                    g.DrawRectangle(pen, cx - 5, cy - 5, 10, 10);
                }
                else if (Kind == CaptionIconKind.Restore)
                {
                    g.SmoothingMode = SmoothingMode.None;
                    g.DrawRectangle(pen, cx - 6, cy - 3, 8, 8);
                    g.DrawLines(pen, new Point[] {
                        new Point(cx - 3, cy - 3),
                        new Point(cx - 3, cy - 6),
                        new Point(cx + 5, cy - 6),
                        new Point(cx + 5, cy + 2),
                        new Point(cx + 2, cy + 2)
                    });
                }
                else if (Kind == CaptionIconKind.Close)
                {
                    g.DrawLine(pen, cx - 5, cy - 5, cx + 5, cy + 5);
                    g.DrawLine(pen, cx + 5, cy - 5, cx - 5, cy + 5);
                }
            }
        }
    }

    public class BethesdaActionItem : Control
    {
        public bool IsPrimary = false;
        public string SubLabel = "";
        public Color AccentColor = BrandStyle.NeonGreen;
        private bool _hover = false;
        private bool _pressed = false;

        public BethesdaActionItem()
        {
            SetStyle(
                ControlStyles.AllPaintingInWmPaint |
                ControlStyles.UserPaint |
                ControlStyles.OptimizedDoubleBuffer |
                ControlStyles.ResizeRedraw |
                ControlStyles.SupportsTransparentBackColor,
                true
            );
            BackColor = Color.Transparent;
            Cursor = Cursors.Hand;
        }

        protected override void OnMouseEnter(EventArgs e)
        {
            base.OnMouseEnter(e);
            _hover = true;
            Invalidate();
        }

        protected override void OnMouseLeave(EventArgs e)
        {
            base.OnMouseLeave(e);
            _hover = false;
            _pressed = false;
            Invalidate();
        }

        protected override void OnMouseDown(MouseEventArgs e)
        {
            base.OnMouseDown(e);
            if (e.Button == MouseButtons.Left)
            {
                _pressed = true;
                Invalidate();
            }
        }

        protected override void OnMouseUp(MouseEventArgs e)
        {
            base.OnMouseUp(e);
            _pressed = false;
            Invalidate();
        }

        protected override void OnPaint(PaintEventArgs e)
        {
            Graphics g = e.Graphics;
            g.SmoothingMode = SmoothingMode.AntiAlias;
            g.TextRenderingHint = TextRenderingHint.ClearTypeGridFit;

            bool hasSub = !string.IsNullOrEmpty(SubLabel);
            int rightPad = 14;
            Size measured = TextRenderer.MeasureText(g, Text, Font, new Size(Math.Max(20, Width - 20), Math.Max(16, Height)), TextFormatFlags.NoPadding);
            int textY = hasSub ? 4 : Math.Max(2, (Height - measured.Height) / 2);
            int boxW = Math.Min(Width - 6, Math.Max(82, measured.Width + 24));
            int boxH = hasSub ? Math.Min(Height - 4, measured.Height + 10) : Math.Min(Height - 4, measured.Height + 12);
            int boxX = Width - rightPad - boxW + 10;
            int boxY = Math.Max(2, textY - 4);
            Rectangle bracketRect = new Rectangle(boxX, boxY, boxW, boxH);

            // Brillo neón sutil al pasar el mouse o en la acción primaria
            int glowX = Math.Max(0, boxX - 24);
            int glowW = Width - glowX;
            if (Enabled && (_hover || IsPrimary) && glowW > 2 && boxH > 2)
            {
                int glowAlpha = _hover ? (_pressed ? 54 : 38) : 14;
                using (LinearGradientBrush glow = new LinearGradientBrush(
                    new Rectangle(glowX, boxY, glowW, boxH),
                    Color.FromArgb(0, AccentColor),
                    Color.FromArgb(glowAlpha, AccentColor),
                    LinearGradientMode.Horizontal))
                {
                    g.FillRectangle(glow, glowX, boxY, glowW, boxH);
                }
            }

            // Corchetes neón vectoriales TLMS al hacer hover (y suaves en el botón principal)
            if (Enabled && _hover)
            {
                BrandStyle.DrawNeonCornerBrackets(g, bracketRect, _pressed ? 1.0f : 0.92f, AccentColor);
            }
            else if (Enabled && IsPrimary)
            {
                BrandStyle.DrawNeonCornerBrackets(g, bracketRect, 0.34f, AccentColor);
            }

            Color textCol;
            if (!Enabled)
            {
                textCol = Color.FromArgb(84, 94, 92);
            }
            else if (_hover)
            {
                textCol = Color.White;
            }
            else if (IsPrimary)
            {
                textCol = Color.FromArgb(240, 250, 244);
            }
            else
            {
                textCol = Color.FromArgb(148, 160, 156);
            }

            // Sombra sutil para legibilidad impecable
            Rectangle textRect = new Rectangle(0, textY, Width - rightPad, measured.Height + 4);
            Rectangle shadowRect = new Rectangle(textRect.X + 1, textRect.Y + 2, textRect.Width, textRect.Height);
            TextRenderer.DrawText(g, Text, Font, shadowRect, Color.FromArgb(180, 0, 0, 0), TextFormatFlags.Right | TextFormatFlags.Top | TextFormatFlags.NoPadding);
            TextRenderer.DrawText(g, Text, Font, textRect, textCol, TextFormatFlags.Right | TextFormatFlags.Top | TextFormatFlags.NoPadding);

            // Subtítulo opcional debajo de JUGAR (ej. actualización disponible o descargando)
            if (hasSub)
            {
                using (Font subF = new Font("Consolas", 7.3F, FontStyle.Bold))
                {
                    Rectangle subRect = new Rectangle(0, textY + measured.Height + 2, Width - rightPad, 16);
                    Color subCol = Enabled ? AccentColor : Color.FromArgb(110, 124, 120);
                    TextRenderer.DrawText(g, SubLabel, subF, subRect, subCol, TextFormatFlags.Right | TextFormatFlags.Top | TextFormatFlags.EndEllipsis);
                }
            }
        }
    }

    public class GamePillButton : Control
    {
        public bool Selected = false;
        public bool IsPrimary = false;
        public bool IsDanger = false;
        public int CornerRadius = 4;
        private bool _hover = false;
        private bool _pressed = false;

        public GamePillButton()
        {
            SetStyle(ControlStyles.AllPaintingInWmPaint | ControlStyles.UserPaint | ControlStyles.OptimizedDoubleBuffer | ControlStyles.ResizeRedraw | ControlStyles.SupportsTransparentBackColor, true);
            BackColor = Color.Transparent;
            Cursor = Cursors.Hand;
            Font = new Font("Segoe UI Semibold", 8.5F, FontStyle.Regular);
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
            using (GraphicsPath path = BrandStyle.RoundedRect(r, CornerRadius))
            {
                Color bg, border, txt;
                if (IsPrimary)
                {
                    bg = !Enabled ? Color.FromArgb(20, 26, 28)
                        : (_pressed ? Color.FromArgb(16, 128, 68) : (_hover ? Color.FromArgb(30, 212, 114) : Color.FromArgb(20, 174, 92)));
                    border = !Enabled ? Color.FromArgb(48, 60, 62) : Color.FromArgb(118, 255, 180);
                    txt = !Enabled ? Color.FromArgb(110, 124, 122) : Color.FromArgb(5, 16, 10);
                }
                else if (IsDanger)
                {
                    bg = !Enabled ? Color.FromArgb(26, 20, 22)
                        : (_hover ? Color.FromArgb(146, 28, 36) : Color.FromArgb(58, 16, 22));
                    border = !Enabled ? Color.FromArgb(60, 48, 52) : (_hover ? Color.FromArgb(245, 96, 104) : Color.FromArgb(148, 48, 58));
                    txt = !Enabled ? Color.FromArgb(115, 105, 108) : (_hover ? Color.White : Color.FromArgb(238, 152, 158));
                }
                else if (Selected)
                {
                    bg = _hover ? Color.FromArgb(20, 66, 44) : Color.FromArgb(14, 50, 34);
                    border = BrandStyle.NeonGreen;
                    txt = BrandStyle.NeonCore;
                }
                else
                {
                    bg = _hover ? Color.FromArgb(24, 32, 36) : Color.FromArgb(14, 18, 22);
                    border = _hover ? Color.FromArgb(72, 124, 98) : Color.FromArgb(38, 48, 52);
                    txt = _hover ? Color.FromArgb(236, 246, 240) : Color.FromArgb(156, 170, 166);
                }

                using (SolidBrush br = new SolidBrush(bg)) g.FillPath(br, path);
                using (Pen bp = new Pen(border, Selected ? 1.4f : 1.0f)) g.DrawPath(bp, path);
                TextRenderer.DrawText(g, Text, Font, ClientRectangle, txt, TextFormatFlags.HorizontalCenter | TextFormatFlags.VerticalCenter | TextFormatFlags.EndEllipsis);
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
            int maxScroll = Math.Max(0, Commits.Count * 52 - Height + 8);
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
                    TextRenderer.DrawText(g, EmptyMessage, f, new Rectangle(8, 14, Width - 16, 44), BrandStyle.TextMuted, TextFormatFlags.WordBreak);
                }
                return;
            }

            using (Pen linePen = new Pen(Color.FromArgb(68, 34, 152, 92), 1.5f))
            {
                g.DrawLine(linePen, 10, 12, 10, Height - 10);
            }

            int y = 4 - _scrollOffset;
            bool passedInstalled = false;

            using (Font fDate = new Font("Segoe UI Semibold", 8.0F, FontStyle.Regular))
            using (Font fSha = new Font("Consolas", 8.0F, FontStyle.Bold))
            using (Font fMsg = new Font("Segoe UI", 8.9F, FontStyle.Regular))
            using (Font fBadge = new Font("Segoe UI", 7.0F, FontStyle.Bold))
            {
                for (int i = 0; i < Commits.Count; i++)
                {
                    CommitEntry c = Commits[i];
                    bool isInstalled = !string.IsNullOrEmpty(InstalledCommitSha) &&
                        string.Equals(c.Sha, InstalledCommitSha, StringComparison.OrdinalIgnoreCase);
                    bool isNew = !string.IsNullOrEmpty(InstalledCommitSha) && !passedInstalled && !isInstalled;
                    if (isInstalled) passedInstalled = true;

                    if (y + 50 >= 0 && y < Height)
                    {
                        Color dotCol = (i == 0) ? BrandStyle.NeonGreen : (isInstalled ? BrandStyle.AccentCyan : Color.FromArgb(68, 96, 86));
                        using (SolidBrush db = new SolidBrush(dotCol))
                        {
                            g.FillEllipse(db, 6, y + 6, 9, 9);
                        }

                        string dateText = (c.DateLocal != DateTime.MinValue)
                            ? c.DateLocal.ToString("dd MMM · HH:mm", CultureInfo.GetCultureInfo("es-ES"))
                            : "Reciente";

                        TextRenderer.DrawText(g, dateText, fDate, new Rectangle(22, y + 2, 126, 18), BrandStyle.TextMuted, TextFormatFlags.Left | TextFormatFlags.VerticalCenter);

                        Rectangle shaRect = new Rectangle(152, y + 2, 74, 18);
                        using (GraphicsPath sp = BrandStyle.RoundedRect(shaRect, 3))
                        using (SolidBrush sb = new SolidBrush(Color.FromArgb(190, 16, 26, 28)))
                        {
                            g.FillPath(sb, sp);
                        }
                        TextRenderer.DrawText(g, "#" + c.ShortSha, fSha, shaRect, Color.FromArgb(98, 232, 166), TextFormatFlags.HorizontalCenter | TextFormatFlags.VerticalCenter);

                        if (isInstalled)
                        {
                            Rectangle bRect = new Rectangle(232, y + 2, 78, 18);
                            using (GraphicsPath bp = BrandStyle.RoundedRect(bRect, 3))
                            using (SolidBrush bb = new SolidBrush(Color.FromArgb(185, 14, 58, 78)))
                            {
                                g.FillPath(bb, bp);
                            }
                            TextRenderer.DrawText(g, "INSTALADO", fBadge, bRect, Color.FromArgb(148, 232, 255), TextFormatFlags.HorizontalCenter | TextFormatFlags.VerticalCenter);
                        }
                        else if (isNew || (i == 0 && string.IsNullOrEmpty(InstalledCommitSha)))
                        {
                            Rectangle bRect = new Rectangle(232, y + 2, 62, 18);
                            using (GraphicsPath bp = BrandStyle.RoundedRect(bRect, 3))
                            using (SolidBrush bb = new SolidBrush(Color.FromArgb(185, 14, 68, 42)))
                            {
                                g.FillPath(bb, bp);
                            }
                            TextRenderer.DrawText(g, "NUEVO", fBadge, bRect, Color.FromArgb(124, 255, 182), TextFormatFlags.HorizontalCenter | TextFormatFlags.VerticalCenter);
                        }

                        Color msgCol = (i == 0) ? BrandStyle.TextPrimary : Color.FromArgb(190, 204, 200);
                        TextRenderer.DrawText(g, c.Message, fMsg, new Rectangle(22, y + 21, Width - 30, 24), msgCol, TextFormatFlags.Left | TextFormatFlags.Top | TextFormatFlags.EndEllipsis);

                        if (i < Commits.Count - 1)
                        {
                            using (Pen div = new Pen(Color.FromArgb(26, 255, 255, 255), 1.0f))
                            {
                                g.DrawLine(div, 22, y + 47, Width - 8, y + 47);
                            }
                        }
                    }
                    y += 52;
                }
            }
        }
    }

    /// <summary>
    /// Diálogo modal estilo Bethesda Noir para OPCIONES DE VIDEO y gestión del juego.
    /// </summary>
    public class OptionsDialog : Form
    {
        private static readonly string[] RESOLUTIONS = new string[] { "1280x720", "1600x900", "1920x1080", "2560x1440" };
        private static readonly string[] MODE_VALUES = new string[] { "fullscreen", "borderless", "windowed" };
        private static readonly string[] MODE_LABELS = new string[] { "COMPLETA", "SIN BORDES", "VENTANA" };
        private static readonly string[] QUALITY_LABELS = new string[] { "RENDIMIENTO", "EQUILIBRADO", "ALTO" };
        private static readonly string[] QUALITY_DESCS = new string[]
        {
            "Prioriza máximos FPS en equipos ligeros o integrados.",
            "Balance sólido entre iluminación nocturna y fluidez.",
            "Forward+ completo: reflejos SSR, SSAO, niebla y sombras."
        };

        private LauncherConfig _config;
        private Action _onSaveConfig;
        private Action _onOpenFolder;
        private Action _onUninstall;

        private List<GamePillButton> _resButtons = new List<GamePillButton>();
        private List<GamePillButton> _modeButtons = new List<GamePillButton>();
        private List<GamePillButton> _qualityButtons = new List<GamePillButton>();
        private Label _lblQualityDesc;

        [DllImport("user32.dll")]
        private static extern bool ReleaseCapture();
        [DllImport("user32.dll")]
        private static extern IntPtr SendMessage(IntPtr hWnd, int msg, int wParam, int lParam);

        public OptionsDialog(LauncherConfig cfg, Action onSaveConfig, Action onOpenFolder, Action onUninstall)
        {
            _config = cfg;
            _onSaveConfig = onSaveConfig;
            _onOpenFolder = onOpenFolder;
            _onUninstall = onUninstall;

            Text = "OPCIONES — THE LAST MAN STANDING";
            FormBorderStyle = FormBorderStyle.None;
            StartPosition = FormStartPosition.CenterParent;
            ClientSize = new Size(460, 404);
            BackColor = BrandStyle.PanelDark;
            DoubleBuffered = true;
            KeyPreview = true;
            KeyDown += delegate(object s, KeyEventArgs e) { if (e.KeyCode == Keys.Escape) Close(); };
            MouseDown += OnDragDown;
            Paint += OnDialogPaint;

            BuildControls();
            SyncPills();
        }

        private void OnDragDown(object sender, MouseEventArgs e)
        {
            if (e.Button == MouseButtons.Left)
            {
                ReleaseCapture();
                SendMessage(Handle, 0xA1, 0x2, 0);
            }
        }

        private void BuildControls()
        {
            int x = 28;
            int w = ClientSize.Width - 56;

            AddHeader("RESOLUCIÓN DE VIDEO", x, 64);
            int resW = (w - 10) / 2;
            for (int i = 0; i < RESOLUTIONS.Length; i++)
            {
                int idx = i;
                GamePillButton b = new GamePillButton();
                b.Text = RESOLUTIONS[i].Replace("x", " × ");
                b.Bounds = new Rectangle(x + (i % 2) * (resW + 10), 86 + (i / 2) * 36, resW, 30);
                b.Click += delegate
                {
                    _config.Resolution = RESOLUTIONS[idx];
                    if (_onSaveConfig != null) _onSaveConfig();
                    SyncPills();
                };
                _resButtons.Add(b);
                Controls.Add(b);
            }

            AddHeader("MODO DE PANTALLA", x, 168);
            int modeW = (w - 16) / 3;
            for (int i = 0; i < MODE_LABELS.Length; i++)
            {
                int idx = i;
                GamePillButton b = new GamePillButton();
                b.Text = MODE_LABELS[i];
                b.Font = new Font("Segoe UI Semibold", 7.8F, FontStyle.Regular);
                b.Bounds = new Rectangle(x + i * (modeW + 8), 190, modeW, 30);
                b.Click += delegate
                {
                    _config.WindowMode = MODE_VALUES[idx];
                    if (_onSaveConfig != null) _onSaveConfig();
                    SyncPills();
                };
                _modeButtons.Add(b);
                Controls.Add(b);
            }

            AddHeader("CALIDAD GRÁFICA", x, 234);
            int qW = (w - 16) / 3;
            for (int i = 0; i < QUALITY_LABELS.Length; i++)
            {
                int idx = i;
                GamePillButton b = new GamePillButton();
                b.Text = QUALITY_LABELS[i];
                b.Font = new Font("Segoe UI Semibold", 7.8F, FontStyle.Regular);
                b.Bounds = new Rectangle(x + i * (qW + 8), 256, qW, 30);
                b.Click += delegate
                {
                    _config.Quality = idx;
                    if (_onSaveConfig != null) _onSaveConfig();
                    SyncPills();
                };
                _qualityButtons.Add(b);
                Controls.Add(b);
            }

            _lblQualityDesc = new Label();
            _lblQualityDesc.BackColor = Color.Transparent;
            _lblQualityDesc.Font = new Font("Segoe UI", 8.0F, FontStyle.Regular);
            _lblQualityDesc.ForeColor = BrandStyle.TextMuted;
            _lblQualityDesc.Bounds = new Rectangle(x, 292, w, 30);
            Controls.Add(_lblQualityDesc);

            // Fila inferior: Abrir carpeta / Desinstalar / Aceptar
            GamePillButton btnFolder = new GamePillButton();
            btnFolder.Text = "CARPETA";
            btnFolder.Bounds = new Rectangle(x, 344, 110, 34);
            btnFolder.Click += delegate { if (_onOpenFolder != null) _onOpenFolder(); };
            Controls.Add(btnFolder);

            GamePillButton btnUninst = new GamePillButton();
            btnUninst.IsDanger = true;
            btnUninst.Text = "DESINSTALAR";
            btnUninst.Bounds = new Rectangle(x + 118, 344, 126, 34);
            btnUninst.Click += delegate
            {
                Close();
                if (_onUninstall != null) _onUninstall();
            };
            Controls.Add(btnUninst);

            GamePillButton btnOk = new GamePillButton();
            btnOk.IsPrimary = true;
            btnOk.Text = "ACEPTAR";
            btnOk.Font = new Font("Segoe UI", 9.0F, FontStyle.Bold);
            btnOk.Bounds = new Rectangle(x + w - 144, 344, 144, 34);
            btnOk.Click += delegate { Close(); };
            Controls.Add(btnOk);
        }

        private void AddHeader(string text, int x, int y)
        {
            Label l = new Label();
            l.Text = text;
            l.BackColor = Color.Transparent;
            l.Font = new Font("Segoe UI", 7.8F, FontStyle.Bold);
            l.ForeColor = Color.FromArgb(118, 168, 142);
            l.Bounds = new Rectangle(x, y, 360, 18);
            Controls.Add(l);
        }

        private void SyncPills()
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
            if (_lblQualityDesc != null) _lblQualityDesc.Text = QUALITY_DESCS[q];
        }

        private void OnDialogPaint(object sender, PaintEventArgs e)
        {
            Graphics g = e.Graphics;
            g.SmoothingMode = SmoothingMode.AntiAlias;
            g.TextRenderingHint = TextRenderingHint.ClearTypeGridFit;

            using (LinearGradientBrush bg = new LinearGradientBrush(ClientRectangle, Color.FromArgb(9, 13, 16), BrandStyle.Obsidian, LinearGradientMode.Vertical))
            {
                g.FillRectangle(bg, ClientRectangle);
            }
            using (Pen border = new Pen(Color.FromArgb(140, BrandStyle.NeonGreen), 1.4f))
            {
                g.DrawRectangle(border, 0, 0, ClientSize.Width - 1, ClientSize.Height - 1);
            }
            Font fTitle = BrandStyle.MakeDisplayFont(15.5F, FontStyle.Bold);
            TextRenderer.DrawText(g, "OPCIONES", fTitle, new Rectangle(28, 18, 240, 30), BrandStyle.TextPrimary, TextFormatFlags.Left | TextFormatFlags.VerticalCenter);
            using (Font fSub = new Font("Consolas", 7.8F, FontStyle.Regular))
            {
                TextRenderer.DrawText(g, "THE LAST MAN STANDING", fSub, new Rectangle(240, 22, 192, 22), BrandStyle.TextSubtle, TextFormatFlags.Right | TextFormatFlags.VerticalCenter);
            }
            using (Pen sep = new Pen(Color.FromArgb(46, BrandStyle.NeonGreen), 1.0f))
            {
                g.DrawLine(sep, 28, 52, ClientSize.Width - 28, 52);
            }
            using (Pen sep2 = new Pen(Color.FromArgb(30, 255, 255, 255), 1.0f))
            {
                g.DrawLine(sep2, 28, 330, ClientSize.Width - 28, 330);
            }
        }
    }

    /// <summary>
    /// Diálogo modal estilo Bethesda Noir para NOVEDADES / CHANGELOG de GitHub.
    /// </summary>
    public class ChangelogDialog : Form
    {
        private ChangelogFeedControl _feed;
        private Label _lblMeta;
        private Action _onRefresh;

        [DllImport("user32.dll")]
        private static extern bool ReleaseCapture();
        [DllImport("user32.dll")]
        private static extern IntPtr SendMessage(IntPtr hWnd, int msg, int wParam, int lParam);

        public ChangelogDialog(List<CommitEntry> commits, string installedSha, string statusText, Action onRefresh)
        {
            _onRefresh = onRefresh;
            Text = "NOVEDADES — THE LAST MAN STANDING";
            FormBorderStyle = FormBorderStyle.None;
            StartPosition = FormStartPosition.CenterParent;
            ClientSize = new Size(540, 396);
            BackColor = BrandStyle.PanelDark;
            DoubleBuffered = true;
            KeyPreview = true;
            KeyDown += delegate(object s, KeyEventArgs e) { if (e.KeyCode == Keys.Escape) Close(); };
            MouseDown += delegate(object s, MouseEventArgs e)
            {
                if (e.Button == MouseButtons.Left) { ReleaseCapture(); SendMessage(Handle, 0xA1, 0x2, 0); }
            };
            Paint += OnDialogPaint;

            _lblMeta = new Label();
            _lblMeta.BackColor = Color.Transparent;
            _lblMeta.Font = new Font("Consolas", 8.0F, FontStyle.Regular);
            _lblMeta.ForeColor = BrandStyle.NeonGreen;
            _lblMeta.Bounds = new Rectangle(26, 56, ClientSize.Width - 52, 20);
            _lblMeta.Text = statusText;
            Controls.Add(_lblMeta);

            _feed = new ChangelogFeedControl();
            _feed.Commits = commits ?? new List<CommitEntry>();
            _feed.InstalledCommitSha = installedSha ?? "";
            if (_feed.Commits.Count == 0)
            {
                _feed.EmptyMessage = "Sin conexión a GitHub o historial no disponible. Pulsa VERIFICAR para reintentar.";
            }
            _feed.Bounds = new Rectangle(26, 82, ClientSize.Width - 52, 250);
            Controls.Add(_feed);

            GamePillButton btnRef = new GamePillButton();
            btnRef.Text = "↻ VERIFICAR ACTUALIZACIONES";
            btnRef.Bounds = new Rectangle(26, 344, 210, 32);
            btnRef.Click += delegate
            {
                Close();
                if (_onRefresh != null) _onRefresh();
            };
            Controls.Add(btnRef);

            GamePillButton btnClose = new GamePillButton();
            btnClose.IsPrimary = true;
            btnClose.Text = "VOLVER";
            btnClose.Bounds = new Rectangle(ClientSize.Width - 150, 344, 124, 32);
            btnClose.Click += delegate { Close(); };
            Controls.Add(btnClose);
        }

        private void OnDialogPaint(object sender, PaintEventArgs e)
        {
            Graphics g = e.Graphics;
            g.SmoothingMode = SmoothingMode.AntiAlias;
            g.TextRenderingHint = TextRenderingHint.ClearTypeGridFit;

            using (LinearGradientBrush bg = new LinearGradientBrush(ClientRectangle, Color.FromArgb(9, 13, 16), BrandStyle.Obsidian, LinearGradientMode.Vertical))
            {
                g.FillRectangle(bg, ClientRectangle);
            }
            using (Pen border = new Pen(Color.FromArgb(140, BrandStyle.NeonGreen), 1.4f))
            {
                g.DrawRectangle(border, 0, 0, ClientSize.Width - 1, ClientSize.Height - 1);
            }
            Font fTitle = BrandStyle.MakeDisplayFont(15.5F, FontStyle.Bold);
            TextRenderer.DrawText(g, "NOVEDADES Y ACTUALIZACIONES", fTitle, new Rectangle(26, 16, 360, 30), BrandStyle.TextPrimary, TextFormatFlags.Left | TextFormatFlags.VerticalCenter);
            using (Pen sep = new Pen(Color.FromArgb(46, BrandStyle.NeonGreen), 1.0f))
            {
                g.DrawLine(sep, 26, 48, ClientSize.Width - 26, 48);
            }
            using (Pen sep2 = new Pen(Color.FromArgb(30, 255, 255, 255), 1.0f))
            {
                g.DrawLine(sep2, 26, 336, ClientSize.Width - 26, 336);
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
        private Bitmap _grainOverlay = null;

        // Estado compacto en pantalla principal estilo Bethesda
        private string _brandStatusLine = "VERIFICANDO...";
        private Color _brandStatusColor = BrandStyle.AccentCyan;
        private string _downloadStatusText = "";
        private float _progressValue = 0f;
        private bool _showProgressBar = false;

        // Menú vertical derecho estilo Bethesda + controles de ventana (minimizar, maximizar/restaurar, cerrar)
        private BethesdaActionItem _btnPlay;
        private BethesdaActionItem _btnOptions;
        private BethesdaActionItem _btnNews;
        private BethesdaActionItem _btnExit;
        private CaptionIconButton _btnMin;
        private CaptionIconButton _btnMax;
        private CaptionIconButton _btnClose;
        private bool _isCustomMaximized = false;
        private Rectangle _restoreBounds = Rectangle.Empty;

        [DllImport("user32.dll")]
        private static extern bool ReleaseCapture();
        [DllImport("user32.dll")]
        private static extern IntPtr SendMessage(IntPtr hWnd, int msg, int wParam, int lParam);

        public MainForm(string previewShotPath)
        {
            _previewShotPath = previewShotPath ?? "";
            ServicePointManager.SecurityProtocol = (SecurityProtocolType)3072 | SecurityProtocolType.Tls12;
            ServicePointManager.Expect100Continue = false;

            _launcherExePath = Assembly.GetExecutingAssembly().Location;

            string roaming = Environment.GetFolderPath(Environment.SpecialFolder.ApplicationData);
            _gameDir = Path.Combine(roaming, "TheLastManStanding");
            _configPath = Path.Combine(_gameDir, CONFIG_FILE_NAME);

            _backdropImg = LoadEmbeddedImage("backdrop.jpg");
            _grainOverlay = GenerateNoirGrainTile(128, 128);

            LoadConfig();
            LoadLocalVersion();
            BuildBethesdaUI();
            ApplyInitialStatusUI();

            Shown += delegate(object sender, EventArgs e)
            {
                if (!string.IsNullOrEmpty(_previewShotPath))
                {
                    TryCapturePreviewShot();
                }
                else
                {
                    StartGitHubCheckAsync();
                }
            };
        }

        private Image LoadEmbeddedImage(string resName)
        {
            try
            {
                Assembly asm = Assembly.GetExecutingAssembly();
                Stream stream = asm.GetManifestResourceStream(resName);
                if (stream != null) return Image.FromStream(stream);
            }
            catch { }
            return null;
        }

        /// <summary>
        /// Genera un micro-grano noir táctil (como el cuero/obsidiana del launcher de Bethesda) para la franja oscura derecha.
        /// </summary>
        private Bitmap GenerateNoirGrainTile(int w, int h)
        {
            Bitmap bmp = new Bitmap(w, h);
            Random rnd = new Random(1337);
            for (int y = 0; y < h; y++)
            {
                for (int x = 0; x < w; x++)
                {
                    int n = rnd.Next(0, 24);
                    int a = (n > 18) ? (n - 17) * 2 : 0;
                    bmp.SetPixel(x, y, Color.FromArgb(a, 180, 210, 195));
                }
            }
            return bmp;
        }

        private void BuildBethesdaUI()
        {
            Text = "THE LAST MAN STANDING";
            FormBorderStyle = FormBorderStyle.None;
            StartPosition = FormStartPosition.CenterScreen;

            Rectangle workArea = Screen.PrimaryScreen.WorkingArea;
            int initW = Math.Min(1160, (int)(workArea.Width * 0.88));
            int initH = Math.Min(610, (int)(workArea.Height * 0.84));
            ClientSize = new Size(initW, initH);
            MinimumSize = new Size(860, 460);
            BackColor = BrandStyle.Obsidian;
            ForeColor = BrandStyle.TextPrimary;
            DoubleBuffered = true;

            try { Icon = Icon.ExtractAssociatedIcon(_launcherExePath); } catch { }

            MouseDown += OnDragMouseDown;
            DoubleClick += delegate { ToggleMaximizeRestore(); };
            Resize += delegate { LayoutResponsiveControls(); Invalidate(); };
            Paint += OnCanvasPaint;

            // Botones superiores derechos de ventana: Minimizar, Maximizar/Restaurar y Cerrar
            _btnMin = new CaptionIconButton(CaptionIconKind.Minimize);
            _btnMin.Click += delegate { WindowState = FormWindowState.Minimized; };
            Controls.Add(_btnMin);

            _btnMax = new CaptionIconButton(CaptionIconKind.Maximize);
            _btnMax.Click += delegate { ToggleMaximizeRestore(); };
            Controls.Add(_btnMax);

            _btnClose = new CaptionIconButton(CaptionIconKind.Close);
            _btnClose.Click += delegate { Close(); };
            Controls.Add(_btnClose);

            // Columna vertical derecha limpia estilo Bethesda: JUGAR / OPCIONES / NOVEDADES / SALIR
            _btnPlay = new BethesdaActionItem();
            _btnPlay.IsPrimary = true;
            _btnPlay.Text = "JUGAR";
            _btnPlay.Click += OnPlayButtonClick;
            Controls.Add(_btnPlay);

            _btnOptions = new BethesdaActionItem();
            _btnOptions.Text = "OPCIONES";
            _btnOptions.Click += OnOpenOptionsClick;
            Controls.Add(_btnOptions);

            _btnNews = new BethesdaActionItem();
            _btnNews.Text = "NOVEDADES";
            _btnNews.Click += OnOpenChangelogClick;
            Controls.Add(_btnNews);

            _btnExit = new BethesdaActionItem();
            _btnExit.Text = "SALIR";
            _btnExit.Click += delegate { Close(); };
            Controls.Add(_btnExit);

            LayoutResponsiveControls();
        }

        private void ToggleMaximizeRestore()
        {
            SuspendLayout();
            if (!_isCustomMaximized)
            {
                _restoreBounds = Bounds;
                Rectangle wa = Screen.FromControl(this).WorkingArea;
                _isCustomMaximized = true;
                if (_btnMax != null) { _btnMax.Kind = CaptionIconKind.Restore; _btnMax.Invalidate(); }
                Bounds = wa;
            }
            else
            {
                _isCustomMaximized = false;
                if (_btnMax != null) { _btnMax.Kind = CaptionIconKind.Maximize; _btnMax.Invalidate(); }
                if (_restoreBounds.Width >= 860 && _restoreBounds.Height >= 460)
                {
                    Bounds = _restoreBounds;
                }
                else
                {
                    ClientSize = new Size(1160, 610);
                    CenterToScreen();
                }
            }
            LayoutResponsiveControls();
            ResumeLayout(true);
            Invalidate(true);
        }

        private void LayoutResponsiveControls()
        {
            if (_btnPlay == null || WindowState == FormWindowState.Minimized) return;

            int w = ClientSize.Width;
            int h = ClientSize.Height;
            if (w < 64 || h < 64) return;

            // Botones superiores derechos de ventana (40x32 cada uno)
            int capW = 40;
            int capH = 32;
            int topPad = 8;
            int rightPad = 10;
            _btnClose.Bounds = new Rectangle(w - rightPad - capW, topPad, capW, capH);
            _btnMax.Bounds = new Rectangle(w - rightPad - capW * 2 - 2, topPad, capW, capH);
            _btnMin.Bounds = new Rectangle(w - rightPad - capW * 3 - 4, topPad, capW, capH);

            // Escala tipográfica proporcional al tamaño de ventana (fuentes cacheadas -> jamás se libera una fuente en uso)
            float scale = Math.Max(0.95f, Math.Min(1.55f, h / 560f));
            float primaryFontSize = 27.5f * scale;
            float itemFontSize = 20.0f * scale;

            Font newPrimary = BrandStyle.MakeDisplayFont(primaryFontSize, FontStyle.Bold);
            Font newItem = BrandStyle.MakeDisplayFont(itemFontSize, FontStyle.Regular);

            if (!object.ReferenceEquals(_btnPlay.Font, newPrimary)) _btnPlay.Font = newPrimary;
            if (!object.ReferenceEquals(_btnOptions.Font, newItem)) _btnOptions.Font = newItem;
            if (!object.ReferenceEquals(_btnNews.Font, newItem)) _btnNews.Font = newItem;
            if (!object.ReferenceEquals(_btnExit.Font, newItem)) _btnExit.Font = newItem;

            int colW = Math.Max(260, (int)(w * 0.28f));
            int colRightMargin = Math.Max(28, (int)(w * 0.032f));
            int colX = w - colRightMargin - colW;

            int primaryH = (int)(66 * scale);
            int itemH = (int)(48 * scale);
            int gap = (int)(8 * scale);
            int startY = Math.Max(68, (int)(h * 0.135f));

            _btnPlay.Bounds = new Rectangle(colX, startY, colW, primaryH);
            _btnOptions.Bounds = new Rectangle(colX, startY + primaryH + gap + 6, colW, itemH);
            _btnNews.Bounds = new Rectangle(colX, startY + primaryH + gap + 6 + (itemH + gap), colW, itemH);
            _btnExit.Bounds = new Rectangle(colX, startY + primaryH + gap + 6 + (itemH + gap) * 2, colW, itemH);
        }

        private void OnCanvasPaint(object sender, PaintEventArgs e)
        {
            int w = ClientSize.Width;
            int h = ClientSize.Height;
            if (w < 64 || h < 64) return;

            Graphics g = e.Graphics;
            g.SmoothingMode = SmoothingMode.AntiAlias;
            g.InterpolationMode = InterpolationMode.HighQualityBicubic;
            g.TextRenderingHint = TextRenderingHint.ClearTypeGridFit;

            float uiScale = Math.Max(0.95f, Math.Min(1.50f, h / 560f));

            g.Clear(BrandStyle.Obsidian);

            // 1. Escena 3D del lobby (callejón nocturno lluvioso + protagonista + letrero neón del logo)
            if (_backdropImg != null)
            {
                int artAreaW = (int)(w * 0.84f);
                float scaleX = (float)artAreaW / _backdropImg.Width;
                float scaleY = (float)h / _backdropImg.Height;
                float scale = Math.Max(scaleX, scaleY);
                int dw = (int)(_backdropImg.Width * scale);
                int dh = (int)(_backdropImg.Height * scale);
                int dx = -(int)(w * 0.015f);
                int dy = (h - dh) / 2;
                g.DrawImage(_backdropImg, dx, dy, dw, dh);
            }

            // 2. Fundido cinematográfico horizontal estilo Bethesda (izquierda viva -> derecha negro obsidiana puro)
            int fadeX = (int)(w * 0.45f);
            Rectangle fadeRect = new Rectangle(fadeX, 0, w - fadeX + 2, h);
            using (LinearGradientBrush fade = new LinearGradientBrush(fadeRect, Color.FromArgb(0, 4, 6, 8), Color.FromArgb(255, 4, 6, 8), LinearGradientMode.Horizontal))
            {
                fade.WrapMode = WrapMode.TileFlipXY;
                ColorBlend cb = new ColorBlend();
                cb.Positions = new float[] { 0.0f, 0.34f, 0.62f, 1.0f };
                cb.Colors = new Color[]
                {
                    Color.FromArgb(0, 4, 6, 8),
                    Color.FromArgb(185, 4, 6, 8),
                    Color.FromArgb(250, 4, 6, 8),
                    Color.FromArgb(255, 4, 6, 8)
                };
                fade.InterpolationColors = cb;
                g.FillRectangle(fade, fadeX + 2, 0, w - fadeX - 2, h);
            }

            // Viñeta inferior sutil para enmarcar la escena
            int vigH = (int)(h * 0.16f);
            using (LinearGradientBrush botVig = new LinearGradientBrush(new Rectangle(0, h - vigH - 2, w, vigH + 4), Color.FromArgb(0, 4, 6, 8), Color.FromArgb(195, 4, 6, 8), LinearGradientMode.Vertical))
            {
                botVig.WrapMode = WrapMode.TileFlipXY;
                g.FillRectangle(botVig, 0, h - vigH, w, vigH);
            }

            // 3. Textura de micro-grano noir táctil sobre el bloque derecho
            if (_grainOverlay != null)
            {
                int grainX = (int)(w * 0.58f);
                using (TextureBrush tb = new TextureBrush(_grainOverlay))
                {
                    g.FillRectangle(tb, grainX, 0, w - grainX, h);
                }
            }

            // 4. Sello vectorial inferior derecho al estilo Bethesda Game Studios (Rombo TLMS + tipografía de marca + build)
            float emblemRadius = 22f * uiScale;
            int rightMargin = Math.Max(28, (int)(w * 0.032f));
            int brandBlockW = (int)(228 * uiScale);
            int emblemCenterX = w - rightMargin - brandBlockW + (int)emblemRadius;
            int emblemCenterY = h - (int)(66 * uiScale);
            BrandStyle.DrawBrandDiamondEmblem(g, emblemCenterX, emblemCenterY, emblemRadius);

            Font fBrandTop = BrandStyle.MakeDisplayFont(12.2F * uiScale, FontStyle.Bold);
            Font fBrandSub = BrandStyle.MakeDisplayFont(9.6F * uiScale, FontStyle.Regular);
            using (Font fMeta = new Font("Consolas", 8.0F * Math.Min(1.22f, uiScale), FontStyle.Regular))
            {
                int txtX = emblemCenterX + (int)(emblemRadius + 10 * uiScale);
                int txtW = w - rightMargin - txtX + 6;
                TextRenderer.DrawText(
                    g,
                    "THE LAST MAN",
                    fBrandTop,
                    new Rectangle(txtX, emblemCenterY - (int)(23 * uiScale), txtW, (int)(26 * uiScale)),
                    Color.FromArgb(224, 236, 230),
                    TextFormatFlags.Left | TextFormatFlags.VerticalCenter | TextFormatFlags.NoPadding
                );
                TextRenderer.DrawText(
                    g,
                    "S T A N D I N G",
                    fBrandSub,
                    new Rectangle(txtX + 1, emblemCenterY + (int)(2 * uiScale), txtW, (int)(22 * uiScale)),
                    BrandStyle.NeonGreen,
                    TextFormatFlags.Left | TextFormatFlags.VerticalCenter | TextFormatFlags.NoPadding
                );

                int metaW = Math.Max(320, (int)(w * 0.34f));
                TextRenderer.DrawText(
                    g,
                    _brandStatusLine,
                    fMeta,
                    new Rectangle(w - rightMargin - metaW, h - (int)(28 * uiScale), metaW, (int)(20 * uiScale)),
                    _brandStatusColor,
                    TextFormatFlags.Right | TextFormatFlags.VerticalCenter | TextFormatFlags.EndEllipsis
                );
            }

            // 5. Línea de progreso ultrafina en el borde inferior (solo visible durante descarga/verificación)
            if (_showProgressBar)
            {
                if (!string.IsNullOrEmpty(_downloadStatusText))
                {
                    using (Font fDl = new Font("Consolas", 8.4F, FontStyle.Bold))
                    {
                        TextRenderer.DrawText(
                            g,
                            _downloadStatusText,
                            fDl,
                            new Rectangle(22, h - 30, Math.Max(420, w / 2), 20),
                            BrandStyle.NeonCore,
                            TextFormatFlags.Left | TextFormatFlags.VerticalCenter | TextFormatFlags.EndEllipsis
                        );
                    }
                }
                using (SolidBrush track = new SolidBrush(Color.FromArgb(180, 16, 24, 24)))
                {
                    g.FillRectangle(track, 0, h - 4, w, 4);
                }
                int barW = (int)(w * Math.Max(0f, Math.Min(100f, _progressValue)) / 100f);
                if (barW > 2)
                {
                    using (LinearGradientBrush bar = new LinearGradientBrush(new Rectangle(0, h - 4, Math.Max(4, barW), 4), Color.FromArgb(18, 178, 92), BrandStyle.NeonGreen, LinearGradientMode.Horizontal))
                    {
                        g.FillRectangle(bar, 0, h - 4, barW, 4);
                    }
                }
            }

            // 6. Borde exterior fino y limpio (oculto cuando está maximizado)
            if (!_isCustomMaximized)
            {
                using (Pen outer = new Pen(Color.FromArgb(78, 34, 210, 118), 1.0f))
                {
                    g.DrawRectangle(outer, 0, 0, w - 1, h - 1);
                }
            }
        }

        private void OnDragMouseDown(object sender, MouseEventArgs e)
        {
            if (e.Button == MouseButtons.Left)
            {
                if (e.Clicks == 2)
                {
                    ToggleMaximizeRestore();
                    return;
                }
                if (_isCustomMaximized)
                {
                    ToggleMaximizeRestore();
                }
                ReleaseCapture();
                SendMessage(Handle, 0xA1, 0x2, 0);
            }
        }

        private void OnOpenOptionsClick(object sender, EventArgs e)
        {
            if (_isBusy) return;
            using (OptionsDialog dlg = new OptionsDialog(_config, SaveConfig, OpenGameFolder, ExecuteUninstall))
            {
                dlg.ShowDialog(this);
            }
            Invalidate();
        }

        private void OnOpenChangelogClick(object sender, EventArgs e)
        {
            if (_isBusy) return;
            List<CommitEntry> commits = (_remoteResult != null && _remoteResult.RecentCommits != null)
                ? _remoteResult.RecentCommits
                : new List<CommitEntry>();
            string sha = (_localVersion != null) ? _localVersion.commit : "";
            using (ChangelogDialog dlg = new ChangelogDialog(commits, sha, _brandStatusLine, delegate { StartGitHubCheckAsync(); }))
            {
                dlg.ShowDialog(this);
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
            _btnPlay.Text = IsGameInstalledLocally() ? "JUGAR" : "INSTALAR";
            _btnPlay.SubLabel = IsGameInstalledLocally() ? "" : "DESCARGAR Y JUGAR";
            _btnPlay.Invalidate();
        }

        private void SetBusy(bool busy)
        {
            _isBusy = busy;
            _btnPlay.Enabled = !busy;
            _btnOptions.Enabled = !busy;
            _btnNews.Enabled = !busy;
            _btnPlay.Invalidate();
            _btnOptions.Invalidate();
            _btnNews.Invalidate();
        }

        private void StartGitHubCheckAsync()
        {
            SetBusy(true);
            _brandStatusLine = "CONSULTANDO GITHUB...";
            _brandStatusColor = BrandStyle.AccentCyan;
            _showProgressBar = true;
            _progressValue = 28f;
            _downloadStatusText = "Verificando última versión...";
            Invalidate();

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
                    if (outPath.EndsWith("_max.png", StringComparison.OrdinalIgnoreCase))
                    {
                        ToggleMaximizeRestore();
                    }
                    Refresh();
                    using (Bitmap bmp = new Bitmap(Width, Height))
                    {
                        DrawToBitmap(bmp, new Rectangle(0, 0, Width, Height));
                        bmp.Save(outPath, System.Drawing.Imaging.ImageFormat.Png);
                    }
                    if (outPath.EndsWith("_max.png", StringComparison.OrdinalIgnoreCase))
                    {
                        ToggleMaximizeRestore();
                        Refresh();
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
            req.UserAgent = "TheLastManStanding-Launcher/3.0";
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
            _showProgressBar = false;
            _downloadStatusText = "";
            _progressValue = 0f;

            if (_remoteResult == null || !_remoteResult.OnlineOk)
            {
                if (installed)
                {
                    _brandStatusLine = string.Format("● OFFLINE · BUILD #{0}", localShort);
                    _brandStatusColor = BrandStyle.AccentAmber;
                    _btnPlay.Text = "JUGAR";
                    _btnPlay.SubLabel = "SIN CONEXIÓN";
                    _btnPlay.AccentColor = BrandStyle.AccentAmber;
                }
                else
                {
                    _brandStatusLine = "● SIN CONEXIÓN A GITHUB";
                    _brandStatusColor = BrandStyle.DangerRed;
                    _btnPlay.Text = "REINTENTAR";
                    _btnPlay.SubLabel = "SIN INTERNET";
                    _btnPlay.AccentColor = BrandStyle.DangerRed;
                }
                _btnPlay.Invalidate();
                Invalidate();
                return;
            }

            if (!_remoteResult.HasReleaseAsset)
            {
                _brandStatusLine = installed
                    ? string.Format("● BUILD #{0} · COMPILANDO NUEVA", localShort)
                    : string.Format("● COMPILANDO #{0} EN GITHUB", _remoteResult.MainCommitShort);
                _brandStatusColor = BrandStyle.AccentAmber;
                _btnPlay.Text = installed ? "JUGAR" : "COMPROBAR";
                _btnPlay.SubLabel = installed ? "VERSIÓN LOCAL" : "ESPERANDO CI";
                _btnPlay.AccentColor = BrandStyle.AccentAmber;
                _btnPlay.Invalidate();
                Invalidate();
                return;
            }

            double mb = _remoteResult.ZipSizeBytes / (1024.0 * 1024.0);
            if (!installed)
            {
                _brandStatusLine = string.Format("● BUILD #{0} · {1:0.0} MB", _remoteResult.ReleaseCommitShort, mb);
                _brandStatusColor = BrandStyle.NeonGreen;
                _btnPlay.Text = "INSTALAR";
                _btnPlay.SubLabel = "DESCARGAR Y JUGAR";
                _btnPlay.AccentColor = BrandStyle.NeonGreen;
            }
            else if (NeedsUpdateOrDownload())
            {
                _brandStatusLine = string.Format("● NUEVA BUILD #{0} ({1:0.0} MB)", _remoteResult.ReleaseCommitShort, mb);
                _brandStatusColor = BrandStyle.AccentCyan;
                _btnPlay.Text = "ACTUALIZAR";
                _btnPlay.SubLabel = string.Format("#{0} → #{1}", localShort, _remoteResult.ReleaseCommitShort);
                _btnPlay.AccentColor = BrandStyle.AccentCyan;
            }
            else
            {
                bool behindMain = !string.Equals(_remoteResult.MainCommitSha, _remoteResult.ReleaseCommitSha, StringComparison.OrdinalIgnoreCase);
                _brandStatusLine = behindMain
                    ? string.Format("● BUILD #{0} · COMPILANDO #{1}", localShort, _remoteResult.MainCommitShort)
                    : string.Format("● ACTUALIZADO · BUILD #{0}", localShort);
                _brandStatusColor = behindMain ? BrandStyle.AccentAmber : BrandStyle.TextSubtle;
                _btnPlay.Text = "JUGAR";
                _btnPlay.SubLabel = "";
                _btnPlay.AccentColor = BrandStyle.NeonGreen;
            }
            _btnPlay.Invalidate();
            Invalidate();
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
            _showProgressBar = true;
            _progressValue = 2f;
            _downloadStatusText = isUpdate ? "Descargando actualización..." : "Descargando THE LAST MAN STANDING...";
            _btnPlay.Text = "DESCARGANDO";
            _btnPlay.SubLabel = "0%";
            _btnPlay.Invalidate();
            Invalidate();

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
                    req.UserAgent = "TheLastManStanding-Launcher/3.0";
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
                                        float pct = (float)(cur * 84.0 / tot);
                                        double totMb = tot / (1024.0 * 1024.0);
                                        _progressValue = pct;
                                        _downloadStatusText = string.Format("Descargando {0:0.0} / {1:0.0} MB...", curMb, totMb);
                                        _btnPlay.SubLabel = string.Format("{0:0}%", cur * 100.0 / tot);
                                    }
                                    else
                                    {
                                        _progressValue = 45f;
                                        _downloadStatusText = string.Format("Descargando {0:0.0} MB...", curMb);
                                        _btnPlay.SubLabel = "...";
                                    }
                                    _btnPlay.Invalidate();
                                    Invalidate();
                                });
                            }
                        }
                    }

                    BeginInvoke((MethodInvoker)delegate()
                    {
                        _downloadStatusText = "Extrayendo archivos en Roaming...";
                        _btnPlay.SubLabel = "88%";
                        _progressValue = 88f;
                        _btnPlay.Invalidate();
                        Invalidate();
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
                        _progressValue = 100f;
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
                        _showProgressBar = false;
                        _downloadStatusText = "";
                        RenderCheckResult();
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

                ShowInTaskbar = false;
                Hide();

                Thread waitThread = new Thread(delegate()
                {
                    try { gameProc.WaitForExit(); }
                    catch { }
                    finally { try { gameProc.Dispose(); } catch { } }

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
            catch (Win32Exception wex)
            {
                ShowInTaskbar = true;
                Show();
                if (wex.NativeErrorCode == 4551)
                {
                    DialogResult openDir = MessageBox.Show(
                        "Windows 11 bloqueó la ejecución del juego mediante 'Control inteligente de aplicaciones' (Smart App Control).\n\n" +
                        "¿Por qué ocurre?\n" +
                        "Este es un juego independiente cuyo ejecutable aún no tiene una firma digital comercial de Microsoft.\n\n" +
                        "Cómo solucionarlo:\n" +
                        "1. Abre Seguridad de Windows → Control de aplicaciones y navegador → Configuración de Control inteligente de aplicaciones.\n" +
                        "2. Si está en 'Activado', Windows 11 bloquea ejecutables sin firma digital (sin permitir excepciones individuales).\n" +
                        "3. También puedes verificar en Propiedades del .exe si aparece la casilla 'Desbloquear'.\n\n" +
                        "¿Deseas abrir la carpeta del juego ahora?",
                        "Bloqueado por Control de aplicaciones de Windows",
                        MessageBoxButtons.YesNo,
                        MessageBoxIcon.Warning
                    );
                    if (openDir == DialogResult.Yes)
                    {
                        OpenGameFolder();
                    }
                }
                else
                {
                    MessageBox.Show(
                        "No se pudo iniciar el juego (código " + wex.NativeErrorCode + "):\n\n" + wex.Message,
                        "Error al ejecutar",
                        MessageBoxButtons.OK,
                        MessageBoxIcon.Error
                    );
                }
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

        private void OpenGameFolder()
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
                    try { procs[i].Kill(); procs[i].WaitForExit(3000); }
                    catch { }
                }
            }
            catch { }
        }

        private void ExecuteUninstall()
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
                if (Directory.Exists(_gameDir)) Directory.Delete(_gameDir, true);

                string appData = Environment.GetFolderPath(Environment.SpecialFolder.ApplicationData);
                string[] userDataNames = new string[] { "THE LAST MAN STANDING", "Project Alleyway - Modular 3D Brawler" };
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

                MessageBox.Show("THE LAST MAN STANDING y su launcher han sido desinstalados por completo.", "Desinstalación completada", MessageBoxButtons.OK, MessageBoxIcon.Information);
                Application.Exit();
            }
            catch (Exception ex)
            {
                SetBusy(false);
                MessageBox.Show("Ocurrió un error al desinstalar:\n\n" + ex.Message, "Error al desinstalar", MessageBoxButtons.OK, MessageBoxIcon.Error);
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
            Application.SetUnhandledExceptionMode(UnhandledExceptionMode.CatchException);
            Application.ThreadException += delegate(object sender, ThreadExceptionEventArgs te)
            {
                try
                {
                    string logFile = Path.Combine(Path.GetTempPath(), "tlms_launcher_error.log");
                    File.WriteAllText(logFile, te.Exception.ToString(), Encoding.UTF8);
                }
                catch { }
            };
            Application.EnableVisualStyles();
            Application.SetCompatibleTextRenderingDefault(false);
            Application.Run(new MainForm(previewPath));
        }
    }
}
