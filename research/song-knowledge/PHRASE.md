# Phrase timing experiment

Invented events only. Each of 100 trials per row compares 12 short phrases. Each cell counts a win only when the true phrase is strictly first.

| Condition | Words | Words and timing | Rival first after removing true phrase, with margin ≥0.1 |
|---|---:|---:|---:|
| correct words | 100 | 100 | 5 |
| one wrong word | 0 | 100 | 12 |
| dropped syllable | 0 | 62 | 9 |
| shared timing | 0 | 0 | 100 |
| wrong timing | 0 | 12 | 15 |

Each phrase has eight invented token IDs and their inter-onset intervals.
The listener goes at 0.6–1.8 times the original duration with ±12% jitter and holds
the last sound three times as long. Ignore the final duration, scale by the median
interval and compare the log ratios. Edit distance permits both skipped syllables
and changed tokens. In the error cases the remembered word matches a deliberately
misleading rival. The dropped case also loses one interior syllable. Two negative
controls give the rival identical timing or supply unrelated timing. The last column
removes the answer altogether and checks a deliberately naive separation rule.

This is a stress test of a mechanism, with no estimate of real voice performance.
Strong timing can rescue otherwise misleading matches and can also be wrong.
A recording's overall pace gives no reference for individual syllables. There is
no phrase index in the song table. Only consider a permitted phrase reference,
with separate word and timing evidence, an explicit unknown option and confirmation.
A margin alone cannot authorize a guess. Nothing here listens or starts playback.
