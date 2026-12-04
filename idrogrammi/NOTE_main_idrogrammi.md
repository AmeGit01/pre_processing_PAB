# `main_idrogrammi.jl`: stato dei lavori

Documento autonomo sul lavoro per unificare l'estrazione degli idrogrammi in un unico
script, da integrare in un'app che la esegue subito prima della simulazione.
Ultimo aggiornamento: 04/12/2026. Tutti i percorsi sono relativi alla cartella
`idrogrammi/`.

---

## Obiettivo

Prima di questo lavoro, gli idrogrammi della piena Vaia per BASEMENT si ottenevano in due
passaggi:

1. `src/estrai_idrogrammi.jl` legge `inputs/brentaVaia.csv` e scrive le portate cumulate
   per l'intero 2018 in `idrogrammi_parziali/`;
2. `src/plot_idrogrammi.jl` rilegge quei file, taglia la finestra Vaia, calcola gli
   interbacini e scrive `basement_input/<Nome>.csv` e `IC_Vaia.txt`.

L'estrazione e la simulazione (modello 1D in Julia o BASEMENT) saranno sequenziali e
chiamate da un'unica funzione di un'app. Servono quindi:

- un unico passaggio, senza file intermedi;
- un risultato **in memoria**, in una struttura comoda da passare alla funzione successiva;
- il **passo temporale dei dati in input**, che in futuro dovrebbe essere di 15 minuti,
  senza il limite di 140 righe di BASEMENT, che non vale per il modello in Julia;
- un file **NetCDF** in `outputs/` per il post-processing.

---

## Già svolto

### Fase 1 – Script unico che riproduce `originali_Vaia`

- Ho creato `src/main_idrogrammi.jl` con la stessa logica di estrai + plot: la tabella
  `SOTTOBACINI` con id cumulato, affluenti da sottrarre e divisore.
- Per avere numeri identici alla cifra:
  - le sottrazioni sono nello stesso ordine di `plot_idrogrammi.jl`;
  - il filtro sui negativi è `x < 0 ? 0 : x`, come nell'originale. `max(x, 0.0)`, usato
    in `IdrogrammiUtils.jl`, cambierebbe `-0.0` in `0.0`: per questo lo script non
    include `IdrogrammiUtils.jl`.
- Verifica: i file prodotti sono identici byte per byte a
  `basement_input/originali_Vaia/` (`diff -r` su una cartella temporanea).

### Fase 2 – Adattamento all'uso prima della simulazione

- **`genera_idrogrammi(input; inizio, fine, nome_evento)`**
  - calcola **solo in memoria**, senza scritture su disco;
  - restituisce una struttura `Idrogrammi` con i campi:
    - `evento`;
    - `date::Vector{DateTime}`;
    - `tempo_s::Vector{Int}`, i secondi dall'inizio;
    - `dt_s`, il passo [s];
    - `nomi`, i 19 affluenti da monte a valle;
    - `id_bacino`;
    - `portate::Matrix{Float64}`, con righe = istanti e colonne = affluenti;
  - accesso rapido:
    - `idro["Brenta1"]`, una vista senza copia;
    - `idro[i, j]`;
    - `pairs(idro)`;
    - `length(idro)`.
- **Passo temporale.** Prende tutte le righe dell'input tra `inizio` e `fine`, estremi
  inclusi. Non c'è più la griglia oraria fissa né un limite di righe. Controlli:
  - le date di inizio e di fine devono esistere nel file;
  - il passo deve essere costante nella finestra, altrimenti lo script si ferma con un
    errore che elenca i passi trovati.
- **`salva_netcdf(path, idro)`**
  - variabili:
    - `time`: secondi, con `units = "seconds since <inizio>"` secondo le convenzioni CF;
    - `portata(time, affluente)` in Float64, in m3 s-1;
    - `nome_affluente`;
    - `basin_id`;
  - attributi globali: `evento`, `time_step_s`, `source`, `history`, `Conventions`.
- **Esecuzione da terminale.** `julia --project=. src/main_idrogrammi.jl [file.nc]`
  calcola gli idrogrammi e salva `outputs/idrogrammi_Vaia.nc`.
- Ho creato la cartella `outputs/`, con un `.gitkeep` perché git la tenga anche vuota.
- `Project.toml` richiede ora anche **NCDatasets**: vedi "Ancora da svolgere", punto 1.

### Fase 3 – Pulizia e verifica completa

- Ho rimosso `scrivi_basement`: lo script non scrive più CSV per BASEMENT. Per i CSV di
  BASEMENT restano gli script storici e le cartelle già prodotte in `basement_input/`.
- NCDatasets è installato nell'ambiente del progetto (l'ha installato l'utente).
- Lo script lanciato da terminale produce `outputs/idrogrammi_Vaia.nc`: 140 istanti ogni
  3600 s, 19 affluenti.

