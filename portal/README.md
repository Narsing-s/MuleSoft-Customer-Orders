# OrderDesk — Customer Orders Portal

Separate browser-first portal for the real generated files in `../generated-files`.

## Features
- Imports the `Customers` and `Orders` worksheets from the generated XLSX file and the matching `CustomerOrders` XML structure.
- Automatically checks GitHub for a new generated run every 60 seconds, and also supports manual sync.
- The generator publishes `portal-manifest.json` in the same Git commit as the XLSX/XML pair. The manifest carries the run ID, record counts and SHA-256 checksums.
- The portal verifies both file checksums, the XML/XLSX generation IDs, record counts and complete normalized record contents before importing. If GitHub is still publishing or anything differs, the import is rejected and retried; the prior portal data stays intact.
- Each successful run is added to the portal's local history and data register; previously imported run records remain available.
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