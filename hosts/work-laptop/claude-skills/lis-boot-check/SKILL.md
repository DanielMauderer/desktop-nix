---
name: lis-boot-check
description: Prove that a LIS NestJS app (worker, backend, order-intelligence-connector, device-gateway) still boots after module, provider, DI, consumer or config changes, by starting it once with a time limit on an isolated RabbitMQ vhost and reading the log for "successfully started" or a Nest DI error, then stopping it. Load when a change touches NestJS module wiring, providers, AMQP consumers or env config in the laboratory-information-system repo and specs alone can't show the app starts, or when Daniel asks "does it still start?". Not for serving the app to click through (that's `direnv exec . just serve` in the worktree).
user-invocable: false
---

# Boot check for a LIS app

Specs build their own testing modules, so they don't catch a provider missing
from the real `AppModule`, a circular import or a consumer that can't bind. A
time-limited start does.

## When it's allowed

- **Not in a `/ticket` background session** unless Daniel asks for it there.
  RabbitMQ, Redis and the ports are shared, and an app started from a worktree on
  the default vhost consumes other checkouts' jobs.
- When it runs, always use a **throwaway vhost** (below), never the default
  `lis` vhost the main checkout's worker listens on.
- Both apps listen on a port read from `PORT` (backend default 3001, worker
  3730), which Daniel's served checkout holds. Always set a free `PORT` for the
  check (below: 3791 for the worker, 3792 for the backend) and check it's free
  first: `ss -ltn | grep -E ':379[12]\b'`.
- The worker and backend need the shared containers (Postgres 9854, Redis 6136,
  RabbitMQ 4949). Don't start or recreate them yourself.

## Run it

1. Throwaway vhost (the broker container is `lis_rabbitmq_1`):
   ```bash
   podman exec lis_rabbitmq_1 rabbitmqctl add_vhost lis-bootcheck
   podman exec lis_rabbitmq_1 rabbitmqctl set_permissions -p lis-bootcheck guest ".*" ".*" ".*"
   ```
2. Start with a time limit and overrides, in the background, logging to a file.
   Some `AMQP_*` URLs in `.env` point at a **remote** broker, not the local
   one. Without overriding them the first attempt failed, and you must not
   consume remote queues anyway. List the variable names (never print the
   values, since they hold credentials) with
   `grep -oE '^AMQP_[A-Z_]*URL[A-Z_]*=|^AMQP_[A-Z]*=' .env`. Override every
   one that isn't `127.0.0.1` with the throwaway vhost. Environment variables
   beat `--env-file`.
   ```bash
   PORT=3791 AMQP_URL=amqp://guest:guest@127.0.0.1:4949/lis-bootcheck <each remote AMQP var>=amqp://guest:guest@127.0.0.1:4949/lis-bootcheck REDIS_URL=redis://127.0.0.1:6136/14 timeout 150 direnv exec . npm run worker:dev > .cache/boot-worker.log 2>&1
   ```
   Run it as a background command. Same for `backend:dev` with `PORT=3792`
   (`.cache/boot-backend.log`). Redis db 14 keeps BullMQ jobs away from db 0
   (main). `just serve` may use any of 1–15, so check `podman exec lis_redis_1 redis-cli -n 14 dbsize`
   is 0 first, or pick another empty one.
3. Wait for the outcome instead of sleeping a fixed time. Use a Monitor or
   until-loop on:
   `grep -qE "successfully started|Application is running|Nest can't resolve|ExceptionHandler|Error:" .cache/boot-worker.log`
   The first build takes about 60–90 s.
4. Read the result:
   - `Nest application successfully started`, or for the worker
     `🚀 Application is running on: http://localhost:3791/`, means it boots. For a new consumer, also check
     its queue got a consumer:
     `podman exec lis_rabbitmq_1 rabbitmqctl list_queues -p lis-bootcheck name consumers`.
   - `Nest can't resolve dependencies of X (?, Y). Please make sure that the
     argument Z at index [0] is available in the M context` means a missing
     provider or import in module M. Fix it and run again.
   - The backend applies pending migrations on start ("Migrations up - last one
     executed: …"). In a worktree that's the worktree's own dev DB.
5. Stop: end the background task (TaskStop) before `timeout` does if you have the
   answer, and check nothing still listens. Then remove the vhost:
   `podman exec lis_rabbitmq_1 rabbitmqctl delete_vhost lis-bootcheck`.

Report: which app, which revision, the decisive log line, and that the vhost
was removed.
