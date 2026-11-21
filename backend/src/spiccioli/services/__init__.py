"""Use cases. They orchestrate domain rules, the database and providers.

Services never commit: the caller (an API request, the CLI) owns the transaction.
"""
