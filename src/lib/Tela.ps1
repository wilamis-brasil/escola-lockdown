# Tela do instalador: preta, cinza e branca, com vermelho so no que
# importa. No alto, a arte do PROATI: em pontos no Windows Terminal (que
# tem a fonte com esses pontos) e em meios blocos no console classico do
# Windows 10 e 11 (as fontes dele so tem os blocos); embaixo, as etapas e a
# barra em blocos, como as luzes de troca de marcha de um painel.
#
# So liga numa janela de verdade: /silencioso, tarefa agendada, saida
# redirecionada, janela estreita, Windows antes do 1703 ou o console legado
# (sem cores de 24 bits) ficam na tela simples de
# sempre. Qualquer falha aqui tambem volta para a tela simples: a tela nunca
# e o motivo de uma instalacao parar. O log em arquivo e o mesmo nas duas.
#
# Quem escreve no console e uma classe pequena em C# (WriteConsoleW): ela
# nao depende da pagina de codigo do console, entao o que o WLFS le de
# outros programas (powercfg, schtasks...) continua igual. Ela tambem
# desenha o rodape animado (etapa atual, barra e aviso) no fim da tela.
#
# O codigo fica so em ASCII: letra com acento e kanji entram por \u, via
# Get-WLTelaTexto.

$Script:WL_E = [string][char]27

# Cores (r;g;b). Preto, cinzas e branco; o vermelho fica para a etapa
# atual, a barra, os avisos e os erros.
$Script:WL_TelaCor = @{
    Brilho   = '244;244;244'
    Branco   = '214;214;214'
    Cinza    = '124;124;124'
    Escuro   = '68;68;68'
    Linha    = '36;36;36'
    Vermelho = '225;6;0'
}

# Escrita no console e rodape animado. C# 5 (o compilador do .NET Framework
# que o Add-Type usa no Windows PowerShell 5.1).
$Script:WL_TelaCodigo = @'
using System;
using System.IO;
using System.Runtime.InteropServices;
using System.Text;
using System.Threading;

namespace WLFS
{
    public static class Tela
    {
        [DllImport("kernel32.dll", SetLastError = true)]
        private static extern IntPtr GetStdHandle(int nStdHandle);
        [DllImport("kernel32.dll", SetLastError = true)]
        private static extern bool GetConsoleMode(IntPtr hConsoleHandle, out uint lpMode);
        [DllImport("kernel32.dll", SetLastError = true)]
        private static extern bool SetConsoleMode(IntPtr hConsoleHandle, uint dwMode);
        [DllImport("kernel32.dll", SetLastError = true, CharSet = CharSet.Unicode)]
        private static extern bool WriteConsoleW(IntPtr hConsoleOutput, string lpBuffer, uint nNumberOfCharsToWrite, out uint lpNumberOfCharsWritten, IntPtr lpReserved);
        [DllImport("kernel32.dll")]
        private static extern IntPtr GetConsoleWindow();
        [DllImport("user32.dll", CharSet = CharSet.Unicode)]
        private static extern int GetClassNameW(IntPtr hWnd, StringBuilder lpClassName, int nMaxCount);

        // Nome da classe da janela do console. "PseudoConsoleWindow" = o
        // console e desenhado por um terminal moderno (Windows Terminal),
        // tambem quando o Windows abre o .bat como administrador direto no
        // Terminal (ai a variavel WT_SESSION nao existe).
        public static string ClasseDaJanela()
        {
            try
            {
                IntPtr w = GetConsoleWindow();
                if (w == IntPtr.Zero) { return ""; }
                StringBuilder sb = new StringBuilder(256);
                return GetClassNameW(w, sb, sb.Capacity) > 0 ? sb.ToString() : "";
            }
            catch { return ""; }
        }

        private const int SAIDA_PADRAO = -11;
        private const uint PROCESSAR_SAIDA = 0x0001;
        private const uint TERMINAL_VIRTUAL = 0x0004;
        private const string ESC = "\u001b[";
        private static int bloco = 7;    // linhas do rodape animado (7 ou 5)
        private const int M = 4;         // margem esquerda do texto

        private static readonly object trava = new object();
        private static IntPtr saida = IntPtr.Zero;
        private static uint modoAntes;
        private static bool mudouModo;
        private static bool ligada;
        private static bool blocoVisivel;
        private static Thread fio;
        private static int geracao;
        private static string etapa = "";
        private static int numero;
        private static int feitas;
        private static int total = 1;
        private static long inicioTicks;
        private static int quadro;
        private static double mostrado;
        private static int colunas = 100;
        private static bool terminalNovo;
        private static string rodape = "";
        private static StreamWriter gravacao;
        private static int larguraFixa;

        public static bool Ligada { get { return ligada; } }

        // Liga o modo de terminal (cores e movimentos do cursor). Falso =
        // console antigo ou saida redirecionada: fica a tela simples.
        public static bool Ligar()
        {
            lock (trava)
            {
                if (ligada) { return true; }
                IntPtr h = GetStdHandle(SAIDA_PADRAO);
                if (h == IntPtr.Zero || h == new IntPtr(-1)) { return false; }
                uint m;
                if (!GetConsoleMode(h, out m)) { return false; }
                uint novo = m | PROCESSAR_SAIDA | TERMINAL_VIRTUAL;
                bool mudou = false;
                if (novo != m)
                {
                    if (!SetConsoleMode(h, novo)) { return false; }
                    mudou = true;
                }
                uint confere;
                if (!GetConsoleMode(h, out confere) || (confere & TERMINAL_VIRTUAL) == 0)
                {
                    if (mudou) { SetConsoleMode(h, m); }
                    return false;
                }
                saida = h;
                modoAntes = m;
                mudouModo = mudou;
                ligada = true;
                inicioTicks = DateTime.UtcNow.Ticks;
                return true;
            }
        }

        // Grava a tela num arquivo em vez do console (fotos da tela no CI).
        public static bool Gravar(string arquivo, int largura)
        {
            lock (trava)
            {
                if (ligada) { return true; }
                gravacao = new StreamWriter(arquivo, false, new UTF8Encoding(false));
                gravacao.AutoFlush = true;
                larguraFixa = largura;
                ligada = true;
                inicioTicks = DateTime.UtcNow.Ticks;
                return true;
            }
        }

        // Largura do texto (sem passar da arte), se e Windows Terminal e a
        // linha fixa do aviso no fim do rodape.
        // Altura do rodape animado: 7 linhas, ou 5 ou 3 numa janela baixa. So
        // antes de ComecarBarra.
        public static void Rodape(int linhas)
        {
            lock (trava)
            {
                if (!blocoVisivel) { bloco = linhas <= 3 ? 3 : (linhas <= 5 ? 5 : 7); }
            }
        }

        public static void Configurar(int colunasDoTexto, bool novo, string linhaDoRodape)
        {
            lock (trava)
            {
                colunas = Math.Max(40, colunasDoTexto);
                terminalNovo = novo;
                rodape = linhaDoRodape ?? "";
            }
        }

        private static void EscreverCru(string s)
        {
            if (!ligada || string.IsNullOrEmpty(s)) { return; }
            if (gravacao != null)
            {
                try { gravacao.Write(s); } catch (Exception) { gravacao = null; ligada = false; }   // disco cheio na gravacao do CI: para de desenhar
                return;
            }
            int pos = 0;
            while (pos < s.Length)
            {
                int n = Math.Min(16384, s.Length - pos);
                if (n < s.Length - pos && char.IsHighSurrogate(s[pos + n - 1])) { n--; }
                uint escritos;
                if (!WriteConsoleW(saida, s.Substring(pos, n), (uint)n, out escritos, IntPtr.Zero)) { return; }
                pos += n;
            }
        }

        public static void Escrever(string s)
        {
            lock (trava) { EscreverCru(s); }
        }

        // Uma linha inteira acima do rodape; o rodape volta logo abaixo dela.
        public static void Linha(string texto)
        {
            lock (trava)
            {
                if (blocoVisivel) { ApagarBloco(); }
                EscreverCru((texto ?? "") + ESC + "0m" + ESC + "K\r\n");
                if (blocoVisivel) { DesenharBloco(true); }
            }
        }

        public static void ComecarBarra(int totalDeEtapas)
        {
            lock (trava)
            {
                if (!ligada) { return; }
                total = Math.Max(1, totalDeEtapas);
                feitas = 0;
                numero = 0;
                etapa = "";
                quadro = 0;
                mostrado = 0;
                inicioTicks = DateTime.UtcNow.Ticks;
                blocoVisivel = true;
                geracao++;
                int minha = geracao;
                fio = new Thread(delegate () { Girar(minha); });
                fio.IsBackground = true;
                fio.Name = "WLFS.Tela";
                fio.Start();
                DesenharBloco(true);
            }
        }

        // Nome vazio: fim de uma etapa. O nome e o numero da ultima ficam ate
        // a proxima comecar; so a barra anda.
        public static void Etapa(string nome, int jaFeitas, int totalDeEtapas)
        {
            lock (trava)
            {
                feitas = Math.Max(0, jaFeitas);
                total = Math.Max(Math.Max(1, totalDeEtapas), feitas + 1);
                if (!string.IsNullOrEmpty(nome))
                {
                    etapa = Limpo(nome);
                    numero = feitas + 1;
                }
                if (blocoVisivel) { DesenharBloco(false); }
            }
        }

        private static void Girar(int minha)
        {
            while (true)
            {
                Thread.Sleep(80);
                if (!Monitor.TryEnter(trava, 40)) { continue; }
                try
                {
                    if (minha != geracao || !blocoVisivel || !ligada) { return; }
                    quadro++;
                    DesenharBloco(false);
                }
                catch { return; }
                finally { Monitor.Exit(trava); }
            }
        }

        // Apaga o rodape e para a animacao. Final: deixa a barra cheia como
        // linha fixa (100%).
        public static void PararBarra(bool final)
        {
            Thread f;
            lock (trava)
            {
                geracao++;
                f = fio;
                fio = null;
                if (blocoVisivel)
                {
                    ApagarBloco();
                    if (final) { EscreverCru(LinhaDaBarra(-1, 100, Segundos()) + ESC + "0m" + ESC + "K\r\n"); }
                    blocoVisivel = false;
                }
            }
            if (f != null && f != Thread.CurrentThread) { f.Join(1000); }
        }

        public static void Desligar()
        {
            PararBarra(false);
            PararChuva();
            lock (trava)
            {
                if (!ligada) { return; }
                EscreverCru(ESC + "0m" + ESC + "?25h");
                if (mudouModo) { SetConsoleMode(saida, modoAntes); }
                mudouModo = false;
                ligada = false;
                if (gravacao != null)
                {
                    try { gravacao.Dispose(); } catch (Exception) { /* o fim da gravacao se perde; a tela ja fechou */ }
                    gravacao = null;
                }
            }
        }

        private static double Segundos()
        {
            return (DateTime.UtcNow.Ticks - inicioTicks) / (double)TimeSpan.TicksPerSecond;
        }

        // O cursor fica sempre no fim da ultima linha do rodape.
        private static void ApagarBloco()
        {
            EscreverCru("\r" + ESC + (bloco - 1).ToString() + "A" + ESC + "J");
        }

