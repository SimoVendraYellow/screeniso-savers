# ScreenISO Savers

Catalogo dei salvaschermi della community di ScreenISO, l'app menu bar di Yellow Tech (`mbilo126/screen-iso`). Ogni cartella `savers/<slug>/` è un salvaschermo scritto da un collega, in Objective-C. Dopo il merge su `main` la CI lo compila, ne pubblica una release e aggiorna `catalog.json` sul branch `catalog`, che il pannello di ScreenISO legge per mostrarlo con il nome dell'autore.

Il tuo compito tipico qui: un collega ti chiede di creare o aggiornare il suo salvaschermo. Segui il flusso sotto passo per passo.

## Regole che non si discutono

- Una pull request cambia una sola cartella `savers/<slug>/` e nient'altro. `tools/`, `template/`, `tests/`, `.github/` e i documenti li cambia solo chi mantiene il repository: la CI rifiuta la PR di un collega che li tocca.
- Mai cambiare `author` di un salvaschermo esistente, mai modificare il salvaschermo di un altro autore.
- `make install` scrive in `~/Library/Screen Savers` del collega: eseguilo solo se te lo chiede.
- Non scrivere `Info.plist`: lo genera la build da `saver.json`.
- Non provare ad aggirare un rifiuto di `make check` (stringhe costruite a runtime, KVC, puntatori a funzione): se una cosa è vietata, il salvaschermo la fa in un altro modo o non la fa. Chi approva le PR legge il codice.

## Prerequisiti

Controllali prima di iniziare e dì al collega cosa manca:

- Command Line Tools: `xcode-select -p` deve rispondere. Se manca: `xcode-select --install` (lo installa lui, apre una finestra).
- `gh` autenticato: `gh auth status`. Serve per l'autore (`make new` legge il login) e per aprire la PR.
- `ffmpeg`, facoltativo: senza, `make preview` produce le immagini ma non il video (`brew install ffmpeg`).

## Creare un salvaschermo

1. Parti da `main` aggiornato: `git checkout main && git pull`. Su un fork: `git fetch upstream && git merge --ff-only upstream/main`.
2. Concorda con il collega lo **slug** e il **nome**. Lo slug è il nome della cartella: da 3 a 32 caratteri, minuscole, cifre e trattini singoli, inizia con una lettera (`onde-marine`). Non si cambia più: è nel nome del bundle e delle classi. Il nome è quello mostrato nel pannello e nelle Impostazioni di Sistema, al massimo 40 caratteri.
3. `git checkout -b saver/<slug>`
4. `make new SLUG=<slug> NAME="<nome>"`. Crea `savers/<slug>/` dal template con l'autore preso da `git config user.name` e dal login di `gh`. Se mancano: `AUTHOR="Nome Cognome" GITHUB=<login>`.
5. Scrivi il salvaschermo in `savers/<slug>/SI<Pascal>View.m` (lo slug in PascalCase: `onde-marine` diventa `SIOndeMarineView`), partendo dal template, che rispetta già tutte le regole tecniche sotto. Aggiorna `summary` in `saver.json`: una frase, al massimo 140 caratteri.
6. `make check SLUG=<slug>`: controlla manifest, file e sorgenti, compila, poi controlla il binario. Non esegue il codice. Correggi finché passa.
7. `make preview SLUG=<slug>`: ripete il controllo, poi esegue il salvaschermo fuori dallo schermo e scrive `build/<slug>/renders/full-1.png`, `full-2.png`, `preview.png`, `portrait.png` e il video `build/<slug>/<slug>.mp4`. Apri le immagini e mostrale al collega, poi itera sulle sue richieste. Il video è l'anteprima che il pannello mostra al passaggio del puntatore: `posterTime` in `saver.json` è il secondo usato come copertina (da 0 a 11).
8. Solo se il collega vuole provarlo davvero: `make install SLUG=<slug>`, poi lo sceglie nelle Impostazioni di Sistema (su macOS 26 in Sfondo, "Salvaschermo...") o dal pannello di ScreenISO.
9. Commit atomico in inglese, Conventional Commits: `feat(<slug>): add <nome> screen saver`.
10. Push e PR verso `mbilo126/screeniso-savers`, base `main`. Prima chiedi conferma al collega: il branch e la PR sono pubblici.
    - con permesso di scrittura sul repository (`gh repo view mbilo126/screeniso-savers --json viewerPermission`): `git push -u origin saver/<slug>`;
    - senza: `gh repo fork mbilo126/screeniso-savers --remote --remote-name origin` (il remote originale diventa `upstream`), poi `git push -u origin saver/<slug>`.
    - Poi `gh pr create --repo mbilo126/screeniso-savers --base main --title "feat(<slug>): add <nome> screen saver"` con una descrizione breve: cosa mostra, quanta CPU ha misurato `make soak` se l'hai eseguito.
