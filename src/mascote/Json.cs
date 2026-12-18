// Leitor de JSON pequeno para as mensagens da extensao.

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
    // ---- JSON pequeno (mensagens da extensao) --------------------------
    // So o que a extensao manda: objeto, lista, texto, numero, sim/nao, nulo.
    // Objeto vira Dictionary, lista vira List<object>, numero vira double.
    internal static class Json
    {
        internal static object Ler(string s)
        {
            int i = 0;
            object v = Valor(s, ref i, 0);
            Espacos(s, ref i);
            if (i != s.Length) { throw new FormatException("sobra texto no JSON"); }
            return v;
        }

        private static void Espacos(string s, ref int i)
        {
            while (i < s.Length && (s[i] == ' ' || s[i] == '\t' || s[i] == '\r' || s[i] == '\n')) { i++; }
        }

        private static object Valor(string s, ref int i, int nivel)
        {
            if (nivel > 32) { throw new FormatException("JSON fundo demais"); }
            Espacos(s, ref i);
            if (i >= s.Length) { throw new FormatException("JSON cortado"); }
            char c = s[i];
            if (c == '{')
            {
                Dictionary<string, object> d = new Dictionary<string, object>(StringComparer.Ordinal);
                i++;
                Espacos(s, ref i);
                if (i < s.Length && s[i] == '}') { i++; return d; }
                while (true)
                {
                    Espacos(s, ref i);
                    string k = Texto(s, ref i);
                    Espacos(s, ref i);
                    if (i >= s.Length || s[i] != ':') { throw new FormatException("faltou ':'"); }
                    i++;
                    d[k] = Valor(s, ref i, nivel + 1);
                    Espacos(s, ref i);
                    if (i < s.Length && s[i] == ',') { i++; continue; }
                    if (i < s.Length && s[i] == '}') { i++; return d; }
                    throw new FormatException("objeto mal fechado");
                }
            }
            if (c == '[')
            {
                List<object> l = new List<object>();
                i++;
                Espacos(s, ref i);
                if (i < s.Length && s[i] == ']') { i++; return l; }
                while (true)
                {
                    l.Add(Valor(s, ref i, nivel + 1));
                    Espacos(s, ref i);
                    if (i < s.Length && s[i] == ',') { i++; continue; }
                    if (i < s.Length && s[i] == ']') { i++; return l; }
                    throw new FormatException("lista mal fechada");
                }
            }
            if (c == '"') { return Texto(s, ref i); }
            if (string.CompareOrdinal(s, i, "true", 0, 4) == 0) { i += 4; return true; }
            if (string.CompareOrdinal(s, i, "false", 0, 5) == 0) { i += 5; return false; }
            if (string.CompareOrdinal(s, i, "null", 0, 4) == 0) { i += 4; return null; }
            int ini = i;
            while (i < s.Length && "+-0123456789.eE".IndexOf(s[i]) >= 0) { i++; }
            double n;
            if (i == ini || !double.TryParse(s.Substring(ini, i - ini), System.Globalization.NumberStyles.Float, System.Globalization.CultureInfo.InvariantCulture, out n)) { throw new FormatException("valor invalido no JSON"); }
            return n;
        }

        private static string Texto(string s, ref int i)
        {
            if (i >= s.Length || s[i] != '"') { throw new FormatException("esperava texto"); }
            i++;
            StringBuilder b = new StringBuilder();
            while (i < s.Length)
            {
                char c = s[i++];
                if (c == '"') { return b.ToString(); }
                if (c != '\\') { b.Append(c); continue; }
                if (i >= s.Length) { break; }
                char e = s[i++];
                switch (e)
                {
                    case 'n': b.Append('\n'); break;
                    case 't': b.Append('\t'); break;
                    case 'r': b.Append('\r'); break;
                    case 'b': b.Append('\b'); break;
                    case 'f': b.Append('\f'); break;
                    case 'u':
                        if (i + 4 > s.Length) { throw new FormatException("\\u cortado"); }
                        b.Append((char)Convert.ToInt32(s.Substring(i, 4), 16));
                        i += 4;
                        break;
                    default: b.Append(e); break;
                }
            }
            throw new FormatException("texto sem fim");
        }

        internal static string Escrever(string s)
        {
            StringBuilder b = new StringBuilder("\"");
            foreach (char c in s ?? "")
            {
                if (c == '"' || c == '\\') { b.Append('\\').Append(c); }
                else if (c < 32 || c > 126) { b.Append("\\u").Append(((int)c).ToString("x4")); }
                else { b.Append(c); }
            }
            return b.Append('"').ToString();
        }

        // Leitura tolerante de um campo do objeto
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
