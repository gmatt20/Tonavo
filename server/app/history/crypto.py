"""Encrypts the actual content of a history entry — what was said, what it
led to, what undoes it — before it's ever written to Supabase. A DB leak,
a leaked service-role key, or someone browsing the table editor should see
ciphertext, not a user's calendar laid bare. Plain status flags like
is_error/undo_direction aren't content and are stored unencrypted so the
server can filter/sort without decrypting every row.

Fernet rather than hand-rolled AES: it's authenticated (tampering is
detected, not just unauthenticated ciphertext) and takes care of the nonce
itself, so there's no footgun around reusing one.
"""

from functools import lru_cache

from cryptography.fernet import Fernet, InvalidToken

from app.config import settings


class HistoryEncryptionNotConfigured(Exception):
    """Raised when HISTORY_ENCRYPTION_KEY is missing — refuse to silently
    store history in the clear rather than degrade privacy quietly.
    """


@lru_cache
def _fernet() -> Fernet:
    if not settings.history_encryption_key:
        raise HistoryEncryptionNotConfigured("HISTORY_ENCRYPTION_KEY is not set.")
    return Fernet(settings.history_encryption_key.encode())


def encrypt(plaintext: str) -> str:
    return _fernet().encrypt(plaintext.encode()).decode()


def decrypt(ciphertext: str) -> str:
    try:
        return _fernet().decrypt(ciphertext.encode()).decode()
    except InvalidToken as exc:
        raise ValueError("History entry could not be decrypted — wrong or rotated key.") from exc
