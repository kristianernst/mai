# Collectible discs

Six discs for behind the cover: black vinyl, a diamond, a pizza, a pool, a storm and a sand garden. Everything is generated from the scripts here. There are no outside textures, models or fonts in the discs.

## Rebuild

Needs Blender 5.3, Xcode's `TextureConverter`, and Python 3 with numpy and Pillow. Blender is only here for its Python, which has OpenVDB.

```sh
./rebuild.sh
```

It takes about ten seconds, doesn't use the GPU, and writes the same bytes every time to `Mai/Resources/Player`.

- `paint.py` draws surfaces from noise and traces the light on the pool floor.
- `discs.py` holds the shapes. `kit.py` is the modelling kit under it.
- `export.py` and `pack.py` write one `.disc` file per disc, laid out as the GPU reads it.

## Add a disc

1. Add its shape to `discs.py`, its materials to `FINISHES` and a line to `DISCS` in `export.py`, and its name to `rebuild.sh`.
2. Add it to `PlayerCatalog.discs` with an ID that will never change. The ID is also its file name.
3. If it needs a new material, add a fragment function named `player<Shader>` in `Mai/UI/Player/Shaders`.
