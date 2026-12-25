# Touch: a high five you can see

When the hands of two people meet, light bursts there: a small flash, then two hoops of light that open tilted in space, white in front and falling apart into the colours of a prism behind. Sparks fly off in the hues of the world and fall slowly, and light runs along both arms. The hoops pass behind the people, and nothing gets over a face.

While two people hold hands, a warm glow clings to their hands and arms, gold close by and rose further out. It breathes with the beat and goes where the hands go.

## For Light and kit, and Engine

- **Draw `touch` as long as `f.touch.z >= 0`,** not only for 1.5 or 4 seconds, or the glow goes out while people still hold hands. The burst ends by itself at 1.5 s, the glow when the hands part or after 30 s. In `bench/space.swift`:

```swift
if let burst, last.touch.z >= 0 { paint(c, layers[2], burst, last, [noise, outline], clears: false) }
```

- **`f.touch.xy` stays where the hands met,** and `z` simply runs on. Where people hold hands now comes from place 0 of every hand in `f.trail`.
- **`f.touch.w` has to stay the same during one burst.** It's also the seed for how the hoops are turned.
- **Reduce Motion:** start `z` at 1.5, then there's only the glow.

## For Cut-out

A touch begins when two hands come closer than about 0.05, and the next one only after they were further apart than 0.10. Not more than three a second, please: each one is a small flash.

## Cost

At `--size 1398x2034` on this Mac, busy with other work: 0.05 to 0.08 ms, most at 0.7 s. A slow run showed 0.10. At a quality of 0.7 or less there's one hoop and fewer sparks. Not measured on a phone.

At most 3 % of the picture brightens during a burst (Aurora, four high fives in two seconds).
