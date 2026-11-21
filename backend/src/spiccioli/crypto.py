"""Encryption at rest for secrets we must store (bank session ids)."""

from cryptography.fernet import Fernet, InvalidToken


class MissingEncryptionKeyError(RuntimeError):
    def __init__(self) -> None:
        super().__init__("ENCRYPTION_KEY is not set: see .env.example to generate one")


class Cipher:
    def __init__(self, key: str | None) -> None:
        self._fernet = Fernet(key) if key else None

    def encrypt(self, plaintext: str) -> str:
        return self._require().encrypt(plaintext.encode()).decode()

    def decrypt(self, token: str) -> str:
        try:
            return self._require().decrypt(token.encode()).decode()
        except InvalidToken as error:
            raise ValueError("stored secret cannot be decrypted with the current key") from error

    def _require(self) -> Fernet:
        if self._fernet is None:
            raise MissingEncryptionKeyError
        return self._fernet
