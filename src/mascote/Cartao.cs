// Desenho do aviso: cartao escuro e fosco com a foto, o titulo e a frase.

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
    // Aviso do mascote: cartao escuro e fosco no canto da tela. A esquerda,
    // a foto (meme) quando a pasta memes existe; ao lado, a luz, o rotulo,
    // o titulo, a frase, PROATI e a barrinha vermelha do tempo. A janela e
    // em camadas (transparencia por pixel): cantos redondos lisos
    // no Windows 10 e no 11, e o fundo e a tela de tras desfocada.
    internal sealed class Cartao : IDisposable
    {
        private const int P = 16, RAIO = 18, FOTO = 108, LARGURA = 468, ALTURA_MIN = 140;
        private const int BORDA = 8;   // folga transparente em volta do painel

        private readonly float e;
        private readonly bool vermelho;
        private readonly string rotulo, titulo, corpo;
        private readonly Image foto;
        private readonly double duracao;
        private readonly Font fRotulo, fTitulo, fCorpo, fPe, fMarca;
        private readonly RectangleF rTitulo, rCorpo;
        private readonly float cx, cy, rx, pe;
        private readonly StringFormat formato;
        private Bitmap fixo, quadro;
        public readonly int Largura, Altura;
        public readonly Rectangle Painel;

        public Cartao(Humor humor, string[] texto, Image meme, float escala, double segundos)
        {
            e = escala;
            vermelho = humor != Humor.Feliz;
            rotulo = (texto.Length > 0 ? texto[0] : "").ToUpperInvariant();
            titulo = texto.Length > 1 ? texto[1] : "";
            corpo = texto.Length > 2 ? texto[2] : "";
            foto = meme;
            duracao = segundos;
            fRotulo = new Font("Segoe UI Semibold", 10f * e, FontStyle.Regular, GraphicsUnit.Pixel);
            fTitulo = new Font("Segoe UI Semibold", 17f * e, FontStyle.Regular, GraphicsUnit.Pixel);
            fCorpo = new Font("Segoe UI", 12.5f * e, FontStyle.Regular, GraphicsUnit.Pixel);
            fPe = new Font("Segoe UI", 10.5f * e, FontStyle.Regular, GraphicsUnit.Pixel);
            fMarca = new Font("Consolas", 10f * e, FontStyle.Regular, GraphicsUnit.Pixel);
            formato = new StringFormat(StringFormat.GenericTypographic);
            formato.FormatFlags |= StringFormatFlags.LineLimit;
            formato.Trimming = StringTrimming.EllipsisWord;

            float w = LARGURA * e;
            cx = (foto != null ? P + FOTO + 18 : P + 4) * e;
            rx = w - P * e;
            cy = P * e + 2 * e;
            float largTexto = rx - cx;
            float hTitulo, hCorpo, hPe;
            using (Bitmap b = new Bitmap(1, 1))
            using (Graphics g = Graphics.FromImage(b))
            {
                g.TextRenderingHint = System.Drawing.Text.TextRenderingHint.AntiAliasGridFit;
                hTitulo = Linhas(g, titulo, fTitulo, largTexto);
                hCorpo = Linhas(g, corpo, fCorpo, largTexto);
                hPe = fPe.GetHeight(g);
            }
            float y = cy + 22 * e;
            rTitulo = new RectangleF(cx, y, largTexto, hTitulo);
            y += hTitulo + 1 * e;
            rCorpo = new RectangleF(cx, y, largTexto, hCorpo);
            y += hCorpo + 12 * e;
            // o rodape fica na linha de baixo da foto
            pe = foto != null ? Math.Max(y, (P + FOTO) * e - hPe + 2 * e) : y;
            float h = Math.Max(ALTURA_MIN * e, pe + hPe + (P - 2) * e);
            int m = (int)Math.Round(BORDA * e);
            Painel = new Rectangle(m, m, (int)Math.Round(w), (int)Math.Round(h));
            Largura = Painel.Width + 2 * m;
            Altura = Painel.Height + 2 * m;
        }

        // Altura do texto: uma ou duas linhas (o resto vira "..."). A caixa
        // tem folga, senao o Windows corta a segunda linha.
        private static float Linhas(Graphics g, string s, Font f, float largura)
        {
            if (string.IsNullOrEmpty(s)) { return 0; }
            float linha = f.GetHeight(g);
            float alto = g.MeasureString(s, f, (int)largura, StringFormat.GenericTypographic).Height;
            return (alto > linha * 1.5f ? 2 : 1) * linha + linha * 0.35f;
        }

        private static GraphicsPath Redondo(RectangleF r, float raio)
        {
            GraphicsPath p = new GraphicsPath();
            float d = raio * 2;
            p.AddArc(r.X, r.Y, d, d, 180, 90);
            p.AddArc(r.Right - d, r.Y, d, d, 270, 90);
            p.AddArc(r.Right - d, r.Bottom - d, d, d, 0, 90);
            p.AddArc(r.X, r.Bottom - d, d, d, 90, 90);
            p.CloseFigure();
            return p;
        }

        // Desfoque barato e bom: reduz muito e amplia de volta, duas vezes.
        private static Bitmap Desfocar(Image fonte, int largura, int altura)
        {
            Bitmap atual = new Bitmap(largura, altura);
            using (Graphics g = Graphics.FromImage(atual)) { g.DrawImage(fonte, 0, 0, largura, altura); }
            int[] fatores = new int[] { 22, 12, 6 };
            foreach (int f in fatores)
            {
                int pw = Math.Max(2, largura / f), ph = Math.Max(2, altura / f);
                using (Bitmap pequeno = new Bitmap(pw, ph))
                using (ImageAttributes borda = new ImageAttributes())
                {
                    borda.SetWrapMode(WrapMode.TileFlipXY);
                    using (Graphics g = Graphics.FromImage(pequeno))
                    {
                        g.InterpolationMode = InterpolationMode.HighQualityBilinear;
                        g.DrawImage(atual, new Rectangle(0, 0, pw, ph), 0, 0, largura, altura, GraphicsUnit.Pixel, borda);
                    }
                    using (Graphics g = Graphics.FromImage(atual))
                    {
                        g.InterpolationMode = InterpolationMode.HighQualityBicubic;
                        g.DrawImage(pequeno, new Rectangle(0, 0, largura, altura), 0, 0, pw, ph, GraphicsUnit.Pixel, borda);
                    }
                }
            }
            return atual;
        }

        // Camada que nao muda: vidro, foto e textos.
        public void Montar(Image atras)
        {
            if (fixo != null) { fixo.Dispose(); }
            fixo = new Bitmap(Largura, Altura, PixelFormat.Format32bppArgb);
            using (Graphics g = Graphics.FromImage(fixo))
            {
                g.SmoothingMode = SmoothingMode.AntiAlias;
                g.PixelOffsetMode = PixelOffsetMode.HighQuality;
                g.TextRenderingHint = System.Drawing.Text.TextRenderingHint.AntiAliasGridFit;
                float raio = RAIO * e;

                // sem sombra: so o vidro e um fio claro na borda
                using (GraphicsPath painel = Redondo(Painel, raio))
                {
                    // vidro: a tela de tras desfocada e escurecida, com granulado
                    Region antes = g.Clip;
                    g.SetClip(painel);
                    if (atras != null)
                    {
                        using (Bitmap borrado = Desfocar(atras, Painel.Width, Painel.Height)) { g.DrawImage(borrado, Painel.X, Painel.Y, Painel.Width, Painel.Height); }
                        using (SolidBrush b = new SolidBrush(Color.FromArgb(212, 22, 22, 24))) { g.FillRectangle(b, Painel); }
                    }
                    else
                    {
                        using (SolidBrush b = new SolidBrush(Color.FromArgb(255, 17, 17, 18))) { g.FillRectangle(b, Painel); }
                    }
                    using (TextureBrush b = new TextureBrush(Grao())) { g.FillRectangle(b, Painel); }
                    g.Clip = antes;
                    using (Pen p = new Pen(Color.FromArgb(30, 255, 255, 255), Math.Max(1f, e))) { g.DrawPath(p, painel); }
                    using (Pen p = new Pen(Color.FromArgb(40, 255, 255, 255), Math.Max(1f, e)))
                    {
                        g.DrawLine(p, Painel.X + raio, Painel.Y + e, Painel.Right - raio, Painel.Y + e);
                    }
                }

                float ox = Painel.X, oy = Painel.Y;
                if (foto != null)
                {
                    float t = FOTO * e;
                    RectangleF rf = new RectangleF(ox + P * e, oy + P * e, t, t);
                    using (GraphicsPath p = Redondo(rf, 12 * e))
                    {
                        Region antes = g.Clip;
                        g.SetClip(p);
                        DesenharFoto(g, foto, rf);
                        g.Clip = antes;
                        using (Pen pn = new Pen(Color.FromArgb(26, 255, 255, 255), Math.Max(1f, e))) { g.DrawPath(pn, p); }
                    }
                }

                // rotulo com letras espacadas e a marca a direita
                float x = ox + cx + 15 * e;
                using (SolidBrush b = new SolidBrush(Color.FromArgb(154, 154, 154)))
                {
                    foreach (char c in rotulo)
                    {
                        string s = c.ToString();
                        g.DrawString(s, fRotulo, b, x, oy + cy, StringFormat.GenericTypographic);
                        x += g.MeasureString(s, fRotulo, 1000, StringFormat.GenericTypographic).Width + (c == ' ' ? 3f * e : 1.6f * e);
                    }
                }
                using (SolidBrush b = new SolidBrush(Color.FromArgb(90, 90, 90)))
                {
                    string marca = "W L F S";
                    float lm = g.MeasureString(marca, fMarca, 1000, StringFormat.GenericTypographic).Width;
                    g.DrawString(marca, fMarca, b, ox + rx - lm, oy + cy, StringFormat.GenericTypographic);
                }
                RectangleF rt = rTitulo; rt.Offset(ox, oy);
                RectangleF rc = rCorpo; rc.Offset(ox, oy);
                using (SolidBrush b = new SolidBrush(Color.FromArgb(244, 244, 244))) { g.DrawString(titulo, fTitulo, b, rt, formato); }
                using (SolidBrush b = new SolidBrush(Color.FromArgb(168, 168, 168))) { g.DrawString(corpo, fCorpo, b, rc, formato); }
                using (SolidBrush b = new SolidBrush(Color.FromArgb(107, 107, 107))) { g.DrawString("PROATI", fPe, b, ox + cx, oy + pe, StringFormat.GenericTypographic); }
            }
        }

        // Foto em preto e branco, cortada no quadrado do meio.
        private static void DesenharFoto(Graphics g, Image foto, RectangleF destino)
        {
            int lado = Math.Min(foto.Width, foto.Height);
            Rectangle origem = new Rectangle((foto.Width - lado) / 2, (foto.Height - lado) / 2, lado, lado);
            ColorMatrix cinza = new ColorMatrix(new float[][] {
                new float[] { 0.299f * 1.08f, 0.299f * 1.08f, 0.299f * 1.08f, 0, 0 },
                new float[] { 0.587f * 1.08f, 0.587f * 1.08f, 0.587f * 1.08f, 0, 0 },
                new float[] { 0.114f * 1.08f, 0.114f * 1.08f, 0.114f * 1.08f, 0, 0 },
                new float[] { 0, 0, 0, 1, 0 },
                new float[] { -0.04f, -0.04f, -0.04f, 0, 1 }
            });
            using (ImageAttributes a = new ImageAttributes())
            {
                a.SetColorMatrix(cinza);
                a.SetWrapMode(WrapMode.TileFlipXY);
                g.InterpolationMode = InterpolationMode.HighQualityBicubic;
                g.DrawImage(foto, Rectangle.Round(destino), origem.X, origem.Y, origem.Width, origem.Height, GraphicsUnit.Pixel, a);
            }
        }

        // Granulado do vidro: sempre o mesmo, feito uma vez so (desenhar
        // ponto por ponto a cada aviso atrasava a abertura).
        private static Bitmap graoPronto;
        private static Bitmap Grao()
        {
            if (graoPronto != null) { return graoPronto; }
            Bitmap b = new Bitmap(96, 96, PixelFormat.Format32bppArgb);
            Random r = new Random(7);
            for (int y = 0; y < 96; y++)
            {
                for (int x = 0; x < 96; x++)
                {
                    int v = r.Next(-10, 11);
                    b.SetPixel(x, y, v >= 0 ? Color.FromArgb(v, 255, 255, 255) : Color.FromArgb(-v, 0, 0, 0));
                }
            }
            graoPronto = b;
            return b;
        }

        // Um quadro da animacao: a camada fixa, a luz pulsando, a barrinha
        // do tempo e o "fecha em".
        public Bitmap Quadro(double t)
        {
            if (fixo == null) { Montar(null); }
            if (quadro == null) { quadro = new Bitmap(Largura, Altura, PixelFormat.Format32bppArgb); }
            using (Graphics g = Graphics.FromImage(quadro))
            {
                g.Clear(Color.Transparent);
                g.CompositingMode = CompositingMode.SourceCopy;
                g.DrawImage(fixo, 0, 0, Largura, Altura);
                g.CompositingMode = CompositingMode.SourceOver;
                g.SmoothingMode = SmoothingMode.AntiAlias;
                g.TextRenderingHint = System.Drawing.Text.TextRenderingHint.AntiAliasGridFit;
                float ox = Painel.X, oy = Painel.Y;

                // luz com brilho que pulsa devagar
                Color luz = vermelho ? Color.FromArgb(255, 36, 20) : Color.FromArgb(236, 236, 236);
                double pulso = 0.55 + 0.45 * (0.5 + 0.5 * Math.Sin(t * Math.PI * 1.4));
                float lx = ox + cx + 4 * e, ly = oy + cy + 6.5f * e;
                float rg = 9 * e;
                using (GraphicsPath p = new GraphicsPath())
                {
                    p.AddEllipse(lx - rg, ly - rg, 2 * rg, 2 * rg);
                    using (PathGradientBrush b = new PathGradientBrush(p))
                    {
                        b.CenterColor = Color.FromArgb((int)(150 * pulso), luz);
                        b.SurroundColors = new Color[] { Color.FromArgb(0, luz) };
                        g.FillPath(b, p);
                    }
                }
                using (SolidBrush b = new SolidBrush(luz)) { g.FillEllipse(b, lx - 3 * e, ly - 3 * e, 6 * e, 6 * e); }

                // barrinha do tempo e "fecha em"
                double resta = Math.Max(0, duracao - t);
                string fecha = "fecha em " + ((int)Math.Ceiling(resta)).ToString() + " s";
                float lf = g.MeasureString(fecha, fPe, 1000, StringFormat.GenericTypographic).Width;
                using (SolidBrush b = new SolidBrush(Color.FromArgb(107, 107, 107))) { g.DrawString(fecha, fPe, b, ox + rx - lf, oy + pe, StringFormat.GenericTypographic); }
                float bx0 = ox + cx + 52 * e, bx1 = ox + rx - lf - 14 * e, by = oy + pe + 7 * e;
                if (bx1 > bx0)
                {
                    using (Pen p = new Pen(Color.FromArgb(28, 255, 255, 255), 2 * e)) { g.DrawLine(p, bx0, by, bx1, by); }
                    float cheio = (float)((bx1 - bx0) * (duracao > 0 ? resta / duracao : 0));
                    if (cheio > 0) { using (Pen p = new Pen(Color.FromArgb(225, 6, 0), 2 * e)) { g.DrawLine(p, bx0, by, bx0 + cheio, by); } }
                }
            }
            return quadro;
        }

        // Foto do aviso para conferir o visual (CI): o cartao sobre a imagem
        // de fundo, no canto de baixo a direita, gravado em PNG.
        internal static void Foto(string fundo, string saida, int humor, string[] texto, string meme, float escala, double t)
        {
            using (Bitmap tela = new Bitmap(fundo))
            {
                Image m = null;
                try
                {
                    if (!string.IsNullOrEmpty(meme)) { m = Vigia.CarregarImagem(meme); }
                    using (Cartao c = new Cartao((Humor)humor, texto, m, escala, 9))
                    {
                        int x = tela.Width - c.Largura - (int)(10 * escala), y = tela.Height - c.Altura - (int)(10 * escala);
                        using (Bitmap atras = tela.Clone(new Rectangle(x + c.Painel.X, y + c.Painel.Y, c.Painel.Width, c.Painel.Height), tela.PixelFormat))
                        {
                            c.Montar(atras);
                        }
                        Bitmap q = c.Quadro(t);
                        using (Graphics g = Graphics.FromImage(tela)) { g.DrawImage(q, x, y, c.Largura, c.Altura); }
                    }
                }
                finally { if (m != null) { m.Dispose(); } }
                tela.Save(saida, ImageFormat.Png);
            }
        }

        public void Dispose()
        {
            if (fixo != null) { fixo.Dispose(); }
            if (quadro != null) { quadro.Dispose(); }
            fRotulo.Dispose(); fTitulo.Dispose(); fCorpo.Dispose(); fPe.Dispose(); fMarca.Dispose();
            formato.Dispose();
        }
    }
}
