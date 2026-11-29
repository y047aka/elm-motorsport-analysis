# A2UI

`timeline.catalog.json` is the A2UI v1.0 catalog of the timeline column: the components `backend`'s `Round.TimelineFeed` writes into a round's `_timeline.jsonl` and `app`'s `TimelineFeed.Catalog` reads back.
`Round.TestTimelineCatalog` holds what the backend writes, and the kept rounds' files, to it.

A change to a component or a property is a new catalog, and takes a new `catalogId` (and `$id`, which is the same string): the backend writes it into every surface, and the app refuses a surface under any id but its own.

The catalog's `$ref`s into `common_types.json` name the A2UI specification's common types, as the spec requires; no copy of that file is kept here, and `Round.TestTimelineCatalog` resolves the three the catalog names against its own definitions of them.
