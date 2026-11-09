# Mat Monkey product insights

Private dashboard: https://mat-monkey-insights.maiphuongthuytien98.chatgpt.site/

The production backend is deployed. Updated iOS code still requires a signed build and release. Collection is **opt-in**, including before sign-in, through **Settings → Share usage data**. Raw-event retention is **180 days**, as requested. The default report timezone is **America/Los_Angeles**, with **Monday–Sunday** weeks. The dashboard has a separate administrator check in addition to the private Site gate. The requested account has been allowlisted and its own activity is excluded as internal traffic. The owner confirmed the dashboard's OAuth redirect URL was added to Supabase.

The initial sample view uses synthetic journeys generated in this browser; samples never enter Supabase. **Connect live data → Continue with Google** switches to the real, initially empty production report. Nothing invents historical onboarding or treats pre-existing records as newly saved activity.

## Local preview and tests

From this directory:

```sh
npm ci
npm test
npm start
# In another terminal (Chromium must be installed):
npm run test:browser
```

`CHROMIUM_PATH` can select another Chromium executable. Browser tests use `http://127.0.0.1:4180` and write screenshots to `/tmp`. The hosted build copies index.html, dashboard.css, app.mjs, config.mjs, demo.mjs and metrics.mjs alongside the repository's styles, design tokens, fonts, brand and Lucide icons. No bundler or runtime dependencies are needed.

Database regression: `supabase/tests/telemetry.sql` runs in an isolated local PostgreSQL database after the app's migrations. It runs inside a rollback transaction and must **not** be used as a production smoke test. CI runs SQL and metric tests, plus the native XCTest suite on macOS. See [implementation and rollout guide](../docs/product-telemetry.md).
