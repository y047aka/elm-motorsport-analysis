# What writes the sources nobody edits: the manufacturer table, the calendar of
# rounds, the class table every season ran, the geometry fixtures the package's tests read, the two kept rounds'
# timeline files as the app's tests read them, the race one of those tests reads at
# a lap, the benchmark fixtures, and the copy of the pinned circuit bytes the app
# serves. A line belongs here rather than in `flake.nix` when it is about a file the
# build generates.
{ circuitData }:

let
  # elm-codegen 0.6 writes a long string as a block string without escaping anything in it.
  # A file holding `"""` then comes out as a module that does not compile.
  # A backslash is no safer: Elm reads escapes inside a block string too, so `\u00e3` fails the compile and `\"` or `\\` passes on bytes the file does not hold.
  blockStringBytes = label: path:
    let
      content = builtins.readFile path;
    in
    if builtins.replaceStrings [ "\"\"\"" ] [ "" ] content != content then
      builtins.throw "${label} holds \"\"\", which no block string can hold"
    else if builtins.replaceStrings [ "\\" ] [ "" ] content != content then
      builtins.throw "${label} holds a backslash, which Elm would read as an escape inside a block string"
    else
      content;

  # The package's tests read the same pinned bytes the app serves, and they
  # read them off the input rather than off `app/static/`: a stale copy in
  # the working tree is then not what a test passes on.
  servedFiles = dir: extension:
    let
      names =
        builtins.filter
          (name: builtins.match ".*\\.${extension}" name != null)
          (builtins.attrNames (builtins.readDir dir));
    in
    if names == [ ] then
      builtins.throw "${dir} holds no .${extension} file"
    else
      builtins.listToAttrs (map (name: { name = name; value = blockStringBytes "${dir}/${name}" (dir + "/${name}"); }) names);

  testFixtureFlags =
    builtins.toFile "test-fixtures.json" (builtins.toJSON {
      geometry = servedFiles (circuitData + "/geometry") "geojson";
      maps = servedFiles (circuitData + "/specs") "json";
    });

  # A round's two export files, named `<season>/<id>`.
  roundFiles = round:
    let
      dir = ../app/static/wec;

      # The label is a string: interpolating a path into one copies it, which is
      # the error a missing round would otherwise report.
      read = kind: name:
        let
          label = "app/static/wec/${name}";
          path = dir + "/${name}";
        in
        if builtins.pathExists path then
          blockStringBytes label path
        else
          builtins.throw "${label} is not there, and ${round} is not a round a checkout keeps. A run writes the ${kind} out:\n\n    nix run .#cli-export -- --export-only ${round}\n";
    in
    {
      inherit round;
      summary = read "summary" "${round}.json";
      laps = read "laps" "${round}_laps.jsonl";
    };

  # The two kept rounds' own timeline files, which the app's test reads back through
  # the decoder that draws the column: the loop between what `Round.TimelineFeed`
  # writes and what `TimelineFeed.Catalog` reads is then closed on the served bytes.
  servedFeedFlags =
    let
      read = round:
        let
          label = "app/static/wec/${round}_timeline.jsonl";
          path = ../app/static/wec + "/${round}_timeline.jsonl";
        in
        if builtins.pathExists path then
          blockStringBytes label path
        else
          builtins.throw "${label} is not there, and ${round} is not a round a checkout keeps. A run writes the timeline out:\n\n    nix run .#cli-export -- --export-only ${round}\n";
    in
    builtins.toFile "served-feed.json" (builtins.toJSON {
      "2025/le_mans_24h" = read "2025/le_mans_24h";
      "2025/cota_6h" = read "2025/cota_6h";
    });

  # The rounds the app's tests read a race out of: the summary and the laps up to the lap they read.
  raceFixtureFlags =
    builtins.toFile "race-fixtures.json" (builtins.toJSON {
      rounds = [ (roundFiles "2025/le_mans_24h" // { lapCap = 181; }) ];
    });

  # 2025's COTA is the whole round `PerFrameBenchmark` reads half distance off,
  # and 2025's Le Mans is the field `assignPositions` costs the laps times. Both
  # are rounds a checkout keeps, so nothing has to be run before this reads.
  benchmarkFixtureFlags =
    builtins.toFile "benchmark-fixtures.json" (builtins.toJSON {
      perFrame = roundFiles "2025/cota_6h";
      positions = (roundFiles "2025/le_mans_24h") // { lapCap = 20; };
    });

in
rec {
  # The pinned bytes are not committed, so every command that reads them copies
  # them out of the input into `app/static/` first.
  syncCircuitData = ''
    mkdir -p app/static/geometry app/static/circuit-maps
    cp -f ${circuitData}/geometry/*.geojson app/static/geometry/
    for f in ${circuitData}/specs/*.json; do
      cp -f "$f" "app/static/circuit-maps/$(basename "$f")"
    done
  '';

  # `app/codegen`'s output is not committed, so every command that compiles the app writes it first; elm-codegen comes from `app/node_modules`.
  # elm-codegen 0.6 exits 0 when the generator itself does not compile, so the old output is removed first: a broken generator then fails the app's compile by module name instead of leaving last run's table in place.
  # One elm-codegen run costs about a second whatever its flags hold, so a command pays for the generators it runs, not for the bytes they read.
  generateElm = ''
    rm -rf app/generated
    (cd app && pnpm exec elm-codegen run --flags-from ../data/wec/manufacturers.json --output generated)
    (cd app && pnpm exec elm-codegen run codegen/Calendar.elm --flags-from ../data/wec/calendar.json --output generated)
    (cd app && pnpm exec elm-codegen run codegen/Classes.elm --flags-from ../data/wec/classes.json --output generated)
  '';

  # The fixtures are read by `.#test` alone: `app/elm.json`'s source directories are `src`, `../package/src` and `generated`, so no build reaches them, and `generateElm` reading a kept round's `_timeline.jsonl` would fail `.#build` over a round a checkout does not keep.
  # Both generators read the pinned input, so no caller runs `syncCircuitData` for them, and the helper modules are removed so a circuit dropped upstream leaves none behind.
  generateTestFixtures = ''
    rm -rf package/tests/Motorsport/TestHelpers/Survey package/tests/Motorsport/TestHelpers/Map app/tests/TestHelpers
    (cd app && pnpm exec elm-codegen run codegen/TestFixtures.elm --flags-from ${testFixtureFlags} --output ../package/tests)
    (cd app && pnpm exec elm-codegen run codegen/ServedFeed.elm --flags-from ${servedFeedFlags} --output ../app/tests)
    (cd app && pnpm exec elm-codegen run codegen/RaceFixture.elm --flags-from ${raceFixtureFlags} --output ../app/tests)
  '';

  # The benchmarks' fixtures are a round's own export bytes as Elm strings.
  # They are kept apart from `generateElm`, which every command that compiles the app
  # runs: the Le Mans laps alone are 25MB, and `.#test` has no use for them.
  generateBenchmarks = ''
    rm -rf package/benchmark/Fixture
    (cd app && pnpm exec elm-codegen run codegen/BenchmarkFixtures.elm --flags-from ${benchmarkFixtureFlags} --output ../package/benchmark)
  '';
}
