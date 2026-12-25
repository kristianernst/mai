# Prospective comparison

Frozen before challenger implementation. All recordings, metadata and interactions are original synthetic test fixtures, no third-party data or licence required. The baseline uses the original Swift fit and mixer. One shared test draw per seed across histories. Seed ranges 6100..<6116 development and 85100..<85228 held out. No retuning on the second set. In each condition play the chronological prefix once, rank 40 new recordings from unseen artists, then reveal relevance. Identical pools, no post-test updates. Compare paired mean NDCG@8, wins, losses, standard error, top-one relevance, diversity and discovery count. Scope is reranking, not retrieval. Sessions and context are simulated independently of timestamps. Noise randomises training labels, leaving the same test preferences hidden. Sparse means three potentially active plays. Passive means all finishes. There is also a two-genre target. Existing published listeners are regression checks.

Accept only with paired lifts above .05 and two standard errors for stable and situational listeners, positive reversal and detour, passive identical to neutral and random no worse than .02 below the incumbent or neutral (the prior plan's noise margin). Report any negative point estimates. Check context against the same learner without context. Bans and direct requests are hard gates. Planning ceiling 1.05 times incumbent on a quiet machine. Do not claim real listener benefit or enable by default on synthetic evidence alone.

Baseline SHA-256

    5d7e58801dbb941a6aad90c630fc10ecea85f193cc241fa68bada47b2ec5ba49  DJCandidateRanker.swift
    36be7bfad86f8130d27e11c2a80d878e2967ba5da8cc4da6c4686ef63f7f0c72  LocalTasteModel.swift

f097d82f49b8f7b096ab001d999f7d743bc2a44f692867951952432aea3cf7bf  research/taste/Listeners.swift
The only harness change before implementation was passing the same facts table into rankAndMix for the challenger. The generator and metrics are unchanged.
cf399dd483b03120fbce26ab307457adcf3de8be993ee928854d1ed243957774  research/taste/Listeners.swift

# Replication

After opening the 128 results, repeat random feedback alone on 1,024 new seeds 212000..<213024 using identical fixtures, model, scoring and candidate inputs. Run once. Report paired mean and SE separately. No retuning, no substitution for the original point estimate. The owner asks for no loss on random and passive feedback. Leave the challenger off if literal no loss is not demonstrated, or planning is unverified.

SHA-256 of the comparison before combining the Swift sections into the existing model file for inclusion in the app target

    fd8b30191e4a75c96b68eaa3b1082efa138e6a5c30fe9986a9199f8c7f225a4b  Ranking/DJCandidateRanker.swift
    9648baba1b2114e6c6ee2529bbab3691de070bc9a105dc1b870386e35a01f708  Ranking/LocalTasteModel.swift
    5d6036f0456c1947dc22c742be0488972696d2012d167b1455cf2ef294869c8f  Taste/TasteMoment.swift
    f791443c78f54ff6a10fb428874c2466e18aba911e667b76f8bb94231b9a87b5  Taste/TastePattern.swift
    07d8bb59f40d378f9384063c51b5620291153399f26b6b4f5e0083f78ed6d7f3  Taste/TasteProfile.swift
