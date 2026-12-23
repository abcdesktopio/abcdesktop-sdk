"""Test the account CSV generator through its command-line interface."""

import csv
import subprocess
import sys
import zipfile
from pathlib import Path
from xml.sax.saxutils import escape

import pytest

PROJECT_ROOT = Path(__file__).resolve().parents[4]
GENERATOR = PROJECT_ROOT / "src/main/modules/accounts/generate-accounts.py"


def write_test_workbook(path):
    """Write a minimal XLSX fixture containing one active test account.

    Args:
        path: Destination path for the workbook.
    """
    strings = ["CUID", "Statut", "Commentaires", "test-user", "Actif", "dummy-password"]
    shared = (
        '<sst xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" '
        f'count="{len(strings)}" uniqueCount="{len(strings)}">'
        + "".join(f"<si><t>{escape(value)}</t></si>" for value in strings)
        + "</sst>"
    )
    worksheet = [
        '<worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main"><sheetData>'
    ]
    for row_index, start in ((1, 0), (2, 3)):
        worksheet.append(f'<row r="{row_index}">')
        for column, string_index in zip("ABC", range(start, start + 3)):
            worksheet.append(
                f'<c r="{column}{row_index}" t="s"><v>{string_index}</v></c>'
            )
        worksheet.append("</row>")
    worksheet.append("</sheetData></worksheet>")

    with zipfile.ZipFile(path, "w") as workbook:
        workbook.writestr("xl/sharedStrings.xml", shared)
        workbook.writestr("xl/worksheets/sheet1.xml", "".join(worksheet))


@pytest.fixture
def generate_accounts(tmp_path):
    """Create input fixtures and return a callable that runs the generator.

    Args:
        tmp_path: Temporary directory supplied by pytest.

    Returns:
        A callable accepting an account type and returning the generated rows
        as CSV dictionaries.
    """
    openldap_csv = tmp_path / "accounts.csv"
    test_workbook = tmp_path / "comptes tests OIO.xlsx"
    output = tmp_path / "target/accounts.csv"
    openldap_csv.write_text(
        "type,domaine,userid,password\nOpenLDAP,,ldap-user,ldap-password\n",
        encoding="utf-8",
    )
    write_test_workbook(test_workbook)

    def generate(account_type):
        """Run the generator for one account type and read its CSV output."""
        result = subprocess.run(
            [
                sys.executable,
                str(GENERATOR),
                "--account-type",
                account_type,
                "--openldap-csv",
                str(openldap_csv),
                "--test-workbook",
                str(test_workbook),
                "--output",
                str(output),
            ],
            capture_output=True,
            text=True,
            check=False,
        )
        assert result.returncode == 0, result.stderr
        with output.open(newline="", encoding="utf-8") as generated:
            return list(csv.DictReader(generated))

    return generate


@pytest.mark.parametrize(
    ("account_type", "expected"),
    [
        (
            "OpenLDAP",
            [{"type": "OpenLDAP", "domaine": "", "userid": "ldap-user", "password": "ldap-password"}],
        ),
        (
            "Test",
            [{"type": "Test", "domaine": "AD", "userid": "test-user", "password": "dummy-password"}],
        ),
        (
            "all",
            [
                {"type": "OpenLDAP", "domaine": "", "userid": "ldap-user", "password": "ldap-password"},
                {"type": "Test", "domaine": "AD", "userid": "test-user", "password": "dummy-password"},
            ],
        ),
    ],
)
def test_generate_selected_accounts(generate_accounts, account_type, expected):
    """Verify each source selection produces its expected account rows."""
    assert generate_accounts(account_type) == expected


def test_generate_openldap_accounts_with_default_source(tmp_path):
    """The CLI finds the packaged OpenLDAP source without a path override."""
    output = tmp_path / "accounts.csv"
    result = subprocess.run(
        [sys.executable, str(GENERATOR), "--account-type", "OpenLDAP", "--output", str(output)],
        capture_output=True,
        text=True,
        check=False,
    )
    assert result.returncode == 0, result.stderr
    with output.open(newline="", encoding="utf-8") as generated:
        rows = list(csv.DictReader(generated))
    assert rows
    assert all(row["type"] == "OpenLDAP" and row["userid"] and row["password"] for row in rows)