        private static void DesenharBloco(bool novo)
        {
            int pct = (int)Math.Floor(feitas * 100.0 / Math.Max(1, total));
            if (pct > 99) { pct = 99; }
            // a barra corre atras do valor certo, como o ponteiro do conta-giros
            double passo = (pct - mostrado) * 0.25;
            if (passo > 0 && passo < 0.5) { passo = Math.Min(0.5, pct - mostrado); }
            mostrado += passo;
            // 7 linhas: etapa, 2 vazias, barra, 2 vazias, aviso; 5 linhas
            // (janela baixa): etapa, vazia, barra, vazia, aviso; 3 linhas
            // (bem baixa): etapa, barra, aviso.
            string[] l = new string[bloco];
            for (int i = 0; i < bloco; i++) { l[i] = ""; }
            l[0] = LinhaDaEtapa(quadro, numero, etapa);
            l[bloco == 7 ? 3 : (bloco == 5 ? 2 : 1)] = LinhaDaBarra(quadro, mostrado, Segundos());
            l[bloco - 1] = rodape;
            StringBuilder sb = new StringBuilder(4096);
            if (!novo) { sb.Append('\r').Append(ESC).Append(bloco - 1).Append('A'); }
            for (int i = 0; i < bloco; i++)
            {
                sb.Append('\r').Append(l[i]).Append(ESC).Append("0m").Append(ESC).Append('K');
                if (i < bloco - 1) { sb.Append("\r\n"); }
            }
            EscreverCru(sb.ToString());
        }

        public static int Largura()
        {
            if (larguraFixa > 0) { return larguraFixa; }
            try
            {
                int w = Console.WindowWidth;
                return w > 0 ? w : 100;
            }
            catch { return 100; }
        }

        private static string Limpo(string s)
        {
            if (string.IsNullOrEmpty(s)) { return ""; }
            StringBuilder sb = new StringBuilder(s.Length);
            foreach (char c in s) { sb.Append(c < ' ' || c == '\u007f' ? ' ' : c); }
            return sb.ToString();
        }

        public static string Cor(int r, int g, int b)
        {
            return ESC + "38;2;" + r.ToString() + ";" + g.ToString() + ";" + b.ToString() + "m";
        }

        public static string Cortar(string s, int max)
        {
            if (s == null) { return ""; }
            if (max <= 0) { return ""; }
            if (s.Length <= max) { return s; }
            if (max <= 1) { return s.Substring(0, max); }
            return s.Substring(0, max - 1) + "\u2026";
        }

        // Fim do texto: a margem direita igual a esquerda.
        private static int Fim() { return Math.Min(colunas, Largura()) - M; }

        //  "  > 09   nome da etapa ........................ ..."
        public static string LinhaDaEtapa(int quadroAtual, int num, string nome)
        {
            int fim = Fim();
            if (num < 1) { return ""; }
            StringBuilder sb = new StringBuilder(256);
            sb.Append("  ").Append(ESC).Append("1m").Append(Cor(225, 6, 0)).Append('\u203a').Append(ESC).Append("22m ");
            sb.Append(Cor(244, 244, 244)).Append(num.ToString("00")).Append("   ");
            int livre = fim - (M + 5) - 4;
            string n = Cortar(Limpo(nome), livre);
            sb.Append(ESC).Append("1m").Append(n).Append(ESC).Append("22m");
            int usado = M + 5 + n.Length;
            int pontos = quadroAtual < 0 ? 3 : (quadroAtual / 4) % 4;
            sb.Append(new string(' ', Math.Max(1, fim - 3 - usado)));
            sb.Append(Cor(124, 124, 124)).Append(new string('\u00b7', pontos)).Append(new string(' ', 3 - pontos));
            return sb.ToString();
        }

        // Barra em blocos, vermelho cheio e cinza escuro vazio:
        //  "    ######..................   25%  00:41"
        // quadroAtual < 0: barra final, parada.
        public static string LinhaDaBarra(int quadroAtual, double pct, double segundos)
        {
            int fim = Fim();
            int n = fim - M - 13;
            if (n < 4) { return ""; }
            char bloco = terminalNovo ? '\u2596' : '\u258c';
            int cheio = (int)Math.Round(n * Math.Max(0, Math.Min(100, pct)) / 100.0);
            if (pct > 0 && cheio == 0) { cheio = 1; }
            StringBuilder sb = new StringBuilder(64 + n * 2);
            sb.Append(new string(' ', M));
            if (cheio > 0)
            {
                sb.Append(Cor(227, 0, 27)).Append(bloco, cheio - 1);
                // ponta da barra piscando, como a luz de troca de marcha
                bool acesa = quadroAtual >= 0 && (quadroAtual % 6) < 3;
                sb.Append(acesa ? Cor(255, 92, 92) : Cor(227, 0, 27)).Append(bloco);
            }
            if (n > cheio) { sb.Append(Cor(40, 40, 40)).Append(bloco, n - cheio); }
            int p = (int)Math.Round(pct);
            sb.Append("  ").Append(ESC).Append("1m").Append(Cor(244, 244, 244)).Append((p.ToString() + "%").PadLeft(4)).Append(ESC).Append("22m");
            int s = segundos > 0 ? (int)segundos : 0;
            int min = Math.Min(99, s / 60);
            sb.Append("  ").Append(Cor(124, 124, 124)).Append(min.ToString("00")).Append(':').Append((s % 60).ToString("00"));
            return sb.ToString();
        }

        // Arte parada: 2 bytes por celula, o desenho dos 8 pontos e o cinza.
        // Uma linha de texto por linha da arte: em pontos (braille) no
        // Windows Terminal, em blocos no console classico (veja Forma).
        public static string[] Arte(byte[] dados, int cols, int linhas)
        {
            return Arte(dados, cols, linhas, null, false);
        }

        public static string[] Arte(byte[] dados, int cols, int linhas, int[] efeitos, bool emBlocos)
        {
            Forma f = new Forma(dados, cols, linhas, efeitos, emBlocos);
            string[] saidaArte = new string[linhas];
            for (int j = 0; j < linhas; j++)
            {
                int fim = -1;
                for (int i = 0; i < cols; i++) { if (f.Tem(j * cols + i)) { fim = i; } }
                StringBuilder sb = new StringBuilder(cols * (emBlocos ? 12 : 3));
                long cor = -1;
                for (int i = 0; i <= fim; i++)
                {
                    int k = j * cols + i;
                    if (!f.Tem(k)) { Espaco(sb, emBlocos, ref cor); continue; }
                    int g = f.Cinza[k];
                    Pintar(sb, f, k, (g << 16) | (g << 8) | g, ref cor);
                }
                saidaArte[j] = sb.ToString();
            }
            return saidaArte;
        }

        // ---- Chuva vermelha e brilhos da arte ----------------------------
        // Letras em katakana caem em vermelho so nas celulas livres (por
        // tras da menina, da espada e do "wlfs", sem cruzar nenhum dos tres).
        // Na abertura cada quadro redesenha a arte inteira, que aparece de
        // cima para baixo. Depois a arte fica parada no alto da tela (as
        // etapas rolam embaixo dela) e um fio so troca as celulas que
        // mudaram: a chuva, um brilho que corre pela lamina, a estrela da
        // lamina pulsando e um reflexo vermelho que passa pelo "wlfs".
        // livre: 1 bit por celula, linha por linha (bit 0 = primeira).
        // efeitos: estrela (coluna, linha), primeira e ultima linha da
        // lamina, retangulo do "wlfs" (coluna, linha do inicio e do fim).

        private static int quadrosPorSegundo = 30;
        private const int NIVEIS = 20;
        private static readonly string SALVAR = new string((char)27, 1) + "7";
        private static readonly string VOLTAR = new string((char)27, 1) + "8";
        private static Motor motor;
        private static Thread fioChuva;
        private static int geracaoChuva;
        private static int topoChuva = 1;
        private static bool margens;

        // Letras da chuva no console classico: as fontes dele (Consolas,
        // Lucida Console) nao tem katakana.
        private const string CHUVA_CLASSICA = "0123456789ABCDEFHKMNXZ:=<>";

        // ---- Cores das celulas -----------------------------------------
        // "ultima" guarda a cor que ja esta valendo na linha (frente e
        // fundo juntos), para nao repetir a mesma sequencia a cada celula.
        private const long SEM_FUNDO = 0x1FFFFFF;

        private static int Escala(int rgb, int parte)
        {
            if (parte >= 255) { return rgb; }
            int r = ((rgb >> 16) & 255) * parte / 255;
            int g = ((rgb >> 8) & 255) * parte / 255;
            int b = (rgb & 255) * parte / 255;
            return (r << 16) | (g << 8) | b;
        }

        // fundo < 0: o fundo da janela.
        private static string Tinta(int frente, int fundo, bool blocos)
        {
            string f = ((frente >> 16) & 255).ToString() + ";" + ((frente >> 8) & 255).ToString() + ";" + (frente & 255).ToString();
            if (!blocos) { return ESC + "38;2;" + f + "m"; }
            if (fundo < 0) { return ESC + "38;2;" + f + ";49m"; }
            return ESC + "38;2;" + f + ";48;2;" + ((fundo >> 16) & 255).ToString() + ";" + ((fundo >> 8) & 255).ToString() + ";" + (fundo & 255).ToString() + "m";
        }

        private static void Pincel(StringBuilder sb, int frente, int fundo, bool blocos, ref long ultima)
        {
            long chave = ((long)frente << 25) + (fundo + 1);
            if (chave != ultima) { sb.Append(Tinta(frente, fundo, blocos)); ultima = chave; }
        }

        // Celula da arte com o cinza (ou a cor) rgb. Em blocos cada metade
        // da celula leva a parte dela.
        private static void Pintar(StringBuilder sb, Forma f, int k, int rgb, ref long ultima)
        {
            int fundo = f.Baixo[k] == 0 ? -1 : Escala(rgb, f.Baixo[k]);
            Pincel(sb, Escala(rgb, f.Cima[k]), fundo, f.Blocos, ref ultima);
            sb.Append(f.Ch[k]);
        }

        // Espaco sem cor de fundo (depois de um meio bloco o fundo pintado
        // ficaria valendo para o espaco).
        private static void Espaco(StringBuilder sb, bool blocos, ref long ultima)
        {
            if (blocos && ultima != -1 && (ultima & SEM_FUNDO) != 0)
            {
                sb.Append(ESC).Append("49m");
                ultima &= ~SEM_FUNDO;
            }
            sb.Append(' ');
        }

        // Desenho de cada celula da arte. No Windows Terminal, os pontos
        // braille como vieram. No console classico (conhost) as fontes
        // (Consolas, Lucida Console, a de pontos) nao tem braille nem
        // katakana, e o conhost nao busca o caractere em outra fonte: cada
        // celula vira meio bloco em cima e embaixo, com o cinza de cada
        // metade proporcional aos pontos dela (os blocos existem em todas as
        // fontes do console, ate na de pontos). O "wlfs" em pontos, pequeno
        // demais em blocos, vira texto no mesmo lugar.
        private sealed class Forma
        {
            public readonly bool Blocos;
            public readonly char[] Ch;       // '\0' = celula vazia
            public readonly int[] Cinza;     // cinza da arte (255 = brilho da lamina)
            public readonly byte[] Cima;     // quanto do cinza vai na letra
            public readonly byte[] Baixo;    // quanto vai no fundo; 0 = fundo da janela

