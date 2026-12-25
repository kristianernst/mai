# Pi inside Juju

Juju runs the [Pi agent loop](https://github.com/earendil-works/pi/blob/main/packages/agent/README.md) on iPhone for connected requests. The model still needs internet. Apple’s on-device model and automatic mixes keep their own paths.

## A connected request

1. Swift checks Care and privacy first. Private requests stay on the phone. Swift handles sign-in and sends model requests directly to OpenAI.
2. [PhonePi](../../../Mai/Services/Agent/PhonePi.swift) loads the [bundled code](../../../Mai/Resources/PhonePi.txt) in a fresh [JavaScriptCore](https://developer.apple.com/documentation/javascriptcore) context. [The loop](loop.js) receives the allowed tool definitions and proposed calls. Swift keeps account credentials, the original conversation, encrypted reasoning items and final replies outside JavaScript.
3. Pi checks the arguments against Juju’s schemas and runs calls in order. It rejects a call if validation would change its arguments. Swift performs each allowed search or stages an edit. Pi returns the results to Swift for the next model request. The model can search again.
4. Only Juju applies the draft. A new request or a switch to private listening can interrupt the turn. Catalogue numbers expire at the end of the turn.

## Check the current app

Run these from the project root. They use the checked-in resources and Juju’s usual iOS toolchain.

```sh
research/agent/try-agent pi
research/agent/try-agent pi all
research/agent/try-agent pi phone
```

The first command runs `ChatGPTAgentTests` and `ChatGPTRoutingTests` with a scripted provider. Extra arguments after `pi` go directly to `./verify`. The second command runs the full suite. The third builds an unsigned iPhone Release without installing it.

The [earlier checks](checks.txt) cover the isolated prototype. Scripted responses cannot establish live account access or model quality. Playback and thermal behavior need a physical device.

## Reproduce the earlier benchmark

Run `research/agent/try-agent` without `pi` for the [all-agent experiment](../HANDOVER.md). It prints the temporary copy’s path, applies [the candidate](../agent.patch) there and runs the full suite. Use `research/agent/try-agent ask "play some disco >> add 20 more songs"` for a single conversation. The handover describes how to undo the later guards for the measured version.

## Rebuild the resources

Only maintainers regenerating the bundle need Node, a global npm installation of Pi 1.4.0 with TypeBox 1.3.27, and Bun 1.3.14. Run `research/agent/phone/bundle --check` to compare a fresh build with the checked-in code and [licenses](../../../Mai/Resources/PhonePi-Licenses.txt). Run [the bundler](bundle) without `--check` to replace both files. The [compatibility layer](platform.js) supports JSON and inline schemas.
