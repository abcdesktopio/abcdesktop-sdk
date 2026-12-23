#!/usr/bin/env python3
"""Generate the selected account CSV from the OpenLDAP CSV and OIO workbook."""
import argparse
import csv
import sys
import unicodedata
import zipfile
from pathlib import Path
from xml.etree import ElementTree as ET

M = "{http://schemas.openxmlformats.org/spreadsheetml/2006/main}"
OUTPUT_FIELDS = ["type", "domaine", "userid", "password"]
ACCOUNT_TYPES = ("OpenLDAP", "Test", "all")
ACTIVE_STATUT = "Actif"
PROJECT_ROOT = Path(__file__).resolve().parents[4]


def normalize(name):
    """Lowercase a header name and remove Unicode combining marks."""
    stripped = unicodedata.normalize("NFD", name)
    return "".join(ch for ch in stripped if not unicodedata.combining(ch)).lower()


def shared_strings(zf):
    """Read the shared strings table from an XLSX archive.

    Args:
        zf: Open XLSX archive.

    Returns:
        Shared strings in workbook order, or an empty list if no table exists.
    """
    try:
        root = ET.fromstring(zf.read("xl/sharedStrings.xml"))
    except KeyError:
        return []
    return ["".join(t.text or "" for t in si.iter(M + "t")) for si in root.iter(M + "si")]


def column_index(ref):
    """Convert the leading letters of a cell reference to a zero-based index.

    Args:
        ref: Cell reference, such as ``A1`` or ``AA2``.

    Returns:
        Column index, or -1 if the reference has no leading letters.
    """
    index = 0
    for ch in ref:
        if ch.isalpha():
            index = index * 26 + (ord(ch.upper()) - ord("A") + 1)
        else:
            break
    return index - 1


def read_rows(zf, shared):
    """Read populated rows from the first worksheet of an XLSX archive.

    Args:
        zf: Open XLSX archive.
        shared: Strings referenced by shared-string cells.

    Yields:
        Lists of stripped cell values, with empty strings for missing columns.
    """
    root = ET.fromstring(zf.read("xl/worksheets/sheet1.xml"))
    for row in root.iter(M + "row"):
        cells = {}
        for cell in row.iter(M + "c"):
            value = cell.find(M + "v")
            if value is None or value.text is None:
                continue
            text = value.text
            if cell.get("t") == "s":
                text = shared[int(text)]
            cells[column_index(cell.get("r"))] = text.strip()
        if cells:
            yield [cells.get(index, "") for index in range(max(cells) + 1)]


def extract_test_accounts(workbook):
    """Extract active test accounts with passwords from an XLSX workbook.

    Args:
        workbook: Path to the workbook; its first worksheet must contain
            CUID, Statut, and Commentaires columns.

    Returns:
        Tuples of account type, domain, user ID, and password. Active accounts
        without passwords are skipped with a warning on standard error.

    Raises:
        ValueError: If the workbook is empty, required columns are missing, or
            no active accounts with passwords are found.
    """
    with zipfile.ZipFile(workbook) as zf:
        shared = shared_strings(zf)
        rows = list(read_rows(zf, shared))

    if not rows:
        raise ValueError(f"{workbook}: empty workbook")

    header = [normalize(value) for value in rows[0]]
    try:
        userid_col = header.index("cuid")
        status_col = header.index("statut")
        password_col = header.index("commentaires")
    except ValueError as error:
        raise ValueError(f"{workbook}: missing expected account columns") from error

    accounts = []
    missing_passwords = 0
    for row in rows[1:]:
        row += [""] * (max(userid_col, status_col, password_col) + 1 - len(row))
        userid = row[userid_col]
        if not userid or row[status_col] != ACTIVE_STATUT:
            continue
        password = row[password_col]
        if not password:
            missing_passwords += 1
            continue
        accounts.append(("Test", "AD", userid, password))

    if missing_passwords:
        print(
            f"warning: {workbook}: skipped {missing_passwords} active account(s) without a password",
            file=sys.stderr,
        )
    if not accounts:
        raise ValueError(f"{workbook}: no active accounts with passwords found")
    return accounts


