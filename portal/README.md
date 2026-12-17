# OrderDesk — Customer Orders Portal

Separate browser-first portal for the real generated files in `../generated-files`.

## Features
- Imports the `Customers` and `Orders` worksheets from the generated XLSX file and the matching `CustomerOrders` XML structure.
- Fetches the stable latest aliases directly from this repository: `generated-files/customers_orders.xlsx` and `generated-files/customers_orders.xml`.
- Validates the XML/XLSX order IDs before syncing the pair; rejects malformed or inconsistent imports.
- Dashboard metrics and status distribution are derived only from imported records. No mock/sample orders are included.
- Search/filter orders, inspect details, edit status locally, browse customers, view import history and export filtered orders to CSV.

## Explicitly excluded
No Snowflake, SQL database, database credentials, MuleSoft database connector, or existing `/ingest/customer-orders` endpoint. That endpoint belongs to the existing MuleSoft database-processing pipeline and is intentionally not called here.

## Run
Node.js 20+; from this directory run `npm install`, then `npm run dev`. Build with `npm run build`.

## Vercel
Import this same repository and set **Root Directory** to `portal`. Framework preset: Vite. Build command: `npm run build`; output directory: `dist`. No environment variables are required.

## Storage and status updates
Imported data and import history are saved in this browser profile using localStorage. Status edits are local overrides and do not modify generated files in GitHub. This is not a shared multi-user data store; clearing browser site data removes the local portal copy.