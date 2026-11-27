"""
crea_idrogrammi_piene.jl

Unisce estrai_idrogrammi.jl e plot_idrogrammi.jl senza file intermedi
(niente idrogrammi_parziali/): legge inputs/brentaVaia.csv, individua le piene
(stessi criteri di cerca_piene.jl), e per ciascuna piena selezionata scrive:

  basement_input/piena_<mese>/<Sottobacino>.csv        Tempo_s,Portata (senza header, per BASEMENT)
  basement_input/piena_<mese>/IC_piena_<mese>.txt      portate iniziali per sottobacino
  idrogrammi_con_date/piena_<mese>/<Sottobacino>.csv   Tempo_s,Portata,Data (con header)
  immagini/piena_<mese>/<Sottobacino>.png              grafico di ogni idrogramma

Ogni idrogramma è orario e ha al massimo MAX_RIGHE righe: se la finestra automatica
è più lunga, si taglia la coda (l'inizio e il colmo restano).

Esecuzione (dalla cartella idrogrammi/):
    julia --project=. src/crea_idrogrammi_piene.jl
"""

ENV["GKSwstype"] = "100"

using CSV, DataFrames, Dates, Printf
using Plots, Plots.Measures

include(joinpath(@__DIR__, "IdrogrammiUtils.jl"))

# ---------------------------------------------------------------------
# CONFIGURAZIONE
# ---------------------------------------------------------------------
const MAX_RIGHE = 140

# Piene da esportare: data (anche approssimata, entro ±SEPARAZIONE_H/2) del colmo => nome cartella.
# Numerazione come in cerca_piene.jl: 1 = gennaio, 2 = aprile, 9 = 5 novembre.
const PIENE = [
    DateTime(2018, 1, 9, 11)  => "piena_gennaio",
    DateTime(2018, 4, 12, 10) => "piena_aprile",
    DateTime(2018, 11, 5, 15) => "piena_novembre",
]

const DIR_BM    = "basement_input"
const DIR_DATE  = "idrogrammi_con_date"
const DIR_IMG   = "immagini"


# ---------------------------------------------------------------------
# FINESTRA DELLA PIENA
# ---------------------------------------------------------------------
"Righe (i0:i1) della piena il cui colmo automatico è più vicino a `t_colmo`."
function righe_piena(t, q, picchi, t_colmo::DateTime)
    ip = picchi[argmin([abs(t[i] - t_colmo) for i in picchi])]
    abs(t[ip] - t_colmo) <= Hour(SEPARAZIONE_H ÷ 2) ||
        error("Nessun colmo automatico vicino a $t_colmo (trovato $(t[ip]))")
    i0, i1 = finestra_evento(q, ip)
    i1 = min(i1, i0 + MAX_RIGHE - 1)                 # taglio della coda
    ip <= i1 || error("Il colmo cade fuori dalle $MAX_RIGHE righe")
    all(==(Hour(1)), diff(t[i0:i1])) || error("Passo non orario in $(t[i0]) -> $(t[i1])")
    return ip, i0:i1
end

# ---------------------------------------------------------------------
# SCRITTURA
# ---------------------------------------------------------------------
function plot_idrogramma(date, portata, titolo)
    ticks = collect(floor(first(date), Day):Day(1):last(date))
    plot(date, portata; legend = false, xlabel = "Data", ylabel = "Portata (m³/s)",
        title = titolo, xticks = (ticks, Dates.format.(ticks, "dd-mm")),
        xrotation = 30, bottom_margin = 5mm, left_margin = 3mm)
end

function esporta_piena(df, righe, nome_piena; dir_bm = DIR_BM, dir_date = DIR_DATE, dir_img = DIR_IMG)
    date = df.DATE[righe]
    tempo_s = [Dates.value(d - first(date)) ÷ 1000 for d in date]   # ms -> s
    p_bm, p_date, p_img = joinpath.((dir_bm, dir_date, dir_img), nome_piena)
    mkpath.((p_bm, p_date, p_img))

    portate = interbacini(df, righe)
    open(joinpath(p_bm, "IC_$(nome_piena).txt"), "w") do io
        println(io, "IC da impostare per sottobacino [m3/s]: ")
        for (nome, q) in portate
            CSV.write(joinpath(p_bm, "$nome.csv"), DataFrame(Tempo_s = tempo_s, Portata = q), header = false)
            CSV.write(joinpath(p_date, "$nome.csv"),
                DataFrame(Tempo_s = tempo_s, Portata = q, Data = date), dateformat = "yyyy-mm-dd HH:MM:SS")
            savefig(plot_idrogramma(date, q, "$nome – $nome_piena"), joinpath(p_img, "$nome.png"))
            println(io, "$nome.csv: ", round(q[1], digits = 3))
        end
    end
    return p_bm, p_date, p_img
end

# ---------------------------------------------------------------------
# MAIN
# ---------------------------------------------------------------------
function main()
    df = carica_dati(INPUT_FILE)
    t, q = df.DATE, df[!, col(ID_CHIUSURA)]
    picchi = trova_picchi(q)

    for (t_colmo, nome_piena) in PIENE
        ip, righe = righe_piena(t, q, picchi, t_colmo)
        cartelle = esporta_piena(df, righe, nome_piena)
        @printf("%-15s colmo %s (%.1f m3/s)  %s -> %s  (%d righe)\n", nome_piena,
            Dates.format(t[ip], "yyyy-mm-dd HH:MM"), q[ip],
            Dates.format(t[first(righe)], "yyyy-mm-dd HH:MM"),
            Dates.format(t[last(righe)], "yyyy-mm-dd HH:MM"), length(righe))
        println("                ", join(cartelle, ", "))
    end
end

# esegue main() solo se lanciato come script (non quando incluso, es. per i test)
if abspath(PROGRAM_FILE) == @__FILE__
    main()
end