            public Forma(byte[] dados, int cols, int linhas, int[] efeitos, bool blocos)
            {
                Blocos = blocos;
                int total = Math.Max(0, cols * linhas);
                Ch = new char[total];
                Cinza = new int[total];
                Cima = new byte[total];
                Baixo = new byte[total];
                if (dados == null || dados.Length < total * 2) { return; }
                for (int k = 0; k < total; k++)
                {
                    int n = dados[k * 2];
                    if (n == 0) { continue; }
                    Cinza[k] = dados[k * 2 + 1];
                    if (!blocos) { Ch[k] = (char)(0x2800 + n); Cima[k] = 255; continue; }
                    // pontos 1, 2, 4 e 5 ficam em cima; 3, 6, 7 e 8 embaixo
                    int cima = Contar(n & 0x1B), baixo = Contar(n & 0xE4);
                    if (cima > 0 && cima == baixo) { Ch[k] = '\u2588'; Cima[k] = Nivel(cima); }
                    else if (cima > 0) { Ch[k] = '\u2580'; Cima[k] = Nivel(cima); Baixo[k] = Nivel(baixo); }
                    else { Ch[k] = '\u2584'; Cima[k] = Nivel(baixo); }
                }
                if (blocos && efeitos != null && efeitos.Length >= 8) { Nome(cols, linhas, efeitos[4], efeitos[5], efeitos[6], efeitos[7]); }
            }

            public bool Tem(int k) { return Ch[k] != '\0'; }

            private static int Contar(int v)
            {
                int c = 0;
                while (v != 0) { c += v & 1; v >>= 1; }
                return c;
            }

            // 1 ponto aceso de 4 parece mais claro do que 1/4 do brilho
            private static byte Nivel(int pontos)
            {
                return pontos <= 0 ? (byte)0 : (byte)Math.Round(255 * Math.Sqrt(pontos / 4.0));
            }

            private void Nome(int cols, int linhas, int m0, int n0, int m1, int n1)
            {
                if (m0 < 0 || n0 < 0 || m1 >= cols || n1 >= linhas || m1 - m0 < 3 || n1 < n0) { return; }
                int cinza = 0;
                for (int j = n0; j <= n1; j++)
                {
                    for (int i = m0; i <= m1; i++)
                    {
                        int k = j * cols + i;
                        if (Ch[k] != '\0') { cinza = Math.Max(cinza, Cinza[k]); }
                        Ch[k] = '\0';
                        Cinza[k] = 0;
                        Cima[k] = 0;
                        Baixo[k] = 0;
                    }
                }
                if (cinza == 0) { return; }
                const string nome = "wlfs";
                int inicio = m0 + (m1 - m0 + 1 - nome.Length) / 2;
                for (int c = 0; c < nome.Length; c++)
                {
                    int k = n1 * cols + inicio + c;
                    Ch[k] = nome[c];
                    Cinza[k] = cinza;
                    Cima[k] = 255;
                }
            }
        }

        private sealed class Motor
        {
            public readonly bool Valido;
            public readonly int Cols;
            public readonly int Linhas;
            public double T;
            private readonly Forma f;
            private readonly bool blocos;
            private readonly bool[] ok;
            private readonly int[] livres;
            private readonly int[] anim;       // celulas da arte que se mexem
            private readonly byte[] tipo;      // 0 lamina, 1 estrela, 2 wlfs
            private readonly long[] noAr;      // o que esta na tela agora
            private readonly System.Collections.Generic.List<int> colunas = new System.Collections.Generic.List<int>();
            private readonly char[] glifo;
            private readonly int[] nivel;
            private readonly int[] gx;
            private readonly int[] gl;
            private readonly double[] gy;
            private readonly double[] gv;
            private readonly bool[] viva;
            private readonly Random rnd;
            private readonly int[] corDoNivel = new int[NIVEIS + 2];
            private readonly int ex, ey, l0, l1, m0, n0, m1, n1;

            public Motor(byte[] dados, byte[] livre, int cols, int linhas, int[] efeitos, int semente, bool emBlocos)
            {
                Cols = cols;
                Linhas = linhas;
                blocos = emBlocos;
                if (dados == null || livre == null || cols <= 0 || linhas <= 0) { return; }
                if (dados.Length < cols * linhas * 2 || livre.Length < (cols * linhas + 7) / 8) { return; }
                f = new Forma(dados, cols, linhas, efeitos, emBlocos);
                rnd = new Random(semente);
                int total = cols * linhas;
                ok = new bool[total];
                System.Collections.Generic.List<int> lv = new System.Collections.Generic.List<int>();
                for (int k = 0; k < total; k++)
                {
                    ok[k] = ((livre[k >> 3] >> (k & 7)) & 1) != 0 && dados[k * 2] == 0 && !f.Tem(k);
                    if (ok[k]) { lv.Add(k); }
                }
                livres = lv.ToArray();
                for (int i = 0; i < cols; i++)
                {
                    int c = 0;
                    for (int j = 0; j < linhas; j++) { if (ok[j * cols + i]) { c++; } }
                    if (c >= 4) { colunas.Add(i); }
                }
                if (colunas.Count == 0) { return; }
                ex = -100; ey = -100; l0 = 1; l1 = 0; m0 = 1; m1 = 0; n0 = 1; n1 = 0;
                if (efeitos != null && efeitos.Length >= 8)
                {
                    ex = efeitos[0]; ey = efeitos[1]; l0 = efeitos[2]; l1 = efeitos[3];
                    m0 = efeitos[4]; n0 = efeitos[5]; m1 = efeitos[6]; n1 = efeitos[7];
                }
                System.Collections.Generic.List<int> an = new System.Collections.Generic.List<int>();
                System.Collections.Generic.List<byte> ti = new System.Collections.Generic.List<byte>();
                for (int k = 0; k < total; k++)
                {
                    if (!f.Tem(k)) { continue; }
                    int j = k / cols, i = k % cols;
                    if (i >= m0 && i <= m1 && j >= n0 && j <= n1) { an.Add(k); ti.Add(2); }
                    else if (f.Cinza[k] == 255) { an.Add(k); ti.Add(1); }
                    else if (j >= l0 && j <= l1) { an.Add(k); ti.Add(0); }
                }
                anim = an.ToArray();
                tipo = ti.ToArray();
                noAr = new long[total];
                glifo = new char[total];
                for (int k = 0; k < total; k++) { glifo[k] = Letra(); }
                nivel = new int[total];
                int qtd = Math.Max(8, cols / 5);
                gx = new int[qtd]; gl = new int[qtd]; gy = new double[qtd]; gv = new double[qtd]; viva = new bool[qtd];
                for (int g = 0; g < qtd; g++) { Nova(g, true); }
                for (int n = 1; n <= NIVEIS; n++) { corDoNivel[n] = ((227 * n / NIVEIS) << 16) | (27 * n / NIVEIS); }
                corDoNivel[NIVEIS + 1] = (255 << 16) | (92 << 8) | 92;
                Valido = true;
            }

            private char Letra()
            {
                if (blocos) { return CHUVA_CLASSICA[rnd.Next(CHUVA_CLASSICA.Length)]; }
                int k = rnd.Next(66);
                return k < 56 ? (char)(0xFF66 + k) : (char)('0' + (k - 56));
            }

            private void Nova(int g, bool inicio)
            {
                int x = colunas[rnd.Next(colunas.Count)];
                for (int tentativa = 0; tentativa < 20; tentativa++)
                {
                    bool usada = false;
                    for (int o = 0; o < gx.Length; o++) { if (o != g && viva[o] && gx[o] == x) { usada = true; break; } }
                    if (!usada) { break; }
                    x = colunas[rnd.Next(colunas.Count)];
                }
                gx[g] = x;
                gv[g] = 14 + rnd.NextDouble() * 16;
                gl[g] = 6 + rnd.Next(10);
                gy[g] = inicio ? -rnd.NextDouble() * Linhas * 0.9 : -rnd.NextDouble() * 6;
                viva[g] = true;
            }

            // Brilho de cada celula livre agora (0 = apagada, NIVEIS+1 = cabeca).
            public void Calcular(double forca)
            {
                foreach (int k in livres) { nivel[k] = 0; }
                for (int g = 0; g < gx.Length; g++)
                {
                    if (!viva[g]) { continue; }
                    int cabeca = (int)Math.Floor(gy[g]);
                    for (int k = 0; k < gl[g]; k++)
                    {
                        int j = cabeca - k;
                        if (j < 0 || j >= Linhas) { continue; }
                        int p = j * Cols + gx[g];
                        if (!ok[p]) { continue; }
                        int n;
                        if (k == 0 && forca >= 0.999) { n = NIVEIS + 1; }
                        else
                        {
                            double b = (k == 0 ? 1.0 : 0.92 * Math.Pow(1.0 - (double)k / gl[g], 0.85)) * forca;
                            n = (int)Math.Round(b * NIVEIS);
                        }
                        if (n > nivel[p]) { nivel[p] = n; }
                    }
                }
            }

            public void Avancar(double dt, bool renascer)
            {
                T += dt;
                for (int g = 0; g < gx.Length; g++)
                {
                    if (!viva[g]) { continue; }
                    gy[g] += gv[g] * dt;
                    if (gy[g] - gl[g] > Linhas)
                    {
                        if (renascer) { Nova(g, false); } else { viva[g] = false; }
                    }
                }
                int trocas = Cols * Linhas / 40;
                for (int k = 0; k < trocas; k++) { glifo[rnd.Next(glifo.Length)] = Letra(); }
            }

            private long ChaveDaChuva(int k)
            {
                int n = nivel[k];
                return n >= 2 ? ((long)n << 16) | glifo[k] : 0;
            }

            // Cor de uma celula animada da arte (r, g, b juntos num int).
            private int CorAnimada(int a, bool animar)
            {
                int k = anim[a];
                int baseCinza = f.Cinza[k];
                if (!animar) { return (baseCinza << 16) | (baseCinza << 8) | baseCinza; }
                int i = k % Cols, j = k / Cols;
                double r = baseCinza, g = baseCinza, b = baseCinza;
                if (tipo[a] == 1)
                {
                    // a estrela respira em ondas que saem do centro
                    double dist = Math.Sqrt((i - ex) * (i - ex) + 4.0 * (j - ey) * (j - ey));
                    double onda = 0.5 + 0.5 * Math.Cos(2 * Math.PI * (T / 2.4 - dist / 9.0));
                    double v = 150 + 105 * onda;
                    double luz = Passagem(T, 2.2, 6.0, 1.1, -8, Cols + 8, i, 4.0);
                    v = v + (255 - v) * luz;
                    r = g = b = v;
                }
                else if (tipo[a] == 0)
                {
                    // um brilho corre pela lamina, da ponta ao cabo
                    double luz = Passagem(T, 2.2, 6.0, 1.1, -8, Cols + 8, i, 5.0);
                    r = g = b = baseCinza + (255 - baseCinza) * luz;
                }
                else
                {
                    // um reflexo vermelho passa pelo "wlfs"
                    double luz = Passagem(T, 5.2, 6.0, 0.9, m0 - 3, m1 + 3, i, 1.6);
                    r = baseCinza + (232 - baseCinza) * luz;
                    g = baseCinza + (10 - baseCinza) * luz;
                    b = baseCinza + (30 - baseCinza) * luz;
                }
                int ri = Math.Min(255, Math.Max(0, (int)Math.Round(r / 4.0) * 4));
                int gi = Math.Min(255, Math.Max(0, (int)Math.Round(g / 4.0) * 4));
                int bi = Math.Min(255, Math.Max(0, (int)Math.Round(b / 4.0) * 4));
                return (ri << 16) | (gi << 8) | bi;
            }

