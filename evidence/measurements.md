# Measurements: five deployment strategies

All numbers come from runs on 2026-12-01 on one machine (Windows 11, Docker Desktop 28.4.0 with Compose v2.39.4, scripts run from WSL2 bash).
Each value links to the evidence file that contains the command and its complete output.

Probe: `probe.sh` (one request every 0.1 s, 2 s curl timeout). Where the exact length of an outage mattered, a timestamped
probe (`tools/tsprobe.sh`) was run as well, because one unanswered request can take up to the 2 s timeout, so
"unreachable × 0.1 s" underestimates the downtime.

## Comparison table

| | Regular | Blue-green | Canary | Rolling | A/B testing |
|---|---|---|---|---|---|
| **Downtime (good version)** | 3 unreachable / 300 (≈ 0.3 s by the lab method); **1.65 s** measured gap ([1.4](task-1-regular-downtime.txt)) | **0** (0 / 300) ([2.3](task-2-bluegreen-switch.txt)) | **0** (0 errors in 1600 routed requests during the 2.0.0 rollout) ([3.3](task-3-canary-rollout.txt)) | **0** (0 / 600) ([4.2](task-4-rolling-success.txt)) | not a release, no switch measured (both variants run all the time) |
| **Downtime with a slow start (`READY_DELAY=5`)** | 3 unreachable / 300; **1.38 s** measured gap: no longer than without the delay, because without a router the port receives traffic before `/health` is ready ([1.4](task-1-regular-downtime.txt)) | – | – | – | – |
| **Requests lost during the deployment** | 3 / 300 and 3 / 300 (probe.sh); 4 / 150 and 2 / 150 (timestamped) | 0 / 300 | 0 (router log) | 0 / 600 (batch of 1), 0 / 450 (batch of 2) ([Q1](task-4-rolling-batch-comparison.txt)) | – |
| **Broken release (`2.1.0-broken`, health never OK)** | all users served by the unverified release for **33.8 s** (257 requests), plus 2 outages (1.68 s + 1.59 s, 7 requests unanswered) ([1.5](task-1-regular-failed-rollback.txt)) | **0 users**: switch refused, 400 / 400 answers from the live 2.0.0 ([2.5](task-2-bluegreen-failures.txt)) | (not run: the canary is not added to the router before it is healthy) | **0 users**: rollout stopped at the first instance, 250 / 250 answers from 2.0.0 ([4.3](task-4-rolling-broken.txt)) | – |
| **Flaky release, 50 % errors (`2.2.0-flaky`)** | 44 / 400 requests (11.0 %) answered by it in a 5.3 s window, 15 HTTP 500 + 6 unreachable; then rollback ([comparison](task-3-comparison-regular-flaky.txt)) | 0 users: smoke test failed, switch refused ([2.5](task-2-bluegreen-failures.txt)) | **14 / 400 requests (3.5 %)** reached the canary, **3 failed (0.75 %)**; aborted at the 5 % step ([3.4](task-3-canary-abort.txt)) | **not stopped**: 355 answers from it in **81.7 s**, **167 HTTP 500** of 734 requests (22.8 %) ([4.4](task-4-rolling-flaky-rollback.txt)) | – |
| **Flaky release, 5 % errors (`2.3.0-flaky5`)** | – | smoke test caught it in 2 of 3 attempts; in the 3rd the switch happened and **all** users got it: 35 answers, 2 HTTP 500, until the rollback ([2.5](task-2-bluegreen-failures.txt)) | – | – | – |
| **Rollback time** | ≈ 37.75 s from deploy start to the old version back (30 s health timeout + recreate), **with a second outage of 1.59 s** ([1.5](task-1-regular-failed-rollback.txt)) | **1.5 s** (`switch.sh`, incl. `nginx -t`), 0 requests lost ([2.4](task-2-bluegreen-rollback.txt)) | **1.7 s** (`set-canary.sh 0`), 0 requests lost ([rollback](task-3-canary-rollback-time.txt)) | **45.8 s** (`rolling.sh deploy 1.0.0`, another gradual rollout); 192 flaky answers / 85 HTTP 500 during it ([4.4](task-4-rolling-flaky-rollback.txt)) | switch off the variant: router config + reload, same mechanism as the canary (not measured separately) |
| **Duration of a good deployment** | 7.1 s (script) | 10.9 s (script; users switched at once) | 1 min 48 s (4 steps × 400 requests) | 44.0–45.0 s (4 replicas, batch of 1); 25.9 s (batch of 2) | days to weeks in reality; here 1500–4000 simulated users |
| **Resources used** | 1 app container | 2 app containers (blue + green) + router: **double** | 2 app containers (stable + canary) + router | 4 replicas + **1 surge** (max 5 sampled) + router; 6 with a batch of 2 | 2 variants + router |

