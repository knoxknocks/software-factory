- Plain CSS modules; no new UI library without a design decision.
- Every page works at 375 px wide (phones) and keeps the days-left number visible
  without scrolling on the home screen.
- The note editor shows its save state ("Saving…", "Saved 10:42", "Not saved,
  retrying") in the same place on every page.
- Reuse the components in `frontend/src/components/` before adding new ones.