            // 0..1: quanto uma faixa de luz que anda de x0 a x1 (comeca em
            // inicio, repete a cada periodo, leva duracao segundos) ilumina
            // a coluna i.
            private static double Passagem(double t, double inicio, double periodo, double duracao, double x0, double x1, int i, double largura)
            {
                if (t < inicio) { return 0; }
                double fase = (t - inicio) % periodo;
                if (fase > duracao) { return 0; }
                double x = x0 + (x1 - x0) * (fase / duracao);
                double d = (i - x) / largura;
                return Math.Exp(-d * d);
            }

            // Abertura: quadros inteiros (a arte toda, sempre a partir da
            // linha logo abaixo dela). continua = a chuva segue depois; senao
            // ela se apaga e o ultimo quadro e a arte limpa.
            public System.Collections.Generic.IEnumerable<string> Abertura(int ms, bool continua, int qps)
            {
                double fim = Math.Max(1.0, ms / 1000.0);
                double dt = 1.0 / qps;
                for (double t = 0; t < fim; t += dt)
                {
                    double forca = continua || t < fim - 0.45 ? 1.0 : Math.Max(0.0, (fim - t) / 0.45);
                    Calcular(forca);
                    yield return Quadro(t);
                    Avancar(dt, continua || t < fim - 1.1);
                }
                if (continua) { Calcular(1.0); } else { foreach (int k in livres) { nivel[k] = 0; } }
                yield return Quadro(99);
            }

            private string Quadro(double t)
            {
                StringBuilder sb = new StringBuilder(Cols * Linhas * (blocos ? 12 : 4));
                sb.Append('\r').Append(ESC).Append("?25l").Append(ESC).Append(Linhas.ToString()).Append('A');
                for (int j = 0; j < Linhas; j++)
                {
                    double aparece = Math.Min(1.0, Math.Max(0.0, (t - (0.20 + 0.85 * j / Linhas)) / 0.25));
                    int ultima = -1;
                    for (int i = 0; i < Cols; i++)
                    {
                        int p = j * Cols + i;
                        if (f.Tem(p) || ChaveDaChuva(p) != 0) { ultima = i; }
                    }
                    sb.Append("  ");
                    long cor = -1;
                    for (int i = 0; i <= ultima; i++)
                    {
                        int p = j * Cols + i;
                        if (f.Tem(p))
                        {
                            if (aparece <= 0) { Espaco(sb, blocos, ref cor); continue; }
                            int cinza = f.Cinza[p];
                            if (cinza == 255 && t < 1.45) { cinza = 150; }
                            int v = (int)(cinza * aparece);
                            int rgb = (v << 16) | (v << 8) | v;
                            Pintar(sb, f, p, rgb, ref cor);
                            noAr[p] = rgb;
                            continue;
                        }
                        long chave = ChaveDaChuva(p);
                        noAr[p] = chave;
                        if (chave == 0) { Espaco(sb, blocos, ref cor); continue; }
                        Pincel(sb, corDoNivel[nivel[p]], -1, blocos, ref cor);
                        sb.Append(glifo[p]);
                    }
                    for (int i = ultima + 1; i < Cols; i++) { int p = j * Cols + i; if (!f.Tem(p)) { noAr[p] = 0; } }
                    sb.Append(ESC).Append("0m").Append(ESC).Append("K\r\n");
                }
                return sb.ToString();
            }

            // So as celulas que mudaram, em posicao fixa (a arte comeca na
            // linha topo da tela, coluna 3). O cursor volta para onde estava.
            public string Diferenca(int topo, bool animar)
            {
                StringBuilder sb = null;
                long cor = -1;
                for (int a = 0; a < livres.Length; a++)
                {
                    int k = livres[a];
                    long chave = ChaveDaChuva(k);
                    if (chave == noAr[k]) { continue; }
                    if (sb == null) { sb = Comecar(); }
                    Posicao(sb, topo, k);
                    if (chave == 0) { Espaco(sb, blocos, ref cor); }
                    else
                    {
                        Pincel(sb, corDoNivel[nivel[k]], -1, blocos, ref cor);
                        sb.Append(glifo[k]);
                    }
                    noAr[k] = chave;
                }
                for (int a = 0; a < anim.Length; a++)
                {
                    int k = anim[a];
                    int rgb = CorAnimada(a, animar);
                    if (rgb == noAr[k]) { continue; }
                    if (sb == null) { sb = Comecar(); }
                    Posicao(sb, topo, k);
                    Pintar(sb, f, k, rgb, ref cor);
                    noAr[k] = rgb;
                }
                if (sb == null) { return ""; }
                sb.Append(VOLTAR);
                return sb.ToString();
            }

            private static StringBuilder Comecar()
            {
                StringBuilder sb = new StringBuilder(4096);
                sb.Append(ESC).Append("?25l").Append(SALVAR).Append(ESC).Append("0m");
                return sb;
            }

            private void Posicao(StringBuilder sb, int topo, int k)
            {
                sb.Append(ESC).Append(topo + k / Cols).Append(';').Append(k % Cols + 3).Append('H');
            }
        }

        private static string Repetir(string s, int vezes)
        {
            StringBuilder sb = new StringBuilder(s.Length * Math.Max(0, vezes));
            for (int i = 0; i < vezes; i++) { sb.Append(s); }
            return sb.ToString();
        }

        // Abertura com chuva. continua = a arte fica parada no alto e a
        // chuva segue (ChuvaContinua); senao a chuva se apaga no fim.
        // Falso: nao deu para animar (quem chama desenha a arte parada).
        public static bool Abertura(byte[] dados, byte[] livre, int[] efeitos, int cols, int linhas, int ms, bool continua)
        {
            if (!ligada) { return false; }
            bool emBlocos = !terminalNovo;
            // o console classico desenha bem mais devagar: menos quadros
            quadrosPorSegundo = emBlocos ? 20 : 30;
            Motor m = new Motor(dados, livre, cols, linhas, efeitos, Environment.TickCount, emBlocos);
            if (!m.Valido) { return false; }
            lock (trava) { EscreverCru(Repetir("\r\n", linhas)); }
            bool gravando = gravacao != null;
            System.Diagnostics.Stopwatch relogio = System.Diagnostics.Stopwatch.StartNew();
            int n = 0;
            foreach (string q in m.Abertura(ms, continua, quadrosPorSegundo))
            {
                lock (trava) { EscreverCru(q); }
                n++;
                if (gravando) { continue; }
                int espera = (int)(n * 1000L / quadrosPorSegundo - relogio.ElapsedMilliseconds);
                if (espera > 0) { Thread.Sleep(espera); }
            }
            if (continua) { lock (trava) { motor = m; } }
            return true;
        }

        // A arte fica nas linhas topoDaArte em diante; as etapas e o rodape
        // rolam so da linha inicio ate a ultima da janela (margens do
        // terminal). Um fio troca a chuva e os brilhos 30 vezes por segundo.
        public static void ChuvaContinua(int topoDaArte, int inicio, int altura)
        {
            lock (trava)
            {
                if (!ligada || motor == null || inicio < 2 || inicio >= altura) { motor = null; return; }
                topoChuva = topoDaArte;
                EscreverCru(SALVAR + ESC + inicio.ToString() + ";" + altura.ToString() + "r" + VOLTAR);
                margens = true;
                geracaoChuva++;
                int minha = geracaoChuva;
                fioChuva = new Thread(delegate () { Chover(minha); });
                fioChuva.IsBackground = true;
                fioChuva.Name = "WLFS.Chuva";
                fioChuva.Start();
            }
        }

        private static void Chover(int minha)
        {
            double dt = 1.0 / quadrosPorSegundo;
            System.Diagnostics.Stopwatch relogio = System.Diagnostics.Stopwatch.StartNew();
            int largura0 = -1, altura0 = -1;
            if (larguraFixa == 0) { try { largura0 = Console.WindowWidth; altura0 = Console.WindowHeight; } catch (Exception) { largura0 = -1; } }   // sem janela de console: nao acompanha o tamanho
            int n = 0;
            while (true)
            {
                // gravando (fotos do CI): 15 s de chuva bastam, senao o
                // arquivo fica enorme; ela se apaga e a arte fica no lugar
                if (gravacao != null && n >= 15 * quadrosPorSegundo) { Apagar(false); return; }
                lock (trava)
                {
                    if (minha != geracaoChuva || !ligada || motor == null) { return; }
                    try
                    {
                        motor.Calcular(1.0);
                        string d = motor.Diferenca(topoChuva, true);
                        if (d.Length > 0) { EscreverCru(d); }
                        motor.Avancar(dt, true);
                    }
                    catch { motor = null; return; }
                }
                n++;
                if (largura0 > 0 && n % 15 == 0)
                {
                    bool mudou = false;
                    try { mudou = Console.WindowWidth != largura0 || Console.WindowHeight != altura0; } catch (Exception) { largura0 = -1; }   // a janela sumiu: para de conferir
                    if (mudou)
                    {
                        // janela mudou de tamanho: a arte parada sairia do
                        // lugar; a chuva para e o texto volta a rolar inteiro
                        lock (trava)
                        {
                            if (minha == geracaoChuva) { SoltarMargens(); motor = null; }
                        }
                        return;
                    }
                }
                int espera = (int)(n * 1000L / quadrosPorSegundo - relogio.ElapsedMilliseconds);
                if (espera > 0) { Thread.Sleep(espera); }
                else if (espera < -500) { relogio.Reset(); relogio.Start(); n = 0; }
            }
        }

        private static void SoltarMargens()
        {
            if (margens) { EscreverCru(SALVAR + ESC + "r" + VOLTAR); }
            margens = false;
        }

        // Para a chuva: ela se apaga aos poucos, a arte volta ao normal e o
        // texto volta a rolar pela janela inteira.
        public static void PararChuva()
        {
            Thread f;
            lock (trava)
            {
                geracaoChuva++;
                f = fioChuva;
                fioChuva = null;
            }
            if (f != null && f != Thread.CurrentThread) { f.Join(1000); }
            Apagar(true);
        }

        // A chuva some em 12 quadros e os brilhos voltam ao normal. soltar =
        // o texto volta a rolar pela janela inteira.
        private static void Apagar(bool soltar)
        {
            for (int passo = 1; passo <= 12; passo++)
            {
                lock (trava)
                {
                    if (!ligada || motor == null) { break; }
                    try
                    {
                        motor.Calcular(passo < 12 ? 1.0 - passo / 12.0 : 0.0);
                        string d = motor.Diferenca(topoChuva, passo < 12);
                        if (d.Length > 0) { EscreverCru(d); }
                        motor.Avancar(1.0 / quadrosPorSegundo, false);
                    }
                    catch { break; }
                }
                if (gravacao == null) { Thread.Sleep(1000 / quadrosPorSegundo); }
            }
            lock (trava)
            {
                motor = null;
                if (ligada && soltar) { SoltarMargens(); }
            }
        }

