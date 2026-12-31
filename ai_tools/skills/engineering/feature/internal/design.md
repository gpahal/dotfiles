# Compare two designs

For a choice that is costly to change later: who owns some state, or what one part offers another.

1. Trace the callers, the data and what must always hold.
2. Sketch two designs that really differ. Start each with the code its callers would write, then derive types and functions from that. Use separate agents if that helps them differ.
3. Prefer the one with the smaller interface that hides more. Turn down a design where:
   - two parts write the same state, or keep copies of it
   - a caller must know the storage, transport or framework inside
   - there are two ways to do one thing
   - two lists must be kept in step by hand
4. Save the choice in `.scratch/<slug>/DESIGN.md`: the callers' code, the shape, what you gave up, and why the other lost.
