// Mascote do PROATI: pop-up no canto de baixo da tela.
//
// Roda na conta do aluno, sem janela e com prioridade normal (para o aviso
// abrir na hora mesmo em notebook fraco). Olha qual site esta aberto na
// janela da frente do Chrome ou do Edge (para os Shorts,
// tambem no navegador logo atras de outra janela, que a roda do mouse rola
// sem clicar): na hora em que a janela da frente ou o titulo do navegador
// muda (site novo) e, para contar o tempo, a cada 10 segundos. So LE a
// barra de endereco (acessibilidade do Windows); nao grava historico e nao
// manda nada pela rede: a deteccao (classe Termos) roda toda aqui, offline.
//
//  - site de jogo da lista jogos.txt: aviso (quem bloqueia e o navegador)
//  - pesquisa de jogo (palavras.txt, com escrita disfarcada: "jogooline",
//    "fr33 f1re") ou site com cara de jogo fora da lista: fecha a aba
//    (Ctrl+W so com o navegador na frente) e diz o que leu; se a mesma
//    pagina voltar 3 vezes em 20 s, fecha o navegador. permitidos.txt e os
//    sites da Seduc nunca sao fechados.
//  - programa ou listas novas na pasta: abre o novo e sai, sem buraco
//    (o novo espera a vez pela trava da conta).
//  - 30 min no site da Seduc: parabens (no maximo uma vez por hora)
//  - 10 min seguidos de YouTube Shorts: aviso 1 minuto antes; no fim fecha
//    o navegador da conta, apaga as abas salvas (nao da para recuperar) e
//    pede a pausa. Quem bloqueia os Shorts e a tarefa do Windows (como
//    SISTEMA), pela mesma regra do navegador que bloqueia os jogos; este
//    programa so pede, gravando um evento no log Aplicativo.
//  - limpeza da conta: o SISTEMA grava limpeza-<SID>.txt na pasta do
//    mascote e ele mostra o aviso (2 minutos antes) e "pode continuar usando".
//  - Num Lock sempre desligado e touchpad sempre ligado (Teclado=1 no
//    mascote.ini): as teclas nem chegam ao Windows, e o que mudar por outro
//    caminho volta em ate 2 segundos (classe Teclado).
//
// Compilado na instalacao pelo proprio Windows (C# 5, .NET Framework 4).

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
    internal enum Humor { Nao, Feliz, Triste }

    // Falha esperada que o mascote contorna (processo que ja fechou, arquivo
    // em uso, registro sem acesso). Nao aparece para o aluno; fica em
    // HKCU\Software\WLFS\Mascote, valor Contornados (as 20 ultimas, cada
    // falha diferente uma vez por execucao), e o VERIFICAR mostra. Nunca
    // lanca erro: quem chama esta num catch.
    internal static class Falhas
    {
        private const string CHAVE = "Software\\WLFS\\Mascote";
        private const int MAXIMO = 20;
        private static readonly object trava = new object();
        private static readonly HashSet<string> vistas = new HashSet<string>(StringComparer.Ordinal);
        private static readonly List<string> ultimas = new List<string>();
        private static bool semRegistro;

        internal static void Contornado(string onde, Exception erro)
        {
            if (erro == null || semRegistro) { return; }
            string texto = erro.GetType().Name + ": " + erro.Message.Replace("\r", " ").Replace("\n", " ");
            if (texto.Length > 200) { texto = texto.Substring(0, 200); }
            lock (trava)
            {
                if (vistas.Count >= 200 || !vistas.Add(onde + "|" + texto)) { return; }
                ultimas.Add(DateTime.Now.ToString("yyyy-MM-dd HH:mm:ss", System.Globalization.CultureInfo.InvariantCulture) + " " + onde + ": " + texto);
                if (ultimas.Count > MAXIMO) { ultimas.RemoveAt(0); }
                try
                {
                    using (RegistryKey k = Registry.CurrentUser.CreateSubKey(CHAVE))
                    {
                        k.SetValue("Contornados", ultimas.ToArray(), RegistryValueKind.MultiString);
                    }
                }
                catch (Exception)
                {
                    semRegistro = true;   // sem acesso ao registro desta conta: para de tentar nesta execucao
                }
            }
        }
    }

    internal static class Programa
    {
        [DllImport("user32.dll")]
        private static extern bool SetProcessDPIAware();

        // A tarefa do Windows abre o mascote no login e de novo a cada minuto
        // (fechado pelo Gerenciador de Tarefas, ele volta). Com um ja aberto
        // na conta, o novo sai antes de carregar qualquer coisa: o Main so
        // usa a trava, e o resto (janelas, acessibilidade) fica em Abrir.
        [STAThread]
        private static int Main(string[] args)
        {
            // Aberto pelo Chrome ou pelo Edge para a extensao do WLFS
            // (mensagens nativas): so le e responde, sem janela nenhuma
            if (args.Length > 0 && args[0].StartsWith("chrome-extension://", StringComparison.OrdinalIgnoreCase))
            {
                return Hospede.Rodar(Path.GetDirectoryName(Application.ExecutablePath));
            }
            // /arvore <janela> <arquivo>: o que a acessibilidade mostra da janela
            if (args.Length >= 3 && string.Equals(args[0], "/arvore", StringComparison.OrdinalIgnoreCase))
            {
                File.WriteAllText(args[2], Leitor.Arvore(new IntPtr(long.Parse(args[1], System.Globalization.CultureInfo.InvariantCulture))), new UTF8Encoding(false));
                return 0;
            }
            if (args.Length >= 3 && string.Equals(args[0], "/pontuar", StringComparison.OrdinalIgnoreCase))
            {
                return Hospede.Pontuar(args[1], args[2], args.Length > 3 ? args[3] : Path.GetDirectoryName(Application.ExecutablePath));
            }
            bool normal = true, assumir = false;
            foreach (string a in args)
            {
                if (string.Equals(a, "/assumir", StringComparison.OrdinalIgnoreCase)) { assumir = true; }
                else if (a.StartsWith("/", StringComparison.Ordinal)) { normal = false; }
            }
            if (!normal) { return Abrir(args, null); }
            Mutex m = new Mutex(false, "Local\\WLFSMascote");
            bool dono;
            // /assumir: aberto pelo mascote antigo numa atualizacao; espera
            // ele sair (ate 15 s) e assume o lugar
            try { dono = m.WaitOne(assumir ? 15000 : 0, false); }
            catch (AbandonedMutexException) { dono = true; }
            if (!dono) { m.Close(); return 0; }
            try { return Abrir(args, m); }
            finally
            {
                try { m.ReleaseMutex(); } catch (Exception erroContornado) { Falhas.Contornado("Main", erroContornado); }
                m.Close();
            }
        }

        [System.Runtime.CompilerServices.MethodImpl(System.Runtime.CompilerServices.MethodImplOptions.NoInlining)]
        private static int Abrir(string[] args, Mutex trava)
        {
            Application.SetUnhandledExceptionMode(UnhandledExceptionMode.CatchException);
            Application.ThreadException += delegate { };
            try { SetProcessDPIAware(); } catch (Exception erroContornado) { Falhas.Contornado("Abrir", erroContornado); }
            Application.EnableVisualStyles();
            Application.SetCompatibleTextRenderingDefault(false);
            string pasta = Path.GetDirectoryName(Application.ExecutablePath);
            bool teste = false, pausa = false, diagnostico = false, autoteste = false;
            foreach (string a in args)
            {
                if (string.Equals(a, "/teste", StringComparison.OrdinalIgnoreCase)) { teste = true; }
                else if (string.Equals(a, "/pausa", StringComparison.OrdinalIgnoreCase)) { pausa = true; }
                else if (string.Equals(a, "/diagnostico", StringComparison.OrdinalIgnoreCase)) { diagnostico = true; }
                else if (string.Equals(a, "/autoteste", StringComparison.OrdinalIgnoreCase)) { autoteste = true; }
            }
            // /autoteste: a instalacao abre com isso so para saber se o
            // Windows deixa o programa rodar. Sai na hora, sem janela.
            if (autoteste) { return 0; }

            Vigia vigia = new Vigia(pasta);
            // /pausa: pede a pausa dos Shorts agora, sem esperar os 10 minutos
            // (para o PROATI conferir o caminho todo num notebook) e sai.
            if (pausa) { vigia.PedirPausa(); return 0; }
            // /diagnostico: por 1 minuto anota o que o mascote enxerga (janela
            // da frente, barra de endereco, site e o que faria) num arquivo na
            // Area de Trabalho. Nao mostra pop-up de jogo nem pede pausa.
            if (diagnostico)
            {
                vigia.Diagnosticar();
                Application.Run(vigia.Contexto);
                return 0;
            }
            if (teste)
            {
                vigia.MostrarTeste();
                Application.Run(vigia.Contexto);
                return 0;
            }
            if (trava == null) { return 0; }
            vigia.Iniciar();
            Application.Run(vigia.Contexto);
            GC.KeepAlive(trava);
            return 0;
        }
    }
}
