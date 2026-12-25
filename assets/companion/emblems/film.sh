#!/bin/zsh
# film.sh sheet out.png pixels genres casts seconds
# film.sh film pixels genres casts seconds fps > frames.bgra
# film.sh audit pixels casts [genres]
# film.sh cost pixels cast [genres]
set -eu
root="${0:a:h}/../../.."
dir=$(mktemp -d)
trap 'rm -f "$dir"/*; rmdir "$dir"' EXIT
companion="$root/Mai/UI/Companion"
xcrun -sdk macosx metal -O2 "$companion"/{Companion,Aura}.metal "$companion/Effects/Effects.metal" -o "$dir/companion.metallib"
xcrun swiftc -swift-version 6 -O "$root/Mai/UI/Components/CompanionMotion.swift" \
    "$companion"/{CompanionLook,CompanionFrame,CompanionRig,CompanionPartner,CompanionRenderer,DanceMoment}.swift \
    "$companion"/Effects/{DanceEffects,TrunkShape,DancerLight,EffectsPicture,EffectsRenderer}.swift "$root"/Mai/UI/Dance/DanceSpot.swift \
    "$root"/Mai/Services/Motion/{BodyPose,DanceMove,OneEuroFilter,DancerReader,LeadReader}.swift $(find "$companion/Moves" -name '*.swift' 2>/dev/null) "$root/assets/companion/emblems/main.swift" -o "$dir/film"
"$dir/film" "$dir/companion.metallib" "$root/Mai/Resources/Companion" "$@"
