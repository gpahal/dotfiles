# Compare boundaries

Work only in the feature's scratch folder. Trace callers, ownership, data flow and invariants. Read existing DESIGN.md before revising it. Note constraints in the design. For a requested history investigation read the why skill at `../why/SKILL.md` from the installed feature directory.

1. Sketch two distinct answers to the main ownership or interface decision in `design/candidates/<n>/`. Follow the [candidate brief](runner-prompt.md) and [template](rationale-template.md). Work serially by default. If parallel exploration is authorized, give independent workers the constraints, separate output locations and absolute paths to `internal/design.md`, `internal/runner-prompt.md` and `internal/rationale-template.md`, resolved from the feature directory. If both converge, vary the key decision.
2. Screen for [red flags](design-red-flags.md). Prefer a small public interface that hides complexity. Combine the best parts in DESIGN.md. Record the rejected alternative and why. Link the result from the spec.
3. Return to planning without writing implementation files. Revisit the decision if new constraints invalidate it, especially repeated workaround patterns, casts or ownership leaks.
