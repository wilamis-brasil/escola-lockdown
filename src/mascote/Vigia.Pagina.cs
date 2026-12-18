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
        private const int LER_PRIMEIRA_MS = 2000;
        private const int LER_SEGUNDA_MS = 6000;
        private const int LER_DE_NOVO_MS = 60000;
        private const int LER_TECLAS_SEG = 5;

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
            bool porTeclas = Andar.QuandoAnda != null && Pagina.TecladoDeJogo(Topo(Andar.Resumo()))
                && Math.Abs((agora - paginaPorTeclas).TotalSeconds) >= LER_TECLAS_SEG;
            if (agora < paginaProxima && !porTeclas) { return; }
            if (porTeclas) { paginaPorTeclas = agora; }
            paginaLeituras++;
            Despertar(agora, agora.AddMilliseconds(paginaLeituras == 1 ? LER_SEGUNDA_MS : LER_DE_NOVO_MS));
            Pagina.Resultado r = LerPagina(host);
            if (r.Acao != "fechar") { return; }
            if (!FecharPagina("pagina " + chave, agora)) { return; }
            paginaAberta = "";
            Mostrar(Humor.Nao, TextoPagina(r.Motivo));
        }

        private static Dictionary<string, object> Topo(Dictionary<string, object> kb)
        {
            Dictionary<string, object> q = new Dictionary<string, object>();
            q["kb"] = kb;
            return q;
        }

        // Le e decide. A pagina lida tem que ser a do endereco da barra (a
        // aba pode ter trocado no meio): outra pagina, nada se decide.
        private Pagina.Resultado LerPagina(string host)
        {
            Pagina.Resultado nada = new Pagina.Resultado();
            List<Dictionary<string, object>> quadros;
            Stopwatch t = Stopwatch.StartNew();
            try { quadros = Leitor.Ler(cacheJanela); }
            catch (Exception erroContornado) { Falhas.Contornado("LerPagina", erroContornado); return nada; }
            // O VERIFICAR mostra quanto custou (sem o endereco: so a hora,
            // o tempo e quantos quadros)
            Anotar("UltimaLeitura", Agora() + " " + t.ElapsedMilliseconds.ToString(System.Globalization.CultureInfo.InvariantCulture) + " ms, "
                + quadros.Count.ToString(System.Globalization.CultureInfo.InvariantCulture) + " quadro(s)");
            if (quadros.Count == 0) { return nada; }
            string h, c;
            if (!Separar(Campos.Txt(quadros[0], "u"), out h, out c) || !string.Equals(h, host, StringComparison.Ordinal)) { return nada; }
            quadros[0]["kb"] = Andar.Resumo();
            return Pagina.Avaliar(quadros, termos);
        }
    }
}
