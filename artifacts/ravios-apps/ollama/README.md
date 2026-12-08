# Ollama Bundle

Layout (Bundle SSOT):

```
ollama/
├── app.json
├── image/           ← Docker image archive (e.g. ravi-ollama-cpu.tar)
├── models/          ← offline model archives (see models/README.md)
├── config/
├── configs/         ← runtime-managed (created on first start if needed)
├── scripts/
└── assets/
```

`app.json` controls identity, ports, volumes, environment and `extra.model_*`.
