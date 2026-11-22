"""Satispay exports for tests: the anonymized fixture, and small workbooks built in memory."""

import zipfile
from io import BytesIO
from pathlib import Path

FIXTURE = Path(__file__).parent / "fixtures" / "satispay_export.xlsx"
HEADERS = [
    "Data",
    "Nome",
    "Descrizione",
    "Importo",
    "Tipo",
    "Stato",
    "Disponibilità",
    "Buoni Pasto",
    "Buoni Acquisto",
    "Disponibilità dopo la transazione",
    "ID (Comunicalo all'Assistenza Clienti in caso di problemi)",
]


def row(
    entry_id: str,
    amount: str,
    *,
    balance: str = "",
    meal_vouchers: str = "",
    status: str = "✅ Approvato",
    serial: str = "46345.5",
    name: str = "Bar",
) -> list[str]:
    """One sheet row in HEADERS order. Without parts, the whole amount is on the balance."""
    balance = balance or ("" if meal_vouchers else amount)
    return [serial, name, "", amount, "", status, balance, meal_vouchers, "", "", entry_id]


def workbook(rows: list[list[str]], *, shared_strings: bool = False, sheet_xml: str = "") -> bytes:
    """A minimal xlsx with one sheet. Text goes inline, or through the shared strings table."""
    strings: list[str] = []

    def cell(column: int, row: int, text: str) -> str:
        reference = f"{chr(ord('A') + column)}{row}"
        if not shared_strings:
            return f'<c r="{reference}" t="str"><v>{text}</v></c>'
        strings.append(text)
        return f'<c r="{reference}" t="s"><v>{len(strings) - 1}</v></c>'

    lines = [
        f'<row r="{r}">' + "".join(cell(c, r, t) for c, t in enumerate(row) if t) + "</row>"
        for r, row in enumerate([HEADERS, *rows], start=1)
    ]
    main = "http://schemas.openxmlformats.org/spreadsheetml/2006/main"
    rels = "http://schemas.openxmlformats.org/officeDocument/2006/relationships"
    buffer = BytesIO()
    with zipfile.ZipFile(buffer, "w") as package:
        package.writestr(
            "xl/workbook.xml",
            f'<workbook xmlns="{main}" xmlns:r="{rels}"><sheets>'
            '<sheet name="Transactions" sheetId="1" r:id="rId1"/></sheets></workbook>',
        )
        package.writestr(
            "xl/_rels/workbook.xml.rels",
            '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
            '<Relationship Id="rId1" Target="worksheets/sheet1.xml"/></Relationships>',
        )
        package.writestr(
            "xl/worksheets/sheet1.xml",
            sheet_xml
            or f'<worksheet xmlns="{main}"><sheetData>{"".join(lines)}</sheetData></worksheet>',
        )
        if shared_strings:
            items = "".join(f"<si><t>{text}</t></si>" for text in strings)
            package.writestr("xl/sharedStrings.xml", f'<sst xmlns="{main}">{items}</sst>')
    return buffer.getvalue()
