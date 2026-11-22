"""Files the user shares with the app: a Satispay export → movements on the Satispay accounts.

The server owns facts: it reads the file, keeps every row as a source record on the Satispay
account and makes its movements (the meal-voucher part on its own account, data model case 5).
Satispay's id makes a re-import, or an overlapping file, find the rows it already knows.
"""

import datetime as dt
from dataclasses import dataclass

from sqlalchemy import select
from sqlalchemy.orm import Session

from spiccioli.db.models import User
from spiccioli.domain.account import DefaultAccount
from spiccioli.importers import satispay
from spiccioli.services.accounts import default_account
from spiccioli.services.errors import FileTooLargeError, UnsupportedFileError
from spiccioli.services.ingest import ingest_rows

MAX_IMPORT_BYTES = satispay.MAX_FILE_BYTES


@dataclass(frozen=True, slots=True)
class ImportResult:
    new: int  # movements
    updated: int
    removed: int
    skipped: int  # rows that could not be imported


def import_satispay(
    session: Session, user: User, content: bytes, *, now: dt.datetime
) -> ImportResult:
    if len(content) > MAX_IMPORT_BYTES:
        raise FileTooLargeError("file is too large")
    try:
        export = satispay.read_export(content)
    except satispay.UnreadableFileError as error:
        raise UnsupportedFileError(str(error)) from error
    if not export.rows:
        return ImportResult(new=0, updated=0, removed=0, skipped=export.skipped)

    # One import per user at a time: two would both create the Satispay account.
    session.execute(select(User.id).where(User.id == user.id).with_for_update())
    account = default_account(session, user, DefaultAccount.SATISPAY)
    meal_vouchers = (
        default_account(session, user, DefaultAccount.SATISPAY_MEAL_VOUCHERS)
        if any(row.meal_vouchers for row in export.rows)
        else None
    )
    result = ingest_rows(
        session,
        account,
        export.rows,
        date_from=min(row.date for row in export.rows),  # the file holds whole days
        now=now,
        meal_voucher_account=meal_vouchers,
    )
    return ImportResult(
        new=result.new, updated=result.updated, removed=result.removed, skipped=export.skipped
    )
