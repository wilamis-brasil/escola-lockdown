// Jogo dentro de uma pagina que nenhuma lista conhece (o que o mascote le da pagina).

using System;
using System.Collections.Generic;
using System.IO;
using System.Text.RegularExpressions;

namespace WLFS
{
    // ---- Jogo dentro de uma pagina que nenhuma lista conhece --------------
    //
    // O mascote le cada quadro da aba (a pagina e os iframes dentro dela)
    // pela acessibilidade do Windows (Leitor.Ler). Fecha so com duas provas
    // juntas, nunca com uma:
    //  1. um jogo ocupando a tela (canvas ou iframe grande com nome de jogo,
    //     ou motor de jogo como Unity e Construct) e o nome da pagina dizendo
    //     jogo; ou
    //  2. uma pagina feita de links para jogos (portal) com jogo no nome; ou
    //  3. alguem jogando: muitas teclas de andar (WASD, setas), seguradas,
    //     quase nenhuma outra, com alguma coisa grande ocupando a tela.
    // Palavra de aula no nome (aprender, escola, matematica...) libera, a
    // nao ser que o nome tambem diga desbloqueado ou que o titulo traga o
    // nome de um jogo ou de um site de jogos (Roblox, Friv), como na busca. Anuncio, video, login e
    // aviso de cookies nunca contam como jogo. Uma palavra sozinha, um
    // canvas sozinho ou o teclado sozinho nunca fecham nada.
    internal static class Pagina
    {
        internal sealed class Resultado
        {
            internal string Acao = "ok";
            internal string Motivo = "";
        }

        private const RegexOptions OPCOES = RegexOptions.IgnoreCase | RegexOptions.CultureInvariant;

        // Quadro de anuncio, video, login, aviso de cookies e afins
        private static readonly Regex Ruim = new Regex(
            @"(doubleclick\.net|googlesyndication|amazon-adsystem|2mdn\.net|imasdk\.googleapis|adroll|adnxs|criteo|taboola|outbrain|"
            + @"privacy-mgmt|recaptcha|stripe\.(com|network)|safeframe|chromewebdata|^srcdoc$|^blank$|youtube(-nocookie)?\.com/embed|"
            + @"vimeo\.com|cloudflarestream|videodelivery|mdstrm|sharethrough|protechts|nflximg|"
            + @"consent|cookiebot|onetrust|sp_message|accounts\.google|oauth|check-session|pubmatic|rubiconproject|openx\.net|3lift|indexww|"
            + @"smartadserver|onetag|liadm|richaudience|adtrafficquality|media\.net|casalemedia|usersync|user-sync|youtube|player\.twitch|"
            + @"dailymotion|wistia|jwplayer|brightcove|kaltura|spotify|soundcloud|disqus|facebook|twitter|instagram|tiktok|"
            + @"maps\.google|google\.com/maps)", OPCOES);
        private static readonly Regex NomeRuim = new Regex(
            @"google_ads|aswift_|adsbygoogle|ad_iframe|ad-container|brand_safety|apstag|amznad|ima-container|dclk|sp_message|consent|"
            + @"cookie|video|youtube|player-wrap|trailer", OPCOES);
        // Jogo no endereco do iframe (games.poki.com, /games/...)
        private static readonly Regex JogoNoEndereco = new Regex(
            @"(?:^|[./_-])(games?|jogos?|juegos?|jeux|spiele|gameframe|game-frame|html5games?|arcade|play)(?:[./_-]|$)", OPCOES);
        // Jogo no nome de classe ou id em volta do canvas ou do iframe
        private static readonly Regex JogoNoNome = new Regex(
            @"(?:^|[\s_-])(game|games|jogo|juego|gameframe|gamecanvas|game-canvas|game-iframe|game-container|game-element|"
            + @"gamecontainer|gameiframe|c2canvas|c3canvas|unity-canvas|unity-container|emscripten|ruffle)(?:[\s_-]|$)", OPCOES);
        private static readonly string[] MotoresFortes = new string[] {
            "unity", "construct", "gamemaker", "godot", "cocos", "phaser", "ruffle", "emulador", "kit-de-jogo" };
        // Palavras de aula no nome da pagina (alem das PalavrasQueLiberam)
        private static readonly string[] Aula = new string[] {
            "learn", "learning", "aprenda", "aprender", "aprendizagem", "educational", "education", "educacao", "educativo",
            "educativos", "educativa", "educativas", "escola", "escolar", "escolares", "school", "schools", "student", "students",
            "aluno", "alunos", "teacher", "teachers", "professor", "professores", "classroom", "lesson", "lessons", "aula", "aulas",
            "curriculum", "curriculo", "bncc", "math", "maths", "mathematics", "matematica", "coding", "programming", "programacao",
            "science", "ciencia", "ciencias", "typing", "digitacao", "practice", "worksheets", "flashcards", "homework", "enem",
            "vestibular", "kindergarten", "preschool", "alfabetizacao", "tabuada", "stem" };
        private static Termos aula;
        private static Termos TermosDeAula
        {
            get
            {
                if (aula == null)
                {
                    List<string> l = new List<string>();
                    foreach (string p in Aula) { l.Add("+" + p); }
                    aula = Termos.Ler(l);
                }
                return aula;
            }
        }

