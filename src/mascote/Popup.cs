// Janela do aviso no canto de baixo da tela.

using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.Drawing.Imaging;
using System.IO;
using System.Runtime.InteropServices;
using System.Security.AccessControl;
using System.Security.Principal;
using System.Text;
using System.Text.RegularExpressions;
using System.Threading;
using System.Windows.Automation;
using System.Windows.Forms;
using Microsoft.Win32;

namespace WLFS
{
    // A janela do aviso: sobe um pouco e aparece no canto de baixo, sem
    // pegar o foco; clique fecha.
    internal sealed class Popup : Form
    {
        private const int WS_EX_LAYERED = 0x00080000;
        private const int WS_EX_NOACTIVATE = 0x08000000;
        private const int WS_EX_TOOLWINDOW = 0x00000080;
        private const int WS_EX_TOPMOST = 0x00000008;

        [StructLayout(LayoutKind.Sequential)]
        private struct PONTO { public int x; public int y; public PONTO(int a, int b) { x = a; y = b; } }
        [StructLayout(LayoutKind.Sequential)]
        private struct TAMANHO { public int cx; public int cy; public TAMANHO(int a, int b) { cx = a; cy = b; } }
        [StructLayout(LayoutKind.Sequential, Pack = 1)]
        private struct MISTURA { public byte BlendOp; public byte BlendFlags; public byte SourceConstantAlpha; public byte AlphaFormat; }

        [DllImport("user32.dll", SetLastError = true)]
        private static extern bool UpdateLayeredWindow(IntPtr hwnd, IntPtr hdcDst, ref PONTO pptDst, ref TAMANHO psize, IntPtr hdcSrc, ref PONTO pprSrc, int crKey, ref MISTURA pblend, int dwFlags);
        [DllImport("user32.dll")]
        private static extern IntPtr GetDC(IntPtr hWnd);
        [DllImport("user32.dll")]
        private static extern int ReleaseDC(IntPtr hWnd, IntPtr hDC);
        [DllImport("gdi32.dll")]
        private static extern IntPtr CreateCompatibleDC(IntPtr hDC);
        [DllImport("gdi32.dll")]
        private static extern bool DeleteDC(IntPtr hdc);
        [DllImport("gdi32.dll")]
        private static extern IntPtr SelectObject(IntPtr hDC, IntPtr hObject);
        [DllImport("gdi32.dll")]
        private static extern bool DeleteObject(IntPtr hObject);

        private readonly Cartao cartao;
        private readonly Image meme;
        private readonly System.Windows.Forms.Timer relogio = new System.Windows.Forms.Timer();
        private readonly Stopwatch tempo = new Stopwatch();
        private readonly int destinoX, destinoY, subida;
        private readonly double duracao;
        private double fechouEm = -1;
        private bool fechando;

        public Popup(Humor humor, string[] texto, Image meme)
        {
            float escala;
            using (Graphics g = Graphics.FromHwnd(IntPtr.Zero)) { escala = g.DpiX / 96f; }
            if (escala < 1f) { escala = 1f; }
            duracao = humor == Humor.Nao ? 9 : 12;
            this.meme = meme;
            cartao = new Cartao(humor, texto, meme, escala, duracao);

            FormBorderStyle = FormBorderStyle.None;
            StartPosition = FormStartPosition.Manual;
            ShowInTaskbar = false;
            TopMost = true;
            Cursor = Cursors.Hand;
            Text = "Mascote do PROATI";

            Rectangle tela = Screen.FromPoint(Control.MousePosition).WorkingArea;
            int margem = (int)Math.Round(16 * escala);
            destinoX = tela.Right - margem - cartao.Painel.Right;
            destinoY = tela.Bottom - margem - cartao.Painel.Bottom;
            subida = (int)Math.Round(18 * escala);
            Size = new Size(cartao.Largura, cartao.Altura);
            Location = new Point(destinoX, destinoY + subida);

            // a tela de tras, onde o painel vai ficar (vira o vidro fosco)
            Bitmap atras = null;
            try
            {
                Rectangle r = new Rectangle(destinoX + cartao.Painel.X, destinoY + cartao.Painel.Y, cartao.Painel.Width, cartao.Painel.Height);
                atras = new Bitmap(r.Width, r.Height, PixelFormat.Format32bppArgb);
                using (Graphics g = Graphics.FromImage(atras)) { g.CopyFromScreen(r.Location, Point.Empty, r.Size); }
            }
            catch (Exception)
            {
                if (atras != null) { atras.Dispose(); }
                atras = null;
            }
            try { cartao.Montar(atras); }
            finally { if (atras != null) { atras.Dispose(); } }

            relogio.Interval = 33;
            relogio.Tick += delegate { Animar(); };
            Click += delegate { Sumir(); };
            Shown += delegate { tempo.Start(); Animar(); relogio.Start(); };
        }

