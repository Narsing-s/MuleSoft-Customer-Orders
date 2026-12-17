# OrderDesk — Customer Orders Portal

Separate browser-first portal for the real generated files in `../generated-files`.

## Features
- Imports the `Customers` and `Orders` worksheets from the generated XLSX file and the matching `CustomerOrders` XML structure.
- Automatically checks GitHub for a new generated run every 60 seconds, and also supports manual sync.
- The generator publishes `portal-manifest.json` in the same Git commit as each XLSX/XML pair. It indexes the latest 288 immutable pending-file pairs (about 24 hours at the normal five-minute schedule), with run IDs, record counts and SHA-256 checksums.
- The portal checks GitHub every 60 seconds while open and backfills any indexed runs it has not imported yet. If the portal is closed, it catches up from the indexed runs when opened again; no Vercel redeployment is needed for data-only updates.
- Before importing each run, it verifies both file checksums, the XML/XLSX generation IDs, record counts and complete normalized record contents. Any mismatch is rejected rather than mixed into the portal.
- Each successful run is added to the portal's local history and data register. The browser retains up to 288 generated runs; data is local to that browser profile and is not shared across users.
- Dashboard metrics and status distribution are derived only from imported records. No mock/sample orders are included.
- Search/filter orders, inspect details, edit status locally, browse customers, view import history and export filtered orders to CSV.

## Explicitly excluded
No Snowflake, SQL database, database credentials, MuleSoft database connector, or existing `/ingest/customer-orders` endpoint. That endpoint belongs to the existing MuleSoft database-processing pipeline and is intentionally not called here.

## Run
Node.js 20+; from this directory run `npm install`, then `npm run dev`. Build with `npm run build`.

## Vercel
Import this same repository and set **Root Directory** to `portal`. Framework preset: Vite. Build command: `npm run build`; output directory: `dist`. No environment variables are required.

## Storage and status updates
Imported data and import history are saved in this browser profile using localStorage. Automatic sync runs while the portal is open; it checks once per minute and does not require a Vercel redeployment for generated data updates. Status edits are local overrides and do not modify generated files in GitHub. This is not a shared multi-user data store; clearing browser site data removes the local portal copy.