## Other measured values

### Canary (Task 3)
- Share at 10 % with 300 requests: 27, 28, 33, 30 canary answers (9.0 %, 9.3 %, 11.0 %, 10.0 %); at 50 %: 147 / 300 (49 %).
- Share at 10 % with only 30 requests: 8, 4, 4, 4, 4 canary answers (26.7 %, 13.3 %, 13.3 %, 13.3 %, 13.3 %). ([3.2](task-3-canary-manual.txt))
- Measured canary error rate of the 50 %-flaky version at the 5 % step: 21.4 % (3 / 14) in 3.4, 29.4 % in the CI scenario run locally: far from the true 50 % because of the small sample.

### A/B testing (Task 5)
| Experiment | A visitors / conv. / rate | B visitors / conv. / rate | z | Result |
|---|---|---|---|---|
| 10 % vs 14 %, 1500 users, 50/50 ([5.3](task-5-ab-experiment.txt)) | 732 / 85 / 11.61 % | 768 / 112 / 14.58 % | 1.70 | not significant |
| 10 % vs 14 %, 4000 users planned in advance ([planned](task-5-ab-planned-sample.txt)) | 1987 / 194 / 9.76 % | 2013 / 255 / 12.67 % | 2.91 | significant |
| 10 % vs 14 %, 1500 users, B gets 10 % ([5.4.3](task-5-ab-split.txt)) | 1349 / 109 / 8.08 % | 151 / 26 / 17.22 % | 3.72 | significant, but B's 95 % interval is 11.20–23.24 % (±6.02 points) |
| A/A (10 % vs 10 %), 5 runs × 1500 users ([5.4.1](task-5-ab-aa-test.txt)) | – | – | 2.89, −0.18, 0.48, −0.89, 1.13 | **1 of 5** "significant" (a false positive) |
| Peeking, 10 batches × 200 users ([5.4.2](task-5-ab-peeking.txt)) | – | – | 0.42, −0.65, 0.09, 0.80, 1.52, **2.50**, 1.82, **2.22**, **2.03**, **2.62** | crosses 1.96 at batch 6, falls back at batch 7 |

### Rolling, one vs. two at a time (Task 4, question 1)
| | batch of 1 (surge 1 / unavailable 0) | batch of 2 (surge 2 / unavailable 0) |
|---|---|---|
| duration | 45.0 s | 25.9 s |
| app containers (sampled every 0.5 s) | 4–5 | 4–6 |
| unreachable / errors | 0 / 450 | 0 / 450 |
| ([evidence](task-4-rolling-batch-comparison.txt)) | | |

### CI (Task 6)
| Run | Where | Result | Run ID / artifacts |
|---|---|---|---|
| `blue-green`, `rolling`, `canary-abort` | local ([evidence](task-6-local-scenarios.txt)) | all PASSED (127 / 0 failed, 378 / 0 failed, abort at 29.4 %) | – |
| blue-green broken on purpose | local ([evidence](task-6-deliberate-failure-local.txt)) | FAILED at `assert_final_version` (0 failed requests, but the final version was 2.1.0) | – |
| `cd.yml` on the first push (lab workflow as given) | GitHub Actions | failed in 0 s, no job started: invalid YAML (`: ` in the unquoted step name) | 46735137695 / none ([evidence](task-6-github-actions.txt)) |
| `cd.yml` on push to `main` after quoting the step name | GitHub Actions ([evidence](task-6-github-actions.txt)) | all 3 jobs PASSED: blue-green `requests=107 failed=0` (30 s), rolling `requests=363 failed=0` (1 min 16 s), canary-abort aborted at 58.3 % (41 s) | 46735523372 / `probe-blue-green` 224 B, `probe-rolling` 338 B, `probe-canary-abort` 204 B |
| `cd.yml` with the deliberate break (branch `ci-deliberate-failure`, `workflow_dispatch`) | GitHub Actions ([evidence](task-6-github-actions.txt)) | blue-green FAILED at `assert_final_version` (`requests=60 failed=0`; 34 answers 1.0.0, then 26 answers from the broken 2.1.0); canary-abort PASSED (50.0 %); rolling FAILED `requests=371 failed=1`: request 1 was sent before the nginx router listened (race in the test setup, not in the rollout; the patch does not touch `rolling/`) | 46736404436 / `probe-blue-green` 220 B, `probe-rolling` 345 B, `probe-canary-abort` 204 B |
