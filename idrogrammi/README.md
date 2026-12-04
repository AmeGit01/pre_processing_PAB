# Idrogrammi di input per BASEMENT – bacino del Brenta

Script Julia che preparano gli idrogrammi di ingresso del modello BASEMENT 2D del Brenta,
dai laghi di Caldonazzo e Levico fino a Grigno. Il dominio riceve 19 affluenti o interbacini.
Per ognuno gli script scrivono un file `<Nome>.csv` e un file `IC_*.txt` con la portata
iniziale da impostare.

Gli idrogrammi possono essere:

- **storici**: piena Vaia (ottobre–novembre 2018) e altre piene del 2018, estratti dalla
  serie oraria simulata `inputs/brentaVaia.csv`;
- **sintetici**: idrogrammi a scalini di portata crescente e idrogrammi fittizi con forma
  di Gumbel.

---

## Installazione ed esecuzione

Tutti gli script si lanciano **dalla cartella `idrogrammi/`**, perché usano percorsi
relativi a questa cartella, con l'ambiente definito in `Project.toml`.
Fa eccezione `main_idrogrammi.jl`, che ricava i percorsi dalla propria posizione e si può
lanciare da qualunque cartella.

```bash
cd idrogrammi
julia --project=. -e 'using Pkg; Pkg.instantiate()'   # solo la prima volta
julia --project=. src/<script>.jl
```

Pacchetti usati: CSV, DataFrames, Dates, OrderedCollections, Plots, Printf, Infiltrator,
NCDatasets (solo `main_idrogrammi.jl`).

---

## Struttura delle cartelle

```
idrogrammi/
├── Project.toml, Manifest.toml
├── src/                         script Julia (descritti sotto)
├── inputs/
│   └── brentaVaia.csv           portate orarie 2018 per sottobacino (colonne BASIN_ID_*)
├── idrogrammi_parziali/         idrogrammi cumulati sull'intero 2018 (intermedi, ignorati da git)
├── idrogrammi_con_date/         idrogrammi delle piene 2018 con colonna data (consultazione)
├── idrogrammi_fittizzi/         output di crea_idrogrammi_fittizzi.jl
├── basement_input/              FILE PER BASEMENT
│   ├── originali_Vaia/          piena Vaia, 28/10/2018 00:00 – 02/11/2018 19:00
│   ├── portata_doppia/          piena Vaia con portate ×2 (vedi nota sotto)
│   ├── piena_gennaio/           piene 2018 individuate automaticamente
│   ├── piena_aprile/
│   ├── piena_novembre/
│   ├── scalini_20/              20 scalini da 10 h
│   ├── scalini_40/              40 scalini da 10 h
│   └── scalini_40_20h/          40 scalini da 20 h
├── outputs/                     idrogrammi in NetCDF prodotti da main_idrogrammi.jl
└── immagini/                    grafici, una sottocartella per serie (ignorati da git)
```

### Formato dei file

| File | Contenuto |
|---|---|
| `basement_input/*/<Nome>.csv` | Senza intestazione: `tempo [s],portata [m³/s]`. Il tempo parte da 0. È il formato letto da BASEMENT. |
| `basement_input/*/IC_*.txt` | Una riga per affluente, `<Nome>.csv: <portata iniziale>` in m³/s con 3 decimali. È il valore iniziale da impostare per ogni ingresso. |
| `idrogrammi_con_date/*/<Nome>.csv` | Con intestazione: `Tempo_s,Portata,Data`. |
| `idrogrammi_parziali/<nome>.csv` | Con intestazione: `Tempo_s,Portata`. Il tempo è contato dal 01/01/2018 00:00. |

### I 19 affluenti

Da monte a valle. Ogni affluente corrisponde a un bacino cumulato `BASIN_ID_*` di
`brentaVaia.csv`. La portata immessa in BASEMENT è quella dell'**interbacino**: la portata
cumulata del bacino meno quella cumulata dei bacini immediatamente a monte. I valori
negativi sono posti a 0.

