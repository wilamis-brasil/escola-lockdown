// Leitura da pagina pela acessibilidade do Windows (UI Automation).

using System;
using System.Collections.Generic;
using System.Globalization;
using System.Text;
using System.Windows;
using System.Windows.Automation;

namespace WLFS
{
    // ---- O que a pagina mostra, lido de fora do navegador -----------------
    //
    // O Chrome (138 em diante) e o Edge mostram a pagina para a
    // acessibilidade do Windows, a mesma que leitores de tela usam. O mascote
    // le dali o titulo, os cabecalhos, os links, o que ocupa a tela e o
    // endereco de cada quadro. Nada e instalado no navegador e nada sai do
    // notebook.
    internal static class Leitor
    {
        private const int MAX_ELEMENTOS = 4000;
        private const int MAX_PROFUNDIDADE = 60;
        private const int MAX_TITULOS = 6;
        private const string RAIZ = "RootWebArea";

        // Papel de cabecalho como o navegador escreve, no idioma dele
        private static readonly string[] Cabecalho = new string[] { "heading", "t\u00edtulo", "titulo", "cabe\u00e7alho", "cabecalho", "encabezado" };
        // Motor de jogo pelo id ou pela classe do canvas
        private static readonly string[][] Motores = new string[][] {
            new string[] { "unity", "unity" }, new string[] { "emscripten", "unity" }, new string[] { "c2canvas", "construct" },
            new string[] { "c3canvas", "construct" }, new string[] { "ruffle", "ruffle" }, new string[] { "godot", "godot" },
            new string[] { "gm4html5", "gamemaker" }, new string[] { "cocos", "cocos" }, new string[] { "phaser", "phaser" } };

        private static CacheRequest Pedido()
        {
            CacheRequest p = new CacheRequest();
            p.TreeFilter = Automation.RawViewCondition;
            p.Add(AutomationElement.ControlTypeProperty);
            p.Add(AutomationElement.LocalizedControlTypeProperty);
            p.Add(AutomationElement.NameProperty);
            p.Add(AutomationElement.AutomationIdProperty);
            p.Add(AutomationElement.ClassNameProperty);
            p.Add(AutomationElement.BoundingRectangleProperty);
            p.Add(AutomationElement.IsOffscreenProperty);
            p.Add(AutomationElement.HasKeyboardFocusProperty);
            p.Add(AutomationElement.IsValuePatternAvailableProperty);
            p.Add(ValuePattern.ValueProperty);
            return p;
        }

        // So o que a decisao usa vem do navegador: quadros, imagens e canvas,
        // links e cabecalhos. O texto corrido da pagina, que e quase tudo
        // numa pagina grande, fica la.
        private static Condition filtro;
        private static Condition Filtro()
        {
            if (filtro != null) { return filtro; }
            List<Condition> c = new List<Condition>();
            c.Add(new PropertyCondition(AutomationElement.ControlTypeProperty, ControlType.Document));
            c.Add(new PropertyCondition(AutomationElement.ControlTypeProperty, ControlType.Image));
            c.Add(new PropertyCondition(AutomationElement.ControlTypeProperty, ControlType.Hyperlink));
            foreach (string h in Cabecalho) { c.Add(new PropertyCondition(AutomationElement.LocalizedControlTypeProperty, h, PropertyConditionFlags.IgnoreCase)); }
            filtro = new OrCondition(c.ToArray());
            return filtro;
        }

        private static string Txt(AutomationElement e, AutomationProperty p)
        {
            try
            {
                object v = e.GetCachedPropertyValue(p, true);
                if (v == null || v == AutomationElement.NotSupported) { return ""; }
                return Convert.ToString(v, CultureInfo.InvariantCulture) ?? "";
            }
            catch (Exception) { return ""; }
        }

        private static string Curto(string s, int n)
        {
            s = (s ?? "").Replace('\r', ' ').Replace('\n', ' ').Replace('\t', ' ');
            return s.Length > n ? s.Substring(0, n) : s;
        }

