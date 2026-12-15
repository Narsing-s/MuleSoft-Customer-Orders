# MuleSoft Customer & Orders

Mule 4.9.x + Anypoint Studio 7.21 + Java 17 + Snowflake JDBC integration.

## Automatic Excel and XML generation

The GitHub Actions workflow `.github/workflows/generate-customer-order-files.yml` generates these files every **5 minutes**:
- `customers_orders.xlsx` — Customers and Orders worksheets.
- `customers_orders.xml` — well-formed CustomerOrders XML.

The generator creates fresh datasets with 12 customers and 20 orders per run. Customer and order IDs are UUID-run-specific. The workflow publishes stable latest aliases and immutable timestamped snapshots. The Windows sync task downloads new versions as timestamped file pairs and preserves prior local files.

## Local file synchronization

1. Download and run [install_local_sync.bat](https://raw.githubusercontent.com/Narsing-s/MuleSoft-Customer-Orders/main/install_local_sync.bat).
2. It installs a Windows Task Scheduler task that checks GitHub every five minutes.
3. Timestamped XLSX/XML pairs in GitHub `generated-files/pending` are mirrored into the local clone at `Desktop\MuleSoft-Customer-Orders-Live\generated-files\pending` and copied into `C:\MuleData\input` for MuleSoft processing.
4. Existing files are never overwritten. Files already in the input archive or failure-pending folder are not re-queued. Incomplete or invalid downloads are skipped or logged.
5. Lifecycle folders are `C:\MuleData\input\archive`, `C:\MuleData\input\pending`, `C:\MuleData\output\processed`, and `C:\MuleData\output\failed`.
6. Logs are written to `%LOCALAPPDATA%\MuleSoftCustomerOrders\cloud-sync.log`.
7. The first run may backfill all timestamped pairs currently in GitHub `generated-files/pending`; MuleSoft may therefore see multiple files to process. The PC must be powered on and connected to the internet for the local sync task to run.

The public repository is used for credential-free raw-file downloads. No GitHub token is needed.

## Snowflake setup

1. In a Snowflake worksheet, run `database/schema.sql`. It creates database `MULE_CUSTOMER_ORDERS`, schema `PUBLIC`, and tables `CUSTOMERS` and `ORDERS`.
2. Make sure your Snowflake user/role has USAGE on the warehouse, database and schema, plus SELECT/INSERT/UPDATE privileges on both tables (and CREATE privileges if you run the DDL).
3. Use an existing Snowflake warehouse. The repository does not create or resize a warehouse, so it will not silently provision compute.
4. Open `mule-app/src/main/resources/application.properties` and replace `YOUR_ACCOUNT_IDENTIFIER`, `YOUR_WAREHOUSE`, and `YOUR_ROLE` in `snowflake.jdbc.url`. Use the account identifier from your Snowflake account details, not the full browser URL.
5. In Anypoint Studio Run Configurations → Arguments → VM Arguments, add:
   ```text
   -Dsnowflake.username=YOUR_SNOWFLAKE_USERNAME
   -Dsnowflake.password=YOUR_SNOWFLAKE_PASSWORD
   ```
   Never commit credentials, private keys, or secret files to GitHub.
6. Import `mule-app` as an existing Maven project, resolve dependencies, and run it with Java 17 and Mule Runtime 4.9.x.

The Mule Database Connector uses its Generic Connection with the Snowflake JDBC driver. The driver dependency is declared in `mule-app/pom.xml`.

## MuleSoft processing flow

The File Listener polls only the top-level input folder every five seconds. The flow:

1. Detects XLSX or XML and reads the Customers and Orders data.
2. Normalizes the fields using DataWeave and validates required fields, email shape, amounts, and order-to-customer references.
3. Uses Snowflake `MERGE` operations to upsert customers first and orders second.
4. Writes a JSON success receipt only after both database operations complete.
5. On failure, writes a failure receipt and moves the original source file to the input `pending/` folder. Successful source files are archived under input `archive/`.

The SQL statements target `MULE_CUSTOMER_ORDERS.PUBLIC.CUSTOMERS` and `MULE_CUSTOMER_ORDERS.PUBLIC.ORDERS`.

**Snowflake constraint note:** Standard Snowflake table primary-key and foreign-key constraints are informational and are not enforced. The flow therefore performs MERGE-based repeat handling by customer and order IDs. Do not run overlapping copies of the same input file. The two MERGE operations are enclosed in a Mule transaction, but a live Snowflake transaction test is still required in your account before production use.

## Versions

- Java 17
- Mule Runtime 4.9.0
- Anypoint Studio 7.21
- File Connector 1.5.2
- Database Connector 1.14.10
- Snowflake JDBC 4.4.1

## File lifecycle

- Input: `C:\MuleData\input`
- Successful originals: `C:\MuleData\input\archive`
- Failed originals: `C:\MuleData\input\pending`
- Success receipts: `C:\MuleData\output\processed`
- Failure receipts: `C:\MuleData\output\failed`

The File Listener polls; it is not an operating-system filesystem event hook. XLSX is supported; legacy XLS is not.


## CloudHub 2.0 processing (PC-independent)

The cloud ingestion path is separate from the existing Windows File Listener workflow:

1. The cloud-only HTTP endpoint `POST /ingest/customer-orders` accepts the generated XML from GitHub Actions.
2. The endpoint requires the `X-Ingest-Token` header and stages the XML in the CloudHub runtime's temporary input directory.
3. The existing File Listener validates the staged XML and performs the same Snowflake MERGE processing. The Windows paths and local sync task remain the local fallback.
4. GitHub Actions sends the XML only when both repository secrets `MULE_INGEST_URL` and `MULE_INGEST_TOKEN` exist. Set `MULE_INGEST_URL` to the full CloudHub public URL ending in `/ingest/customer-orders`.

### CloudHub 2.0 deployment settings

The Maven plugin now contains a CloudHub 2.0 deployment profile for the US Anypoint control plane, Sandbox, Java 17, one 0.1-vCore replica, and a target supplied at deploy time using `-Dcloudhub2.target=...`. The application name is supplied using `-Dcloudhub2.applicationName=...`.

Configure these GitHub Actions secrets before deployment:

- `ANYPOINT_CONNECTED_APP_CLIENT_ID`
- `ANYPOINT_CONNECTED_APP_CLIENT_SECRET` (Connected App must have the Design Center Developer scope)
- `SNOWFLAKE_JDBC_URL`
- `SNOWFLAKE_USERNAME`
- `SNOWFLAKE_PASSWORD`
- `MULE_INGEST_TOKEN` (generate a long random value)

After deployment, copy the CloudHub public URL and set `MULE_INGEST_URL` to that URL plus `/ingest/customer-orders`. Do not store credentials in repository files. The deployment target supplied by the user was `cloudhud-us-east-2`; confirm that exact spelling in Runtime Manager before deploying. CloudHub 2.0 availability and charges depend on the Anypoint organization subscription.

**Important:** CloudHub 2.0 deployment still requires the app to be published to Exchange under the correct Anypoint business group. The repository's current Maven `groupId` is not assumed to be your Anypoint business group ID, so do not change it blindly. Obtain the Business Group ID and complete the Exchange publishing prerequisite before running the CloudHub deployment goal. The Maven deployment profile is prepared, but this repository change does not itself deploy into your Anypoint account.
