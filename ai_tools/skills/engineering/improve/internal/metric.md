# Compare measurements

Choose one repeatable command. Fix the workload, environment, units, direction and work count. Before optimizing, show the evaluator distinguishes a known good case from a bad one. Require passing regression checks. Avoid competing benchmarks.

Use three runs per measurement. Record the median and spread (maximum minus minimum). Compare each candidate with the last kept result, initially the baseline. Keep a change only if its median improves by more than the previous spread, the work count is unchanged and all protected checks pass. Reject skipped work, noisy ties and regressions even when the number crosses the target. Confirm success by remeasuring the kept state under the same conditions.
