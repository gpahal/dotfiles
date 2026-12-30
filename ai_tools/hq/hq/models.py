"""Which model does a job. models.json has the owner's table: each job's choices, best first, where
the models of one choice are equal and the one with more of its limit left goes first.
"""

import json
import pathlib

FILE = pathlib.Path(__file__).with_name("models.json")
# Below this much of a limit, a model would stop halfway through a job
LEAST_LEFT = 3
KINDS_THAT_WRITE = ("build", "fix")


class Models:
    def __init__(self, file=None):
        table = json.loads(pathlib.Path(file or FILE).read_text())
        self.models, self.jobs = table["models"], table["jobs"]

    def company(self, used):
        """The company behind a job's saved model, such as 'Opus high on claudeBackup'."""
        return self.models.get(used.partition(" on ")[0], {}).get("company")

    def companies(self, jobs):
        """Who wrote the code. An agent that didn't finish leaves code too, and one that never started none."""
        return {self.company(job["model"]) for job in jobs if job["kind"] in KINDS_THAT_WRITE and job["thread_id"]}

    def pick(self, kind, limits, wrote=(), avoid=(), turn=0):
        """The model for a job as 'name on provider', or None while none is free.

        wrote are the companies whose code is in the ticket, and avoid the models that just failed at
        this very step or are already reviewing it. turn moves the audit to the next choice.
        """
        choices = self.jobs[kind]
        if turn:
            choices = choices[turn % len(choices):] + choices[:turn % len(choices)]
        for equal in choices:
            free = []
            for name in equal:
                model = self.models[name]
                if kind == "review" and model["company"] in wrote:
                    continue
                # A third company writing would leave nobody to review
                if kind in KINDS_THAT_WRITE and len(set(wrote) | {model["company"]}) > 2:
                    continue
                for provider in model["on"]:
                    used = f"{name} on {provider}"
                    left = limits.get(provider, 100)
                    if used not in avoid and left >= LEAST_LEFT:
                        free.append((left, used))
            if free:
                return max(free, key=lambda found: found[0])[1]
        return None

    def selection(self, used):
        """How T3 Code is told which model to run."""
        name, _, provider = used.partition(" on ")
        model = self.models[name]
        return {"instanceId": provider, "model": model["model"], "options": model["options"]}
