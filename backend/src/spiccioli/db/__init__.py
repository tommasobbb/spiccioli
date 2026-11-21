"""Database adapter: SQLAlchemy engine, sessions and ORM models."""

# Registers the before_flush listener that stamps synced rows with a version, for every Session.
from spiccioli.db import versioning as versioning
