// Campos de um quadro da pagina (Leitor monta, Pagina decide).

using System;
using System.Collections.Generic;

namespace WLFS
{
    // Leitura tolerante: campo que falta vira vazio, zero, lista vazia ou nao.
    // Texto e lista de texto, numero e double, sim/nao e bool.
    internal static class Campos
    {
        internal static string Txt(Dictionary<string, object> d, string k)
        {
            object v;
            if (d == null || !d.TryGetValue(k, out v) || v == null) { return ""; }
            List<object> l = v as List<object>;
            if (l != null)
            {
                List<string> partes = new List<string>();
                foreach (object x in l) { if (x != null) { partes.Add(Convert.ToString(x, System.Globalization.CultureInfo.InvariantCulture)); } }
                return string.Join(" | ", partes.ToArray());
            }
            return Convert.ToString(v, System.Globalization.CultureInfo.InvariantCulture);
        }

        internal static double Num(Dictionary<string, object> d, string k)
        {
            object v;
            if (d == null || !d.TryGetValue(k, out v) || !(v is double)) { return 0; }
            return (double)v;
        }

        internal static List<string> Lista(Dictionary<string, object> d, string k)
        {
            List<string> saida = new List<string>();
            object v;
            if (d == null || !d.TryGetValue(k, out v)) { return saida; }
            List<object> l = v as List<object>;
            if (l == null) { return saida; }
            foreach (object x in l) { string t = x as string; if (t != null) { saida.Add(t); } }
            return saida;
        }

        internal static bool Sim(Dictionary<string, object> d, string k)
        {
            object v;
            return d != null && d.TryGetValue(k, out v) && v is bool && (bool)v;
        }

        internal static Dictionary<string, object> Obj(Dictionary<string, object> d, string k)
        {
            object v;
            if (d == null || !d.TryGetValue(k, out v)) { return null; }
            return v as Dictionary<string, object>;
        }
    }
}
