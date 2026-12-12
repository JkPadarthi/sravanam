# Series → book → chapter

**Status:** backend executed and live on 2026-12-12 (commits `75ea444`, `656575a`,
`8b3d1f6c2a45`). Client book-grouping UI still to come.

**Decisions taken by Jk, 2026-12-11:**

1. **No cross-epic continuation.** Finishing Yuddha ends the Ramayanam; Svargarohana
   ends the Mahabharatam. Continue stays inside one series.
2. **The two standalone works are books, not series.** Bhagavad Gita and Srimad
   Bhagavatam became books of a single `Granthas` series (`sort_order` 900), each
   keeping its own cover. When Jk has listened and mapped where their chapters end,
   each can graduate to its own series — that is a two-line move of a book row.

## What actually shipped

| Layer | State |
|---|---|
| Schema | `books` table, `items.book_id` (migration `7a2c9e5b4f11`) |
| Data | 26 series → 3 series + 26 books; **372 items untouched by id**, 12 progress rows intact |
| Numbering | `items.index_no` renumbered series-wide (Bala 1–7, Ayodhya 8–14 … 42) so installed clients sort correctly (migration `8b3d1f6c2a45`) |
| Ingest | collection → book → chapter; a flat collection is one grantha; series covers only from collection-root art |
| API | `/catalog/series` (3 epics + `book_count`), `/catalog/series/{id}` (`items` kept, `books` added), `/catalog/books/{id}`, per-book covers, series-cover fallback to first book |
| Continue | chapter → next chapter → **next book** → stop at the end of the epic |

Verified on production: `series=3 books=26 items=372 null_book=0 duration=1,272,929 s`
— identical to before — and `ingest --dry-run` is quiet (0 created, 0 covers changed).
Rehearsed first on a copy database, including upgrade → downgrade → upgrade.

## Still to do (clients)

The web and app still render a series as one flat list: 42 chapters for the
Ramayanam, correctly ordered, with the kanda visible in each chapter title. Book
grouping (sticky kanda headings, `#/series/{id}?book=` deep links, per-book covers in
the series screen) is the next change and ships as app 1.9.0.

## The model

Jk, 2026-12-11:

> "ramayanam doesn't end at bala 7 right? so we should be continue the epic not the
> chapters. I mean series continuation should happen then."
> "look at it this way: ramayanam — series, kanda — book, audio files as chapters."

Three levels, and the filesystem already has them:

```
pravachanam/
  Sampoorna_Ramayanam/        series   (epic)      6 books
    Bala_Kanda/               book     (kanda)     7 chapters
      Bala_1.mp3              chapter  (audio)     1 h 32 m
  Mahabharatam_Chaganti/      series   (epic)     18 books
    Adi_Parvam/               book     (parva)    40 chapters
  Bhagavad_Gita/              series             8 chapters, no book folder
  Srimad_Bhagavatam/          series            40 chapters, no book folder
```

## What the database does instead (measured, not remembered)

| Fact | Value |
|---|---|
| `series` rows | **26** — one per kanda/parva, plus Gita and Bhagavatam |
| `Mahabharatam_Chaganti` | 18 rows: Adi (0) … Svargarohana (17) |
| `Sampoorna_Ramayanam` | 6 rows: Bala (0) … Yuddha (5) |
| `Bhagavad_Gita` / `Srimad_Bhagavatam` | 1 row each |
| Where the epic went | demoted to `series.category` (`String(120)`) |
| Ordering | `series.sort_order` from `ORDER_MAP` in `ingest.py`, keyed on the first word of the title — this is why the parvas are 0–17 correctly |

So `Sampoorna_Ramayanam` is not a series in the data at all; it is a tag shared by six
series that are really its books. `ingest._series_dirs()` flattens the tree on purpose:

```python
yield top.name, series_dir, mp3s   # (category=epic, series=book, files)
```

Consequences today:

- The library shows **26 series**, so the Ramayanam looks like six unrelated shelves.
- Finishing Bala 7 finds nothing after it — `GET /progress/continue` walks one series
  and stops — so the epic leaves "Continue listening" even though Ayodhya Kanda exists.
  (Commit `8d13e22` fixed *chapter* continuation only, up to Bala 7.)
- A "series" cover is a kanda cover; there is no epic-level art.

## Target schema

