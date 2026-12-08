# Ollama application Bundle

## Purpose

This directory contains the RaviOS Ollama Bundle manifest and optional offline image/model seed assets.

## Bundle contents

| Path | Responsibility |
|---|---|
| `app.json` | Bundle identity, image/container, port, runtime resources, persistent model volume and offline model metadata |
| `image/` | Optional offline Docker image archive |
| `models/` | Optional offline model archive and supporting manifest data |
| `README.md` | Bundle-specific layout and behavior |

The current manifest identifies version `1.2.0`, image `ravi-ollama:cpu`, container `ravi-ollama`, CLI alias `ollama`, and port mapping `11434:11434`. It declares a persistent volume `ravios-data-ollama` mounted at `/models` and references a Qwen 2.5 0.5B model archive. Recheck `app.json` before relying on these details after changes.

## Runtime behavior

The current manifest disables autostart, requests no display/GPU/audio resources, joins `ravios-net`, and sets Ollama to listen on `0.0.0.0:11434`. Model storage is directed to `/models`. `OLLAMA_VULKAN` is currently set to `false`; do not infer GPU/Vulkan support from the presence of a GPU-capable host.

## Development and validation

- Keep manifest fields aligned with the active Bundle validator/runtime.
- Keep large image/model archives optional and reproducible; do not add generated archives to patches unless explicitly requested.
- Validate the Bundle and verify image/model archive names and paths.
- On target, test container startup, API reachability, model availability and persistence independently.
- Record CPU/GPU mode and model-specific performance only when actually measured.

See [model assets README](models/README.md) and [Application management](../../../docs/operations/application-management.md).
