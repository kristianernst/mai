# What happens with the conversation

A record for the owner, 25 December 2026. It isn't legal advice. [The privacy page](../../../Mai/UI/Profile/PrivacyView.swift) and [the ChatGPT card](../../../Mai/UI/Profile/ChatGPTCard.swift) say the same in the app, and [PrivacyTests](../../../MaiTests/PrivacyTests.swift) hold the app to it.

| What | Why | Where, and how long | Who gets it |
| --- | --- | --- | --- |
| The conversation with a connected model: what somebody said, what Juju did in a word or two, what it answered, when | Follow-ups, and remembering | A file on the iPhone, not in backups, as long as the listening history: 14 days, or 90, or a year. With the history off only in memory, until the app closes | OpenAI, with every request: the newest part, about 12,000 tokens at most. Older parts when the model looks back |
| What they told Juju they like or never want to hear, in their words | So Juju keeps to it | On the iPhone, until they take it back | OpenAI, with every request. Not a block that came from the player (“never play this song”), and no block from before this change |
| Date and time, what's on, the next 40 songs, up to five that just played | “Later”, “what's next?”, “more like the one before” | Not kept with the conversation | OpenAI, with every request. Not with a service that forbids it, and not while music from a private session plays |
| What played in Juju, and what was skipped | Finding a song again, learning | On the iPhone, as long as the listening history | OpenAI, only when the model looks back: 100 songs at most, of the days or words it asks for |
| The list of likes, the library, what Juju learned | Choosing music | On the iPhone | Not OpenAI, unless somebody adds an API key and their music service allows it. Apple Music doesn't. While their liked songs, a dream mix or “only songs I know” play, it sees none of them. A liked song in any other music, or one that has played, is seen like the rest |
| A private session, or distress that Juju notices, with the songs it plays then | | Not kept | Nobody |

**Basis.** I'd call it consent (GDPR Article 6(1)(a)). The card says all this above the button, and Juju works without connecting. Whoever connected earlier is asked with **Allow** and **Don't allow**, and nothing goes out before they answer, not through Siri either. Signing out takes the consent back and deletes the conversation.

**Apple's rules.** What the app reads through MusicKit may go to somebody else only to improve the app for the listener ([Guideline 4.5.2](https://developer.apple.com/app-store/review/guidelines/)), and an app has to say clearly that personal data goes to an AI and ask first (5.1.2). Both are why the question exists.

**Seeing, correcting, deleting.** Notes and blocks are listed under What Juju remembers, each with a button to take it away. The conversation has no page: somebody can ask Juju what they said, and delete it with **Delete what you talked about**. It also goes with **Clear everything**, with signing out, when another person signs in and when the history is turned off. Forgetting a note takes the turns about it along.

## What's new

- What was said used to stay in memory for 45 minutes, and up to four requests went along. Now there's a file, and more goes along.
- Notes and blocks used to stay on the phone. Now they go along with every request.
- Juju writes down what somebody likes without being asked to.
- Titles used to stay on the phone. Now the AI sees what's on, what waits and what played, so it can answer questions about it and work on the queue.
- Whoever connected earlier agreed to less, so they're asked again.

## What the EU AI Act asks

As far as I can see, Juju isn't a high-risk use. That leaves [Article 50](https://digital-strategy.ec.europa.eu/en/faqs/transparency-obligations-under-article-50-ai-act), which applies since 2 August 2026.

| Duty | Where the app does it |
| --- | --- |
| Say that it's an AI, from the first contact | On the start screen until the first song, in Profile, on the privacy page, after signing in, when somebody asks, and in `Care` |
| Mark artificial sound and pictures for machines | Dance videos, in the picture and the metadata. The voice is only described in words |
| Tell people when their feelings are read | Juju doesn't read them. It goes by what somebody says and refuses to guess at anyone's health |
