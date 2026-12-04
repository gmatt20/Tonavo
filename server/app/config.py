from pydantic_settings import BaseSettings, SettingsConfigDict


class Settings(BaseSettings):
    model_config = SettingsConfigDict(env_file=".env", extra="ignore")

    deepgram_api_key: str = ""
    anthropic_api_key: str = ""
    # Haiku 5.5: 59/60 on the accuracy set — the one miss is a genuinely
    # ambiguous "next Tuesday" it correctly flagged rather than guessed — at
    # p50 ~1.1s and ~$0.008/command, versus Sonnet 5's 60/60 at ~2.6s and
    # ~$0.014. Re-run scripts/bench_accuracy.py before changing this.
    intent_model: str = "claude-haiku-5-5"
    # How commands are resolved: "oneshot" (one forced tool call, the original
    # path) or "agent" (the tool-using loop in app/agent). Both answer with the
    # same message, so the app doesn't care. See server/evals/NOTEBOOK.md.
    resolver: str = "agent"
    agent_model: str = "claude-haiku-5-5"
    # Measured on the eval sets: low matched medium on accuracy and was faster.
    agent_effort: str = "low"
    #: "adaptive" (the model's default) or "disabled" — see NOTEBOOK.md, iteration 3.
    agent_thinking: str = "adaptive"
    # Web search costs $0.01 a search on top of tokens (about ten commands'
    # worth), so it has its own budget inside the $20/month ceiling: at most
    # global_search_limit_per_day * $0.01 * 30 ≈ $9/month. Fetching a page is
    # free apart from tokens.
    web_search_enabled: bool = True
    search_limit_per_day: int = 10
    global_search_limit_per_day: int = 30
    web_search_max_uses: int = 3
    web_fetch_max_uses: int = 4
    # Flux TTS voice, "flux-{voice}-{language}". Full voice list: Deepgram docs.
    tts_model: str = "flux-alexis-en"
    # Spoken replies are off. Tonavo is speech in, results on screen: nothing
    # needs reading aloud, and synthesis is billed per use and was the one
    # path with no cap. While this is false /speak refuses and the command
    # paths never synthesize, whatever a client asks for.
    tts_enabled: bool = False

    # Usage limits — see app/rate_limit.py. All counted per signed-in user except
    # the global ceiling. Voice also spends the command budget, so the voice
    # numbers only ever tighten it.
    command_limit_per_hour: int = 40
    command_limit_per_day: int = 200
    voice_limit_per_day: int = 30
    voice_limit_per_week: int = 120
    # The spend backstop: every command from every user. Sized from a $20/month
    # budget at a deliberately pessimistic ~$0.01 per command (Deepgram plus the
    # model) — about 66 a day, rounded to 70. Replace the guess with the measured
    # cost per command once there is usage data.
    global_command_limit_per_day: int = 70
    # One push-to-talk command is a sentence, not a dictation. Audio past this is
    # ignored, and the session is cut off if it runs this long plus a grace
    # period with no end-of-audio sentinel.
    voice_max_seconds: int = 30
    # How long a socket may sit open before sending its handshake.
    voice_handshake_timeout_seconds: int = 10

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
