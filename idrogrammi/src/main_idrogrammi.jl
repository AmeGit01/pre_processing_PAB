"""
main_idrogrammi.jl

Estrazione degli idrogrammi degli interbacini del Brenta da `inputs/brentaVaia.csv`,
da eseguire subito prima della simulazione (modello 1D in Julia o BASEMENT).

- `genera_idrogrammi(...)` calcola gli idrogrammi **solo in memoria** (nessuna
  scrittura su disco) e restituisce una struttura `Idrogrammi`, da passare
  direttamente alla funzione successiva del processo.
- Il passo temporale è **quello dei dati in input** (qualunque esso sia, purché
  costante nella finestra dell'evento): nessun ricampionamento e nessun limite
  sul numero di righe.
- Eseguito da terminale, lo script salva gli idrogrammi in un file NetCDF in
  `outputs/` per il post-processing.

Uso da terminale (da qualunque cartella):
    julia --project=<cartella idrogrammi> src/main_idrogrammi.jl [file_netcdf_output]

Uso da codice (es. all'interno di un'app):
    include("src/main_idrogrammi.jl")
    idro = genera_idrogrammi()             # struttura Idrogrammi, nessuna scrittura
    simula(idro)                           # funzione successiva del processo
    salva_netcdf("outputs/x.nc", idro)     # opzionale
"""

using CSV
using DataFrames
using Dates
using NCDatasets

# ---------------------------------------------------------------------
# CONFIGURAZIONE
# ---------------------------------------------------------------------

const RADICE        = dirname(@__DIR__)                          # cartella idrogrammi/
const FILE_INPUT    = joinpath(RADICE, "inputs", "brentaVaia.csv")
const DIR_OUTPUT    = joinpath(RADICE, "outputs")
const INIZIO_EVENTO = DateTime(2018, 10, 28, 0)                  # Vaia
const FINE_EVENTO   = DateTime(2018, 11, 2, 19)
const NOME_EVENTO   = "Vaia"

# Ogni riga: nome affluente => (id del bacino cumulato,
#                               affluenti a monte di cui sottrarre il cumulato,
#                               divisore)
# Portata interbacino = (Q_cum[id] - Q_cum[sottrai[1]] - Q_cum[sottrai[2]] ...) / div
# con i valori negativi posti a 0 (stessa logica, e stesso ordine delle
# operazioni, di plot_idrogrammi.jl).
const SOTTOBACINI = [
    "Caldonazzo"     => (id = 1703, sottrai = String[],                             div = 1.0),
    "Levico"         => (id = 1704, sottrai = String[],                             div = 1.0),
    "Centa"          => (id = 1455, sottrai = ["Caldonazzo"],                       div = 1.0),
    "Brenta1"        => (id = 1341, sottrai = ["Centa", "Levico"],                  div = 1.0),
    "Brenta2"        => (id = 1323, sottrai = ["Brenta1"],                          div = 1.0),
    "Brenta3"        => (id = 1010, sottrai = ["Brenta2"],                          div = 3.0),
    "BrentaVecchio1" => (id = 843,  sottrai = String[],                             div = 1.0),
    "BrentaVecchio2" => (id = 742,  sottrai = String[],                             div = 1.0),
    "BrentaVecchio3" => (id = 796,  sottrai = ["BrentaVecchio2", "BrentaVecchio1"], div = 1.0),
    "BrentaVecchio4" => (id = 765,  sottrai = ["BrentaVecchio3"],                   div = 1.0),
    "BrentaNuovo"    => (id = 783,  sottrai = ["BrentaVecchio4", "Brenta3"],        div = 1.0),
    "Moggio"         => (id = 803,  sottrai = ["BrentaNuovo"],                      div = 1.0),
    "Ceggio"         => (id = 898,  sottrai = ["Moggio"],                           div = 1.0),
    "Maso"           => (id = 894,  sottrai = ["Ceggio"],                           div = 1.0),
    "Chieppena"      => (id = 889,  sottrai = ["Maso"],                             div = 1.0),
    "Brenta4"        => (id = 1056, sottrai = ["Chieppena"],                        div = 1.0),
    "Brenta5"        => (id = 1176, sottrai = ["Brenta4"],                          div = 1.0),
    "Brenta6"        => (id = 1301, sottrai = ["Brenta5"],                          div = 1.0),
    "Grigno"         => (id = 1319, sottrai = ["Brenta6"],                          div = 1.0),
]

