# Continue with ChatGPT

Read [SHARED.md](SHARED.md) first. Its rules apply to you, with these changes: Stage, Profile and Auras are done, so their files belong to the lead now. Dance is still working on `Mai/UI/Dance`, `Mai/Services/Motion` and `Mai/UI/Companion`.

## What the owner said, 23 December 2026

> Btw, ChatGPT supports logging in with that. I figure we can make the agent work w that too? And also build it as a first class mcp or a2a to talk to agents via the app or something like it?? I feel that could be a nice feature to think of too. Annoying thing would be if we had to exit mai and go to our other agent app to then go back to Mai etc!

You build the first half: signing in with ChatGPT and answering with it. Talking to other agents comes later and isn't yours, but don't build anything that would block it.

## What it should feel like

- In Profile there's one card: **Use your ChatGPT plan**, with the button **Continue with ChatGPT**. One sign-in, one short confirmation, done.
- After that, “Ask anything” means anything. “Why is this song so sad?”, “who plays the drums here?”, “what's a good wine with the pasta?” get a short spoken answer. The music goes on underneath, as it does for every reply today.
- Hard music requests that Mai's own code can't settle go to the better model too. Everything that is handled in code today stays there, because it's faster, private and right.
- Signed out, nothing changes. On-device stays the default.
- KEEP IT SIMPLE. No model picker, no settings page of its own.

## What OpenAI allows

Read these yourself before you design anything. They're the only source that counts:

- https://developers.openai.com/siwc/llms-full.txt (everything in one file, also at `/tmp/mai-probe/siwc/llms-full.txt`)
- `…/siwc/token-sharing-open-source.md`, and below it `sign-in.md`, `models-and-inference.md`, `profiles-and-sessions.md`, `errors-and-recovery.md`, `preview-limitations.md`, `token-reference.md`
- `…/siwc/ui-ux-guidelines.md`
- https://openai.com/policies/sign-in-with-chatgpt-terms/

What matters most, as I read it on 23 December 2026. Correct me if I'm wrong:

- This route is for open-source and locally run apps. The first sign-in uses `client_id=dynamic_agent_client`, and the callback returns the real client ID. The callback has to be `http://127.0.0.1:<port>/auth/callback`, so the app runs a tiny listener while the sign-in page is open.
- The app's own process stays in front while `ASWebAuthenticationSession` shows the page, so a loopback listener in Mai can answer. Bind it to loopback only, accept one request, check the path and the state, then close it. Let its answer page lead to `mai://chatgpt` so the sheet closes by itself. **Prove that this works in the simulator early**, with a fake sign-in page. If it doesn't, stop and say so before building the rest.
- Inference is `POST https://api.openai.com/v1/responses` with the OAuth token, `store: false`, `stream: true`, and no `temperature`, `max_output_tokens` or `previous_response_id`. Function tools have to be sent the way `preview-limitations.md` says.
- Choose the model from the account's own list. Prefer a fast one. An answer that takes ten seconds is a bad answer for a DJ.
- Tokens stay on the device, in the Keychain. Signing out revokes them.

## What to build

- New folder `Mai/Services/ChatGPT/`: the account (observable, like `SpotifyAccount`), the sign-in with its listener, and a small streaming client for the Responses API.
- `Mai/Services/Agent/CloudAPIAgent.swift` is yours for this task. Today it calls chat completions with the owner's API key. Move it to the Responses API and let it work with either the key or the ChatGPT plan. Keep its behaviour and its tests.
- General questions. Today the agents only return music actions or a line to say. Find the smallest change that lets a question be answered well: short, spoken, honest about not knowing. Web search only if the plan allows it, and then name the source on screen.
- The card in `Mai/UI/Profile/PrivacyView.swift` or next to it, wherever it belongs. Look at how that page is built and keep its voice. Use OpenAI's approved wording and button, a **Manage usage** link, and a small sign that an answer came from ChatGPT.
- `MaiOrchestrator.swift` stays mine. Give me an exact patch for it, as small as possible. It uses `settings.hasCloudAPIKey` in six places.

## Privacy and law (GDPR, EU AI Act)

- Opt-in. Before the first sign-in, say in two or three plain sentences what is sent: the question, the last few exchanges, and the song that's playing. Leave out the listening history, unless the question is about it and the listener agreed.
- With Spotify as the source, nothing from Spotify's catalogue may reach the model. Its policy forbids it. The listener's own words are fine.
- In a private session nothing goes to the cloud.
- Say what is AI. Signing out deletes the tokens, the name and the email.

## You can't sign in

Nobody but the owner can use the owner's account, and you must never ask for it. So:

- Build a small fake OpenAI for the tests: authorize, token, JWKS, models and a streaming response, including every error in `errors-and-recovery.md` that needs its own message.
- Add a stub like `MAI_SPOTIFY_STUB`, for looking at the signed-in screens in the simulator.
- List exactly what the owner has to try on the phone, in order.

## Hand over

`research/chatgpt/HANDOVER.md` with the wiring, what was measured, open risks and the phone checklist. Tests in `MaiTests/ChatGPT*.swift`. Screenshots of every new screen, light and dark, closed and open Duo. Then copy your files into the project within one go and finish with a short report.
