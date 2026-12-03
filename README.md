# ScreenISO Savers

Salvaschermi fatti dai colleghi di Yellow Tech per [ScreenISO](https://github.com/mbilo126/screen-iso), gratuiti, ognuno con il nome di chi l'ha fatto. Il pannello di ScreenISO legge il catalogo di questo repository, mostra l'anteprima e l'autore di ogni salvaschermo e lo installa con un clic.

## Farne uno

Serve Claude Code. Con ScreenISO aggiornato basta chiedergli "crea un salvaschermo per ScreenISO": ScreenISO installa una skill di Claude Code che lo porta in questo repository, e da qui `CLAUDE.md` gli dice tutto il resto, dalla prima bozza alla pull request.

A mano, dal clone del repository:

```sh
git checkout -b saver/onde-marine
make new SLUG=onde-marine NAME="Onde marine"
# scrivi savers/onde-marine/SIOndeMarineView.m
make check SLUG=onde-marine
make preview SLUG=onde-marine
```

`make preview` scrive le immagini in `build/onde-marine/renders/` e il video di anteprima in `build/onde-marine/onde-marine.mp4`. Poi si apre una pull request verso `main`, da un branch del repository o da un fork.

Servono:

- i Command Line Tools di Apple (`xcode-select --install`), che portano `clang` e `python3`;
- `gh` autenticato, per l'autore e per la pull request;
- `ffmpeg` per il video di anteprima (`brew install ffmpeg`), facoltativo in locale.

Xcode non serve.

## Cosa può fare un salvaschermo

Disegnare, e basta. Un salvaschermo gira dentro `legacyScreenSaver`, il processo di macOS che carica tutti i salvaschermi installati e che può leggere tutto il disco e andare in rete. Per questo i controlli guardano il binario compilato, oltre al sorgente:

- solo i framework ScreenSaver, AppKit, Foundation, QuartzCore, CoreGraphics e CoreText;
- niente rete, file, altri processi, appunti, tastiera, cattura dello schermo, lookup dinamico, assembly;
- ogni classe con il prefisso del salvaschermo e nessuna categoria, perché tutti i salvaschermi condividono lo stesso processo;
- il salvaschermo deve animarsi, fermarsi quando macOS lo chiude e restare leggero sulla CPU.

L'elenco completo, con il motivo di ogni regola, è in `tools/policy.txt`; le regole di ciclo di vita sono in `CLAUDE.md`.

## Come arriva nel pannello

1. **Pull request.** La CI (`.github/workflows/pr.yml`) usa gli strumenti del branch `main`, non quelli della PR. Controlla che la PR cambi una sola cartella, che l'autore nel manifest sia chi apre la PR e, per un aggiornamento, che la versione salga. Poi compila, controlla il binario, esegue l'harness, misura la CPU e allega immagini e video alla PR.
2. **Review.** Michele rivede il codice e fa il merge.
3. **Release.** Dopo il merge `.github/workflows/publish.yml` crea la release `<slug>-v<versione>` con lo zip del `.saver`, il video e la voce del catalogo (`entry.json`), poi aggiorna `catalog.json` sul branch `catalog`.
4. **Pannello.** ScreenISO legge `https://raw.githubusercontent.com/mbilo126/screeniso-savers/catalog/catalog.json`, scarica lo zip scelto e ne verifica lo SHA-256 prima di installarlo.

Il binario che finisce sui Mac lo compila solo la CI, dal sorgente approvato: nessuno carica un `.saver` già compilato.

## Il catalogo

```json
{
  "schemaVersion": 1,
  "generatedAt": "2026-12-02T10:00:00.000Z",
  "savers": [
    {
      "id": "onde-marine",
      "name": "Onde marine",
      "summary": "Una frase, al massimo 140 caratteri.",
      "author": { "name": "Nome Cognome", "github": "login" },
      "version": "1.0.0",
      "bundleName": "ScreenISO-onde-marine",
      "bundleIdentifier": "it.yellowtech.screeniso.community.onde-marine",
      "archiveURL": "https://github.com/mbilo126/screeniso-savers/releases/download/onde-marine-v1.0.0/ScreenISO-onde-marine.zip",
      "archiveSHA256": "<sha256 dello zip>",
      "previewURL": "https://github.com/mbilo126/screeniso-savers/releases/download/onde-marine-v1.0.0/onde-marine.mp4",
      "posterTime": 2,
      "publishedAt": "2026-12-01T09:00:00.000Z",
      "updatedAt": "2026-12-02T10:00:00.000Z"
    }
  ]
}
```

Le voci sono ordinate per `id`. `publishedAt` è la data della prima release del salvaschermo, `updatedAt` quella della versione corrente. Orari in UTC, ISO 8601 con i millisecondi. Lo zip contiene `ScreenISO-<slug>.saver`, firmato ad-hoc: la firma garantisce l'integrità del bundle, non chi l'ha prodotto. L'`Info.plist` del bundle porta anche `ScreenISOAuthorName` e `ScreenISOAuthorGitHub`.

## Comandi

```sh
make new SLUG=x NAME="..."   # crea savers/x dal template
make build SLUG=x            # build/x/ScreenISO-x.saver
make check SLUG=x            # manifest, sorgenti, build, controllo del binario
make preview SLUG=x          # check, harness, PNG e video
make soak SLUG=x             # CPU in una finestra a schermo per 30 secondi
make install SLUG=x          # check, poi copia in ~/Library/Screen Savers
make test                    # self-test degli strumenti
make lint                    # shellcheck, Python, JSON, YAML
```

`make test` verifica che il template passi ogni controllo, che ogni salvaschermo in `tests/fixtures` venga rifiutato per il motivo atteso e che il controllo del binario trovi quello che le regole sul sorgente non vedono. Scrive solo in `build/selftest` e non installa niente. L'unico effetto fuori dalla cartella è la notifica `com.apple.screensaver.willstop` inviata dall'harness, la stessa che macOS invia a ogni fine del salvaschermo: senza un salvaschermo in corso nessuno la usa.

`./tools/publish.sh --dry-run` prova release e catalogo senza chiamare GitHub: lascia zip, video e `catalog.json` in `build/publish`.

## Configurazione su GitHub

Impostata il 2 dicembre 2026 sul repository `mbilo126/screeniso-savers`, pubblico:

- **Protezione di `main`**: pull request obbligatoria con almeno un'approvazione (un nuovo push la annulla), check obbligatorio `saver` (il job di `pr.yml`) su un branch aggiornato rispetto a `main`, niente force push né cancellazione. Gli amministratori non sono vincolati: chi mantiene il repository può cambiare `tools/` o fare il merge delle proprie PR senza una seconda persona. Il branch `catalog` resta senza protezione: lo scrive `publish.yml` con il token del workflow.
- **Review**: `.github/CODEOWNERS` assegna ogni pull request a `@mbilo126`, che riceve la richiesta di review anche per mail.
- **Actions, Workflow permissions**: `publish.yml` dichiara `contents: write` e il token del workflow può scrivere.
- **Actions, fork pull request workflows**: chi contribuisce per la prima volta da un fork aspetta un'approvazione prima che il suo codice giri sul runner.
- I colleghi possono essere aggiunti come collaboratori con permesso di scrittura, così aprono la PR da un branch del repository invece che da un fork. Un collaboratore può cambiare anche `tools/` in una PR: resta la review.

## Limiti noti

- **Il filtro non è una sandbox.** Le regole intercettano le API pericolose note e i modi ovvi di nasconderle, ma un codice scritto per eluderle può riuscirci. Il controllo finale è la review di chi fa il merge.
- **CPU sul runner.** Sul runner `macos-15` di GitHub il template usa lo 0,66% di un core, con un picco dello 0,84% (finestra 1024x768, 20 secondi); in locale lo 0,5%. Il tetto del 40% è quindi molto largo: ferma solo i casi evidenti e si può abbassare dopo le prime PR vere.
- **Workflow.** Provati su GitHub il 2 dicembre 2026 con due salvaschermi di prova. Il primo è stato accettato da `pr.yml`; dopo il merge `publish.yml` ha pubblicato la release e il catalogo, e ScreenISO l'ha installato e caricato. Il secondo, con una chiamata a `NSURLSession`, è stato rifiutato da `pr.yml` per l'uso della rete su entrambe le architetture, e la PR è rimasta bloccata. Entrambi sono stati poi rimossi. Non è ancora stata provata una PR da un fork.
- **Harness.** Disegna con `renderInContext` di Core Animation, come gli harness di ScreenISO: non vede Metal, che per questo non è ammesso, né le animazioni implicite di Core Animation, che il template non usa.

## Licenza

MIT, vedi [`LICENSE`](LICENSE).
