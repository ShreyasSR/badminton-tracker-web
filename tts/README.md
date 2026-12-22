# tts: voice → match result experiments

Notebook: `voice_score.ipynb` (Gemini Decisions API, model `gemini-decision-2`).

```bash
cd tts
cp .env.example .env      # then put your key in GEMINI_API_KEY
uv sync
uv run jupyter lab        # open voice_score.ipynb
```

`.env`, `.venv/` and `recordings/` are git-ignored. Versions live in `pyproject.toml` (locked in `uv.lock`).
