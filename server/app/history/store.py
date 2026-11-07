"""Persists the Dashboard's conversation journal — see db/history_entries.sql.
Content fields are encrypted before writing and decrypted after reading;
see app/history/crypto.py. Follows the same shape as
app/auth/google_tokens.py: a thin wrapper over the service-role Supabase
client, every call explicitly scoped to one user so a mistake elsewhere
can't leak one user's history into another's.
"""

import json

from app.auth.supabase import get_supabase_client
from app.history.crypto import decrypt, encrypt

_TABLE = "history_entries"


def _decode_row(row: dict) -> dict:
    return {
        "id": row["id"],
        "created_at": row["created_at"],
        "transcript": decrypt(row["transcript_encrypted"]),
        "summary": decrypt(row["summary_encrypted"]),
        "is_error": row["is_error"],
        "undo": json.loads(decrypt(row["undo_encrypted"])) if row["undo_encrypted"] else [],
        "undo_direction": row["undo_direction"],
        "conversation_id": row.get("conversation_id"),
    }


async def insert_entry(
    user_id: str, transcript: str, summary: str, is_error: bool, undo: list[dict],
    conversation_id: str | None = None,
) -> dict:
    client = await get_supabase_client()
    result = (
        await client.table(_TABLE)
        .insert(
            {
                "user_id": user_id,
                "transcript_encrypted": encrypt(transcript),
                "summary_encrypted": encrypt(summary),
                "undo_encrypted": encrypt(json.dumps(undo)) if undo else None,
                "is_error": is_error,
                "conversation_id": conversation_id,
            }
        )
        .execute()
    )
    return _decode_row(result.data[0])


async def list_entries(user_id: str, limit: int = 200) -> list[dict]:
    client = await get_supabase_client()
    result = (
        await client.table(_TABLE)
        .select("*")
        .eq("user_id", user_id)
        .order("created_at", desc=True)
        .limit(limit)
        .execute()
    )
    return [_decode_row(row) for row in result.data]


async def update_undo(user_id: str, entry_id: str, undo: list[dict], direction: str) -> dict | None:
    """Overwrites an entry's undo state with the redo payload a just-run
    undo/redo produced. Scoped to the owning user, so a client can never
    touch another user's entry even if it somehow got hold of its id.
    """
    client = await get_supabase_client()
    result = (
        await client.table(_TABLE)
        .update({"undo_encrypted": encrypt(json.dumps(undo)) if undo else None, "undo_direction": direction})
        .eq("id", entry_id)
        .eq("user_id", user_id)
        .execute()
    )
    return _decode_row(result.data[0]) if result.data else None


async def delete_entry(user_id: str, entry_id: str) -> None:
    client = await get_supabase_client()
    await client.table(_TABLE).delete().eq("id", entry_id).eq("user_id", user_id).execute()


async def clear_history(user_id: str) -> None:
    client = await get_supabase_client()
    await client.table(_TABLE).delete().eq("user_id", user_id).execute()
