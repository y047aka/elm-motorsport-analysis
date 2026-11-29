# A2UI

`timeline.catalog.json` is the A2UI v1.0 catalog of the timeline column: the components `backend`'s `Round.TimelineFeed` writes into a round's `_timeline.jsonl` and `app`'s `TimelineFeed.Catalog` reads back.
`Round.TestTimelineCatalog` holds what the backend writes, and the kept rounds' files, to it.

A change to a component or a property is a new catalog, and takes a new `catalogId` (and `$id`, which is the same string): the backend writes it into every surface, and the app refuses a surface under any id but its own.

`common_types.json` is the A2UI specification's own, which the catalog's `$ref`s name as the spec requires: fetched unchanged from `https://a2ui.org/specification/v1_0/common_types.json`, under the Apache License 2.0 of `github.com/google/A2UI`, whose text is `LICENSE-A2UI`.