        // Limites das provas. Os valores vem do mascote.ini (gravado pelo WLFS
        // a partir do config.psd1, onde esta o porque de cada um); sem o
        // arquivo, ou com valor fora da faixa, valem estes, os medidos.
        internal static int CanvasNaTela = 40;          // % da tela que o canvas ocupa
        internal static int IframeNaTela = 25;          // % da tela que o maior iframe ocupa
        internal static int LinksDeJogo = 30;           // portal: links para paginas de jogo
        internal static double ParteDeLinksDeJogo = 0.6;
        internal static int TeclasDeAndar = 40;         // em 20 s (WASD e setas)
        internal static int TeclasDiferentes = 2;
        internal static int TeclasSeguradas = 4;
        internal static double ParteDeTeclasDeAndar = 0.85;

        // Le os limites do mascote.ini da pasta (linhas Nome=numero).
        internal static void Configurar(string pasta)
        {
            try
            {
                string ini = Path.Combine(pasta, "mascote.ini");
                if (!File.Exists(ini)) { return; }
                foreach (string linha in File.ReadAllLines(ini))
                {
                    int i = linha.IndexOf('=');
                    int v;
                    if (i <= 0 || !int.TryParse(linha.Substring(i + 1).Trim(), System.Globalization.NumberStyles.None, System.Globalization.CultureInfo.InvariantCulture, out v)) { continue; }
                    switch (linha.Substring(0, i).Trim())
                    {
                        case "PaginaCanvasNaTela": if (v >= 10 && v <= 100) { CanvasNaTela = v; } break;
                        case "PaginaIframeNaTela": if (v >= 10 && v <= 100) { IframeNaTela = v; } break;
                        case "PaginaLinksDeJogo": if (v >= 5 && v <= 500) { LinksDeJogo = v; } break;
                        case "PaginaParteDeLinksDeJogo": if (v >= 10 && v <= 100) { ParteDeLinksDeJogo = v / 100.0; } break;
                        case "PaginaTeclasDeAndar": if (v >= 10 && v <= 1000) { TeclasDeAndar = v; } break;
                        case "PaginaTeclasDiferentes": if (v >= 1 && v <= 8) { TeclasDiferentes = v; } break;
                        case "PaginaTeclasSeguradas": if (v >= 1 && v <= 100) { TeclasSeguradas = v; } break;
                        case "PaginaParteDeTeclasDeAndar": if (v >= 50 && v <= 100) { ParteDeTeclasDeAndar = v / 100.0; } break;
                    }
                }
            }
            catch (Exception erroContornado) { Falhas.Contornado("Pagina.Configurar", erroContornado); }
        }

        private static bool EhRuim(string endereco) { return Ruim.IsMatch(endereco ?? ""); }

        // Link que leva a uma pagina de jogo (games.site.com, /jogos/...)
        internal static bool LinkDeJogo(string endereco) { return !string.IsNullOrEmpty(endereco) && JogoNoEndereco.IsMatch(endereco); }

        private static string Junta(Dictionary<string, object> q, params string[] campos)
        {
            List<string> p = new List<string>();
            foreach (string c in campos) { p.Add(Campos.Txt(q, c)); }
            return string.Join(" | ", p.ToArray());
        }

        // Maior iframe do quadro: "host/caminho pct"
        private static bool MaiorIframe(Dictionary<string, object> q, out string src, out int pct)
        {
            src = ""; pct = 0;
            foreach (string e in Campos.Lista(q, "fr"))
            {
                int b = e.LastIndexOf(' ');
                int n;
                if (b <= 0 || !int.TryParse(e.Substring(b + 1), System.Globalization.NumberStyles.None, System.Globalization.CultureInfo.InvariantCulture, out n)) { continue; }
                if (n <= 0 || n > 100 || n <= pct) { continue; }
                pct = n; src = e.Substring(0, b);
            }
            return pct > 0;
        }