```sql
CREATE TABLE books (
id          SERIAL PRIMARY KEY,
series_id   INTEGER NOT NULL REFERENCES series(id) ON DELETE CASCADE,
title       TEXT    NOT NULL,            -- "Bala Kanda"
sort_order  INTEGER NOT NULL DEFAULT 0,  -- 0..5 kandas, 0..17 parvas
cover_path  TEXT,                        -- relative to MEDIA_ROOT
epic_rank   INTEGER                      -- filled by ingest from ORDER_MAP
);
CREATE INDEX books_series_idx ON books(series_id, sort_order);
UNIQUE (series_id, title);

ALTER TABLE items ADD COLUMN book_id INTEGER REFERENCES books(id);
CREATE INDEX items_book_idx ON items(book_id, index_no);
```

**Every series gets at least one book**, including Gita and Bhagavatam, whose single book
is named after the series. That keeps one client code path instead of two ("flat vs
grouped") and costs one redundant heading in two places — the cheaper of the two evils.

`items.series_id` stays (denormalised from `book.series_id`), because every existing
query, progress row, download key and deep link already speaks in series and item ids.

## Migration (one transaction, reversible)

Series and items are small (26 + ~372 rows), so snapshot first:

```bash
ssh abhi 'docker exec sravanam-db-1 pg_dump -U sravanam -d sravanam \
  -t series -t items --data-only > ~/Hermes/backups/books-migration-$(date +%F).sql'
```

Then, per epic (`category`):

1. Insert the **epic series** row: title = humanised category (`Sampoorna_Ramayanam` → "Sampoorna Ramayanam"), `sort_order` from a new `EPIC_ORDER` map (Ramayanam 0, Mahabharatam 1, Gita 2, Bhagavatam 3).
2. For each old series row `s` in that category, insert a **book**: `(series_id = epic, title = s.title, sort_order = s.sort_order, cover_path = s.cover_path)`.
3. `UPDATE items SET book_id = <book>, series_id = <epic> WHERE series_id = s.id`.
4. Only after verification: `DELETE FROM series WHERE id = s.id`.

Item ids are never touched, so **progress, downloads, requests and history survive
untouched** — that is the whole reason for migrating around the ids rather than
re-ingesting.

### Verification before the delete

```sql
-- 1. nothing lost
SELECT count(*) FROM items;                       -- must equal the pre-migration count
SELECT count(*) FROM items WHERE book_id IS NULL; -- must be 0
SELECT round(sum(duration_s)) FROM items;         -- must match pre-migration sum
-- 2. books line up with the old series
SELECT b.title, b.sort_order, count(i.id)
  FROM books b LEFT JOIN items i ON i.book_id = b.id
 GROUP BY b.id ORDER BY b.series_id, b.sort_order;  -- Bala 7, Ayodhya .., Adi 40, ..
-- 3. order is the traditional one, not alphabetical
SELECT title, sort_order FROM books
 WHERE series_id = (SELECT id FROM series WHERE title = 'Sampoorna Ramayanam')
 ORDER BY sort_order;                                -- Bala, Ayodhya, Aranya, Kishkindha, Sundara, Yuddha
```

### Rollback

`pg_dump` restore of `series` + `items`, then deploy the previous commit. The `books`
table is dropped by the next migration's `down`, and because ids never changed, a rollback
restores exactly the state that was live before.

## API

The one hard constraint: **APKs already installed parse `SeriesDetail.items`.** If
`/catalog/series/{id}` starts returning books instead, 1.8.6 and everything older render
empty series screens until every listener updates. So the change is additive:

| Endpoint | Change |
|---|---|
| `GET /catalog/series` | `SeriesOut` gains `book_count`; `item_count` and `duration_s` now mean *whole epic* |
| `GET /catalog/series/{id}` | **keeps** `items` = every chapter of the epic, flattened, each with `book_id` + `book_title`; **adds** `books` = `[{id, title, sort_order, cover_url, item_count, duration_s}]` |
| `GET /catalog/books/{id}` | new — one book and its chapters, for clients that want a single kanda |
| `ItemOut` | gains `book_id`, `book_title` (additive, ignored by old clients) |
| `GET /progress/continue` | chain: chapter → next chapter → **next book** → stop. No cross-epic chaining (see open decisions) |

Because `items` stays flattened and in order, a 1.8.6 APK shows the *whole Ramayanam as
one series of 42 episodes* — actually a better experience than the six separate shelves it
shows today, and correct ordering because `index_no` is re-based per book during ingest.

## Ingest

`_series_dirs()` stops flattening. It yields `(epic_dir, book_dir, mp3s)`:

- **Nested collection** (`Sampoorna_Ramayanam/Bala_Kanda/*.mp3`): series = level 1, book = level 2, `book.sort_order` from `ORDER_MAP`, `book.cover_path` from that folder's `cover.png`.
- **Flat collection** (`Bhagavad_Gita/*.mp3`): series = the collection, one book named after it, all chapters in it.
- Series cover = an epic-level `cover.png` if present, else the first book's cover.
- `items.book_id` is set from the book; `items.series_id` from its parent.
- Idempotency is unchanged: items are still upserted by `file_path`.

No file moves, no re-encode, no renaming. The media tree is already correct — only the
catalogue stops throwing information away.

## Web

- Library: **4 epics** instead of 26 shelves, each showing `6 books · 42 episodes`.
- Series page: chapters grouped under kanda headings with the book's cover as the section
  mark; a jump strip (Bala · Ayodhya · Aranya …) at the top.
- `#/series/{id}` keeps working; add `#/series/{id}?book={bookId}` to deep-link a kanda.
- Home hero: unchanged shape, but the eyebrow can now read the book ("Ayodhya Kanda · Up next").

## App

- Library list: 4 epics; the `epic_order.dart` tables stop ranking *series* and start
  ordering *books* inside a series (`sort_order` already carries it, so the Dart tables
  become a fallback rather than the only source).
- Series screen: sections per book, sticky kanda header, same row design and tick.
- Downloads: keys unchanged (item ids stable); the downloads screen groups by `book_title`.
- "Krama" sort still means recitation order — now within a book, which is what it always
  meant in practice.
- Offline: nothing to migrate on the phone; existing downloads keep playing.

## Risks

| Risk | Mitigation |
|---|---|
| Installed APKs break on a changed payload | `items` stays; only additive fields (see API) |
| Live migration loses history | item ids untouched; `pg_dump` snapshot; verify counts + duration sum before deleting old rows |
| Ingest re-creates the old flat series on next scan | flattening is removed in the same deploy as the migration — never ship one without the other |
| Covers look duplicated | book cover = kanda art (already on disk); epic cover optional, falls back to first book |
| Order regressions | `ORDER_MAP` already correct (verified 0–17, 0–5); the verification query above fails loudly if it drifts |

## Test plan

1. Migration dry-run against a **copy** of the production DB (restore the dump into a scratch database on abhi).
2. The three verification queries above, printed side by side with pre-migration numbers.
3. Ingest in `--dry-run` after the change: expect `0 created, 372 updated, 0 new series`.
4. API smoke: `/catalog/series` = 4; `/catalog/series/{Ramayanam}` has `books` = 6 and `items` = 42; `/catalog/books/{Bala}` = 7.
5. **Old-client compatibility**: run 1.8.6's `Api.series()`/`seriesDetail()` shapes against the new payload (a Dart test that parses the real JSON), proving an installed app still lists the epics.
6. `/progress/continue` with a throwaway account: finish Bala 7 → expect **Ayodhya Kanda 1, up_next**; finish Ayodhya 1 → Ayodhya 2; finish Yuddha's last → Ramayanam leaves the rail.
7. Flutter: analyze + full suite, then a 1.9.0 build with the grouped series screen.

## Rollout

1. Migration + ingest + API in one commit and one deploy; verify before any client ships.
2. Web next (it updates instantly).
3. App as 1.9.0 (minor bump: the library looks different), delivered as usual.
4. Read-only window: no ingest runs during the migration deploy.

## Open decisions — my recommendation, your call

1. **Cross-epic continuation.** I recommend **no**: finishing the Ramayanam at Yuddha,
   or the Mahabharatam at Svargarohana, should end the journey rather than auto-queue the
   other epic. "Continue" stays inside a series.
2. **Flat series.** I recommend giving Gita and Bhagavatam **one book each** (named after
   the series) so every series has books and clients have a single code path.

Approve, or tell me which way you want those two to go, and I will execute in that order.
