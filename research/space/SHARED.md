# Space: the auras of Dance with me

Read this first, then your own brief. You're one of about 35 agents who build this at the same time.

## What the owner wants

> create super nice space auras for the dance with me feature. Extreme detail and polish!!! … make it super "go viral" capable. My idea is to create these auras based on the song playing and super smooth transitions between them. … I'm thinking multiple depths and layers to make it awesome

Juju is a living jukebox, a small furry DJ on the iPhone (called Mai in the code). In *Dance with me* the front camera sees somebody dance, and Juju dances next to them. From now on the room gives way and they dance **in space**. Every kind of music has its own world. The song drives it, changing songs flies you from one world into the next, and a clip of it should make people ask "what app is this?".

Standing taste: "First class ios app." "Animations has to be perfect." "KEEP IT SIMPLE!!!" Movement feels physical. Nothing pointless on screen.

## Newest word from the owner, 23 December, 17:40

> More hues and lights please. Make it feel truly magical!!

This goes before every note that asked you to take colour or light away. "Fewer" still counts for *things*. For light and colour it's now: more, richer, alive.

- **More hues, in one harmony.** Not three colours but seven to nine: the main one, its neighbours on both sides, and one opposite as a surprise. Light changes its hue as it fades, for example from white gold through rose into violet and blue, instead of only getting darker. Shadows have a colour too.
- **More lights, of three kinds:** one large source, two or three coloured ones that move with the music, and hundreds of tiny ones at every depth: glints, sparkling dust, lights far away. Beams in the haze, halos, light that falls on things and makes them glow from inside.
- **Iridescence** wherever light grazes something: soap film, pearl, opal, oil on water, ice, the grooves of a record. Colours that change as things turn are what looks like magic.
- **Light answers.** Every beat sends light somewhere. Hands leave light behind (`f.trail`). The drop is a wave of colour that runs through all the hues of the world, and the picture stays in a new key of colour afterwards. Every eight bars the key moves on.
- **The aura is living light:** at least three hues that flow through it, bright on the side of the world's light, a second colour shimmering on the other.
- **Why it doesn't turn into soup:** at every moment one colour leads, each hue has its own place, the face stays calm, and somewhere it's really dark. Without dark no light shines.

## Every world has a leader (23 December, 20:25)

The hues are there. But at the drop 13 of 20 worlds are mostly violet, magenta and pink, so side by side the set turns into one purple evening. Keep every hue you have, and let this one lead, above all at the drop:

| Leads | Surprise | World |
| --- | --- | --- |
| magenta, pink | mint, cyan, gold | Candy Galaxy, Retro Sun, Mirrorball |
| wine | peacock blue | Velvet |
| green, turquoise | rose | Aurora |
| ice blue, white | gold | Pulsar |
| deep blue, warm windows | one spectrum in the glass | Snow Globe |
| blue | amber lamp | Still Rain |
| turquoise | coral belly | Deep Blue |
| a perfectly black hole | the whole spectrum around it, blue-white, violet, rose, gold | Eclipse |
| red gold | teal | Supernova |
| gold | rose, then petrol | Midnight Ring, Fireworks |
| orange | teal, green air | Twin Suns, Vinyl Belt, Campfire Sky |
| saffron | emerald | Colour Burst |
| brass | sapphire | Orrery |
| from the cover | its opposite | Stardust |
| changes every eight bars | | Arcade |

**A leader never means less colour.** The owner asked for more hues and lights, and that stands above everything. If your world gets poorer because one hue leads, go back.

The full rainbow rim around a large circle belongs to Candy Galaxy alone, and in its own way to Eclipse.

**Light from hands** is what people make themselves, so it has to be the best light in the picture: hot and thin at the hand, wider and dimmer with age, torn before it ends, and made of *your world's* matter. Never two blunt sticks. The kit gets `ink()` for that.

## What it has to feel like

- **Deep.** At least five depths: stars, gas, bodies such as planets, light that hugs the dancer, and things that pass in front of the lens. They slide against each other when the dancer moves (`layer()` does it). Things have a scale: some are huge and far, some tiny and near.
- **Lit.** One clear light, with dark that stays dark. Real space photographs and good film work are the bar, not a screensaver. No evenly noisy wallpaper, no rainbow soup, no lens-flare kitsch. One idea a frame that you'd remember.
- **The dancer is the star.** The brightest and calmest place in the picture is around them. The busy parts leave room for the body, the arms and the face. Never anything over a face.
- **Musical.** Everything moves with the beat, the bass, the drop and the held breath before it. A quiet song must look quiet. Loops may never show.
- **Alive at every moment.** In any second of a 15-second clip something happens that you'd want to see again. The first second already stops a thumb.

## The kit

The shaders are in `Mai/UI/Space/Shaders/`, where the app, the bench and the checks read them. Everything else is in `research/space/`.

- `Space.h` is the contract: what a world gets in every picture (`Frame`) and three functions it gives back (`back`, `aura`, `front`). It also has noise, colour, stars and depth tools. Coordinates are heights of the view, (0, 0) in the middle, y up. Colours are linear and may go above 1. Everything returned is premultiplied.
- `Stage.metal` puts the picture together: room, back, aura, dancer, bloom, front. Only its owner changes it.
- `stardust.metal` is a first, simple example. Yours has to be much better.
- `bench/space.swift` films a world with a rendered dancer. It's built already: `/tmp/juju-space-bench/space`. It reads the shaders when it starts, so there's nothing to compile. The top of the file lists every option.

