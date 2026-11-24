"""Connections as a use case: what the API cannot easily set up."""

from cryptography.fernet import Fernet
from sqlalchemy.orm import Session

from spiccioli.crypto import Cipher
from spiccioli.db.models import User
from spiccioli.domain.account import ConnectionStatus
from spiccioli.providers.fake import FakeProvider
from spiccioli.services.connections import disconnect
from tests.conftest import NOW
from tests.services.test_sync import connect


def test_a_connection_with_an_unreadable_session_can_still_be_disconnected(
    db: Session, provider: FakeProvider, cipher: Cipher, user: User
) -> None:
    connection = connect(db, provider, cipher, user)
    connection.encrypted_session = Cipher(Fernet.generate_key().decode()).encrypt("old-session")

    disconnect(db, provider, cipher, user, connection.id, purge=False, now=NOW)

    assert connection.status is ConnectionStatus.DISCONNECTED
    assert connection.encrypted_session is None
    assert connection.deleted_at == NOW
    assert provider.session_valid  # nothing to close with: the consent expires on its own
