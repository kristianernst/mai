# Pi inside Juju

Juju runs [Pi Durable](https://www.npmjs.com/package/@earendil-works/pi-durable) on the iPhone for connected requests. It checks the model's calls, puts them in order and writes the conversation into a file. The model still needs internet. Apple's on-device model and automatic mixes keep their own paths.

## A connected request

1. Swift checks Care and privacy first. It handles sign-in and sends the model requests to OpenAI itself.
2. [PhonePi](../../../Mai/Services/Agent/PhonePi.swift) opens the [bundled code](../../../Mai/Resources/PhonePi.txt) in a fresh [JavaScriptCore](https://developer.apple.com/documentation/javascriptcore) context, on the database of the [ConversationStore](../../../Mai/Services/Agent/ConversationStore.swift). There's no network and no account in there. Its code is [conversation.js](conversation.js), and [platform.js](platform.js) adds what JavaScriptCore lacks.
3. Pi writes down what was said and asks Swift for the model's answer. It checks each call against Juju's schemas and hands it to Swift, one after the other. A call that would need a conversion is turned down, and the model isn't told its arguments again.
4. After the answer Pi lets go of the file. Only Juju applies the draft.

Every step is one database transaction. If the app is killed in between, the file is as it was after the last step. The next request ends what was left open and never carries it out.

## What is in the file

| | In the file | The model sees it |
| --- | --- | --- |
| What they said, and when | Yes | While it fits into about 12,000 tokens, oldest out first |
| What was done, in a line (“play: some disco”) | Yes | The same |
| What the model answered | Yes | The same |
| The calls with their arguments | Until `keep` writes the file anew | Only during their own request |
| What a tool gave back, the model's sealed reasoning | Never | Only during their own request |
| Instructions, notes, what plays | Never | With each request, beside the conversation |

Pi can't delete. `keep` writes a new file with nothing but the first three rows of the turns that may stay, and puts it in the place of the old one. `deleteAll` removes the file. It's protected and kept out of backups like the listening history. `turns()` reads Pi's table `entries` directly, because starting Pi for that would take ten times as long. `ConversationStoreTests` fails if a new version of Pi changes it.

A damaged file, or one from a newer Juju, is replaced by an empty one. One that can't be read, as before the first unlock, is left alone, and the conversation lives in memory until it can.

Pi's own summaries, retries, telemetry and attribution headers are off. It has no way to reach a model by itself.

## Check it

```sh
./verify ConversationStoreTests
research/agent/try-agent pi
research/agent/try-agent pi phone
```

The second command runs `ChatGPTAgentTests` and `ChatGPTRoutingTests` with a scripted provider. Extra arguments after `pi` go to `./verify`. The third builds an unsigned iPhone Release without installing it. Scripted answers say nothing about a real account or how good a model is.

Measured on 25 December 2026 in the simulator, on a busy Mac, as time on the processor:

| | Median |
| --- | --- |
| Loading the code | 12 ms |
| Loading and opening the conversation | 18 ms |
| A whole request with one call, loading and opening included | 64 ms |
| The same after 300 others | 68 ms at best |
| Memory while a request runs | about 8 MB, given back afterwards |
| The file | 5 KB a request, 1 KB after `keep` |
| `keep` with 300 turns, and with 7,300 | 0.1 s and 1.1 s, so not on the main thread |
| The app | 0.2 MB larger than with Pi 1.4.0, about 0.07 MB of it to download |

A phone doesn't let JavaScriptCore compile. Without its compiler the times on the Mac were the same. On a real phone nobody has measured it yet.

## Rebuild the resources

Only for a new version of Pi or a change to the two scripts here. With Node installed, run [`research/agent/phone/bundle`](bundle). It installs exactly what [package-lock.json](package-lock.json) names, the bundler too, without running any of the packages' own scripts, so everybody gets the same bytes. `bundle --check` compares them with the checked-in [code](../../../Mai/Resources/PhonePi.txt) and [licences](../../../Mai/Resources/PhonePi-Licenses.txt). It stops when a package or a copyright line isn't covered by [LICENSE.txt](LICENSE.txt).
