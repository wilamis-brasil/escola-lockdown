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

        private static CacheRequest Pedido()
        {
            CacheRequest p = new CacheRequest();
            p.TreeFilter = Automation.RawViewCondition;
            p.Add(AutomationElement.ControlTypeProperty);
            p.Add(AutomationElement.LocalizedControlTypeProperty);
            p.Add(AutomationElement.NameProperty);
            p.Add(AutomationElement.AutomationIdProperty);
            p.Add(AutomationElement.ClassNameProperty);
            p.Add(AutomationElement.AriaRoleProperty);
            p.Add(AutomationElement.BoundingRectangleProperty);
            p.Add(AutomationElement.IsOffscreenProperty);
            p.Add(AutomationElement.HasKeyboardFocusProperty);
            p.Add(AutomationElement.IsValuePatternAvailableProperty);
            p.Add(ValuePattern.ValueProperty);
            return p;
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
                try { r = (Rect)e.GetCachedPropertyValue(AutomationElement.BoundingRectangleProperty); } catch (Exception) { }
                ControlType t = null;
                try { t = e.Cached.ControlType; } catch (Exception) { }
                sb.Append(new string(' ', Math.Min(atual.Value, 40)));
                sb.Append(t == null ? "?" : t.ProgrammaticName.Replace("ControlType.", ""));
                sb.Append(" | lt=").Append(Curto(Txt(e, AutomationElement.LocalizedControlTypeProperty), 30));
                sb.Append(" | role=").Append(Curto(Txt(e, AutomationElement.AriaRoleProperty), 30));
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
