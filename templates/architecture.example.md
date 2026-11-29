# Architecture: <project name>

The design the builder builds within. The architect (`/architect`) writes and
updates it through design pull requests, from `design/requirements.md`. Build jobs
read it but can't change it: it is in `protected_paths`. You can edit it by hand
for wording; for anything that changes what gets built, run `/architect` so the
issues stay in step with the design.

Every section says what was decided and why. The comments (`<!-- ... -->`) are
guidance for whoever fills a section in: delete each one once its section is
written. Delete whole sections that don't apply, for example Messaging in a system
with no queues.

## Purpose

What the system does, for whom, and what is out of scope.

## Context

<!-- A Mermaid flowchart: users, outside systems, and this system as one box. -->

```mermaid
flowchart LR
  user([<user>]) --> system[<system>]
  system --> ext[<outside system>]
```

## Requirements coverage

<!-- One row per requirement ID in design/requirements.md that this design covers.
     A component no requirement needs is cut. -->

| Requirement | Met by |
|-------------|--------|
| U1, F2 | <component, and how> |
| NFR-1 | <how the design meets the volume> |

## Components

<!-- Every deployable piece. Runs on: the AWS service and its main settings.
     Code: where it lives in the repo. -->

| Component | What it does | Runs on | Code |
|-----------|--------------|---------|------|
| `<function-name>` | <one line> | Lambda, Python 3.12, arm64, <memory> MB, <timeout> s, triggered by <API / queue / schedule / event> | `backend/<function-name>/` |
| `<queue-name>` | <what it buffers> | SQS <standard / FIFO>, DLQ `<queue-name>-dlq` | `backend/infra/stacks/messaging_stack.py` |
| `<table-name>` | <what it stores> | <DynamoDB / Aurora Serverless v2> | `backend/infra/stacks/data_stack.py` |
| frontend | <one line> | <Amplify Hosting / S3 + CloudFront> | `frontend/` |

## Data flows

<!-- One sequence diagram per main use case, showing every hop, sync or async.
     Mark where a message is queued and where a retry can happen. -->

```mermaid
sequenceDiagram
  participant C as Client
  participant A as API Gateway
  participant F as <function>
  participant Q as <queue>
  participant W as <worker>
  participant D as <data store>
  C->>A: <request>
  A->>F: <event>
  F->>Q: SendMessage
  F-->>C: 202 Accepted
  Q->>W: batch of messages
  W->>D: <write>
```

## API

<!-- Choose and say why:
     - HTTP API (cheaper, JWT authorizers) or REST API (usage plans, API keys,
       request validation, WAF, private endpoints).
     - Sync (respond with the result, must finish within 29 s) or async (respond
       202 and queue the work) for each route.
     - Auth: Cognito JWT authorizer, IAM, or a Lambda authorizer.
     - Throttling per stage, CORS origins. -->

| Route | Handler | Sync/async | Body | Responses |
|-------|---------|------------|------|-----------|
| `<METHOD /path>` | `<function>` | <sync / async> | `<model>` | <200 ...; 400 when ...> |

## Messaging

<!-- Delete this section if nothing is asynchronous.

     Choose per channel, and say why:
     - SQS standard: at-least-once, unordered, almost unlimited throughput. The
       default for background work. Consumers must be idempotent.
     - SQS FIFO: ordered and deduplicated within a message group, up to 300
       messages a second per API action (3,000 with batching, more with high
       throughput mode). Use only when order matters, and pick the message group
       ID so unrelated items don't block each other (for example per user, not
       one global group).
     - SNS: fan-out of one event to several subscribers. Put an SQS queue behind
       each subscriber instead of subscribing Lambdas directly, so each consumer
       gets its own retries and DLQ. SNS FIFO pairs with SQS FIFO when the order
       must survive fan-out.
     - EventBridge: routing events by content to many targets, events from other
       AWS services or SaaS, schedules. Higher latency than SNS.
     - Step Functions: multi-step workflows with waits, branches, human approval or
       compensation; prefer it to chains of queues when the steps form one process.

     For every queue, decide:
     - Visibility timeout: at least 6 times the consumer Lambda's timeout.
     - Dead-letter queue with maxReceiveCount (3 to 5 is typical), its retention
       (14 days, the maximum), an alarm when it isn't empty, and who redrives it.
     - Batch size and partial batch responses (ReportBatchItemFailures), so one bad
       message doesn't retry the whole batch.
     - Consumer concurrency limit (maximum concurrency on the event source), to
       protect the database or an outside API behind it.
     - Idempotency: how a consumer recognises a message it already processed
       (an idempotency key in a table with a TTL, or a conditional write).
     - Message size: SQS and SNS allow 256 KB; larger payloads go in S3 with a
       pointer in the message. -->

