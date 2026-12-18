// Teclas de andar (WASD e setas) dos ultimos 20 segundos.

using System;
using System.Collections.Generic;
using System.Diagnostics;

namespace WLFS
{
    // ---- Teclas de andar ---------------------------------------------------
    //
    // O gancho de teclado do mascote so conta: quantas teclas de andar (W, A,
    // S, D e as setas), quantas delas diferentes, quantas seguradas (a
    // repeticao do Windows) e quantas outras teclas. Nenhuma letra e
    // guardada: o que o aluno escreve nao fica em lugar nenhum. Sozinho, o
    // teclado nunca fecha nada: ele so faz o mascote olhar a pagina na hora,
    // e Pagina.Avaliar pede alguma coisa grande ocupando a tela junto.
    internal static class Andar
    {
        private const int JANELA_SEG = 20;
        private const int AVISO_SEG = 5;          // acorda o mascote no maximo a cada 5 s
        private static readonly object trava = new object();
        private static readonly Stopwatch relogio = Stopwatch.StartNew();
        private static readonly long[] segundo = new long[JANELA_SEG];
        private static readonly int[] andar = new int[JANELA_SEG], seguradas = new int[JANELA_SEG], outras = new int[JANELA_SEG], quais = new int[JANELA_SEG];
        private static readonly bool[] baixa = new bool[256];
        private static long ultimoAviso = -AVISO_SEG;

        // Chamado (fora da trava) quando o jeito de digitar vira o de jogo
        internal static Action QuandoAnda;

        internal static long Agora() { return relogio.ElapsedMilliseconds / 1000; }

        // 0 a 7: W, A, S, D, cima, baixo, esquerda, direita; -1: outra tecla
        internal static int Indice(uint vk)
        {
            switch (vk)
            {
                case 0x57: return 0;
                case 0x41: return 1;
                case 0x53: return 2;
                case 0x44: return 3;
                case 0x26: return 4;
                case 0x28: return 5;
                case 0x25: return 6;
                case 0x27: return 7;
            }
            return -1;
        }

        // Shift, Ctrl, Alt, Windows, Caps Lock e Num Lock nao contam
        private static bool Modificador(uint vk)
        {
            return vk == 0x10 || vk == 0x11 || vk == 0x12 || (vk >= 0xA0 && vk <= 0xA5) || vk == 0x5B || vk == 0x5C || vk == 0x14 || vk == 0x90;
        }

        // Do gancho de teclado (thread do gancho): precisa ser rapido
        internal static void Tecla(uint vk, bool desce, long agoraSeg)
        {
            if (vk > 255 || Modificador(vk)) { return; }
            if (!desce) { baixa[vk] = false; return; }
            bool repetida = baixa[vk];
            baixa[vk] = true;
            int i = Indice(vk);
            bool avisar = false;
            lock (trava)
            {
                int b = Balde(agoraSeg);
                if (i < 0) { outras[b]++; }
                else
                {
                    andar[b]++;
                    quais[b] |= 1 << i;
                    if (repetida) { seguradas[b]++; }
                    if (QuandoAnda != null && agoraSeg - ultimoAviso >= AVISO_SEG)
                    {
                        int m, d, h, o;
                        Somar(agoraSeg, out m, out d, out h, out o);
                        if (Pagina.TeclasDeJogo(m, d, h, o)) { ultimoAviso = agoraSeg; avisar = true; }
                    }
                }
            }
            if (avisar)
            {
                try { QuandoAnda(); }
                catch (Exception erroContornado) { Falhas.Contornado("Andar.Tecla", erroContornado); }
            }
        }

        private static int Balde(long s)
        {
            int b = (int)(s % JANELA_SEG);
            if (segundo[b] != s) { segundo[b] = s; andar[b] = 0; seguradas[b] = 0; outras[b] = 0; quais[b] = 0; }
            return b;
        }

        // Soma dos ultimos 20 s (chamar com a trava)
        private static void Somar(long agoraSeg, out int m, out int d, out int h, out int o)
        {
            m = 0; h = 0; o = 0;
            int juntas = 0;
            for (int b = 0; b < JANELA_SEG; b++)
            {
                if (agoraSeg - segundo[b] >= JANELA_SEG || segundo[b] > agoraSeg) { continue; }
                m += andar[b]; h += seguradas[b]; o += outras[b]; juntas |= quais[b];
            }
            d = 0;
            for (int k = 0; k < 8; k++) { if ((juntas & (1 << k)) != 0) { d++; } }
        }

        // Os ultimos 20 s tem o jeito de jogo (Pagina.TeclasDeJogo)?
        internal static bool ParecemJogo()
        {
            int m, d, h, o;
            lock (trava) { Somar(Agora(), out m, out d, out h, out o); }
            return Pagina.TeclasDeJogo(m, d, h, o);
        }

        // O resumo que vai para Pagina.Avaliar (campo "kb" do quadro de cima)
        internal static Dictionary<string, object> Resumo()
        {
            int m, d, h, o;
            lock (trava) { Somar(Agora(), out m, out d, out h, out o); }
            Dictionary<string, object> r = new Dictionary<string, object>();
            r["m"] = (double)m; r["d"] = (double)d; r["h"] = (double)h; r["o"] = (double)o;
            return r;
        }
    }
}