def read_openldap_accounts(csv_path):
    """Read and validate OpenLDAP accounts from a CSV file.

    Args:
        csv_path: Path to a UTF-8 CSV with userid and password columns.

    Returns:
        Tuples of account type, domain, user ID, and password.

    Raises:
        ValueError: If required columns or values are missing, a row specifies
            a non-OpenLDAP type, or no accounts are found.
    """
    with csv_path.open(newline="", encoding="utf-8-sig") as source:
        reader = csv.DictReader(source)
        if not reader.fieldnames:
            raise ValueError(f"{csv_path}: missing CSV header")
        columns = {normalize(name): name for name in reader.fieldnames if name}
        try:
            userid_column = columns["userid"]
            password_column = columns["password"]
        except KeyError as error:
            raise ValueError(f'{csv_path}: expected "userid" and "password" columns') from error

        domain_column = columns.get("domaine") or columns.get("domain")
        type_column = columns.get("type")
        accounts = []
        for line, row in enumerate(reader, start=2):
            if not any(value for value in row.values() if value):
                continue
            userid = (row.get(userid_column) or "").strip()
            password = (row.get(password_column) or "").strip()
            if not userid or not password:
                raise ValueError(f"{csv_path}: empty userid or password at line {line}")

            source_type = (row.get(type_column) or "").strip() if type_column else ""
            if source_type and normalize(source_type) != "openldap":
                raise ValueError(f"{csv_path}: non-OpenLDAP account at line {line}")
            domain = (row.get(domain_column) or "").strip() if domain_column else ""
            accounts.append(("OpenLDAP", domain, userid, password))

    if not accounts:
        raise ValueError(f"{csv_path}: no accounts found")
    return accounts


def generate_accounts(account_type, openldap_csv, test_workbook):
    """Generate accounts from the selected sources, removing duplicates.

    Args:
        account_type: Source to use: OpenLDAP, Test, or all.
        openldap_csv: Path to the OpenLDAP CSV.
        test_workbook: Path to the test accounts workbook.

    Returns:
        Tuples of account type, domain, user ID, and password. Duplicate
        domain and user ID pairs are skipped, keeping the first occurrence.
    """
    accounts = []
    if account_type in ("OpenLDAP", "all"):
        accounts.extend(read_openldap_accounts(openldap_csv))
    if account_type in ("Test", "all"):
        accounts.extend(extract_test_accounts(test_workbook))

    unique_accounts = []
    seen = set()
    duplicates = 0
    for account in accounts:
        key = (account[1], account[2])
        if key in seen:
            duplicates += 1
            continue
        seen.add(key)
        unique_accounts.append(account)
    if duplicates:
        print(f"warning: skipped {duplicates} duplicate account(s), keeping the first", file=sys.stderr)
    return unique_accounts


def main():
    """Parse command-line arguments and write the generated account CSV.

    Returns:
        0 on success or 1 for a handled input or output error.
    """
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--account-type", choices=ACCOUNT_TYPES, required=True)
    parser.add_argument(
        "--openldap-csv",
        type=Path,
        default=PROJECT_ROOT / "src/main/modules/accounts/resources/accounts.csv",
    )
    parser.add_argument(
        "--test-workbook",
        type=Path,
        default=PROJECT_ROOT / "vault/comptes tests OIO.xlsx",
    )
    parser.add_argument(
        "--output",
        type=Path,
        default=PROJECT_ROOT / "target/accounts.csv",
    )
    args = parser.parse_args()

    try:
        accounts = generate_accounts(args.account_type, args.openldap_csv, args.test_workbook)
        args.output.parent.mkdir(parents=True, exist_ok=True)
        with args.output.open("w", newline="", encoding="utf-8") as output:
            writer = csv.writer(output)
            writer.writerow(OUTPUT_FIELDS)
            writer.writerows(accounts)
    except (OSError, ValueError, zipfile.BadZipFile, ET.ParseError, csv.Error) as error:
        print(f"error: {error}", file=sys.stderr)
        return 1

    print(f"{args.output}: {len(accounts)} accounts (type={args.account_type})")
    return 0


if __name__ == "__main__":
    sys.exit(main())
