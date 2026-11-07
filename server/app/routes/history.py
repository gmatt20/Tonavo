"""The Dashboard's conversation journal, persisted server-side — see
db/history_entries.sql and app/history/store.py. Deliberately separate
from main.py's /ws/voice and routes/actions.py's confirm/undo, which only
ever run one calendar operation at a time: a single voice command or
confirm batch can touch several events, and a single undo/redo tap can
replay several undo payloads, so folding a history write into each of
those calls would either fragment one logical event into several rows or
race when several calls land for the same entry. Instead, the client
calls here once it has the full picture — one POST per command/confirm
batch, one PATCH per undo/redo tap — after whichever calendar operations
it needed are done.
"""

from fastapi import APIRouter, Depends, HTTPException
from pydantic import BaseModel

from app.auth.dependencies import current_user
from app.history import store

router = APIRouter(prefix="/history", tags=["history"])


class CreateHistoryPayload(BaseModel):
    transcript: str
    summary: str
    is_error: bool = False
    undo: list[dict] = []
    # Groups this entry with the rest of its widget session — see
    # db/history_entries.sql. Client-generated, not server-validated beyond
    # shape; absent on an entry outside any active conversation.
    conversation_id: str | None = None


class UpdateUndoPayload(BaseModel):
    undo: list[dict]
    undo_direction: str


@router.get("")
async def list_history(user: dict = Depends(current_user)) -> dict:
    entries = await store.list_entries(user["id"])
    return {"entries": entries}


@router.post("")
async def create_entry(payload: CreateHistoryPayload, user: dict = Depends(current_user)) -> dict:
    return await store.insert_entry(
        user["id"], payload.transcript, payload.summary, payload.is_error, payload.undo, payload.conversation_id
    )


@router.patch("/{entry_id}")
async def update_entry_undo(
    entry_id: str, payload: UpdateUndoPayload, user: dict = Depends(current_user)
) -> dict:
    entry = await store.update_undo(user["id"], entry_id, payload.undo, payload.undo_direction)
    if entry is None:
        raise HTTPException(status_code=404, detail="History entry not found.")
    return entry


@router.delete("/{entry_id}")
async def delete_entry(entry_id: str, user: dict = Depends(current_user)) -> dict:
    await store.delete_entry(user["id"], entry_id)
    return {"status": "deleted"}


@router.delete("")
async def clear_history(user: dict = Depends(current_user)) -> dict:
    await store.clear_history(user["id"])
    return {"status": "cleared"}
