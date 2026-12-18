// Detector de pesquisa e de site de jogo, todo no notebook (sem internet).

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
    // Detector de pesquisa e de site de jogo. Roda todo no notebook, sem
    // internet e sem mandar nada para fora (o que o aluno escreve nao sai
    // daqui). Em milissegundos, para cada pesquisa:
    //  1. normaliza: minusculas, sem acento, letra larga ou de outro alfabeto
    //     vira a comum, 0/1/3/4/5/7 viram letra, letra repetida conta uma vez
    //     ("J0GOOOS" = jogos, "r o b l o x" = roblox);
    //  2. separa palavra colada com as palavras da lista ("juegoonline" =
    //     juego + online), aceitando um erro de digitacao numa palavra
    //     generica ("jogooline");
    //  3. compara pelo som ("robloks", "minekraft": ph=f, k=c, z=s, y=i...)
    //     e com um erro de digitacao em nome comprido ("fortinite");
    //  4. palavras de aula liberam ("jogos olimpicos"), as de jogo pesado
    //     (tiro, apk, hack) desfazem a liberacao.
    // Palavras reais parecidas com nomes de jogo ("-terapia") nunca contam
    // por aproximacao. A lista foi conferida com 770 mil palavras de
    // dicionarios de portugues, ingles e espanhol (tests\exemplos-de-buscas.txt).
    internal sealed class Termos
    {
        internal const int MAX_JUNTAS = 24;
        internal const int MAX_LETRAS = 40;
        internal const int MAX_PALAVRAS = 64;

        // Tipos, na ordem de prioridade (o maior vale quando o mesmo texto aparece duas vezes)
        internal const int LIGA = 0, SINAL = 1, FRACO = 2, AGRAVA = 3, LIBERA = 4, FORTE = 5, SITE = 6, NUMERO = -1;

        private sealed class Entrada
        {
            internal readonly int Tipo;
            internal readonly string Original;
            internal Entrada(int tipo, string original) { Tipo = tipo; Original = original; }
        }

        private sealed class Aproximado
        {
            internal string Esqueleto, Original, Forma;
            internal int Tipo, Limite;
            internal bool Junto;
        }

        private sealed class Frase
        {
            internal string[] Palavras;
            internal int Tipo;
            internal string Original;
        }

        private sealed class Pedaco
        {
            internal readonly string Texto;
            internal readonly int Tipo;
            internal readonly bool ComErro;
            internal Pedaco(string texto, int tipo, bool comErro) { Texto = texto; Tipo = tipo; ComErro = comErro; }
        }

        private readonly Dictionary<string, Entrada> exato = new Dictionary<string, Entrada>(StringComparer.Ordinal);
        private readonly Dictionary<string, Entrada> peloSom = new Dictionary<string, Entrada>(StringComparer.Ordinal);
        private readonly List<string[]> prefixos = new List<string[]>();
        private readonly Dictionary<string, int> vocab = new Dictionary<string, int>(StringComparer.Ordinal);
        private readonly List<string> vocabOrdem = new List<string>();
        private readonly HashSet<string> guarda = new HashSet<string>(StringComparer.Ordinal);
        private readonly List<Aproximado> aproximados = new List<Aproximado>();
        private readonly List<Frase> frases = new List<Frase>();
        private int total;

        internal int Total { get { return total; } }

        // Linhas da lista (formato em listas\buscas-de-jogos.txt): sem marca =
        // palavra de jogo; * nome de jogo; @ site de jogo; + palavra de aula;
        // ~ palavra que desfaz a de aula; ^ comeco de palavra; % palavra que
        // costuma vir junto (online, gratis); = ligacao (de, the); - palavra
        // real que nunca conta por aproximacao.
        internal static Termos Ler(IEnumerable<string> linhas)
        {
            Termos t = new Termos();
            if (linhas == null) { return t; }
            foreach (string bruta in linhas)
            {
                if (bruta == null) { continue; }
                string l = bruta.Trim();
                // '!': formato antigo (2.9.0), site liberado, nao e mais usado
                if (l.Length == 0 || l[0] == '#' || l[0] == '!') { continue; }
                int tipo = FRACO;
                char m = l[0];
                bool marca = true;
                switch (m)
                {
                    case '*': tipo = FORTE; break;
                    case '@': tipo = SITE; break;
                    case '+': tipo = LIBERA; break;
                    case '~': tipo = AGRAVA; break;
                    case '^': tipo = FRACO; break;
                    case '%': tipo = SINAL; break;
                    case '=': tipo = LIGA; break;
                    case '-': break;
                    default: marca = false; break;
                }
                if (marca) { l = l.Substring(1); }
                string n = NomeDaLista(l);
                if (marca && m == '-')
                {
                    if (n.Length > 0) { t.guarda.Add(Esqueleto(n)); }
                    continue;
                }
                if (marca && m == '^')
                {
                    if (n.Length >= 4)
                    {
                        t.prefixos.Add(new string[] { n, l });
                        t.total++;
                        if (!t.vocab.ContainsKey(n)) { t.vocab[n] = FRACO; t.vocabOrdem.Add(n); }
                    }
                    continue;
                }
                int minimo = tipo == FRACO ? 3 : (tipo == LIGA ? 1 : 2);
                if (n.Length < minimo) { continue; }
                string cru = TermoSemLeet(l);
                foreach (string k in new string[] { n, cru })
                {
                    Entrada velho;
                    if (!t.exato.TryGetValue(k, out velho) || tipo > velho.Tipo) { t.exato[k] = new Entrada(tipo, l); }
                }
                string e = Esqueleto(n);
                Entrada velhoSom;
                if (!t.peloSom.TryGetValue(e, out velhoSom) || tipo > velhoSom.Tipo) { t.peloSom[e] = new Entrada(tipo, l); }
                int velhoVocab;
                if (!t.vocab.TryGetValue(n, out velhoVocab)) { t.vocab[n] = tipo; t.vocabOrdem.Add(n); }
                else if (tipo > velhoVocab) { t.vocab[n] = tipo; }
                if (tipo == FORTE || tipo == SITE || tipo == FRACO) { t.total++; }
                // Erro de digitacao so em nome comprido, onde uma letra a mais
                // ou a menos nao vira outra palavra de verdade
                bool junto = l.Trim().IndexOf(' ') >= 0;
                int lim = 0;
                if ((tipo == FORTE || tipo == SITE || tipo == LIBERA) && !junto) { lim = e.Length >= 11 ? 2 : (e.Length >= 6 ? 1 : 0); }
                else if ((tipo == FORTE || tipo == SITE) && junto) { lim = e.Length >= 14 ? 2 : (e.Length >= 8 ? 1 : 0); }
                else if (tipo == FRACO && !junto) { lim = e.Length >= 8 ? 1 : 0; }
                bool temNumero = TemNumero(n);
                if (temNumero) { lim = 0; }   // "asphalt 9", "run 3": o numero e o nome
                if (lim > 0)
                {
                    Aproximado a = new Aproximado();
                    a.Esqueleto = e; a.Tipo = tipo; a.Original = l; a.Limite = lim; a.Junto = junto; a.Forma = n;
                    t.aproximados.Add(a);
                }
                if ((tipo == FORTE || tipo == SITE) && junto && !temNumero)
                {
                    List<string> ps = Palavras(l);
                    if (ps.Count >= 2 && ps.Count <= 4)
                    {
                        string[] pal = new string[ps.Count];
                        bool vazia = false, comprida = false;
                        for (int i = 0; i < ps.Count; i++)
                        {
                            pal[i] = Esqueleto(Final(ps[i], true));
                            if (pal[i].Length == 0) { vazia = true; }
                            if (pal[i].Length >= 6) { comprida = true; }
                        }
                        if (!vazia && comprida)
                        {
                            Frase f = new Frase();
                            f.Palavras = pal; f.Tipo = tipo; f.Original = l;
                            t.frases.Add(f);
                        }
                    }
                }
            }
            return t;
        }

        private static bool TemNumero(string s)
        {
            foreach (char c in s) { if (char.IsDigit(c)) { return true; } }
            return false;
        }

        // ---- Normalizacao -----------------------------------------------------

        private static bool Guarda(char c) { return char.IsLetterOrDigit(c) || c == '@' || c == '$'; }

        // Letras de outros alfabetos iguais as nossas (cirilico e grego): sempre trocadas
        private static char Homoglifo(char c)
        {
            switch (c)
            {
                case '\u0430': return 'a';
                case '\u0435': return 'e';
                case '\u043e': return 'o';
                case '\u0440': return 'p';
                case '\u0441': return 'c';
                case '\u0445': return 'x';
                case '\u0443': return 'y';
                case '\u0456': return 'i';
                case '\u0458': return 'j';
                case '\u0455': return 's';
                case '\u03bf': return 'o';
                case '\u03b1': return 'a';
                case '\u03b9': return 'i';
                case '\u03ba': return 'k';
                case '\u03bd': return 'v';
                case '\u03c1': return 'p';
                case '\u03c4': return 't';
                case '\u03c5': return 'u';
                case '\u03c7': return 'x';
                default: return c;
            }
        }

        // Numero no lugar de letra, so em palavra que tem letra ("r0bl0x"; "2024" fica numero)
        private static char Leet(char c)
        {
            switch (c)
            {
                case '0': return 'o';
                case '1': return 'i';
                case '3': return 'e';
                case '4': return 'a';
                case '5': return 's';
                case '7': return 't';
                case '@': return 'a';
                case '$': return 's';
                default: return c;
            }
        }

        // Texto ja em minusculas e sem acento, so com o que Guarda aceita
        private static string Final(string bruto, bool leet)
        {
            bool letra = false;
            if (leet) { foreach (char c in bruto) { if (char.IsLetter(c)) { letra = true; break; } } }
            StringBuilder sb = new StringBuilder(bruto.Length);
            char ant = '\0';
            foreach (char c in bruto)
            {
                char d = Homoglifo(c);
                if (letra) { d = Leet(d); }
                if (d == '@' || d == '$') { continue; }
                if (d == ant) { continue; }
                sb.Append(d);
                ant = d;
            }
            return sb.ToString();
        }

        private static string Colapsa(string s)
        {
            StringBuilder sb = new StringBuilder(s.Length);
            foreach (char c in s) { if (sb.Length == 0 || sb[sb.Length - 1] != c) { sb.Append(c); } }
            return sb.ToString();
        }

        // Nome da lista: cada palavra normalizada sozinha ("run 3" = run3, nao "rune")
        private static string NomeDaLista(string s)
        {
            StringBuilder sb = new StringBuilder();
            foreach (string w in Palavras(s)) { sb.Append(Final(w, true)); }
            return Colapsa(sb.ToString());
        }

        private static string TermoSemLeet(string s)
        {
            StringBuilder sb = new StringBuilder();
            foreach (string w in Palavras(s)) { sb.Append(Final(w, false)); }
            return Colapsa(sb.ToString());
        }

        // Letra larga, ligadura, letra matematica e afins viram a letra comum (NFKC)
        private static string Simples(string s)
        {
            string v = s ?? "";
            try { v = v.Normalize(NormalizationForm.FormKC); } catch (ArgumentException erroContornado) { Falhas.Contornado("Simples", erroContornado); }
            return Vigia.SemAcento(v.ToLowerInvariant());
        }

        internal static string Normalizar(string s)
        {
            string v = Simples(s);
            StringBuilder sb = new StringBuilder(v.Length);
            foreach (char c in v) { if (Guarda(c)) { sb.Append(c); } }
            return Final(sb.ToString(), true);
        }

        internal static List<string> Palavras(string texto)
        {
            List<string> saida = new List<string>();
            string v = Simples(texto);
            StringBuilder p = new StringBuilder();
            for (int i = 0; i <= v.Length && saida.Count < MAX_PALAVRAS; i++)
            {
                if (i < v.Length && Guarda(v[i])) { p.Append(v[i]); continue; }
                if (p.Length > 0) { saida.Add(p.ToString()); p.Length = 0; }
            }
            return saida;
        }

        // Mesma pronuncia, outra grafia: ph=f, ks/cs=x, qu/q/c=k (menos ce/ci = s), y=i, z=s, w=v
        internal static string Esqueleto(string s)
        {
            StringBuilder o = new StringBuilder(s.Length);
            int i = 0;
            int n = s.Length;
            while (i < n)
            {
                char c = s[i];
                char prox = i + 1 < n ? s[i + 1] : '\0';
                if (c == 'p' && prox == 'h') { o.Append('f'); i += 2; continue; }
                if ((c == 'k' || c == 'c') && prox == 's') { o.Append('x'); i += 2; continue; }
                if (c == 'q' && prox == 'u') { o.Append('k'); i += 2; continue; }
                if (c == 'c') { o.Append(prox == 'e' || prox == 'i' ? 's' : 'k'); i++; continue; }
                if (c == 'q') { o.Append('k'); i++; continue; }
                if (c == 'y') { o.Append('i'); i++; continue; }
                if (c == 'z') { o.Append('s'); i++; continue; }
                if (c == 'w') { o.Append('v'); i++; continue; }
                o.Append(c);
                i++;
            }
            return Colapsa(o.ToString());
        }

        // Distancia de edicao com troca de letras vizinhas; para cedo acima do limite
        internal static int Distancia(string a, string b, int limite)
        {
            int la = a.Length, lb = b.Length;
            if (Math.Abs(la - lb) > limite) { return limite + 1; }
            int[] ante = null;
            int[] prev = new int[lb + 1];
            for (int j = 0; j <= lb; j++) { prev[j] = j; }
            for (int i = 1; i <= la; i++)
            {
                int[] cur = new int[lb + 1];
                cur[0] = i;
                int menor = cur[0];
                for (int j = 1; j <= lb; j++)
                {
                    int custo = a[i - 1] == b[j - 1] ? 0 : 1;
                    int v = Math.Min(Math.Min(prev[j] + 1, cur[j - 1] + 1), prev[j - 1] + custo);
                    if (i > 1 && j > 1 && a[i - 1] == b[j - 2] && a[i - 2] == b[j - 1]) { v = Math.Min(v, ante[j - 2] + 1); }
                    cur[j] = v;
                    if (v < menor) { menor = v; }
                }
                if (menor > limite) { return limite + 1; }
                ante = prev;
                prev = cur;
            }
            return prev[lb];
        }

        // ---- Palavra colada ---------------------------------------------------

        // "juegoonline" = juego + online. Pedacos da lista; numero solto vale
        // como pedaco; a letra repetida na emenda conta uma vez ("jogo" +
        // "online" = "jogonline"). Aceita UM erro numa palavra generica de 5+
        // letras (jogos, games, online, gratis): "jogooline". Nome de jogo so
        // conta inteiro, para "tetricol" nao virar tetris.
        private List<string> Separar(string token)
        {
            int n = token.Length;
            if (n < 6 || n > MAX_LETRAS) { return null; }
            List<Pedaco>[][] melhor = new List<Pedaco>[2][];
            melhor[0] = new List<Pedaco>[n + 1];
            melhor[1] = new List<Pedaco>[n + 1];
            melhor[0][0] = new List<Pedaco>();
            for (int e = 0; e < 2; e++)
            {
                for (int i = 0; i < n; i++)
                {
                    List<Pedaco> atual = melhor[e][i];
                    if (atual == null) { continue; }
                    List<int> fins = new List<int>();
                    List<Pedaco> cands = new List<Pedaco>();
                    int j = i;
                    while (j < n && char.IsDigit(token[j])) { j++; }
                    if (j > i) { fins.Add(j); cands.Add(new Pedaco(token.Substring(i, j - i), NUMERO, false)); }
                    foreach (string p in vocabOrdem)
                    {
                        int tipo = vocab[p];
                        if (string.CompareOrdinal(token, i, p, 0, p.Length) == 0 && i + p.Length <= n) { fins.Add(i + p.Length); cands.Add(new Pedaco(p, tipo, false)); }
                        if (i > 0 && p.Length > 1 && p[0] == token[i - 1] && i + p.Length - 1 <= n && string.CompareOrdinal(token, i, p, 1, p.Length - 1) == 0)
                        {
                            fins.Add(i + p.Length - 1); cands.Add(new Pedaco(p, tipo, false));
                        }
                        if (e == 0 && p.Length >= 5 && (tipo == FRACO || tipo == SINAL) && !TemNumero(p))
                        {
                            for (int ini = 0; ini < 2; ini++)
                            {
                                if (ini == 1 && (i == 0 || p[0] != token[i - 1])) { continue; }
                                string q = ini == 0 ? p : p.Substring(1);
                                if (ini == 0 && token[i] != q[0]) { continue; }
                                for (int L = q.Length - 1; L <= q.Length + 1; L++)
                                {
                                    if (i + L > n) { continue; }
                                    string pedaco = token.Substring(i, L);
                                    if (pedaco != q && Distancia(pedaco, q, 1) == 1) { fins.Add(i + L); cands.Add(new Pedaco(p, tipo, true)); }
                                }
                            }
                        }
                    }
                    for (int c = 0; c < cands.Count; c++)
                    {
                        int fim = fins[c];
                        if (fim <= i) { continue; }
                        int ne = e + (cands[c].ComErro ? 1 : 0);
                        if (melhor[ne][fim] == null || atual.Count + 1 < melhor[ne][fim].Count)
                        {
                            List<Pedaco> nova = new List<Pedaco>(atual);
                            nova.Add(cands[c]);
                            melhor[ne][fim] = nova;
                        }
                    }
                }
            }
            for (int e = 0; e < 2; e++)
            {
                List<Pedaco> r = melhor[e][n];
                if (r == null) { continue; }
                bool comErro = e == 1;
                if (r.Count == 1)
                {
                    // uma palavra comprida da lista com um erro ("jogoline")
                    if (comErro && r[0].Texto.Length >= 8 && r[0].Tipo == FRACO) { return new List<string> { r[0].Texto }; }
                    continue;
                }
                if (r[0].Tipo == LIGA || r[r.Count - 1].Tipo == LIGA || (r[0].Tipo == SINAL && r[0].Texto.Length < 4)) { continue; }
                bool temJogo = false, curto = false, curtoComErro = false;
                foreach (Pedaco p in r)
                {
                    if (p.Tipo == FRACO || p.Tipo == FORTE || p.Tipo == SITE) { temJogo = true; }
                    if (p.Texto.Length < 3 && p.Tipo != LIGA && p.Tipo != NUMERO) { curto = true; }
                    if (!p.ComErro && p.Texto.Length < 4) { curtoComErro = true; }
                }
                if (!temJogo || curto) { continue; }
                // com um erro: o resto todo certo e sem pedaco curto ("jogooline" sim, "tetricol" nao)
                if (comErro && curtoComErro) { continue; }
                List<string> saida = new List<string>(r.Count);
                foreach (Pedaco p in r) { saida.Add(p.Texto); }
                return saida;
            }
            return null;
        }

        // ---- O que foi achado -------------------------------------------------

        internal sealed class Achado
        {
            internal bool Fraco, Forte, Site, Libera, Agrava, Sinal, Aproximado;
            internal string Trecho, Nome;     // como foi escrito e o nome da lista que pegou
            internal int TipoDoMotivo = -9;

            internal void Marca(int tipo, string trecho, string termo, bool exato)
            {
                if (!exato && (tipo == FRACO || tipo == FORTE || tipo == SITE)) { Aproximado = true; }
                if (tipo == FRACO) { Fraco = true; }
                else if (tipo == FORTE) { Forte = true; }
                else if (tipo == SITE) { Site = true; Forte = true; }
                else if (tipo == LIBERA) { Libera = true; }
                else if (tipo == AGRAVA) { Agrava = true; }
                else if (tipo == SINAL) { Sinal = true; }
                if (tipo == FORTE || tipo == SITE || (tipo == FRACO && TipoDoMotivo != FORTE && TipoDoMotivo != SITE))
                {
                    if (Trecho == null || tipo > TipoDoMotivo) { Trecho = trecho; Nome = termo; TipoDoMotivo = tipo; }
                }
            }
        }

        private struct Unidade
        {
            internal string Forma, Escrito, Cru;
            internal Unidade(string forma, string escrito, string cru) { Forma = forma; Escrito = escrito; Cru = cru; }
        }

        private void Olhar(string texto, Achado achado)
        {
            List<string> ps = Palavras(texto);
            List<Unidade> u = new List<Unidade>();
            foreach (string w in ps)
            {
                string f = Final(w, true);
                string cru = Final(w, false);
                if (exato.ContainsKey(f) || exato.ContainsKey(cru) || peloSom.ContainsKey(Esqueleto(f))) { u.Add(new Unidade(f, w, cru)); continue; }
                List<string> partes = null;
                if (!guarda.Contains(Esqueleto(f)))
                {
                    partes = Separar(f);
                    if (partes == null && cru != f) { partes = Separar(cru); }
                }
                if (partes != null) { foreach (string p in partes) { u.Add(new Unidade(p, w, p)); } }
                else { u.Add(new Unidade(f, w, cru)); }
            }
            for (int i = 0; i < u.Count; i++)
            {
                string uma = u[i].Forma;
                if (!guarda.Contains(Esqueleto(uma)))
                {
                    foreach (string[] pre in prefixos)
                    {
                        if (uma.StartsWith(pre[0], StringComparison.Ordinal)) { achado.Marca(FRACO, u[i].Escrito, pre[1], false); }
                    }
                }
                StringBuilder junta = new StringBuilder();
                StringBuilder jcru = new StringBuilder();
                List<string> jescrito = new List<string>();
                for (int j = i; j < u.Count && j < i + MAX_JUNTAS; j++)
                {
                    junta.Append(u[j].Forma);
                    jcru.Append(u[j].Cru);
                    if (jescrito.Count == 0 || jescrito[jescrito.Count - 1] != u[j].Escrito) { jescrito.Add(u[j].Escrito); }
                    if (junta.Length > MAX_LETRAS) { break; }
                    string n = Colapsa(junta.ToString());
                    string trecho = string.Join(" ", jescrito.ToArray());
                    bool ehExato = u[j].Forma == Final(u[j].Escrito, true);
                    Entrada achou;
                    if (!exato.TryGetValue(n, out achou)) { exato.TryGetValue(Colapsa(jcru.ToString()), out achou); }
                    if (achou == null && !guarda.Contains(Esqueleto(n)))
                    {
                        peloSom.TryGetValue(Esqueleto(n), out achou);
                        ehExato = false;
                    }
                    if (achou != null) { achado.Marca(achou.Tipo, trecho, achou.Original, ehExato); continue; }
                    if (j - i > 1) { continue; }
                    string en = Esqueleto(n);
                    if (en.Length < 6 || guarda.Contains(en)) { continue; }
                    // nome de varias palavras so por aproximacao quando escrito
                    // colado ("subwayurfers"): separado, cada palavra pode ser
                    // uma palavra de verdade ("bulky scholarship")
                    bool colado = j == i && u[i].Forma == Final(u[i].Escrito, true);
                    foreach (Aproximado a in aproximados)
                    {
                        if (a.Esqueleto[0] != en[0] || (a.Junto && !colado)) { continue; }
                        // pelo som ou pela letra (trocar letras vizinhas muda o som do c)
                        if (Distancia(en, a.Esqueleto, a.Limite) <= a.Limite || Distancia(n, a.Forma, a.Limite) <= a.Limite)
                        {
                            achado.Marca(a.Tipo, trecho, a.Original, false);
                            break;
                        }
                    }
                }
            }
            // "subwey surfers": nome de 2 a 4 palavras com UM erro numa palavra
            // de 6+ letras e as outras certas; a palavra errada nao pode ser
            // palavra de verdade (guarda)
            string[] es = new string[ps.Count];
            for (int i = 0; i < ps.Count; i++) { es[i] = Esqueleto(Final(ps[i], true)); }
            foreach (Frase f in frases)
            {
                int k = f.Palavras.Length;
                for (int i = 0; i + k <= es.Length; i++)
                {
                    int erros = 0;
                    for (int x = 0; x < k; x++)
                    {
                        string a = es[i + x], b = f.Palavras[x];
                        if (a == b) { continue; }
                        if (erros > 0 || b.Length < 6 || a.Length == 0 || a[0] != b[0] || guarda.Contains(a) || Distancia(a, b, 1) > 1) { erros = 2; break; }
                        erros = 1;
                    }
                    if (erros == 1)
                    {
                        string[] trecho = new string[k];
                        ps.CopyTo(i, trecho, 0, k);
                        achado.Marca(f.Tipo, string.Join(" ", trecho), f.Original, false);
                    }
                }
            }
        }

        // Pesquisa de jogo: devolve o que pegou, ou null
        internal Achado Busca(string texto)
        {
            if (total == 0 || string.IsNullOrEmpty(texto)) { return null; }
            Achado a = new Achado();
            Olhar(texto, a);
            return a.Forte || (a.Fraco && (!a.Libera || a.Agrava)) ? a : null;
        }

        // Tudo o que o texto tem (para quem junta com outras provas, como a
        // leitura de pagina): nunca nulo
        internal Achado Ver(string texto)
        {
            Achado a = new Achado();
            if (!string.IsNullOrEmpty(texto)) { Olhar(texto, a); }
            return a;
        }

        internal bool Proibida(string texto)
        {
            return Busca(texto) != null;
        }

        // ---- Site de jogo fora da lista ---------------------------------------

        // Sites onde qualquer um publica: o nome do site esta no comeco do
        // endereco (meujogo.github.io) ou no caminho (sites.google.com/view/...).
        private static readonly string[] Hospedagem = new string[] {
            "github.io", "gitlab.io", "sites.google.com", "vercel.app", "netlify.app", "pages.dev", "web.app",
            "firebaseapp.com", "glitch.me", "replit.app", "repl.co", "weebly.com", "wixsite.com", "blogspot.com",
            "neocities.org", "surge.sh", "onrender.com", "herokuapp.com", "googleusercontent.com", "translate.goog" };
        private static readonly string[] FimComum = new string[] {
            "com", "net", "org", "br", "io", "gov", "edu", "www", "app", "online", "site", "co", "info", "me", "tv",
            "xyz", "top", "gg", "fun", "games", "game", "html", "php", "htm" };

        internal static List<string> RotulosDoEndereco(string host, string caminho)
        {
            List<string> partes = new List<string>(host.Split('.'));
            while (partes.Count > 1 && Array.IndexOf(FimComum, partes[partes.Count - 1]) >= 0) { partes.RemoveAt(partes.Count - 1); }
            List<string> rot = new List<string>();
            foreach (string p in partes) { if (p.Length > 0 && p != "www") { rot.Add(p); } }
            foreach (string h in Hospedagem)
            {
                bool igual = host == h;
                bool dentro = host.EndsWith("." + h, StringComparison.Ordinal);
                if (!igual && !dentro) { continue; }
                List<string> seg = new List<string>();
                foreach (string s in (caminho ?? "").Split('/', '?', '#', '&', '='))
                {
                    if (s.Length > 0 && seg.Count < 3) { seg.Add(s); }
                }
                if (dentro)
                {
                    string antes = host.Substring(0, host.Length - h.Length - 1);
                    int ponto = antes.LastIndexOf('.');
                    rot = new List<string>();
                    rot.Add(ponto >= 0 ? antes.Substring(ponto + 1) : antes);
                }
                rot.AddRange(seg);
                break;
            }
            return rot;
        }

        // Endereco com cara de site de jogo (jogosonline.com.br,
        // unblocked-games.github.io): devolve o que pegou, ou null
        internal Achado Site(string host, string caminho)
        {
            if (total == 0 || string.IsNullOrEmpty(host)) { return null; }
            Achado a = new Achado();
            foreach (string r in RotulosDoEndereco(host, caminho)) { Olhar(r.Replace('-', ' ').Replace('_', ' '), a); }
            return a.Forte || (a.Fraco && !a.Libera) ? a : null;
        }
    }
}
