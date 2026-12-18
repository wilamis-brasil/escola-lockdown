// Vigia do mascote: abrir o pop-up e anotar no registro da conta o que
// apareceu (o VERIFICAR le).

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
    internal sealed partial class Vigia
    {
        // ---- Pop-up -------------------------------------------------------------

        // Foto do aviso: memes\<nome>*.jpg ou .png na pasta do mascote, uma
        // ao acaso. Sem a pasta (ou sem foto com esse nome) o aviso sai so
        // com texto.
        // As fotos ficam na memoria desde a abertura (poucos KB cada): o
        // aviso nao espera o disco, que no notebook com HD pode levar segundos.
        private const int MAX_BYTES_DAS_FOTOS = 8 * 1024 * 1024;
        private readonly Dictionary<string, byte[]> fotos = new Dictionary<string, byte[]>(StringComparer.OrdinalIgnoreCase);

        private void LerFotos()
        {
            try
            {
                string dir = Path.Combine(pasta, "memes");
                if (!Directory.Exists(dir)) { return; }
                long total = 0;
                foreach (string f in Directory.GetFiles(dir))
                {
                    string ext = Path.GetExtension(f).ToLowerInvariant();
                    if (ext != ".jpg" && ext != ".jpeg" && ext != ".png") { continue; }
                    byte[] b = File.ReadAllBytes(f);
                    if (total + b.Length > MAX_BYTES_DAS_FOTOS) { break; }
                    total += b.Length;
                    lock (fotos) { fotos[Path.GetFileName(f)] = b; }
                }
            }
            catch (Exception erroContornado) { Falhas.Contornado("LerFotos", erroContornado); }
        }

        private Image Meme(string nome)
        {
            if (string.IsNullOrEmpty(nome)) { return null; }
            try
            {
                List<byte[]> achadas = new List<byte[]>();
                lock (fotos)
                {
                    foreach (KeyValuePair<string, byte[]> f in fotos)
                    {
                        if (f.Key.StartsWith(nome, StringComparison.OrdinalIgnoreCase)) { achadas.Add(f.Value); }
                    }
                }
                if (achadas.Count == 0) { return null; }
                byte[] escolhida;
                lock (sorte) { escolhida = achadas[sorte.Next(achadas.Count)]; }
                using (MemoryStream m = new MemoryStream(escolhida, false))
                using (Image i = Image.FromStream(m))
                {
                    return new Bitmap(i);
                }
            }
            catch (Exception) { return null; }
        }

        // Le a imagem para a memoria (nao deixa o arquivo preso).
        internal static Image CarregarImagem(string arquivo)
        {
            using (FileStream f = new FileStream(arquivo, FileMode.Open, FileAccess.Read, FileShare.ReadWrite))
            using (Image i = Image.FromStream(f))
            {
                return new Bitmap(i);
            }
        }

        private void Mostrar(Humor humor, string[] texto)
        {
            long pedido = Stopwatch.GetTimestamp();
            try { ponte.BeginInvoke((MethodInvoker)delegate { Abrir(humor, texto, pedido); }); }
            catch (Exception erroContornado) { Falhas.Contornado("Mostrar", erroContornado); }
        }

        private void Abrir(Humor humor, string[] texto)
        {
            Abrir(humor, texto, Stopwatch.GetTimestamp());
        }

        // pedido: quando o aviso foi decidido. O VERIFICAR mostra quanto
        // tempo o aviso levou dali ate aparecer na tela.
        private void Abrir(Humor humor, string[] texto, long pedido)
        {
            string tipo = texto.Length > 3 ? texto[3] : "";
            try
            {
                if (aberto != null && !aberto.IsDisposed) { aberto.Fechar(); }
                Popup novo = new Popup(humor, texto, Meme(tipo));
                aberto = novo;
                // so o aviso que fechou e esquecido: um mais novo pode ja
                // estar no lugar dele
                novo.FormClosed += delegate { if (aberto == novo) { aberto = null; } };
                novo.Shown += delegate
                {
                    long ms = (Stopwatch.GetTimestamp() - pedido) * 1000L / Stopwatch.Frequency;
                    Anotar("UltimoAviso", Agora() + " " + tipo + " (abriu em " + ms.ToString(System.Globalization.CultureInfo.InvariantCulture) + " ms)");
                };
                novo.Show();
            }
            catch (Exception e)
            {
                // Sem isto um aviso que nao abre some sem rastro; o VERIFICAR
                // mostra a ultima falha.
                Anotar("ErroDoAviso", Agora() + " " + tipo + ": " + e.GetType().Name + ": " + e.Message);
            }
        }

        // Data sempre no mesmo formato (o separador de hora do Windows pode
        // mudar com o idioma): o VERIFICAR compara os textos para saber qual
        // veio depois.
        private static string Agora()
        {
            return DateTime.Now.ToString("yyyy-MM-dd HH:mm:ss", System.Globalization.CultureInfo.InvariantCulture);
        }

        // Recado para o VERIFICAR, na conta do aluno (HKCU\Software\WLFS\Mascote).
        private static void Anotar(string nome, string valor)
        {
            try
            {
                using (RegistryKey k = Registry.CurrentUser.CreateSubKey(CHAVE))
                {
                    k.SetValue(nome, valor.Length > 400 ? valor.Substring(0, 400) : valor, RegistryValueKind.String);
                }
            }
            catch (Exception erroContornado) { Falhas.Contornado("Anotar", erroContornado); }
        }
    }
}