        // ---- Leitura da aba da frente --------------------------------------
        //
        // Um dicionario por quadro (a pagina e cada iframe), no formato que
        // Pagina.Avaliar le: endereco, titulo, cabecalhos, o maior canvas e o
        // quanto ele ocupa da tela, os iframes com endereco e tamanho, os
        // links (e quantos levam a paginas de jogo) e o motor de jogo. Uma
        // ida so ao navegador (cache da arvore inteira), sem guardar texto da
        // pagina: so o que a decisao usa.
        internal static List<Dictionary<string, object>> Ler(IntPtr janela)
        {
            List<Dictionary<string, object>> quadros = new List<Dictionary<string, object>>();
            AutomationElement doc = PaginaDaFrente(janela);
            if (doc == null) { return quadros; }
            CacheRequest pedido = Pedido();
            pedido.TreeFilter = Filtro();
            pedido.TreeScope = TreeScope.Subtree;
            AutomationElement raiz = doc.GetUpdatedCache(pedido);
            Rect tela = Ret(raiz);
            if (tela.IsEmpty || tela.Width < 1 || tela.Height < 1) { return quadros; }
            int vistos = 0;
            Quadro(raiz, true, tela, quadros, ref vistos);
            return quadros;
        }

        // A pagina da aba aberta: o documento de fora (RootWebArea) que
        // aparece na tela. Anda so pela moldura do navegador (umas centenas
        // de elementos) e nunca entra numa pagina: pagina grande, como um
        // Google Docs, nao pesa aqui. As abas de tras nao estao na arvore.
        private const int MAX_MOLDURA = 1500;
        private static AutomationElement PaginaDaFrente(IntPtr janela)
        {
            if (janela == IntPtr.Zero) { return null; }
            CacheRequest p = new CacheRequest();
            p.TreeFilter = Automation.RawViewCondition;
            p.Add(AutomationElement.ControlTypeProperty);
            p.Add(AutomationElement.AutomationIdProperty);
            p.Add(AutomationElement.IsOffscreenProperty);
            p.Add(AutomationElement.BoundingRectangleProperty);
            TreeWalker w = TreeWalker.RawViewWalker;
            Queue<AutomationElement> fila = new Queue<AutomationElement>();
            fila.Enqueue(AutomationElement.FromHandle(janela).GetUpdatedCache(p));
            int vistos = 0;
            while (fila.Count > 0 && vistos++ < MAX_MOLDURA)
            {
                AutomationElement e = fila.Dequeue();
                if (Tipo(e) == ControlType.Document && string.Equals(Txt(e, AutomationElement.AutomationIdProperty), RAIZ, StringComparison.Ordinal))
                {
                    bool fora = string.Equals(Txt(e, AutomationElement.IsOffscreenProperty), "True", StringComparison.OrdinalIgnoreCase);
                    if (!fora && !Ret(e).IsEmpty) { return e; }
                    continue;   // pagina de outra aba ou escondida: nao entra
                }
                try
                {
                    AutomationElement f = w.GetFirstChild(e, p);
                    while (f != null) { fila.Enqueue(f); f = w.GetNextSibling(f, p); }
                }
                catch (Exception erroContornado) { Falhas.Contornado("Leitor.PaginaDaFrente", erroContornado); }
            }
            return null;
        }

        private static Rect Ret(AutomationElement e)
        {
            try
            {
                object v = e.GetCachedPropertyValue(AutomationElement.BoundingRectangleProperty, true);
                if (v is Rect) { return (Rect)v; }
            }
            catch (Exception erroContornado) { Falhas.Contornado("Leitor.Ret", erroContornado); }
            return Rect.Empty;
        }

        // Parte da tela (0 a 100) que o elemento cobre
        internal static int NaTela(Rect r, Rect tela)
        {
            if (r.IsEmpty || tela.IsEmpty || tela.Width * tela.Height <= 0) { return 0; }
            Rect i = Rect.Intersect(r, tela);
            if (i.IsEmpty) { return 0; }
            return (int)Math.Round(Math.Min(100.0, 100.0 * i.Width * i.Height / (tela.Width * tela.Height)));
        }

        private static ControlType Tipo(AutomationElement e)
        {
            try { return e.Cached.ControlType; }
            catch (Exception) { return null; }
        }

        private static AutomationElementCollection Filhos(AutomationElement e)
        {
            try { return e.CachedChildren; }
            catch (Exception) { return null; }
        }

        private static bool EhCabecalho(string papel)
        {
            string p = (papel ?? "").Trim().ToLowerInvariant();
            foreach (string c in Cabecalho) { if (p == c) { return true; } }
            return false;
        }