        // Para os testes: os quadros da abertura (que termina limpa).
        public static System.Collections.Generic.IEnumerable<string> QuadrosDaChuva(byte[] dados, byte[] livre, int[] efeitos, int cols, int linhas, int ms, int semente)
        {
            return QuadrosDaChuva(dados, livre, efeitos, cols, linhas, ms, semente, false);
        }

        public static System.Collections.Generic.IEnumerable<string> QuadrosDaChuva(byte[] dados, byte[] livre, int[] efeitos, int cols, int linhas, int ms, int semente, bool emBlocos)
        {
            Motor m = new Motor(dados, livre, cols, linhas, efeitos, semente, emBlocos);
            if (!m.Valido) { return new string[0]; }
            return m.Abertura(ms, false, 30);
        }

        // Para os testes: depois de uma abertura curta, os quadros da chuva
        // continua (so diferencas, em posicao fixa a partir da linha topo).
        public static string[] QuadrosDaChuvaContinua(byte[] dados, byte[] livre, int[] efeitos, int cols, int linhas, int semente, int quantos, int topo)
        {
            Motor m = new Motor(dados, livre, cols, linhas, efeitos, semente, false);
            if (!m.Valido) { return new string[0]; }
            foreach (string q in m.Abertura(1000, true, 30)) { }
            string[] saidaQ = new string[quantos];
            for (int i = 0; i < quantos; i++)
            {
                m.Calcular(1.0);
                saidaQ[i] = m.Diferenca(topo, true);
                m.Avancar(1.0 / 30, true);
            }
            return saidaQ;
        }
    }
}
'@

# ---- Partes puras (testaveis sem console) ----

# Texto com \u (acentos, kanji): o codigo fica so em ASCII.
function Get-WLTelaTexto { param([string]$Texto) return [regex]::Unescape($Texto) }

# A tela animada so liga quando da para ver e desfazer: janela de verdade,
# modo que a pessoa abriu pelo .bat, Windows 10 1703 ou mais novo (cores
# de 24 bits) e pelo menos 80 colunas. WL_TELA=0 desliga.
function Test-WLTelaPossivel {
    param([string]$Modo, [bool]$Interativo, [bool]$NaoInterativo, [bool]$Redirecionada, [int]$Largura, [int]$Build, [string]$Variavel)
    if ($Modo -notin @('Instalar', 'Desinstalar', 'Limpar', 'Verificar', 'RelatorioAppLocker')) { return $false }
    if (-not $Interativo -or $NaoInterativo -or $Redirecionada) { return $false }
    if ($Variavel -eq '0') { return $false }
    if ($Largura -lt 80) { return $false }
    if ($Build -lt 15063) { return $false }
    return $true
}

# -NonInteractive (ou abreviado, como -noni) na linha de comando do PowerShell.
# Windows Terminal (desenha os pontos da arte e o kanji)? O WT_SESSION so
# existe quando o Terminal abre o PowerShell; quando o Windows abre o .bat
# como administrador e entrega a janela ao Terminal (Terminal padrao do
# Windows 11), so a classe da janela do console mostra isso.
function Test-WLTelaTerminalNovo {
    param([bool]$Gravando, [string]$Sessao, [string]$Perfil, [string]$Classe)
    return ($Gravando -or [bool]$Sessao -or [bool]$Perfil -or $Classe -eq 'PseudoConsoleWindow')
}

function Test-WLLinhaNaoInterativa {
    param([string[]]$Argumentos)
    foreach ($a in @($Argumentos)) {
        if ([string]$a -match '^[-/]noni') { return $true }
    }
    return $false
}

function Get-WLTelaRotulo {
    param([string]$Modo, [bool]$Simular)
    if ($Modo -eq 'Instalar' -and $Simular) { return 'SIMULACAO DA INSTALACAO' }
    switch ($Modo) {
        'Instalar'           { return 'INSTALACAO' }
        'Desinstalar'        { return 'DESINSTALACAO' }
        'Limpar'             { return 'LIMPEZA' }
        'Verificar'          { return 'VERIFICACAO' }
        'RelatorioAppLocker' { return 'RELATORIO DO APPLOCKER' }
    }
    return ([string]$Modo).ToUpperInvariant()
}

# Titulo que aparece na tela (minusculo e com acento).
function Get-WLTelaTitulo {
    param([string]$Modo, [bool]$Simular)
    if ($Modo -eq 'Instalar' -and $Simular) { return (Get-WLTelaTexto 'simula\u00e7\u00e3o da instala\u00e7\u00e3o') }
    $t = switch ($Modo) {
        'Instalar'           { 'instala\u00e7\u00e3o' }
        'Desinstalar'        { 'desinstala\u00e7\u00e3o' }
        'Limpar'             { 'limpeza' }
        'Verificar'          { 'verifica\u00e7\u00e3o' }
        'RelatorioAppLocker' { 'relat\u00f3rio do AppLocker' }
        default              { ([string]$Modo).ToLowerInvariant() }
    }
    return (Get-WLTelaTexto $t)
}

# Cor de texto (24 bits) a partir de 'r;g;b'.
function Get-WLTelaTinta { param([string]$Rgb) return "$($Script:WL_E)[38;2;${Rgb}m" }

# Colunas que um texto ocupa (kanji ocupa duas).
function Get-WLTelaColunasDoTexto {
    param([string]$Texto)
    $n = 0
    foreach ($c in ([string]$Texto).ToCharArray()) {
        $u = [int]$c
        if (($u -ge 0x2E80 -and $u -le 0xA4CF) -or ($u -ge 0xFF00 -and $u -le 0xFF60)) { $n += 2 } else { $n++ }
    }
    return $n
}

function Format-WLTelaCorte {
    param([string]$Texto, [int]$Max)
    if ($null -eq $Texto) { return '' }
    if ($Max -le 0) { return '' }
    if ($Texto.Length -le $Max) { return $Texto }
    if ($Max -le 3) { return $Texto.Substring(0, $Max) }
    return $Texto.Substring(0, $Max - 3) + '...'
}

# Quebra o texto em linhas de ate Largura caracteres, por palavra.
function Split-WLTelaLinhas {
    param([string]$Texto, [int]$Largura)
    $Largura = [Math]::Max(10, $Largura)
    $linhas = New-Object System.Collections.Generic.List[string]
    $atual = ''
    foreach ($palavra in ([string]$Texto -split '\s+' | Where-Object { $_ })) {
        while ($palavra.Length -gt $Largura) {
            if ($atual) { $linhas.Add($atual); $atual = '' }
            $linhas.Add($palavra.Substring(0, $Largura))
            $palavra = $palavra.Substring($Largura)
        }
        if (-not $palavra) { continue }
        if (-not $atual) { $atual = $palavra }
        elseif ($atual.Length + 1 + $palavra.Length -le $Largura) { $atual = "$atual $palavra" }
        else { $linhas.Add($atual); $atual = $palavra }
    }
    if ($atual) { $linhas.Add($atual) }
    if ($linhas.Count -eq 0) { $linhas.Add('') }
    return ,$linhas.ToArray()
}

# Sem caracteres de controle (um ESC vindo de uma mensagem mexeria na tela).
function ConvertTo-WLTelaTexto {
    param([string]$Texto)
    if ($null -eq $Texto) { return '' }
    return ($Texto -replace '[\x00-\x1F\x7F]', ' ')
}

function Format-WLTelaDuracao {
    param([long]$Ms)
    if ($Ms -lt 1000) { return ('{0} ms' -f $Ms) }
    if ($Ms -lt 60000) { return ('{0:0.0} s' -f ($Ms / 1000.0)) }
    return ('{0}:{1:00} min' -f [Math]::Floor($Ms / 60000), [Math]::Floor(($Ms % 60000) / 1000))
}

# Acentos dos nomes das etapas, so na tela (o log segue igual).
$Script:WL_TelaAcentos = @{
    'versao' = 'vers\u00e3o'; 'politicas' = 'pol\u00edticas'; 'restauracao' = 'restaura\u00e7\u00e3o'
    'convivencia' = 'conviv\u00eancia'; 'gestao' = 'gest\u00e3o'; 'nao' = 'n\u00e3o'; 'serao' = 'ser\u00e3o'
    'execucao' = 'execu\u00e7\u00e3o'; 'espaco' = 'espa\u00e7o'; 'inicializacao' = 'inicializa\u00e7\u00e3o'
    'rapida' = 'r\u00e1pida'; 'proximo' = 'pr\u00f3ximo'; 'reinicio' = 'rein\u00edcio'; 'manutencao' = 'manuten\u00e7\u00e3o'
    'memoria' = 'mem\u00f3ria'; 'padrao' = 'padr\u00e3o'; 'conferencia' = 'confer\u00eancia'
    'verificacao' = 'verifica\u00e7\u00e3o'; 'seguranca' = 'seguran\u00e7a'; 'as' = '\u00e0s'
}

# Nome da etapa na tela: primeira letra minuscula (menos sigla, como DNS
# e AppLocker) e com acento.
function ConvertTo-WLTelaNome {
    param([string]$Nome)
    $n = ConvertTo-WLTelaTexto $Nome
    $partes = $n -split ' '
    for ($i = 0; $i -lt $partes.Count; $i++) {
        $p = $partes[$i]
        $chave = $p.ToLowerInvariant()
        # "as" so e crase depois de verbo de voltar e tirar
        if ($chave -eq 'as' -and -not ($i -gt 0 -and $partes[$i - 1] -match '^(Voltar|Tirar)$')) { continue }
        if ($Script:WL_TelaAcentos.ContainsKey($chave)) {
            $novo = Get-WLTelaTexto $Script:WL_TelaAcentos[$chave]
            if ($p.Length -gt 0 -and [char]::IsUpper($p[0])) { $novo = $novo.Substring(0, 1).ToUpperInvariant() + $novo.Substring(1) }
            $partes[$i] = $novo
        }
    }
    $n = $partes -join ' '
    $primeira = ($n -split ' ')[0]
    # so a primeira letra maiuscula: vira minuscula (sigla e nome como AppLocker ficam)
    if ($n.Length -ge 2 -and [char]::IsUpper($n[0]) -and $primeira.Substring(1) -cmatch '^[^A-Z]*$') { $n = $n.Substring(0, 1).ToLowerInvariant() + $n.Substring(1) }
    return $n
}

