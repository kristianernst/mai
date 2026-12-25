# Collectible discs

Six discs for behind the cover: black vinyl, a diamond, a pizza, a pool, a storm and a sand garden. Everything is generated from the scripts here. There are no outside textures, models or fonts in the discs.

## Rebuild

Needs Blender 5.3, Xcode's `TextureConverter`, and Python 3 with numpy and Pillow.

```sh
./rebuild.sh
```

It takes well under a minute, doesn't use the GPU, and writes the same bytes every time to `Mai/Resources/Player`. Surfaces painted along the way land in `textures/` and can be deleted.

- `paint.py` draws surfaces from noise and traces the light on the pool floor.
- `discs.py` holds the shapes. `kit.py` is the modelling kit under it.
- `export.py` and `pack.py` write one `.disc` file per item, laid out as the GPU reads it.

## Add a disc

1. Add its shape to `discs.py`, its materials to `FINISHES` in `still.py`, and a line at the end of `export.py`.
2. Add it to `PlayerCatalog.discs` with an ID that will never change. The ID is also its file name.
3. If it needs a new material, add a fragment function named `player<Shader>` in `Mai/UI/Player/Shaders`.

## The turntable

A full record player is finished but not used. It lives in two folders, and nothing outside them depends on it:

- `Mai/UI/Player/Turntable`
- `Mai/Resources/Player/Turntable` (5 MB)

To leave it out of the app, exclude both in `project.yml`. To drop it, delete both, along with `deck.py`, `shelf.py`, `decals.py` and `studies.py` here. To rebuild its files, run `./rebuild.sh turntable`, which bakes light on the GPU for about a minute. `still.py` photographs it in Blender's own renderer.
