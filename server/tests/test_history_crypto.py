from unittest.mock import patch

import pytest

from app.history import crypto


def test_encrypt_decrypt_roundtrip():
    ciphertext = crypto.encrypt("What's on my calendar for November?")

    assert ciphertext != "What's on my calendar for November?"
    assert crypto.decrypt(ciphertext) == "What's on my calendar for November?"


def test_decrypt_rejects_tampered_ciphertext():
    ciphertext = crypto.encrypt("Cancel my 3pm")
    tampered = ciphertext[:-4] + "abcd"

    with pytest.raises(ValueError):
        crypto.decrypt(tampered)


def test_raises_when_key_is_not_configured():
    crypto._fernet.cache_clear()
    try:
        with patch("app.history.crypto.settings") as mock_settings:
            mock_settings.history_encryption_key = ""
            with pytest.raises(crypto.HistoryEncryptionNotConfigured):
                crypto.encrypt("hello")
    finally:
        crypto._fernet.cache_clear()