### Verifiche (tutte superate)

Ho fatto i test con output in una cartella temporanea, a parte l'esecuzione reale in
`outputs/`:

1. **Input reale (orario), finestra Vaia.** La matrice è 140 × 19, con `dt_s = 3600`.
   Tempi e portate sono identici a quelli dei CSV di `basement_input/originali_Vaia/`,
   anche nella rappresentazione testuale, `-0.0` compreso.
2. **Accessi rapidi.** `idro["Grigno"]`, `idro[i, j]`, `pairs`, `length` funzionano; un
   nome inesistente dà `KeyError`.
3. **Round-trip NetCDF.** Rileggendo il file:
   - `portata` è Float64 e identica a `idro.portate`;
   - `time` viene letto come le date corrette, e i secondi grezzi coincidono con
     `tempo_s`;
   - nomi, `basin_id` e attributi coincidono;
   - la sovrascrittura del file funziona.
4. **Input sintetico a 15 minuti.** 557 istanti, `dt_s = 900`, ultimo istante a
   500 400 s. Le portate coincidono con il calcolo fatto a mano (ad esempio Brenta3) e
   anche il NetCDF fa un round-trip esatto.
5. **Errori attesi.** Lo script si ferma con un errore se:
   - la data di inizio o di fine non c'è nel file;
   - `inizio` è successivo a `fine`;
   - il passo non è costante (manca una riga).

### Documentazione

- `README.md`: aggiornati la sezione su `main_idrogrammi.jl` (struttura, funzioni, formato
  NetCDF), l'albero delle cartelle (`outputs/`), lo schema dei flussi di lavoro e l'elenco
  dei pacchetti.
- Questo documento.

### Non modificato

- Gli altri script.
- I dati in `inputs/` e `basement_input/`.
- Nessun commit git è stato fatto.

---

## Ancora da svolgere

1. **Commit**, dopo la revisione dell'utente, dei file: `src/main_idrogrammi.jl`,
   `README.md`, questo documento, `outputs/.gitkeep`, `Project.toml` e `Manifest.toml`
   aggiornati con NCDatasets. Da decidere se i file `.nc` in `outputs/` vanno messi in
   `.gitignore`: `outputs/idrogrammi_Vaia.nc` è stato generato e oggi verrebbe incluso nel
   commit.
2. **Integrazione nell'app.**
   - Scrivere la funzione unica: `idro = genera_idrogrammi(...)`, poi `simula(idro)`, poi,
     se serve, `salva_netcdf`.
   - Decidere se lo script resta un file da `include` o diventa un modulo Julia (`module
     Idrogrammi ... end`), per evitare conflitti di nomi: ad esempio `carica_dati` esiste
     anche in `IdrogrammiUtils.jl`, e `nomi` è un nome generico.
   - Verificare che il modello 1D accetti la struttura `Idrogrammi` così com'è
     (matrice istanti × affluenti, tempo in secondi), oppure scrivere un adattatore.
   - Decidere quali parametri mostrare all'utente: finestra dell'evento, file di input,
     nome dell'evento, percorso del NetCDF.
3. **Input a 15 minuti.** Il `brentaVaia.csv` attuale è orario. Quando arriverà il nuovo
   input a 15 minuti:
   - controllare che il formato delle date sia lo stesso (`yyyy-mm-dd` oppure
     `yyyy-mm-dd HH:MM:SS`);
   - controllare che i nomi delle colonne siano sempre `BASIN_ID_*`;
   - controllare che non manchino righe nella finestra dell'evento.
4. **Opzionale.**
   - Grafici come funzione separata, senza far dipendere il calcolo da Plots.
   - Una sola tabella `SOTTOBACINI` invece di tre (`IdrogrammiUtils.jl`,
     `main_idrogrammi.jl`, `plot_idrogrammi.jl`), tenendo conto del caso `-0.0`.
   - Trasformare la verifica qui sotto in un test automatico.

---

## Verifica rapida (da rifare dopo ogni modifica)

Con l'input orario attuale le portate devono coincidere con
`basement_input/originali_Vaia/`, e il NetCDF deve contenere esattamente gli stessi
valori:

```bash
cd idrogrammi
julia --project=. -e '
include("src/main_idrogrammi.jl"); using NCDatasets
idro = genera_idrogrammi()
for (n, q) in pairs(idro)
    r = CSV.read("basement_input/originali_Vaia/$n.csv", DataFrame, header=false)
    @assert r[:, 1] == idro.tempo_s && string.(r[:, 2]) == string.(q) n
end
f = salva_netcdf(tempname() * ".nc", idro)
NCDataset(f) do ds
    @assert ds["portata"][:, :] == idro.portate && ds["time"][:] == idro.date
end
println("OK")'
```
