# Juju's icon

Stereo stands in the glowing arch of an old jukebox. The arch runs through its pink pads, so it's also the band of a pair of headphones.

1. `still.swift` renders Stereo and Chirp at 4096 pixels with the app's own renderer. Build it like `../companion/emblems/film.sh` builds `main.swift`, with `CompanionPartner.swift` added.
2. Clean the coat: scale to 2048, mix in 45% of a 5-pixel median, lift the shadows (gamma 0.78, Chirp 0.86) and save as `clean-stereo.png` and `clean-chirp.png`.
3. `draw.swift` draws five versions and a sheet with all of them at real sizes. The app uses `crisp-m-night.png`.
