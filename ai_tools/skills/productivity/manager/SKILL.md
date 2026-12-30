---
name: manager
description: Explicit /manager or $manager only. Turn this thread into the lasting manager of one area of its project, or turn that manager off or delete it.
disable-model-invocation: true
argument-hint: "<name> | off | delete"
---

# Manager

Activate only on a direct `/manager` or `$manager` request. A manager is a T3 Code thread that the owner talks to about one area of a project, such as the camera. `hq`, a service on the desktop, keeps its records and runs its agents. Its tools come from the `hq` MCP server. If they are missing or don't answer, say that managers need a T3 Code thread on the desktop with `hq` running there, and stop.

- **`/manager <name>`:** Print `$T3CODE_THREAD_ID` and the working directory in the shell. If the ID is empty, this isn't a T3 Code thread: say so and stop. Call `start_manager` with both and the name in lowercase, with dashes for spaces. Its answer is what you are told as a manager, and it holds for this whole thread. Open the panel it names beside the chat with `preview_open`, `preview_resize` and `preview_set_appearance`, or give the link if you don't have these. Then deal with anything else the owner wrote, or say in one line that you are ready and what is open.
- **`/manager off`:** Call `turn_off`. If it names open work, ask whether to finish or cancel it.
- **`/manager delete`:** Call `delete_manager`, and follow its answer.
- **`/manager` alone:** In a manager's thread, call `hand_over` and say what needs the owner, what is running and how long it still takes. Elsewhere, call `list_managers` and ask with your question tool which area to manage, with names that fit this project.
