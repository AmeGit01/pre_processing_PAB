"""
cerca_piene.jl

Legge lo storico orario delle portate (inputs/brentaVaia.csv, 2018-01-01 -> 2018-12-01)
e individua le piene dell'anno sulla sezione di chiusura (BASIN_ID_1319, Grigno,
cumulata su tutto il bacino).

Metodo (peak over threshold con declustering):
  1. massimi locali della serie oraria con Q > Q_SOGLIA;
  2. picchi indipendenti: tra due picchi deve esserci almeno SEPARAZIONE_H ore,
     altrimenti si tiene il maggiore;
  3. finestra dell'evento (indicativa):
       inizio = minimo di Q nelle FINESTRA_PRE_H ore prima del picco
       fine   = primo istante dopo il picco in cui Q <= Q_inizio + FRAZ_CODA*(Q_picco - Q_inizio)
                (al massimo FINESTRA_POST_H ore dopo il picco)

Output:
  immagini/piene_2018/piene_2018_anno.png    -> serie annuale con piene evidenziate
  immagini/piene_2018/piene_2018_eventi.png  -> zoom di ogni piena su più sezioni cumulate
  tabella riassuntiva a schermo

Esecuzione (dalla cartella idrogrammi/):
    julia --project=. src/cerca_piene.jl
"""

ENV["GKSwstype"] = "100"   # GR senza finestra (salvataggio su file)

using CSV, DataFrames, Dates, Statistics, Printf
using Plots, Plots.Measures

include(joinpath(@__DIR__, "IdrogrammiUtils.jl"))

# ---------------------------------------------------------------------
# CONFIGURAZIONE (soglie e parametri piene in IdrogrammiUtils.jl)
# ---------------------------------------------------------------------
const OUTPUT_DIR   = joinpath("immagini", "piene_2018")

# Sezioni cumulate da mostrare negli zoom (da monte a valle)
const SEZIONI = [
    1455 => "Centa (1455)",
    1010 => "Brenta 3 (1010)",
    765  => "Brenta Vecchio 4 (765)",
    783  => "Brenta Nuovo (783)",
    894  => "Maso (894)",
    1319 => "Grigno / chiusura (1319)",
]

# ---------------------------------------------------------------------
# GRAFICI
# ---------------------------------------------------------------------
function grafico_anno(t, q, eventi)
    plt = plot(t, q; lw = 1, color = :steelblue, label = "Q chiusura (BASIN_ID_$ID_CHIUSURA)",
        xlabel = "Data", ylabel = "Portata (m³/s)", size = (1600, 600),
        title = "Brenta 2018 – piene individuate (soglia $(Q_SOGLIA) m³/s, separazione $(SEPARAZIONE_H) h)",
        left_margin = 8mm, bottom_margin = 8mm, legend = :topleft,
        xticks = (DateTime(2018, 1, 1):Month(1):DateTime(2018, 12, 1),
                  Dates.format.(DateTime(2018, 1, 1):Month(1):DateTime(2018, 12, 1), "u")))
    hline!(plt, [Q_SOGLIA]; ls = :dash, color = :gray, label = "soglia")
    for (k, e) in enumerate(eventi)
        vspan!(plt, [t[e.i0], t[e.i1]]; color = :orange, alpha = 0.25, label = k == 1 ? "finestra evento" : "")
    end
    vspan!(plt, [VAIA_INI, VAIA_END]; color = :red, alpha = 0.25, label = "finestra Vaia attuale")
    for (k, e) in enumerate(eventi)
        scatter!(plt, [t[e.ip]], [q[e.ip]]; color = :black, ms = 4, label = "")
        annotate!(plt, t[e.ip], q[e.ip] + 6, text("$k", 9, :black))
    end
    return plt
end

function grafico_eventi(t, df, eventi)
    pannelli = Plots.Plot[]
    for (k, e) in enumerate(eventi)
        a = max(1, e.i0 - 24)
        b = min(length(t), e.i1 + 24)
        p = plot(; title = @sprintf("%d) %s  Qmax=%.0f m³/s", k, Dates.format(t[e.ip], "dd-u HH:MM"), e.qp),
            titlefontsize = 10, ylabel = "Q (m³/s)", legend = k == 1 ? :topright : false,
            legendfontsize = 6, xrotation = 30, tickfontsize = 7, palette = :tab10)
        for (id, nome) in SEZIONI
            plot!(p, t[a:b], df[a:b, col(id)]; lw = 1.5, label = nome)
        end
        vspan!(p, [t[e.i0], t[e.i1]]; color = :orange, alpha = 0.15, label = "")
        push!(pannelli, p)
    end
    nc = 3
    nr = cld(length(pannelli), nc)
    return plot(pannelli...; layout = (nr, nc), size = (1600, 380 * nr),
        left_margin = 6mm, bottom_margin = 8mm)
end

# ---------------------------------------------------------------------
# MAIN
# ---------------------------------------------------------------------
function main()
    df = carica_dati(INPUT_FILE)
    t = df.DATE
    q = df[!, col(ID_CHIUSURA)]
    println("Periodo: ", first(t), " -> ", last(t), "  (", nrow(df), " dati orari)")
    @printf("Q chiusura: mediana %.1f m3/s, max %.1f m3/s\n", median(q), maximum(q))

    eventi = map(trova_picchi(q)) do ip
        i0, i1 = finestra_evento(q, ip)
        (ip = ip, i0 = i0, i1 = i1, qp = q[ip])
    end

    println("\n  #  picco                Qmax    inizio               fine                 durata[h]  Vaia?")
    for (k, e) in enumerate(eventi)
        vaia = VAIA_INI <= t[e.ip] <= VAIA_END ? "sì" : ""
        @printf("%3d  %-19s  %6.1f  %-19s  %-19s  %6d     %s\n", k,
            Dates.format(t[e.ip], "yyyy-mm-dd HH:MM"), e.qp,
            Dates.format(t[e.i0], "yyyy-mm-dd HH:MM"), Dates.format(t[e.i1], "yyyy-mm-dd HH:MM"),
            e.i1 - e.i0, vaia)
    end

    mkpath(OUTPUT_DIR)
    f1 = joinpath(OUTPUT_DIR, "piene_2018_anno.png")
    f2 = joinpath(OUTPUT_DIR, "piene_2018_eventi.png")
    savefig(grafico_anno(t, q, eventi), f1)
    savefig(grafico_eventi(t, df, eventi), f2)
    println("\nSalvati: ", f1, "\n         ", f2)
    return eventi
end

main()
