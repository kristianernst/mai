# Mai — Visual Taste System

Synthesized from **Apple Music (iOS 26/27 Liquid Glass)**, **OpenAI Voice**, and **Teenage Engineering** tactile hardware restraint.

## Core Principles
1. **Atmosphere First, Chrome Last:** A living `MeshGradient` ambient light field shifts smoothly across 5 curated moods (`serene`, `twilight`, `golden`, `focus`, `upbeat`) so every `.glassEffect` surface refracts real chromatic light. No generic neon AI purple.
2. **Two Focused Surfaces (Zero Redundant Controls):**
   - **Companion (Home):** Expressive headphone companion front-and-center + sleek floating Liquid Glass Now Playing pill (acts as the single door into Now Playing & Lyrics).
   - **Now Playing:** Tactile album sleeve with a spinning translucent vinyl peeking behind it, interactive scrubber, Up Next arc sheet, and an in-place Apple Music-style synced lyrics toggle.
3. **Typography:** SF Pro Rounded for titles and synced lyrics, SF Pro for quiet secondary artist labels, monospaced digits strictly for scrubbing timecodes.
4. **Liquid Glass Hierarchy:** Grouped controls live in `GlassEffectContainer` with matched-geometry `glassEffectID` transitions; icons stay crisp neutral ink (`Color.primary`).