# ---------------------------------------------------------------------
# STRUTTURA DEI RISULTATI
# ---------------------------------------------------------------------

"""
    Idrogrammi

Idrogrammi degli interbacini di un evento, al passo temporale dei dati in input.

Campi:
- `evento::String`            nome dell'evento (es. "Vaia")
- `date::Vector{DateTime}`    istanti dei dati
- `tempo_s::Vector{Int}`      secondi trascorsi da `date[1]`
- `dt_s::Int`                 passo temporale [s]
- `nomi::Vector{String}`      nomi degli affluenti, da monte a valle
- `id_bacino::Vector{Int}`    BASIN_ID del bacino cumulato di ciascun affluente
- `portate::Matrix{Float64}`  portate [m³/s], una riga per istante e una colonna per
                              affluente (`size = (length(date), length(nomi))`)

Accesso rapido:
- `idro["Brenta1"]`  -> vettore delle portate di un affluente (vista, senza copia)
- `idro[:, j]`, `idro[i, j]` -> come sulla matrice `portate`
- `nomi(idro)`, `length(idro)` (numero di affluenti), `pairs(idro)` (nome => portate)
"""
struct Idrogrammi
    evento::String
    date::Vector{DateTime}
    tempo_s::Vector{Int}
    dt_s::Int
    nomi::Vector{String}
    id_bacino::Vector{Int}
    portate::Matrix{Float64}
end

function colonna_affluente(idro::Idrogrammi, nome::AbstractString)
    j = findfirst(==(nome), idro.nomi)
    j === nothing && throw(KeyError(nome))
    return j
end
Base.getindex(idro::Idrogrammi, nome::AbstractString) =
    view(idro.portate, :, colonna_affluente(idro, nome))
Base.getindex(idro::Idrogrammi, I...) = getindex(idro.portate, I...)
Base.length(idro::Idrogrammi) = length(idro.nomi)
Base.pairs(idro::Idrogrammi) = (n => view(idro.portate, :, j) for (j, n) in enumerate(idro.nomi))
nomi(idro::Idrogrammi) = idro.nomi

function Base.show(io::IO, ::MIME"text/plain", idro::Idrogrammi)
    println(io, "Idrogrammi \"", idro.evento, "\": ", length(idro), " affluenti, ",
            length(idro.date), " istanti ogni ", idro.dt_s, " s")
    print(io, "  ", first(idro.date), " -> ", last(idro.date))
end

# ---------------------------------------------------------------------
# LETTURA
# ---------------------------------------------------------------------

colonna(id::Integer) = "BASIN_ID_$(id)"

function carica_dati(path::AbstractString)
    df = CSV.read(path, DataFrame)
    names(df)[1] in ("", "Column1") && select!(df, Not(1))   # indice di riga
    # nel file compaiono sia "2018-01-01" sia "2018-01-01 01:00:00"
    df.DATE = map(df.DATE) do s
        s = String(s)
        occursin(' ', s) ? DateTime(s, dateformat"yyyy-mm-dd HH:MM:SS") :
                           DateTime(s, dateformat"yyyy-mm-dd")
    end
    sort!(df, :DATE)
    return df
end

# ---------------------------------------------------------------------
# CALCOLO (solo in memoria)
# ---------------------------------------------------------------------

"""
    genera_idrogrammi(input = FILE_INPUT; inizio, fine, nome_evento) -> Idrogrammi

Calcola gli idrogrammi degli interbacini tra `inizio` e `fine` (estremi inclusi)
al passo temporale dei dati in input. `input` è il percorso del CSV oppure un
`DataFrame` già letto con `carica_dati`. Non scrive nulla su disco.
"""
genera_idrogrammi(path::AbstractString = FILE_INPUT; kw...) =
    genera_idrogrammi(carica_dati(path); kw...)

