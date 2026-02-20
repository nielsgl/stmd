from __future__ import annotations

import os
from dataclasses import dataclass

import dspy


@dataclass(frozen=True)
class FormatterConfig:
    api_key: str
    api_base: str | None
    model: str


@dataclass(frozen=True)
class FormatterResult:
    markdown: str
    debug_transcript: str


def load_config_from_env() -> FormatterConfig:
    api_key = os.getenv("DSPY_API_KEY", "").strip()
    if not api_key:
        raise RuntimeError("DSPY_API_KEY is required.")

    model = os.getenv("DSPY_MODEL", "").strip() or "openai/gpt-4o-mini"
    api_base = os.getenv("DSPY_API_BASE", "").strip() or None
    return FormatterConfig(api_key=api_key, api_base=api_base, model=model)


def format_dictation(dictation: str, config: FormatterConfig) -> FormatterResult:
    dictation = dictation.strip()
    if not dictation:
        raise ValueError("dictation must be a non-empty string")

    class DictationToMarkdown(dspy.Signature):
        """Convert dictated speech into polished markdown."""

        dictation: str = dspy.InputField(desc="raw dictated transcript")
        markdown: str = dspy.OutputField(desc="final polished markdown")
        debug_transcript: str = dspy.OutputField(desc="normalized transcript used for formatting")

    if config.api_base:
        lm = dspy.LM(config.model, api_key=config.api_key, api_base=config.api_base)
    else:
        lm = dspy.LM(config.model, api_key=config.api_key)
    dspy.configure(lm=lm)

    predictor = dspy.Predict(DictationToMarkdown)
    prediction = predictor(dictation=dictation)

    # print(f"{prediction=}")

    markdown = str(getattr(prediction, "markdown", "")).strip()
    debug_transcript = str(getattr(prediction, "debug_transcript", "")).strip() or dictation

    if not markdown:
        raise RuntimeError("DSPy prediction did not include markdown output.")

    return FormatterResult(markdown=markdown, debug_transcript=debug_transcript)