| Affluente | BASIN_ID | Si sottrae | Note |
|---|---|---|---|
| Caldonazzo | 1703 | – | lago |
| Levico | 1704 | – | lago |
| Centa | 1455 | Caldonazzo | |
| Brenta1 | 1341 | Centa, Levico | |
| Brenta2 | 1323 | Brenta1 | |
| Brenta3 | 1010 | Brenta2 | portata divisa per 3 |
| BrentaVecchio1 | 843 | – | |
| BrentaVecchio2 | 742 | – | |
| BrentaVecchio3 | 796 | BrentaVecchio2, BrentaVecchio1 | |
| BrentaVecchio4 | 765 | BrentaVecchio3 | |
| BrentaNuovo | 783 | BrentaVecchio4, Brenta3 | |
| Moggio | 803 | BrentaNuovo | |
| Ceggio | 898 | Moggio | |
| Maso | 894 | Ceggio | |
| Chieppena | 889 | Maso | |
| Brenta4 | 1056 | Chieppena | |
| Brenta5 | 1176 | Brenta4 | |
| Brenta6 | 1301 | Brenta5 | |
| Grigno | 1319 | Brenta6 | chiusura del dominio |

Questa tabella è definita in tre punti, e le tre versioni vanno tenute allineate:

- `SOTTOBACINI` in `IdrogrammiUtils.jl`;
- `SOTTOBACINI` in `main_idrogrammi.jl`;
- le sottrazioni scritte a mano in `plot_idrogrammi.jl`.

---

## Flussi di lavoro

```
                       inputs/brentaVaia.csv
                ┌──────────────┼─────────────────────────┐
                ▼              ▼                         ▼
     estrai_idrogrammi.jl   cerca_piene.jl     crea_idrogrammi_piene.jl
                │          (analisi, grafici)            │
                ▼                                        ▼
       idrogrammi_parziali/                 basement_input/piena_<mese>/
                │                           idrogrammi_con_date/piena_<mese>/
                ▼
       plot_idrogrammi.jl ──► piena Vaia ──► basement_input/originali_Vaia/
                                                     │
                                                     ▼
                                     crea_idrogrammi_scalini.jl
                                                     │
                                                     ▼
                                     basement_input/scalini*/

       crea_idrogrammi_fittizzi.jl (indipendente) ──► idrogrammi_fittizzi/

       main_idrogrammi.jl (un solo passaggio, prima della simulazione)
           inputs/brentaVaia.csv ──► struttura Idrogrammi in memoria ──► simulazione
                                 └──► outputs/idrogrammi_<evento>.nc
```

---

## Script

### `main_idrogrammi.jl`: idrogrammi per la simulazione, in un solo passaggio (consigliato)

```bash
julia --project=. src/main_idrogrammi.jl                  # -> outputs/idrogrammi_Vaia.nc
julia --project=. src/main_idrogrammi.jl <file.nc>        # -> altro file NetCDF
```

Fa in un colpo solo quello che fanno `estrai_idrogrammi.jl` + `plot_idrogrammi.jl`, senza
file intermedi. È pensato per girare **subito prima della simulazione**, chiamato dalla
stessa funzione dell'app che poi lancia il modello (1D in Julia o BASEMENT).

- **Passo temporale**: quello dei dati in input, senza ricampionamento e senza limite di
  righe. Deve essere costante nella finestra dell'evento, altrimenti lo script si ferma con
  un errore. `brentaVaia.csv` attuale è orario, quindi per Vaia si ottengono 140 istanti; con
  un input a 15 minuti se ne otterrebbero 557.
- **Finestra**: da `inizio` a `fine` inclusi. Entrambe le date devono esistere nel file.
  Default: `2018-10-28 00:00` – `2018-11-02 19:00`, `nome_evento = "Vaia"`.
- Usa CSV, DataFrames, Dates e NCDatasets (niente Plots, niente Infiltrator).

Funzioni disponibili dopo `include("src/main_idrogrammi.jl")`:

| Funzione | Cosa fa |
|---|---|
| `genera_idrogrammi(input = FILE_INPUT; inizio, fine, nome_evento)` | Calcola gli idrogrammi **solo in memoria** (nessuna scrittura su disco) e restituisce una struttura `Idrogrammi`. `input` è il percorso del CSV o un `DataFrame` già letto con `carica_dati`. |
| `salva_netcdf(path, idro)` | Salva gli idrogrammi in NetCDF (lo fa lo script quando è lanciato da terminale). |

**Struttura `Idrogrammi`** (da passare direttamente alla funzione successiva):

| Campo | Tipo | Contenuto |
|---|---|---|
| `evento` | `String` | nome dell'evento |
| `date` | `Vector{DateTime}` | istanti dei dati |
| `tempo_s` | `Vector{Int}` | secondi dall'inizio dell'evento |
| `dt_s` | `Int` | passo temporale [s] |
| `nomi` | `Vector{String}` | i 19 affluenti, da monte a valle (ordine della tabella sopra) |
| `id_bacino` | `Vector{Int}` | BASIN_ID cumulato di ogni affluente |
| `portate` | `Matrix{Float64}` | portate [m³/s], righe = istanti, colonne = affluenti |

