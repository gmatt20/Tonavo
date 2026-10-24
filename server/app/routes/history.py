"""The Dashboard's conversation journal, persisted server-side — see
db/history_entries.sql and app/history/store.py. The server is the
authoritative writer (main.py's /ws/voice, routes/actions.py's
confirm/undo add entries as commands complete); this router only covers
what the client needs to read its history back and manage it — including
deleting it, since persisting someone's calendar conversations means they
need a real way to take that back.
"""

from fastapi import APIRouter, Depends

from app.auth.dependencies import current_user
from app.history import store

router = APIRouter(prefix="/history", tags=["history"])


@router.get("")
async def list_history(user: dict = Depends(current_user)) -> dict:
    entries = await store.list_entries(user["id"])
    return {"entries": entries}


@router.delete("/{entry_id}")
async def delete_entry(entry_id: str, user: dict = Depends(current_user)) -> dict:
    await store.delete_entry(user["id"], entry_id)
    return {"status": "deleted"}


@router.delete("")
async def clear_history(user: dict = Depends(current_user)) -> dict:
    await store.clear_history(user["id"])
    return {"status": "cleared"}