11. Dì al collega cosa succede dopo: la CI rifà i controlli e allega immagini e video alla PR, Michele la rivede e fa il merge, poi la release viene pubblicata e il salvaschermo compare nel pannello di ScreenISO.

## Aggiornare un salvaschermo

Come sopra, su un branch `saver/<slug>` da `main` aggiornato, senza `make new`. Alza `version` in `saver.json`: patch per una correzione (`1.0.1`), minor per un cambiamento visibile (`1.1.0`). La CI rifiuta una versione uguale o più bassa di quella su `main`. Solo l'autore, o il proprietario del repository, può aggiornare un salvaschermo.

## Regole tecniche e perché

Un salvaschermo gira dentro `legacyScreenSaver`, il processo di macOS che carica tutti i `.saver` installati. Quel processo può leggere tutto il disco, ha accesso alla rete e carica bundle firmati da chiunque. Un salvaschermo deve quindi limitarsi a disegnare. Le regole sono in `tools/policy.txt` e vengono controllate sul binario compilato, non solo sul sorgente.

- **Nomi.** Classe principale `SI<Pascal>View`, sottoclasse di `ScreenSaverView`. Ogni altra classe inizia con `SI<Pascal>`. Niente categorie su classi di sistema. Tutti i salvaschermi stanno nello stesso processo: due classi con lo stesso nome si scontrano.
- **File.** Solo `saver.json`, `.m`, `.h` nella cartella e immagini `png` o `jpg` in `Resources/`, al massimo 2 MB l'una e 5 MB in tutto. Le immagini si caricano con `[[NSBundle bundleForClass:[self class]] imageForResource:@"nome"]`.
- **Framework.** ScreenSaver, AppKit, Foundation, QuartzCore (Core Animation), CoreGraphics, CoreText. Header ammessi: quelli di questi framework più `math.h`, `stdlib.h`, `string.h`, `os/log.h`, `dispatch/dispatch.h`, `simd/simd.h` e pochi altri (`ALLOWED_SYSTEM_HEADERS` in `tools/saverpolicy.py`). Metal non è ammesso per ora: la CI non saprebbe disegnarne l'anteprima.
- **Vietato.** Rete, lettura e scrittura di file, altri processi e script, appunti, tastiera (`keyDown:` e monitor di eventi), cattura dello schermo, preferenze di altre app, lookup dinamico (`NSClassFromString`, `NSSelectorFromString`, `dlopen`, `dlsym`), assembly, codice eseguito al caricamento del bundle (`+load`, `__attribute__((constructor))`), notifiche verso altri processi. Il lookup dinamico è vietato perché nasconderebbe una chiamata vietata ai controlli.
- **Ciclo di vita.** Il template mostra lo schema da tenere:
  - i fotogrammi arrivano da un `NSTimer` proprio, al massimo 30 al secondo: su macOS 26 l'host chiama `animateOneFrame` a un ritmo inaffidabile;
  - le modifiche ai layer stanno dentro `[CATransaction setDisableActions:YES]`;
  - alla notifica distribuita `com.apple.screensaver.willstop` il salvaschermo ferma il timer e libera i layer: da macOS 14 l'host spesso non chiama `stopAnimation` e tiene in vita la vista;
  - `startAnimation` ricostruisce quello che `willstop` ha liberato;
  - timer e osservatori usano `__weak` verso la vista, altrimenti la vista non viene mai deallocata.
