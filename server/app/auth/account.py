"""Account removal is server-only and always targets the verified session owner."""

from app.auth.supabase import get_supabase_client


async def delete_account(user_id: str) -> None:
    client = await get_supabase_client()
    # Both app tables reference auth.users with ON DELETE CASCADE. Hard
    # deletion removes their rows together with the auth account, without
    # touching events in Google Calendar or exposing the service-role key.
    await client.auth.admin.delete_user(user_id, should_soft_delete=False)