        protected override bool ShowWithoutActivation { get { return true; } }

        protected override CreateParams CreateParams
        {
            get
            {
                CreateParams cp = base.CreateParams;
                // sem foco, fora da barra de tarefas, sempre por cima, em camadas
                cp.ExStyle |= WS_EX_LAYERED | WS_EX_NOACTIVATE | WS_EX_TOOLWINDOW | WS_EX_TOPMOST;
                return cp;
            }
        }

        protected override void OnPaintBackground(PaintEventArgs e) { }
        protected override void OnPaint(PaintEventArgs e) { }

        private static double Suave(double x)
        {
            x = Math.Max(0, Math.Min(1, x));
            return 1 - Math.Pow(1 - x, 3);
        }

        private void Animar()
        {
            double t = tempo.Elapsed.TotalSeconds;
            double entrada = Suave(t / 0.32);
            double alfa = entrada;
            if (fechouEm >= 0)
            {
                double s = (t - fechouEm) / 0.16;
                alfa = Math.Min(alfa, 1 - Math.Max(0, Math.Min(1, s)));
                if (s >= 1) { Fechar(); return; }
            }
            else if (t >= duracao) { Sumir(); }
            int y = destinoY + (int)Math.Round(subida * (1 - entrada));
            Empurrar(cartao.Quadro(t), destinoX, y, (byte)Math.Round(255 * alfa));
        }

        private void Empurrar(Bitmap bmp, int x, int y, byte alfa)
        {
            if (IsDisposed || !IsHandleCreated) { return; }
            IntPtr tela = GetDC(IntPtr.Zero);
            IntPtr mem = CreateCompatibleDC(tela);
            IntPtr hb = IntPtr.Zero, velho = IntPtr.Zero;
            try
            {
                hb = bmp.GetHbitmap(Color.FromArgb(0));
                velho = SelectObject(mem, hb);
                PONTO destino = new PONTO(x, y), origem = new PONTO(0, 0);
                TAMANHO tam = new TAMANHO(bmp.Width, bmp.Height);
                MISTURA m = new MISTURA();
                m.BlendOp = 0;
                m.BlendFlags = 0;
                m.SourceConstantAlpha = alfa;
                m.AlphaFormat = 1;
                UpdateLayeredWindow(Handle, tela, ref destino, ref tam, mem, ref origem, 0, ref m, 2);
            }
            catch (Exception erroContornado) { Falhas.Contornado("Empurrar", erroContornado); }
            finally
            {
                ReleaseDC(IntPtr.Zero, tela);
                if (hb != IntPtr.Zero) { SelectObject(mem, velho); DeleteObject(hb); }
                DeleteDC(mem);
            }
        }

        // Clique ou fim do tempo: some devagar.
        private void Sumir()
        {
            if (fechouEm < 0) { fechouEm = tempo.Elapsed.TotalSeconds; }
        }

        // Outro aviso chegou: fecha na hora.
        public void Fechar()
        {
            if (fechando) { return; }
            fechando = true;
            relogio.Stop();
            Close();
        }

        protected override void Dispose(bool disposing)
        {
            if (disposing)
            {
                relogio.Dispose();
                cartao.Dispose();
                if (meme != null) { meme.Dispose(); }
            }
            base.Dispose(disposing);
        }
    }
}
