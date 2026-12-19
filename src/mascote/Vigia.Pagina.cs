// Vigia do mascote: le a pagina aberta quando nenhuma lista decide.

using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Threading;

namespace WLFS
{
    internal sealed partial class Vigia
    {
        // ---- Jogo numa pagina que nenhuma lista conhece ---------------------
        //
        // Endereco que nenhuma lista barra e que nao e da Seduc, do YouTube
        // nem liberado pela escola: o mascote le a pagina (Leitor.Ler) 2 s
        // depois de ela abrir, de novo aos 8 s (jogo demora a carregar) e
        // depois a cada minuto. Teclas de andar no jeito de jogo fazem ler na
        // hora. Pagina.Avaliar decide; so fecha com duas provas juntas.
        //
        // A leitura roda numa linha propria e o vigia nunca espera por ela:
        // pagina pesada (WebGL, demo 3D) pode prender a acessibilidade do
        // navegador por minutos, e o resto do mascote (listas, YouTube,
        // pesquisas) continua no tempo dele. Leitura que passa do prazo e
        // deixada de lado; outra so comeca quando ela voltar.
        private const int LER_PRIMEIRA_MS = 2000;
        private const int LER_SEGUNDA_MS = 6000;
        private const int LER_DE_NOVO_MS = 60000;
        private const int LER_TECLAS_SEG = 5;
        private const int LER_PRAZO_MS = 15000;

        // A leitura em andamento e o que ela trouxe (trancados em "lida")
        private sealed class Lida
        {
            internal string Chave = "";
            internal string Host = "";
            internal DateTime Comeco;
            internal bool Pronta;
            internal List<Dictionary<string, object>> Quadros;
            internal long Ms;
        }
        private readonly object travaDaLeitura = new object();
        private Lida lida;

        private bool lerPaginas = false;            // LerPaginas no mascote.ini
        private string paginaAberta = "";
        private int paginaLeituras;
        private DateTime paginaProxima = DateTime.MaxValue;
        private DateTime paginaPorTeclas = DateTime.MinValue;
        private Timer despertador;                   // acorda o laco na hora da proxima leitura

        private void PrepararLeitura()
        {
            if (!lerPaginas) { return; }
            Pagina.Configurar(pasta);
            despertador = new Timer(delegate { acordar.Set(); }, null, Timeout.Infinite, Timeout.Infinite);
            Andar.QuandoAnda = delegate { acordar.Set(); };
        }

        private void Despertar(DateTime agora, DateTime quando)
        {
            paginaProxima = quando;
            try { despertador.Change((long)Math.Max(0, (quando - agora).TotalMilliseconds), Timeout.Infinite); }
            catch (Exception erroContornado) { Falhas.Contornado("Despertar", erroContornado); }
        }

        private static string SemCerquilha(string host, string caminho)
        {
            string c = caminho ?? "";
            int i = c.IndexOf('#');
            return host + (i >= 0 ? c.Substring(0, i) : c);
        }

        private void OlharPagina(string host, string caminho, DateTime agora)
        {
            if (!lerPaginas || despertador == null || !naFrente || cacheJanela == IntPtr.Zero) { return; }
            if (EhYouTube(host) || EhPermitido(host, caminho, permitidos)) { return; }
            string chave = SemCerquilha(host, caminho);
            if (!string.Equals(chave, paginaAberta, StringComparison.Ordinal))
            {
                paginaAberta = chave;
                paginaLeituras = 0;
                Despertar(agora, agora.AddMilliseconds(LER_PRIMEIRA_MS));
                return;
            }
            DecidirLeitura(chave, host, agora);
            bool porTeclas = Math.Abs((agora - paginaPorTeclas).TotalSeconds) >= LER_TECLAS_SEG && Andar.ParecemJogo();
            if (agora < paginaProxima && !porTeclas) { return; }
            if (!ComecarLeitura(chave, host, agora)) { return; }
            if (porTeclas) { paginaPorTeclas = agora; }
            paginaLeituras++;
            Despertar(agora, agora.AddMilliseconds(paginaLeituras == 1 ? LER_SEGUNDA_MS : LER_DE_NOVO_MS));
        }

        // Comeca uma leitura, a nao ser que outra ainda nao tenha voltado
        private bool ComecarLeitura(string chave, string host, DateTime agora)
        {
            Lida nova;
            lock (travaDaLeitura)
            {
                if (lida != null && !lida.Pronta)
                {
                    if ((agora - lida.Comeco).TotalMilliseconds > LER_PRAZO_MS && lida.Chave.Length > 0)
                    {
                        Anotar("UltimaLeitura", Agora() + " passou de " + (LER_PRAZO_MS / 1000).ToString(System.Globalization.CultureInfo.InvariantCulture)
                            + " s (pagina pesada); o resto do mascote seguiu normal");
                        lida.Chave = "";   // o que ela trouxer nao vale mais
                    }
                    return false;
                }
                nova = new Lida();
                nova.Chave = chave; nova.Host = host; nova.Comeco = agora;
                lida = nova;
            }
            IntPtr janela = cacheJanela;
            Thread t = new Thread(delegate ()
            {
                List<Dictionary<string, object>> quadros = null;
                Stopwatch cronometro = Stopwatch.StartNew();
                try { quadros = Leitor.Ler(janela); }
                catch (Exception erroContornado) { Falhas.Contornado("LerPagina", erroContornado); }
                lock (travaDaLeitura) { nova.Quadros = quadros; nova.Ms = cronometro.ElapsedMilliseconds; nova.Pronta = true; }
                acordar.Set();
            });
            t.IsBackground = true;
            t.SetApartmentState(ApartmentState.MTA);
            t.Start();
            return true;
        }

        // Decide com o que a leitura trouxe, se ela ja voltou e ainda e da
        // pagina aberta. A pagina lida tem que ser a do endereco da barra (a
        // aba pode ter trocado no meio): outra pagina, nada se decide.
        private void DecidirLeitura(string chave, string host, DateTime agora)
        {
            List<Dictionary<string, object>> quadros;
            long ms;
            lock (travaDaLeitura)
            {
                if (lida == null || !lida.Pronta || lida.Quadros == null) { return; }
                bool daPagina = string.Equals(lida.Chave, chave, StringComparison.Ordinal);
                quadros = lida.Quadros; ms = lida.Ms;
                lida.Quadros = null;
                if (!daPagina) { return; }
            }
            // O VERIFICAR mostra quanto custou (sem o endereco: so a hora,
            // o tempo e quantos quadros)
            Anotar("UltimaLeitura", Agora() + " " + ms.ToString(System.Globalization.CultureInfo.InvariantCulture) + " ms, "
                + quadros.Count.ToString(System.Globalization.CultureInfo.InvariantCulture) + " quadro(s)");
            if (quadros.Count == 0) { return; }
            string h, c;
            if (!Separar(Campos.Txt(quadros[0], "u"), out h, out c) || !string.Equals(h, host, StringComparison.Ordinal)) { return; }
            quadros[0]["kb"] = Andar.Resumo();
            Pagina.Resultado r = Pagina.Avaliar(quadros, termos);
            if (r.Acao != "fechar") { return; }
            if (!FecharPagina("pagina " + chave, agora)) { return; }
            paginaAberta = "";
            Mostrar(Humor.Nao, TextoPagina(r.Motivo));
        }
    }
}
