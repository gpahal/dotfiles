---
name: internal-tdd
description: Implement test-first in red-green cycles.
---

Use only for explicit test-first implementation. Name the public interfaces under test before writing tests. Reuse interfaces agreed through feature, including a shown plan the user asked to build. Otherwise use the question tool to confirm each proposed interface and what it catches or misses. Resolve open design choices first.

1. Pick one behavior on a critical path. Test it through the agreed public interface with an independent expectation from the spec or a known example. Avoid private methods, internal mocks, side channels or assertions computed like the implementation.
2. Observe the expected failure. Write just enough code to pass. Check regressions. Repeat one slice at a time. Defer refactoring to review.
3. For [mocking](mocking.md), verify external boundary behavior against real responses, types or contracts. See [examples](tests.md) for test design. Report passing behaviors and gaps.
