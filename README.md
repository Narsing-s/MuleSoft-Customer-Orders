# MuleSoft Customer & Orders

Mule 4.9.x + Anypoint Studio 7.21 + Java 17 starter integration.

## Automatic Excel and XML generation

The GitHub Actions workflow `.github/workflows/generate-customer-order-files.yml` generates these files every **5 minutes**:
- `customers_orders.xlsx` — Customers and Orders worksheets.
- `customers_orders.xml` — well-formed CustomerOrders XML.

The generator creates a fresh dataset on every run: 12 newly identified customers and 20 newly identified orders, with randomized names, cities, phone numbers, order dates, statuses and amounts. Each run uses a UUID-based run ID, so customer IDs, order IDs and generated email addresses are unique across runs. The workflow validates the XML structure and uniqueness before publishing. It keeps the stable `customers_orders.xlsx` and `customers_orders.xml` filenames for the existing Windows sync and MuleSoft listener, and also creates immutable timestamped snapshots under `generated-files/archive/`. Every run creates stable latest aliases under `generated-files/` and uniquely named XLSX/XML files under `generated-files/pending/`. The workflow commits and uploads the complete `generated-files/` tree, so pending runs remain available in the repository and workflow artifacts. Only successfully processed files should be moved from pending to `generated-files/archive/`. Earlier generated snapshots that were previously stored in `archive/` have been preserved under `generated-files/legacy-generated-snapshots/` because their successful processing status could not be verified. Generated-file commits are ignored by the workflow's push trigger, so they do not create a workflow loop.

## Automatically save generated files to your Windows PC

GitHub-hosted runners cannot write directly to your PC's `C:\` drive. To copy the cloud-generated files to your PC automatically, install the small Windows sync task once:

1. Open [install_local_sync.bat](https://raw.githubusercontent.com/Narsing-s/MuleSoft-Customer-Orders/main/install_local_sync.bat) and save it to your PC.
2. Double-click `install_local_sync.bat`. Approve the normal Windows script prompt if shown.
3. The installer creates a Windows Task Scheduler task named `MuleSoftCustomerOrdersCloudSync`, performs an initial sync, and checks GitHub every **5 minutes**.
4. The sync setup also creates the local `archive` and `pending` folders under the input folder, plus `processed` and `failed` under the output folder. They are created even before MuleSoft processes its first file.

Each newly detected cloud version is saved as a timestamped pair directly in the input folder, for example:

`customers_orders_20261204_101500.xlsx`

`customers_orders_20261204_101500.xml`

This preserves previous local versions and prevents a running Mule listener from having its input files silently overwritten. The cloud repository keeps the stable latest filenames at `generated-files/customers_orders.xlsx` and `generated-files/customers_orders.xml`.

No GitHub token, Anypoint password, repository secret, paid service, or Python installation is needed for the sync task. The repository must be publicly readable for this credential-free raw-file sync method. The sync log is at `%LOCALAPPDATA%\MuleSoftCustomerOrders\cloud-sync.log`.

To remove the task, run:
```powershell
schtasks.exe /Delete /TN MuleSoftCustomerOrdersCloudSync /F
```

**Timing:** cloud generation runs every 5 minutes (GitHub's minimum scheduled interval); the Windows task checks for the latest files every 5 minutes. If the PC is offline, GitHub continues generating files. When the PC reconnects and the user is logged in, the next successful sync downloads the latest Excel and XML pair. Intermediate versions generated while offline are not retained.

## Optional: process the files with MuleSoft and MySQL

The Mule application polls only the top-level input folder every five seconds. For each XLSX/XML file it reads and validates the data, transforms it with DataWeave, and upserts customers and orders into MySQL. A file is moved to the input folder's `archive/` directory only after both database bulk operations and the success receipt write complete. If validation, transformation, database processing, or receipt writing fails, Mule writes a failure receipt under output `failed/` and moves the original input file into the input folder's `pending/` directory. The File Listener's archive post-action runs only for successful processing; `applyPostActionWhenFailed="false"` prevents a failed file from being archived. The error handler explicitly moves failed files to `pending/` and propagates the error.

1. Install Java 17, Anypoint Studio 7.21, Mule Runtime 4.9.x, and MySQL 8.
2. Execute `database/schema.sql` in MySQL Workbench.
3. Import `mule-app` into Studio as an existing Maven project and resolve connector dependencies.
4. Supply the MySQL connection username and password locally through Studio Run Configurations as JVM system properties named `mysql.username` and `mysql.password`. **Do not commit credentials, passwords, or secret files to this repository.**
5. Run the Mule application. The sync task places generated XLSX/XML files in the configured input folder.

The optional Mule flow writes successful receipts to output `processed\`, failed receipts to output `failed\`, and moves source files to input `_archive\`.

## File structure

- `.github/workflows/generate-customer-order-files.yml`: cloud generation and publishing.
- `install_local_sync.bat`: one-time Windows sync installer.
- `scripts/sync_generated_files.ps1`: five-minute cloud-to-PC sync task and local lifecycle-folder setup.
- `generator/generate_all.py`: creates fresh randomized XLSX/XML files on every run, preserving each run as uniquely named files in `generated-files/` until processing succeeds.
- `generated-files/pending/`: holding folder for generated files awaiting successful MuleSoft processing.
- `generated-files/archive/`: reserved for files confirmed successfully processed by MuleSoft.
- `generated-files/legacy-generated-snapshots/`: preserves historical generated snapshots whose processing status is unknown.
- `database/schema.sql`: MySQL schema.
- `mule-app/pom.xml`: Mule Maven application.

## Notes

- XLSX is supported; legacy `.xls` is not.
- The File Listener polls; it is not an operating-system filesystem event hook.
- Customer and order bulk upserts are sequential operations, not one cross-table transaction. Add transaction handling and audit/idempotency tables before production use.
- Connector patch versions may need adjustment for your Anypoint Exchange access and Studio compatibility.
- The Mule runtime build and database connectivity still need to be verified on your workstation.