| Channel | Type | Producer | Consumer | Ordering and dedup | Retries and DLQ | Notes |
|---------|------|----------|----------|--------------------|-----------------|-------|
| `<queue-name>` | SQS standard | `<function>` | `<function>`, batch <n>, max concurrency <n> | none; consumer idempotent by `<key>` | visibility <n> s, maxReceiveCount <n>, DLQ `<queue-name>-dlq` (14 days, alarm) | <payloads over 256 KB go to S3> |
| `<queue-name>.fifo` | SQS FIFO | `<function>` | `<function>` | group ID `<per user / per order>`, content-based dedup | <...> | <why order matters> |
| `<topic-name>` | SNS | `<function>` | `<queue-a>`, `<queue-b>` | <...> | each subscriber's queue has its own DLQ | <filter policies, if any> |

## Data stores

<!-- Choose per kind of data, and say why. Typical choices:
     - DynamoDB: key-value and known access patterns at any scale, single-digit ms,
       on-demand billing that costs nothing idle. Design the keys from the access
       patterns first; ad-hoc queries and joins are hard.
     - Aurora Serverless v2 (PostgreSQL): relational data, joins, transactions
       across many rows, ad-hoc reporting. Set min and max ACU (0 lets it pause
       when idle, with a cold start); connect from Lambda with the Data API or
       RDS Proxy, never with a connection per invocation.
     - S3: files and large objects, exports, data lakes. Not for records you update
       or query by field.
     - ElastiCache or DynamoDB DAX: only when a measured read latency or cost needs
       a cache.
     - OpenSearch: full-text search and log analytics.
     One store per kind of data; each store has one owning component that writes
     to it. -->

### DynamoDB

<!-- For each table: keys, every access pattern and the operation that serves it,
     GSIs (each with its own access pattern), TTL attribute, streams (and who
     consumes them), capacity mode, point-in-time recovery, deletion protection. -->

Table `<table-name>`: on-demand, point-in-time recovery on, deletion protection on
in prod.

| Item | `pk` | `sk` | Attributes |
|------|------|------|------------|
| <item type> | `<PREFIX>#<id>` | `<PREFIX>#<id or date>` | <attributes> |

| Access pattern | Operation |
|----------------|-----------|
| <get one ...> | `GetItem` pk, sk |
| <list ... by date> | `Query` pk, sk `BETWEEN` ... |
| <find ... by email> | `Query` on GSI `<gsi-name>` (pk `<attr>`) |

TTL: `<attribute>` (epoch seconds) on <item types>. Streams: <off / NEW_IMAGE to
`<function>`, for ...>.

### Aurora Serverless v2

<!-- Delete if not used. Engine and version, min and max ACU, how Lambdas connect
     (Data API or RDS Proxy), schema ownership and migration tool, backups,
     deletion protection, which tables hold personal data. -->

Cluster `<cluster-name>`: PostgreSQL <version>, <min>–<max> ACU, accessed through
<the Data API / RDS Proxy>. Migrations: <tool>, run by <CI step / function>.

| Table | Key | Main columns | Written by | Read by |
|-------|-----|--------------|------------|---------|
| `<table>` | `<id>` | <columns> | `<function>` | `<function>` |

### S3

