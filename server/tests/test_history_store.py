import json
from unittest.mock import AsyncMock, MagicMock, patch

from app.history import crypto, store


def _mock_client() -> MagicMock:
    client = MagicMock()
    client.table.return_value.insert.return_value.execute = AsyncMock()
    client.table.return_value.select.return_value.eq.return_value.order.return_value.limit.return_value.execute = (
        AsyncMock()
    )
    client.table.return_value.update.return_value.eq.return_value.eq.return_value.execute = AsyncMock()
    delete_eq = client.table.return_value.delete.return_value.eq
    delete_eq.return_value.execute = AsyncMock()  # delete().eq(...).execute() — clear_history
    delete_eq.return_value.eq.return_value.execute = AsyncMock()  # delete().eq(...).eq(...).execute() — delete_entry
    return client


def _row(**overrides) -> dict:
    row = {
        "id": "entry_1",
        "created_at": "2026-11-01T00:00:00Z",
        "transcript_encrypted": crypto.encrypt("Move my 3pm to Thursday"),
        "summary_encrypted": crypto.encrypt("Done."),
        "undo_encrypted": crypto.encrypt(json.dumps([{"type": "update_event", "event_id": "evt_1"}])),
        "is_error": False,
        "undo_direction": "undo",
    }
    row.update(overrides)
    return row


@patch("app.history.store.get_supabase_client", new_callable=AsyncMock)
async def test_insert_entry_encrypts_content_before_writing(mock_get_client):
    client = _mock_client()
    client.table.return_value.insert.return_value.execute.return_value.data = [_row()]
    mock_get_client.return_value = client

    result = await store.insert_entry(
        "user_1", "Move my 3pm to Thursday", "Done.", False, [{"type": "update_event", "event_id": "evt_1"}]
    )

    inserted = client.table.return_value.insert.call_args[0][0]
    assert inserted["user_id"] == "user_1"
    assert inserted["transcript_encrypted"] != "Move my 3pm to Thursday"
    assert crypto.decrypt(inserted["transcript_encrypted"]) == "Move my 3pm to Thursday"
    assert result["transcript"] == "Move my 3pm to Thursday"
    assert result["undo"] == [{"type": "update_event", "event_id": "evt_1"}]


@patch("app.history.store.get_supabase_client", new_callable=AsyncMock)
async def test_insert_entry_with_no_undo_stores_null(mock_get_client):
    client = _mock_client()
    client.table.return_value.insert.return_value.execute.return_value.data = [_row(undo_encrypted=None)]
    mock_get_client.return_value = client

    result = await store.insert_entry("user_1", "What's today?", "Nothing scheduled.", False, [])

    inserted = client.table.return_value.insert.call_args[0][0]
    assert inserted["undo_encrypted"] is None
    assert result["undo"] == []


@patch("app.history.store.get_supabase_client", new_callable=AsyncMock)
async def test_insert_entry_stores_the_conversation_id_when_given(mock_get_client):
    client = _mock_client()
    client.table.return_value.insert.return_value.execute.return_value.data = [
        _row(conversation_id="11111111-1111-1111-1111-111111111111")
    ]
    mock_get_client.return_value = client

    result = await store.insert_entry(
        "user_1", "Move my 3pm to Thursday", "Done.", False, [], "11111111-1111-1111-1111-111111111111"
    )

    inserted = client.table.return_value.insert.call_args[0][0]
    assert inserted["conversation_id"] == "11111111-1111-1111-1111-111111111111"
    assert result["conversation_id"] == "11111111-1111-1111-1111-111111111111"


@patch("app.history.store.get_supabase_client", new_callable=AsyncMock)
async def test_insert_entry_omits_conversation_id_by_default(mock_get_client):
    client = _mock_client()
    client.table.return_value.insert.return_value.execute.return_value.data = [_row()]
    mock_get_client.return_value = client

    await store.insert_entry("user_1", "What's today?", "Nothing scheduled.", False, [])

    inserted = client.table.return_value.insert.call_args[0][0]
    assert inserted["conversation_id"] is None


@patch("app.history.store.get_supabase_client", new_callable=AsyncMock)
async def test_list_entries_decrypts_every_row_scoped_to_the_user(mock_get_client):
    client = _mock_client()
    chain = client.table.return_value.select.return_value.eq.return_value.order.return_value.limit
    chain.return_value.execute.return_value.data = [_row()]
    mock_get_client.return_value = client

    entries = await store.list_entries("user_1")

    client.table.return_value.select.return_value.eq.assert_called_once_with("user_id", "user_1")
    assert entries[0]["transcript"] == "Move my 3pm to Thursday"
    assert entries[0]["summary"] == "Done."


@patch("app.history.store.get_supabase_client", new_callable=AsyncMock)
async def test_update_undo_scopes_to_both_entry_and_user(mock_get_client):
    client = _mock_client()
    chain = client.table.return_value.update.return_value.eq.return_value.eq
    chain.return_value.execute.return_value.data = [_row(undo_direction="redo")]
    mock_get_client.return_value = client

    result = await store.update_undo(
        "user_1", "entry_1", [{"type": "delete_event", "event_id": "evt_new"}], "redo"
    )

    assert result["undo_direction"] == "redo"
    first_eq = client.table.return_value.update.return_value.eq
    first_eq.assert_called_once_with("id", "entry_1")
    first_eq.return_value.eq.assert_called_once_with("user_id", "user_1")


@patch("app.history.store.get_supabase_client", new_callable=AsyncMock)
async def test_update_undo_returns_none_when_not_found(mock_get_client):
    client = _mock_client()
    client.table.return_value.update.return_value.eq.return_value.eq.return_value.execute.return_value.data = []
    mock_get_client.return_value = client

    assert await store.update_undo("user_1", "missing", [], "undo") is None


@patch("app.history.store.get_supabase_client", new_callable=AsyncMock)
async def test_delete_entry_scopes_to_both_entry_and_user(mock_get_client):
    client = _mock_client()
    mock_get_client.return_value = client

    await store.delete_entry("user_1", "entry_1")

    delete_eq = client.table.return_value.delete.return_value.eq
    delete_eq.assert_called_once_with("id", "entry_1")
    delete_eq.return_value.eq.assert_called_once_with("user_id", "user_1")


@patch("app.history.store.get_supabase_client", new_callable=AsyncMock)
async def test_clear_history_scopes_to_the_user(mock_get_client):
    client = _mock_client()
    mock_get_client.return_value = client

    await store.clear_history("user_1")

    client.table.return_value.delete.return_value.eq.assert_called_once_with("user_id", "user_1")
