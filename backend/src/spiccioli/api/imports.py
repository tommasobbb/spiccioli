"""Files shared from other apps. The movements they make reach devices through /v1/changes."""

from fastapi import APIRouter, UploadFile

from spiccioli.api.deps import NowDep, SessionDep, UserDep
from spiccioli.api.schemas import ImportOut
from spiccioli.services import imports

router = APIRouter(tags=["imports"])


@router.post("/imports/satispay")
def import_satispay(file: UploadFile, session: SessionDep, user: UserDep, now: NowDep) -> ImportOut:
    """The .xlsx from Satispay's "Esporta movimenti". Importing the same file again is harmless."""
    content = file.file.read(imports.MAX_IMPORT_BYTES + 1)  # never more than the limit + 1
    result = imports.import_satispay(session, user, content, now=now)
    return ImportOut(
        new=result.new, updated=result.updated, removed=result.removed, skipped=result.skipped
    )
