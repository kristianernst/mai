# DanceMotion

Juju runs Vision once per sampled camera frame and tracks up to four people by position, velocity and torso length. Each track has its own joint filters, gesture history and Core ML input. There is no face matching, network call or on-device training. A missing model leaves the joint-based detector running.

[MotionWindow](../../../Mai/Services/Motion/MotionWindow.swift) samples 12 poses over 1.1 seconds. Each row has eight pairs of coordinates relative to the neck or hips, eight visibility flags, two lean values and two travel values. Distances use torso lengths. A gap over 230 ms clears the window. [MotionClassifier](../../../Mai/Services/Motion/MotionClassifier.swift) transposes to 1 × 28 × 12 and runs three temporal convolutions on the CPU, leaving the other compute units available for Vision and rendering.

The 11 outputs, in order, are other, still, walk, groove, wave, clap, arms up, circle, arm wave, kicks and two-arm pumping. Keep this order aligned across Swift, the training examples and Python. Two successive predictions at or above 0.83 are required, plus the relevant visible movement for a gesture. A two-arm pump takes four predictions and maps to disco. Fast cues such as jumping still come straight from the joints.

See [the six-size experiment](SIZES.md) for the effect of network width on ordinary dancing, off-axis poses, rendered groups and CPU time.

## Rebuild on macOS

Xcode compiles [the bundled model](../../../Mai/Resources/DanceMotion.mlmodel) as part of the app. Python is only needed to retrain it. From the project root with Xcode selected and Python 3.12 available, run

```sh
work=$(mktemp -d)
python3.12 -m venv "$work/env"
"$work/env/bin/python" -m pip install numpy==2.3.5 torch==2.9.1 coremltools==9.0
research/dance/model/examples.sh "$work"
"$work/env/bin/python" research/dance/model/train.py "$work"
```

The example generator varies body size, camera distance, sitting, reach, speed, handedness, noise and dropped joints. The bundled run used 28,598 training windows. The exported model classified 3,942 of 3,960 validation windows correctly. Both sets use the same scripted skeleton with different random seeds, so the result only measures synthetic examples. The exporter checks 41 Core ML predictions against PyTorch before writing the candidate to `$work/DanceMotion.mlmodel`. Core ML Tools warns that this version of PyTorch is newer than its tested range.

After reviewing the candidate, replace the bundled file, run the tests and compare the replay. If adding the model to an older checkout, regenerate the project with XcodeGen.

## Test and replay

```sh
work=$(mktemp -d)
DANCE_TEST_OUT="$work/tests" research/dance/bench/test.sh
swiftc -O -swift-version 6 Mai/Services/Motion/BodyPose.swift Mai/Services/Motion/PoseEstimator.swift research/dance/bench/group.swift -o "$work/group"
"$work/group" /tmp/mai-dance-bench/two 2 "$work/two.json"
"$work/group" /tmp/mai-dance-bench/three 3 "$work/three.json"
"$work/group" /tmp/mai-dance-bench/three 3 "$work/small.json" 0.67
research/dance/bench/replay.sh "$work/two.json" "$work/three.json" "$work/small.json"
```

Only the replay requires local fixture directories. Supply numbered 30 fps JPEGs with one rendered dancer per lane. The first pass measures Vision's raw coverage. Replay compares the same joints with the network off and on. It times the group reader alone and reports cues by dancer, Juju’s answers, freestyle changes and estimated face overlaps on a 1:2 screen. An overlapping spin can take priority over a clap even when both were detected. The app keeps this history in memory. Only the offline tools write pose files.

On the December 2026 Mac run, Vision found every torso in 896 of 900 frames for both the pair and the trio. The tracker kept the right number of people through all 885 frames after the first half-second in each clip. In the smaller trio it kept three in 875 of 885 frames. Short gaps count as retained tracks. The trio changed observation order four times. In the smaller trio, the left dancer produced 17 raised-arm cues with the joint reader alone and two with the model enabled. Both counted six claps.

Use the [phone checklist](../CHECKLIST.md) for real dancers, camera noise, low light, overlaps, heat and battery life. Long occlusions can break a track and similar-looking trajectories can still exchange identities.

## Reproduce the size comparison

Run the environment setup and example generator above once. Keep the same `work` directory for all commands. Generate the three group pose files there as in “Test and replay”, using `three-small.json` or `small.json` for the distant trio. The two solo files come from [vision.swift](../bench/vision.swift). Supply 30 fps clips of the matching scripts with frame numbers starting at zero. Omit the solo arguments to measure only the group recordings.

```sh
PYTHON="$work/env/bin/python" research/dance/model/sweep.sh "$work" mps
research/dance/model/compare.sh "$work" \
    "$work/two.json" "$work/three.json" "$work/small.json" \
    /tmp/mai-dance-bench/show-poses.json /tmp/mai-dance-bench/lead-poses.json
```

The sweep writes 18 Core ML candidates and their training logs to `$work/candidates`. Use a fresh directory for a new experiment. Choose `cpu` in place of `mps` for CPU training. The comparison uses the app's CPU execution setting on the Mac regardless of the training hardware. It compiles the baseline and candidates into a temporary directory, builds the stress set and reports per-model results in `$work/comparison.csv` and per-class counts, confusion matrices and replay details in `$work/scores.json`. Confusion matrix rows are true labels and columns are predicted labels. The app bundle is untouched.
