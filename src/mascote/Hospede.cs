// Ponte com a extensao do navegador (mensagens nativas do Chrome e do Edge).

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
    // ---- Ponte com a extensao do WLFS (mensagens nativas) -----------------
    //
    // O Chrome e o Edge abrem o Mascote.exe com "chrome-extension://<id>/"
    // quando a extensao do WLFS chama o mascote. Esse processo nao mostra
    // nada: le os resumos das paginas (4 bytes de tamanho + JSON), pontua e
    // responde fechar, parar ou ok. Quando fecha uma aba, deixa o motivo no
    // registro da conta e acorda o mascote que ja esta aberto, que mostra o
    // aviso. Tudo dentro do notebook.
    internal static class Hospede
    {
        internal const string EVENTO = "Local\\WLFSMascoteExtensao";
        private const string CHAVE = "Software\\WLFS\\Mascote";
        private const int MAX_MENSAGEM = 1024 * 1024;

        internal sealed class Listas
        {
            internal readonly Dictionary<string, bool> Jogos = new Dictionary<string, bool>(StringComparer.OrdinalIgnoreCase);
            internal readonly List<string> Permitidos = new List<string>();
            internal Termos Termos = new Termos();

            internal static Listas Ler(string pasta)
            {
                Listas l = new Listas();
                Pagina.Configurar(pasta);
                foreach (string d in Linhas(Path.Combine(pasta, "jogos.txt")))
                {
                    if (d.IndexOf('/') < 0) { l.Jogos[d] = true; }
                }
                foreach (string d in Linhas(Path.Combine(pasta, "permitidos.txt")))
                {
                    if (!l.Permitidos.Contains(d)) { l.Permitidos.Add(d); }
                }
                try
                {
                    string arq = Path.Combine(pasta, "palavras.txt");
                    if (File.Exists(arq)) { l.Termos = Termos.Ler(File.ReadAllLines(arq)); }
                }
                catch (Exception erroContornado) { Falhas.Contornado("Ler", erroContornado); }
                return l;
            }

            private static List<string> Linhas(string arq)
            {
                List<string> saida = new List<string>();
                try
                {
                    if (!File.Exists(arq)) { return saida; }
                    foreach (string linha in File.ReadAllLines(arq))
                    {
                        string d = linha.Trim().ToLowerInvariant();
                        if (d.Length > 0 && d[0] != '#') { saida.Add(d); }
                    }
                }
                catch (Exception erroContornado) { Falhas.Contornado("Linhas", erroContornado); }
                return saida;
            }

            internal bool EhJogo(string host)
            {
                string h = host;
                while (h.Length > 0)
                {
                    if (Jogos.ContainsKey(h)) { return true; }
                    int p = h.IndexOf('.');
                    if (p < 0) { break; }
                    h = h.Substring(p + 1);
                }
                return false;
            }
        }

        // O que fazer com uma aba. "parar": a extensao para de olhar a aba
        // (site da Seduc, liberado pela escola, ou ja barrado pelo endereco:
        // esse o mascote e o navegador ja tratam, e fechar duas vezes
        // fecharia a aba do lado).
        internal static Pagina.Resultado Decidir(Listas l, string aba, List<Dictionary<string, object>> quadros)
        {
            string host, caminho;
            Pagina.Resultado r = new Pagina.Resultado();
            if (!Vigia.Separar(aba, out host, out caminho)) { r.Acao = "parar"; return r; }
            if (Vigia.EhSeduc(host) || Vigia.EhPermitido(host, caminho, l.Permitidos))
            {
                r.Acao = "parar"; r.Motivo = "liberado"; return r;
            }
            if (l.EhJogo(host) || Vigia.EhShorts(host, caminho) || l.Termos.Site(host, caminho) != null
                || Vigia.PalavraNaBusca(caminho, l.Termos) != null)
            {
                r.Acao = "parar"; r.Motivo = "endereco"; return r;
            }
            return Pagina.Avaliar(quadros, l.Termos);
        }

        // Os quadros de cada aba (a pagina e os iframes), juntos: o jogo
        // costuma estar num iframe e o nome do jogo na pagina de fora
        private sealed class Aba
        {
            internal string Endereco = "";
            internal DateTime Visto;
            internal readonly Dictionary<double, Dictionary<string, object>> Quadros = new Dictionary<double, Dictionary<string, object>>();
        }
        private const int MAX_ABAS = 60, MAX_QUADROS = 40;
        private static readonly Dictionary<double, Aba> abas = new Dictionary<double, Aba>();

        internal static List<Dictionary<string, object>> Juntar(double guia, string endereco, double quadro, Dictionary<string, object> dados)
        {
            int cerq = (endereco ?? "").IndexOf('#');
            string semCerquilha = cerq >= 0 ? endereco.Substring(0, cerq) : (endereco ?? "");
            Aba a;
            if (!abas.TryGetValue(guia, out a))
            {
                if (abas.Count >= MAX_ABAS)
                {
                    double velha = 0; DateTime quando = DateTime.MaxValue;
                    foreach (KeyValuePair<double, Aba> x in abas) { if (x.Value.Visto < quando) { quando = x.Value.Visto; velha = x.Key; } }
                    abas.Remove(velha);
                }
                a = new Aba();
                abas[guia] = a;
            }
            // Outra pagina na mesma aba: os quadros da anterior nao valem mais
            if (!string.Equals(a.Endereco, semCerquilha, StringComparison.Ordinal)) { a.Quadros.Clear(); a.Endereco = semCerquilha; }
            a.Visto = DateTime.UtcNow;
            if (dados != null && (a.Quadros.ContainsKey(quadro) || a.Quadros.Count < MAX_QUADROS)) { a.Quadros[quadro] = dados; }
            return new List<Dictionary<string, object>>(a.Quadros.Values);
        }

        internal static int Rodar(string pasta)
        {
            Listas l = Listas.Ler(pasta);
            Stream entrada, saida;
            try
            {
                entrada = Console.OpenStandardInput();
                saida = Console.OpenStandardOutput();
            }
            catch (Exception) { return 1; }
            DateTime contato = DateTime.MinValue;
            while (true)
            {
                byte[] t = Ler(entrada, 4);
                if (t == null) { return 0; }
                int n = BitConverter.ToInt32(t, 0);
                if (n <= 0 || n > MAX_MENSAGEM) { return 1; }
                byte[] corpo = Ler(entrada, n);
                if (corpo == null) { return 0; }
                object id = null;
                string resposta;
                try
                {
                    Dictionary<string, object> m = Json.Ler(Encoding.UTF8.GetString(corpo)) as Dictionary<string, object>;
                    if (m == null) { continue; }
                    m.TryGetValue("id", out id);
                    string aba = Json.Txt(m, "aba");
                    Pagina.Resultado r = Decidir(l, aba, Juntar(Json.Num(m, "guia"), aba, Json.Num(m, "quadro"), Json.Obj(m, "dados")));
                    if (r.Acao == "fechar") { abas.Remove(Json.Num(m, "guia")); Avisar(r.Motivo); }
                    resposta = "{\"id\":" + Id(id) + ",\"acao\":" + Json.Escrever(r.Acao) + "}";
                }
                catch (Exception)
                {
                    resposta = "{\"id\":" + Id(id) + ",\"acao\":\"ok\"}";
                }
                byte[] b = Encoding.UTF8.GetBytes(resposta);
                try
                {
                    saida.Write(BitConverter.GetBytes(b.Length), 0, 4);
                    saida.Write(b, 0, b.Length);
                    saida.Flush();
                }
                catch (Exception) { return 0; }
                // VERIFICAR mostra quando a extensao falou com o mascote
                if (Math.Abs((DateTime.Now - contato).TotalSeconds) >= 60)
                {
                    contato = DateTime.Now;
                    try
                    {
                        using (RegistryKey k = Registry.CurrentUser.CreateSubKey(CHAVE))
                        {
                            k.SetValue("ExtensaoContato", contato.ToString("yyyy-MM-dd HH:mm:ss", System.Globalization.CultureInfo.InvariantCulture));
                        }
                    }
                    catch (Exception erroContornado) { Falhas.Contornado("Rodar", erroContornado); }
                }
            }
        }

        // /pontuar entrada.jsonl saida.txt [pasta]: o CI mede a pontuacao em
        // sites de verdade (tests/sites-reais.txt) com este mesmo codigo.
        // Uma linha por site: rotulo, endereco, so a pagina, pagina+endereco.
        internal static int Pontuar(string entrada, string saida, string pasta)
        {
            Listas l = Listas.Ler(pasta);
            using (StreamWriter w = new StreamWriter(saida, false, new UTF8Encoding(false)))
            {
                foreach (string linha in File.ReadAllLines(entrada, Encoding.UTF8))
                {
                    if (linha.Trim().Length == 0) { continue; }
                    Dictionary<string, object> reg = Json.Ler(linha) as Dictionary<string, object>;
                    if (reg == null) { continue; }
                    List<Dictionary<string, object>> quadros = new List<Dictionary<string, object>>();
                    object v;
                    List<object> lista = reg.TryGetValue("quadros", out v) ? v as List<object> : null;
                    if (lista != null)
                    {
                        foreach (object q in lista)
                        {
                            Dictionary<string, object> d = q as Dictionary<string, object>;
                            if (d != null && d.ContainsKey("top")) { quadros.Add(d); }
                        }
                    }
                    string url = Json.Txt(reg, "url"), final = Json.Txt(reg, "final");
                    if (quadros.Count == 0) { w.WriteLine(Json.Txt(reg, "rotulo") + "\t" + url + "\tsem-dados\t"); continue; }
                    Pagina.Resultado p = Pagina.Avaliar(quadros, l.Termos);
                    Pagina.Resultado d2 = Decidir(l, final.Length > 0 ? final : url, quadros);
                    w.WriteLine(Json.Txt(reg, "rotulo") + "\t" + url + "\t" + p.Acao + "\t" + d2.Acao + "\t" + d2.Motivo.Replace('\t', ' '));
                }
            }
            return 0;
        }

        private static string Id(object id)
        {
            if (!(id is double)) { return "null"; }
            return ((double)id).ToString("R", System.Globalization.CultureInfo.InvariantCulture);
        }

        private static byte[] Ler(Stream s, int n)
        {
            byte[] b = new byte[n];
            int lido = 0;
            while (lido < n)
            {
                int r;
                try { r = s.Read(b, lido, n - lido); }
                catch (Exception) { return null; }
                if (r <= 0) { return null; }
                lido += r;
            }
            return b;
        }

        // Motivo no registro da conta e o mascote aberto acorda para avisar
        private static void Avisar(string motivo)
        {
            try
            {
                using (RegistryKey k = Registry.CurrentUser.CreateSubKey(CHAVE))
                {
                    k.SetValue("ExtensaoMotivo", motivo ?? "");
                    k.SetValue("ExtensaoQuando", DateTime.Now.ToString("yyyy-MM-dd HH:mm:ss", System.Globalization.CultureInfo.InvariantCulture));
                }
            }
            catch (Exception erroContornado) { Falhas.Contornado("Avisar", erroContornado); }
            try
            {
                EventWaitHandle e;
                if (EventWaitHandle.TryOpenExisting(EVENTO, EventWaitHandleRights.Modify | EventWaitHandleRights.Synchronize, out e))
                {
                    using (e) { e.Set(); }
                }
            }
            catch (Exception erroContornado) { Falhas.Contornado("Avisar", erroContornado); }
        }
    }
}
