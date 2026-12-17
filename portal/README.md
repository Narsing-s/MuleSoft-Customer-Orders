# OrderDesk — Customer Orders Portal

Separate browser-first portal for the real generated files in `../generated-files`.

## Features
- Imports the `Customers` and `Orders` worksheets from the generated XLSX file and the matching `CustomerOrders` XML structure.
- Automatically checks GitHub for new generated runs every 30 seconds while the portal is open, and also supports manual sync.
- The generator publishes `portal-manifest.json` in the same Git commit as each XLSX/XML pair. It indexes up to the latest 288 immutable pending-file pairs (about 24 hours at the normal five-minute schedule), with run IDs, record counts and SHA-256 checksums.
- The portal combines every run in the current manifest index, not just the latest run. On first sync after this aggregation upgrade, it rebuilds the local dataset from all indexed runs; later syncs fetch only missing/new runs. If the portal is closed, it catches up from the currently indexed runs when opened again; no Vercel redeployment is needed for data-only updates.
- Before importing each run, it verifies both file checksums, the XML/XLSX generation IDs, record counts and complete normalized record contents. Any mismatch is rejected rather than mixed into the portal.
- Each successful run is added to the portal's local history and combined data register. Generated records whose run IDs fall outside the current 288-run manifest window are pruned during reconciliation. Data is local to that browser profile and is not shared across users.
- Dashboard metrics and status distribution are derived only from imported records. No mock/sample orders are included.
- Search/filter orders, inspect details, edit status locally, browse customers, view import history and export filtered orders to CSV.

## Explicitly excluded
No Snowflake, SQL database, database credentials, MuleSoft database connector, or existing `/ingest/customer-orders` endpoint. That endpoint belongs to the existing MuleSoft database-processing pipeline and is intentionally not called here.

## Run
Node.js 20+; from this directory run `npm install`, then `npm run dev`. Build with `npm run build`.

## Vercel
Import this same repository and set **Root Directory** to `portal`. Framework preset: Vite. Build command: `npm run build`; output directory: `dist`. No environment variables are required.

## Storage and status updates
Imported data and import history are saved in this browser profile using localStorage. Automatic sync runs while the portal is open; it checks every 30 seconds and does not require a Vercel redeployment for generated data updates. Status edits are local overrides and do not modify generated files in GitHub. This is not a shared multi-user data store; clearing browser site data removes the local portal copy.

## Analytics and monitoring
- The overview includes order value grouped by status, a seven-date order-value trend, and a live activity feed derived from locally recorded imports.
- The order register can export the currently filtered/search-matched orders as CSV or XLSX.
- The Integration monitor reports locally recorded portal imports, synced run IDs, refresh cadence and the manifest's integrity checks.
- The manifest currently does not publish MuleSoft deployment or flow execution outcomes. The monitor explicitly labels that state as not exposed; use GitHub Actions or Anypoint monitoring for execution results.
