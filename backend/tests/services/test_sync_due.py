"""The background job: one transaction per connection, the policy decides who fetches."""

import datetime as dt

from sqlalchemy import Engine
from sqlalchemy.orm import Session

from spiccioli.crypto import Cipher
from spiccioli.db.models import User
from spiccioli.db.session import make_session_factory
from spiccioli.domain.sync_policy import SyncBlock, SyncOutcome
from spiccioli.providers.fake import FakeProvider
from spiccioli.services.sync import sync_due_connections
from tests.conftest import NOW
from tests.services.test_sync import connect


def test_sync_due_runs_only_connections_past_the_interval(
    db: Session, engine: Engine, provider: FakeProvider, cipher: Cipher, user: User
) -> None:
    connect(db, provider, cipher, user)
    db.commit()
    factory = make_session_factory(engine)

    too_soon = sync_due_connections(
        factory, provider, cipher, now=NOW + dt.timedelta(hours=2), initial_history_days=7
    )
    due = sync_due_connections(
        factory, provider, cipher, now=NOW + dt.timedelta(hours=7), initial_history_days=7
    )

    assert [(r.outcome, r.block) for r in too_soon] == [(SyncOutcome.BLOCKED, SyncBlock.TOO_SOON)]
    assert [r.outcome for r in due] == [SyncOutcome.SUCCESS]
