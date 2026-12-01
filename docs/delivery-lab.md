# Lab 9: Continuous Delivery, deployment strategies (Tasks 0 to 6)

Repository with the scripts and the complete outputs: <https://github.com/ceciliagalvaoo/deploy-demo>.
Every number below was measured on 2026-12-01 (Windows 11, Docker Desktop 28.4.0, Compose v2.39.4, scripts run from
WSL2 bash). Each section links to the evidence file with the commands and the full output.

Evidence base URL: `https://github.com/ceciliagalvaoo/deploy-demo/blob/main/evidence/`

## Task 0: Preparation

Four images were built (`1.0.0`, `2.0.0`, `2.1.0-broken`, `2.2.0-flaky`), and `curl localhost:8080` against
`1.0.0` returned `1.0.0 a40333c492ae default`. Ports 8080–8092 were free on both the WSL and the Windows side.
([task-0-preparation.txt](https://github.com/ceciliagalvaoo/deploy-demo/blob/main/evidence/task-0-preparation.txt))

## Task 1: Regular deployment

**Promotion.** `deploy-regular.sh 2.0.0 test` put `2.0.0` on port 8081 while production on 8080 still answered
`1.0.0`. Only after that, `deploy-regular.sh 2.0.0 prod` updated production. `docker compose ls` showed the two
projects `lendit-test` and `lendit-prod`. ([task-1-regular-promotion.txt](https://github.com/ceciliagalvaoo/deploy-demo/blob/main/evidence/task-1-regular-promotion.txt))

**Downtime.** ([task-1-regular-downtime.txt](https://github.com/ceciliagalvaoo/deploy-demo/blob/main/evidence/task-1-regular-downtime.txt))

| Run | probe.sh (300 requests) | lab estimate | timestamped probe: measured gap |
|---|---|---|---|
| `deploy-regular.sh 1.0.0 prod` | 3 unreachable | ≈ 0.3 s | 1.65 s (4 requests unanswered) |
| `READY_DELAY=5 deploy-regular.sh 2.0.0 prod` | 3 unreachable | ≈ 0.3 s | 1.38 s (2 requests unanswered) |

The "unreachable × 0.1 s" estimate is too low. The first unanswered requests fail at once (connection refused),
but the last one waits about 1 s before the new container accepts the connection, so the real gap is 1.4–1.7 s.

**Failed deployment and rollback** (`2.1.0-broken`). ([task-1-regular-failed-rollback.txt](https://github.com/ceciliagalvaoo/deploy-demo/blob/main/evidence/task-1-regular-failed-rollback.txt))
The script printed `verification FAILED for 2.1.0-broken`, `rolling back to 2.0.0`, and exited with 1. Timeline from
the timestamped probe:

- first outage when `2.0.0` was stopped: 1.68 s (4 requests unanswered);
- the unverified release served **all** users for 33.8 s (257 requests). Its `/` works, and only `/health` is broken;
- second outage caused by the rollback itself: 1.59 s (3 requests unanswered);
- from the start of the deployment until the old version was back: 37.75 s.

### Answers

1. **Where the downtime comes from.** Compose stops the old container (SIGTERM, the server closes) before it creates
   the new one. Between the stop and the moment the new Node process listens on port 8080, nothing accepts
   connections, which gave 1.4–1.7 s here. The application's own start (Node loading `server.js` and binding the
   port) is the last part of that gap; the rest is Docker stopping, removing, creating and starting the container. A
   surprise: `READY_DELAY=5` did **not** make the outage longer (1.38 s vs 1.65 s), because nothing stands between
   the users and the container. The published port forwards traffic as soon as the process listens, even while
   `/health` still says `starting`. Only the script's verification waited longer. In a real application, the
   start-up work (caches, connections, migrations) happens before the service can answer, so the outage grows with
   the start-up time, and users may receive errors from a half-ready instance.
2. **Health check and smoke test.** The health check says that the instance considers itself ready. The smoke test
   checks from outside, through the real port, that the main page answers `200` ten times. Each one catches failures
   that the other misses: an instance can report healthy while the page fails, or the page can work while health is
   broken. Neither catches errors that are rare or appear only under real traffic. `2.2.0-flaky` (50 % errors) is
   caught with probability 1 − 0.5¹⁰ = 99.9 %, but a bug in 1 request out of 100 passes a 10-request smoke test with
   probability 0.99¹⁰ ≈ 90 %. The same holds for bugs that need specific data, load, time or a specific endpoint.
   And in this script the verification happens **in production**: during the 33.8 s the users were served by the
   release that was being verified.
3. **Rollback.** It took 37.75 s from the start of the deployment until the old version was back. Most of that is the
   30 s health timeout, and the rollback itself caused another outage of 1.59 s. A regular rollback is a second
   regular deployment, so a failed release costs two outages plus the whole verification window during which every
   user sees the bad version. The risk is high, and the only way to lower it is to detect the problem faster.
4. **When it is still right.** (a) Internal tools, batch jobs or development and test environments, where a few
   seconds of downtime are acceptable or can be scheduled in a maintenance window. (b) Applications that cannot
   run two versions at once, for example a breaking database migration without expand/contract, a singleton
   consumer, or a license or hardware that allows only one instance. It is also the cheapest option when there is
   no load balancer at all.

## Task 2: Blue-green deployment

**Switch without downtime.** `deploy-bluegreen.sh 2.0.0` under the probe: 97 × `1.0.0`, then 203 × `2.0.0`, a single
change, **0 unreachable**. During the deployment the idle environment (`localhost:8092`) already answered `2.0.0`
for about 8 s while the router (`localhost:8080`) still answered `1.0.0`.
([task-2-bluegreen-switch.txt](https://github.com/ceciliagalvaoo/deploy-demo/blob/main/evidence/task-2-bluegreen-switch.txt))

**Rollback.** `./switch.sh blue` took 1.5 s (including `nginx -t`), with 0 requests lost (121 / 29, all `200`).
The repeated measurement with the timestamped probe also showed 0 failed requests.
([task-2-bluegreen-rollback.txt](https://github.com/ceciliagalvaoo/deploy-demo/blob/main/evidence/task-2-bluegreen-rollback.txt))

**Failure scenarios.** ([task-2-bluegreen-failures.txt](https://github.com/ceciliagalvaoo/deploy-demo/blob/main/evidence/task-2-bluegreen-failures.txt))

- `2.1.0-broken`: `blue did not become healthy. Nothing was switched: green is still live.` All 400 probe answers
  came from `2.0.0`. No user noticed.
- `2.2.0-flaky`: the smoke test failed (`curl: (22) ... error: 500`), and the switch was refused. 150 / 150 answers
  came from `2.0.0`.
- `2.3.0-flaky5` (5 % errors): the smoke test caught it in attempts 1 and 2 (chance of catching it: 1 − 0.95¹⁰ ≈ 40 %).
  In attempt 3 it passed and the switch happened, and **all** users received the new version. A simple monitor
  rolled back on the first HTTP 500 seen in the probe log: the first 500 came 2.7 s after the switch, and
  `switch.sh green` then took 1.8 s. In that window the users received 35 answers from `2.3.0`, 2 of them HTTP 500.

### Answers

1. **Cost and benefit.** It costs twice the application resources (two complete environments plus the router) and
   the complexity of a router. It buys zero downtime (0 / 300 failed), testing the new version in a production-like
   environment before any user sees it, and a rollback of 1.5 s with 0 requests lost.
2. **Why the rollback is instant, and until when.** The previous version is still running, healthy and warmed up;
   the rollback only changes the target of the router and reloads nginx. It is available as long as the old
   environment is kept unchanged and is still compatible with the data. It stops being available when the old
   environment is reused for the next deployment (the next `deploy-bluegreen.sh` writes to it), or when the new
   version has made data changes the old one cannot read. The old environment can be decommissioned or reused after
   the new one has been watched in production long enough (metrics, errors, one business cycle) to be trusted.
3. **Requests in progress.** `nginx -s reload` makes the master process check the new configuration, start new worker
   processes with it, and ask the old workers to shut down gracefully. The old workers stop accepting new
   connections but finish the requests they are serving. A request in progress therefore completes on the old
   environment, and new requests go to the new one. That is why the probe saw 0 failures.
4. **Database and sessions.** Both environments usually share one database, so for some time the schema must work
   for both versions, and a rollback after a destructive migration is impossible. Expand/contract solves this:
   first add the new column or table (both versions can live with it), then deploy and switch, and remove the old
   structure only in a later release, when no version uses it any more. Sessions kept in the memory of an
   environment are lost at the switch (users are logged out, carts disappear). They have to be stored outside the
   instances (a shared store, or signed tokens or cookies) and in a format that both versions understand.
5. **Why the direct port.** Because at the moment of the test the router still sends all the traffic to the live
   environment. Through the router you would be testing the old version. The direct port tests exactly the instance
   that is about to receive the traffic, while no user is routed to it.

## Task 3: Canary deployment

**By hand.** ([task-3-canary-manual.txt](https://github.com/ceciliagalvaoo/deploy-demo/blob/main/evidence/task-3-canary-manual.txt))
At 10 % with 300 requests the canary received 27, 28, 33 and 30 answers (9.0–11.0 %); at 50 %, 147 / 300. At 10 %
with only 30 requests: 8, 4, 4, 4, 4 (13–27 %).

**A bug in the script of the lab.** In a fresh environment `canary-rollout.sh` stopped silently at the first step
(exit code 1, no error rate printed). The router log had no pool lines yet, so `grep` exited with 1, and with
`set -o pipefail` + `set -e` the line `BEFORE="$(pool_lines | wc -l)"` ended the script after the share had already
been raised to 5 %. I diagnosed it with `bash -x` and fixed it with `|| true` in `pool_lines`. Without the fix, the CI
scenario `canary-abort` also fails, because users keep receiving the flaky canary.
([task-3-canary-script-bug.txt](https://github.com/ceciliagalvaoo/deploy-demo/blob/main/evidence/task-3-canary-script-bug.txt))

**Good version.** `canary-rollout.sh 2.0.0`: 5 % → 25 % → 50 % → 100 %, canary error rate 0.0 % at every step,
promotion, and finally 20 / 20 answers from `2.0.0`. It took 1 min 48 s, with 1600 routed requests and 0 errors.
([task-3-canary-rollout.txt](https://github.com/ceciliagalvaoo/deploy-demo/blob/main/evidence/task-3-canary-rollout.txt))

**Flaky version.** `canary-rollout.sh 2.2.0-flaky` printed `canary error rate: 21.4 %   (limit: 2 %)` and
`ROLLING BACK`, with exit code 1. `analyze.sh`: canary 14 requests, 3 errors; stable 386 requests, 0 errors. After
the abort, 50 / 50 answers came from `1.0.0`. Setting the share back to 0 % takes 1.7 s, with no request lost.
([task-3-canary-abort.txt](https://github.com/ceciliagalvaoo/deploy-demo/blob/main/evidence/task-3-canary-abort.txt),
[task-3-canary-rollback-time.txt](https://github.com/ceciliagalvaoo/deploy-demo/blob/main/evidence/task-3-canary-rollback-time.txt))

### Answers

1. **Affected users.** With the canary, 14 of 400 requests (3.5 %) reached the bad version and 3 (0.75 %) failed. The
   same `2.2.0-flaky` deployed with the regular strategy reached 44 of 400 requests (11.0 %): **all** users during a
   5.3 s window. 15 of them got HTTP 500 and 6 got no answer, before the smoke test failed and the script rolled
   back ([task-3-comparison-regular-flaky.txt](https://github.com/ceciliagalvaoo/deploy-demo/blob/main/evidence/task-3-comparison-regular-flaky.txt)).
   Blue-green's smoke test refused the switch for this version (0 users), but for the 5 % version it let the switch
   through once, and then 100 % of the users received it until the rollback. Without a smoke test, regular and
   blue-green would expose 100 % of the users and fail about 50 % of their requests until somebody noticed. The
   canary limits exposure to the share it receives.
2. **Few requests.** At 5 % of 400 requests the canary got 14 requests. The measured error rate was 21.4 % (and 29.4 %
   in another run), far from the true 50 %. At 10 % with 30 requests, the share varied between 13 % and 27 %. With
   so few observations, one or two errors change the rate by 7–15 points. A version with a 1 % error rate would
   usually show 0 % and pass, and a good version could fail on one unlucky error. Improvements: send more requests
   per step (or stay longer at each step), use a time window instead of a count, require a minimum number of
   canary requests before deciding, compare with stable statistically instead of against a fixed limit, and make
   the first step longer.
3. **Per-request split.** One user can receive `1.0.0` and `2.0.0` in a row. That is a problem when the versions
   differ visibly (UI, flows), when a session or a multi-step operation spans requests and the versions are not
   compatible, or when you want to count affected *users* rather than requests. Sticky assignment: use
   `split_clients` on a stable key, such as `"${remote_addr}"` or a user ID, or set a cookie on the first visit and
   `map` it to the pool, as in the A/B router of Task 5.
4. **Other metrics.** Latency (p50/p95/p99), timeouts, saturation (CPU, memory, connections, queue length), restarts
   and crashes, error logs, errors of dependent services and database load, and business signals (logins,
   checkouts, conversion) to catch bugs that return `200` with wrong content.
5. **Canary vs rolling.** In a canary the operator, or the rollout script with its metric check, controls the share
   of traffic independently of the number of instances, and every step is gated by a measurement. In a rolling
   deployment the share follows from how many instances have been replaced (1 of 4 = 25 %, …), so the orchestrator
   sets it as a side effect of replacing capacity, and the only gate is the readiness check.

## Task 4: Rolling deployment

**Order of the steps.** For every old instance: (1) start the new instance, (2) wait until it is healthy, (3) write
the router configuration with the new instance in and the old one out, and reload, (4) wait 1 s, (5) stop the old
instance gracefully and remove it. If steps 3 and 5 were swapped, the router would still send requests to a stopped
container. Those requests would fail with 502 until the reload, and the capacity would drop by one instance.

**Clean rollout.** `rolling.sh deploy 2.0.0`: four `replaced ...` lines in 44.0 s, 217 × `1.0.0` and 383 × `2.0.0`,
**0 unreachable**. Per window of 50 requests the share of `2.0.0` grew 0 → 4 → 12 → 18 → 22 → 34 → 43 → 50 (mixed
versions), and the host names changed one by one.
([task-4-rolling-success.txt](https://github.com/ceciliagalvaoo/deploy-demo/blob/main/evidence/task-4-rolling-success.txt))

**Broken release.** `app-1986 did not become healthy: the rollout is STOPPED` after 18.0 s (15 s health timeout).
`status` still showed four `2.0.0` instances, and 250 / 250 answers came from `2.0.0`.
([task-4-rolling-broken.txt](https://github.com/ceciliagalvaoo/deploy-demo/blob/main/evidence/task-4-rolling-broken.txt))

**Flaky release and rollback.** The flaky rollout finished (exit code 0). The rollback `rolling.sh deploy 1.0.0` took
45.8 s. Users received answers from the flaky version for **81.7 s** (355 answers), and **167 of 734 requests were
HTTP 500**. 85 of those 500s happened *during* the rollback, because a rolling rollback is gradual.
([task-4-rolling-flaky-rollback.txt](https://github.com/ceciliagalvaoo/deploy-demo/blob/main/evidence/task-4-rolling-flaky-rollback.txt))

**Kubernetes mapping** (reading). `replicas: 4` ↔ `REPLICAS`; `maxSurge: 1` ↔ one `start_instance` before an old one
is removed; `maxUnavailable: 0` ↔ the old instance is removed only after the new one is healthy;
`readinessProbe` on `/health` ↔ `wait_healthy` (the image `HEALTHCHECK`); the Service ↔ the nginx upstream list
(`render_router` + `reload_router`); `terminationGracePeriodSeconds` ↔ `docker stop -t 10`; `kubectl rollout undo`
↔ `rolling.sh deploy <old version>`. The optional kind/minikube practice was not done.

### Answers

1. **Surge/unavailable.** 1/0 (measured): one extra instance, capacity never below 4, slowest. 0/1: no extra
   resources, but capacity drops to 3 during each step, and an old instance is stopped before its replacement is
   ready. 2/1: up to 6 instances and at least 3 available, so up to three instances change per step: fastest,
   with the most extra resources and a capacity dip. Measured with `rolling-batch.sh` (two at a time, surge 2 /
   unavailable 0): 25.9 s instead of 45.0 s, up to 6 app containers instead of 5, 0 failed requests in both, and
   the mix of versions moved in bigger jumps (answers from `1.0.0` per window of 50: 47 → 25 → 13 → 0 with two at a
   time, against 46 → 38 → 32 → 30 → 15 → 7 → 0 with one at a time).
   ([task-4-rolling-batch-comparison.txt](https://github.com/ceciliagalvaoo/deploy-demo/blob/main/evidence/task-4-rolling-batch-comparison.txt))
2. **Backward compatibility.** During a rolling deployment both versions serve at the same time (here for about 45 s),
   and requests of one user alternate between them. Both must accept the same API, data, schema and messages. In a
   regular deployment only one version runs at any moment, so a breaking change is possible if it is applied
   together with the switch, at the price of downtime.
3. **`docker stop -t 10` and SIGTERM.** `docker stop` sends SIGTERM and waits up to 10 s before SIGKILL. The handler
   in `server.js` calls `server.close()`: it stops accepting connections, finishes the running requests, and then
   exits. Killing the container would cut those requests. This works only because `CMD` uses the exec form, so
   `node` is PID 1 and receives the signal. With the shell form, `/bin/sh` would be PID 1, would not forward
   SIGTERM, and the container would be killed after the timeout. (A PID 1 process without its own handler also
   ignores SIGTERM, which is another reason for the explicit handler.)
4. **Why the flaky rollout succeeded.** The only gate is the readiness check, and `2.2.0-flaky` is healthy: `/health`
   is answered before the random failures. The rollout never looks at the real traffic. Add what the canary does:
   after each step, measure the error rate (or latency) of the new instances from the router log or monitoring,
   compare it with the old ones, and stop and roll back automatically when it exceeds a limit (Kubernetes:
   progressive delivery tools such as Argo Rollouts or Flagger use exactly this analysis step). Also add smoke tests
   against each new instance before it joins the router.
5. **Rolling vs blue-green.** Prefer rolling when resources are limited (one surge instance instead of a full second
   environment), when the service has many replicas, when the versions are backward compatible, and when a gradual
   rollback is acceptable. It is the default in Kubernetes. Prefer blue-green when an instant rollback, a single
   clean switch (no mixed versions) or testing the complete environment before the switch matters more than
   resources.

## Task 5: A/B testing

**Stickiness.** The first visit got the cookie `ab=a` and the answer `... A`; five more visits with the cookie jar all
returned `A`. Ten visits without a cookie returned a mix (6 × B, 4 × A). `Cookie: ab=b` forced `B`, and `Cookie: ab=a`
forced `A`. ([task-5-ab-stickiness.txt](https://github.com/ceciliagalvaoo/deploy-demo/blob/main/evidence/task-5-ab-stickiness.txt))

**Experiment (A = 10 %, B = 14 %, 1500 users).**
([task-5-ab-experiment.txt](https://github.com/ceciliagalvaoo/deploy-demo/blob/main/evidence/task-5-ab-experiment.txt))

```text
variant A: visitors=732   conversions=85   rate=11.61%
variant B: visitors=768   conversions=112  rate=14.58%
difference (B - A) = +2.97 points, z = 1.70  ->  not significant
```

*Which variant would I ship, and how sure am I?* With this data alone I would **not** declare a winner: B looks
better, but z = 1.70 < 1.96. The sample is too small for a 4-point difference (the 95 % intervals are ±2.3 and
±2.5 points). A sample size planned in advance (α = 0.05, power 80 %) needs about 1032 users per variant. With 4000
users, decided once at the end, the result was A 9.76 %, B 12.67 %, z = 2.91, significant. I would ship **B**, with
95 % confidence that the difference is not chance.
([task-5-ab-planned-sample.txt](https://github.com/ceciliagalvaoo/deploy-demo/blob/main/evidence/task-5-ab-planned-sample.txt))

**A/A test.** Five runs with 10 % vs 10 %: z = 2.89, −0.18, 0.48, −0.89, 1.13. **One of five** was "significant"
(run 1: 6.92 % vs 11.21 %) although the variants are identical. That is roughly in line with the expected 5 % false
positive rate, given only five runs. If many experiments are run and only the "significant" ones are reported, a
part of the reported wins are pure noise.
([task-5-ab-aa-test.txt](https://github.com/ceciliagalvaoo/deploy-demo/blob/main/evidence/task-5-ab-aa-test.txt))

**Peeking.** z after each batch of 200 users: 0.42, −0.65, 0.09, 0.80, 1.52, **2.50**, 1.82, **2.22**, **2.03**,
**2.62**. Stopping at the first |z| > 1.96 (batch 6) would have declared the winner on a value that fell back below
the limit at the next batch. Every look is one more chance for noise to cross the line.
([task-5-ab-peeking.txt](https://github.com/ceciliagalvaoo/deploy-demo/blob/main/evidence/task-5-ab-peeking.txt))

**Unequal split (B gets 10 %).** A: 1349 visitors, 8.08 %; B: 151 visitors, 17.22 %; z = 3.72. The test is
"significant", but B's estimate is very imprecise: its 95 % interval is 11.20–23.24 % (±6.02 points, against ±2.5
with 50/50), and the measured difference (+9.14 points) is more than twice the true one (+4). For the same total
traffic, an unequal split makes the comparison less precise. It needs more users to reach the same power, and it
is used when the new variant is risky and should reach few users.
([task-5-ab-split.txt](https://github.com/ceciliagalvaoo/deploy-demo/blob/main/evidence/task-5-ab-split.txt))

**Targeting.** I would add a `map` that decides the eligible segment from a request header or a cookie set by the
application, and use it before the random assignment, for example:

```nginx
map $http_x_country $eligible { BR 1; default 0; }        # or: map $cookie_plan $eligible { premium 1; default 0; }
map "$eligible:$cookie_ab" $variant {
    "~^1:a$" a;  "~^1:b$" b;   # eligible users keep their variant
    "~^1:"   $assigned;        # eligible new users: random split
    default  a;                # everybody else always sees A
}
```

The part to change is the `map $cookie_ab $variant` block (and the `split_clients` only if the shares change).
The log should include the segment so the analysis stays within it.

### Answers

1. **Sticky assignment.** One user must always see the same variant. Otherwise the user's behavior cannot be
   attributed to one variant: a purchase after seeing A and then B is counted for whichever served `/convert`. The
   two groups get mixed, the measured difference shrinks towards zero, and the experience is inconsistent and
   confusing. Without the cookie, `simulate-users.sh` would still assign the visit and the purchase independently
   (the `/convert` request could go to the other variant), so the conversions per variant would be wrong.
2. **A/B vs canary.** Goal: which variant is better for the business, vs is the new version safe. Metric: conversion
   or revenue, vs errors and latency. Duration: until the planned sample is reached (days or weeks), vs minutes or
   hours. Decision: keep A or B after one statistical test, vs promote or roll back at each step. The same
   infrastructure supports both: a router that splits traffic (`split_clients`), a log or metrics per pool, and a
   script that decides. A/B additionally needs sticky assignment and business events.
3. **At the same time.** Running A in week 1 and B in week 2 confounds the variant with everything else that changes
   over time: seasonality, weekday, marketing campaigns, holidays, news, prices, other releases. Concurrent random
   assignment exposes both groups to the same conditions, so the only systematic difference is the variant.
4. **Ethics and privacy.** Users usually do not know they are part of an experiment, so informed consent is an issue.
   Variants can harm a group (worse prices, dark patterns, fewer accessibility features), and the cookie and the
   logs contain behavioral data linked to a person, which falls under privacy laws (LGPD/GDPR: legal basis,
   minimization, retention, anonymization). Measure only what the question needs, aggregate, avoid sensitive
   segments and manipulative designs, and stop an experiment that harms users.
5. **"Statistically significant".** It means that, *if there were no real difference*, a difference at least as
   large as the one observed would appear less than 5 % of the time (|z| > 1.96). It does **not** mean that the
   difference is large or important, that B is better with 95 % probability, that the measured size is accurate
   (see the 10 % split: +9.14 measured vs +4 true), or that it cannot be a false positive (the A/A run 1 was one).

## Task 6: Continuous delivery in the pipeline

**Locally.** ([task-6-local-scenarios.txt](https://github.com/ceciliagalvaoo/deploy-demo/blob/main/evidence/task-6-local-scenarios.txt))

| Scenario | Result | Assertions |
|---|---|---|
| `blue-green` | `requests=127 failed=0`, PASSED | no failed requests + final version `2.0.0` |
| `rolling` | `requests=378 failed=0`, PASSED | no failed requests + final version `2.0.0` |
| `canary-abort` | `canary error rate: 29.4 %` → aborted, 50 / 50 answers from `1.0.0`, PASSED | the flaky version is not promoted and does not reach users |

**On GitHub Actions.** ([task-6-github-actions.txt](https://github.com/ceciliagalvaoo/deploy-demo/blob/main/evidence/task-6-github-actions.txt))

| Run | Trigger | Result | Artifacts |
|---|---|---|---|
| [46735137695](https://github.com/ceciliagalvaoo/deploy-demo/actions/runs/46735137695) | push to `main` (workflow as given in the lab) | failed in 0 s, no job started: invalid YAML (see below) | none |
| [46735523372](https://github.com/ceciliagalvaoo/deploy-demo/actions/runs/46735523372) | push to `main` (step name quoted) | **success**: blue-green `requests=107 failed=0`; rolling `requests=363 failed=0`; canary-abort aborted at 58.3 % | `probe-blue-green`, `probe-rolling`, `probe-canary-abort` |
| [46736404436](https://github.com/ceciliagalvaoo/deploy-demo/actions/runs/46736404436) | `workflow_dispatch` on branch `ci-deliberate-failure` (the patch below) | **failure**: blue-green failed at `assert_final_version`; canary-abort passed (50.0 %); rolling failed with `requests=371 failed=1` | the same three |

The first push (run 46735137695) failed in 0 s without starting a job: GitHub reported a workflow file issue. The
step name `Build the images (in a real pipeline: the images published in Lab 8)` from the lab contains `: ` inside a
plain YAML value, so the file does not parse. I quoted the name; nothing else in the workflow changed.

**Strategy broken on purpose.** Health wait and smoke test commented out in `deploy-bluegreen.sh`, and the blue-green
scenario deploys `2.1.0-broken` (change: `evidence/task-6-deliberate-failure.patch`). Locally: `requests=67 failed=0`,
then `FAILED: the final version is not 2.0.0`, exit code 1. The assertion that fails is **`assert_final_version`**.
`assert_no_errors` passes, because the broken image answers `200` on `/` (only `/health` is broken), so the users
saw no errors. They were simply switched to a release that should never have gone live.
On GitHub the result was the same: `requests=60 failed=0`, then `FAILED: the final version is not 2.0.0`; the probe
artifact shows 34 answers from `1.0.0` followed by 26 answers from the broken `2.1.0`. The branch was never merged.

The same run also showed a **flaky check**. The `rolling` job, which the patch does not touch, failed with
`requests=371 failed=1`. The failed request is the very first one (`000`): `rolling.sh init` starts the nginx router
with `docker run -d` and returns at once, and `scenario.sh` starts the probe right after it, so the first request can
reach port 8080 before nginx listens. Every request during the rollout itself succeeded, and the same scenario passed
in run 46735523372 and locally. It is a race in the test setup, not a downtime of the strategy. It shows that a
check in a pipeline must start from a known ready state (for example, wait until the router answers before starting
the probe), or it will fail now and then for a reason unrelated to the change being tested.
([task-6-deliberate-failure-local.txt](https://github.com/ceciliagalvaoo/deploy-demo/blob/main/evidence/task-6-deliberate-failure-local.txt))

### Answers

1. **Ephemeral environment.** It gives a clean, reproducible environment for every change, at no cost. The deployment
   scripts themselves are tested (they are code, too), together with the strategy's promises (no failed requests,
   abort of a bad canary). Nothing is left behind, and the probe logs are kept as artifacts. It cannot tell anything
   about real **data** (volume, old records, migrations on production data), real **traffic** (load, concurrency,
   user behavior, long sessions), **scale** (many instances, many nodes, autoscaling, resource limits), or the real
   **network** (DNS, TLS, latency, firewalls, real load balancers, other services). Its timing is also not
   production timing: the GitHub runner differs from the servers.
2. **Assertions about the strategy.** Exit code 0 only says that the script ran to the end. The deliberate break
   proved the difference: with the checks commented out, `deploy-bluegreen.sh` exited 0 and switched to a broken
   release. Only the assertion on what the users actually received (the final version) caught it. Asserting what
   the strategy promises from the users' point of view (no failed requests, the bad version never reaches users)
   tests the behavior, not the implementation. It still holds when the script has a bug, such as the
   `pool_lines` bug of Task 3, which made `canary-rollout.sh` exit non-zero for the wrong reason while users kept
   receiving the flaky canary.
3. **What not to put in such a job.** A/B testing. Its result is a business decision that needs real users, real
   behavior and days or weeks of data, while simulated users only reproduce the conversion rates written into the
   simulator. It is also not pass or fail: a "not significant" result is not a broken pipeline, and by design about
   1 in 20 A/A comparisons is "significant" by chance (1 of my 5 A/A runs was). At most, the pipeline can test the A/B infrastructure (stickiness, the
   routing of a forced cookie), not the experiment. (The regular strategy is not in the matrix either, because its
   promise includes downtime, so "no failed requests" cannot be asserted.)

## Comparison of the five strategies (own measurements)

| | Regular | Blue-green | Canary | Rolling | A/B testing |
|---|---|---|---|---|---|
| Downtime | 1.38–1.65 s (3 unreachable / 300) | 0 (0 / 300) | 0 (0 errors / 1600) | 0 (0 / 600) | – (no release switch) |
| Requests lost | 2–4 per deployment | 0 | 0 | 0 | – |
| Requests affected by a bad version | broken: all users for 33.8 s (257 req.) + 7 unanswered; flaky: 44 / 400 (11 %), 15 × 500 + 6 unanswered | broken / flaky 50 %: 0 (refused); flaky 5 %: all users after the switch, 35 answers, 2 × 500 | flaky: 14 / 400 (3.5 %), 3 × 500 (0.75 %) | broken: 0 (stopped); flaky: 355 answers in 81.7 s, 167 × 500 / 734 (22.8 %) | the variant's share (50 % here) |
| Rollback time | ≈ 37.75 s incl. 1.59 s second outage | 1.5 s, 0 lost | 1.7 s, 0 lost | 45.8 s (gradual), 85 × 500 during it | config + reload (as canary) |
| Resources | 1 instance | 2 environments + router (double) | 2 instances + router | 4 + 1 surge + router | 2 variants + router |

**Which strategy for which application.** For an internal tool, a batch job or a test environment, where a few
seconds of downtime do not matter, the **regular** deployment is enough. For a small user-facing service with few
instances that must not go down and must be able to roll back at once (for example a booking or payment front end),
**blue-green** is the best fit, if the resources can be doubled and the database follows expand/contract. For a
high-traffic service where a bad release is expensive, a **canary** is the safest: in my runs it limited a 50 %-error
release to 3.5 % of the requests and 0.75 % of errors, against 11 % exposure in the regular deployment and 22.8 %
errors in the rolling deployment. A service with many replicas, limited resources and backward compatible versions
should use **rolling** (the Kubernetes default), but only together with a metric check after each step, because the
readiness check alone let the flaky release through. **A/B testing** is not a release strategy but an experiment for
product decisions. It belongs to the user-facing parts where a business metric is at stake, and it runs on top of
the same traffic-splitting infrastructure as the canary.