function genera_idrogrammi(df::DataFrame; inizio::DateTime = INIZIO_EVENTO,
                           fine::DateTime = FINE_EVENTO,
                           nome_evento::AbstractString = NOME_EVENTO)
    inizio < fine || error("inizio ($inizio) deve precedere fine ($fine)")
    i0 = findfirst(==(inizio), df.DATE)
    i1 = findfirst(==(fine), df.DATE)
    i0 === nothing && error("Data di inizio $inizio non presente nel file di input")
    i1 === nothing && error("Data di fine $fine non presente nel file di input")
    righe = i0:i1
    date = df.DATE[righe]

    passi = unique(diff(date))
    length(passi) == 1 ||
        error("Passo temporale non costante tra $inizio e $fine: $passi")
    dt_s = Dates.value(Millisecond(only(passi))) ÷ 1000
    tempo_s = [Dates.value(Millisecond(d - inizio)) ÷ 1000 for d in date]

    id_di = Dict(nome => p.id for (nome, p) in SOTTOBACINI)
    cumulata(id) = Float64.(df[righe, colonna(id)])

    portate = Matrix{Float64}(undef, length(righe), length(SOTTOBACINI))
    for (j, (_, p)) in enumerate(SOTTOBACINI)
        q = cumulata(p.id)
        for s in p.sottrai                       # sottrazioni da sinistra a destra
            q = q .- cumulata(id_di[s])
        end
        q = q ./ p.div
        portate[:, j] = [x < 0.0 ? 0.0 : x for x in q]   # niente portate negative
    end

    return Idrogrammi(String(nome_evento), date, tempo_s, dt_s,
                      first.(SOTTOBACINI), [p.id for (_, p) in SOTTOBACINI], portate)
end

# ---------------------------------------------------------------------
# SALVATAGGIO NetCDF (per il post-processing)
# ---------------------------------------------------------------------

"""
    salva_netcdf(path, idro::Idrogrammi)

Salva gli idrogrammi in NetCDF (sovrascrive `path`). Contenuto:
- dimensioni `time` e `affluente`;
- `time(time)`: secondi dall'inizio dell'evento (attributo `units` in convenzione CF,
  quindi letto come data da xarray / NCDatasets);
- `portata(time, affluente)` [m3 s-1], Float64, valori identici a `idro.portate`
  (in Python/xarray le dimensioni appaiono come `(affluente, time)`);
- `nome_affluente(affluente)`, `basin_id(affluente)`.
"""
function salva_netcdf(path::AbstractString, idro::Idrogrammi)
    mkpath(dirname(abspath(path)))
    isfile(path) && rm(path)
    origine = Dates.format(first(idro.date), "yyyy-mm-dd HH:MM:SS")
    NCDataset(path, "c") do ds
        ds.attrib["title"]       = "Idrogrammi degli interbacini del Brenta - evento $(idro.evento)"
        ds.attrib["evento"]      = idro.evento
        ds.attrib["source"]      = "main_idrogrammi.jl da $(basename(FILE_INPUT))"
        ds.attrib["time_step_s"] = idro.dt_s
        ds.attrib["history"]     = "Creato il $(Dates.format(now(), "yyyy-mm-dd HH:MM:SS"))"
        ds.attrib["Conventions"] = "CF-1.8"

        defDim(ds, "time", length(idro.tempo_s))
        defDim(ds, "affluente", length(idro.nomi))

        defVar(ds, "time", idro.tempo_s, ("time",), attrib = [
            "units" => "seconds since $origine",
            "calendar" => "proleptic_gregorian",
            "long_name" => "tempo dall'inizio dell'evento",
        ])
        defVar(ds, "nome_affluente", idro.nomi, ("affluente",), attrib = [
            "long_name" => "nome dell'affluente (da monte a valle)",
        ])
        defVar(ds, "basin_id", idro.id_bacino, ("affluente",), attrib = [
            "long_name" => "BASIN_ID del bacino cumulato in $(basename(FILE_INPUT))",
        ])
        defVar(ds, "portata", idro.portate, ("time", "affluente"), attrib = [
            "units" => "m3 s-1",
            "long_name" => "portata dell'interbacino (negativi posti a 0)",
        ])
    end
    return path
end

# ---------------------------------------------------------------------
# ESECUZIONE DA TERMINALE
# ---------------------------------------------------------------------

if abspath(PROGRAM_FILE) == @__FILE__
    idro = genera_idrogrammi()
    show(stdout, MIME"text/plain"(), idro); println()
    file_nc = isempty(ARGS) ? joinpath(DIR_OUTPUT, "idrogrammi_$(idro.evento).nc") : ARGS[1]
    salva_netcdf(file_nc, idro)
    println("Salvato: ", file_nc)
end