- **Cosa controlla l'harness** (`make preview`): che il salvaschermo disegni qualcosa e che l'immagine cambi nel tempo, a 1512x982, a 296x184 (anteprima nelle Impostazioni) e in verticale a 640x1136; che una vista di dimensione zero non vada in crash; che dopo `willstop` e dopo `stopAnimation` l'immagine smetta di cambiare e la CPU torni a zero; che ogni istanza venga deallocata.
- **CPU.** Il salvaschermo gira mentre l'utente è via e il Mac lavora per lui: deve costare poco. Il template usa lo 0,5% di un core su un MacBook Air M4 (`make soak SLUG=<slug>`, finestra a schermo per 30 secondi). La CI rifiuta oltre il 40% sul runner, che è più lento: è un tetto per i casi evidenti, non un obiettivo.
- **Anteprima nelle Impostazioni.** Il template scala tutto sulla dimensione della vista e non distingue l'anteprima. Se il salvaschermo deve disegnare diversamente in anteprima, deducilo dalla dimensione (sotto 400x300 punti) come fanno i salvaschermi di ScreenISO: l'host passa `isPreview` in modo inaffidabile.

## Comandi

| Comando | Cosa fa | Serve |
| --- | --- | --- |
| `make new SLUG=x NAME="..."` | crea `savers/x` dal template | python3 |
| `make build SLUG=x` | compila `build/x/ScreenISO-x.saver`, firma ad-hoc | Command Line Tools |
| `make check SLUG=x` | manifest, file, sorgenti, build, controllo del binario | Command Line Tools, python3 |
| `make preview SLUG=x` | `check`, poi harness, PNG e video | come sopra, `ffmpeg` per il video |
| `make soak SLUG=x` | CPU in una finestra a schermo per 30 secondi | come `check` |
| `make install SLUG=x` | `check`, poi copia in `~/Library/Screen Savers` | come `check` |
| `make test` | self-test degli strumenti | come `check` |
| `make lint` | shellcheck, sintassi Python, JSON, YAML | `shellcheck`, `ruby` per il YAML |

`python3` può essere quello dei Command Line Tools (3.9).

## Struttura

- `savers/<slug>/`: un salvaschermo per cartella.
- `template/`: il punto di partenza di `make new`, con `__PASCAL__`, `__NAME__` e l'autore da sostituire.
- `tools/policy.txt`: framework, simboli, classi, selettori, stringhe e istruzioni ammessi o vietati. Unica fonte delle regole sul binario.
- `tools/saverpolicy.py`: controlli su manifest, sorgenti e binario, `Info.plist`, voci del catalogo.
- `tools/pr_scope.py`: regole della PR (una cartella, autore, versione). La CI lo esegue dal branch base.
- `tools/harness/`: harness fuori dallo schermo, adattato da `Saver/Harness` di ScreenISO.
- `tools/publish.sh`: release e catalogo, eseguito dalla CI dopo il merge. `--dry-run` lo prova in locale senza GitHub.
- `tests/fixtures/`: salvaschermi sbagliati apposta, ognuno con il motivo atteso del rifiuto in `<slug>.expect`.

## Note per chi rivede le PR

- `make preview` esegue il codice del salvaschermo fuori da ogni sandbox. Su una PR altrui esegui prima `make check`, che non esegue niente, e leggi il sorgente; la CI esegue l'harness su un runner usa e getta.
- La CI usa gli strumenti del branch base: una modifica a `tools/` ha effetto solo dopo il merge.