# Linha de uma etapa terminada. Largura e a largura do texto da tela (sem
# passar da arte). Devolve Texto (com cores) e Visivel (sem).
#   "    07   nome da etapa                                1,2 s"
function Format-WLTelaEtapa {
    param([int]$Numero, [string]$Nome, [string]$Status, [long]$Ms, [int]$Largura)
    $fim = $Largura - 4
    $num = '{0:00}' -f $Numero
    $dur = Format-WLTelaDuracao $Ms
    $nome = Format-WLTelaCorte (ConvertTo-WLTelaNome $Nome) ([Math]::Max(4, $fim - 9 - $dur.Length - 2))
    $vazio = [Math]::Max(1, $fim - 9 - $nome.Length - $dur.Length)
    $visivel = '    {0}   {1}{2}{3}' -f $num, $nome, (' ' * $vazio), $dur
    $c = $Script:WL_TelaCor
    $corNum = if ($Status -eq 'erro') { $c.Vermelho } else { $c.Escuro }
    $corNome = if ($Status -eq 'erro') { $c.Brilho } else { $c.Cinza }
    $texto = '    {0}{1}   {2}{3}{4}{5}{6}' -f (Get-WLTelaTinta $corNum), $num, (Get-WLTelaTinta $corNome), $nome, (' ' * $vazio), (Get-WLTelaTinta $c.Escuro), $dur
    return [pscustomobject]@{ Texto = $texto; Visivel = $visivel }
}

# Aviso ou erro de uma etapa, logo abaixo dela, quebrado na largura:
#   "         aviso  texto do aviso"
function Format-WLTelaMensagem {
    param([string]$Nivel, [string]$Mensagem, [int]$Largura)
    $fim = $Largura - 4
    $rotulo = switch ($Nivel) { 'ERRO' { 'erro' } 'AVISO' { 'aviso' } 'SIMULAR' { 'simula' } default { 'info' } }
    $corRotulo = if ($Nivel -in @('ERRO', 'AVISO')) { $Script:WL_TelaCor.Vermelho } else { $Script:WL_TelaCor.Escuro }
    $corTexto = if ($Nivel -eq 'ERRO') { $Script:WL_TelaCor.Branco } else { $Script:WL_TelaCor.Cinza }
    $recuo = 9
    $corpo = Split-WLTelaLinhas (ConvertTo-WLTelaTexto $Mensagem) ($fim - $recuo - 8)
    $saida = New-Object System.Collections.Generic.List[string]
    for ($i = 0; $i -lt $corpo.Count; $i++) {
        $marca = if ($i -eq 0) { (Get-WLTelaTinta $corRotulo) + $rotulo.PadRight(8) } else { ' ' * 8 }
        $saida.Add((' ' * $recuo) + $marca + (Get-WLTelaTinta $corTexto) + $corpo[$i])
    }
    return ,$saida.ToArray()
}

# Como a tela se arruma na janela: a arte fica parada no alto, o cabecalho
# embaixo dela e as etapas rolam no espaco que sobra, com o rodape animado
# no fim. Fica a maior arte que cabe (2 colunas de margem de cada lado);
# para caber, primeiro some a linha vazia do topo e encolhe o rodape (7
# para 5 linhas), depois o cabecalho fica so com o nome e o modo e, por
# ultimo, so com o modo e o rodape com 3 linhas. Sempre sobram ao menos 2
# linhas para as etapas. Nenhuma cabe: $null.
function Select-WLTelaLayout {
    param([int]$Largura, [int]$Altura, [bool]$Simular = $false)
    $sim = if ($Simular) { 1 } else { 0 }
    $niveis = @(
        @{ Alto = 1; Cabecalho = 5 + $sim; Curto = $false; Etapas = 4; Rodape = 7 }
        @{ Alto = 0; Cabecalho = 5 + $sim; Curto = $false; Etapas = 3; Rodape = 5 }
        @{ Alto = 0; Cabecalho = 2 + $sim; Curto = $true; Etapas = 2; Rodape = 5 }
        @{ Alto = 0; Cabecalho = 1 + $sim; Curto = $true; Minimo = $true; Etapas = 2; Rodape = 3 }
    )
    foreach ($a in @($Script:WL_TelaArte | Sort-Object { $_.Colunas } -Descending)) {
        if ($a.Colunas + 4 -gt $Largura) { continue }
        foreach ($n in $niveis) {
            $topo = 1 + $n.Alto
            if ($topo - 1 + $a.Linhas + 1 + $n.Cabecalho + $n.Etapas + $n.Rodape -gt $Altura) { continue }
            return @{
                Arte = $a; Alto = $n.Alto; Cabecalho = $n.Cabecalho; Curto = $n.Curto; Minimo = [bool]$n.Minimo; Rodape = $n.Rodape
                TopoDaArte = $topo; InicioDasEtapas = $topo + $a.Linhas + 1 + $n.Cabecalho
            }
        }
    }
    return $null
}

# Largura do texto: a da arte (o texto termina onde ela termina) ou, sem
# arte, a da janela ate 104 colunas.
function Get-WLTelaLarguraDoTexto {
    param([int]$Largura, $Arte)
    if ($Arte) { return [Math]::Min($Largura, $Arte.Colunas + 4) }
    return [Math]::Min($Largura, 104)
}

# Cabecalho embaixo da arte:
#   "    windows lock for study 3.0.0                              (kanji)"
#   "    ---------------------------------------------------------------"
#   ""
#   "    instalacao                          host  .  windows  .  gestao"
#   ""
# Curto (janela baixa): so a primeira linha e a do modo. Minimo: so a do modo.
function Format-WLTelaCabecalho {
    param([string]$Titulo, [string]$Versao, [string]$Pc, [string]$Windows, [string]$Gestao, [int]$Largura, [bool]$Kanji, [bool]$Simular, [switch]$Curto, [switch]$Minimo)
    $c = $Script:WL_TelaCor
    $e = $Script:WL_E
    $fim = $Largura - 4
    $util = $fim - 4
    $nome = 'windows lock for study'
    $l1 = '    ' + (Get-WLTelaTinta $c.Cinza) + $nome + ' ' + (Get-WLTelaTinta $c.Escuro) + $Versao
    if ($Kanji) {
        $k = Get-WLTelaTexto '\u5b66\u7fd2\u5c02\u7528'
        $vazio = $util - $nome.Length - 1 - $Versao.Length - (Get-WLTelaColunasDoTexto $k)
        if ($vazio -ge 2) { $l1 += (' ' * $vazio) + $k }
    }
    $l2 = '    ' + (Get-WLTelaTinta $c.Linha) + (([string][char]0x2500) * $util)
    $ponto = '  ' + [char]0x00B7 + '  '
    $partes = @(@($Pc, $Windows, $Gestao) | Where-Object { $_ } | ForEach-Object { ConvertTo-WLTelaTexto $_ })
    $info = $partes -join $ponto
    $maxInfo = $util - $Titulo.Length - 4
    if ($info.Length -gt $maxInfo) { $info = Format-WLTelaCorte (@($partes | Select-Object -First 2) -join $ponto) $maxInfo }
    $l4 = '    ' + "$e[1m" + (Get-WLTelaTinta $c.Brilho) + $Titulo + "$e[22m"
    if ($info) { $l4 += (' ' * ($util - $Titulo.Length - $info.Length)) + (Get-WLTelaTinta $c.Escuro) + $info }
    $saida = New-Object System.Collections.Generic.List[string]
    if ($Minimo) { $saida.Add($l4) }
    elseif ($Curto) { $saida.Add($l1); $saida.Add($l4) }
    else { $saida.Add($l1); $saida.Add($l2); $saida.Add(''); $saida.Add($l4) }
    if ($Simular) { $saida.Add('    ' + (Get-WLTelaTinta $c.Vermelho) + (Get-WLTelaTexto 'simula\u00e7\u00e3o') + '  ' + (Get-WLTelaTinta $c.Cinza) + 'nada vai ser alterado neste notebook') }
    if (-not $Curto -and -not $Minimo) { $saida.Add('') }
    return ,$saida.ToArray()
}

# Linha fixa no fim do rodape:
#   "    (kanji)  nao feche a tampa ate terminar                 PROATI"
function Format-WLTelaRodape {
    param([int]$Largura, [bool]$Kanji)
    $c = $Script:WL_TelaCor
    $util = $Largura - 8
    $marca = if ($Kanji) { Get-WLTelaTexto '\u6ce8\u610f' } else { '//' }
    $texto = Get-WLTelaTexto 'n\u00e3o feche a tampa at\u00e9 terminar'
    $vazio = $util - 5 - $texto.Length - 6
    $l = '    ' + (Get-WLTelaTinta $c.Vermelho) + $marca + (' ' * (5 - (Get-WLTelaColunasDoTexto $marca))) + (Get-WLTelaTinta $c.Cinza) + $texto
    if ($vazio -ge 2) { $l += (' ' * $vazio) + (Get-WLTelaTinta $c.Escuro) + 'PROATI' }
    return $l
}

# Quantas etapas o modo vai rodar (conta as chamadas de Invoke-WLEtapa nas
# funcoes do modo). E uma estimativa: etapas condicionais podem ficar de
# fora, e a barra so chega a 100% no fim.
function Get-WLTelaTotalDeEtapas {
    param([string]$Modo)
    $funcoes = switch ($Modo) {
        'Instalar'    { @('Invoke-WLInstalar', 'Invoke-WLApplyAll') }
        'Desinstalar' { @('Invoke-WLDesinstalar') }
        'Limpar'      { return 1 }
        default       { return 0 }
    }
    $n = 0
    foreach ($f in $funcoes) {
        $cmd = Get-Command -Name $f -CommandType Function -ErrorAction SilentlyContinue
        if ($cmd) { $n += ([regex]::Matches($cmd.ScriptBlock.ToString(), "Invoke-WLEtapa\s+'")).Count }
    }
    return [Math]::Max(1, $n)
}

# ---- Parte com console ----

function Initialize-WLTelaTipo {
    if ('WLFS.Tela' -as [type]) { return }
    Add-Type -TypeDefinition $Script:WL_TelaCodigo -Language CSharp -ErrorAction Stop
}

function Write-WLTela { param([string]$Texto) [WLFS.Tela]::Escrever($Texto) }

