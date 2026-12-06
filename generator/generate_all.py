from datetime import datetime, timedelta, timezone
from pathlib import Path
import os
import random
import uuid
import xml.etree.ElementTree as ET

from openpyxl import Workbook
from openpyxl.styles import Font, PatternFill
from openpyxl.utils import get_column_letter

INPUT_DIR = Path(os.getenv("MULE_INPUT_DIR", r"C:\Users\91938\Desktop\mulesoft file processing input data"))
ARCHIVE_DIR = INPUT_DIR / "archive"
CUSTOMER_COUNT = int(os.getenv("CUSTOMER_COUNT", "12"))
ORDER_COUNT = int(os.getenv("ORDER_COUNT", "20"))
ARCHIVE_RUNS_TO_KEEP = int(os.getenv("ARCHIVE_RUNS_TO_KEEP", "48"))

FIRST_NAMES = ["Aarav", "Diya", "Kabir", "Anaya", "Vihaan", "Meera", "Arjun", "Ishita", "Reyansh", "Saanvi", "Aditya", "Kavya", "Rohan", "Aadhya", "Ishaan", "Myra", "Dev", "Tara", "Neil", "Avni"]
LAST_NAMES = ["Sharma", "Reddy", "Patel", "Iyer", "Kumar", "Rao", "Nair", "Gupta", "Das", "Menon", "Verma", "Joshi", "Singh", "Kulkarni", "Pillai"]
CITIES = ["Hyderabad", "Visakhapatnam", "Bengaluru", "Chennai", "Pune", "Mumbai", "Vijayawada", "Kochi", "Delhi", "Jaipur", "Kolkata", "Coimbatore"]
STATUSES = ["PLACED", "PROCESSING", "SHIPPED", "DELIVERED", "CANCELLED"]


def atomic_replace(temp: Path, destination: Path):
    os.replace(temp, destination)


def build_dataset(run_id: str):
    rng = random.SystemRandom()
    customers = []
    for index in range(1, CUSTOMER_COUNT + 1):
        customer_id = f"CUST-{run_id}-{index:03d}"
        customers.append({
            "customerId": customer_id,
            "firstName": rng.choice(FIRST_NAMES),
            "lastName": rng.choice(LAST_NAMES),
            "email": f"{customer_id.lower()}@example.test",
            "phone": f"+91{rng.randrange(6000000000, 9999999999)}",
            "city": rng.choice(CITIES),
        })

    now = datetime.now(timezone.utc)
    orders = []
    for index in range(1, ORDER_COUNT + 1):
        customer = rng.choice(customers)
        order_date = (now.date() - timedelta(days=rng.randint(0, 60))).isoformat()
        orders.append({
            "orderId": f"ORD-{run_id}-{index:04d}",
            "customerId": customer["customerId"],
            "orderDate": order_date,
            "status": rng.choice(STATUSES),
            "totalAmount": round(rng.uniform(149.0, 24999.0), 2),
        })
    return customers, orders


def create_excel(destination: Path, customers, orders, generated_at: str, run_id: str):
    wb = Workbook()
    wb.properties.title = "Generated Customer and Order Data"
    wb.properties.subject = f"Run {run_id}; generated at {generated_at}"
    ws = wb.active
    ws.title = "Customers"
    customer_headers = list(customers[0])
    ws.append(customer_headers)
    for row in customers:
        ws.append([row[h] for h in customer_headers])

    order_ws = wb.create_sheet("Orders")
    order_headers = list(orders[0])
    order_ws.append(order_headers)
    for row in orders:
        order_ws.append([row[h] for h in order_headers])

    for sheet in wb.worksheets:
        sheet.freeze_panes = "A2"
        sheet.auto_filter.ref = sheet.dimensions
        for cell in sheet[1]:
            cell.font = Font(bold=True, color="FFFFFF")
            cell.fill = PatternFill("solid", fgColor="1F4E78")
        for col in sheet.columns:
            sheet.column_dimensions[get_column_letter(col[0].column)].width = min(
                max(len(str(cell.value or "")) for cell in col) + 3, 36
            )

    temp = destination.with_name(destination.stem + ".writing" + destination.suffix)
    wb.save(temp)
    atomic_replace(temp, destination)


def create_xml(destination: Path, customers, orders, generated_at: str, run_id: str):
    root = ET.Element("CustomerOrders", runId=run_id, generatedAt=generated_at)
    customer_root = ET.SubElement(root, "Customers")
    for row in customers:
        node = ET.SubElement(customer_root, "Customer")
        for key, value in row.items():
            ET.SubElement(node, key).text = str(value)

    order_root = ET.SubElement(root, "Orders")
    for row in orders:
        node = ET.SubElement(order_root, "Order")
        for key, value in row.items():
            ET.SubElement(node, key).text = str(value)

    tree = ET.ElementTree(root)
    ET.indent(tree, space="  ")
    temp = destination.with_name(destination.stem + ".writing" + destination.suffix)
    tree.write(temp, encoding="utf-8", xml_declaration=True)
    atomic_replace(temp, destination)


def prune_old_runs():
    if ARCHIVE_RUNS_TO_KEEP < 1:
        return
    run_files = sorted(ARCHIVE_DIR.glob("customers_orders_*.xlsx"), reverse=True)
    for old_xlsx in run_files[ARCHIVE_RUNS_TO_KEEP:]:
        run_stamp = old_xlsx.stem.removeprefix("customers_orders_")
        old_xlsx.unlink(missing_ok=True)
        (ARCHIVE_DIR / f"customers_orders_{run_stamp}.xml").unlink(missing_ok=True)


def main():
    if CUSTOMER_COUNT < 1 or ORDER_COUNT < 1:
        raise ValueError("CUSTOMER_COUNT and ORDER_COUNT must both be at least 1")

    INPUT_DIR.mkdir(parents=True, exist_ok=True)
    ARCHIVE_DIR.mkdir(parents=True, exist_ok=True)
    (INPUT_DIR / "pending").mkdir(parents=True, exist_ok=True)

    run_id = uuid.uuid4().hex[:12].upper()
    generated_at = datetime.now(timezone.utc).isoformat(timespec="seconds")
    run_stamp = datetime.now(timezone.utc).strftime("%Y%m%dT%H%M%S") + "_" + run_id
    customers, orders = build_dataset(run_id)

    # Stable aliases remain for the existing Windows sync contract.
    latest_xlsx = INPUT_DIR / "customers_orders.xlsx"
    latest_xml = INPUT_DIR / "customers_orders.xml"
    create_excel(latest_xlsx, customers, orders, generated_at, run_id)
    create_xml(latest_xml, customers, orders, generated_at, run_id)

    # Immutable run-specific files remain visible in generated-files.
    # Only MuleSoft success may move a source file into archive/.
    pending_dir = INPUT_DIR / "pending"
    run_xlsx = pending_dir / f"customers_orders_{run_stamp}.xlsx"
    run_xml = pending_dir / f"customers_orders_{run_stamp}.xml"
    create_excel(run_xlsx, customers, orders, generated_at, run_id)
    create_xml(run_xml, customers, orders, generated_at, run_id)

    print(
        f"Generated run {run_id}: {len(customers)} customers and {len(orders)} orders. "
        f"Latest aliases: {latest_xlsx}, {latest_xml}. "
        f"Immutable run files: {run_xlsx}, {run_xml}. "
        "Files remain in generated-files until MuleSoft processing succeeds."
    )


if __name__ == "__main__":
    main()
