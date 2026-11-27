"""
IdrogrammiUtils.jl

Funzioni e parametri condivisi da cerca_piene.jl e crea_idrogrammi_piene.jl:
lettura di brentaVaia.csv e individuazione automatica delle piene.
Uso: include(joinpath(@__DIR__, "IdrogrammiUtils.jl"))
"""

using CSV, DataFrames, Dates

const INPUT_FILE   = joinpath("inputs", "brentaVaia.csv")
const ID_CHIUSURA  = 1319          # Grigno: chiusura del dominio (cumulata)
const Q_SOGLIA     = 35.0          # m3/s, soglia sul picco (mediana annua ~10.5 m3/s)
const SEPARAZIONE_H  = 72          # h, distanza minima tra picchi indipendenti
const FINESTRA_PRE_H = 72          # h, ricerca dell'inizio evento prima del picco
const FINESTRA_POST_H = 120        # h, durata massima della coda dopo il picco
const FRAZ_CODA    = 0.2           # frazione del colmo per definire la fine evento
const VAIA_INI = DateTime(2018, 10, 28, 0)
const VAIA_END = DateTime(2018, 11, 2, 19)

# ---------------------------------------------------------------------
# LETTURA
# ---------------------------------------------------------------------
function carica_dati(path::AbstractString)
    df = CSV.read(path, DataFrame)
    names(df)[1] in ("", "Column1") && select!(df, Not(1))
    df.DATE = map(df.DATE) do s
        s = String(s)
        occursin(' ', s) ? DateTime(s, dateformat"yyyy-mm-dd HH:MM:SS") :
                           DateTime(s, dateformat"yyyy-mm-dd")
    end
    sort!(df, :DATE)
    return df
end

col(id::Integer) = "BASIN_ID_$(id)"

# ---------------------------------------------------------------------
# INDIVIDUAZIONE PIENE
# ---------------------------------------------------------------------
function trova_picchi(q::AbstractVector{<:Real})
    n = length(q)
    cand = [i for i in 2:n-1 if q[i] >= q[i-1] && q[i] > q[i+1] && q[i] > Q_SOGLIA]
    sort!(cand, by = i -> q[i], rev = true)        # dal più grande
    scelti = Int[]
    for i in cand
        all(abs(i - j) >= SEPARAZIONE_H for j in scelti) && push!(scelti, i)
    end
    return sort!(scelti)
end

function finestra_evento(q::AbstractVector{<:Real}, ip::Int)
    a = max(1, ip - FINESTRA_PRE_H)
    i0 = a - 1 + argmin(view(q, a:ip))
    qsoglia = q[i0] + FRAZ_CODA * (q[ip] - q[i0])
    b = min(length(q), ip + FINESTRA_POST_H)
    k = findfirst(<=(qsoglia), view(q, ip:b))
    i1 = k === nothing ? b : ip - 1 + k
    return i0, i1
end

# ---------------------------------------------------------------------
# INTERBACINI per BASEMENT
# ---------------------------------------------------------------------
# Ogni riga: nome file BASEMENT => (id cumulato, interbacini a monte da sottrarre, divisore)
# La portata dell'interbacino è  (Q_cum[id] - somma Q_cum[id dei "sottrai"]) / divisore,
# con i valori negativi posti a 0. Stessa logica di plot_idrogrammi.jl (righe 113-137).
const SOTTOBACINI = [
    "Caldonazzo"     => (id = 1703, sottrai = String[],                          div = 1.0),
    "Levico"         => (id = 1704, sottrai = String[],                          div = 1.0),
    "Centa"          => (id = 1455, sottrai = ["Caldonazzo"],                    div = 1.0),
    "Brenta1"        => (id = 1341, sottrai = ["Centa", "Levico"],               div = 1.0),
    "Brenta2"        => (id = 1323, sottrai = ["Brenta1"],                       div = 1.0),
    "Brenta3"        => (id = 1010, sottrai = ["Brenta2"],                       div = 3.0),
    "BrentaVecchio1" => (id = 843,  sottrai = String[],                          div = 1.0),
    "BrentaVecchio2" => (id = 742,  sottrai = String[],                          div = 1.0),
    "BrentaVecchio3" => (id = 796,  sottrai = ["BrentaVecchio2", "BrentaVecchio1"], div = 1.0),
    "BrentaVecchio4" => (id = 765,  sottrai = ["BrentaVecchio3"],                div = 1.0),
    "BrentaNuovo"    => (id = 783,  sottrai = ["BrentaVecchio4", "Brenta3"],     div = 1.0),
    "Moggio"         => (id = 803,  sottrai = ["BrentaNuovo"],                   div = 1.0),
    "Ceggio"         => (id = 898,  sottrai = ["Moggio"],                        div = 1.0),
    "Maso"           => (id = 894,  sottrai = ["Ceggio"],                        div = 1.0),
    "Chieppena"      => (id = 889,  sottrai = ["Maso"],                          div = 1.0),
    "Brenta4"        => (id = 1056, sottrai = ["Chieppena"],                     div = 1.0),
    "Brenta5"        => (id = 1176, sottrai = ["Brenta4"],                       div = 1.0),
    "Brenta6"        => (id = 1301, sottrai = ["Brenta5"],                       div = 1.0),
    "Grigno"         => (id = 1319, sottrai = ["Brenta6"],                       div = 1.0),
]

"""
    interbacini(df, righe) -> OrderedDict nome => Vector{Float64}

Portate degli interbacini sulle righe `righe` di df. Si sottraggono le portate
CUMULATE dei bacini a monte (non quelle degli interbacini), come nello script originale.
"""
function interbacini(df::DataFrame, righe)
    id_di = Dict(n => p.id for (n, p) in SOTTOBACINI)
    out = Pair{String,Vector{Float64}}[]
    for (nome, p) in SOTTOBACINI
        q = Float64.(df[righe, col(p.id)])
        for s in p.sottrai
            q .-= df[righe, col(id_di[s])]
        end
        q ./= p.div
        push!(out, nome => max.(q, 0.0))
    end
    return out
end