function Start-WLTela {
    param([string]$Modo, $Windows, [switch]$Simular)
    if ($Script:WL_Tela) { return }
    try {
        $largura = 0
        $altura = 0
        $redirecionada = $true
        # WL_TELA_GRAVAR: grava a tela num arquivo (fotos da tela no CI).
        $gravar = [string]$env:WL_TELA_GRAVAR
        if ($gravar) {
            if ($Modo -notin @('Instalar', 'Desinstalar', 'Limpar', 'Verificar', 'RelatorioAppLocker')) { return }
            $largura = 154; $altura = 48
            if ([string]$env:WL_TELA_COLUNAS -match '^\d{2,3}$') { $largura = [int]$env:WL_TELA_COLUNAS }
            if ([string]$env:WL_TELA_LINHAS -match '^\d{2,3}$') { $altura = [int]$env:WL_TELA_LINHAS }
        } else {
            try { $largura = [Console]::WindowWidth; $altura = [Console]::WindowHeight; $redirecionada = [Console]::IsOutputRedirected } catch { Write-WLFalhaIgnorada $_ 'Start-WLTela' }  # sem janela: fica a tela simples
            $ok = Test-WLTelaPossivel -Modo $Modo -Interativo ([Environment]::UserInteractive) -NaoInterativo (Test-WLLinhaNaoInterativa ([Environment]::GetCommandLineArgs())) `
                -Redirecionada $redirecionada -Largura $largura -Build ([int]$Windows.Build) -Variavel ([string]$env:WL_TELA)
            if (-not $ok -or $altura -lt 16) {
                Write-WLLog ("Tela simples: janela {0}x{1}, saida redirecionada {2}, Windows {3}." -f $largura, $altura, $redirecionada, $Windows.Build) 'INFO' -SemTela
                return
            }
        }
        Initialize-WLTelaTipo
        if ($gravar) { $null = [WLFS.Tela]::Gravar($gravar, $largura) }
        elseif (-not [WLFS.Tela]::Ligar()) { return }
        # Pontos da arte e kanji so no Windows Terminal. No console classico
        # (Consolas, Lucida Console) a mesma arte sai em meios blocos, que
        # existem em todas as fontes dele.
        $classe = [WLFS.Tela]::ClasseDaJanela()
        $novo = Test-WLTelaTerminalNovo -Gravando ([bool]$gravar) -Sessao ([string]$env:WT_SESSION) -Perfil ([string]$env:WT_PROFILE_ID) -Classe $classe
        $layout = Select-WLTelaLayout $largura $altura ([bool]$Simular)
        $arte = if ($layout) { $layout.Arte } else { $null }
        $texto = Get-WLTelaLarguraDoTexto $largura $arte
        [WLFS.Tela]::Configurar($texto, $novo, (Format-WLTelaRodape $texto $novo))
        if ($layout) { [WLFS.Tela]::Rodape([int]$layout.Rodape) }
        # Para entender um notebook que mostrou a tela diferente do esperado.
        $porque = if (-not $layout) { 'janela pequena demais para a arte' } elseif ($novo) { "arte de $($layout.Arte.Colunas)x$($layout.Arte.Linhas) em pontos" } else { "arte de $($layout.Arte.Colunas)x$($layout.Arte.Linhas) em blocos (console classico)" }
        Write-WLLog ("Tela: janela {0}x{1}, Windows Terminal {2} (janela '{3}'), {4}." -f $largura, $altura, $(if ($novo) { 'sim' } else { 'nao' }), $classe, $porque) 'INFO' -SemTela
        $titulo = $null
        try { $titulo = $Host.UI.RawUI.WindowTitle } catch { Write-WLFalhaIgnorada $_ 'Start-WLTela' }  # titulo e enfeite
        $Script:WL_Tela = @{
            Modo = $Modo; Simular = [bool]$Simular; Rotulo = (Get-WLTelaRotulo $Modo ([bool]$Simular)); Titulo = (Get-WLTelaTitulo $Modo ([bool]$Simular))
            Largura = $largura; Altura = $altura; Texto = $texto; Arte = $arte; Layout = $layout; Novo = $novo
            Relogio = [Diagnostics.Stopwatch]::StartNew(); Fase = 'Abertura'; Feitas = 0
            Total = (Get-WLTelaTotalDeEtapas $Modo); Guardadas = (New-Object System.Collections.Generic.List[string])
            NaEtapa = $false; TituloAntes = $titulo
        }
        try { $Host.UI.RawUI.WindowTitle = 'WLFS' } catch { Write-WLFalhaIgnorada $_ 'Start-WLTela' }  # titulo e enfeite
        # A barra de progresso dos cmdlets (Remove-AppxPackage...) desenharia
        # por cima da tela; a nossa barra ja mostra o andamento.
        $Script:ProgressPreference = 'SilentlyContinue'
        Show-WLTelaAbertura $Windows
    } catch {
        $msg = $_.Exception.Message
        Disable-WLTela
        Write-WLLog "Tela animada indisponivel ($msg); seguindo na tela simples." 'INFO' -SemTela
    }
}

# Qualquer problema na tela: desliga e o resto segue na tela simples.
function Disable-WLTela {
    $t = $Script:WL_Tela
    $Script:WL_Tela = $null
    try { if ('WLFS.Tela' -as [type]) { [WLFS.Tela]::Desligar() } } catch { Write-WLFalhaIgnorada $_ 'Disable-WLTela' }  # desligar nunca derruba a execucao
    try { if ($t -and $null -ne $t.TituloAntes) { $Host.UI.RawUI.WindowTitle = $t.TituloAntes } } catch { Write-WLFalhaIgnorada $_ 'Disable-WLTela' }  # titulo e enfeite
}

# Abertura: a arte aparece de cima para baixo (com o "wlfs" em pontos logo
# acima da lamina) com uma chuva vermelha de katakana caindo por tras dela
# e, embaixo, nome, versao, titulo e dados do notebook. Depois a arte fica
# parada no alto e a chuva segue a instalacao inteira, com um brilho que
# corre pela lamina, a estrela pulsando e um reflexo vermelho no "wlfs";
# as etapas rolam embaixo do cabecalho.
# No console classico a chuva usa letras e numeros (as fontes dele nao tem
# katakana) e roda a 20 quadros por segundo. Janela pequena demais para a
# arte: so o "wlfs" em texto.
function Show-WLTelaAbertura {
    param($Windows)
    $e = $Script:WL_E
    $t = $Script:WL_Tela
    $gestao = if ($Script:WL_Gestao) { [string]$Script:WL_Gestao.Descricao } else { '' }
    if ($gestao -match '^nenhuma') { $gestao = Get-WLTelaTexto 'sem gest\u00e3o central' }
    $win = ('{0} {1}' -f $Windows.Nome, $Windows.Versao) -replace '\s+', ' '
    $layout = $t.Layout
    $topo = if (-not $layout -or $layout.Alto -gt 0) { "`r`n" } else { '' }
    Write-WLTela "$e[?25l$e[0m$e[2J$e[H$topo"
    $chuva = $false
    if ($t.Arte) {
        $bytes = [Convert]::FromBase64String(($t.Arte.Dados -replace '\s', ''))
        $efeitos = [int[]]@(([string]$t.Arte.Efeitos -split ',') | Where-Object { $_ -match '^\d+$' } | ForEach-Object { [int]$_ })
        if ($t.Arte.Livre) {
            $livre = [Convert]::FromBase64String(($t.Arte.Livre -replace '\s', ''))
            $chuva = [WLFS.Tela]::Abertura($bytes, $livre, $efeitos, [int]$t.Arte.Colunas, [int]$t.Arte.Linhas, 2000, [bool]$layout)
        }
        if (-not $chuva) {
            $linhas = [WLFS.Tela]::Arte($bytes, [int]$t.Arte.Colunas, [int]$t.Arte.Linhas, $efeitos, (-not $t.Novo))
            foreach ($l in $linhas) {
                Write-WLTela ('  ' + $l + "$e[0m`r`n")
                Start-Sleep -Milliseconds 12
            }
        }
    } else {
        Write-WLTela ('    ' + "$e[1m" + (Get-WLTelaTinta '176;176;176') + 'wlfs' + "$e[0m`r`n")
    }
    Write-WLTela "`r`n"
    $curto = [bool]($layout -and $layout.Curto)
    $minimo = [bool]($layout -and $layout.Minimo)
    foreach ($l in (Format-WLTelaCabecalho $t.Titulo $Script:WL_Versao $env:COMPUTERNAME $win $gestao $t.Texto $t.Novo $t.Simular -Curto:$curto -Minimo:$minimo)) {
        Write-WLTela ($l + "$e[0m`r`n")
    }
    if ($chuva -and $layout) {
        [WLFS.Tela]::ChuvaContinua([int]$layout.TopoDaArte, [int]$layout.InicioDasEtapas, [int]$t.Altura)
    }
}

# Comeco de uma etapa (chamado pelo Invoke-WLEtapa).
function Start-WLTelaEtapa {
    param([string]$Nome)
    $t = $Script:WL_Tela
    if (-not $t) { return }
    try {
        if ($t.Fase -eq 'Abertura') {
            [WLFS.Tela]::ComecarBarra([int]$t.Total)
            $t.Fase = 'Etapas'
        }
        $t.NaEtapa = $true
        if ($t.Feitas -ge $t.Total) { $t.Total = $t.Feitas + 1 }
        [WLFS.Tela]::Etapa((ConvertTo-WLTelaNome $Nome), [int]$t.Feitas, [int]$t.Total)
    } catch { Disable-WLTela }
}

# Fim de uma etapa: a linha dela e, embaixo, os avisos e erros que ela teve.
function Stop-WLTelaEtapa {
    param([string]$Nome, [string]$Status, [long]$Ms)
    $t = $Script:WL_Tela
    if (-not $t -or $t.Fase -ne 'Etapas') { return }
    try {
        $t.Feitas = [int]$t.Feitas + 1
        $l = Format-WLTelaEtapa $t.Feitas $Nome $Status $Ms $t.Texto
        [WLFS.Tela]::Linha($l.Texto)
        Push-WLTelaGuardadas
        $t.NaEtapa = $false
        if ($t.Feitas -ge $t.Total) { $t.Total = $t.Feitas + 1 }
        [WLFS.Tela]::Etapa('', [int]$t.Feitas, [int]$t.Total)
    } catch { Disable-WLTela }
}

function Push-WLTelaGuardadas {
    $t = $Script:WL_Tela
    if (-not $t) { return }
    foreach ($g in $t.Guardadas) { [WLFS.Tela]::Linha($g) }
    $t.Guardadas.Clear()
}

# Chamado pelo Write-WLLog. Verdadeiro = a tela cuidou da mensagem (nao
# precisa do Write-Host). Com a tela ligada, INFO e OK ficam so no arquivo
# (a linha de cada etapa ja diz o que foi feito); aviso, erro e simulacao
# aparecem embaixo da etapa.
function Add-WLTelaMensagem {
    param([string]$Nivel, [string]$Mensagem)
    $t = $Script:WL_Tela
    if (-not $t -or $t.Fase -eq 'Fim') { return $false }
    try {
        if ($Nivel -in @('INFO', 'OK')) { return $true }
        $linhas = Format-WLTelaMensagem $Nivel $Mensagem $t.Texto
        if ($t.NaEtapa) { foreach ($l in $linhas) { $t.Guardadas.Add($l) } }
        else { foreach ($l in $linhas) { [WLFS.Tela]::Linha($l) } }
        return $true
    } catch { Disable-WLTela; return $false }
}

# Fim das etapas: barra cheia e console livre para o painel e o resumo.
function Complete-WLTelaEtapas {
    $t = $Script:WL_Tela
    if (-not $t -or $t.Fase -eq 'Fim') { return }
    try {
        if ($t.Fase -eq 'Etapas') {
            Push-WLTelaGuardadas
            [WLFS.Tela]::PararBarra(($Script:WL_Erros -eq 0))
        }
        $t.Fase = 'Fim'
        # A chuva se apaga e as margens soltam antes do painel e do resumo:
        # texto escrito com a chuva ligada cairia no meio dos quadros dela.
        [WLFS.Tela]::PararChuva()
        [WLFS.Tela]::Escrever("$($Script:WL_E)[0m")
    } catch { Disable-WLTela }
}

# Fecho com o resultado (Instalar, Desinstalar, Limpar e simulacao). Todas
# as linhas com a mesma largura visivel:
#   "    -----------------------------------------------------------"
#   "    instalacao concluida com avisos                    1:14 min"
#   "    54 etapas  .  0 erros  .  1 aviso"
#   "    reinicie o notebook para tudo valer."
#   "    -----------------------------------------------------------"
function Format-WLTelaQuadro {
    param([string]$Rotulo, [int]$Etapas, [int]$Erros, [int]$Avisos, [long]$Ms, [string]$Proximo, [int]$Largura)
    $c = $Script:WL_TelaCor
    $e = $Script:WL_E
    $util = [Math]::Max(30, $Largura - 8)
    if ($Etapas -eq 0 -and $Erros -gt 0) { $estado = Get-WLTelaTexto 'n\u00e3o come\u00e7ou'; $cor = $c.Vermelho }
    elseif ($Erros -gt 0) { $estado = 'com erros'; $cor = $c.Vermelho }
    elseif ($Avisos -gt 0) { $estado = 'com avisos'; $cor = $c.Vermelho }
    else { $estado = ''; $cor = $c.Brilho }
    $feito = Get-WLTelaTexto 'conclu\u00edda'
    $tempo = Format-WLTelaDuracao $Ms
    $titulo = Format-WLTelaCorte (ConvertTo-WLTelaTexto $Rotulo) ([Math]::Max(4, $util - $feito.Length - $estado.Length - $tempo.Length - 4))
    $ponto = '  ' + [char]0x00B7 + '  '
    $plural = { param($n, $um, $varios) if ($n -eq 1) { "1 $um" } else { "$n $varios" } }
    $numeros = (& $plural $Etapas 'etapa' 'etapas') + $ponto + (& $plural $Erros 'erro' 'erros') + $ponto + (& $plural $Avisos 'aviso' 'avisos')
    $saida = New-Object System.Collections.Generic.List[string]
    $regua = '    ' + (Get-WLTelaTinta $c.Linha) + (([string][char]0x2500) * $util)
    $saida.Add($regua)
    $esq = $titulo + ' '
    if ($Etapas -eq 0 -and $Erros -gt 0) { $meio = ''; $esq = $titulo + ' ' } else { $meio = $feito }
    $vis = $esq + $meio + $(if ($estado) { ' ' + $estado } else { '' })
    $vazio = [Math]::Max(1, $util - $vis.Length - $tempo.Length)
    $l = '    ' + "$e[1m" + (Get-WLTelaTinta $c.Brilho) + $esq + $meio + "$e[22m"
    if ($estado) { $l += ' ' + (Get-WLTelaTinta $cor) + $estado }
    $l += (' ' * $vazio) + (Get-WLTelaTinta $c.Cinza) + $tempo
    $saida.Add($l)
    $saida.Add('    ' + (Get-WLTelaTinta $c.Cinza) + (Format-WLTelaCorte $numeros $util).PadRight($util))
    if ($Proximo) {
        foreach ($p in (Split-WLTelaLinhas (ConvertTo-WLTelaTexto $Proximo) $util)) { $saida.Add('    ' + (Get-WLTelaTinta $c.Branco) + $p.PadRight($util)) }
    }
    $saida.Add($regua)
    return ,$saida.ToArray()
}

# Painel no fim (Instalar e VERIFICAR) no mesmo estilo do quadro: branco e
# cinza, vermelho so no que pede atencao. Curto (fim da instalacao): o
# resultado e so o que nao esta ok; o painel completo fica no HTML e no log.
function Format-WLTelaPainel {
    param($Atestado, $Linhas, $Contas, [string]$Html, [switch]$Curto, [int]$Largura)
    $c = $Script:WL_TelaCor
    $e = $Script:WL_E
    $util = [Math]::Max(30, $Largura - 8)
    # Coluna dos rotulos do tamanho do maior ("programas que nao abrem",
    # nome da pasta de uma conta), sem passar de pouco mais de um terco da largura.
    $rotulos = @(@($Atestado | Where-Object { $_ } | ForEach-Object { [string]$_.Camada }) + @('painel', 'log'))
    if (-not $Curto) { $rotulos += @($Linhas | Where-Object { $_ } | ForEach-Object { [string]$_.Rotulo }) + @($Contas | Where-Object { $_ } | ForEach-Object { [string]$_.Rotulo }) }
    $maior = 0
    foreach ($r in $rotulos) { if ($r.Length -gt $maior) { $maior = $r.Length } }
    $rot = [Math]::Min([Math]::Max(14, $maior + 2), [Math]::Max(14, [int][Math]::Floor($util * 0.36)))
    $saida = New-Object System.Collections.Generic.List[string]
    $regua = '    ' + (Get-WLTelaTinta $c.Linha) + (([string][char]0x2500) * $util)
    $linha = {
        param([string]$Rotulo, [string]$Texto, [string]$Tom)
        $alerta = $Tom -in @('ruim', 'atencao')
        $corR = if ($alerta) { $c.Vermelho } else { $c.Cinza }
        $corT = if ($alerta) { $c.Branco } else { $c.Cinza }
        $r = Format-WLTelaCorte (ConvertTo-WLTelaTexto $Rotulo).ToLowerInvariant() ($rot - 2)
        foreach ($p in (Split-WLTelaLinhas (ConvertTo-WLTelaTexto $Texto) ($util - $rot))) {
            $saida.Add('    ' + (Get-WLTelaTinta $corR) + $r.PadRight($rot) + (Get-WLTelaTinta $corT) + $p)
            $r = ''
        }
    }
    $titulo = {
        param([string]$Texto, [string]$Estado, [bool]$Alerta)
        $vazio = [Math]::Max(1, $util - $Texto.Length - $Estado.Length)
        $l = '    ' + "$e[1m" + (Get-WLTelaTinta $c.Brilho) + $Texto + "$e[22m" + (' ' * $vazio)
        $l += (Get-WLTelaTinta $(if ($Alerta) { $c.Vermelho } else { $c.Brilho })) + $Estado
        $saida.Add($l)
    }
    $lista = @($Atestado | Where-Object { $_ })
    $vermelhas = @($lista | Where-Object { $_.Tom -eq 'ruim' }).Count
    $amarelas = @($lista | Where-Object { $_.Tom -eq 'atencao' }).Count
    if ($lista.Count -eq 0) { $estado = Get-WLTelaTexto 'n\u00e3o conferido'; $alerta = $true }
    elseif ($vermelhas) { $estado = Get-WLTelaTexto 'n\u00e3o passou'; $alerta = $true }
    else { $estado = 'passou'; $alerta = $false }
    if (-not $Curto) { $saida.Add($regua) }
    & $titulo 'atestado deste notebook' $estado $alerta
    if ($lista.Count -eq 0) { & $linha '' 'O atestado nao pode ser montado; veja o log.' 'ruim' }
    elseif ($amarelas -and -not $vermelhas) { & $linha '' "$amarelas ponto(s) para conferir abaixo." 'atencao' }
    foreach ($a in $lista) {
        if ($Curto -and $a.Tom -eq 'ok') { continue }
        & $linha $a.Camada $a.Texto $a.Tom
    }
    if (-not $Curto) {
        $saida.Add('')
        & $titulo 'estado do wlfs' '' $false
        foreach ($l in @($Linhas | Where-Object { $_ })) { & $linha $l.Rotulo $l.Valor $l.Tom }
        if (@($Contas | Where-Object { $_ }).Count) {
            $saida.Add('')
            & $titulo 'contas' '' $false
            foreach ($l in @($Contas | Where-Object { $_ })) { & $linha $l.Rotulo $l.Valor 'ok' }
        }
        $saida.Add('')
        & $linha 'log' $Script:WL_LogDir 'ok'
    }
    if ($Html) { & $linha 'painel' $Html 'ok' }
    if (-not $Curto) { $saida.Add($regua) }
    return ,$saida.ToArray()
}

# "O que deu errado" no mesmo desenho do quadro: titulo em vermelho, cada
# problema em branco e o que fazer em cinza.
function Format-WLTelaErros {
    param($Problemas, [string]$Fechamento, [int]$Largura)
    $c = $Script:WL_TelaCor
    $e = $Script:WL_E
    $util = [Math]::Max(30, $Largura - 8)
    $saida = New-Object System.Collections.Generic.List[string]
    $regua = '    ' + (Get-WLTelaTinta $c.Linha) + (([string][char]0x2500) * $util)
    $saida.Add($regua)
    $saida.Add('    ' + "$e[1m" + (Get-WLTelaTinta $c.Vermelho) + 'o que deu errado' + "$e[22m")
    foreach ($p in @($Problemas | Where-Object { $_ })) {
        $primeira = $true
        foreach ($l in (Split-WLTelaLinhas (ConvertTo-WLTelaTexto ([string]$p)) ($util - 2))) {
            $marca = if ($primeira) { (Get-WLTelaTinta $c.Vermelho) + [char]0x00B7 + ' ' } else { '  ' }
            $saida.Add('    ' + $marca + (Get-WLTelaTinta $c.Branco) + $l)
            $primeira = $false
        }
    }
    foreach ($t in @($Fechamento, "Detalhes no log em $($Script:WL_LogDir)")) {
        if (-not $t) { continue }
        foreach ($l in (Split-WLTelaLinhas (ConvertTo-WLTelaTexto $t) $util)) { $saida.Add('    ' + (Get-WLTelaTinta $c.Cinza) + $l) }
    }
    $saida.Add($regua)
    return ,$saida.ToArray()
}

function Get-WLTelaProximo {
    param([string]$Modo, [bool]$Simular, [int]$Erros, [int]$Etapas)
    if ($Etapas -eq 0 -and $Erros -gt 0) { return 'Nada foi mudado. Veja o quadro acima.' }
    if ($Erros -gt 0) { return 'O quadro "o que deu errado" acima diz o que falhou. O log fica em ' + $Script:WL_LogDir + '.' }
    if ($Simular) { return 'Nada foi alterado. Rode o INSTALAR.bat para instalar de verdade.' }
    switch ($Modo) {
        'Instalar'    { return 'Reinicie o notebook para tudo valer.' }
        'Desinstalar' { return 'Reinicie o notebook.' }
    }
    return ''
}

# Fim da tela (no finally do script): fecho e console como estava.
function Stop-WLTela {
    $t = $Script:WL_Tela
    if (-not $t) { return }
    try {
        Complete-WLTelaEtapas
        # a chuva se apaga e o resumo rola pela janela inteira (no espaco das
        # etapas ele nao caberia numa janela baixa)
        if ($Script:WL_Tela) { [WLFS.Tela]::PararChuva() }
        if ($Script:WL_Tela -and $t.Modo -in @('Instalar', 'Desinstalar', 'Limpar')) {
            $proximo = Get-WLTelaProximo $t.Modo $t.Simular $Script:WL_Erros $t.Feitas
            $q = Format-WLTelaQuadro $t.Titulo ([int]$t.Feitas) ([int]$Script:WL_Erros) ([int]$Script:WL_Avisos) $t.Relogio.ElapsedMilliseconds $proximo $t.Texto
            [WLFS.Tela]::Escrever("`r`n")
            foreach ($l in $q) { [WLFS.Tela]::Escrever($l + "$($Script:WL_E)[0m`r`n"); Start-Sleep -Milliseconds 25 }
        }
    } catch { Write-WLFalhaIgnorada $_ 'Stop-WLTela' }  # o fecho e enfeite; o console volta ao normal abaixo
    Disable-WLTela
}