        private static void Quadro(AutomationElement doc, bool topo, Rect tela, List<Dictionary<string, object>> saida, ref int vistos)
        {
            Dictionary<string, object> q = new Dictionary<string, object>();
            saida.Add(q);
            q["top"] = topo;
            q["u"] = Txt(doc, ValuePattern.ValueProperty);
            q["ti"] = Txt(doc, AutomationElement.NameProperty);
            List<string> titulos = new List<string>();
            List<object> iframes = new List<object>(), motores = new List<object>();
            List<string> nomesDosIframes = new List<string>();
            List<AutomationElement> dentro = new List<AutomationElement>();
            int maior = 0, links = 0, linksDeJogo = 0;
            string nomeDoMaior = "";
            Stack<KeyValuePair<AutomationElement, int>> pilha = new Stack<KeyValuePair<AutomationElement, int>>();
            pilha.Push(new KeyValuePair<AutomationElement, int>(doc, 0));
            while (pilha.Count > 0 && vistos < MAX_ELEMENTOS)
            {
                KeyValuePair<AutomationElement, int> atual = pilha.Pop();
                AutomationElement e = atual.Key;
                vistos++;
                ControlType t = Tipo(e);
                if (atual.Value > 0 && t == ControlType.Document)
                {
                    // iframe: o Document de fora tem o nome, o id e a classe do
                    // <iframe>; o RootWebArea dentro dele, o endereco
                    AutomationElement raiz = string.Equals(Txt(e, AutomationElement.AutomationIdProperty), RAIZ, StringComparison.Ordinal) ? e : null;
                    AutomationElementCollection f = raiz == null ? Filhos(e) : null;
                    if (f != null)
                    {
                        foreach (AutomationElement x in f)
                        {
                            if (Tipo(x) == ControlType.Document && string.Equals(Txt(x, AutomationElement.AutomationIdProperty), RAIZ, StringComparison.Ordinal)) { raiz = x; break; }
                        }
                    }
                    iframes.Add((raiz != null ? Txt(raiz, ValuePattern.ValueProperty) : "") + " " + NaTela(Ret(e), tela).ToString(CultureInfo.InvariantCulture));
                    nomesDosIframes.Add(Txt(e, AutomationElement.NameProperty) + " " + Txt(e, AutomationElement.AutomationIdProperty) + " " + Txt(e, AutomationElement.ClassNameProperty));
                    if (raiz != null) { dentro.Add(raiz); }
                    continue;
                }
                if (t == ControlType.Image)
                {
                    string nome = (Txt(e, AutomationElement.AutomationIdProperty) + " " + Txt(e, AutomationElement.ClassNameProperty)).Trim();
                    int pct = NaTela(Ret(e), tela);
                    if (pct > maior) { maior = pct; nomeDoMaior = nome; }
                    string baixo = nome.ToLowerInvariant();
                    foreach (string[] m in Motores) { if (baixo.IndexOf(m[0], StringComparison.Ordinal) >= 0 && !motores.Contains(m[1])) { motores.Add(m[1]); } }
                }
                else if (t == ControlType.Hyperlink)
                {
                    links++;
                    if (Pagina.LinkDeJogo(Txt(e, ValuePattern.ValueProperty))) { linksDeJogo++; }
                }
                else if (t == ControlType.Text && titulos.Count < MAX_TITULOS && EhCabecalho(Txt(e, AutomationElement.LocalizedControlTypeProperty)))
                {
                    string nome = Curto(Txt(e, AutomationElement.NameProperty).Trim(), 120);
                    if (nome.Length > 0) { titulos.Add(nome); }
                }
                if (atual.Value >= MAX_PROFUNDIDADE) { continue; }
                AutomationElementCollection filhos = Filhos(e);
                if (filhos == null) { continue; }
                for (int i = filhos.Count - 1; i >= 0; i--) { pilha.Push(new KeyValuePair<AutomationElement, int>(filhos[i], atual.Value + 1)); }
            }
            q["de"] = string.Join(" | ", titulos.ToArray());
            q["cvp"] = (double)maior;
            q["cvn"] = nomeDoMaior;
            q["fr"] = iframes;
            q["frn"] = string.Join(" | ", nomesDosIframes.ToArray());
            q["lk"] = (double)links;
            q["lkj"] = (double)linksDeJogo;
            q["mo"] = motores;
            foreach (AutomationElement d in dentro) { Quadro(d, false, tela, saida, ref vistos); }
        }