Accesso rapido: `idro["Brenta1"]` (vettore delle portate, senza copia), `idro[i, j]`,
`pairs(idro)` (coppie `nome => portate`), `length(idro)` (numero di affluenti).

```julia
include("src/main_idrogrammi.jl")
idro = genera_idrogrammi()                  # oppure genera_idrogrammi(; inizio=..., fine=...)
simula(idro)                                # funzione successiva del processo
```

**File NetCDF** (`outputs/idrogrammi_<evento>.nc`, per il post-processing):

| Variabile | Dimensioni | Contenuto |
|---|---|---|
| `time` | `time` | secondi dall'inizio, `units = "seconds since <inizio>"` (CF: letto come data da xarray/NCDatasets) |
| `portata` | `(time, affluente)` in Julia, `(affluente, time)` in Python | portate [m3 s-1], Float64, identiche a `idro.portate` |
| `nome_affluente` | `affluente` | nomi degli affluenti |
| `basin_id` | `affluente` | BASIN_ID cumulato |

Attributi globali: `evento`, `time_step_s`, `source`, `history`, `Conventions = CF-1.8`.

Note sul calcolo:

- Per ottenere gli stessi numeri alla cifra della vecchia pipeline, le sottrazioni sono
  fatte nello stesso ordine di `plot_idrogrammi.jl` e il filtro sui negativi è
  `x < 0 ? 0 : x` (non `max(x, 0)`, che trasformerebbe `-0.0` in `0.0`). Per questo non
  include `IdrogrammiUtils.jl`.
- Con input orario e valori di default le portate sono identiche (anche nel testo, `-0.0`
  compreso) a quelle di `basement_input/originali_Vaia/`.