<!-- For each bucket: what it holds, key layout, encryption (SSE-S3 or KMS),
     versioning, lifecycle (transition to cheaper storage, expiry), public access
     (blocked unless it's a website origin behind CloudFront), event notifications
     and who consumes them, presigned URLs for uploads or downloads. -->

| Bucket | Holds | Keys | Lifecycle | Access |
|--------|-------|------|-----------|--------|
| `<project>-<env>-<name>` | <uploads / exports / web build> | `<prefix>/<id>/<file>` | <expire after n days> | <private; presigned PUT from the frontend; event to `<queue>`> |

## Compute

<!-- Per function or service: runtime, architecture, memory, timeout, reserved or
     maximum concurrency, provisioned concurrency (only for a measured cold-start
     problem), environment variables (names only, never values), layers.
     Remember: API Gateway times out at 29 s, Lambda at 15 minutes; long work goes
     to a queue, Step Functions or Fargate. -->

| Function | Trigger | Memory / timeout | Concurrency | Environment |
|----------|---------|------------------|-------------|-------------|
| `<function>` | <API route / queue / schedule> | <n> MB / <n> s | <unreserved / max n> | `<TABLE_NAME>`, `<QUEUE_URL>` |

## Outside services

<!-- Each third-party API: what we call it for, auth and where the secret lives,
     rate limits, timeouts, what happens when it is slow or down (retry through a
     queue, circuit breaker, degrade). -->

| Service | Used for | Auth | Limits | When it fails |
|---------|----------|------|--------|---------------|
| <service> | <...> | <API key in Secrets Manager `<name>`> | <n requests a second> | <queue and retry; DLQ after n tries> |

## Failure handling

<!-- For each flow: what is retried, how many times, with what backoff, where
     failures end up (DLQ, error table), how a person finds and replays them, and
     what the user sees meanwhile. Include partial failures (some items in a batch)
     and duplicate deliveries. -->

- <failure>: <what happens, where it ends up, how it is recovered>

## Security

<!-- Auth model; one IAM role per function with least privilege; encryption at rest
     (which KMS keys) and in transit; where secrets live (Secrets Manager or SSM
     Parameter Store, loaded at cold start); which data is personal and how it is
     protected; network (VPC only if a resource needs it); WAF; what is never
     logged. -->

- <rule>

## Observability

<!-- Structured logs (Powertools logger) with request and correlation IDs; tracing
     (X-Ray through Powertools); metrics and alarms: Lambda errors and throttles,
     API 5xx and latency, queue age of oldest message, DLQ not empty, DynamoDB
     throttles, Aurora ACU at max. Who is alerted, and how. -->

| Alarm | Threshold | Goes to |
|-------|-----------|---------|
| `<queue>-dlq` not empty | ≥ 1 message for 5 minutes | <channel> |

## Environments and deployment

<!-- Environments (dev, prod), accounts and region, how infrastructure is deployed
     (CDK stacks and their order), how the frontend is deployed, configuration per
     environment, removal policies (RETAIN in prod for data). -->

- <env>: account `<id>`, region `<region>`, deployed by <CI workflow> on <trigger>.

## Cost

<!-- The main cost drivers at the volumes in the non-functional requirements, and
     anything that costs money while idle (NAT gateways, Aurora with min ACU above
     0, provisioned concurrency). -->

- <driver>: about <USD n> a month at <volume>.

## Decisions

One entry per decision, newest last. Never rewrite or delete an old entry: a new
one replaces it and says so.

### <date>: <decision>
- Context: <what forced the choice>
- Decision: <what we chose>
- Why: <the reason, and what we gave up>

## Milestones

<!-- M1 is a walking skeleton: the thinnest end-to-end path through the real
     infrastructure. Later milestones add capabilities. -->

- M1 <walking skeleton>: <...>
- M2 <...>

## Rules for new work

- New AWS services, tables, queues or outside APIs need a person's decision first.
- Every queue has a dead-letter queue and an alarm on it.
- <naming: `<project>-<env>-<name>`; region; data that must never leave a region>
