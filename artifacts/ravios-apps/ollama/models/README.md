# Model archives

Place offline model blob archives here. Referenced from app.json:

- `extra.model_archive`: relative path under the Bundle (e.g. `models/qwen2.5-0.5b.tar`)

The runtime (`seed_model_archive`) extracts into the persistent Docker volume
once (marker `.ravios-model-ready`). Archives are never deleted from the Bundle.
