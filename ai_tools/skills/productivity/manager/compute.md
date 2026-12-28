# Shared builds, tests and simulations

Use the [journal helper](journal.md) from the project. Have workers hash inputs and publish or verify outputs. The manager records dependencies and dispatches jobs. Only share deterministic work with fully known inputs. Run live, flaky, secret-dependent or time-sensitive checks separately. Always run required independent CI checks.

## Request work

1. Have a worker prepare a private, frozen directory of all inputs, including uncommitted files, untracked additions, relevant ignored files, lockfiles and modes. Exclude secrets, Git metadata, symlinks and outputs. If any necessary input cannot be represented, use an independent job. Keep the command, exact toolchain, platform, dependency digests, selected cases and relevant nonsecret settings in the description. Use a stable relative working directory. Never include credentials or dump the environment.
2. Run the following with the actual snapshot and description. The returned SHA-256 key identifies this computation. Recompute it if any input changes.

   ```sh
   journal key "$snapshot" '{"deterministic":true,"argv":["make","test"],"platform":"linux-amd64","toolchain":"cc-16","dependencies":"lockfile in snapshot","settings":{"seed":7}}'
   journal "$owner" "$seq" "$event" "$job" compute "$key" filter count
   ```

3. Supply a fresh proposed job ID and one or more consumer task IDs. Use the returned `compute_job`. The first request queues work. An identical request attaches to the existing job under the same lock, including after handoff. Check `computes[key]` for the job, consumers, request count, failure or artifact. Only a newly recorded claim can launch it. Never dispatch the proposed ID just because the request succeeded.
4. Keep a brief with the input location, description and required outputs in a job `note`. Reconcile uncertain claims with host events. If an input changes, withdraw the affected consumer with `JOB withdraw TASK` and register its replacement checks. A task decision marks its checks stale until withdrawn. Keep work running for other consumers. Stop orphaned work only after reconciling the host.

## Run once and share

- Before dispatch, follow [the limits](workers.md#limits). Probe the intended reservation with `heavy --mem 4G --cpus 2 --fits` using actual sizes. On exit 1, try other eligible work if another completion is expected. Otherwise let one worker enter the queue. On exit 2 correct the request. Never bypass the queue.
- Have the compute worker verify the key before and after running against the frozen inputs. Write outputs separately. Run `heavy --mem 4G --cpus 2 --metrics "$fresh_path" -- command args` with the chosen reservation. Record queue and run times, peak source and bytes, exit status and reservation with the evidence. Compare like runs before adjusting sizes. Treat `--mem` as the most the job may use and leave headroom, since `heavy` reserves less once a command has a recorded peak or has run for 30 seconds. Never downsize from missing or sampled peaks alone.
- On success publish one file with `journal publish "$output"`. Use an archive for multiple outputs or a receipt with the input key, results and metrics for a test. Verify with `journal verify "$digest"` before accepting or consuming it. This prints the verified path in the main checkout's private `.scratch/manager-artifacts/`. Use it read-only. Keep it through checkout cleanup. Record the digest alone as the compute job's `done` detail.
- On failure, `stop` with the reason and metrics. Notify all consumers. For a missing or corrupt completed file, record `JOB invalidate REASON`. Retry the key with a fresh proposed job ID after reconciling the prior attempt. Existing consumers follow the retry. Never treat a failed check as optional.
- For simulations, build once. Include the verified build digest, seed and dataset in each shard's key. Register all required shards before accepting the batch. Give each its own output directory and reservation. Retry failed shards independently. A new build digest requires new checks for every affected shard.