```sh
S=/tmp/juju-space-bench/space; W=/Users/kristianernst/.t3/projects/mai/Mai/UI/Space/Shaders
$S $W/yours.metal --out /tmp/space-yours/a.png --from 14 --song drop --stills 0.3,1.2,2.4,4,5.6,6.05,6.4,7,8.5,10,12,14   # look at it
$S $W/yours.metal --out /tmp/space-yours/a.mp4 --from 14 --song drop --seconds 16                                           # film it
$S $W/yours.metal --cost --size 1398x2034                                                                                   # GPU time
```

The dancer: `--from 0` stands still, 5–20 grooves and raises arms, 25 spins, 30 jumps, `--footage /tmp/juju-space-bench/lead` has somebody leading (helicopter arm, robot, kicks, bow, disco). Look at your pictures with your own eyes (open the PNG with your file-reading tool), again and again. That's the job.

## Limits

- **Time on the GPU.** At `--size 1398x2034` on this Mac: `back` up to 0.35 ms, `aura` 0.12, `front` 0.08. A phone needs about ten times as long, and Juju's fur needs its share. At `f.view.w` (quality) 0.4 it should cost about 70 % and still look good. During a change two worlds run at once.
- **Flashes.** Nothing large may flash more than three times a second, and no large saturated red flashes. Big light rises within 60 ms and falls over at least 250. `f.mood.z` (drop) may be bright once.
- **Faces** stay clear. Reduce Motion gets a still version, so everything has to look good when `time` hardly moves.
- **Files.** Change only what your brief says is yours. Need something from the kit? Ask in your final message, or write the exact lines into your notes. Work in the project folder for your own files, and in `/tmp/space-NAME/` for everything else. Don't run git, don't touch `Mai.xcodeproj` or `bridge/`.
- **The Mac is close to its limit (20:20): 200 programs waiting, memory nearly full.** Only one simulator for each of you, switched off (`xcrun simctl shutdown`) whenever you don't need it for a few minutes. One render at a time, `nice -n 10`, and small pictures (540x960) until the last look. Music plays from this Mac for the owner, so it may never stutter.
- **The Mac** is shared by all of you. `nice` long jobs, films at most 20 seconds, no loops that render for minutes. While `pgrep -x LeagueofLegends` finds a process, render stills only. The Mac stays muted.
- **Privacy.** The camera's pictures, the cut-out and the joints live in memory only. Nothing is stored or sent, and nothing is guessed about the person. An aura belongs to the *song*, never to somebody's feelings or character. No names, no project details and no pictures in anything you send to the web. Only your own shaders and drawings, no copied assets or code with an unclear licence.
- **Text** for people is short, friendly and plain English.

## What the first round taught us

- **The light on the body isn't an even line.** Strong where the world's light comes from, and on the other side only a shimmer of a second colour. An even line looks like a sticker's outline.
- **Nothing may look drawn.** No neat spirals, no drops or leaves like icons, no stamped craters, no lines of the same width, no equal distances. Nature varies size, distance, sharpness and brightness.
- **A depth only counts if somebody sees it:** another size, sharpness, contrast and speed, and haze in front of what's far away.
- **Something new happens every four bars,** also after the drop. About a third of the drop's light stays for a while.
- **Big, simple shapes win.** Look at every picture 120 pixels wide as well.
- **Leave room at the lower right,** Juju is there. Nothing dark close to the lens unless everybody sees at once what it is.
- **Quality 0.4: about 70 % of the full cost is fine.** On a hot phone the engine also draws `back` with fewer pixels, so don't take away what makes your picture.
- **Hands leave a trail:** `f.trail` holds the last 1.6 seconds of both hands (see `APP.md`, coming with the next kit). People who can draw in the air with light will show it to others.
- **Hues written into your shader stand still.** The Director turns the five colours every eight bars and at a drop, and leans them towards the cover (`DIRECTOR.md`). So take your hues from `shades()` or `f.colours`, or turn your own ones along with them.
- **Up to four people dance together** (`APP.md`, 20:15). Take the light of hands from a loop over `hands(f)` instead of 0 and 1 as soon as the kit has it, keep every one of `heads` clear, and look at your world once with `--people 2`. It should feel like a party and stay readable.
- **Echoes are yours to choose:** `// echoes: 0.4` at the top of your file, from 0 (none) to 1 (the default).
- **The drop is a clock:** `mood.z` falls in a straight line from 1 to 0 over exactly eight beats, so `(1 - f.mood.z) * 8 / f.beat.w` is the time since the drop in seconds.
- `kit/NEWS.md` says what's new in the kit. `REVIEW-FEED.md`, `REVIEW-ART.md` and `REVIEW-MOTION.md` say what critics saw.

## How to work

1. Look at the best references you can find or remember for your subject, and decide on *one* strong picture. Sketch it fast and ugly.
2. Then at least six rounds of: render, look closely, write down the three worst things, fix them. Check it large (1080x1920), small like on a phone in a feed, in motion, in the calm song, at the drop, in the dark room, and with the dancer's arms up.
3. Take things away. Then polish what's left: edges, falloffs, colour in the shadows, how things start and end, banding, shimmering, loops.
4. Finish with films in `/Users/kristianernst/.t3/projects/mai/build/verify-artifacts/space/`, and a final message under 150 words: what it is, the link to the film, what it costs, and what you'd still improve.

Critics will look at everything afterwards, and you'll get their notes.