- Non scrive i CSV per BASEMENT né i file di `idrogrammi_con_date/`, e non produce grafici.
- Stato dei lavori e passi successivi (integrazione nell'app): vedi
  [`NOTE_main_idrogrammi.md`](NOTE_main_idrogrammi.md).

### `estrai_idrogrammi.jl`: idrogrammi cumulati per l'intero 2018

```bash
julia --project=. src/estrai_idrogrammi.jl
```

- **Legge** `inputs/brentaVaia.csv`. Le date possono essere scritte sia come
  `yyyy-mm-dd` sia come `yyyy-mm-dd HH:MM:SS`.
- **Calcola** un idrogramma per ogni gruppo del dizionario `GRUPPI`, sommando le colonne
  `BASIN_ID_*` del gruppo. Nella versione attuale ogni gruppo contiene un solo bacino
  cumulato. Le sottrazioni tra bacini sono indicate nei commenti e vengono fatte dopo, in
  `plot_idrogrammi.jl`.
- **Scrive** in `idrogrammi_parziali/` un file per gruppo (ad esempio `lago_caldonazzo.csv`,
  `brenta_1.csv`), con le colonne `Tempo_s` e `Portata`.

### `plot_idrogrammi.jl`: idrogrammi della piena Vaia

```bash
julia --project=. src/plot_idrogrammi.jl
```

- **Legge** i 19 file di `idrogrammi_parziali/`, quindi va lanciato dopo
  `estrai_idrogrammi.jl`.
- **Taglia** la finestra Vaia, dal 28/10/2018 00:00 al 02/11/2018 19:00: 140 valori orari.
- **Calcola** le portate degli interbacini secondo la tabella degli affluenti.
- **Scrive** direttamente in `basement_input/` i 19 file `<Nome>.csv` e `IC_Vaia.txt`, e i
  grafici in `immagini/`. Gli idrogrammi Vaia attuali sono stati poi spostati a mano in
  `basement_input/originali_Vaia/`.

> ⚠️ Lo script contiene `@infiltrate` (pacchetto Infiltrator) all'inizio di `main()`, e
> quindi si ferma per il debug interattivo. Prima di usarlo come script normale togli
> quella riga, oppure scrivi `@infiltrate false`.
> In fondo al file c'è un blocco di prova commentato (`#= … =#`).

### `IdrogrammiUtils.jl`: funzioni condivise

Non si esegue da solo: lo includono `cerca_piene.jl` e `crea_idrogrammi_piene.jl` con
`include(joinpath(@__DIR__, "IdrogrammiUtils.jl"))`. Contiene:

- `carica_dati(path)`: legge `brentaVaia.csv`, converte le date e ordina le righe per data;
- `trova_picchi(q)`: picchi indipendenti sopra soglia (vedi sotto);
- `finestra_evento(q, ip)`: righe di inizio e fine dell'evento con colmo in `ip`;
- `interbacini(df, righe)`: portate dei 19 interbacini, calcolate dalla tabella `SOTTOBACINI`;
- i parametri del metodo:

| Parametro | Valore | Significato |
|---|---|---|
| `ID_CHIUSURA` | 1319 | sezione usata per cercare le piene (Grigno, cumulata) |
| `Q_SOGLIA` | 35 m³/s | soglia minima del picco (la mediana annua è circa 10.5 m³/s) |
| `SEPARAZIONE_H` | 72 h | distanza minima tra due picchi indipendenti |
| `FINESTRA_PRE_H` | 72 h | intervallo prima del picco in cui si cerca l'inizio dell'evento |
| `FINESTRA_POST_H` | 120 h | durata massima della coda |
| `FRAZ_CODA` | 0.2 | l'evento finisce quando Q ≤ Q_inizio + 0.2·(Q_picco − Q_inizio) |

### `cerca_piene.jl`: individuazione delle piene 2018

```bash
julia --project=. src/cerca_piene.jl
```

Cerca le piene del 2018 alla chiusura del dominio con il metodo *peak over threshold* con
declustering:

1. trova i massimi locali con Q > `Q_SOGLIA`;
2. tiene i picchi distanti almeno `SEPARAZIONE_H` ore l'uno dall'altro; se due picchi sono
   più vicini, tiene il maggiore;
3. fissa l'inizio dell'evento nel minimo di Q nelle `FINESTRA_PRE_H` ore prima del picco, e
   la fine con il criterio `FRAZ_CODA`.

**Output**: una tabella riassuntiva a schermo, e in `immagini/piene_2018/` due grafici:
`piene_2018_anno.png` (la serie dell'anno con le piene evidenziate) e
`piene_2018_eventi.png` (lo zoom di ogni piena su più sezioni). Serve a scegliere quali
piene esportare con `crea_idrogrammi_piene.jl`.

### `crea_idrogrammi_piene.jl`: input BASEMENT per le piene scelte

```bash
julia --project=. src/crea_idrogrammi_piene.jl
```

Fa in un solo passaggio quello che fanno `estrai_idrogrammi.jl` e `plot_idrogrammi.jl`,
senza file intermedi. Usa gli stessi criteri di `cerca_piene.jl`.

- Le piene da esportare sono elencate in `PIENE` come `data approssimativa del colmo =>
  nome cartella`. La data può sbagliare al massimo di ±36 h (`SEPARAZIONE_H/2`). Le piene
  attuali sono:
  - `piena_gennaio`: 09/01/2018;
  - `piena_aprile`: 12/04/2018;
  - `piena_novembre`: 05/11/2018.
- Ogni idrogramma è orario e ha al massimo `MAX_RIGHE = 140` righe. Se l'evento è più
  lungo, si taglia la coda; l'inizio e il colmo restano sempre.
- **Scrive**, per ogni piena:
  - `basement_input/piena_<mese>/<Nome>.csv` e `IC_piena_<mese>.txt`;
  - `idrogrammi_con_date/piena_<mese>/<Nome>.csv`;
  - `immagini/piena_<mese>/<Nome>.png`.

Per aggiungere una piena basta aggiungere una riga a `PIENE`.

### `crea_idrogrammi_scalini.jl`: idrogrammi a scalini

```bash
julia --project=. src/crea_idrogrammi_scalini.jl [cartella_output] [numero_scalini] [ore_scalino] [ore_primo]

julia --project=. src/crea_idrogrammi_scalini.jl                                         # -> basement_input/scalini_20/
julia --project=. src/crea_idrogrammi_scalini.jl basement_input/scalini_40 40            # -> basement_input/scalini_40/
julia --project=. src/crea_idrogrammi_scalini.jl basement_input/scalini_40_20h 40 20 21  # -> basement_input/scalini_40_20h/
```

Produce idrogrammi a portata crescente a gradini. Servono a far passare il modello per una
serie di stati quasi stazionari, fino a una portata totale di `QTotaleMax = 700 m³/s` a
Grigno.

- **Ripartizione tra gli affluenti.** Ogni affluente riceve una quota fissa della portata
  totale, proporzionale al suo massimo nella piena Vaia (`basement_input/originali_Vaia/`):

  ```
  Q_j(livello) = Qmax_Vaia_j / Σ Qmax_Vaia · QTotaleMax · frazione(livello)
  ```

  Così tutti gli affluenti arrivano allo stesso multiplo del proprio massimo Vaia
  (×3.063).
- **Livelli.** Il primo livello è l'1% di `QTotaleMax`. Seguono `N` scalini di uguale
  altezza `QTotaleMax/N` fino a `QTotaleMax`:
  - con N = 20: 1%, 5%, 10%, …, 100%;
  - con N = 40: 1%, 2.5%, 5%, …, 100%.
- **Tempi.** Per default:
  - Il primo livello dura fino a 37 800 s (10.5 h, `ore_primo`).
  - Ogni scalino dura 36 000 s (10 h, `ore_scalino`): una rampa lineare di 1 800 s e un
    tratto costante di 34 200 s.
  - Il salvataggio di BASEMENT ogni 36 000 s cade quindi a regime, 9 h dopo la fine della
    rampa e 30 min prima della rampa successiva.
  - Durata totale: circa 210 h con 20 scalini, circa 410 h con 40.
  - Con `ore_scalino = 20` e `ore_primo = 21` (`scalini_40_20h`) la rampa resta di 1 800 s
    e il tratto costante diventa di 70 200 s. La durata totale è circa 821 h. Con un
    salvataggio di BASEMENT ogni 72 000 s, ogni salvataggio cade 1 h prima della rampa
    successiva.
- **Scrive**:
  - in `<cartella_output>/` i 19 file `<Nome>.csv` e `IC_scalini.txt`;
  - in `immagini/<nome cartella output>/` un grafico per affluente, un grafico della
    portata cumulata alla fine di ognuno dei 4 tratti (`cumulata_tratto_<i>.png`) e il
    confronto dei 4 tratti (`cumulata_tratti.png`).

I 4 tratti usati per i grafici sono:

| Tratto | Affluenti che entrano | Q max cumulata |
|---|---|---|
| 1: laghi – Brenta3 | Caldonazzo, Levico, Centa, Brenta1–3 | 213.9 m³/s |
| 2: fino al Ceggio | BrentaVecchio1–4, BrentaNuovo, Moggio, Ceggio | 337.9 m³/s |
| 3: fino al Chieppena | Maso, Chieppena | 510.4 m³/s |
| 4: fino al Grigno | Brenta4–6, Grigno | 700.0 m³/s |

### `crea_idrogrammi_fittizzi.jl`: idrogrammi sintetici (Gumbel)

```bash
julia --project=. src/crea_idrogrammi_fittizzi.jl
```

Script di prova, precedente agli altri. Genera una piena sintetica di 24 h, con passo di
15 min (al massimo 140 valori), **solo per i 10 affluenti di monte**, da Caldonazzo a
BrentaNuovo:

- **laghi (Caldonazzo, Levico)**: rampa lineare dalla portata di base alla portata alta in
  3 h, poi portata costante;
- **altri affluenti**: portata di base più la somma di due curve di Gumbel
  `f(t) = 1/β · exp(−(t−μ)/β − exp(−(t−μ)/β))`, con picchi verso le 4 h e le 6.5 h,
  leggermente sfasati da monte a valle.

Scrive in `idrogrammi_fittizzi/` i file `<Nome>.csv` e `IC_<Nome>.csv`, che contengono il
primo e l'ultimo valore. I grafici vanno in `immagini/<Nome>_fittizio.pdf`. Un'altra
versione, più vecchia (18 h, passo 10 min), è commentata nel file.

---

## Note

- **`basement_input/portata_doppia/`** non è prodotta da nessuno script: i suoi idrogrammi
  sono quelli di `originali_Vaia/` con ogni portata moltiplicata per 2, e anche il suo
  `IC_Vaia.txt` è stato aggiornato di conseguenza.
- Gli idrogrammi storici e fittizi hanno al massimo **140 righe**: la piena Vaia è lunga
  140 ore, `crea_idrogrammi_piene.jl` ha `MAX_RIGHE = 140` e `crea_idrogrammi_fittizzi.jl`
  controlla lo stesso limite con un `@assert`. Gli idrogrammi a scalini non lo rispettano:
  hanno 42 righe con 20 scalini e 82 con 40.
- `immagini/` e `idrogrammi_parziali/` sono in `.gitignore`: si rigenerano con gli script.
