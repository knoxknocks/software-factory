- `GET /countdown` runs on every page load: one GetItem, nothing else.
- Saving a note runs every time the user pauses typing: one GetItem (for
  `start_date`) and one PutItem; keep it under 500 ms at the API (NFR-2).
- The calendar loads one month at a time; never load every note at once.
- Keep Lambda imports light: no pandas, no heavy SDKs in the handlers.
- About 1,000 users and 20 requests a second at peak (NFR-1).
