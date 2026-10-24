from pydantic_settings import BaseSettings, SettingsConfigDict


class Settings(BaseSettings):
    model_config = SettingsConfigDict(env_file=".env", extra="ignore")

    deepgram_api_key: str = ""
    anthropic_api_key: str = ""
    intent_model: str = "claude-haiku-4-5-20251001"
    # Flux TTS voice, "flux-{voice}-{language}". Full voice list: Deepgram docs.
    tts_model: str = "flux-alexis-en"

    google_client_id: str = ""
    google_client_secret: str = ""
    google_redirect_uri: str = "http://localhost:8000/auth/google/callback"

    supabase_url: str = ""
    supabase_anon_key: str = ""
    supabase_service_role_key: str = ""

    # Fernet key (generate with `Fernet.generate_key()`) encrypting
    # transcript/summary/undo content before it's written to
    # history_entries — see app/history/crypto.py. Losing this key makes
    # every stored row permanently unreadable; there is no recovery.
    history_encryption_key: str = ""


settings = Settings()
