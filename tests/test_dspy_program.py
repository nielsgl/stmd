from stmd.dspy_program import FormatterConfig, load_config_from_env


def test_load_config_from_env_uses_defaults(monkeypatch):
    monkeypatch.setenv("DSPY_API_KEY", "secret-key")
    monkeypatch.delenv("DSPY_MODEL", raising=False)
    monkeypatch.delenv("DSPY_API_BASE", raising=False)

    config = load_config_from_env()

    assert config == FormatterConfig(
        api_key="secret-key",
        api_base=None,
        model="openai/gpt-4o-mini",
    )


def test_load_config_from_env_requires_api_key(monkeypatch):
    monkeypatch.delenv("DSPY_API_KEY", raising=False)

    try:
        load_config_from_env()
    except RuntimeError as exc:
        assert "DSPY_API_KEY is required" in str(exc)
    else:
        raise AssertionError("Expected RuntimeError when DSPY_API_KEY is missing")