        private static bool TemMotorForte(Dictionary<string, object> q)
        {
            foreach (string m in Campos.Lista(q, "mo")) { if (Array.IndexOf(MotoresFortes, m) >= 0) { return true; } }
            return false;
        }

        // Um jogo ocupando a tela. Com "qualquer", basta algo grande que
        // nao seja anuncio nem video (para a prova do teclado).
        internal static string Campo(List<Dictionary<string, object>> quadros, bool qualquer)
        {
            foreach (Dictionary<string, object> q in quadros)
            {
                if (!Campos.Sim(q, "top") && EhRuim(Campos.Txt(q, "u"))) { continue; }
                double cv = Campos.Num(q, "cvp");
                if (cv >= CanvasNaTela && cv <= 100 && (qualquer || JogoNoNome.IsMatch(Campos.Txt(q, "cvn")) || TemMotorForte(q)))
                {
                    return "canvas " + Campos.Txt(q, "u");
                }
                string src; int pct;
                if (MaiorIframe(q, out src, out pct) && pct >= IframeNaTela)
                {
                    string nomes = Campos.Txt(q, "frn");
                    if (EhRuim(src) || NomeRuim.IsMatch(nomes)) { continue; }
                    if (qualquer || JogoNoEndereco.IsMatch(src) || JogoNoNome.IsMatch(nomes)) { return "iframe " + src; }
                }
            }
            return null;
        }

        internal static bool TecladoDeJogo(Dictionary<string, object> q)
        {
            Dictionary<string, object> kb = Campos.Obj(q, "kb");
            if (kb == null) { return false; }
            return TeclasDeJogo(Campos.Num(kb, "m"), Campos.Num(kb, "d"), Campos.Num(kb, "h"), Campos.Num(kb, "o"));
        }

        // Muitas teclas de andar, seguradas, quase nenhuma outra (Andar.cs)
        internal static bool TeclasDeJogo(double m, double d, double h, double o)
        {
            return m >= TeclasDeAndar && d >= TeclasDiferentes && h >= TeclasSeguradas && m / (m + o) >= ParteDeTeclasDeAndar;
        }

        private static bool DizJogo(Termos.Achado a) { return a.Forte || a.Fraco; }

        internal static Resultado Avaliar(List<Dictionary<string, object>> quadros, Termos termos)
        {
            Resultado r = new Resultado();
            if (quadros == null || quadros.Count == 0) { return r; }
            Dictionary<string, object> topo = null;
            foreach (Dictionary<string, object> q in quadros) { if (Campos.Sim(q, "top")) { topo = q; break; } }
            if (topo == null) { topo = quadros[0]; }
            string nome = Junta(topo, "ti", "de");
            Termos.Achado a = termos.Ver(nome);
            bool nomeDeJogo = termos.Ver(Campos.Txt(topo, "ti")).Forte;
            bool deAula = (a.Libera || TermosDeAula.Ver(nome).Libera) && !a.Agrava && !nomeDeJogo;
            if (deAula) { return r; }
            bool jogo = DizJogo(a);
            if (!jogo)
            {
                List<string> sub = new List<string>();
                foreach (Dictionary<string, object> q in quadros)
                {
                    string ti = Campos.Txt(q, "ti");
                    if (q != topo && !Campos.Sim(q, "top") && ti.Length > 0 && !EhRuim(Campos.Txt(q, "u"))) { sub.Add(ti); }
                }
                if (sub.Count > 0) { jogo = DizJogo(termos.Ver(string.Join(" | ", sub.ToArray()))); }
            }
            string titulo = Campos.Txt(topo, "ti");
            if (titulo.Length > 80) { titulo = titulo.Substring(0, 80); }
            string campo = Campo(quadros, false);
            if (campo != null && jogo) { r.Acao = "fechar"; r.Motivo = "jogo|" + titulo; return r; }
            double lk = Campos.Num(topo, "lk"), lkj = Campos.Num(topo, "lkj");
            if (lkj >= LinksDeJogo && lk > 0 && lkj / lk >= ParteDeLinksDeJogo && DizJogo(termos.Ver(Campos.Txt(topo, "ti"))))
            {
                r.Acao = "fechar"; r.Motivo = "portal|" + titulo; return r;
            }
            if (TecladoDeJogo(topo) && Campo(quadros, true) != null) { r.Acao = "fechar"; r.Motivo = "teclado|" + titulo; }
            return r;
        }
    }
}