        // /ler: a leitura, quanto tempo levou e a decisao, em texto
        internal static string Relatorio(IntPtr janela, string pasta)
        {
            Pagina.Configurar(pasta);
            Termos termos = new Termos();
            string arq = System.IO.Path.Combine(pasta, "palavras.txt");
            if (System.IO.File.Exists(arq)) { termos = Termos.Ler(System.IO.File.ReadAllLines(arq)); }
            System.Diagnostics.Stopwatch t = System.Diagnostics.Stopwatch.StartNew();
            List<Dictionary<string, object>> quadros = Ler(janela);
            long ms = t.ElapsedMilliseconds;
            Pagina.Resultado r = Pagina.Avaliar(quadros, termos);
            StringBuilder sb = new StringBuilder();
            sb.Append("ms=").Append(ms.ToString(CultureInfo.InvariantCulture)).Append("\r\n");
            sb.Append("acao=").Append(r.Acao).Append("\r\n");
            sb.Append("motivo=").Append(r.Motivo).Append("\r\n");
            sb.Append("quadros=").Append(quadros.Count.ToString(CultureInfo.InvariantCulture)).Append("\r\n");
            foreach (Dictionary<string, object> q in quadros)
            {
                sb.Append("--\r\n");
                foreach (KeyValuePair<string, object> kv in q) { sb.Append(kv.Key).Append('=').Append(Curto(Campos.Txt(q, kv.Key), 300)).Append("\r\n"); }
            }
            return sb.ToString();
        }

        // /arvore: tudo o que a acessibilidade mostra da janela, uma linha por
        // elemento (nivel, tipo, papel, nome, id, classe, valor, retangulo).
        internal static string Arvore(IntPtr janela)
        {
            StringBuilder sb = new StringBuilder();
            CacheRequest pedido = Pedido();
            AutomationElement raiz = AutomationElement.FromHandle(janela);
            TreeWalker w = TreeWalker.RawViewWalker;
            Stack<KeyValuePair<AutomationElement, int>> pilha = new Stack<KeyValuePair<AutomationElement, int>>();
            pilha.Push(new KeyValuePair<AutomationElement, int>(raiz.GetUpdatedCache(pedido), 0));
            int vistos = 0;
            while (pilha.Count > 0 && vistos < MAX_ELEMENTOS)
            {
                KeyValuePair<AutomationElement, int> atual = pilha.Pop();
                AutomationElement e = atual.Key;
                vistos++;
                Rect r = Rect.Empty;
                try { r = (Rect)e.GetCachedPropertyValue(AutomationElement.BoundingRectangleProperty); } catch (Exception erroContornado) { Falhas.Contornado("Leitor.Arvore", erroContornado); }
                ControlType t = null;
                try { t = e.Cached.ControlType; } catch (Exception erroContornado) { Falhas.Contornado("Leitor.Arvore", erroContornado); }
                sb.Append(new string(' ', Math.Min(atual.Value, 40)));
                sb.Append(t == null ? "?" : t.ProgrammaticName.Replace("ControlType.", ""));
                sb.Append(" | lt=").Append(Curto(Txt(e, AutomationElement.LocalizedControlTypeProperty), 30));
                sb.Append(" | nome=").Append(Curto(Txt(e, AutomationElement.NameProperty), 80));
                sb.Append(" | id=").Append(Curto(Txt(e, AutomationElement.AutomationIdProperty), 60));
                sb.Append(" | classe=").Append(Curto(Txt(e, AutomationElement.ClassNameProperty), 60));
                sb.Append(" | valor=").Append(Curto(Txt(e, ValuePattern.ValueProperty), 120));
                sb.Append(" | foco=").Append(Txt(e, AutomationElement.HasKeyboardFocusProperty));
                sb.Append(" | fora=").Append(Txt(e, AutomationElement.IsOffscreenProperty));
                sb.Append(" | ret=").Append(r.IsEmpty ? "-" : string.Format(CultureInfo.InvariantCulture, "{0:0},{1:0},{2:0}x{3:0}", r.X, r.Y, r.Width, r.Height));
                sb.Append("\r\n");
                List<AutomationElement> filhos = new List<AutomationElement>();
                try
                {
                    AutomationElement f = w.GetFirstChild(e, pedido);
                    while (f != null && filhos.Count < 400) { filhos.Add(f); f = w.GetNextSibling(f, pedido); }
                }
                catch (Exception ex) { sb.Append("  ! ").Append(ex.GetType().Name).Append("\r\n"); }
                for (int i = filhos.Count - 1; i >= 0; i--) { pilha.Push(new KeyValuePair<AutomationElement, int>(filhos[i], atual.Value + 1)); }
            }
            sb.Append("elementos: ").Append(vistos).Append("\r\n");
            return sb.ToString();
        }
    }
}
