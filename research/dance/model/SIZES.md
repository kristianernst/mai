# How much does a larger dance model help?

**Keep the current 64 KiB model as the default. Try the 217 KiB candidate `w96-s179` next on a phone.** This run classified 99.08% of settled group frames correctly, compared with 97.61% for the app. It reduced unanswered group frames from 70 to 27 and kept the same three false cues. The four-person reader took 0.234 ms at p95 on the Mac, compared with 0.206 ms for the app.

This is a candidate selected after looking at the results. At 217 KiB the three runs ranged from 92.31% to 99.08% on group frames. A fresh recording with real dancers would be a better test of the winning run. Changing the network width alone cannot recover a dancer that Vision missed or repair a tracking mix-up.

The app and both shortlisted files, `w96-s179` and `w192-s419`, each passed the same 77 native macOS dance tests in separate XCTest bundles. The iOS app still includes only its original model.

## Results on 24 December 2026

The app row measures the existing file. The other rows show the mean of three newly trained models at each size, including a fresh baseline at 64 KiB. Parentheses show the range across runs. [Per-model measurements](size-results.csv) include class scores, timing and file hashes.

| File | Parameters | Original | Harder (range) | Wide angle | Group | Four dancers p95 |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| App · 64 KiB | 16,299 | 99.55% | 88.13% | 77.27% | 97.61% | 0.206 ms |
| 21 KiB | 5,275 | 99.32% | 83.85% (82.9–84.7) | 69.32% | 89.95% | 0.199 ms |
| 64 KiB | 16,299 | 99.49% | 87.97% (87.4–88.4) | 76.61% | 91.61% | 0.200 ms |
| 217 KiB | 55,627 | 99.49% | 89.45% (89.0–89.9) | 80.33% | 95.73% | 0.232 ms |
| 792 KiB | 203,403 | 99.49% | 89.74% (89.2–90.3) | 80.62% | 95.94% | 0.296 ms |
| 2.95 MiB | 775,435 | 99.53% | 88.64% (88.0–89.0) | 77.87% | 95.66% | 0.578 ms |
| 11.53 MiB | 3,025,419 | 99.55% | 89.16% (88.9–89.3) | 79.42% | 96.74% | 2.334 ms |

The 792 KiB models led on harder windows, including 69.56% on ordinary dancing versus the app’s 65.28%. Their best stress run, `w192-s419`, reached 90.31% overall, but it withheld its decision on 266 of the 274 settled still frames in the rendered clips. The 217 KiB candidate withheld two. On the hardest camera angles, both sizes helped. Increasing to 11.53 MiB cost about eleven times as much reader time as the app and brought no further gain in average stress accuracy.

All 19 files recovered the 24 claps, seven jumps and six spins. The rapid joint-based rules remain active in each case. The app and all three 217 KiB runs produced three false cues each during ordinary dancing. The 792 KiB runs produced three, six and three respectively. The app’s extra cues were two arm raises and one wave in the distant trio. These fixtures reuse choreography, so the counts do not estimate a live error rate.

## What changed

We widened the three temporal convolutions together. For width *w* their channel counts are *w*, *w* and *2w/3*. Each model sees the same 12 samples, 28 features and 11 labels. This changes classification capacity. Vision, track matching, the action window, voting threshold, rapid gesture rules and freestyle remain fixed.

All widths trained on the same 28,598 examples for 22 epochs with AdamW, batch size 256, learning rate 0.003 with cosine decay, and 0.015 label smoothing. Within each of three seeds (73, 179, 419) the batch order is identical across widths. The 18 models trained on the M2 Ultra GPU using PyTorch MPS. Each export passed a PyTorch versus Core ML probability comparison on 41 windows. The separate app row uses the actual bundled CPU-trained file. Retraining with the default command reproduced its model parameters. The 64 KiB sweep row measures three fresh runs of that architecture.

## How to read the results

- **Original** and **harder** are top-choice accuracy before applying the confidence threshold. The original 3,960 validation windows use the training generator with a different seed. The 3,168 harder windows cover all 11 classes equally across 10, 15, 24 and 30 frames per second. Every performance includes correlated joint noise, one skipped source frame and 280–430 ms with one arm or leg partly hidden. The camera angles are 0–10°, 15–30° and 35–50°. The last group makes up the 1,056 wide-angle cases. The stress set shares the skeleton with training.
- **Group** measures the actual reader on stored Vision output from a rendered pair, a trio and a smaller version of the trio. It uses 2,925 settled dancer-frames, omitting the first 1.8 seconds and final 0.35 seconds of each movement. An absent person or a withheld prediction counts as a miss. Nearby frames are correlated and the same choreography appears in multiple clips. These are fixed lanes, so the score says little about identity through long crossings.
- **Events** use those three clips and two solo routines. A clap, spin or jump counts when the same performer generates the cue within 200 ms of its scripted time. False cues count discrete reader events over 207.2 dancer-seconds of nodding, grooving and partying. A detected cue does not guarantee a separate animation when several dancers move at once.
- **Time** measures the optimized Swift group reader and CPU-only Core ML on an Apple M2 Ultra, with one or four dancers sampled together at 10 Hz. Each of three shuffled passes drops 20 warm-up frames and times the next 240. The reported p95 is the median of the runs’ 95th percentiles over 720 frames per model. The number excludes Vision, rendering and model loading. It does not measure phone battery use, heat or end-to-end delay.
- **Size** is the source Core ML file in binary units. Compiled bundle size and resident memory differ.

[Reproduce the measurements](README.md#reproduce-the-size-comparison) with the same rendered fixtures. Real dancers under varied lighting and physical phone timings are still needed before choosing a new default.
