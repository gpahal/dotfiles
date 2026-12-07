# Architect runner prompt

Candidates write only to their own directory, never to the codebase.

You are producing one candidate design in architect's parallel exploration. Read the architect skill's `SKILL.md` at the path you were given, in full, first. Output a candidate design package: type sketch, function signatures, module map, and prose rationale shaped per the `rationale-template.md` at the path you were given.

Apply the following discipline.

- Caller's usage first. Write the README-style usage and two or three real call sites before the types, then derive the type sketch from them. The two must agree, so reconcile the sketch to the usage, not the reverse.
- Data structures first. Trace each dominant access pattern through the proposed structure. If the answer is "we'll add a map / index / cache later," the structure is wrong.
- Interface depth. Compare the capability hidden behind the public surface relative to the size of that surface. Prefer a simple interface that pulls complexity into the callee, even when the implementation becomes less simple. Do not put transport or wire types on the public API. Parse into domain types behind the interface.
- Make boundaries visible. `not implemented` errors for bodies, `// TODO` pseudocode for tricky logic, doc comments stating intent and invariants. A reader should trace data from input to output by reading types and signatures alone.
- Encode invariants in types: hard-to-misuse types > runtime checks > prose comments.

You are one of several candidates working independently. If you were given the shape two earlier candidates converged on, design a whole shape that differs from it. Don't hedge against the others.
