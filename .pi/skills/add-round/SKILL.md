---
name: add-round
description: "Add a race round's data end to end from a timing CSV and a few clues: file the CSV, register the round in the calendar, load and export it through the CLI, check the rows against the hand-written tables, and verify what the app draws. Use when asked to add, import, load, or a new race/round to the app, or when someone hands over a timing CSV for a round."
---

# Add a round

A round is a CSV, one entry in the calendar file saying it exists, and two stages of a CLI that moves it through SQLite into served files.
`AGENTS.md` and `backend/README.md` say what each part *is*; this says what to run and edit, in order, and what catches you when you skip a step.

The reader's clues are the CSV and its story: the season year, the race's name, its date, and which circuit it was run at.
Nothing downstream can derive the year — the feed's `HOUR` column is a time of day with no date behind it — so ask for anything missing before editing.

## 0. Name the round

A round id is `<circuit stem>_<duration>`: `fuji_6h`, `bahrain_8h`, `qatar_1812km`. The stem is the circuit's word (`bahrain_8h` and a future `bahrain_1812km` are both `bahrain`), and the suffixes are not a grammar.

If the circuit is new — its word is not in `Motorsport.Circuit`'s enum, or no geometry is served for it — the circuit joins upstream in `github:y047aka/circuit-maps-3d` first (its `docs/adding-a-circuit.md` holds the steps), and its geometry arrives here when the flake input next moves; come back after.

## 1. File the CSV

Put it at `data/wec/<season>/<id>.csv`. The name must answer to the calendar id exactly: the run fails any round whose CSV is missing and reports any CSV no round names.

The feed is `;`-separated with a BOM'd header row — compare against a kept file (`data/wec/2025/cota_6h.csv`) before loading; a differently-spelled publisher's export is a decoding failure, not a round with odd data.

## 2. Register the round in the calendar

- `data/wec/calendar.json` — add the round to its season's `rounds`, **in the order the season ran them**; a new year is a new season at the front of `seasons` (newest first is the whole of what makes a season current). A season opens when it has data. The keys are `id`, `date` (`YYYY-MM-DD` — validated by the read), `name` (the prose name, `"6 Hours of Fuji"`) and `circuit` (the circuit's word, which must be a case of `Motorsport.Circuit` — an unknown word fails the read), and a duplicate id fails it too.
- A genuinely new class grid (a category added, dropped, or moved in order) is a row of `data/wec/classes.json`, which `app/codegen` compiles into `Motorsport.Wec.Class`; a new era is that row plus an `Era` case, and a case the file gives no grid for fails the app's compile. A new season is nothing at all. A class name the era's grid does not list is not an error: the car reads as `none`.

## 3. Load and export

```bash
nix run .#cli-run                                    # every round on the calendar, both stages
nix run .#cli-load                                   # just the CSV → rows
nix run .#cli-export -- --export-only <season>/<id>  # just the files, out of rows already there
```

The flake names `--csv data/wec` and `--out app/static/wec` itself; `--database <jdbc url>` is what follows `--`. Both stages compute in `backend/.db/motorsport.sqlite` unless the flag or `DATABASE_URL` says otherwise.
A round that failed to load has no rows, fails the export too, and the rounds beside it are written either way — read the run's output rather than trusting the exit code alone.
A round no run has loaded is then a 404 at `/api` and unwritable at the export; `Round.loaded` is where both ask.

The export writes `app/static/wec/<season>/<id>.json` (summary, carries `track.circuit`), `_laps.jsonl` and `_timeline.jsonl`.
Nothing app-side is edited for a new round at a circuit the app already draws: the app compiles `data/wec/calendar.json` in, so a registered round is listed from the next build — a dev server already running lists it once restarted.

## 4. Read the rows back

The integrity checks the load answers with are read out of the rows it wrote; these next checks are against the tables no build checks a round against, and are worth querying after a first load of a new round:

```sql
SELECT DISTINCT manufacturer FROM entries;  -- against data/wec/manufacturers.json
```

- **A manufacturer the hand-written table has no row for stops nothing** — the car keeps the feed's name and takes a colour from its number, and no build fails. Add a row to `data/wec/manufacturers.json`.
- **A class no era ran is said by the load**, one line per car: `imola_6h: [car 10] class: 'LMGT3' is on no era's grid`. It reads `data/wec/classes.json`, the same file the app's grid is compiled from, and it names every era's classes rather than the round's own — which seasons an era covers is `Motorsport.Wec.Era`'s. A class that belongs to another era passes here and still reads as `none` app-side.
- **A Le Mans feed split other than fifteen mini-sectors** reads as `NoMiniSectors` (the load parses only the columns `Motorsport.MiniSector` names, so a split it does not name measures nothing) — check the mini-sector columns of a new-season Le Mans CSV before believing a round drawn without them.
- **Whether the circuit's timing lines still stand** in a new season's map is what the geometry upstream is re-laid against; a map that moved its lines takes a geometry re-lay, and a moved geometry takes every tracker baseline it draws.

## 5. Photographs and kept files

```bash
nix run .#car-images --season <year>   # fetches and registers static/car-images.json
```

**Only two rounds' export files are committed** — which ones, and why the rest are ignored, `AGENTS.md` says.
A new round's files stay ignored ; the dev server answers `/api` from `static/` only for what is written there, and 502s (or `/api`-404s) for the rest, which is quiet, not broken.
Promoting a round to kept is its own decision: un-ignore and commit its three files, and it joins the VRT — what the suite then insists of it, and how the shots land, is the `vrt` skill's.

If a change grew the summary with a key the drawing chooses by, re-export the kept rounds (`.#cli-export -- --export-only <season>/<id>`, repeated for each — `AGENTS.md` names which rounds a checkout keeps) or the VRT keeps drawing an old summary.

**A new round moves the top page's baseline even when nothing else is kept.** The top page lists every round the calendar has, so its snapshot (`top.spec.ts-snapshots/top-page.png`) differs the moment `data/wec/calendar.json` gains a round — a registered round is a VRT change whether or not its files are.

## 6. Verify

| Command | What it catches |
| --- | --- |
| `nix run .#flix-build && nix run .#flix-test` | the calendar file reads cleanly: `TestCalendarFile` fails a date that is no date, a circuit word nobody knows, and a duplicate id |
| `nix run .#cli-run` | the round loads and exports with the rest; the integrity checks answer out of the rows |
| `nix run .#serve-api` + `curl localhost:8080/api/wec/<season>/<id>.json` | the round is served, `track.circuit` names the word |
| `nix run .#test` | the app decodes the new feed — classes, eras, mini-sectors |
| `nix run .#test-vrt` | the top page lists the new round, so `top-page.png` needs a re-baseline on `nix run .#update-snapshots-ci` for any registered round — and for promoted or re-exported ones |

## Hazards

- **The load rebuilds every table off the CSV, and the timeline is counted at load, not at export** — `AGENTS.md` holds the hazard whole: a row corrected in SQL reaches the next export's summary and laps, the timeline not at all, and the next load takes the correction away. Correct `timeline_events` beside `laps`.
- **`--export-only` narrows the writing stage alone** and is repeated for more than one round; a name no calendar entry answers to fails the run *before* anything is written.
- **The calendar is knowledge, not data**: no column of the feed carries the year, and `seasons` is written down on purpose. Guessing a season from timestamps fabricates a fact the app will draw as history.
- **The stem must match the circuit's word.** A second round at a drawn circuit gives it one name and one drawing; a new stem quietly names a new circuit no enum, config, or geometry answers to.
- **An empty feed cell for a lap the publisher did not record is `0.000`**, and the index reads it as unrecorded — do not "fix" those to nulls or blanks.
- Nothing needs `.#tauri-build` for this; that command is the only one that writes every round on the calendar, for a bundle.
